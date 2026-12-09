import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DatabaseSync } from "node:sqlite";
import { afterEach, describe, expect, it } from "vitest";
import { NewsStore } from "../src/db.js";
import { prepareNews } from "../src/news/filter.js";
import { defaultSeason, SEASON_RULES } from "../src/season.js";

const NOW = new Date("2026-12-03T12:00:00Z");
const fx = { public_trust_ai: 0, regulation: 0, market: 0, tech_level: 0, hype: 3 };
const dirs: string[] = [];
afterEach(() => {
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

describe("английская версия новостей и сезона", () => {
  it("английский заголовок проходит те же проверки; не прошёл — пусто, русский остаётся", () => {
    const { kept } = prepareNews(
      [
        { headline: "Гуголь научил чайник петь", headline_en: "Googol taught a kettle to sing", source: "s", date: "2026-12-02", category: "ai", effects: fx },
        { headline: "Яблокорп продала воздух", headline_en: "Applecorp sold air, damn it, fuck", source: "s", date: "2026-12-02", category: "pop", effects: fx },
      ],
      NOW,
    );
    expect(kept.map((n) => n.headline_en)).toEqual(["Googol taught a kettle to sing", ""]);
    expect(kept[1]!.headline).toBe("Яблокорп продала воздух");
  });

  it("старая база получает английские колонки, старые сезоны — английский текст правила", () => {
    const dir = mkdtempSync(join(tmpdir(), "voskhod-en-"));
    dirs.push(dir);
    const path = join(dir, "old.sqlite");
    const old = new DatabaseSync(path);
    old.exec(`
      CREATE TABLE news_batches (id INTEGER PRIMARY KEY AUTOINCREMENT, fetched_at TEXT NOT NULL, model TEXT NOT NULL DEFAULT '');
      CREATE TABLE news_items (batch_id INTEGER NOT NULL, id TEXT NOT NULL, position INTEGER NOT NULL, headline TEXT NOT NULL,
        source TEXT NOT NULL DEFAULT '', date TEXT NOT NULL, category TEXT NOT NULL, effects TEXT NOT NULL, PRIMARY KEY (batch_id, id));
      CREATE TABLE seasons (week TEXT PRIMARY KEY, mod TEXT NOT NULL, title TEXT NOT NULL, text TEXT NOT NULL,
        headline TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL);
      INSERT INTO news_batches (fetched_at, model) VALUES ('2026-12-03T00:00:00.000Z', 'm');
      INSERT INTO news_items VALUES (1, 'n1', 0, 'Старая новость', '', '2026-12-02', 'ai', '{}');
      INSERT INTO seasons VALUES ('2026-W49', 'data_boom', 'Бум', 'Текст', '', '2026-12-01T00:00:00.000Z');
    `);
    old.close();
    const store = new NewsStore(path);
    expect(store.latest().items[0]).toMatchObject({ headline: "Старая новость", headline_en: "" });
    expect(store.season("2026-W49")).toMatchObject({ title: "Бум", title_en: SEASON_RULES.data_boom.title_en, headline_en: "" });
    store.saveSeason({ ...defaultSeason("2026-W50"), title_en: "Week", text_en: "Text", headline_en: "News" });
    expect(store.season("2026-W50")).toMatchObject({ title_en: "Week", headline_en: "News" });
    store.close();
  });
});
