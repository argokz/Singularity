// Лимит запросов по заголовку x-device-id: скользящее окно в минуту
// и счётчик за сутки. Хранится в памяти процесса (сервер ничего не пишет
// о забеге на диск).

export const DEVICE_ID_RE = /^[A-Za-z0-9_-]{8,64}$/;

export interface RateLimitOptions {
  perMinute: number;
  perDay: number;
  now?: () => number;
  /** Сколько ключей держать в памяти; самые давние вытесняются (LRU). */
  maxKeys?: number;
}

export type RateDecision = { allowed: true; remaining: number } | { allowed: false; retryAfterSec: number; scope: "minute" | "day" };

interface Bucket {
  recent: number[]; // отметки времени за последнюю минуту
  day: number; // номер суток
  dayCount: number;
  lastSeen: number;
}

const MINUTE = 60_000;
const DAY = 86_400_000;

export class RateLimiter {
  private readonly buckets = new Map<string, Bucket>();
  private readonly now: () => number;

  constructor(private readonly opts: RateLimitOptions) {
    this.now = opts.now ?? Date.now;
  }

  /** Учитывает запрос и решает, пропускать ли его. */
  hit(deviceId: string): RateDecision {
    const t = this.now();
    const day = Math.floor(t / DAY);
    let b = this.buckets.get(deviceId);
    if (b) {
      // переставляем в конец: Map хранит порядок вставки — получаем LRU
      this.buckets.delete(deviceId);
    } else {
      b = { recent: [], day, dayCount: 0, lastSeen: t };
    }
    this.buckets.set(deviceId, b);
    const max = this.opts.maxKeys ?? 50_000;
    while (this.buckets.size > max) {
      const oldest = this.buckets.keys().next().value;
      if (oldest === undefined) break;
      this.buckets.delete(oldest);
    }
    b.lastSeen = t;
    if (b.day !== day) {
      b.day = day;
      b.dayCount = 0;
    }
    b.recent = b.recent.filter((x) => t - x < MINUTE);

    if (b.dayCount >= this.opts.perDay) {
      return { allowed: false, scope: "day", retryAfterSec: Math.ceil(((day + 1) * DAY - t) / 1000) };
    }
    if (b.recent.length >= this.opts.perMinute) {
      const oldest = b.recent[0] ?? t;
      return { allowed: false, scope: "minute", retryAfterSec: Math.max(1, Math.ceil((oldest + MINUTE - t) / 1000)) };
    }
    b.recent.push(t);
    b.dayCount++;
    return { allowed: true, remaining: this.opts.perMinute - b.recent.length };
  }

  /** Удаляет устройства, которых не было больше суток. */
  prune(t = this.now()): void {
    for (const [id, b] of this.buckets) {
      if (t - b.lastSeen > DAY) this.buckets.delete(id);
    }
  }

  get size(): number {
    return this.buckets.size;
  }
}
