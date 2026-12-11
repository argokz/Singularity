// Обёртка над Claude API: структурированный ответ, prompt caching,
// серверный fallback по отказу и разбор ошибок SDK по типам.
//
// Почему beta.messages.create, а не messages.parse:
// - `fallbacks: "default"` есть только в beta-API (заголовок
//   server-side-fallback-2026-07-01); обычный `client.messages.parse` с
//   `zodOutputFormat` этот параметр не принимает.
// - `client.beta.messages.parse` принимает `fallbacks`, но разбирает КАЖДЫЙ
//   текстовый блок. Если первая модель отказала посреди ответа, в content
//   остаётся её недописанный JSON перед блоком `fallback`, parse бросает
//   AnthropicError и теряет удачный ответ запасной модели.
// Поэтому: `betaZodOutputFormat` (beta-версия `zodOutputFormat`, та же схема
// из zod) в `output_config.format` + `beta.messages.create`, а разбираем сами
// только текст ПОСЛЕ последнего блока `fallback` через `format.parse()`
// из SDK (это тот же zod safeParse, что делает parse()).
import Anthropic from "@anthropic-ai/sdk";
import type {
  BetaContentBlock,
  BetaMessage,
  BetaMessageParam,
  BetaRawMessageStreamEvent,
  BetaTextBlockParam,
  BetaToolUnion,
} from "@anthropic-ai/sdk/resources/beta/messages/messages";
import { betaZodOutputFormat } from "@anthropic-ai/sdk/helpers/beta/zod";
import type { z } from "zod";
import { LANG_EN, LORE_AND_RULES } from "./prompts.js";

/** Язык текстов для игрока. */
export type Lang = "ru" | "en";

export const FALLBACK_BETA = "server-side-fallback-2026-07-01";

/** Поток ответа: снимок сообщения после каждого события и итоговое сообщение. */
export interface MessageStreamLike {
  on(event: "streamEvent", listener: (event: BetaRawMessageStreamEvent, snapshot: BetaMessage) => void): unknown;
  finalMessage(): Promise<BetaMessage>;
}

/** Минимальный интерфейс клиента: в тестах подменяется заглушкой. */
export interface ClaudeClient {
  beta: {
    messages: {
      create(params: Anthropic.Beta.MessageCreateParamsNonStreaming, options?: Anthropic.RequestOptions): PromiseLike<BetaMessage>;
      /** Потоковый ответ (есть у настоящего SDK; заглушки тестов могут его не давать). */
      stream?(params: Anthropic.Beta.MessageCreateParamsNonStreaming, options?: Anthropic.RequestOptions): MessageStreamLike;
    };
  };
}

export type Effort = "low" | "medium" | "high";

export type FailReason =
  | "refusal"
  | "timeout"
  | "max_tokens"
  | "invalid_output"
  | "safety_filter"
  | "duplicate"
  | "upstream_rate_limit"
  | "upstream_overloaded"
  | "upstream_auth"
  | "upstream_error"
  | "connection"
  | "budget";

export type ClaudeFailure = { ok: false; reason: FailReason; status: number; retryAfter?: string; detail?: string };
export type ClaudeSuccess<T> = { ok: true; data: T; model: string; servedByFallbackModel: boolean };
export type ClaudeResult<T> = ClaudeSuccess<T> | ClaudeFailure;

/** Вид запроса: по нему выбирается модель (см. config.ts → CLAUDE_MODEL_*). */
export type TaskKind =
  | "event"
  | "agent_bio"
  | "rival_move"
  | "turing"
  | "contact"
  | "news_scene"
  | "chronicle"
  | "ending"
  | "news_research"
  | "news_parody"
  | "recap"
  | "hub";

export const TASK_KINDS: readonly TaskKind[] = [
  "event",
  "agent_bio",
  "rival_move",
  "turing",
  "contact",
  "news_scene",
  "chronicle",
  "ending",
  "news_research",
  "news_parody",
  "recap",
  "hub",
];

/** Расход токенов одного ответа (для учёта стоимости). */
export interface UsageRecord {
  kind?: TaskKind;
  model: string;
  inputTokens: number;
  outputTokens: number;
  cacheReadTokens: number;
  cacheWriteTokens: number;
  /** Запросы веб-поиска (оплачиваются отдельно). */
  webSearchRequests?: number;
}

/**
 * Расход ответа по попыткам. При запасной модели верхний `usage` описывает
 * только последнюю попытку, а `usage.iterations` — каждую: считаем по ним.
 */
export function usageRecords(message: BetaMessage, requestedModel: string, kind?: TaskKind): UsageRecord[] {
  const u = message.usage;
  if (!u) return [];
  const base = kind ? { kind } : {};
  const searches = u.server_tool_use?.web_search_requests ?? 0;
  const iterations = (u.iterations ?? []).filter(
    (it): it is Extract<typeof it, { input_tokens: number }> => "input_tokens" in it && "output_tokens" in it,
  );
  const records: UsageRecord[] = iterations.length
    ? iterations.map((it) => ({
        ...base,
        model: ("model" in it && it.model) || message.model || requestedModel,
        inputTokens: it.input_tokens ?? 0,
        outputTokens: it.output_tokens ?? 0,
        cacheReadTokens: it.cache_read_input_tokens ?? 0,
        cacheWriteTokens: it.cache_creation_input_tokens ?? 0,
      }))
    : [
        {
          ...base,
          model: message.model || requestedModel,
          inputTokens: u.input_tokens ?? 0,
          outputTokens: u.output_tokens ?? 0,
          cacheReadTokens: u.cache_read_input_tokens ?? 0,
          cacheWriteTokens: u.cache_creation_input_tokens ?? 0,
        },
      ];
  if (searches > 0) records[0] = { ...records[0]!, webSearchRequests: searches };
  return records;
}

/** У Haiku нет серверного запасного переключения при отказе: `fallbacks` ей не отправляем. */
export function supportsServerFallback(model: string): boolean {
  return !model.startsWith("claude-haiku");
}

export interface StructuredRequest<T> {
  /** Вид запроса: выбирает модель. Без него — модель по умолчанию. */
  kind?: TaskKind;
  /** Промпт задачи (неизменный, из prompts.ts). */
  task: string;
  /** Данные конкретного запроса. */
  user: string;
  /** Предсобранный формат из `outputFormat()`. */
  format: OutputFormat<T>;
  effort: Effort;
  maxTokens?: number;
  timeoutMs: number;
  tools?: BetaToolUnion[];
  /** Отмена извне: игрок отключился — запрос к API обрывается. */
  signal?: AbortSignal;
  /**
   * Текст ответа по мере генерации (весь, а не приращение; после отказа
   * основной модели — только текст запасной). Есть — запрос идёт потоком.
   */
  onText?: (text: string) => void;
}

export type OutputFormat<T> = ReturnType<typeof betaZodOutputFormat<z.ZodType<T>>>;

/** Собирает формат один раз на схему: JSON Schema не пересчитывается на каждый запрос. */
export function outputFormat<T>(schema: z.ZodType<T>): OutputFormat<T> {
  return betaZodOutputFormat(schema);
}

/** Система: общий лор (кэш) + промпт задачи (кэш). Ничего изменчивого. */
export function systemBlocks(task: string, lang: Lang = "ru"): BetaTextBlockParam[] {
  return [
    { type: "text", text: LORE_AND_RULES, cache_control: { type: "ephemeral" } },
    { type: "text", text: task, cache_control: { type: "ephemeral" } },
    ...(lang === "en" ? [{ type: "text" as const, text: LANG_EN, cache_control: { type: "ephemeral" as const } }] : []),
  ];
}

/** Текст ответа после последнего блока `fallback` (то, что дописала модель, которая не отказала). */
export function finalText(content: BetaContentBlock[]): string {
  let start = 0;
  content.forEach((block, i) => {
    if (block.type === "fallback") start = i + 1;
  });
  return content
    .slice(start)
    .filter((b): b is Extract<BetaContentBlock, { type: "text" }> => b.type === "text")
    .map((b) => b.text)
    .join("");
}

/** Разбор ошибок по классам SDK. Порядок: от частного к общему. */
export function classifyError(err: unknown): ClaudeFailure {
  if (err instanceof Anthropic.APIConnectionTimeoutError) return { ok: false, reason: "timeout", status: 200 };
  if (err instanceof Anthropic.APIUserAbortError) return { ok: false, reason: "timeout", status: 200 };
  if (err instanceof Anthropic.APIConnectionError) return { ok: false, reason: "connection", status: 503 };
  if (err instanceof Anthropic.RateLimitError) {
    const retryAfter = err.headers?.get("retry-after") ?? undefined;
    return { ok: false, reason: "upstream_rate_limit", status: 429, ...(retryAfter ? { retryAfter } : {}) };
  }
  if (err instanceof Anthropic.AuthenticationError || err instanceof Anthropic.PermissionDeniedError) {
    return { ok: false, reason: "upstream_auth", status: 503 };
  }
  if (err instanceof Anthropic.InternalServerError) {
    // сюда же попадают OverloadedError и ServiceUnavailableError (наследники)
    return { ok: false, reason: "upstream_overloaded", status: 503 };
  }
  if (err instanceof Anthropic.APIError) {
    // 408 — API не дождалось запроса; 409 — конфликт, временный: оба повторяемы.
    if (err.status === 408) return { ok: false, reason: "timeout", status: 200 };
    if (err.status === 409) return { ok: false, reason: "upstream_overloaded", status: 503 };
    // 413 — слишком большой запрос, 422 — API не приняло параметры: это не вина клиента
    // и повтор не поможет — отдаём 502 с понятной пометкой для логов.
    if (err.status === 413) return { ok: false, reason: "upstream_error", status: 502, detail: "413 request too large" };
    if (err.status === 422) return { ok: false, reason: "upstream_error", status: 502, detail: `422 ${err.message}` };
    // BadRequest, NotFound (неверная модель) и прочее: ошибка конфигурации сервера
    return { ok: false, reason: "upstream_error", status: 502, detail: `${err.status ?? ""} ${err.message}`.trim() };
  }
  if (err instanceof Anthropic.AnthropicError) {
    return { ok: false, reason: "invalid_output", status: 200, detail: err.message };
  }
  return { ok: false, reason: "upstream_error", status: 502, detail: err instanceof Error ? err.message : String(err) };
}

export function servedByFallback(message: BetaMessage): boolean {
  if (message.content.some((b) => b.type === "fallback")) return true;
  return (message.usage?.iterations ?? []).some((it) => it.type === "fallback_message");
}

export class Claude {
  constructor(
    private readonly client: ClaudeClient,
    private readonly model: string,
    /** Модели для отдельных видов запросов (иначе — [model]). */
    private readonly overrides: Partial<Record<TaskKind, string>> = {},
    /** Вызывается после каждого ответа модели — учёт токенов. */
    private readonly onUsage?: (usage: UsageRecord) => void,
    /** Язык текстов для игрока (английская версия — отдельный блок промпта). */
    readonly lang: Lang = "ru",
  ) {}

  /** Тот же клиент, но тексты для игрока — на языке [lang]. */
  withLang(lang: Lang): Claude {
    return lang === this.lang ? this : new Claude(this.client, this.model, this.overrides, this.onUsage, lang);
  }

  /** Та же модель и клиент, но расход каждого ответа ещё и в [onUsage] (учёт по устройству). */
  withUsage(onUsage: (usage: UsageRecord) => void): Claude {
    const parent = this.onUsage;
    return new Claude(
      this.client,
      this.model,
      this.overrides,
      (u) => {
        parent?.(u);
        onUsage(u);
      },
      this.lang,
    );
  }

  /** Какая модель обслуживает вид запроса. */
  modelFor(kind?: TaskKind): string {
    return (kind && this.overrides[kind]) || this.model;
  }

  /** Один запрос со структурированным ответом. Никогда не бросает исключений. */
  async structured<T>(req: StructuredRequest<T>): Promise<ClaudeResult<T>> {
    const messages: BetaMessageParam[] = [{ role: "user", content: req.user }];
    let message: BetaMessage;
    try {
      message = await this.send(req, messages);
      // Серверные инструменты (веб-поиск) могут поставить ход на паузу.
      for (let i = 0; i < 3 && message.stop_reason === "pause_turn"; i++) {
        messages.push({ role: "assistant", content: message.content });
        message = await this.send(req, messages);
      }
    } catch (err) {
      return classifyError(err);
    }
    return this.read(message, req.format);
  }

  /** Запрос без формата ответа (свободный текст) — для шага веб-поиска. */
  async text(req: Omit<StructuredRequest<string>, "format">): Promise<ClaudeResult<string>> {
    const messages: BetaMessageParam[] = [{ role: "user", content: req.user }];
    let message: BetaMessage;
    try {
      message = await this.send(req, messages);
      for (let i = 0; i < 5 && message.stop_reason === "pause_turn"; i++) {
        messages.push({ role: "assistant", content: message.content });
        message = await this.send(req, messages);
      }
    } catch (err) {
      return classifyError(err);
    }
    if (message.stop_reason === "refusal") return { ok: false, reason: "refusal", status: 200 };
    if (message.stop_reason === "pause_turn") return { ok: false, reason: "timeout", status: 200 };
    return { ok: true, data: finalText(message.content), model: message.model, servedByFallbackModel: servedByFallback(message) };
  }

  private async send(
    req: Omit<StructuredRequest<unknown>, "format"> & { format?: OutputFormat<unknown> },
    messages: BetaMessageParam[],
  ): Promise<BetaMessage> {
    const model = this.modelFor(req.kind);
    const fallback = supportsServerFallback(model);
    const params: Anthropic.Beta.MessageCreateParamsNonStreaming = {
      model,
      max_tokens: req.maxTokens ?? 8_000,
      ...(fallback ? { betas: [FALLBACK_BETA], fallbacks: "default" as const } : {}),
      system: systemBlocks(req.task, this.lang),
      messages,
      output_config: { effort: req.effort, ...(req.format ? { format: req.format } : {}) },
      ...(req.tools ? { tools: req.tools } : {}),
    };
    const options: Anthropic.RequestOptions = { timeout: req.timeoutMs, maxRetries: 0, ...(req.signal ? { signal: req.signal } : {}) };
    const onText = req.onText;
    const streamFn = this.client.beta.messages.stream;
    let message: BetaMessage;
    if (onText && streamFn) {
      const stream = streamFn.call(this.client.beta.messages, params, options);
      stream.on("streamEvent", (event, snapshot) => {
        // Текст после последнего блока `fallback`: при отказе посреди ответа
        // недописанное основной моделью не показываем.
        if (event.type === "content_block_delta" || event.type === "content_block_start") onText(finalText(snapshot.content));
      });
      message = await stream.finalMessage();
    } else {
      message = await this.client.beta.messages.create(params, options);
    }
    if (this.onUsage) for (const u of usageRecords(message, model, req.kind)) this.onUsage(u);
    return message;
  }

  private read<T>(message: BetaMessage, format: OutputFormat<T>): ClaudeResult<T> {
    // Проверяем stop_reason до чтения content.
    if (message.stop_reason === "refusal") return { ok: false, reason: "refusal", status: 200 };
    if (message.stop_reason === "max_tokens") return { ok: false, reason: "max_tokens", status: 200 };
    if (message.stop_reason === "pause_turn") return { ok: false, reason: "timeout", status: 200 };
    const text = finalText(message.content);
    try {
      const data = format.parse(text) as T;
      return { ok: true, data, model: message.model, servedByFallbackModel: servedByFallback(message) };
    } catch (err) {
      return {
        ok: false,
        reason: "invalid_output",
        status: 200,
        detail: err instanceof Error ? err.message.slice(0, 300) : "parse error",
      };
    }
  }
}
