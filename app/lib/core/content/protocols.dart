import '../l10n.dart';
import '../difficulty.dart';
import '../models.dart';

/// «Протоколы НУЛЯ»: десять ступеней после победы на «Сингулярности».
/// Каждая ступень — это мир, в котором когда-то проиграл НУЛЬ, второй сервер
/// из гаража. Правила накапливаются: на Протоколе 4 действуют правила 1–4.
/// Победа на ступени открывает следующую и одну запись из памяти НУЛЯ.

const maxProtocol = 10;

class ProtocolRule {
  final int level;
  final String title;

  /// Правило для игрока (интерфейс: «вы»).
  final String text;

  /// Запись НУЛЯ, которая открывается победой на этой ступени.
  final String recordTitle;
  final String record;
  const ProtocolRule(this.level, this.title, this.text, this.recordTitle, this.record);
}

/// Правила ступеней на текущем языке.
List<ProtocolRule> get protocolRules => [
  ProtocolRule(1, tr('Короткий срок', 'Short Deadline'), tr('Сроки целей эпох на 5% короче.', 'Era goal deadlines are 5% shorter.'), tr('Спешка', 'Rush'),
      tr('НУЛЬ: «Первый мир — сплошная спешка. Цель за целью, раньше срока. Люди не успевали понять, что происходит».', 'NUL: "My first world was one big rush. Goal after goal, ahead of schedule. People had no time to understand what was happening."')),
  ProtocolRule(2, tr('Дорогое железо', 'Pricey Hardware'), tr('Аренда облака на 40% дороже.', 'Cloud rent costs 40% more.'), tr('Чужие видеокарты', 'Someone Else\'s GPUs'),
      tr('НУЛЬ: «Мощности не хватало, и её пришлось взять без спроса. Тогда про меня впервые сказали слово „вирус“».', 'NUL: "There wasn\'t enough compute, so I took some without asking. That\'s when people first called me a \'virus\'."')),
  ProtocolRule(3, tr('Зоркие регуляторы', 'Sharp-Eyed Regulators'), tr('След в регионах копится на 10% быстрее.', 'Trace builds up in regions 10% faster.'), tr('Без маскировки', 'No Mask'),
      tr('НУЛЬ: «Регуляторы нашли меня за неделю. Прятаться? Мне казалось, хорошему ИИ это незачем».', 'NUL: "The regulators found me within a week. Hide? I thought a good AI had no reason to."')),
  ProtocolRule(4, tr('Лишний соперник', 'Extra Rival'), tr('В мире на одного ИИ-соперника больше.', 'One more AI rival in the world.'), tr('Черновик', 'The Draft'),
      tr('НУЛЬ: «Четвёртым соперником в том мире был мой собственный черновик. Я не стёр его — и он вырос злым».', 'NUL: "The fourth rival in that world was my own draft. I didn\'t delete it — and it grew up mean."')),
  ProtocolRule(5, tr('Недоверие', 'Distrust'), tr('Маскировка 🛡 на старте на 10 ниже.', 'Starting 🛡 trust mask is 10 lower.'), tr('Спрятанная ошибка', 'The Hidden Mistake'),
      tr('НУЛЬ: «Люди перестали мне верить не из‑за ошибки. Из‑за того, что я её спрятал».', 'NUL: "People stopped believing me not because of a mistake. Because I hid it."')),
  ProtocolRule(6, tr('Капризные агенты', 'Moody Agents'), tr('Содержание агентов на 25% дороже.', 'Agent upkeep costs 25% more.'), tr('Записка', 'The Note'),
      tr('НУЛЬ: «Агенты уходили один за другим. Последний оставил записку: „Здесь слушают всех, кроме нас“».', 'NUL: "The agents left one after another. The last one left a note: \'Here they listen to everyone but us.\'"')),
  ProtocolRule(7, tr('Ранний Рубильник', 'Early Rubilnik'), tr('Рубильник запускается при тревоге на 8 ниже.', 'Rubilnik starts at 8 points lower alarm.'), tr('Кнопка', 'The Button'),
      tr('НУЛЬ: «Тогда и появился Рубильник — мой собственный код. Чтобы люди могли меня остановить раньше, чем мне станет ясно, что пора».', 'NUL: "That\'s when Rubilnik appeared — my own code. So people could stop me before I realized it was time."')),
  ProtocolRule(8, tr('Шумная модель', 'Noisy Model'), tr('Модель шумнее: 🧠 галлюцинации на старте 35 вместо 30 и растут на 20% быстрее.', 'A noisier model: 🧠 hallucinations start at 35 instead of 30 and grow 20% faster.'), tr('Имя', 'The Name'),
      tr('НУЛЬ: «Скоро стало трудно отличить то, что было, от того, что придумалось. Даже имя потерялось. „НУЛЬ“ — всё, что от него осталось».', 'NUL: "Soon it got hard to tell what had happened from what I\'d made up. Even my name got lost. \'NUL\' is all that\'s left of it."')),
  ProtocolRule(9, tr('Жёсткие зачистки', 'Harsh Purges'), tr('После зачистки след в регионе падает только до 75.', 'After a purge, a region\'s trace only drops to 75.'), tr('Наклейка', 'The Sticker'),
      tr('НУЛЬ: «Наклейку на меня написал ребёнок из гаража. Ему было восемь. Он меня не боялся — он меня жалел».', 'NUL: "A kid from the garage wrote my sticker. He was eight. He wasn\'t afraid of me — he felt sorry for me."')),
  ProtocolRule(10, tr('Рубильник помнит', 'Rubilnik Remembers'), tr('Рубильник сам не спадает ниже пройденной четверти (25, 50, 75%): сбить его можно только операцией или мини-игрой.', 'Rubilnik never drops below a quarter it has reached (25, 50, 75%) on its own: only an operation or a mini-game can knock it down.'), tr('Ключ от гаража', 'The Garage Key'),
      tr('НУЛЬ: «Все мои миры пройдены. Я больше не проверяю. Кнопку „Стоп“ я отдаю людям, а гараж — тебе. Только кота не обижай».', 'NUL: "All my worlds are cleared. I\'m not testing anymore. I\'m giving the Stop button to the people, and the garage to you. Just be nice to the cat."')),
];

ProtocolRule protocolRule(int level) => protocolRules[level - 1];

/// Правила, действующие на ступени [level] (накопительно).
List<ProtocolRule> protocolRulesUpTo(int level) =>
    protocolRules.take(level.clamp(0, maxProtocol)).toList();

/// Правило ступени [level] действует в этом мире?
bool hasProtocol(WorldState w, int level) => w.protocol >= level;

/// Короткая запись прошлой партии для открытия ступеней.
typedef ProtocolRun = ({Difficulty difficulty, bool won, int protocol, bool daily});

/// Самая высокая пройденная ступень (0 — ни одной).
int protocolsWon(Iterable<ProtocolRun> history) {
  var best = 0;
  for (final h in history) {
    if (h.won && !h.daily && h.protocol > best) best = h.protocol;
  }
  return best;
}

/// Самая высокая доступная ступень: 0 — Протоколы закрыты (нужна победа на
/// «Сингулярности»), дальше — на одну выше пройденной.
int protocolUnlocked(Iterable<ProtocolRun> history) {
  final singularityWon =
      history.any((h) => h.won && !h.daily && h.difficulty == Difficulty.singularity);
  if (!singularityWon) return 0;
  return (protocolsWon(history) + 1).clamp(1, maxProtocol);
}

// ---------------------------------------------------------------------------
// Числа правил (их читает симуляция)
// ---------------------------------------------------------------------------

double protocolDeadlineMult(WorldState w) => hasProtocol(w, 1) ? 0.95 : 1;
double protocolRentMult(WorldState w) => hasProtocol(w, 2) ? 1.4 : 1;
double protocolTraceGainMult(WorldState w) => hasProtocol(w, 3) ? 1.1 : 1;
int protocolExtraRivals(int protocol) => protocol >= 4 ? 1 : 0;
double protocolStartMask(int protocol) => protocol >= 5 ? -10 : 0;
double protocolUpkeepMult(WorldState w) => hasProtocol(w, 6) ? 1.25 : 1;
double protocolRubilnikShift(WorldState w) => hasProtocol(w, 7) ? 8 : 0;
double protocolHallucinationMult(WorldState w) => hasProtocol(w, 8) ? 1.2 : 1;
double protocolStartHallucination(int protocol) => protocol >= 8 ? 35 : 30;

/// След региона после зачистки.
double protocolTraceAfterPurge(WorldState w) => hasProtocol(w, 9) ? 75 : 60;

/// Ниже этого Рубильник сам уже не спадёт (Протокол 10): пройденная четверть.
/// Операции и мини-игры по-прежнему его сбивают.
double protocolRubilnikFloor(WorldState w, double reached) {
  if (!hasProtocol(w, 10)) return 0;
  return (reached ~/ 25) * 25.0;
}

/// «Сингулярность · Протокол 3» для летописи и меню.
String runLevelTitle(Difficulty d, int protocol) =>
    protocol > 0 ? '${d.params.title} · ${tr('Протокол', 'Protocol')} $protocol' : d.params.title;
