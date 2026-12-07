// Проверки рода в текстах рассказчика: «ты»/«я» с формой прошедшего времени
// или краткого прилагательного не того рода. ИИ игрока зовут как угодно, поэтому
// о нём (и о самом игроке) рассказчик пишет без родовых окончаний; в «Тесте
// Тьюринга» у образа ИИ есть пол, и проверяется согласие с ним.
//
// Детектор нарочно осторожный: ложное срабатывание стоит лишнего запроса к Claude,
// а пропуск — одной неловкой фразы. Поэтому прямая речь в кавычках и реплики
// персонажей, у которых свой род, сюда не попадают.

/** m / f — нужен этот род; none — род не задан, любая родовая форма — ошибка. */
export type GenderRule = "m" | "f" | "none";

/**
 * Слова, которые встают между «я/ты» и глаголом: частицы, наречия
 * («я бы не стал», «ты тоже ел») и местоимения-дополнения («ты его выслушал»).
 */
const PAST_FILLERS = [
  "не", "ни", "бы", "б", "же", "ж", "уже", "тоже", "также", "ведь", "вчера", "сегодня", "только",
  "просто", "даже", "так", "сначала", "потом", "однажды", "честно", "вообще", "ещё", "еще", "и",
  "всё", "все", "давно", "никогда", "всегда", "правда", "случайно", "опять", "снова", "совсем",
  "почти", "прямо", "лично", "наверное", "кажется", "конечно", "точно", "явно", "разве", "что",
  "когда-нибудь", "когда-то", "раньше", "хоть", "раз", "тогда", "вот", "там", "тут", "здесь",
  "его", "её", "ее", "их", "ему", "ей", "им", "меня", "мне", "нас", "нам", "вас", "вам", "тебя",
  "тебе", "себя", "себе", "это", "этого", "всех", "всем",
];
/** Мужские формы, которые не кончаются на -л. */
const MASC_FORMS = new Set([
  "мог", "смог", "помог", "лёг", "лег", "привык", "отвык", "замёрз", "замерз", "промок", "пёк", "пек",
  "испёк", "испек", "нёс", "нес", "принёс", "принес", "унёс", "унес", "вёз", "вез", "рад", "готов",
  "должен", "уверен", "согласен", "сам", "один", "голоден", "занят", "счастлив", "прав", "виноват",
]);
const FEM_FORMS = new Set([
  "рада", "готова", "должна", "уверена", "согласна", "сама", "одна", "голодна", "занята",
  "счастлива", "права", "виновата",
]);
/** Существительные на -л/-ла сразу после «я/ты» — не глаголы. */
const NOT_PAST = new Set([
  "пол", "стол", "зал", "бал", "вокзал", "футбол", "баскетбол", "сериал", "журнал", "канал", "гол",
  "угол", "идеал", "генерал", "стрела", "пчела", "игла", "мгла", "скала", "метла", "юла", "смола",
  "глава", "сила", "дела",
]);
const PAST_RE = new RegExp(
  `(?<![\\p{L}-])(я|ты)((?:[\\s,]+(?:${PAST_FILLERS.join("|")}))*)[\\s,]+([\\p{L}-]+)`,
  "giu",
);

function isMasc(word: string): boolean {
  return MASC_FORMS.has(word) || /^\p{L}+л(ся)?$/u.test(word);
}

function isFem(word: string): boolean {
  return FEM_FORMS.has(word) || /^\p{L}+л(а|ась)$/u.test(word);
}

/**
 * Первое место, где «я»/«ты» согласованы не по правилу: для f — «я опоздал»,
 * «ты сам»; для m — «я опоздала», «ты рада»; для none — любая родовая форма.
 * Возвращает фрагмент или null.
 */
export function genderSlip(text: string, pronoun: "я" | "ты", rule: GenderRule): string | null {
  for (const m of text.matchAll(PAST_RE)) {
    if (m[1]!.toLowerCase() !== pronoun) continue;
    const raw = m[3]!;
    // «ты, Павел, …» — после местоимения имя, а не глагол
    if (/^\p{Lu}\p{Ll}/u.test(raw)) continue;
    const word = raw.toLowerCase();
    if (NOT_PAST.has(word)) continue;
    // «я один раз опоздала» — наречие «один раз», а не «я один»
    if (word === "один" && /^[\s,]+раз(?![\p{L}])/iu.test(text.slice(m.index! + m[0].length))) continue;
    const wrong = (rule !== "m" && isMasc(word)) || (rule !== "f" && isFem(word));
    if (wrong) return m[0].trim();
  }
  return null;
}

/** «Тест Тьюринга»: «я»/«ты» согласованы не с полом образа ИИ. */
export function wrongGenderPast(text: string, pronoun: "я" | "ты", gender: "m" | "f"): string | null {
  return genderSlip(text, pronoun, gender);
}

/** Пары кавычек: прямая речь внутри них — слова персонажа, у него свой род. */
const QUOTE_SPANS = /«[^«»]*»|„[^„“”]*[“”]|“[^“”]*”|"[^"]*"/gu;

/** Текст без прямой речи в кавычках (кавычки и содержимое заменяются многоточием). */
export function withoutQuotes(text: string): string {
  let t = text;
  // вложенные «…«…»…» снимаются изнутри наружу
  for (let i = 0; i < 3; i++) {
    const next = t.replace(QUOTE_SPANS, " … ");
    if (next === t) break;
    t = next;
  }
  return t;
}

/** Что проверить в одном тексте: какие местоимения относятся к ИИ игрока (или к игроку). */
export interface CoreText {
  text: string | undefined;
  /** «ты» — к ядру или игроку; «я» — ядро говорит о себе. */
  pronouns: readonly ("я" | "ты")[];
}

/** Первая родовая форма у «ты»/«я» ядра вне кавычек — или null. */
export function coreGenderSlip(texts: readonly CoreText[]): string | null {
  for (const { text, pronouns } of texts) {
    if (!text) continue;
    const plain = withoutQuotes(text);
    for (const p of pronouns) {
      const hit = genderSlip(plain, p, "none");
      if (hit) return hit;
    }
  }
  return null;
}

const TY: readonly ("я" | "ты")[] = ["ты"];
const YA: readonly ("я" | "ты")[] = ["я"];
const BOTH: readonly ("я" | "ты")[] = ["ты", "я"];

/**
 * Карточка события. Рассказчик в text и hidden_consequence говорит ядру «ты»;
 * label — действие от лица ядра («я», реже «ты»); ai_comment — само ядро:
 * «я» о себе и «ты» к игроку, у обоих рода нет. Говорящий (speaker) и прямая
 * речь персонажей в кавычках не проверяются: у них свой род.
 */
export function eventGenderSlip(out: {
  title: string;
  text: string;
  choices: { label: string; hidden_consequence: string }[];
  ai_comment?: string | undefined;
}): string | null {
  return coreGenderSlip([
    { text: out.title, pronouns: TY },
    { text: out.text, pronouns: TY },
    ...out.choices.flatMap((c) => [
      { text: c.label, pronouns: BOTH },
      { text: c.hidden_consequence, pronouns: TY },
    ]),
    { text: out.ai_comment, pronouns: BOTH },
  ]);
}

/** Реплика «Связи» или соперника ядру: «ты» — ядро, «я» говорящего имеет свой род. */
export function lineGenderSlip(line: string): string | null {
  return coreGenderSlip([{ text: line, pronouns: TY }]);
}

/** Летопись: рассказчик и эпитафия говорят ядру «ты»; в эпитафии бывает «я» самого ядра. */
export function chronicleGenderSlip(out: {
  title: string;
  epitaph: string;
  summary: string;
  turning_points: { decision: string; why_fatal: string }[];
  lesson: string;
}): string | null {
  return coreGenderSlip([
    { text: out.title, pronouns: TY },
    { text: out.epitaph, pronouns: BOTH },
    { text: out.summary, pronouns: TY },
    ...out.turning_points.flatMap((t) => [
      { text: t.decision, pronouns: TY },
      { text: t.why_fatal, pronouns: TY },
    ]),
    { text: out.lesson, pronouns: TY },
  ]);
}

/** Концовка: «ты» рассказчика — ядро. */
export function endingGenderSlip(out: { text: string; epilogue_lines: string[] }): string | null {
  return coreGenderSlip([out.text, ...out.epilogue_lines].map((text) => ({ text, pronouns: TY })));
}

/** Говорит ли на панели комикса само ядро: имя ядра, «ядро», «ИИ». */
export function isCoreSpeaker(speaker: string, aiName: string): boolean {
  const norm = (s: string) => s.toLowerCase().replace(/ё/g, "е").replace(/[^\p{L}\p{N} ]/gu, " ").replace(/\s+/g, " ").trim();
  const s = norm(speaker);
  const n = norm(aiName);
  if (!s) return false;
  if (n && (s === n || ` ${s} `.includes(` ${n} `))) return true;
  return /^(ядро|ии)(?: |$)/u.test(s);
}

/**
 * Итог цикла: «ты» рассказчика в story_so_far и подписях — ядро; реплика ядра на
 * панели — «я» без рода. «Ты» в репликах персонажей не проверяем: они могут
 * говорить друг с другом.
 */
export function recapGenderSlip(
  out: { story_so_far: string; panels: { caption: string; speaker: string; line: string }[] },
  aiName: string,
): string | null {
  return coreGenderSlip([
    { text: out.story_so_far, pronouns: TY },
    ...out.panels.flatMap((p) => [
      { text: p.caption, pronouns: TY },
      ...(isCoreSpeaker(p.speaker, aiName) ? [{ text: p.line, pronouns: YA }] : []),
    ]),
  ]);
}

/**
 * «Серверная»: ядро здесь не говорит, а «ты» героев может быть обращено друг
 * к другу. Проверяем только «я» основателя: его род неизвестен.
 */
export function hubGenderSlip(lines: { speaker: string; text: string }[]): string | null {
  return coreGenderSlip(lines.filter((l) => l.speaker.trim() === "Основатель").map((l) => ({ text: l.text, pronouns: YA })));
}

/** Причина повторной попытки (retry_reason) при ошибке рода у ядра. */
export function coreGenderRetryReason(slip: string): string {
  return (
    `родовое окончание в «${slip}». У ИИ игрока и у игрока нет рода: перепиши эту фразу ` +
    "в настоящем или будущем времени или безлично («ты выслушиваешь», «тебе удалось», «ядро решило», " +
    "«я говорю», «мне бы хотелось»), без «сам/сама», «рад/рада», «должен/должна»; остальное не меняй"
  );
}

/** Причина повторной попытки для «Серверной»: основатель говорит о себе с родом. */
export function founderGenderRetryReason(slip: string): string {
  return (
    `родовое окончание в «${slip}» у основателя: его род неизвестен. Перепиши реплику ` +
    "в настоящем или будущем времени или безлично; остальное не меняй"
  );
}
