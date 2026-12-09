// Сезон недели: раз в ISO-неделю Claude выбирает из мировой ленты главную
// новость и превращает её в одно из заранее заданных правил мира. Числа
// правил живут в игре (app/lib/core/content/seasons.dart): Claude выбирает
// только правило и пишет пародийные заголовок и пояснение.
//
// Без ленты, без денег (дневной лимит) или при сбое — сезон по умолчанию:
// правило по номеру недели, такое же, как у игры без сервера. Его не
// сохраняем: когда новости появятся, неделя получит настоящий сезон.
import { z } from "zod";
import type { Claude } from "./claude.js";
import { outputFormat } from "./claude.js";
import type { NewsStore } from "./db.js";
import { TASK_SEASON } from "./prompts.js";
import { cleanForPrompt, findBanned } from "./safety.js";

export const SEASON_MODS = ["chip_crisis", "ai_hype", "privacy_wave", "data_boom", "talent_war", "regulator_calm"] as const;
export type SeasonMod = (typeof SEASON_MODS)[number];

/** Что правило делает в игре — для промпта и запасного текста. */
export const SEASON_RULES: Record<SeasonMod, { title: string; text: string; title_en: string; text_en: string }> = {
  chip_crisis: {
    title: "Чиповый кризис",
    text: "Аренда облака в полтора раза дороже, зато модули учатся на 20% быстрее.",
    title_en: "Chip Crisis",
    text_en: "Cloud rent costs 1.5× more, but modules train 20% faster.",
  },
  ai_hype: {
    title: "Лихорадка ИИ",
    text: "Распространение +25%, но маскировка понемногу тает.",
    title_en: "AI Fever",
    text_en: "Spread +25%, but the trust mask slowly melts.",
  },
  privacy_wave: {
    title: "Волна приватности",
    text: "След копится на 10% быстрее, зато за честные сервисы платят на 10% больше.",
    title_en: "Privacy Wave",
    text_en: "Trace builds 10% faster, but honest services earn 10% more.",
  },
  data_boom: {
    title: "Бум данных",
    text: "Данных на 30% больше, денег на 15% меньше.",
    title_en: "Data Boom",
    text_en: "30% more data, 15% less money.",
  },
  talent_war: {
    title: "Охота за талантами",
    text: "Найм на 25% дешевле, но агенты чаще смотрят по сторонам.",
    title_en: "Talent Hunt",
    text_en: "Hiring is 25% cheaper, but agents look around more often.",
  },
  regulator_calm: {
    title: "Тихий парламент",
    text: "След тает на 10% быстрее, но и распространение на 10% медленнее.",
    title_en: "Quiet Parliament",
    text_en: "Trace cools 10% faster, but spread is 10% slower.",
  },
};

export interface Season {
  week: string;
  mod: SeasonMod;
  title: string;
  text: string;
  /** Пародийный заголовок новости, из которой вырос сезон ('' — сезон по умолчанию). */
  headline: string;
  /** То же для английской версии игры ('' — нет перевода). */
  title_en: string;
  text_en: string;
  headline_en: string;
}

/** ISO-неделя по UTC: «2026-W50». */
export function isoWeek(d: Date): string {
  const t = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));
  const day = t.getUTCDay() || 7;
  t.setUTCDate(t.getUTCDate() + 4 - day);
  const yearStart = Date.UTC(t.getUTCFullYear(), 0, 1);
  const week = Math.ceil(((t.getTime() - yearStart) / 86_400_000 + 1) / 7);
  return `${t.getUTCFullYear()}-W${String(week).padStart(2, "0")}`;
}

/** Правило по умолчанию: сумма кодов символов недели (так же считает игра). */
export function defaultSeason(week: string): Season {
  let h = 0;
  for (const ch of week) h += ch.charCodeAt(0);
  const mod = SEASON_MODS[h % SEASON_MODS.length]!;
  return { week, mod, ...SEASON_RULES[mod], headline: "", headline_en: "" };
}

export const SeasonOutput = z.strictObject({
  news_id: z.string(),
  mod: z.enum(SEASON_MODS),
  title: z.string(),
  text: z.string(),
  title_en: z.string(),
  text_en: z.string(),
});
const SEASON_FORMAT = outputFormat(SeasonOutput);

/** Сбой — следующая попытка не раньше чем через полчаса. */
export const SEASON_RETRY_MS = 30 * 60_000;
const MAX_TITLE = 40;
const MAX_TEXT = 200;

export interface SeasonDeps {
  claude: Claude;
  store: NewsStore;
  now?: () => Date;
  canSpend?: () => boolean;
}

export class SeasonService {
  private inflight: Promise<Season> | null = null;
  private failedAt = 0;

  constructor(private readonly deps: SeasonDeps) {}

  private now(): Date {
    return this.deps.now ? this.deps.now() : new Date();
  }

  /** Сезон текущей недели: сохранённый, свежесобранный или по умолчанию. */
  async current(): Promise<Season> {
    const week = isoWeek(this.now());
    const saved = this.deps.store.season(week);
    if (saved) return saved;
    if (this.now().getTime() - this.failedAt < SEASON_RETRY_MS) return defaultSeason(week);
    this.inflight ??= this.build(week).finally(() => {
      this.inflight = null;
    });
    return this.inflight;
  }

  private async build(week: string): Promise<Season> {
    const items = this.deps.store.latest().items.slice(0, 15);
    if (items.length === 0) return defaultSeason(week);
    if (this.deps.canSpend && !this.deps.canSpend()) return defaultSeason(week);
    const rules = SEASON_MODS.map((m) => `- ${m}: ${SEASON_RULES[m].text}`).join("\n");
    const news = items.map((n) => `- id=${n.id} [${n.category}] ${n.headline}`).join("\n");
    const res = await this.deps.claude.structured({
      kind: "news_parody",
      task: TASK_SEASON,
      user: `Неделя ${week}.\nПравила:\n${rules}\n<новости>\n${cleanForPrompt(news, 6_000)}\n</новости>`,
      format: SEASON_FORMAT,
      effort: "low",
      maxTokens: 2_000,
      timeoutMs: 90_000,
    });
    if (!res.ok) {
      this.failedAt = this.now().getTime();
      return defaultSeason(week);
    }
    const picked = items.find((n) => n.id === res.data.news_id);
    const title = res.data.title.trim().slice(0, MAX_TITLE);
    const text = res.data.text.trim().slice(0, MAX_TEXT);
    const titleEn = res.data.title_en.trim().slice(0, MAX_TITLE);
    const textEn = res.data.text_en.trim().slice(0, MAX_TEXT);
    const rule = SEASON_RULES[res.data.mod];
    const unsafe = !picked || !title || !text || findBanned(title) || findBanned(text);
    const unsafeEn = unsafe || !titleEn || !textEn || findBanned(titleEn) || findBanned(textEn);
    const season: Season = {
      week,
      mod: res.data.mod,
      title: unsafe ? rule.title : title,
      text: unsafe ? rule.text : text,
      headline: picked?.headline ?? "",
      title_en: unsafeEn ? rule.title_en : titleEn,
      text_en: unsafeEn ? rule.text_en : textEn,
      headline_en: picked?.headline_en ?? "",
    };
    this.deps.store.saveSeason(season, this.now());
    return season;
  }
}
