// Голос ИИ: короткие реплики ядра озвучивает синтез речи через OpenRouter.
// Ключ OPENROUTER_API_KEY живёт только на сервере; готовые фразы кешируются
// на диске, чтобы одна и та же реплика не оплачивалась дважды.
import { createHash } from "node:crypto";
import { mkdir, readFile, writeFile } from "node:fs/promises";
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

export interface VoiceDeps {
  apiKey: string;
  cacheDir: string;
  model?: string;
  fetch?: typeof fetch;
  timeoutMs?: number;
}

export class Voice {
  private readonly fetchImpl: typeof fetch;
  constructor(private readonly deps: VoiceDeps) {
    this.fetchImpl = deps.fetch ?? fetch;
  }

  private cachePath(voice: VoiceId, text: string): string {
    const hash = createHash("sha256").update(`${voice}\n${text}`).digest("hex").slice(0, 32);
    return path.join(this.deps.cacheDir, `${hash}.mp3`);
  }

  /** mp3 с репликой или null, если синтез не удался. */
  async speak(voice: VoiceId, text: string): Promise<Buffer | null> {
    const file = this.cachePath(voice, text);
    try {
      return await readFile(file);
    } catch {
      // нет в кеше — синтезируем
    }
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
    const audio = Buffer.from(await res.arrayBuffer());
    if (audio.length < 100) return null;
    await mkdir(this.deps.cacheDir, { recursive: true });
    await writeFile(file, audio).catch(() => {});
    return audio;
  }
}
