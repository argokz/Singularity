// Цены Claude API и стоимость ответа — для дневного лимита расходов и замеров.
import type { UsageRecord } from "./claude.js";

/** Цены за 1 млн токенов, USD (первая сторона, ноябрь 2026). */
export interface Price {
  input: number;
  output: number;
  cacheRead: number;
}

export const PRICES: Record<string, Price> = {
  "claude-fable-5-2": { input: 8, output: 40, cacheRead: 0.2 },
  "claude-opus-5-5": { input: 4, output: 20, cacheRead: 0.2 },
  "claude-opus-5": { input: 5, output: 25, cacheRead: 0.5 },
  "claude-opus-4-8": { input: 5, output: 25, cacheRead: 0.5 },
  "claude-sonnet-5-5": { input: 2, output: 10, cacheRead: 0.1 },
  "claude-sonnet-5": { input: 2, output: 10, cacheRead: 0.2 },
  "claude-haiku-5-5": { input: 0.1, output: 0.5, cacheRead: 0.01 },
};

/** Неизвестная модель считается по самой дорогой цене: лимит лучше переоценить. */
const UNKNOWN: Price = { input: 10, output: 50, cacheRead: 1 };

/** Запись в кэш на 5 минут — ×1.25 к цене входа. */
const CACHE_WRITE_FACTOR = 1.25;

/** Веб-поиск: $10 за 1000 запросов. */
export const WEB_SEARCH_USD = 0.01;

export function priceOf(model: string): Price {
  // самый длинный подходящий префикс: «claude-opus-5-5» раньше «claude-opus-5»
  let best: string | undefined;
  for (const k of Object.keys(PRICES)) {
    if (model.startsWith(k) && (!best || k.length > best.length)) best = k;
  }
  return best ? PRICES[best]! : UNKNOWN;
}

/** Стоимость одного ответа в долларах. */
export function costOf(u: UsageRecord): number {
  const p = priceOf(u.model);
  const tokens =
    u.inputTokens * p.input +
    u.cacheWriteTokens * p.input * CACHE_WRITE_FACTOR +
    u.cacheReadTokens * p.cacheRead +
    u.outputTokens * p.output;
  return tokens / 1_000_000 + (u.webSearchRequests ?? 0) * WEB_SEARCH_USD;
}
