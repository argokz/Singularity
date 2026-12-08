// Обновление мировой ленты: раз в 6 часов и по команде `npm run news:refresh`.
//
// Два шага: веб-поиск возвращает текст с цитатами (citations), а цитаты
// по документации несовместимы со structured outputs (API отвечает 400):
// 1. Claude + web_search_20260209 собирает свежие новости обычным текстом.
// 2. Claude без инструментов превращает их в пародийные заголовки по схеме.
// Затем prepareNews() отсеивает запрещённые темы и ограничивает эффекты.
import type { Claude, FailReason } from "../claude.js";
import { outputFormat } from "../claude.js";
import type { NewsStore } from "../db.js";
import { TASK_NEWS_PARODY, TASK_NEWS_RESEARCH } from "../prompts.js";
import { cleanForPrompt } from "../safety.js";
import { NewsOutput } from "../schemas.js";
import { prepareNews, type FilterReport } from "./filter.js";

export const NEWS_REFRESH_INTERVAL_MS = 6 * 60 * 60 * 1000;
const NEWS_FORMAT = outputFormat(NewsOutput);

export type RefreshResult =
  | { ok: true; batchId: number; kept: number; dropped: FilterReport["dropped"] }
  | { ok: false; stage: "research" | "parody" | "filter"; reason: FailReason | "empty"; dropped?: FilterReport["dropped"] };

export interface RefreshDeps {
  claude: Claude;
  store: NewsStore;
  model: string;
  now?: () => Date;
  /** Дневной лимит расходов: false — новости сегодня не обновляем. */
  canSpend?: () => boolean;
}

export async function refreshNews({ claude, store, model, now = () => new Date(), canSpend }: RefreshDeps): Promise<RefreshResult> {
  const today = now().toISOString().slice(0, 10);
  if (canSpend && !canSpend()) return { ok: false, stage: "research", reason: "budget" };

  const research = await claude.text({
    kind: "news_research",
    task: TASK_NEWS_RESEARCH,
    user: `Сегодня ${today}. Найди свежие новости по правилам задачи.`,
    effort: "medium",
    maxTokens: 16_000,
    timeoutMs: 5 * 60_000,
    tools: [{ type: "web_search_20260209", name: "web_search", max_uses: 8 }],
  });
  if (!research.ok) return { ok: false, stage: "research", reason: research.reason };

  const parody = await claude.structured({
    kind: "news_parody",
    task: TASK_NEWS_PARODY,
    user: `Сегодня ${today}.\n<данные>\n${cleanForPrompt(research.data, 12_000)}\n</данные>`,
    format: NEWS_FORMAT,
    effort: "medium",
    maxTokens: 16_000,
    timeoutMs: 3 * 60_000,
  });
  if (!parody.ok) return { ok: false, stage: "parody", reason: parody.reason };

  const report = prepareNews(parody.data.items, now());
  if (report.kept.length === 0) return { ok: false, stage: "filter", reason: "empty", dropped: report.dropped };

  const batchId = store.saveBatch(report.kept, parody.model || model, now());
  return { ok: true, batchId, kept: report.kept.length, dropped: report.dropped };
}

export interface SchedulerLogger {
  info(obj: object, msg?: string): void;
  warn(obj: object, msg?: string): void;
}

/** Паузы перед повторами после сбоя: 10 мин, 30 мин, 1.5 ч — дальше ждём обычного окна. */
export const NEWS_RETRY_DELAYS_MS = [10 * 60_000, 30 * 60_000, 90 * 60_000];

/** Причины, при которых повтор не поможет: ключ или настройки сервера. */
// лимит расходов: ждём планового обновления (через 6 ч), а не повторяем через 10 мин
const NO_RETRY = new Set<string>(["upstream_auth", "upstream_error", "budget"]);

/**
 * Запускает обновление раз в 6 часов; при старте — если лента устарела.
 * Сорвалось (перегрузка, таймаут, пустой отбор) — повторяет с нарастающей паузой.
 */
export function startNewsScheduler(
  deps: RefreshDeps,
  log: SchedulerLogger,
  opts: { retryDelaysMs?: number[]; intervalMs?: number } = {},
): () => void {
  const delays = opts.retryDelaysMs ?? NEWS_RETRY_DELAYS_MS;
  const interval = opts.intervalMs ?? NEWS_REFRESH_INTERVAL_MS;
  let running = false;
  let stopped = false;
  let retryTimer: ReturnType<typeof setTimeout> | undefined;

  const scheduleRetry = (attempt: number) => {
    const delay = delays[attempt];
    if (delay === undefined || stopped) return;
    log.info({ attempt: attempt + 1, inMs: delay }, "news refresh retry scheduled");
    retryTimer = setTimeout(() => void run(attempt + 1), delay);
    retryTimer.unref?.();
  };

  const run = async (attempt = 0) => {
    if (running || stopped) return;
    if (attempt === 0 && retryTimer) {
      clearTimeout(retryTimer); // плановое обновление заменяет ожидающий повтор
      retryTimer = undefined;
    }
    running = true;
    let retry = false;
    try {
      const result = await refreshNews(deps);
      if (result.ok) log.info({ kept: result.kept, dropped: result.dropped.length }, "news refreshed");
      else {
        log.warn({ stage: result.stage, reason: result.reason, attempt }, "news refresh failed");
        retry = !NO_RETRY.has(result.reason);
      }
    } catch (err) {
      log.warn({ err: err instanceof Error ? err.message : String(err), attempt }, "news refresh crashed");
      retry = true;
    } finally {
      running = false;
    }
    if (retry) scheduleRetry(attempt);
  };

  const last = deps.store.lastFetchedAt();
  if (!last || Date.now() - last.getTime() >= interval) void run();
  const timer = setInterval(() => void run(), interval);
  timer.unref?.();
  return () => {
    stopped = true;
    clearInterval(timer);
    if (retryTimer) clearTimeout(retryTimer);
  };
}
