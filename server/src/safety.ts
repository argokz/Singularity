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
  return text.normalize("NFKC").toLowerCase().replaceAll("ё", "е");
}

export function tokenize(text: string): string[] {
  return normalizeText(text).match(/[\p{L}\p{N}]+/gu) ?? [];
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
 * Готовит данные клиента для вставки в промпт: убирает управляющие символы
 * и угловые скобки (чтобы нельзя было закрыть тег <данные>), обрезает строки.
 */
export function cleanForPrompt<T>(value: T, maxString = 300): T {
  if (typeof value === "string") {
    return value
      .replace(/[\u0000-\u001f\u007f<>]/g, " ")
      .slice(0, maxString) as T;
  }
  if (Array.isArray(value)) return value.map((v) => cleanForPrompt(v, maxString)) as T;
  if (value && typeof value === "object") {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value)) {
      out[cleanForPrompt(k, 64)] = cleanForPrompt(v, maxString);
    }
    return out as T;
  }
  return value;
}
