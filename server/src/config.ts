// Настройки сервера из переменных окружения.

function int(name: string, fallback: number): number {
  const raw = process.env[name];
  if (raw === undefined || raw.trim() === "") return fallback;
  const n = Number.parseInt(raw, 10);
  return Number.isFinite(n) && n > 0 ? n : fallback;
}

/** Число с точкой (доллары); пусто или мусор — по умолчанию, 0 — разрешён. */
function num(name: string, fallback: number): number {
  const raw = process.env[name];
  if (raw === undefined || raw.trim() === "") return fallback;
  const n = Number(raw.trim().replace(",", "."));
  return Number.isFinite(n) && n >= 0 ? n : fallback;
}

import { TASK_KINDS, type TaskKind } from "./claude.js";
import type { BudgetLimits } from "./budget.js";

export interface Config {
  model: string;
  /** Модели по видам запросов: CLAUDE_MODEL_EVENT, CLAUDE_MODEL_TURING и т. д. */
  taskModels: Partial<Record<TaskKind, string>>;
  port: number;
  host: string;
  timeoutMs: number;
  ratePerMinute: number;
  ratePerDay: number;
  dbPath: string;
  newsAutoRefresh: boolean;
  logLevel: string;
  /** Ключ OpenRouter для озвучки (пусто — голос ИИ выключен). */
  openRouterKey: string;
  voiceCacheDir: string;
  /** Лимит озвучки на устройство (x-device-id). */
  voicePerMinute: number;
  voicePerDay: number;
  /** Лимит озвучки на IP: x-device-id легко менять, адрес — труднее. */
  voiceIpPerMinute: number;
  voiceIpPerDay: number;
  /** Предел кеша озвучки: число файлов и объём в байтах. */
  voiceCacheMaxFiles: number;
  voiceCacheMaxBytes: number;
  /**
   * Доверять ли заголовкам X-Forwarded-* (опция trustProxy в Fastify).
   * ВНИМАНИЕ: включайте, только если сервер стоит за своим обратным прокси
   * (nginx, Caddy). Без прокси `true` позволяет любому клиенту подставить
   * чужой IP в X-Forwarded-For и обойти лимиты по IP.
   */
  trustProxy: TrustProxy;
  /** Корректура текстов рассказчика (PROOFREAD, PROOFREAD_TIMEOUT_MS). */
  proofread: ProofreadConfig;
  /** Сколько клиент ждёт ответа рассказчика (REQUEST_BUDGET_MS): срок для повторов и корректуры. */
  requestBudgetMs: number;
  /** Дневной лимит расходов на Claude (DAILY_BUDGET_USD, DEVICE_DAILY_BUDGET_USD, BUDGET_ECONOMY_AT). */
  budget: BudgetLimits;
  /** Ключ сводки аналитики (STATS_KEY): пусто — GET /v1/stats/summary отвечает 404. */
  statsKey: string;
}

/** Корректура: для каких видов запросов и сколько ждать ответа корректора. */
export interface ProofreadConfig {
  kinds: TaskKind[];
  timeoutMs: number;
}

/** Виды запросов, у которых есть корректура (тексты рассказчика для игрока). */
export const PROOFREAD_KINDS: readonly TaskKind[] = [
  "event", "turing", "recap", "ending", "chronicle", "contact", "rival_move", "hub", "news_scene",
];

/**
 * Корректура по умолчанию — где она в замере (2026-12-07, 16 текстов) исправила
 * все 8 ошибок падежа и согласования без лишних правок: длинные тексты карточек,
 * «Тест Тьюринга», итог цикла и концовка. Короткие реплики — по желанию.
 */
export const DEFAULT_PROOFREAD_KINDS: readonly TaskKind[] = ["event", "turing", "recap", "ending"];

/**
 * PROOFREAD: пусто или `on` — виды по умолчанию; `off`/`0` — выключено; `all` —
 * все виды из PROOFREAD_KINDS; список через запятую (`turing,ending`) — только они.
 */
export function parseProofread(raw: string | undefined): TaskKind[] {
  const v = raw?.trim().toLowerCase() ?? "";
  if (v === "" || v === "on" || v === "1" || v === "true" || v === "yes") return [...DEFAULT_PROOFREAD_KINDS];
  if (v === "off" || v === "0" || v === "false" || v === "no") return [];
  if (v === "all") return [...PROOFREAD_KINDS];
  const want = new Set(v.split(",").map((s) => s.trim()));
  return PROOFREAD_KINDS.filter((k) => want.has(k));
}

export type TrustProxy = boolean | string[];

/**
 * TRUST_PROXY: пусто, `0`, `false` — не доверять (по умолчанию); `1`, `true` —
 * доверять любому прокси; список адресов или подсетей через запятую
 * (`127.0.0.1,10.0.0.0/8`) — доверять только им. Это безопаснее, чем `true`.
 */
export function parseTrustProxy(raw: string | undefined): TrustProxy {
  const v = raw?.trim().toLowerCase() ?? "";
  if (v === "" || v === "0" || v === "false" || v === "no" || v === "off") return false;
  if (v === "1" || v === "true" || v === "yes" || v === "on") return true;
  if (/^\d+$/.test(v)) return false; // число звеньев не поддерживаем — не доверяем
  const list = v.split(",").map((s) => s.trim()).filter(Boolean);
  return list.length > 0 ? list : false;
}

export function loadConfig(): Config {
  return {
    model: process.env.CLAUDE_MODEL?.trim() || "claude-sonnet-5-5",
    taskModels: taskModels(),
    port: int("PORT", 8787),
    host: process.env.HOST?.trim() || "0.0.0.0",
    timeoutMs: int("CLAUDE_TIMEOUT_MS", 25_000),
    ratePerMinute: int("RATE_LIMIT_PER_MINUTE", 20),
    ratePerDay: int("RATE_LIMIT_PER_DAY", 400),
    dbPath: process.env.DB_PATH?.trim() || "./data/voskhod.sqlite",
    newsAutoRefresh: process.env.NEWS_AUTO_REFRESH !== "0",
    logLevel: process.env.LOG_LEVEL?.trim() || "info",
    openRouterKey: process.env.OPENROUTER_API_KEY?.trim() || "",
    voiceCacheDir: process.env.VOICE_CACHE_DIR?.trim() || "./data/voice",
    voicePerMinute: int("VOICE_PER_MINUTE", 6),
    voicePerDay: int("VOICE_PER_DAY", 60),
    voiceIpPerMinute: int("VOICE_IP_PER_MINUTE", 6),
    voiceIpPerDay: int("VOICE_IP_PER_DAY", 120),
    voiceCacheMaxFiles: int("VOICE_CACHE_MAX_FILES", 3000),
    voiceCacheMaxBytes: int("VOICE_CACHE_MAX_MB", 300) * 1024 * 1024,
    trustProxy: parseTrustProxy(process.env.TRUST_PROXY),
    proofread: { kinds: parseProofread(process.env.PROOFREAD), timeoutMs: int("PROOFREAD_TIMEOUT_MS", 5_000) },
    // клиент ждёт 30 с; запас на сеть
    requestBudgetMs: int("REQUEST_BUDGET_MS", 28_000),
    statsKey: process.env.STATS_KEY?.trim() ?? "",
    budget: {
      dailyUsd: num("DAILY_BUDGET_USD", 20),
      deviceDailyUsd: num("DEVICE_DAILY_BUDGET_USD", 2),
      economyAt: Math.min(1, num("BUDGET_ECONOMY_AT", 0.8)),
    },
  };
}

/**
 * Модели по умолчанию: все тексты пишет Sonnet 5.5 (CLAUDE_MODEL). Haiku 5.5
 * в замерах (bench, 2026-12-05) была в 20–45 раз дешевле, но чаще повторялась
 * и ошибалась в грамматике — решено держать единое качество на Sonnet.
 * Отдельные виды можно переключить через CLAUDE_MODEL_<ВИД>.
 */
export const DEFAULT_TASK_MODELS: Partial<Record<TaskKind, string>> = {};

/** CLAUDE_MODEL_<ВИД> → модель для вида запроса (например, CLAUDE_MODEL_AGENT_BIO). */
function taskModels(): Partial<Record<TaskKind, string>> {
  const out: Partial<Record<TaskKind, string>> = { ...DEFAULT_TASK_MODELS };
  for (const kind of TASK_KINDS) {
    const value = process.env[`CLAUDE_MODEL_${kind.toUpperCase()}`]?.trim();
    if (value) out[kind] = value;
  }
  return out;
}
