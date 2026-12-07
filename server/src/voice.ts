// Голос ИИ: короткие реплики ядра озвучивает синтез речи через OpenRouter.
// Ключ OPENROUTER_API_KEY живёт только на сервере; готовые фразы кешируются
// на диске, чтобы одна и та же реплика не оплачивалась дважды. Кеш ограничен
// по числу файлов и по объёму: самые давно звучавшие фразы удаляются первыми.
import { createHash } from "node:crypto";
import { mkdir, readdir, readFile, stat, unlink, utimes, writeFile } from "node:fs/promises";
import path from "node:path";

/** Голоса, из которых выбирает игрок (русские голоса MAI Voice). */
export const VOICES = {
  lev: "ru-RU-Lev:MAI-Voice-2.1-Flash",
  grant: "ru-RU-Grant:MAI-Voice-2.1-Flash",
  masha: "ru-RU-Masha:MAI-Voice-2.1-Flash",
  harper: "ru-RU-Harper:MAI-Voice-2.1-Flash",
} as const;
export type VoiceId = keyof typeof VOICES;

export const VOICE_MODEL = "microsoft/mai-voice-2.1-flash";

export const DEFAULT_CACHE_MAX_FILES = 3000;
export const DEFAULT_CACHE_MAX_BYTES = 300 * 1024 * 1024;

export interface VoiceDeps {
  apiKey: string;
  cacheDir: string;
  model?: string;
  fetch?: typeof fetch;
  timeoutMs?: number;
  /** Сколько фраз держать в кеше (по умолчанию 3000). */
  cacheMaxFiles?: number;
  /** Сколько байт держать в кеше (по умолчанию 300 МБ). */
  cacheMaxBytes?: number;
}

export interface CacheStats {
  files: number;
  bytes: number;
  removed: number;
}

export class Voice {
  private readonly fetchImpl: typeof fetch;
  /** Синтез, который уже идёт: два одинаковых запроса платят один раз. */
  private readonly inflight = new Map<string, Promise<Buffer | null>>();
  private pruning: Promise<CacheStats> | null = null;
  private prunePending = false;
  private timer: NodeJS.Timeout | null = null;

  constructor(private readonly deps: VoiceDeps) {
    this.fetchImpl = deps.fetch ?? fetch;
  }

  private key(voice: VoiceId, text: string): string {
    return `${voice}\n${text}`;
  }

  private cachePath(voice: VoiceId, text: string): string {
    const hash = createHash("sha256").update(this.key(voice, text)).digest("hex").slice(0, 32);
    return path.join(this.deps.cacheDir, `${hash}.mp3`);
  }

  /** Сколько синтезов сейчас в полёте (для тестов и логов). */
  get inflightCount(): number {
    return this.inflight.size;
  }

  /** mp3 с репликой или null, если синтез не удался. */
  async speak(voice: VoiceId, text: string): Promise<Buffer | null> {
    const key = this.key(voice, text);
    const early = this.inflight.get(key);
    if (early) return early;
    const file = this.cachePath(voice, text);
    try {
      const cached = await readFile(file);
      // отметка «звучала недавно»: по mtime уборка решает, что удалять первым
      const now = new Date();
      await utimes(file, now, now).catch(() => {});
      return cached;
    } catch {
      // нет в кеше — синтезируем
    }
    // пока читали кеш, такой же запрос мог начать синтез
    const running = this.inflight.get(key);
    if (running) return running;
    const job = this.synthesize(voice, text, file).finally(() => {
      this.inflight.delete(key);
    });
    this.inflight.set(key, job);
    return job;
  }

  private async synthesize(voice: VoiceId, text: string, file: string): Promise<Buffer | null> {
    const res = await this.fetchImpl("https://openrouter.ai/api/v1/audio/speech", {
      method: "POST",
      headers: { Authorization: `Bearer ${this.deps.apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        model: this.deps.model ?? VOICE_MODEL,
        input: text,
        voice: VOICES[voice],
        response_format: "mp3",
      }),
      signal: AbortSignal.timeout(this.deps.timeoutMs ?? 20_000),
    }).catch(() => null);
    if (!res || !res.ok) return null;
    const audio = Buffer.from(await res.arrayBuffer().catch(() => new ArrayBuffer(0)));
    if (audio.length < 100) return null;
    try {
      await mkdir(this.deps.cacheDir, { recursive: true });
      await writeFile(file, audio);
      await this.pruneCache();
    } catch {
      // кеш — не главное: фраза всё равно уходит игроку
    }
    return audio;
  }

  /**
   * Удаляет самые давние фразы (по mtime), пока кеш не уложится в лимиты.
   * Одновременно идёт одна уборка; запрос во время уборки запускает ещё
   * одну после неё.
   */
  async pruneCache(): Promise<CacheStats> {
    if (this.pruning) {
      this.prunePending = true;
      return this.pruning;
    }
    this.pruning = (async () => {
      let stats: CacheStats;
      do {
        this.prunePending = false;
        stats = await this.pruneOnce();
      } while (this.prunePending);
      return stats;
    })().finally(() => {
      this.pruning = null;
    });
    return this.pruning;
  }

  private async pruneOnce(): Promise<CacheStats> {
    const maxFiles = this.deps.cacheMaxFiles ?? DEFAULT_CACHE_MAX_FILES;
    const maxBytes = this.deps.cacheMaxBytes ?? DEFAULT_CACHE_MAX_BYTES;
    let names: string[];
    try {
      names = (await readdir(this.deps.cacheDir)).filter((n) => n.endsWith(".mp3"));
    } catch {
      return { files: 0, bytes: 0, removed: 0 };
    }
    const entries: { file: string; size: number; mtime: number }[] = [];
    for (const name of names) {
      const file = path.join(this.deps.cacheDir, name);
      try {
        const s = await stat(file);
        if (s.isFile()) entries.push({ file, size: s.size, mtime: s.mtimeMs });
      } catch {
        // файл уже удалили — пропускаем
      }
    }
    // новые в начале, давние в конце: удаляем с конца
    entries.sort((a, b) => b.mtime - a.mtime);
    let bytes = entries.reduce((sum, e) => sum + e.size, 0);
    let files = entries.length;
    let removed = 0;
    while (files > 0 && (files > maxFiles || bytes > maxBytes)) {
      const victim = entries.pop()!;
      await unlink(victim.file).catch(() => {});
      files--;
      bytes -= victim.size;
      removed++;
    }
    return { files, bytes, removed };
  }

  /** Периодическая уборка кеша; таймер не держит процесс живым. */
  startCacheJanitor(intervalMs = 10 * 60_000): () => void {
    this.stopCacheJanitor();
    this.timer = setInterval(() => void this.pruneCache().catch(() => {}), intervalMs);
    this.timer.unref();
    void this.pruneCache().catch(() => {});
    return () => this.stopCacheJanitor();
  }

  stopCacheJanitor(): void {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
  }
}
