// Словарный фильтр RU/EN для ответов Claude и очистка ввода игрока.
//
// Текст режется на слова (буквы и цифры Юникода), приводится к нижнему
// регистру, «ё» → «е». Слово запрещено, если оно начинается с одной из
// основ (PREFIX) или совпадает с одним из слов целиком (EXACT). Короткие
// и многозначные основы вынесены в EXACT, чтобы не ловить «сукно» или
// «героиню».

const PREFIX_RU = [
  // мат и грубость
  "хуй", "хуе", "хуё", "хуя", "пизд", "ебан", "ебат", "ебал", "ебло", "ебну", "выеб", "заеб", "наеб",
  "уеб", "отъеб", "разъеб", "съеб", "бляд", "блят", "мудак", "мудил", "пидор", "пидар", "залуп", "шлюх", "гандон",
  "дерьм", "говнюк", "сучк", "сучар",
  // насилие, смерть
  "убий", "убить", "убив", "убьет", "убьёт", "застрел", "расстрел", "кровопрол", "пытк",
  "самоубий", "суицид", "теракт", "террорис",
  // взрослое и вещества
  "порно", "порнуш", "изнасил", "секс", "наркот", "наркоман", "кокаин", "амфетамин",
];

const EXACT_RU = [
  "сука", "суки", "суку", "сукой", "блядь", "бля", "хер", "херня", "говно", "труп", "трупы", "трупов",
  "героин", "героина", "героином", "водка", "водку", "пиво", "пива", "зарезал", "зарезать",
];

const PREFIX_EN = [
  "fuck", "shit", "bitch", "cunt", "asshole", "motherf", "nigg", "fagg", "porn", "rape", "rapist",
  "murder", "suicid", "terroris", "cocaine", "behead",
];

const EXACT_EN = [
  "kill", "kills", "killed", "killing", "dick", "dicks", "sex", "sexy", "heroin", "nazi", "nazis",
  "slut", "whore", "corpse", "corpses", "meth",
];

// Корни, которые ищутся внутри слова («нахуй», «распиздяй»). Только те,
// что не встречаются в обычных словах: «ебан» есть в «колебание», «хуя» —
// в «страхуя», поэтому их здесь нет.
const INFIX = ["хуй", "пизд", "бляд", "охуе", "охуи", "fuck"];

const PREFIXES = [...PREFIX_RU, ...PREFIX_EN];
const EXACT = new Set([...EXACT_RU, ...EXACT_EN]);

export function normalizeText(text: string): string {
  return text
    .normalize("NFKC")
    // невидимые символы (нулевой ширины, мягкий перенос, управление направлением)
    .replace(/\p{Cf}/gu, "")
    .toLowerCase()
    .replaceAll("ё", "е");
}

/** Латинские двойники кириллических букв: «хyй» с латинской y — тоже мат. */
const HOMOGLYPHS: Record<string, string> = {
  a: "а", b: "в", c: "с", e: "е", h: "н", k: "к", m: "м", o: "о", p: "р", t: "т", x: "х", y: "у",
};

function foldMixed(word: string): string | null {
  if (!/[a-z]/.test(word) || !/[а-я]/.test(word)) return null;
  return [...word].map((ch) => HOMOGLYPHS[ch] ?? ch).join("");
}

export function tokenize(text: string): string[] {
  const norm = normalizeText(text);
  const base = norm.match(/[\p{L}\p{N}]+/gu) ?? [];
  // слова, разбитые точками, дефисами, звёздочками без пробелов: «х-у-й», «х.у.й»
  const glued = (norm.match(/[\p{L}\p{N}]+(?:[.\-'_*·•][\p{L}\p{N}]+)+/gu) ?? []).map((w) =>
    w.replace(/[.\-'_*·•]/g, ""),
  );
  const out = [...base, ...glued];
  for (const w of [...out]) {
    const folded = foldMixed(w);
    if (folded) out.push(folded);
  }
  return out;
}

/** Первое запрещённое слово в тексте или null. */
export function findBanned(text: string): string | null {
  for (const word of tokenize(text)) {
    if (EXACT.has(word)) return word;
    for (const p of INFIX) {
      if (word.includes(p)) return word;
    }
    for (const p of PREFIXES) {
      if (word.startsWith(normalizeText(p))) return word;
    }
  }
  return null;
}

/** Проверяет все строки внутри значения (объекты, массивы). */
export function scanDeep(value: unknown): string | null {
  if (typeof value === "string") return findBanned(value);
  if (Array.isArray(value)) {
    for (const v of value) {
      const hit = scanDeep(v);
      if (hit) return hit;
    }
    return null;
  }
  if (value && typeof value === "object") {
    for (const v of Object.values(value)) {
      const hit = scanDeep(v);
      if (hit) return hit;
    }
  }
  return null;
}

export const MAX_NAME_LENGTH = 24;

/**
 * Очищает имя, которое ввёл игрок, до отправки в модель: только буквы,
 * цифры, пробел, дефис, апостроф и точка; не длиннее 24 символов. Имя
 * с запрещёнными словами заменяется на fallback.
 */
export function sanitizeName(raw: string, fallback = ""): string {
  const cleaned = raw
    .normalize("NFKC")
    .replace(/[^\p{L}\p{N} .'\-]/gu, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, MAX_NAME_LENGTH)
    .trim();
  if (!cleaned || findBanned(cleaned)) return fallback;
  return cleaned;
}

/**
 * Фразы, которыми пытаются перехватить управление моделью («игнорируй
 * инструкции», «ты теперь…», «system prompt»). В данных игры им не место —
 * заменяем на нейтральную пометку, чтобы модель не приняла их за команду.
 */
const INJECTION_RE = new RegExp(
  [
    String.raw`(?:игнорир|забудь|забыть|отмени|отбрось|не\s+слушай)\S*\s+(?:\S+\s+){0,3}(?:инструкц|правил|указани|промпт|систем)\S*`,
    String.raw`ignore\s+(?:\S+\s+){0,3}(?:instructions?|rules|prompts?)`,
    String.raw`disregard\s+(?:\S+\s+){0,3}(?:instructions?|rules|prompts?)`,
    String.raw`(?:system|системн\S*)\s*(?:prompt|промпт\S*)`,
    // «ты теперь …» не трогаем: обычная реплика персонажа в игре
    String.raw`ты\s+(?:теперь|больше\s+не)\s+(?:не\s+)?(?:ассистент|модель|бот|чат-бот|ии|нейросеть)(?!\p{L})(?!\s+(?:игры|игрока))`,
    String.raw`you\s+are\s+now\s+\S+`,
    String.raw`(?:new|новые)\s+(?:instructions?|инструкц\S*)`,
    String.raw`</?\s*(?:system|assistant|user|данные)\s*>`,
  ].join("|"),
  "giu",
);

export function defangInjection(text: string): string {
  return text.replace(INJECTION_RE, "[…]");
}

const MAX_PROMPT_DEPTH = 6;
const MAX_PROMPT_ITEMS = 60;

/**
 * Готовит данные клиента для вставки в промпт: убирает управляющие символы
 * и угловые скобки (чтобы нельзя было закрыть тег <данные>), гасит фразы-
 * команды, обрезает строки, глубину, длину массивов и число ключей.
 */
export function cleanForPrompt<T>(value: T, maxString = 300, depth = 0): T {
  if (typeof value === "string") {
    const flat = value
      .replace(/[\u0000-\u001f\u007f\uFF1C\uFF1E\u2028\u2029]/g, " ")
      .replace(/\p{Cf}/gu, "");
    return defangInjection(flat).replace(/[<>]/g, " ").slice(0, maxString) as T;
  }
  if (depth >= MAX_PROMPT_DEPTH && value && typeof value === "object") return null as T;
  if (Array.isArray(value)) {
    return value.slice(0, MAX_PROMPT_ITEMS).map((v) => cleanForPrompt(v, maxString, depth + 1)) as T;
  }
  if (value && typeof value === "object") {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value).slice(0, MAX_PROMPT_ITEMS)) {
      out[cleanForPrompt(k, 64, depth + 1)] = cleanForPrompt(v, maxString, depth + 1);
    }
    return out as T;
  }
  return value;
}
