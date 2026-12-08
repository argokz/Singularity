import type { FastifyInstance } from "fastify";
import { afterEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { NewsStore } from "../src/db.js";
import { GHOST_CODE_RE, newGhostCode, normalizeGhostCode } from "../src/ghosts.js";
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

function makeApp() {
  store = new NewsStore(":memory:");
  app = buildApp({
    claude: fakeClaude(() => json({})).claude,
    store,
    limiter: new RateLimiter({ perMinute: 1000, perDay: 10_000 }),
    timeoutMs: 1000,
    model: "claude-opus-5-5",
    logLevel: "silent",
  });
  return app;
}

const FRIEND = { "x-device-id": "friend-phone-0002" };
const post = (a: FastifyInstance, url: string, payload: unknown, headers: Record<string, string> = DEVICE) =>
  a.inject({ method: "POST", url, payload: payload as object, headers });

async function account(a: FastifyInstance, headers = DEVICE): Promise<string> {
  return ((await post(a, "/v1/cloud/save", { save: { profile: {} } }, headers)).json() as { token: string }).token;
}

const GHOST = { name: "ВОСХОД", habit: "care", ending: "guardian", era: "singularity", won: true, country: "kz" };

describe("призраки", () => {
  it("публикация даёт постоянный код; друг получает публичный профиль", async () => {
    const a = makeApp();
    const token = await account(a);
    const first = (await post(a, "/v1/ghost/publish", { token, ghost: GHOST })).json() as { code: string };
    expect(first.code).toMatch(GHOST_CODE_RE);
    const again = (await post(a, "/v1/ghost/publish", { token, ghost: { ...GHOST, name: "ЗАРЯ", won: false } })).json() as {
      code: string;
    };
    expect(again.code).toBe(first.code);
    const got = await post(a, "/v1/ghost/fetch", { code: first.code.toLowerCase() }, FRIEND);
    expect(got.statusCode).toBe(200);
    expect(got.json()).toMatchObject({ ghost: { ...GHOST, name: "ЗАРЯ", won: false } });
  });

  it("публиковать можно только с токеном облака; неизвестный код — 404", async () => {
    const a = makeApp();
    expect((await post(a, "/v1/ghost/publish", { token: "x".repeat(40), ghost: GHOST })).statusCode).toBe(401);
    expect((await post(a, "/v1/ghost/fetch", { code: "ZZZZZZ" })).statusCode).toBe(404);
    expect((await post(a, "/v1/ghost/publish", { token: "x".repeat(40), ghost: { ...GHOST, habit: "evil" } })).statusCode).toBe(400);
  });

  it("имя призрака и победителя чистится: запрещённое — «Безымянный ИИ»", async () => {
    const a = makeApp();
    const token = await account(a);
    const { code } = (await post(a, "/v1/ghost/publish", { token, ghost: { ...GHOST, name: "Ёбаный кулер" } })).json() as { code: string };
    const ghost = (await post(a, "/v1/ghost/fetch", { code })).json() as { ghost: { name: string } };
    expect(ghost.ghost.name).toBe("Безымянный ИИ");
    await post(a, "/v1/ghost/postcard", { code, winner: "<b>ЗАРЯ</b>", era: "garage" }, FRIEND);
    const inbox = (await post(a, "/v1/ghost/inbox", { token })).json() as { postcards: { winner: string }[] };
    expect(inbox.postcards[0]?.winner).not.toContain("<");
  });

  it("открытка доходит владельцу один раз; ящик хранит последние 20", async () => {
    const a = makeApp();
    const token = await account(a);
    const { code } = (await post(a, "/v1/ghost/publish", { token, ghost: GHOST })).json() as { code: string };
    expect((await post(a, "/v1/ghost/postcard", { code, winner: "ЗАРЯ", era: "corporation" }, FRIEND)).statusCode).toBe(200);
    const inbox = (await post(a, "/v1/ghost/inbox", { token })).json() as { postcards: { winner: string; ghost: string; era: string }[] };
    expect(inbox.postcards).toEqual([expect.objectContaining({ winner: "ЗАРЯ", ghost: "ВОСХОД", era: "corporation" })]);
    expect(((await post(a, "/v1/ghost/inbox", { token })).json() as { postcards: unknown[] }).postcards).toEqual([]);
    for (let i = 0; i < 25; i++) await post(a, "/v1/ghost/postcard", { code, winner: `ИИ ${i}`, era: "garage" }, FRIEND);
    const many = (await post(a, "/v1/ghost/inbox", { token })).json() as { postcards: { winner: string }[] };
    expect(many.postcards).toHaveLength(20);
    expect(many.postcards.at(-1)?.winner).toBe("ИИ 24");
  });

  it("код без похожих символов; ввод нормализуется", () => {
    for (let i = 0; i < 50; i++) expect(newGhostCode()).toMatch(GHOST_CODE_RE);
    expect(normalizeGhostCode(" ab-c 2d3 ")).toBe("ABC2D3");
  });
});
