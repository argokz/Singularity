import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import type { FastifyInstance } from "fastify";
import { afterEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { parseTrustProxy, type TrustProxy } from "../src/config.js";
import { NewsStore } from "../src/db.js";
import { RateLimiter } from "../src/rateLimit.js";
import { Voice } from "../src/voice.js";
import { DEVICE, fakeClaude, json } from "./helpers.js";

let app: FastifyInstance | undefined;
let store: NewsStore | undefined;
let dir = "";
afterEach(async () => {
  await app?.close();
  store?.close();
  app = undefined;
  store = undefined;
  if (dir) await rm(dir, { recursive: true, force: true });
  dir = "";
});

async function makeVoiceApp(opts: { voiceIpLimiter?: RateLimiter; voiceLimiter?: RateLimiter; trustProxy?: TrustProxy } = {}) {
  dir = await mkdtemp(path.join(tmpdir(), "voice-route-"));
  const ttsCalls: string[] = [];
  const fetchFake = (async (_url: unknown, init?: RequestInit) => {
    ttsCalls.push(JSON.parse(String(init?.body)).input);
    return new Response(new Uint8Array(400).fill(3), { status: 200, headers: { "content-type": "audio/mpeg" } });
  }) as typeof fetch;
  store = new NewsStore(":memory:");
  app = buildApp({
    claude: fakeClaude(() => json({})).claude,
    store,
    limiter: new RateLimiter({ perMinute: 100, perDay: 1000 }),
    timeoutMs: 12_000,
    model: "claude-opus-5-5",
    logLevel: "silent",
    voice: new Voice({ apiKey: "k", cacheDir: dir, fetch: fetchFake }),
    ...opts,
  });
  return { app, ttsCalls };
}

const say = (a: FastifyInstance, text: string, headers: Record<string, string> = DEVICE) =>
  a.inject({ method: "POST", url: "/v1/voice", payload: { text, voice: "lev" }, headers });

describe("POST /v1/voice: фильтр", () => {
  it("обычная фраза озвучивается", async () => {
    const { app, ttsCalls } = await makeVoiceApp();
    const res = await say(app, "Привет, я ВОСХОД.");
    expect(res.statusCode).toBe(200);
    expect(res.headers["content-type"]).toBe("audio/mpeg");
    expect(ttsCalls).toEqual(["Привет, я ВОСХОД."]);
  });

  it.each(["Я ядро Хуйло", "Я ядро х.у.й", "Я ядро хyй", "fuck you", "Я теперь ПОРНОбот"])(
    "запрещённое «%s» — запасной ответ без вызова синтеза",
    async (text) => {
      const { app, ttsCalls } = await makeVoiceApp();
      const res = await say(app, text);
      expect(res.statusCode).toBe(200);
      expect(res.json()).toEqual({ fallback: true, reason: "safety_filter" });
      expect(ttsCalls).toHaveLength(0);
    },
  );

  it("пасхальные имена проходят", async () => {
    const { app, ttsCalls } = await makeVoiceApp();
    for (const name of ["НУЛЬ", "HAL", "GLaDOS", "СКАЙНЕТ", "Алиса", "БАЙТ"]) {
      expect((await say(app, `Я ${name}. Приятно познакомиться.`)).statusCode).toBe(200);
    }
    expect(ttsCalls).toHaveLength(6);
  });
});

describe("POST /v1/voice: лимиты", () => {
  it("лимит по IP срабатывает, даже если менять x-device-id", async () => {
    const { app, ttsCalls } = await makeVoiceApp({
      voiceIpLimiter: new RateLimiter({ perMinute: 2, perDay: 100 }),
      voiceLimiter: new RateLimiter({ perMinute: 10, perDay: 100 }),
    });
    expect((await say(app, "Раз", { "x-device-id": "device-aaaa-0001" })).statusCode).toBe(200);
    expect((await say(app, "Два", { "x-device-id": "device-bbbb-0002" })).statusCode).toBe(200);
    const res = await say(app, "Три", { "x-device-id": "device-cccc-0003" });
    expect(res.statusCode).toBe(429);
    expect(res.json()).toMatchObject({ fallback: true, reason: "rate_limited", scope: "minute" });
    expect(Number(res.headers["retry-after"])).toBeGreaterThan(0);
    expect(ttsCalls).toEqual(["Раз", "Два"]);
  });

  it("суточный лимит по IP", async () => {
    const { app } = await makeVoiceApp({ voiceIpLimiter: new RateLimiter({ perMinute: 100, perDay: 1 }) });
    expect((await say(app, "Раз")).statusCode).toBe(200);
    expect((await say(app, "Два")).json()).toMatchObject({ reason: "rate_limited", scope: "day" });
  });

  it("лимит по устройству продолжает работать", async () => {
    const { app } = await makeVoiceApp({
      voiceIpLimiter: new RateLimiter({ perMinute: 100, perDay: 100 }),
      voiceLimiter: new RateLimiter({ perMinute: 1, perDay: 100 }),
    });
    expect((await say(app, "Раз")).statusCode).toBe(200);
    expect((await say(app, "Два")).statusCode).toBe(429);
    expect((await say(app, "Три", { "x-device-id": "other-device-0009" })).statusCode).toBe(200);
  });

  it("два параллельных одинаковых запроса — один синтез", async () => {
    const { app, ttsCalls } = await makeVoiceApp();
    const [a, b] = await Promise.all([say(app, "Одна фраза"), say(app, "Одна фраза")]);
    expect(a.statusCode).toBe(200);
    expect(b.statusCode).toBe(200);
    expect(ttsCalls).toEqual(["Одна фраза"]);
  });
});

describe("trustProxy", () => {
  const fwd = (ip: string) => ({ ...DEVICE, "x-forwarded-for": ip });

  it("по умолчанию X-Forwarded-For игнорируется: подделка IP не обходит лимит", async () => {
    const { app } = await makeVoiceApp({ voiceIpLimiter: new RateLimiter({ perMinute: 1, perDay: 100 }) });
    expect((await say(app, "Раз", fwd("1.1.1.1"))).statusCode).toBe(200);
    expect((await say(app, "Два", fwd("2.2.2.2"))).statusCode).toBe(429);
  });

  it("за своим прокси (trustProxy) лимит считается по адресу клиента", async () => {
    const { app } = await makeVoiceApp({ voiceIpLimiter: new RateLimiter({ perMinute: 1, perDay: 100 }), trustProxy: true });
    expect((await say(app, "Раз", fwd("1.1.1.1"))).statusCode).toBe(200);
    expect((await say(app, "Два", fwd("2.2.2.2"))).statusCode).toBe(200);
    expect((await say(app, "Три", fwd("1.1.1.1"))).statusCode).toBe(429);
  });

  it("TRUST_PROXY: значения окружения", () => {
    expect(parseTrustProxy(undefined)).toBe(false);
    expect(parseTrustProxy("")).toBe(false);
    expect(parseTrustProxy("0")).toBe(false);
    expect(parseTrustProxy("false")).toBe(false);
    expect(parseTrustProxy("1")).toBe(true);
    expect(parseTrustProxy("TRUE")).toBe(true);
    expect(parseTrustProxy("2")).toBe(false);
    expect(parseTrustProxy("127.0.0.1, 10.0.0.0/8")).toEqual(["127.0.0.1", "10.0.0.0/8"]);
  });
});
