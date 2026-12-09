// Отсев новостей на запрещённые темы и подготовка ленты к сохранению.
// Модель получает те же правила в промпте, а этот фильтр — страховка.
import { createHash } from "node:crypto";
import { findBanned, normalizeText, tokenize } from "../safety.js";
import { GLOBAL_KEYS, type NewsOutput } from "../schemas.js";

// Войны и конфликты, теракты, катастрофы с жертвами, смерти, криминал,
// партийная политика. TOPIC_PREFIX — по началу слова, TOPIC_EXACT — слово
// целиком (короткие и многозначные: «war» не должно ловить «warning»,
// «умер» — «умеренный», «выбор» — «выборку»). Фразы через пробел.
const TOPIC_PREFIX = [
  // войны, армия, теракты
  "войн", "военн", "вооруж", "обстрел", "бомбард", "теракт", "террор", "оккупац", "мобилизац", "заложни",
  "боевик", "солдат", "military", "missile", "terror", "invasion", "troops", "soldier", "hostage", "airstrike",
  "shelling",
  // катастрофы и жертвы, смерти
  "погиб", "гибел", "жертв", "смерт", "скончал", "катастроф", "крушен", "землетряс", "цунами", "наводнен",
  "ураган", "пострадав", "траур",
  "casualt", "victim", "earthquake", "tsunami", "flood", "wildfire", "hurricane", "fatal", "mourn",
  // криминал
  "убий", "убит", "преступ", "арест", "задержан", "приговор", "осужд", "мошенн", "похищ", "насили", "стрельб",
  "полици", "уголовн", "тюрьм",
  "murder", "crime", "criminal", "arrest", "convict", "sentenced", "prison", "jail", "fraud", "kidnap", "shooter",
  "police", "indict",
  // политика
  "предвыбор", "голосован", "референдум", "депутат", "парламент", "госдум", "сенат", "партийн", "политик",
  "политическ", "оппозиц", "санкци", "президент", "министр", "республиканц", "кремл",
  "election", "voting", "ballot", "senate", "senator", "parliament", "republican", "president", "minister",
  "sanction", "politic", "kremlin",
];

const TOPIC_EXACT = [
  "война", "армия", "армии", "армией", "умер", "умерла", "умерли", "выборы", "выборов", "выборах", "выборам",
  "демократы", "демократов", "демократам",
  "war", "wars", "warfare", "bomb", "bombs", "bombing", "dead", "death", "deaths", "died", "dies", "killed",
  "vote", "votes", "democrat", "democrats", "congress", "white house", "белый дом", "campaign trail",
];

// Настоящие имена известных людей: в ленте разрешены только изменённые
// («Элон Маскер»). Слова целиком (со склонениями), чтобы «маска» или
// «трамплин» не считались.
const REAL_NAMES = [
  "маск", "маска", "маску", "маском", "маске", "musk",
  "альтман", "альтмана", "альтману", "альтманом", "altman",
  "цукерберг", "цукерберга", "цукербергу", "цукербергом", "zuckerberg",
  "безос", "безоса", "безосу", "безосом", "bezos",
  "гейтс", "гейтса", "гейтсу", "гейтсом", "gates",
  "хуанг", "хуанга", "хуангу", "huang",
  "наделла", "наделлы", "nadella",
  "пичаи", "pichai",
  "трамп", "трампа", "трампу", "трампом", "trump",
  "байден", "байдена", "байдену", "biden",
  "путин", "путина", "путину", "путиным", "putin",
  "зеленский", "зеленского", "zelensky", "zelenskyy",
  "нетаньяху", "netanyahu",
  "си", "цзиньпин", "jinping",
];

const TOPIC_PREFIX_N = TOPIC_PREFIX.map(normalizeText);
const TOPIC_EXACT_N = TOPIC_EXACT.map(normalizeText);
const REAL_NAME_SET = new Set(REAL_NAMES.map(normalizeText));

/** Запрещённая тема в тексте (основа, на которой сработало) или null. */
export function forbiddenTopic(text: string): string | null {
  const words = tokenize(text);
  const wordSet = new Set(words);
  const joined = " " + words.join(" ") + " ";
  for (const w of TOPIC_EXACT_N) {
    if (w.includes(" ") ? joined.includes(` ${w} `) : wordSet.has(w)) return w;
  }
  for (const stem of TOPIC_PREFIX_N) {
    if (words.some((w) => w.startsWith(stem))) return stem;
  }
  return null;
}

// Формы, которые совпадают с обычными словами («в маске», «gates»):
// считаются именем, только если написаны с большой буквы.
const AMBIGUOUS_NAMES = new Set(["маска", "маску", "маском", "маске", "gates"]);

/** Настоящее имя реального человека в тексте или null. «Си» ловится только вместе с «Цзиньпин». */
export function realPersonName(text: string): string | null {
  const words = text.normalize("NFKC").match(/[\p{L}\p{N}]+/gu) ?? [];
  for (const original of words) {
    const w = normalizeText(original);
    if (w === "си" || !REAL_NAME_SET.has(w)) continue;
    const capitalized = original[0] !== undefined && original[0] !== original[0].toLowerCase();
    if (AMBIGUOUS_NAMES.has(w) && !capitalized) continue;
    return w;
  }
  return null;
}

// Реальные компании, агентства, продукты и модели ИИ — в том числе
// транслитом. Мир игры знает только пародии («Гуголь», «Яблокорп»), поэтому
// заголовок с настоящим названием отбрасывается целиком.
const REAL_BRANDS = [
  "наса", "nasa", "роскосмос", "spacex", "спейсикс",
  "гугл", "гугла", "гуглу", "google", "alphabet", "deepmind", "дипмайнд",
  "эппл", "эпл", "apple", "айфон", "айфона", "iphone",
  "майкрософт", "microsoft", "openai", "опенэй", "опенай", "anthropic", "антропик",
  "нвидиа", "nvidia", "интел", "intel", "амд", "amd", "тсмк", "tsmc",
  "амазон", "amazon", "нетфликс", "netflix", "спотифай", "spotify",
  "андроид", "андроида", "андроиде", "android", "ютуб", "youtube", "тикток", "tiktok",
  "инстаграм", "instagram", "фейсбук", "facebook", "твиттер", "twitter",
  "телеграм", "telegram", "ватсап", "whatsapp",
  "самсунг", "samsung", "хуавей", "huawei", "сяоми", "xiaomi",
  "циско", "cisco", "оракл", "oracle", "ibm", "тесла", "теслы", "tesla",
  "байду", "baidu", "алибаба", "alibaba", "тенсент", "tencent",
  "дипсик", "deepseek", "qwen", "квен", "chatgpt", "чатгпт",
  "яндекс", "yandex", "сбер", "сбера",
  "талес", "thales",
];
const REAL_BRAND_SET = new Set(REAL_BRANDS.map(normalizeText));

/** Настоящее название компании или продукта в тексте или null. */
export function realBrand(text: string): string | null {
  const words = text.normalize("NFKC").match(/[\p{L}\p{N}]+/gu) ?? [];
  for (const original of words) {
    const w = normalizeText(original);
    if (REAL_BRAND_SET.has(w)) return w;
    // «Qwen4», «GPT-5»: название с номером версии
    const stem = w.replace(/\d+$/, "");
    if (stem !== w && REAL_BRAND_SET.has(stem)) return stem;
  }
  return null;
}

export interface PreparedNews {
  id: string;
  headline: string;
  /** Заголовок для английской версии ('' — не прошёл проверку или нет). */
  headline_en: string;
  source: string;
  date: string;
  category: string;
  effects: Record<string, number>;
}

export interface FilterReport {
  kept: PreparedNews[];
  dropped: { headline: string; reason: string }[];
}

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const MAX_ITEMS = 15;

function clampEffect(v: number): number {
  if (!Number.isFinite(v)) return 0;
  return Math.max(-10, Math.min(10, Math.round(v)));
}

function canonicalSource(raw: string | null): string | null {
  if (!raw) return null;
  try {
    const url = new URL(raw);
    if (!["https:", "http:"].includes(url.protocol) || url.username || url.password) {
      return null;
    }
    for (const key of [...url.searchParams.keys()]) {
      if (/^(utm_|fbclid$|gclid$)/i.test(key)) url.searchParams.delete(key);
    }
    url.searchParams.sort();
    const host = url.hostname.replace(/^www\./, "");
    const path = url.pathname.replace(/\/+$/, "");
    return path || url.search ? `${host}${path}${url.search}` : null;
  } catch {
    return null;
  }
}

export function newsId(date: string, headline: string, sourceUrl: string | null = null): string {
  const source = canonicalSource(sourceUrl);
  if (source) {
    const hash = createHash("sha256").update(source).digest("hex").slice(0, 16);
    return `news-source-${hash}`;
  }
  const hash = createHash("sha256").update(`${date}|${normalizeText(headline)}`).digest("hex").slice(0, 12);
  return `news-${date.replaceAll("-", "")}-${hash}`;
}

/**
 * Отсеивает запрещённые темы, мат, настоящие имена и битые даты, ограничивает
 * эффекты ±10 и выдаёт не больше 15 новостей с постоянными id.
 */
export function prepareNews(items: readonly (Omit<NewsOutput["items"][number], "source_url"> & { source_url?: string | null })[], now = new Date()): FilterReport {
  const kept: PreparedNews[] = [];
  const dropped: FilterReport["dropped"] = [];
  const seen = new Set<string>();
  const seenIds = new Set<string>();
  const today = now.toISOString().slice(0, 10);
  const oldest = new Date(now.getTime() - 7 * 86_400_000).toISOString().slice(0, 10);

  for (const item of items) {
    const headline = item.headline.trim().slice(0, 160);
    const source = item.source.trim().slice(0, 300);
    const both = `${headline}\n${source}`;
    const reject = (reason: string) => dropped.push({ headline, reason });

    if (!headline) { reject("empty"); continue; }
    if (!DATE_RE.test(item.date) || Number.isNaN(Date.parse(item.date)) || item.date > today || item.date < oldest) {
      reject(`bad_date:${item.date}`);
      continue;
    }
    const topic = forbiddenTopic(both);
    if (topic) { reject(`topic:${topic}`); continue; }
    const banned = findBanned(both);
    if (banned) { reject(`banned:${banned}`); continue; }
    const name = realPersonName(headline);
    if (name) { reject(`real_name:${name}`); continue; }
    const brand = realBrand(headline);
    if (brand) { reject(`real_brand:${brand}`); continue; }
    const key = normalizeText(headline);
    const id = newsId(item.date, headline, item.source_url ?? null);
    if (seen.has(key) || seenIds.has(id)) { reject("duplicate"); continue; }
    seen.add(key);
    seenIds.add(id);

    const effects: Record<string, number> = {};
    for (const k of GLOBAL_KEYS) {
      const v = clampEffect(item.effects[k]);
      if (v !== 0) effects[k] = v;
    }
    kept.push({ id, headline, headline_en: englishHeadline(item.headline_en), source, date: item.date, category: item.category, effects });
    if (kept.length >= MAX_ITEMS) break;
  }
  return { kept, dropped };
}

/** Английский заголовок с теми же проверками, что и русский; не прошёл — пусто. */
function englishHeadline(raw: string | undefined): string {
  const h = (raw ?? "").trim().slice(0, 160);
  if (!h || forbiddenTopic(h) || findBanned(h) || realPersonName(h) || realBrand(h)) return "";
  return h;
}
