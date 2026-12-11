import type { FastifyInstance } from "fastify";
import { afterEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { CLOUD_MAX_BYTES, hashToken, newRecoveryCode, newTransferCode, normalizeCode } from "../src/cloud.js";
import { NewsStore } from "../src/db.js";
import { RateLimiter } from "../src/rateLimit.js";
import { DEVICE, fakeClaude, json } from "./helpers.js";

let app: FastifyInstance | undefined;
let store: NewsStore | undefined;
afterEach(async () => {
  await app?.close();
  store?.close();
  store = undefined;
  app = undefined;
});

function makeApp(claimLimiter?: RateLimiter) {
  store = new NewsStore(":memory:");
  app = buildApp({
    claude: fakeClaude(() => json({})).claude,
    store,
    limiter: new RateLimiter({ perMinute: 1000, perDay: 10_000 }),
    timeoutMs: 1000,
    model: "claude-opus-5-5",
    logLevel: "silent",
    ...(claimLimiter ? { cloudClaimLimiter: claimLimiter } : {}),
  });
  return { app, store };
}

const OTHER = { "x-device-id": "second-phone-0002" };
const post = (a: FastifyInstance, url: string, payload: unknown, headers: Record<string, string> = DEVICE) =>
  a.inject({ method: "POST", url, payload: payload as object, headers });

const SAVE = { profile: { legacy: 42, endings: ["guardian"] }, run: { seed: 7, tick: 33 } };

describe("облачное сохранение", () => {
  it("первое сохранение создаёт запись и выдаёт токен; сервер хранит только хеш", async () => {
    const { app, store } = makeApp();
    const res = await post(app, "/v1/cloud/save", { save: SAVE });
    expect(res.statusCode).toBe(200);
    const body = res.json() as { token: string; saved_at: string };
    expect(body.token).toMatch(/^[A-Za-z0-9_-]{32,}$/);
    expect(body.saved_at).toMatch(/^\d{4}-/);
    expect(store.cloudAccount(hashToken(body.token))).not.toBeNull();
    expect(store.cloudAccount(body.token)).toBeNull();
  });

  it("сохранение и загрузка — только с токеном", async () => {
    const { app } = makeApp();
    const { token } = (await post(app, "/v1/cloud/save", { save: SAVE })).json() as { token: string };
    const next = { ...SAVE, run: { seed: 7, tick: 50 } };
    const saved = await post(app, "/v1/cloud/save", { token, save: next });
    expect(saved.statusCode).toBe(200);
    expect(saved.json()).not.toHaveProperty("token");
    const loaded = await post(app, "/v1/cloud/load", { token });
    expect(loaded.json()).toMatchObject({ fallback: false, save: next });
    const wrong = "x".repeat(43);
    expect((await post(app, "/v1/cloud/load", { token: wrong })).statusCode).toBe(401);
    expect((await post(app, "/v1/cloud/save", { token: wrong, save: SAVE })).statusCode).toBe(401);
  });

  it("код переноса: одноразовый, даёт сохранение и новый токен второму устройству", async () => {
    const { app } = makeApp();
    const { token } = (await post(app, "/v1/cloud/save", { save: SAVE })).json() as { token: string };
    const { code, expires_in } = (await post(app, "/v1/cloud/code", { token })).json() as { code: string; expires_in: number };
    expect(code).toMatch(/^[A-Z2-9]{4}-[A-Z2-9]{4}$/);
    expect(expires_in).toBe(900);
    // человек вводит как получится: строчными и без дефиса
    const claim = await post(app, "/v1/cloud/claim", { code: code.replace("-", " ").toLowerCase() }, OTHER);
    expect(claim.statusCode).toBe(200);
    const got = claim.json() as { token: string; save: unknown };
    expect(got.save).toEqual(SAVE);
    expect(got.token).not.toBe(token);
    // оба устройства пишут в одну запись
    await post(app, "/v1/cloud/save", { token: got.token, save: { profile: { legacy: 99 } } }, OTHER);
    expect((await post(app, "/v1/cloud/load", { token })).json()).toMatchObject({ save: { profile: { legacy: 99 } } });
    // повторно код не работает
    expect((await post(app, "/v1/cloud/claim", { code }, OTHER)).statusCode).toBe(404);
  });

  it("новый код отменяет старый; истёкший код не работает", async () => {
    let t = new Date("2026-12-08T10:00:00Z");
    const { store } = makeApp();
    store.cloudCreate("acc", hashToken("t".repeat(40)), "{}", t);
    store.cloudPutCode("acc", "AAAA-BBBB", new Date(t.getTime() + 60_000), t);
    store.cloudPutCode("acc", "CCCC-DDDD", new Date(t.getTime() + 60_000), t);
    expect(store.cloudTakeCode("AAAA-BBBB", t)).toBeNull();
    t = new Date(t.getTime() + 120_000);
    expect(store.cloudTakeCode("CCCC-DDDD", t)).toBeNull();
  });

  it("неверный код — 404, перебор упирается в лимит по IP", async () => {
    const { app } = makeApp(new RateLimiter({ perMinute: 3, perDay: 30 }));
    for (let i = 0; i < 3; i++) {
      expect((await post(app, "/v1/cloud/claim", { code: "ZZZZ-ZZZZ" })).statusCode).toBe(404);
    }
    expect((await post(app, "/v1/cloud/claim", { code: "ZZZZ-ZZZZ" })).statusCode).toBe(429);
  });

  it("слишком большое сохранение не принимается; токен в адресе не нужен", async () => {
    const { app } = makeApp();
    const huge = { blob: "x".repeat(CLOUD_MAX_BYTES + 10) };
    expect((await post(app, "/v1/cloud/save", { save: huge })).statusCode).toBe(413);
    expect((await post(app, "/v1/cloud/save", {})).statusCode).toBe(400);
    expect((await post(app, "/v1/cloud/code", { token: "short" })).statusCode).toBe(400);
  });

  it("у записи не больше пяти токенов: старые устройства выпадают", () => {
    const { store } = makeApp();
    const t0 = new Date("2026-12-08T10:00:00Z");
    store.cloudCreate("acc", hashToken("first".repeat(8)), "{}", t0);
    for (let i = 1; i <= 5; i++) store.cloudAddToken("acc", hashToken(`tok${i}`.repeat(8)), 5, new Date(t0.getTime() + i * 1000));
    expect(store.cloudAccount(hashToken("first".repeat(8)))).toBeNull();
    expect(store.cloudAccount(hashToken("tok5".repeat(8)))).toBe("acc");
  });

  it("код без похожих символов; ввод нормализуется", () => {
    for (let i = 0; i < 50; i++) expect(newTransferCode()).toMatch(/^[A-HJKMNP-Z2-9]{4}-[A-HJKMNP-Z2-9]{4}$/);
    for (let i = 0; i < 50; i++) expect(newRecoveryCode()).toMatch(/^([A-HJKMNP-Z2-9]{4}-){3}[A-HJKMNP-Z2-9]{4}$/);
    expect(normalizeCode(" ab cd-ef gh ")).toBe("ABCD-EFGH");
    expect(normalizeCode("abcd efgh-jkmn pqrs")).toBe("ABCD-EFGH-JKMN-PQRS");
  });

  it("код восстановления: работает без старого телефона, многоразовый, новый отменяет старый", async () => {
    const { app, store } = makeApp();
    const { token } = (await post(app, "/v1/cloud/save", { save: SAVE })).json() as { token: string };
    const first = (await post(app, "/v1/cloud/recovery", { token })).json() as { code: string };
    expect(first.code).toMatch(/^([A-Z2-9]{4}-){3}[A-Z2-9]{4}$/);
    // сервер не хранит сам код
    expect(store.cloudRecoveryAccount(first.code)).toBeNull();
    expect(store.cloudRecoveryAccount(hashToken(first.code))).not.toBeNull();

    const claim = await post(app, "/v1/cloud/claim", { code: first.code.replaceAll("-", "").toLowerCase() }, OTHER);
    expect(claim.statusCode).toBe(200);
    const got = claim.json() as { token: string; save: unknown };
    expect(got.save).toEqual(SAVE);
    expect(got.token).not.toBe(token);
    // код не одноразовый: телефон можно потерять ещё раз
    expect((await post(app, "/v1/cloud/claim", { code: first.code }, OTHER)).statusCode).toBe(200);

    const second = (await post(app, "/v1/cloud/recovery", { token: got.token })).json() as { code: string };
    expect(second.code).not.toBe(first.code);
    expect((await post(app, "/v1/cloud/claim", { code: first.code }, OTHER)).statusCode).toBe(404);
    expect((await post(app, "/v1/cloud/claim", { code: second.code }, OTHER)).statusCode).toBe(200);
  });

  it("код восстановления — только по действующему токену; перебор упирается в лимит", async () => {
    const { app } = makeApp(new RateLimiter({ perMinute: 2, perDay: 30 }));
    expect((await post(app, "/v1/cloud/recovery", { token: "x".repeat(43) })).statusCode).toBe(401);
    expect((await post(app, "/v1/cloud/recovery", {})).statusCode).toBe(400);
    const guess = "ZZZZ-ZZZZ-ZZZZ-ZZZZ";
    expect((await post(app, "/v1/cloud/claim", { code: guess })).statusCode).toBe(404);
    expect((await post(app, "/v1/cloud/claim", { code: guess })).statusCode).toBe(404);
    expect((await post(app, "/v1/cloud/claim", { code: guess })).statusCode).toBe(429);
  });
});
