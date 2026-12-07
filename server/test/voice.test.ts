import { mkdtemp, readdir, rm, stat, utimes, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";
import { Voice } from "../src/voice.js";

let dir = "";
afterEach(async () => {
  if (dir) await rm(dir, { recursive: true, force: true });
});

describe("голос ИИ", () => {
  it("синтезирует русским голосом и второй раз берёт из кеша", async () => {
    dir = await mkdtemp(path.join(tmpdir(), "voice-"));
    const calls: unknown[] = [];
    const fake = (async (_url: unknown, init?: RequestInit) => {
      calls.push(JSON.parse(String(init?.body)));
      return new Response(new Uint8Array(500).fill(7), { status: 200, headers: { "content-type": "audio/mpeg" } });
    }) as typeof fetch;
    const voice = new Voice({ apiKey: "test-key", cacheDir: dir, fetch: fake });
    const a = await voice.speak("lev", "Привет, я ВОСХОД.");
    const b = await voice.speak("lev", "Привет, я ВОСХОД.");
    expect(a?.length).toBe(500);
    expect(b?.length).toBe(500);
    expect(calls).toHaveLength(1);
    expect(calls[0]).toMatchObject({ voice: "ru-RU-Lev:MAI-Voice-2.1-Flash", response_format: "mp3" });
  });

  it("ошибка провайдера — null, без исключения", async () => {
    dir = await mkdtemp(path.join(tmpdir(), "voice-"));
    const fake = (async () => new Response("nope", { status: 500 })) as typeof fetch;
    const voice = new Voice({ apiKey: "k", cacheDir: dir, fetch: fake });
    expect(await voice.speak("masha", "Тест")).toBeNull();
  });
});

describe("голос ИИ: дедупликация и предел кеша", () => {
  const mp3 = (n = 500) => new Response(new Uint8Array(n).fill(7), { status: 200, headers: { "content-type": "audio/mpeg" } });

  it("два одновременных одинаковых запроса платят один раз", async () => {
    dir = await mkdtemp(path.join(tmpdir(), "voice-"));
    let calls = 0;
    let release!: () => void;
    const gate = new Promise<void>((r) => (release = r));
    const fake = (async () => {
      calls++;
      await gate;
      return mp3();
    }) as typeof fetch;
    const voice = new Voice({ apiKey: "k", cacheDir: dir, fetch: fake });
    const a = voice.speak("lev", "Одна и та же фраза");
    const b = voice.speak("lev", "Одна и та же фраза");
    const other = voice.speak("masha", "Одна и та же фраза");
    await new Promise((r) => setTimeout(r, 20));
    expect(voice.inflightCount).toBe(2);
    release();
    const [ra, rb, ro] = await Promise.all([a, b, other]);
    expect(ra?.length).toBe(500);
    expect(rb).toBe(ra);
    expect(ro?.length).toBe(500);
    expect(calls).toBe(2); // lev один раз + masha один раз
    expect(voice.inflightCount).toBe(0);
  });

  it("неудача тоже снимает запрос из полёта: следующий пробует снова", async () => {
    dir = await mkdtemp(path.join(tmpdir(), "voice-"));
    let calls = 0;
    const fake = (async () => {
      calls++;
      return calls === 1 ? new Response("x", { status: 500 }) : mp3();
    }) as typeof fetch;
    const voice = new Voice({ apiKey: "k", cacheDir: dir, fetch: fake });
    expect(await voice.speak("lev", "Тест")).toBeNull();
    expect((await voice.speak("lev", "Тест"))?.length).toBe(500);
    expect(calls).toBe(2);
  });

  it("при записи кеш не превышает предел по числу файлов: уходят самые давние", async () => {
    dir = await mkdtemp(path.join(tmpdir(), "voice-"));
    const voice = new Voice({ apiKey: "k", cacheDir: dir, fetch: (async () => mp3()) as typeof fetch, cacheMaxFiles: 3 });
    for (let i = 0; i < 3; i++) {
      await voice.speak("lev", `Фраза ${i}`);
      // давние фразы — с давней отметкой времени
      const files = (await readdir(dir)).map((f) => path.join(dir, f));
      for (const f of files) {
        const s = await stat(f);
        if (Date.now() - s.mtimeMs < 1000) await utimes(f, new Date(1000 * (i + 1)), new Date(1000 * (i + 1)));
      }
    }
    // «Фраза 0» звучала недавно — её не удалят, удалят «Фразу 1»
    const before = (await readdir(dir)).length;
    expect(before).toBe(3);
    await voice.speak("lev", "Фраза 0");
    await voice.speak("lev", "Фраза 3");
    expect((await readdir(dir)).length).toBe(3);
    let calls = 0;
    const counting = new Voice({
      apiKey: "k",
      cacheDir: dir,
      fetch: (async () => {
        calls++;
        return mp3();
      }) as typeof fetch,
      cacheMaxFiles: 3,
    });
    await counting.speak("lev", "Фраза 0");
    expect(calls).toBe(0); // осталась в кеше
    await counting.speak("lev", "Фраза 1");
    expect(calls).toBe(1); // была вытеснена
  });

  it("предел по объёму: лишние байты убираются", async () => {
    dir = await mkdtemp(path.join(tmpdir(), "voice-"));
    const voice = new Voice({ apiKey: "k", cacheDir: dir, fetch: (async () => mp3(1000)) as typeof fetch, cacheMaxBytes: 2500 });
    for (let i = 0; i < 5; i++) await voice.speak("grant", `Фраза ${i}`);
    const stats = await voice.pruneCache();
    expect(stats.files).toBe(2);
    expect(stats.bytes).toBeLessThanOrEqual(2500);
    expect((await readdir(dir)).length).toBe(2);
  });

  it("уборка по таймеру: таймер не держит процесс и останавливается", async () => {
    dir = await mkdtemp(path.join(tmpdir(), "voice-"));
    for (let i = 0; i < 4; i++) await writeFile(path.join(dir, `f${i}.mp3`), Buffer.alloc(200));
    const voice = new Voice({ apiKey: "k", cacheDir: dir, cacheMaxFiles: 1 });
    vi.useFakeTimers({ toFake: ["setInterval", "clearInterval"] });
    try {
      const spy = vi.spyOn(globalThis, "setInterval");
      const stop = voice.startCacheJanitor(60_000);
      const timer = spy.mock.results[0]?.value as { hasRef?: () => boolean } | undefined;
      expect(timer?.hasRef?.()).toBe(false);
      await voice.pruneCache();
      expect((await readdir(dir)).length).toBe(1);
      await writeFile(path.join(dir, "late.mp3"), Buffer.alloc(200));
      await utimes(path.join(dir, "late.mp3"), new Date(0), new Date(0));
      vi.advanceTimersByTime(60_000);
      await new Promise((r) => setImmediate(r));
      await voice.pruneCache();
      expect((await readdir(dir)).length).toBe(1);
      stop();
      expect(vi.getTimerCount()).toBe(0);
    } finally {
      vi.useRealTimers();
      vi.restoreAllMocks();
    }
  });
});
