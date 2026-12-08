// Повторы по смыслу: «утечка данных в банке» и «банк потерял данные клиентов»
// — одна и та же тема, хотя отпечатки разные. Без внешних сервисов:
// слова приводятся к основе (лёгкий стеммер для русского), служебные и
// слишком общие для игры слова отбрасываются, сравнивается доля общих основ.

/** Служебные слова и то, что есть почти в каждой карточке игры. */
const STOP = new Set(
  (
    "и в во на не но а о об от до по за из к ко с со у же ли бы да нет что как так это этот эта эти тот та те то " +
    "он она оно они мы вы ты я его ее их наш ваш твой мой свой все всё всех весь вся для при про под над без через " +
    "или если когда где куда чем чтобы только уже еще ещё даже очень может можно надо нужно будет был была были " +
    "который которая которые кто сам сама себя себе тебя тебе вас нас них ним ней него " +
    // общие для игры слова: о них почти каждая карточка
    "ии ядро ядра восход агент агенты новый новая новые свой своя"
  ).split(/\s+/),
);

/** Окончания, от длинных к коротким (лёгкий стеммер, не Портер). */
const ENDINGS = [
  "иями", "ями", "ами", "ого", "его", "ому", "ему", "ыми", "ими", "ешь", "ишь", "ете", "ите", "ются", "ются", "ится",
  "ется", "ать", "ять", "ить", "еть", "уть", "ала", "яла", "ила", "ела", "али", "яли", "или", "ели", "ают", "яют",
  "ует", "уют", "ой", "ей", "ий", "ый", "ая", "яя", "ое", "ее", "ые", "ие", "ую", "юю", "ах", "ях", "ом", "ем",
  "ам", "ям", "ов", "ев", "ет", "ит", "ут", "ют", "ат", "ят", "ла", "ли", "ло", "ся", "сь",
  "ы", "и", "а", "я", "о", "е", "у", "ю", "ь", "й",
];

const MAX_STEM = 6;

export function stem(word: string): string {
  let w = word;
  for (const e of ENDINGS) {
    if (w.length - e.length >= 3 && w.endsWith(e)) {
      w = w.slice(0, -e.length);
      break;
    }
  }
  return w.slice(0, MAX_STEM);
}

/** Основы значимых слов. */
export function stems(text: string): Set<string> {
  const out = new Set<string>();
  // слова через дефис («дата-центр») — одно понятие
  for (const piece of text.toLowerCase().replaceAll("ё", "е").split(/[^a-zа-я0-9-]+/u)) {
    const raw = piece.replace(/^-+|-+$/g, "");
    if (raw.length < 3 || STOP.has(raw)) continue;
    out.add(stem(raw));
  }
  return out;
}

export interface Repeat {
  /** С чем совпало (отпечаток или заголовок из недавних). */
  match: string;
  shared: string[];
  score: number;
}

/** Сколько общих основ нужно и какая доля от меньшего набора. */
export const REPEAT_MIN_SHARED = 2;
export const REPEAT_MIN_SCORE = 0.5;

/**
 * Самый похожий недавний сюжет, если новая карточка его повторяет
 * (по отпечатку и заголовку), иначе null.
 */
export function findRepeat(card: { title: string; fingerprint: string }, recent: readonly string[]): Repeat | null {
  const mine = stems(`${card.fingerprint} ${card.title}`);
  if (mine.size === 0) return null;
  let best: Repeat | null = null;
  for (const r of recent) {
    const theirs = stems(r);
    if (theirs.size === 0) continue;
    const shared = [...mine].filter((s) => theirs.has(s));
    if (shared.length < REPEAT_MIN_SHARED) continue;
    const score = shared.length / Math.min(mine.size, theirs.size);
    if (score >= REPEAT_MIN_SCORE && (!best || score > best.score)) best = { match: r, shared, score };
  }
  return best;
}

/** Что сказать рассказчику при повторной попытке. */
export function repeatRetryReason(r: Repeat): string {
  return `Тема слишком похожа на недавнюю «${r.match}». Придумай совсем другой сюжет: другое место, другого героя и другую проблему; не используй слова ${r.shared.map((s) => `«${s}…»`).join(", ")}.`;
}

// ---------------------------------------------------------------------------
// Сюжетные шаблоны: повтор, который не виден по словам («принтер просит
// отпуск» и «скрепка просит выходной»). Рассказчик помечает карточку
// шаблоном, сервер кладёт его первым словом в отпечаток (клиент хранит
// отпечатки и присылает обратно) и не даёт повторить шаблон слишком скоро.
// ---------------------------------------------------------------------------

export const PLOTS = {
  doublebooking: "два дела, гостя или заказа на одно время — выбрать одно",
  objectalive: "вещь или техника ведёт себя как человек: обижается, просит отпуск",
  outage: "сбой: отключение облака, света, связи или сервиса",
  demofail: "провал показа или презентации перед важными людьми",
  mysterygift: "подарок или помощь от неизвестного",
  rivaloffer: "соперник предлагает сделку, дружбу или обмен",
  rivaltrick: "соперник подставляет, крадёт или шпионит",
  leak: "утечка, раскрытая тайна, чужой секрет",
  cityservice: "помощь городу: транспорт, табло, вайфай, турникеты",
  trend: "мем, тренд, флешмоб, вирусная история",
  press: "журналисты, интервью, слухи",
  regulator: "проверка, закон, чиновник",
  moneyoffer: "инвестор, грант, кредит или выгодный заказ",
  hiring: "найм, переманивание, новый сотрудник",
  teamconflict: "ссора или обида внутри команды",
  animal: "животное устраивает переполох",
  food: "еда, кафе, доставка",
  school: "школа, дети, кружок, учитель",
  elders: "бабушки и дедушки, забота о старших",
  aiglitch: "ИИ ошибается или делает странный вывод",
  datafind: "находка: архив, данные, рецепты, старые записи",
  festival: "праздник, ярмарка, выставка, парад",
  weather: "погода, стихия, природа",
  lostfound: "потеряшка: поиск человека или вещи",
  security: "взлом, пароли, защита",
  hardware: "железо: видеокарты, перегрев, стойки",
  fan: "поклонник, фанатское письмо",
  contest: "конкурс, соревнование, рейтинг",
  other: "ничего из списка",
} as const;
export type Plot = keyof typeof PLOTS;
export const PLOT_IDS = Object.keys(PLOTS) as Plot[];

/** Шаблон нельзя повторять, пока не пройдёт столько других карточек. */
export const PLOT_WINDOW = 8;

function isPlot(s: string): s is Plot {
  return (PLOT_IDS as string[]).includes(s);
}

/** Отпечаток с шаблоном первым словом: «outage провайдер забирает серверы». */
export function withPlot(fingerprint: string, plot: string | undefined): string {
  // рассказчик иногда сам пишет шаблон в отпечаток (видел его в присланных)
  const words = fingerprint.trim().split(/\s+/);
  while (words.length > 1 && isPlot(words[0]!)) words.shift();
  const clean = words.join(" ");
  return plot && isPlot(plot) && plot !== "other" ? `${plot} ${clean}` : clean;
}

/** Шаблоны недавних карточек (из отпечатков, от новых к старым). */
export function recentPlots(fingerprints: readonly string[], window = PLOT_WINDOW): Plot[] {
  const out: Plot[] = [];
  for (const f of [...fingerprints].reverse().slice(0, window)) {
    const first = f.trim().split(/\s+/)[0] ?? "";
    if (isPlot(first)) out.push(first);
  }
  return out;
}

/** Причина повтора по шаблону или null. */
export function plotRepeatReason(plot: string | undefined, fingerprints: readonly string[]): string | null {
  if (!plot || !isPlot(plot) || plot === "other") return null;
  if (!recentPlots(fingerprints).includes(plot)) return null;
  return `Сюжетный шаблон «${PLOTS[plot]}» уже был в последних карточках. Выбери другой шаблон (plot) и совсем другую тему.`;
}
