import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { afterEach, describe, expect, it } from "vitest";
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
