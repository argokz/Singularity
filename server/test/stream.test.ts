import type { FastifyInstance } from "fastify";
import { afterEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { SpendBudget } from "../src/budget.js";
import { usageRecords } from "../src/claude.js";
import { NewsStore } from "../src/db.js";
import { costOf } from "../src/pricing.js";
import { RateLimiter } from "../src/rateLimit.js";
import { streamPreview } from "../src/story.js";
import { DEVICE, type Responder, fakeClaude, fakeStreamingClaude, json, message } from "./helpers.js";

const TURING = {
  judge_name: "Зинаида Петровна",
  judge_persona: "Бабушка-программистка",
  question: "Что было у тебя сегодня на завтрак и почему именно это?",
  options: [
    { text: "Овсянку, внук сварил", humanlike: 90, reaction: "Верю!" },
    { text: "Потребила 400 ккал", humanlike: 5, reaction: "Так-так." },
    { text: "Ничего, не успеваю по утрам", humanlike: 60, reaction: "Бывает." },
  ],
  best_index: 0,
};

let app: FastifyInstance | undefined;
let store: NewsStore | undefined;
afterEach(async () => {
  await app?.close();
  store?.close();
  app = undefined;
  store = undefined;
});

function makeApp(responder: Responder, opts: { budget?: (s: NewsStore) => SpendBudget; streaming?: boolean } = {}) {
  store = new NewsStore(":memory:");
  const budget = opts.budget?.(store);
  const fake = (opts.streaming ?? true)
    ? fakeStreamingClaude(responder, 9, "claude-sonnet-5-5", (u) => budget?.recordGlobal(costOf(u)))
    : fakeClaude(responder, "claude-sonnet-5-5", {}, (u) => budget?.recordGlobal(costOf(u)));
  app = buildApp({
    claude: fake.claude,
    store,
    limiter: new RateLimiter({ perMinute: 100, perDay: 1000 }),
    timeoutMs: 12_000,
    model: "claude-sonnet-5-5",
    logLevel: "silent",
    ...(budget ? { budget } : {}),
  });
  return { app, fake, budget };
}

const NDJSON = { ...DEVICE, accept: "application/x-ndjson" };
const lines = (body: string) =>
  body
    .split("\n")
    .filter(Boolean)
    .map((l) => JSON.parse(l) as Record<string, unknown>);

describe("потоковый ответ (application/x-ndjson)", () => {
  it("«Тест Тьюринга»: черновики вопроса растут, последней строкой — итог", async () => {
    const { app } = makeApp(() => json(TURING));
    const res = await app.inject({ method: "POST", url: "/v1/turing", payload: { era: "garage" }, headers: NDJSON });
    expect(res.headers["content-type"]).toContain("application/x-ndjson");
    const out = lines(res.body);
    const final = out.at(-1)!;
    expect(final.t).toBe("final");
    expect(final.fallback).toBe(false);
    expect(final.question).toBe(TURING.question);
    const previews = out.filter((l) => l.t === "preview").map((l) => l.data as { question: string; options: unknown[] });
    expect(previews.length).toBeGreaterThan(0);
    // ни одного оборванного слова: каждый черновик — начало итогового вопроса по границе слова
    for (const p of previews) {
      expect(TURING.question.startsWith(p.question)).toBe(true);
      const next = TURING.question[p.question.length];
      expect(next === undefined || /[^\p{L}\p{N}]/u.test(next)).toBe(true);
    }
    // оценки и реакции в черновик не попадают
    expect(JSON.stringify(previews)).not.toContain("humanlike");
    expect(JSON.stringify(previews)).not.toContain("Верю");
  });

  it("без заголовка accept — обычный JSON, как раньше", async () => {
    const { app } = makeApp(() => json(TURING));
    const res = await app.inject({ method: "POST", url: "/v1/turing", payload: { era: "garage" }, headers: DEVICE });
    expect(res.headers["content-type"]).toContain("application/json");
    expect(res.json().question).toBe(TURING.question);
  });

  it("карточки событий потоком не идут: заголовок accept игнорируется", async () => {
    const { app, fake } = makeApp(() => json({}));
    await app.inject({ method: "POST", url: "/v1/event", payload: {}, headers: NDJSON });
    expect((fake as { streamed: number }).streamed).toBe(0);
  });

  it("слово из стоп-списка останавливает черновики, итог — запасной", async () => {
    const { app } = makeApp(() => json({ ...TURING, question: "Ты когда-нибудь видел труп на дороге или нет?" }));
    const res = await app.inject({ method: "POST", url: "/v1/turing", payload: { era: "garage" }, headers: NDJSON });
    const out = lines(res.body);
    for (const l of out.filter((x) => x.t === "preview")) expect(JSON.stringify(l)).not.toContain("труп");
    expect(out.at(-1)).toMatchObject({ t: "final", fallback: true, reason: "safety_filter" });
  });

  it("отказ основной модели посреди ответа: черновик продолжается с текста запасной", async () => {
    const half = JSON.stringify(TURING).slice(0, 80);
    const { app } = makeApp(() =>
      message([
        { type: "text", text: half, citations: null },
        { type: "fallback" },
        { type: "text", text: JSON.stringify({ ...TURING, judge_name: "Капитан Гриша" }), citations: null },
      ]),
    );
    const res = await app.inject({ method: "POST", url: "/v1/turing", payload: { era: "garage" }, headers: NDJSON });
    const out = lines(res.body);
    expect(out.at(-1)).toMatchObject({ t: "final", fallback: false, judge_name: "Капитан Гриша" });
  });
});

describe("streamPreview", () => {
  it("«Серверная»: только разрешённые говорящие, недописанный говорящий скрыт", () => {
    const p = streamPreview(
      "hub",
      { title: "Ночь", lines: [{ speaker: "Кот Байт", text: "Мяу" }, { speaker: "Незнакомец", text: "Эй" }, { speaker: "Осн" }] },
      { cast_names: [] },
    );
    expect(p).toEqual({ title: "Ночь", lines: [{ speaker: "Кот Байт", text: "Мяу" }] });
  });

  it("концовка: название от клиента, а не от рассказчика", () => {
    expect(streamPreview("ending", { title: "Другое", text: "Мир" }, { ending_title: "Хранитель" })).toMatchObject({
      title: "Хранитель",
      text: "Мир",
    });
  });
});

describe("дневной лимит расходов", () => {
  const limits = { dailyUsd: 1, deviceDailyUsd: 0.5, economyAt: 0.8 };

  it("общий лимит исчерпан — запасной ответ без запроса к Claude", async () => {
    const { app, fake } = makeApp(() => json(TURING), {
      budget: (s) => {
        const b = new SpendBudget(s, limits);
        b.recordGlobal(1.01);
        return b;
      },
    });
    const res = await app.inject({ method: "POST", url: "/v1/turing", payload: { era: "garage" }, headers: DEVICE });
    expect(res.json()).toEqual({ fallback: true, reason: "budget" });
    expect(fake.calls).toHaveLength(0);
    const streamed = await app.inject({ method: "POST", url: "/v1/turing", payload: { era: "garage" }, headers: NDJSON });
    expect(lines(streamed.body)).toEqual([{ t: "final", fallback: true, reason: "budget" }]);
  });

  it("лимит устройства исчерпан — другое устройство играет дальше", async () => {
    const { app, fake } = makeApp(() => json(TURING), {
      budget: (s) => {
        const b = new SpendBudget(s, limits);
        b.recordDevice(DEVICE["x-device-id"], 0.6);
        return b;
      },
    });
    const mine = await app.inject({ method: "POST", url: "/v1/turing", payload: { era: "garage" }, headers: DEVICE });
    expect(mine.json().reason).toBe("budget");
    const other = await app.inject({
      method: "POST",
      url: "/v1/turing",
      payload: { era: "garage" },
      headers: { "x-device-id": "other-device-0002" },
    });
    expect(other.json().fallback).toBe(false);
    expect(fake.calls).toHaveLength(1);
  });

  it("каждый ответ идёт и в общий расход, и в расход устройства", async () => {
    const { app, budget } = makeApp(
      () => message(JSON.stringify(TURING), "end_turn", { model: "claude-sonnet-5-5", usage: { input_tokens: 1000, output_tokens: 500 } as never }),
      { budget: (s) => new SpendBudget(s, limits), streaming: false },
    );
    await app.inject({ method: "POST", url: "/v1/turing", payload: { era: "garage" }, headers: DEVICE });
    const usd = (1000 * 2 + 500 * 10) / 1_000_000;
    expect(budget!.today().spentUsd).toBeCloseTo(usd, 9);
    expect(store!.spendOn(budget!.today().day, DEVICE["x-device-id"])).toBeCloseTo(usd, 9);
  });

  it("близко к лимиту — режим экономии", () => {
    const s = new NewsStore(":memory:");
    const b = new SpendBudget(s, limits);
    expect(b.check("d")).toEqual({ allowed: true, economy: false });
    b.recordGlobal(0.85);
    expect(b.check("d")).toEqual({ allowed: true, economy: true });
    expect(new SpendBudget(s, { ...limits, dailyUsd: 0 }).check("d")).toEqual({ allowed: true, economy: false });
    s.close();
  });

  it("сутки по UTC: вчерашний расход не мешает", () => {
    const s = new NewsStore(":memory:");
    let now = new Date("2026-12-07T23:59:00Z");
    const b = new SpendBudget(s, limits, () => now);
    b.recordGlobal(5);
    expect(b.check(null).allowed).toBe(false);
    now = new Date("2026-12-08T00:01:00Z");
    expect(b.check(null).allowed).toBe(true);
    s.close();
  });
});

describe("usageRecords и цены", () => {
  it("при запасной модели считает каждую попытку по её цене", () => {
    const m = message("{}", "end_turn", {
      model: "claude-opus-4-8",
      usage: {
        input_tokens: 100,
        output_tokens: 50,
        iterations: [
          { type: "message", model: "claude-sonnet-5-5", input_tokens: 100, output_tokens: 20, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 },
          { type: "fallback_message", model: "claude-opus-4-8", input_tokens: 100, output_tokens: 50, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 },
        ],
        server_tool_use: { web_search_requests: 3 },
      } as never,
    });
    const r = usageRecords(m, "claude-sonnet-5-5", "turing");
    expect(r.map((x) => x.model)).toEqual(["claude-sonnet-5-5", "claude-opus-4-8"]);
    expect(r[0]!.webSearchRequests).toBe(3);
    const total = r.reduce((a, u) => a + costOf(u), 0);
    expect(total).toBeCloseTo((100 * 2 + 20 * 10) / 1e6 + (100 * 5 + 50 * 25) / 1e6 + 0.03, 9);
  });

  it("неизвестная модель — по дорогой цене, «opus-5-5» не путается с «opus-5»", () => {
    const base = { inputTokens: 1_000_000, outputTokens: 0, cacheReadTokens: 0, cacheWriteTokens: 0 };
    expect(costOf({ ...base, model: "claude-opus-5-5" })).toBe(4);
    expect(costOf({ ...base, model: "claude-opus-5" })).toBe(5);
    expect(costOf({ ...base, model: "mystery-model" })).toBe(10);
  });
});
