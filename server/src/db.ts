// Хранилище мировой ленты на встроенном node:sqlite.
// О забегах игроков сервер ничего не хранит: здесь только новости.
import { mkdirSync } from "node:fs";
import { dirname } from "node:path";
import { DatabaseSync } from "node:sqlite";

export interface StoredNews {
  id: string;
  headline: string;
  date: string;
  category: string;
  effects: Record<string, number>;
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
    `);
  }

  /** Сохраняет новую ленту целиком; старые выпуски сверх KEEP_BATCHES удаляются. */
  saveBatch(items: (StoredNews & { source: string })[], model: string, fetchedAt = new Date()): number {
    const insertBatch = this.db.prepare("INSERT INTO news_batches (fetched_at, model) VALUES (?, ?)");
    const insertItem = this.db.prepare(
      "INSERT OR IGNORE INTO news_items (batch_id, id, position, headline, source, date, category, effects) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
    );
    this.db.exec("BEGIN");
    try {
      const { lastInsertRowid } = insertBatch.run(fetchedAt.toISOString(), model);
      const batchId = Number(lastInsertRowid);
      items.forEach((n, i) =>
        insertItem.run(batchId, n.id, i, n.headline, n.source, n.date, n.category, JSON.stringify(n.effects)),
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
      .prepare("SELECT id, headline, date, category, effects FROM news_items WHERE batch_id = ? ORDER BY position")
      .all(batch.id) as { id: string; headline: string; date: string; category: string; effects: string }[];
    return {
      updated_at: batch.fetched_at,
      items: rows.map((r) => ({
        id: r.id,
        headline: r.headline,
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

  close(): void {
    this.db.close();
  }
}
