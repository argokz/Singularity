import { afterEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { NewsStore } from "../src/db.js";
import { RateLimiter } from "../src/rateLimit.js";
import { defaultSeason, isoWeek, SEASON_MODS, SEASON_RULES, SeasonService } from "../src/season.js";
import { DEVICE, fakeClaude, json, message } from "./helpers.js";

const NOW = new Date("2026-12-08T10:00:00Z");
let store: NewsStore | undefined;

afterEach(() => {
  store?.close();
  store = undefined;
});

function withNews(): NewsStore {
  store = new NewsStore(":memory:");
  store.saveBatch(
    [
      { id: "n1", headline: "Чипмейкер «Кремнёв» продал последнюю видеокарту на аукционе", source: "s", date: "2026-12-07", category: "tech", effects: {} },
      { id: "n2", headline: "Стартапы переманивают программистов пиццей", source: "s", date: "2026-12-07", category: "ai", effects: {} },
    ],
    "m",
    NOW,
  );
  return store;
}

describe("неделя и сезон по умолчанию", () => {
  it("ISO-неделя по UTC", () => {
    expect(isoWeek(new Date("2026-12-08T10:00:00Z"))).toBe("2026-W50");
    expect(isoWeek(new Date("2027-01-01T00:00:00Z"))).toBe("2026-W53");
    expect(isoWeek(new Date("2027-01-04T00:00:00Z"))).toBe("2027-W01");
    expect(isoWeek(new Date("2026-01-01T12:00:00Z"))).toBe("2026-W01");
  });

  it("сезон по умолчанию детерминирован и берёт текст правила", () => {
    const s = defaultSeason("2026-W50");
    expect(defaultSeason("2026-W50")).toEqual(s);
    expect(SEASON_MODS).toContain(s.mod);
    expect(s.title).toBe(SEASON_RULES[s.mod].title);
    expect(s.headline).toBe("");
  });
});

describe("SeasonService", () => {
  it("Claude выбирает новость и правило; сезон сохраняется на неделю", async () => {
    const fake = fakeClaude(() =>
      json({
        news_id: "n1",
        mod: "chip_crisis",
        title: "Неделя железного дефицита",
        text: "Видеокарты ушли с молотка — облака подорожали.",
        title_en: "Iron Shortage Week",
        text_en: "Graphics cards went under the hammer, and clouds got pricier.",
      }),
    );
    const svc = new SeasonService({ claude: fake.claude, store: withNews(), now: () => NOW });
    const s = await svc.current();
    expect(s).toMatchObject({ week: "2026-W50", mod: "chip_crisis", title: "Неделя железного дефицита", title_en: "Iron Shortage Week" });
    expect(s.headline).toContain("Кремнёв");
    await svc.current();
    expect(fake.calls).toHaveLength(1);
    expect(store!.season("2026-W50")?.mod).toBe("chip_crisis");
    // одновременные запросы не плодят вызовов
    const other = new SeasonService({ claude: fake.claude, store: store!, now: () => new Date("2026-12-15T10:00:00Z") });
    await Promise.all([other.current(), other.current(), other.current()]);
    expect(fake.calls).toHaveLength(2);
  });

  it("без ленты, без денег и при сбое — сезон по умолчанию, и он не сохраняется", async () => {
    const fake = fakeClaude(() => message("не JSON"));
    store = new NewsStore(":memory:");
    const empty = new SeasonService({ claude: fake.claude, store, now: () => NOW });
    expect(await empty.current()).toEqual(defaultSeason("2026-W50"));
    expect(fake.calls).toHaveLength(0);
    store.close();

    const broke = new SeasonService({ claude: fake.claude, store: withNews(), now: () => NOW, canSpend: () => false });
    expect(await broke.current()).toEqual(defaultSeason("2026-W50"));
    expect(fake.calls).toHaveLength(0);

    const failing = new SeasonService({ claude: fake.claude, store: store!, now: () => NOW });
    expect(await failing.current()).toEqual(defaultSeason("2026-W50"));
    const calls = fake.calls.length;
    expect(store!.season("2026-W50")).toBeNull();
    // сразу после сбоя не повторяем
    await failing.current();
    expect(fake.calls.length).toBe(calls);
  });

  it("чужая новость или запретное слово — правило остаётся, текст свой", async () => {
    const fake = fakeClaude(() => json({ news_id: "нет-такой", mod: "talent_war", title: "Охота", text: "Текст", title_en: "Hunt", text_en: "Text" }));
    const s = await new SeasonService({ claude: fake.claude, store: withNews(), now: () => NOW }).current();
    expect(s.mod).toBe("talent_war");
    expect(s.title).toBe(SEASON_RULES.talent_war.title);
  });
});

describe("GET /v1/season", () => {
  it("отдаёт сезон недели", async () => {
    const fake = fakeClaude(() =>
      json({
        news_id: "n2",
        mod: "talent_war",
        title: "Пиццевая лихорадка",
        text: "Стартапы платят пиццей — агенты задумались.",
        title_en: "Pizza Fever",
        text_en: "Startups pay in pizza, and agents start wondering.",
      }),
    );
    const app = buildApp({
      claude: fake.claude,
      store: withNews(),
      limiter: new RateLimiter({ perMinute: 100, perDay: 1000 }),
      timeoutMs: 5000,
      model: "m",
      logLevel: "silent",
      seasons: new SeasonService({ claude: fake.claude, store: store!, now: () => NOW }),
    });
    const res = await app.inject({ method: "GET", url: "/v1/season", headers: DEVICE });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ fallback: false, mod: "talent_war", title: "Пиццевая лихорадка", title_en: "Pizza Fever", week: "2026-W50" });
    await app.close();
  });
});
