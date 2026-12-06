import { describe, expect, it } from "vitest";
import { RateLimiter } from "../src/rateLimit.js";

describe("лимит по устройству", () => {
  it("пропускает N запросов в минуту, потом 429 до освобождения окна", () => {
    let t = 1_000_000;
    const rl = new RateLimiter({ perMinute: 3, perDay: 100, now: () => t });
    expect(rl.hit("dev-aaaa1111").allowed).toBe(true);
    t += 10_000;
    expect(rl.hit("dev-aaaa1111").allowed).toBe(true);
    expect(rl.hit("dev-aaaa1111").allowed).toBe(true);
    const blocked = rl.hit("dev-aaaa1111");
    expect(blocked).toMatchObject({ allowed: false, scope: "minute" });
    expect(blocked.allowed === false && blocked.retryAfterSec).toBe(50);
    t += 50_001; // первый запрос вышел из окна
    expect(rl.hit("dev-aaaa1111").allowed).toBe(true);
  });

  it("устройства считаются отдельно", () => {
    const rl = new RateLimiter({ perMinute: 1, perDay: 100, now: () => 0 });
    expect(rl.hit("dev-one-0001").allowed).toBe(true);
    expect(rl.hit("dev-one-0001").allowed).toBe(false);
    expect(rl.hit("dev-two-0002").allowed).toBe(true);
  });

  it("суточный лимит и его сброс в новые сутки", () => {
    let t = 0;
    const rl = new RateLimiter({ perMinute: 100, perDay: 2, now: () => t });
    rl.hit("dev-day-0001");
    t += 120_000;
    rl.hit("dev-day-0001");
    t += 120_000;
    expect(rl.hit("dev-day-0001")).toMatchObject({ allowed: false, scope: "day" });
    t = 86_400_000 + 1;
    expect(rl.hit("dev-day-0001").allowed).toBe(true);
  });

  it("prune удаляет давно молчащие устройства", () => {
    let t = 0;
    const rl = new RateLimiter({ perMinute: 5, perDay: 5, now: () => t });
    rl.hit("dev-old-0001");
    t = 2 * 86_400_000;
    rl.prune();
    expect(rl.size).toBe(0);
  });
});

describe("RateLimiter: память", () => {
  it("держит не больше maxKeys ключей (вытесняет самые давние)", async () => {
    const { RateLimiter } = await import("../src/rateLimit.js");
    const rl = new RateLimiter({ perMinute: 5, perDay: 10, maxKeys: 100 });
    for (let i = 0; i < 1000; i++) rl.hit(`device-${i}-xx`);
    expect(rl.size).toBe(100);
  });
});

