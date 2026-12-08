// Разбор недописанного JSON: модель пишет структурированный ответ по кусочку,
// а игроку нужен уже готовый кусок — вопрос судьи, начало концовки.
//
// Правило простое: всё, что дописано до конца (строки, числа, объекты),
// входит в результат; недописанная строка-значение — входит как есть и
// помечается путём `partialPath`; недописанный ключ, число или литерал
// отбрасываются вместе с хвостом.

export interface PartialJson {
  value: unknown;
  /** Путь к недописанной строке (её последнее слово может оборваться). */
  partialPath: (string | number)[] | null;
}

type Frame =
  | { kind: "obj"; expect: "key" | "colon" | "value" | "comma"; key: string | null }
  | { kind: "arr"; expect: "value" | "comma"; index: number };

const closersOf = (stack: Frame[]) =>
  stack
    .map((f) => (f.kind === "obj" ? "}" : "]"))
    .reverse()
    .join("");

/** Путь до текущего значения: ключи объектов и номера элементов массивов. */
function pathOf(stack: Frame[]): (string | number)[] {
  return stack.map((f) => (f.kind === "obj" ? (f.key ?? "") : f.index));
}

export function parsePartialJson(src: string): PartialJson | null {
  const stack: Frame[] = [];
  // последняя точка, где можно оборвать текст и закрыть скобки
  let cut = -1;
  let cutClosers = "";
  let i = 0;
  const n = src.length;

  /** Значение в текущем месте закончилось: отмечаем точку обрыва. */
  const valueDone = (end: number) => {
    const top = stack[stack.length - 1];
    if (!top) {
      cut = end;
      cutClosers = "";
      return;
    }
    top.expect = "comma";
    cut = end;
    cutClosers = closersOf(stack);
  };

  while (i < n) {
    const c = src[i]!;
    if (c === " " || c === "\n" || c === "\r" || c === "\t") {
      i++;
      continue;
    }
    const top = stack[stack.length - 1];
    if (c === "{" || c === "[") {
      if (top && top.expect !== "value") return null;
      stack.push(c === "{" ? { kind: "obj", expect: "key", key: null } : { kind: "arr", expect: "value", index: 0 });
      i++;
      cut = i;
      cutClosers = closersOf(stack);
      continue;
    }
    if (c === "}" || c === "]") {
      if (!top || (c === "}") !== (top.kind === "obj")) return null;
      stack.pop();
      i++;
      valueDone(i);
      continue;
    }
    if (c === ",") {
      if (!top || top.expect !== "comma") return null;
      if (top.kind === "obj") {
        top.expect = "key";
        top.key = null;
      } else {
        top.expect = "value";
        top.index++;
      }
      i++;
      continue;
    }
    if (c === ":") {
      if (!top || top.kind !== "obj" || top.expect !== "colon") return null;
      top.expect = "value";
      i++;
      continue;
    }
    if (c === '"') {
      // строка: ищем закрывающую кавычку с учётом экранирования
      const start = i;
      let j = i + 1;
      let escapeAt = -1;
      let closed = false;
      while (j < n) {
        const d = src[j]!;
        if (escapeAt >= 0) {
          // \n, \" — два символа; \uXXXX — шесть
          const len = src[escapeAt + 1] === "u" ? 6 : 2;
          if (j < escapeAt + len) {
            j++;
            continue;
          }
          escapeAt = -1;
          continue; // символ j разбираем как обычный
        }
        if (d === "\\") {
          escapeAt = j;
          j++;
          continue;
        }
        if (d === '"') {
          closed = true;
          break;
        }
        j++;
      }
      const isKey = top?.kind === "obj" && top.expect === "key";
      if (closed) {
        const raw = src.slice(start, j + 1);
        i = j + 1;
        if (isKey) {
          (top as Extract<Frame, { kind: "obj" }>).key = JSON.parse(raw) as string;
          (top as Extract<Frame, { kind: "obj" }>).expect = "colon";
        } else {
          if (top && top.expect !== "value") return null;
          valueDone(i);
        }
        continue;
      }
      // строка не закрыта
      if (isKey || (top && top.expect !== "value")) break;
      // недописанная escape-последовательность в конце — отбрасываем
      const body = escapeAt >= 0 ? src.slice(start, escapeAt) : src.slice(start);
      return finish(src.slice(0, start) + body + '"' + closersOf(stack), stack.length ? pathOf(stack) : []);
    }
    // число или литерал (true/false/null): засчитываем, только если после него
    // уже есть разделитель — иначе оно может быть недописано («12» → «125»)
    let j = i;
    while (j < n && /[-+0-9.eEa-z]/.test(src[j]!)) j++;
    if (j === i) return null;
    if (top && top.expect !== "value") return null;
    if (j >= n) break;
    i = j;
    valueDone(i);
  }

  if (cut < 0) return null;
  return finish(src.slice(0, cut) + cutClosers, null);
}

function finish(text: string, partialPath: (string | number)[] | null): PartialJson | null {
  try {
    return { value: JSON.parse(text), partialPath };
  } catch {
    return null;
  }
}

/**
 * Недописанная строка без последнего, возможно оборванного слова: «Вы когда-ниб»
 * → «Вы». Слово целиком нужно и словарному фильтру: он проверяет слова.
 */
export function trimPartialWord(s: string): string {
  const m = /[\p{L}\p{N}]+$/u.exec(s);
  return (m ? s.slice(0, m.index) : s).trimEnd();
}

/** Обрезает недописанное слово в строке по пути `path`, остальное не трогает. */
export function trimAtPath(value: unknown, path: (string | number)[] | null): unknown {
  if (!path) return value;
  if (path.length === 0) return typeof value === "string" ? trimPartialWord(value) : value;
  const [head, ...rest] = path;
  if (Array.isArray(value) && typeof head === "number") {
    return value.map((v, i) => (i === head ? trimAtPath(v, rest) : v));
  }
  if (value && typeof value === "object" && typeof head === "string") {
    const o = value as Record<string, unknown>;
    return { ...o, [head]: trimAtPath(o[head], rest) };
  }
  return value;
}
