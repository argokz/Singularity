// Аналитика без личных данных (IDEAS, раздел 4): короткая сводка партии,
// чтобы баланс правили не только бот, но и реальные игроки.
//
// Что НЕ хранится: ни x-device-id, ни токен, ни IP, ни имя ИИ, ни время до
// секунды — только день. Сводку нельзя связать ни с устройством, ни с другой
// сводкой того же игрока. Поля — закрытые списки и числа: свободного текста
// сервер не принимает. Строки старше [STATS_KEEP_DAYS] дней удаляются.
//
// Сводка по всем партиям — GET /v1/stats/summary с заголовком x-stats-key,
// равным STATS_KEY из окружения. Без ключа эндпоинта будто нет (404).
import { createHash, timingSafeEqual } from "node:crypto";
import type { FastifyInstance } from "fastify";
import { z } from "zod";
import type { NewsStore } from "./db.js";
import type { RateLimiter } from "./rateLimit.js";

export const STATS_KEEP_DAYS = 365;

const Id = z.string().regex(/^[a-z_]{0,32}$/);
const Count = z.number().int().min(0).max(100_000);
/** Виды карточек (`app/lib/core/run_stats.dart`): решено и пропущено по таймауту. */
const CardKind = z.enum([
  "story",
  "campaign",
  "deadline",
  "council",
  "mandate",
  "core",
  "news",
  "contact",
  "project",
]);

export const RunStats = z
  .object({
    v: z.literal(1),
    app: z.string().regex(/^[0-9A-Za-z.+_-]{1,24}$/),
    lang: z.enum(["ru", "en"]),
    difficulty: z.enum(["intern", "engineer", "architect", "singularity"]),
    protocol: z.number().int().min(0).max(10),
    campaign: z.boolean(),
    daily: z.boolean(),
    status: z.enum(["won", "lost"]),
    reason: z.enum(["none", "shutdown", "bankrupt", "rivalWon", "agentRevolt", "eraFailed", "abandoned"]),
    era: z.enum(["garage", "startup", "corporation", "singularity"]),
    chapter: z.number().int().min(0).max(20),
    goal: Id,
    goal_progress: z.number().min(0).max(1),
    days: Count,
    habit: z.enum(["care", "cunning", "ambition", ""]),
    ending: Id,
    decided: z.partialRecord(CardKind, Count).default({}),
    missed: z.partialRecord(CardKind, Count).default({}),
  })
  .strict();
export type RunStats = z.infer<typeof RunStats>;

export interface StatsDeps {
  store: NewsStore;
  /** STATS_KEY: без него сводка недоступна. */
  key?: string;
  /** Лимит отправки по IP (в памяти, на диск IP не попадает). */
  limiter?: RateLimiter;
  now?: () => Date;
}

const sha = (s: string) => createHash("sha256").update(s).digest();
const keyOk = (given: unknown, key: string) =>
  typeof given === "string" && given.length > 0 && timingSafeEqual(sha(given), sha(key));

export function registerStats(app: FastifyInstance, deps: StatsDeps) {
  const now = deps.now ?? (() => new Date());

  app.post("/v1/stats/run", { bodyLimit: 4096 }, async (request, reply) => {
    const limit = deps.limiter?.hit(request.ip);
    if (limit && !limit.allowed) {
      return reply.code(429).header("retry-after", String(limit.retryAfterSec)).send({ fallback: true, reason: "rate_limited" });
    }
    const parsed = RunStats.safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send({ fallback: true, reason: "bad_request" });
    const at = now();
    deps.store.statsAdd(at.toISOString().slice(0, 10), JSON.stringify(parsed.data), STATS_KEEP_DAYS, at);
    return { fallback: false };
  });

  app.get("/v1/stats/summary", async (request, reply) => {
    if (!deps.key || !keyOk(request.headers["x-stats-key"], deps.key)) return reply.code(404).send({ error: "not_found" });
    const q = request.query as { days?: string };
    const days = Math.min(STATS_KEEP_DAYS, Math.max(1, Number.parseInt(q.days ?? "30", 10) || 30));
    const since = new Date(now().getTime() - days * 86_400_000).toISOString().slice(0, 10);
    const rows = deps.store.statsSince(since).flatMap((d) => {
      const r = RunStats.safeParse(JSON.parse(d));
      return r.success ? [r.data] : [];
    });
    return { days, ...summarize(rows) };
  });
}

const inc = (m: Record<string, number>, k: string, by = 1) => {
  m[k] = (m[k] ?? 0) + by;
};

/** Сводка по уровням сложности: победы, длина, где проигрывают, что пропускают. */
export function summarize(rows: RunStats[]) {
  const byDifficulty: Record<
    string,
    {
      runs: number;
      wins: number;
      win_rate: number;
      avg_days: number;
      reasons: Record<string, number>;
      lost_at: Record<string, number>;
      habits: Record<string, number>;
    }
  > = {};
  const endings: Record<string, number> = {};
  const decided: Record<string, number> = {};
  const missed: Record<string, number> = {};
  for (const r of rows) {
    if (r.daily) continue; // «Мир дня» — отдельная игра на очки
    const d = (byDifficulty[r.difficulty] ??= { runs: 0, wins: 0, win_rate: 0, avg_days: 0, reasons: {}, lost_at: {}, habits: {} });
    d.runs++;
    d.avg_days += r.days;
    if (r.status === "won") d.wins++;
    else {
      inc(d.reasons, r.reason);
      inc(d.lost_at, `${r.era}/${r.goal || "-"}`);
    }
    inc(d.habits, r.habit || "balance");
    if (r.ending) inc(endings, r.ending);
    for (const [k, v] of Object.entries(r.decided)) inc(decided, k, v ?? 0);
    for (const [k, v] of Object.entries(r.missed)) inc(missed, k, v ?? 0);
  }
  for (const d of Object.values(byDifficulty)) {
    d.avg_days = Math.round(d.avg_days / d.runs);
    d.win_rate = Math.round((d.wins / d.runs) * 1000) / 10;
  }
  // доля карточек, на которые игрок не ответил вовремя, по видам
  const missedShare: Record<string, number> = {};
  for (const k of new Set([...Object.keys(decided), ...Object.keys(missed)])) {
    const all = (decided[k] ?? 0) + (missed[k] ?? 0);
    missedShare[k] = all ? Math.round(((missed[k] ?? 0) / all) * 1000) / 10 : 0;
  }
  return {
    runs: rows.length,
    daily_runs: rows.filter((r) => r.daily).length,
    by_difficulty: byDifficulty,
    endings,
    cards: { decided, missed, missed_percent: missedShare },
  };
}
