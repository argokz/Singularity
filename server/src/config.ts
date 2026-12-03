// Настройки сервера из переменных окружения.

function int(name: string, fallback: number): number {
  const raw = process.env[name];
  if (raw === undefined || raw.trim() === "") return fallback;
  const n = Number.parseInt(raw, 10);
  return Number.isFinite(n) && n > 0 ? n : fallback;
}

export interface Config {
  model: string;
  port: number;
  host: string;
  timeoutMs: number;
  ratePerMinute: number;
  ratePerDay: number;
  dbPath: string;
  newsAutoRefresh: boolean;
  logLevel: string;
}

export function loadConfig(): Config {
  return {
    model: process.env.CLAUDE_MODEL?.trim() || "claude-opus-5-5",
    port: int("PORT", 8787),
    host: process.env.HOST?.trim() || "0.0.0.0",
    timeoutMs: int("CLAUDE_TIMEOUT_MS", 12_000),
    ratePerMinute: int("RATE_LIMIT_PER_MINUTE", 20),
    ratePerDay: int("RATE_LIMIT_PER_DAY", 400),
    dbPath: process.env.DB_PATH?.trim() || "./data/voskhod.sqlite",
    newsAutoRefresh: process.env.NEWS_AUTO_REFRESH !== "0",
    logLevel: process.env.LOG_LEVEL?.trim() || "info",
  };
}
