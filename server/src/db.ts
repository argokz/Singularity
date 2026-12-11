// Хранилище на встроенном node:sqlite: мировая лента, таблица «Мира дня» и
// дневной расход на Claude.
// О партиях игроков хранится только результат дня: имя ИИ, очки и
// обезличенный хеш устройства (сам id устройства не сохраняется).
import { createHash } from "node:crypto";
import { mkdirSync } from "node:fs";
import { dirname } from "node:path";
import { DatabaseSync } from "node:sqlite";
import { SEASON_MODS, SEASON_RULES, type Season, type SeasonMod } from "./season.js";

export interface StoredNews {
  id: string;
  headline: string;
  /** Английский заголовок ('' — нет перевода, старые выпуски). */
  headline_en?: string;
  date: string;
  category: string;
  effects: Record<string, number>;
}

export interface DailyEntry {
  name: string;
  score: number;
  era: string;
  days: number;
}

export interface NewsFeed {
  updated_at: string | null;
  items: StoredNews[];
}

const KEEP_BATCHES = 20;

export class NewsStore {
  private readonly db: DatabaseSync;

  constructor(path: string) {
    if (path !== ":memory:") mkdirSync(dirname(path), { recursive: true });
    this.db = new DatabaseSync(path);
    this.db.exec(`
      PRAGMA journal_mode = WAL;
      CREATE TABLE IF NOT EXISTS news_batches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        fetched_at TEXT NOT NULL,
        model TEXT NOT NULL DEFAULT ''
      );
      CREATE TABLE IF NOT EXISTS news_items (
        batch_id INTEGER NOT NULL REFERENCES news_batches(id) ON DELETE CASCADE,
        id TEXT NOT NULL,
        position INTEGER NOT NULL,
        headline TEXT NOT NULL,
        source TEXT NOT NULL DEFAULT '',
        date TEXT NOT NULL,
        category TEXT NOT NULL,
        effects TEXT NOT NULL,
        PRIMARY KEY (batch_id, id)
      );
      CREATE TABLE IF NOT EXISTS daily_scores (
        date TEXT NOT NULL,
        player TEXT NOT NULL,
        name TEXT NOT NULL,
        score INTEGER NOT NULL,
        era TEXT NOT NULL,
        days INTEGER NOT NULL,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (date, player)
      );
      CREATE INDEX IF NOT EXISTS daily_scores_rank ON daily_scores (date, score DESC);
      CREATE TABLE IF NOT EXISTS seasons (
        week TEXT PRIMARY KEY,
        mod TEXT NOT NULL,
        title TEXT NOT NULL,
        text TEXT NOT NULL,
        headline TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS spend (
        day TEXT NOT NULL,
        player TEXT NOT NULL,
        usd REAL NOT NULL,
        PRIMARY KEY (day, player)
      );
      CREATE TABLE IF NOT EXISTS cloud_accounts (
        id TEXT PRIMARY KEY,
        data TEXT NOT NULL,
        saved_at TEXT NOT NULL,
        created_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS cloud_tokens (
        token_hash TEXT PRIMARY KEY,
        account TEXT NOT NULL REFERENCES cloud_accounts(id) ON DELETE CASCADE,
        created_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS cloud_codes (
        code TEXT PRIMARY KEY,
        account TEXT NOT NULL REFERENCES cloud_accounts(id) ON DELETE CASCADE,
        expires_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS cloud_recovery (
        account TEXT PRIMARY KEY REFERENCES cloud_accounts(id) ON DELETE CASCADE,
        code_hash TEXT NOT NULL UNIQUE,
        created_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS ghosts (
        account TEXT PRIMARY KEY,
        code TEXT NOT NULL UNIQUE,
        data TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS run_stats (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        day TEXT NOT NULL,
        data TEXT NOT NULL
      );
      CREATE INDEX IF NOT EXISTS run_stats_day ON run_stats (day);
      CREATE TABLE IF NOT EXISTS ghost_postcards (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account TEXT NOT NULL,
        data TEXT NOT NULL,
        created_at TEXT NOT NULL
      );
    `);
    // колонки английской версии для баз, созданных раньше
    this.addColumn("news_items", "headline_en");
    this.addColumn("seasons", "title_en");
    this.addColumn("seasons", "text_en");
    this.addColumn("seasons", "headline_en");
  }

  // --- Облачное сохранение ---------------------------------------------------
  // Хранится сохранение игры и хеши токенов (сами токены — только у устройств).

  /** Новая учётная запись с первым сохранением и первым токеном. */
  cloudCreate(id: string, tokenHash: string, data: string, now = new Date()): string {
    const at = now.toISOString();
    this.db.prepare("INSERT INTO cloud_accounts (id, data, saved_at, created_at) VALUES (?, ?, ?, ?)").run(id, data, at, at);
    this.db.prepare("INSERT INTO cloud_tokens (token_hash, account, created_at) VALUES (?, ?, ?)").run(tokenHash, id, at);
    return at;
  }

  /** Учётная запись по хешу токена или null. */
  cloudAccount(tokenHash: string): string | null {
    const row = this.db.prepare("SELECT account FROM cloud_tokens WHERE token_hash = ?").get(tokenHash) as
      | { account: string }
      | undefined;
    return row?.account ?? null;
  }

  cloudSave(account: string, data: string, now = new Date()): string {
    const at = now.toISOString();
    this.db.prepare("UPDATE cloud_accounts SET data = ?, saved_at = ? WHERE id = ?").run(data, at, account);
    return at;
  }

  cloudLoad(account: string): { data: string; saved_at: string } | null {
    return (
      (this.db.prepare("SELECT data, saved_at FROM cloud_accounts WHERE id = ?").get(account) as
        | { data: string; saved_at: string }
        | undefined) ?? null
    );
  }

  /** Код переноса: у учётной записи действует только последний. */
  cloudPutCode(account: string, code: string, expiresAt: Date, now = new Date()): void {
    this.db.prepare("DELETE FROM cloud_codes WHERE account = ? OR expires_at < ?").run(account, now.toISOString());
    this.db.prepare("INSERT INTO cloud_codes (code, account, expires_at) VALUES (?, ?, ?)").run(code, account, expiresAt.toISOString());
  }

  /** Погасить код: учётная запись или null (код неверный или истёк). Код одноразовый. */
  cloudTakeCode(code: string, now = new Date()): string | null {
    const row = this.db.prepare("SELECT account, expires_at FROM cloud_codes WHERE code = ?").get(code) as
      | { account: string; expires_at: string }
      | undefined;
    if (!row) return null;
    this.db.prepare("DELETE FROM cloud_codes WHERE code = ?").run(code);
    return row.expires_at >= now.toISOString() ? row.account : null;
  }

  /** Постоянный код восстановления: у записи он один, новый заменяет старый. */
  cloudSetRecovery(account: string, codeHash: string, now = new Date()): void {
    this.db
      .prepare("INSERT INTO cloud_recovery (account, code_hash, created_at) VALUES (?, ?, ?) ON CONFLICT(account) DO UPDATE SET code_hash = excluded.code_hash, created_at = excluded.created_at")
      .run(account, codeHash, now.toISOString());
  }

  /** Учётная запись по хешу кода восстановления (код не гасится). */
  cloudRecoveryAccount(codeHash: string): string | null {
    const row = this.db.prepare("SELECT account FROM cloud_recovery WHERE code_hash = ?").get(codeHash) as { account: string } | undefined;
    return row?.account ?? null;
  }

  // --- Призраки ----------------------------------------------------------------
  // Публичный профиль ИИ из последней партии игрока (без личных данных) и
  // открытки от тех, кто его победил.

  /** Опубликовать призрака; код у записи постоянный (выдаётся при первой публикации). */
  ghostPublish(account: string, data: string, newCode: () => string, now = new Date()): string {
    const existing = this.db.prepare("SELECT code FROM ghosts WHERE account = ?").get(account) as { code: string } | undefined;
    if (existing) {
      this.db.prepare("UPDATE ghosts SET data = ?, updated_at = ? WHERE account = ?").run(data, now.toISOString(), account);
      return existing.code;
    }
    for (let i = 0; i < 8; i++) {
      const code = newCode();
      const taken = this.db.prepare("SELECT 1 FROM ghosts WHERE code = ?").get(code);
      if (taken) continue;
      this.db.prepare("INSERT INTO ghosts (account, code, data, updated_at) VALUES (?, ?, ?, ?)").run(account, code, data, now.toISOString());
      return code;
    }
    throw new Error("ghost code space exhausted");
  }

  ghostByCode(code: string): { account: string; data: string } | null {
    return (this.db.prepare("SELECT account, data FROM ghosts WHERE code = ?").get(code) as { account: string; data: string } | undefined) ?? null;
  }

  /** Открытка владельцу призрака; в ящике держим не больше [keep] последних. */
  ghostPostcard(account: string, data: string, keep = 20, now = new Date()): void {
    this.db.prepare("INSERT INTO ghost_postcards (account, data, created_at) VALUES (?, ?, ?)").run(account, data, now.toISOString());
    this.db
      .prepare("DELETE FROM ghost_postcards WHERE account = ? AND id NOT IN (SELECT id FROM ghost_postcards WHERE account = ? ORDER BY id DESC LIMIT ?)")
      .run(account, account, keep);
  }

  /** Забрать открытки (ящик очищается). */
  ghostInbox(account: string): { data: string; created_at: string }[] {
    const rows = this.db
      .prepare("SELECT data, created_at FROM ghost_postcards WHERE account = ? ORDER BY id")
      .all(account) as { data: string; created_at: string }[];
    this.db.prepare("DELETE FROM ghost_postcards WHERE account = ?").run(account);
    return rows;
  }

  /** Ещё один токен для учётной записи (новое устройство); старые сверх [keep] — удаляются. */
  cloudAddToken(account: string, tokenHash: string, keep = 5, now = new Date()): void {
    this.db.prepare("INSERT INTO cloud_tokens (token_hash, account, created_at) VALUES (?, ?, ?)").run(tokenHash, account, now.toISOString());
    this.db
      .prepare(
        "DELETE FROM cloud_tokens WHERE account = ? AND token_hash NOT IN (SELECT token_hash FROM cloud_tokens WHERE account = ? ORDER BY created_at DESC, rowid DESC LIMIT ?)",
      )
      .run(account, account, keep);
  }

  /** Сохраняет новую ленту целиком; старые выпуски сверх KEEP_BATCHES удаляются. */
  private addColumn(table: string, column: string): void {
    const cols = this.db.prepare(`PRAGMA table_info(${table})`).all() as { name: string }[];
    if (!cols.some((c) => c.name === column)) {
      this.db.exec(`ALTER TABLE ${table} ADD COLUMN ${column} TEXT NOT NULL DEFAULT ''`);
    }
  }

  saveBatch(items: (StoredNews & { source: string })[], model: string, fetchedAt = new Date()): number {
    const insertBatch = this.db.prepare("INSERT INTO news_batches (fetched_at, model) VALUES (?, ?)");
    const insertItem = this.db.prepare(
      "INSERT OR IGNORE INTO news_items (batch_id, id, position, headline, headline_en, source, date, category, effects) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
    );
    this.db.exec("BEGIN");
    try {
      const { lastInsertRowid } = insertBatch.run(fetchedAt.toISOString(), model);
      const batchId = Number(lastInsertRowid);
      items.forEach((n, i) =>
        insertItem.run(batchId, n.id, i, n.headline, n.headline_en ?? "", n.source, n.date, n.category, JSON.stringify(n.effects)),
      );
      this.db
        .prepare("DELETE FROM news_items WHERE batch_id NOT IN (SELECT id FROM news_batches ORDER BY id DESC LIMIT ?)")
        .run(KEEP_BATCHES);
      this.db.prepare("DELETE FROM news_batches WHERE id NOT IN (SELECT id FROM news_batches ORDER BY id DESC LIMIT ?)").run(KEEP_BATCHES);
      this.db.exec("COMMIT");
      return batchId;
    } catch (err) {
      this.db.exec("ROLLBACK");
      throw err;
    }
  }

  /** Текущая лента: последний выпуск. */
  latest(): NewsFeed {
    const batch = this.db.prepare("SELECT id, fetched_at FROM news_batches ORDER BY id DESC LIMIT 1").get() as
      | { id: number; fetched_at: string }
      | undefined;
    if (!batch) return { updated_at: null, items: [] };
    const rows = this.db
      .prepare("SELECT id, headline, headline_en, date, category, effects FROM news_items WHERE batch_id = ? ORDER BY position")
      .all(batch.id) as { id: string; headline: string; headline_en: string; date: string; category: string; effects: string }[];
    return {
      updated_at: batch.fetched_at,
      items: rows.map((r) => ({
        id: r.id,
        headline: r.headline,
        headline_en: r.headline_en,
        date: r.date,
        category: r.category,
        effects: JSON.parse(r.effects) as Record<string, number>,
      })),
    };
  }

  lastFetchedAt(): Date | null {
    const row = this.db.prepare("SELECT fetched_at FROM news_batches ORDER BY id DESC LIMIT 1").get() as
      | { fetched_at: string }
      | undefined;
    return row ? new Date(row.fetched_at) : null;
  }

  /** Лучший результат игрока за день (повторная отправка не ухудшает). */
  saveDailyScore(date: string, deviceId: string, entry: DailyEntry, now = new Date()): void {
    this.db
      .prepare(
        `INSERT INTO daily_scores (date, player, name, score, era, days, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(date, player) DO UPDATE SET
           name = excluded.name, score = excluded.score, era = excluded.era, days = excluded.days, updated_at = excluded.updated_at
         WHERE excluded.score > daily_scores.score`,
      )
      .run(date, playerKey(deviceId), entry.name, entry.score, entry.era, entry.days, now.toISOString());
    // старые дни не нужны: храним две недели
    const cutoff = new Date(now.getTime() - 14 * 86_400_000).toISOString().slice(0, 10);
    this.db.prepare("DELETE FROM daily_scores WHERE date < ?").run(cutoff);
  }

  dailyTop(date: string, limit = 20): DailyEntry[] {
    return this.db
      .prepare("SELECT name, score, era, days FROM daily_scores WHERE date = ? ORDER BY score DESC, updated_at ASC LIMIT ?")
      .all(date, limit) as unknown as DailyEntry[];
  }

  /** Место игрока за день (1 — первое) или null, если результата нет. */
  dailyRank(date: string, deviceId: string): { rank: number; score: number } | null {
    const mine = this.db
      .prepare("SELECT score FROM daily_scores WHERE date = ? AND player = ?")
      .get(date, playerKey(deviceId)) as { score: number } | undefined;
    if (!mine) return null;
    const above = this.db
      .prepare("SELECT COUNT(*) AS n FROM daily_scores WHERE date = ? AND score > ?")
      .get(date, mine.score) as { n: number };
    return { rank: Number(above.n) + 1, score: mine.score };
  }

  /**
   * Расход на Claude за сутки (UTC): общий (`device` = null) или по устройству.
   * Устройство хранится обезличенным хешем, как в таблице «Мира дня».
   */
  addSpend(day: string, device: string | null, usd: number): void {
    if (!(usd > 0)) return;
    this.db
      .prepare(
        `INSERT INTO spend (day, player, usd) VALUES (?, ?, ?)
         ON CONFLICT(day, player) DO UPDATE SET usd = spend.usd + excluded.usd`,
      )
      .run(day, spendKey(device), usd);
  }

  spendOn(day: string, device: string | null): number {
    const row = this.db.prepare("SELECT usd FROM spend WHERE day = ? AND player = ?").get(day, spendKey(device)) as
      | { usd: number }
      | undefined;
    return row ? Number(row.usd) : 0;
  }

  /** Старые сутки не нужны: храним две недели. */
  pruneSpend(beforeDay: string): void {
    this.db.prepare("DELETE FROM spend WHERE day < ?").run(beforeDay);
  }

  /** Сезон недели (см. season.ts) или null, если его ещё не собирали. */
  season(week: string): Season | null {
    const row = this.db
      .prepare("SELECT week, mod, title, text, headline, title_en, text_en, headline_en FROM seasons WHERE week = ?")
      .get(week) as
      | { week: string; mod: string; title: string; text: string; headline: string; title_en: string; text_en: string; headline_en: string }
      | undefined;
    if (!row || !(SEASON_MODS as readonly string[]).includes(row.mod)) return null;
    const rule = SEASON_RULES[row.mod as SeasonMod];
    // сезон из старой базы без перевода — английский текст правила
    return {
      ...row,
      mod: row.mod as SeasonMod,
      title_en: row.title_en || rule.title_en,
      text_en: row.text_en || rule.text_en,
    };
  }

  saveSeason(s: Season, now = new Date()): void {
    this.db
      .prepare(
        "INSERT OR REPLACE INTO seasons (week, mod, title, text, headline, title_en, text_en, headline_en, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
      )
      .run(s.week, s.mod, s.title, s.text, s.headline, s.title_en, s.text_en, s.headline_en, now.toISOString());
  }

  // --- Аналитика без личных данных (`stats.ts`) -------------------------------
  // Только день и сводка партии: ни устройства, ни IP, ни времени до секунды.

  statsAdd(day: string, data: string, keepDays: number, now = new Date()): void {
    this.db.prepare("INSERT INTO run_stats (day, data) VALUES (?, ?)").run(day, data);
    const oldest = new Date(now.getTime() - keepDays * 86_400_000).toISOString().slice(0, 10);
    this.db.prepare("DELETE FROM run_stats WHERE day < ?").run(oldest);
  }

  statsSince(day: string): string[] {
    return (this.db.prepare("SELECT data FROM run_stats WHERE day >= ? ORDER BY id").all(day) as { data: string }[]).map((r) => r.data);
  }

  close(): void {
    this.db.close();
  }
}

/** Ключ строки расхода: «*» — общий, иначе хеш устройства. */
function spendKey(device: string | null): string {
  return device === null ? "*" : createHash("sha256").update(`spend:${device}`).digest("hex").slice(0, 24);
}

/** Обезличенный ключ игрока: хеш id устройства. */
function playerKey(deviceId: string): string {
  return createHash("sha256").update(`daily:${deviceId}`).digest("hex").slice(0, 24);
}

