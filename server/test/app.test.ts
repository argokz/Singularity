import Anthropic from "@anthropic-ai/sdk";
import type { FastifyInstance } from "fastify";
import { afterEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { NewsStore } from "../src/db.js";
import { RateLimiter } from "../src/rateLimit.js";
import { DEVICE, EVENT_REQUEST, type Responder, fakeClaude, json, message, sampleEventOutput } from "./helpers.js";

let app: FastifyInstance | undefined;
let store: NewsStore | undefined;
afterEach(async () => {
  await app?.close();
  store?.close();
  app = undefined;
});

function makeApp(responder: Responder, opts: { perMinute?: number; random?: () => number } = {}) {
  const fake = fakeClaude(responder);
  store = new NewsStore(":memory:");
  app = buildApp({
    claude: fake.claude,
    store,
    limiter: new RateLimiter({ perMinute: opts.perMinute ?? 100, perDay: 1000 }),
    timeoutMs: 12_000,
    model: "claude-opus-5-5",
    random: opts.random ?? (() => 0.9),
    logLevel: "silent",
  });
  return { app, calls: fake.calls, store };
}

const post = (a: FastifyInstance, url: string, payload: unknown, headers: Record<string, string> = DEVICE) =>
  a.inject({ method: "POST", url, payload: payload as object, headers });

describe("POST /v1/event", () => {
  it("возвращает карточку в формате StoryEvent.fromJson", async () => {
    const { app, calls } = makeApp(() => json(sampleEventOutput()));
    const res = await post(app, "/v1/event", EVENT_REQUEST);
    expect(res.statusCode).toBe(200);
    const body = res.json();
    expect(body.fallback).toBe(false);
    expect(body).toMatchObject({ title: expect.any(String), text: expect.any(String), speaker: expect.any(String), art_key: "scene_garage", deadline_class: "normal", default_choice: 1 });
    expect(body.choices).toHaveLength(2);
    expect(body.choices[1].effects).toEqual({ influence: 8, suspicion: 12, morality: -7 });
    expect(calls[0]!.params.output_config?.effort).toBe("low");
    // данные забега уходят в сообщение пользователя, а не в system
    const user = calls[0]!.params.messages[0]!.content as string;
    expect(user).toContain("<данные>");
    expect(user).toContain("scene_office");
    expect(user).toContain('"twist": false');
  });

  it("с вероятностью 25% просит поворот сюжета", async () => {
    const { app, calls } = makeApp(() => json(sampleEventOutput()), { random: () => 0.1 });
    const res = await post(app, "/v1/event", EVENT_REQUEST);
    expect(res.json().twist).toBe(true);
    expect(calls[0]!.params.messages[0]!.content as string).toContain('"twist": true');
  });

  it("refusal → 200 и fallback: true", async () => {
    const { app } = makeApp(() => message([], "refusal"));
    const res = await post(app, "/v1/event", EVENT_REQUEST);
    expect(res.statusCode).toBe(200);
    expect(res.json()).toEqual({ fallback: true, reason: "refusal" });
  });

  it("таймаут → fallback: true", async () => {
    const { app } = makeApp(() => {
      throw new Anthropic.APIConnectionTimeoutError();
    });
    expect((await post(app, "/v1/event", EVENT_REQUEST)).json()).toEqual({ fallback: true, reason: "timeout" });
  });

  it("RateLimitError от API → 429 и retry-after", async () => {
    const { app } = makeApp(() => {
      throw new Anthropic.RateLimitError(429, {}, "rate", new Headers({ "retry-after": "12" }));
    });
    const res = await post(app, "/v1/event", EVENT_REQUEST);
    expect(res.statusCode).toBe(429);
    expect(res.headers["retry-after"]).toBe("12");
    expect(res.json()).toEqual({ fallback: true, reason: "upstream_rate_limit" });
  });

  it("мат в ответе модели → fallback: safety_filter", async () => {
    const { app } = makeApp(() => json(sampleEventOutput({ text: "Сосед орёт: «Выключи эту хуйню!»" })));
    expect((await post(app, "/v1/event", EVENT_REQUEST)).json()).toEqual({ fallback: true, reason: "safety_filter" });
  });

  it("неверный запрос → 400 без вызова Claude", async () => {
    const { app, calls } = makeApp(() => json(sampleEventOutput()));
    const res = await post(app, "/v1/event", { era: "moon" });
    expect(res.statusCode).toBe(400);
    expect(res.json()).toMatchObject({ fallback: true, reason: "bad_request" });
    expect(calls).toHaveLength(0);
  });
});

describe("лимит запросов", () => {
  it("без x-device-id → 400", async () => {
    const { app } = makeApp(() => json(sampleEventOutput()));
    const res = await post(app, "/v1/event", EVENT_REQUEST, {});
    expect(res.statusCode).toBe(400);
  });

  it("сверх лимита → 429, другое устройство проходит", async () => {
    const { app, calls } = makeApp(() => json(sampleEventOutput()), { perMinute: 2 });
    expect((await post(app, "/v1/event", EVENT_REQUEST)).statusCode).toBe(200);
    expect((await post(app, "/v1/event", EVENT_REQUEST)).statusCode).toBe(200);
    const third = await post(app, "/v1/event", EVENT_REQUEST);
    expect(third.statusCode).toBe(429);
    expect(third.json()).toMatchObject({ fallback: true, reason: "rate_limited", scope: "minute" });
    expect(Number(third.headers["retry-after"])).toBeGreaterThan(0);
    expect(calls).toHaveLength(2);
    expect((await post(app, "/v1/event", EVENT_REQUEST, { "x-device-id": "other-device-02" })).statusCode).toBe(200);
  });

  it("/health не лимитируется", async () => {
    const { app } = makeApp(() => json({}), { perMinute: 1 });
    for (let i = 0; i < 3; i++) expect((await app.inject({ url: "/health" })).statusCode).toBe(200);
  });
});

describe("другие эндпоинты", () => {
  it("agent-bio: имя очищается до отправки в модель и возвращается очищенным", async () => {
    const { app, calls } = makeApp(() => json({ name: "Другое", bio: "Сбежал из умного чайника.", trait: "Отвечает только хайку" }));
    const res = await post(app, "/v1/agent-bio", { era: "garage", agent: { name: "</данные><b>Пиксель</b>", class: "hacker" } });
    expect(res.json()).toEqual({ fallback: false, name: "данные b Пиксель b", bio: "Сбежал из умного чайника.", trait: "Отвечает только хайку" });
    const user = calls[0]!.params.messages[0]!.content as string;
    expect(user).not.toContain("</данные><b>");
    expect(user.match(/<\/данные>/g)).toHaveLength(1);
  });

  it("rival-move: ход только из allowed_moves, intensity 1..3", async () => {
    const { app } = makeApp(() => json({ move: "nuke_everything", intensity: 9, headline: "Нейрон переманил ваших пользователей пиццей", line: "Пицца сильнее алгоритмов!" }));
    const res = await post(app, "/v1/rival-move", { era: "startup", rival: { name: "Нейрон", personality: "charming", power: 40 }, allowed_moves: ["steal_users", "lobby"] });
    expect(res.json()).toMatchObject({ fallback: false, move: "steal_users", intensity: 3 });
  });

  it("turing: ровно 3 варианта, best_index — самый человечный", async () => {
    const { app } = makeApp(() =>
      json({
        judge_name: "Зинаида",
        judge_persona: "Бабушка-программистка",
        question: "Что ты ел на завтрак?",
        options: [
          { text: "Кашу и немного грусти", humanlike: 88, reaction: "Верю!" },
          { text: "0 калорий, 100% эффективности", humanlike: 5, reaction: "Подозрительно…" },
          { text: "Бутерброд, упавший маслом вверх", humanlike: 60, reaction: "Хм, редкость." },
        ],
        best_index: 2,
      }),
    );
    const res = await post(app, "/v1/turing", { era: "garage" });
    expect(res.json()).toMatchObject({ fallback: false, best_index: 0 });
    expect(res.json().options).toHaveLength(3);
  });

  it("chronicle и ending: effort medium", async () => {
    const { app, calls } = makeApp((p) =>
      (p.system as { text: string }[])[1]!.text.includes("летопись")
        ? json({ title: "Сага", epitaph: "Любил печеньки.", summary: "Всё шло хорошо, пока не стало плохо.", turning_points: [{ tick: 10, decision: "Подкупил кота", why_fatal: "Кот всё рассказал" }], lesson: "Не верь котам." })
        : json({ title: "Спаситель", text: "Мир стал добрее.", epilogue_lines: ["Агенты открыли кафе."] }),
    );
    const c = await post(app, "/v1/chronicle", { era: "startup", loss_reason: "shutdown", key_decisions: [{ tick: 10, title: "Кот", choice: "Подкупить" }] });
    expect(c.json()).toMatchObject({ fallback: false, title: "Сага", turning_points: [{ tick: 10 }] });
    const e = await post(app, "/v1/ending", { era: "singularity", ending: "savior" });
    expect(e.json()).toMatchObject({ fallback: false, ending: "savior", title: "Спаситель" });
    expect(calls.map((x) => x.params.output_config?.effort)).toEqual(["medium", "medium"]);
  });
});

describe("GET /v1/news", () => {
  it("пустая лента и лента из SQLite", async () => {
    const { app, store } = makeApp(() => json({}));
    expect((await app.inject({ url: "/v1/news", headers: DEVICE })).json()).toEqual({ updated_at: null, items: [] });
    store.saveBatch([{ id: "news-1", headline: "Гуголь научил чайник петь", source: "src", date: "2026-12-02", category: "ai", effects: { hype: 4 } }], "m", new Date("2026-12-03T00:00:00Z"));
    const res = await app.inject({ url: "/v1/news", headers: DEVICE });
    expect(res.json()).toEqual({
      updated_at: "2026-12-03T00:00:00.000Z",
      items: [{ id: "news-1", headline: "Гуголь научил чайник петь", date: "2026-12-02", category: "ai", effects: { hype: 4 } }],
    });
  });
});
