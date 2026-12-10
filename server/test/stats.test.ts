import type { FastifyInstance } from "fastify";
import { afterEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { NewsStore } from "../src/db.js";
import { RateLimiter } from "../src/rateLimit.js";
import { summarize, type RunStats } from "../src/stats.js";
import { DEVICE, fakeClaude, json } from "./helpers.js";

let app: FastifyInstance | undefined;
let store: NewsStore | undefined;
afterEach(async () => {
  await app?.close();
  store?.close();
  store = undefined;
  app = undefined;
});

const KEY = "test-stats-key-123";

function makeApp(opts: { key?: string; statsLimiter?: RateLimiter } = {}) {
  store = new NewsStore(":memory:");
  app = buildApp({
    claude: fakeClaude(() => json({})).claude,
    store,
    limiter: new RateLimiter({ perMinute: 1000, perDay: 10_000 }),
    timeoutMs: 1000,
    model: "claude-opus-5-5",
    logLevel: "silent",
    ...(opts.key ? { statsKey: opts.key } : {}),
    ...(opts.statsLimiter ? { statsLimiter: opts.statsLimiter } : {}),
  });
  return app;
}

const RUN: RunStats = {
  v: 1,
  app: "1.0.0+1",
  lang: "ru",
  difficulty: "architect",
  protocol: 0,
  campaign: true,
  daily: false,
  status: "lost",
  reason: "eraFailed",
  era: "garage",
  chapter: 2,
  goal: "garage_home",
  goal_progress: 0.6,
  days: 41,
  habit: "cunning",
  ending: "",
  decided: { story: 10, campaign: 3 },
  missed: { story: 2 },
};

// клиент шлёт сводку без x-device-id
const send = (a: FastifyInstance, body: unknown, headers: Record<string, string> = {}) =>
  a.inject({ method: "POST", url: "/v1/stats/run", payload: body as object, headers });

describe("аналитика без личных данных", () => {
  it("принимает сводку и хранит только день и поля сводки", async () => {
    const a = makeApp({ key: KEY });
    const r = await send(a, RUN);
    expect(r.statusCode).toBe(200);
    const rows = store!.statsSince("2000-01-01");
    expect(rows).toHaveLength(1);
    const saved = JSON.parse(rows[0]!) as Record<string, unknown>;
    expect(saved).toEqual(RUN);
  });

  it("устройство не нужно, а если пришло — в базу не попадает", async () => {
    const a = makeApp();
    expect((await send(a, RUN, DEVICE)).statusCode).toBe(200);
    expect(store!.statsSince("2000-01-01")[0]).not.toContain(DEVICE["x-device-id"]);
  });

  it("отклоняет лишние поля и свободный текст", async () => {
    const a = makeApp();
    expect((await send(a, { ...RUN, name: "Вася" })).statusCode).toBe(400);
    expect((await send(a, { ...RUN, goal: "Привет, мир" })).statusCode).toBe(400);
    expect((await send(a, { ...RUN, decided: { secret: 1 } })).statusCode).toBe(400);
    expect((await send(a, { ...RUN, days: -1 })).statusCode).toBe(400);
    expect(store!.statsSince("2000-01-01")).toHaveLength(0);
  });

  it("лимит отправки по IP", async () => {
    const a = makeApp({ statsLimiter: new RateLimiter({ perMinute: 2, perDay: 10 }) });
    expect((await send(a, RUN)).statusCode).toBe(200);
    expect((await send(a, RUN)).statusCode).toBe(200);
    expect((await send(a, RUN)).statusCode).toBe(429);
  });

  it("сводка только с ключом; без STATS_KEY её нет", async () => {
    const closed = makeApp();
    await send(closed, RUN);
    expect((await closed.inject({ method: "GET", url: "/v1/stats/summary" })).statusCode).toBe(404);
    await closed.close();
    store!.close();

    const a = makeApp({ key: KEY });
    await send(a, RUN);
    await send(a, { ...RUN, status: "won", reason: "none", era: "singularity", days: 200, ending: "shadow", missed: {} });
    expect((await a.inject({ method: "GET", url: "/v1/stats/summary", headers: { "x-stats-key": "wrong" } })).statusCode).toBe(404);
    const r = await a.inject({ method: "GET", url: "/v1/stats/summary?days=7", headers: { "x-stats-key": KEY } });
    expect(r.statusCode).toBe(200);
    const s = r.json() as ReturnType<typeof summarize> & { days: number };
    expect(s.days).toBe(7);
    expect(s.runs).toBe(2);
    expect(s.by_difficulty.architect).toMatchObject({ runs: 2, wins: 1, win_rate: 50, avg_days: 121 });
    expect(s.by_difficulty.architect!.lost_at).toEqual({ "garage/garage_home": 1 });
    expect(s.endings).toEqual({ shadow: 1 });
    // 2 пропуска на 20 решённых карточек: 2 / 22
    expect(s.cards.missed_percent.story).toBe(9.1);
  });

  it("старые сводки удаляются", () => {
    store = new NewsStore(":memory:");
    store.statsAdd("2020-01-01", "{}", 365, new Date("2020-01-01T12:00:00Z"));
    store.statsAdd("2021-06-01", "{}", 365, new Date("2021-06-01T12:00:00Z"));
    expect(store.statsSince("2000-01-01")).toHaveLength(1);
  });

  it("«Мир дня» не смешивается с обычными партиями", () => {
    const s = summarize([RUN, { ...RUN, daily: true }]);
    expect(s.runs).toBe(2);
    expect(s.daily_runs).toBe(1);
    expect(s.by_difficulty.architect!.runs).toBe(1);
  });
});
