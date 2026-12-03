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
  BetaTextBlockParam,
  BetaToolUnion,
} from "@anthropic-ai/sdk/resources/beta/messages/messages";
import { betaZodOutputFormat } from "@anthropic-ai/sdk/helpers/beta/zod";
import type { z } from "zod";
import { LORE_AND_RULES } from "./prompts.js";

export const FALLBACK_BETA = "server-side-fallback-2026-07-01";

/** Минимальный интерфейс клиента: в тестах подменяется заглушкой. */
export interface ClaudeClient {
  beta: {
    messages: {
      create(params: Anthropic.Beta.MessageCreateParamsNonStreaming, options?: Anthropic.RequestOptions): PromiseLike<BetaMessage>;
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
  | "connection";

export type ClaudeFailure = { ok: false; reason: FailReason; status: number; retryAfter?: string; detail?: string };
export type ClaudeSuccess<T> = { ok: true; data: T; model: string; servedByFallbackModel: boolean };
export type ClaudeResult<T> = ClaudeSuccess<T> | ClaudeFailure;

export interface StructuredRequest<T> {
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
}

export type OutputFormat<T> = ReturnType<typeof betaZodOutputFormat<z.ZodType<T>>>;

/** Собирает формат один раз на схему: JSON Schema не пересчитывается на каждый запрос. */
export function outputFormat<T>(schema: z.ZodType<T>): OutputFormat<T> {
  return betaZodOutputFormat(schema);
}

/** Система: общий лор (кэш) + промпт задачи (кэш). Ничего изменчивого. */
export function systemBlocks(task: string): BetaTextBlockParam[] {
  return [
    { type: "text", text: LORE_AND_RULES, cache_control: { type: "ephemeral" } },
    { type: "text", text: task, cache_control: { type: "ephemeral" } },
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
  ) {}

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

  private send(
    req: Omit<StructuredRequest<unknown>, "format"> & { format?: OutputFormat<unknown> },
    messages: BetaMessageParam[],
  ): PromiseLike<BetaMessage> {
    return this.client.beta.messages.create(
      {
        model: this.model,
        max_tokens: req.maxTokens ?? 8_000,
        betas: [FALLBACK_BETA],
        fallbacks: "default",
        system: systemBlocks(req.task),
        messages,
        output_config: { effort: req.effort, ...(req.format ? { format: req.format } : {}) },
        ...(req.tools ? { tools: req.tools } : {}),
      },
      { timeout: req.timeoutMs, maxRetries: 0 },
    );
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
