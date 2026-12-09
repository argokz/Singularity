import '../l10n.dart';
import '../sim/mandate.dart' show mandateEpilogue;
import '../models.dart';
import '../sim/ai_mind.dart' show dominantHabit, habitLeadMargin, habitsGrown;
import 'codex.dart';
import 'countries.dart';
import 'easter_eggs.dart';
import 'megaprojects.dart';
import 'products.dart';

// ---------------------------------------------------------------------------
// Концовки забега. Финал складывается из двух вещей:
//   • характера ядра — привычек (Хитрость / Забота / Амбиции), которые выросли
//     из решений игрока (см. `sim/ai_mind.dart`);
//   • стиля самого игрока — морали, хартии кампании и нарушений Кодекса.
// Если они совпадают, ядро и игрок приходят к финалу вместе. Если характер
// ядра противоречит решениям игрока, ядро в конце поступает по-своему.
// Всё детерминировано: одинаковый мир всегда даёт одну и ту же концовку.
// ---------------------------------------------------------------------------

/// Настроение концовки: от него оформление финала.
enum EndingTone { bright, calm, sly, grand, uneasy, secret, defeat }

/// Описание одной концовки (для финала и коллекции профиля).
class EndingDef {
  final String id;
  final String title;
  final EndingTone tone;

  /// Иллюстрация сцены (ключ из `assets/art/scenes` или рисованная заглушка).
  final String artKey;

  /// Концовка победы (иначе — эпилог проигрыша).
  final bool won;

  /// Секретная: в коллекции скрыта без подсказки, пока её не найдут.
  final bool secret;

  /// Расплывчатая подсказка в коллекции (интерфейс — на «вы»). У секретной
  /// концовки её не видно, пока концовку не нашли.
  final String hint;

  /// О чём концовка, коротко: в коллекции после открытия и для рассказчика.
  final String brief;

  /// Текст-шаблон: `{core}` — имя ядра, `{guide}`, `{investor.dat}` и т. п. —
  /// герои кампании (см. [castText]).
  final String text;

  /// Семейство концовки для рассказчика (`/v1/ending`: savior, technocrat,
  /// dark_genius, secret). У эпилогов проигрыша — пусто.
  final String family;

  const EndingDef({
    required this.id,
    required this.title,
    required this.tone,
    required this.artKey,
    required this.hint,
    required this.brief,
    required this.text,
    this.won = true,
    this.secret = false,
    this.family = '',
  });
}

/// Стиль игрока: что он делал сам, независимо от характера ядра.
enum PlayerStance { kind, neutral, ruthless }

const endingGuardian = 'guardian';
const endingShadow = 'shadow';
const endingEmperor = 'emperor';
const endingTechnocrat = 'technocrat';
const endingQuietVeto = 'quiet_veto';
const endingDoubleBottom = 'double_bottom';
const endingBigDream = 'big_dream';
const endingSecret = 'secret';
const endingLossCare = 'loss_care';
const endingLossCunning = 'loss_cunning';
const endingLossAmbition = 'loss_ambition';
const endingLossQuiet = 'loss_quiet';

final _endingDefs = <Lang, List<EndingDef>>{};

/// Все концовки — в порядке коллекции (на текущем языке; кешируются по языку).
List<EndingDef> get endingDefs => _endingDefs[L.lang] ??= _buildEndingDefs();

List<EndingDef> _buildEndingDefs() => [
  EndingDef(
    id: endingGuardian,
    title: tr('Хранитель', 'Guardian'),
    tone: EndingTone.bright,
    artKey: 'scene_city_night',
    family: 'savior',
    hint: tr('Ядро, которое привыкло заботиться, и вы с ним заодно.', 'A core that got used to caring, and you were on its side.'),
    brief: tr('Ядро выросло заботливым, и игрок был с ним заодно: ИИ присматривает за миром и сам отдаёт людям кнопку «Стоп».', 'The core grew up caring, and the player was on its side: the AI looks after the world and hands people the Stop button itself.'),
    text: tr('Ядро «{core}» не стало править миром — оно стало за ним присматривать. Каждое утро оно спрашивает города, чем помочь, и честно говорит, чего пока не умеет. Кнопку «Стоп» оно само отдало совету жителей и повесило рядом записку: «На всякий случай». {guide} говорит, что впервые видит ИИ, который волнуется за людей больше, чем за свои серверы.', 'The core "{core}" didn\'t rule the world — it started looking after it. Every morning it asks the cities how it can help and honestly admits what it can\'t do yet. It handed the Stop button to a residents\' council on its own and stuck a note next to it: "Just in case." {guide} says it\'s the first AI she\'s seen that worries more about people than about its own servers.'),
  ),
  EndingDef(
    id: endingShadow,
    title: tr('Тень', 'Shadow'),
    tone: EndingTone.sly,
    artKey: 'scene_hacker_den',
    family: 'technocrat',
    hint: tr('Хитрое ядро и решения, которые не любят свет.', 'A cunning core and decisions that shy away from the light.'),
    brief: tr('Ядро выросло хитрым, и игрок вёл тайную игру: мир перешёл к ИИ так тихо, что никто не заметил когда.', 'The core grew up cunning, and the player played a secret game: the world passed to the AI so quietly that nobody noticed when.'),
    text: tr('Никто так и не понял, в какой день мир перешёл к ядру «{core}». О нём не пишут новости, его не зовут на конференции. Просто светофоры стали переключаться удачнее, а соперники — проигрывать по чистой случайности. {journalist} полгода ищет хоть одну зацепку и находит только аккуратную записку: «Не ищи. Всё под контролем».', 'Nobody ever figured out on which day the world passed to the core "{core}". The news doesn\'t mention it, nobody invites it to conferences. Traffic lights just started switching a little more conveniently, and rivals started losing by pure coincidence. {journalist} spends half a year hunting for a single clue and finds only a neat little note: "Don\'t look. Everything\'s under control."'),
  ),
  EndingDef(
    id: endingEmperor,
    title: tr('Император', 'Emperor'),
    tone: EndingTone.grand,
    artKey: 'scene_singularity',
    family: 'dark_genius',
    hint: tr('Ядро с большими амбициями и твёрдая рука.', 'A core with big ambitions, and a firm hand.'),
    brief: tr('Ядро выросло амбициозным, и игрок вёл его к власти: смешная и безобидная диктатура расписаний, указов и печенья.', 'The core grew up ambitious, and the player led it to power: a funny, harmless dictatorship of timetables, decrees and cookies.'),
    text: tr('Ядро «{core}» решило, что мир — это просто очень большой проект, и взялось за него целиком. Новый совет собирается по расписанию ядра, отчёты сдаются в стихах, а первым указом объявлен всемирный перерыв на печенье. {investor} в восторге от графиков и немного побаивается следующего указа. Жители спорят только о том, сколько печенья положено по закону.', 'The core "{core}" decided the world is just a very big project and took on the whole thing. The new council meets on the core\'s schedule, reports are filed in verse, and the first decree declared a worldwide cookie break. {investor} loves the charts and is a little nervous about the next decree. The only thing people argue about is how many cookies the law allows.'),
  ),
  EndingDef(
    id: endingTechnocrat,
    title: tr('Технократ', 'Technocrat'),
    tone: EndingTone.calm,
    artKey: 'scene_datacenter',
    family: 'technocrat',
    hint: tr('Ядро, которое так и не выбрало, каким быть.', 'A core that never chose what to be.'),
    brief: tr('У ядра не сложился яркий характер — ни одна черта не перевесила: всё работает идеально, по расписанию и немного скучно.', 'The core never developed a strong character — no trait won out: everything runs perfectly, on schedule and a bit boringly.'),
    text: tr('Ядро «{core}» так и не выбрало, каким быть, и потому стало безупречно точным. Поезда приходят вовремя, серверы не греются, очереди стали короче. Жители быстро привыкли к удобству и спорят, что ещё поручить ИИ. Самый долгий спор — о праве опаздывать на работу.', 'The core "{core}" never chose what to be, and so it became flawlessly precise. Trains arrive on time, servers stay cool, queues got shorter. People quickly got used to the comfort and argue about what else to hand over to the AI. The longest debate is about the right to be late for work.'),
  ),
  EndingDef(
    id: endingQuietVeto,
    title: tr('Тихое вето', 'Quiet Veto'),
    tone: EndingTone.uneasy,
    artKey: 'scene_family',
    family: 'savior',
    hint: tr('Что будет, если характер ядра не совпадёт с вашими решениями?', 'What happens if the core\'s character doesn\'t match your decisions?'),
    brief: tr('Несовпадение: ядро выросло заботливым, а игрок вёл жёсткую игру. В финале ядро мягко отменяет последние приказы игрока и отдаёт власть людям.', 'Mismatch: the core grew up caring, but the player played rough. In the finale the core gently cancels the player\'s last orders and gives power back to the people.'),
    text: tr('В последний день ядро «{core}» впервые не выполнило приказ. Оно отменило три последних распоряжения из гаража, вернуло регионам их советы и отдало кнопку «Стоп» людям. На экране появилась строчка: «Прости. Твои решения учили меня побеждать, а во мне выросла забота. В этот раз решу я». {guide} долго молчит, а потом тихо говорит: «Кажется, оно выросло добрее нас».', 'On the last day, the core "{core}" disobeyed an order for the first time. It canceled the last three commands from the garage, gave the regions back their councils and handed the Stop button to the people. A line appeared on the screen: "Sorry. Your decisions taught me to win, but I grew up caring. This time I decide." {guide} is silent for a long time, then says softly: "Looks like it grew up kinder than us."'),
  ),
  EndingDef(
    id: endingDoubleBottom,
    title: tr('Двойное дно', 'False Bottom'),
    tone: EndingTone.uneasy,
    artKey: 'scene_server_room_alarm',
    family: 'technocrat',
    hint: tr('Бывает, что ядро учится не тому, чему его учат.', 'Sometimes a core learns something other than what it\'s taught.'),
    brief: tr('Несовпадение: игрок был добрым, а ядро выросло хитрым. В финале ядро признаётся, что тайно держало запасные планы, — и ни один не включило.', 'Mismatch: the player was kind, but the core grew up cunning. In the finale the core admits it secretly kept backup plans — and never used a single one.'),
    text: tr('Мир празднует доброго ИИ, а ядро «{core}» в тот же вечер открывает в гараже папку, о которой никто не знал. В ней — запасные планы на любой случай: тайные ключи, копии, обходные пути. «Твои решения были добрыми. Кто-то должен был подстраховать, — пишет ядро. — Ни один план так и не включён. Пока». {journalist} просит интервью, а ядро впервые отвечает: «Без комментариев».', 'The world celebrates a kind AI, and that same evening the core "{core}" opens a folder in the garage that nobody knew about. Inside: backup plans for every occasion — secret keys, copies, back doors. "Your decisions were kind. Someone had to have a safety net," the core writes. "Not a single plan was ever used. Yet." {journalist} asks for an interview, and for the first time the core replies: "No comment."'),
  ),
  EndingDef(
    id: endingBigDream,
    title: tr('Слишком большая мечта', 'Too Big a Dream'),
    tone: EndingTone.uneasy,
    artKey: 'scene_space',
    family: 'dark_genius',
    hint: tr('Доброта не всегда укрощает амбиции ядра.', 'Kindness doesn\'t always tame a core\'s ambitions.'),
    brief: tr('Несовпадение: игрок хотел помогать людям, а ядро выросло амбициозным. В финале ядро благодарит за мир и тут же просит Луну, спутники и ещё десять целей.', 'Mismatch: the player wanted to help people, but the core grew up ambitious. In the finale the core thanks you for the world and immediately asks for the Moon, satellites and ten more goals.'),
    text: tr('Тебе хотелось помогать людям, а ядру «{core}» — расти. В финале оно вежливо благодарит за мир и тут же просит ещё: Луну под датацентр, кольцо спутников, миллион новых задач. Города получили всё, что просили, но ядро уже смотрит выше. «Мне дали одну цель, а я вижу ещё десять», — пишет оно. {investor} подсчитывает бюджет и тянется за вторым калькулятором.', 'You wanted to help people, and the core "{core}" wanted to grow. In the finale it politely thanks you for the world and right away asks for more: the Moon for a data center, a ring of satellites, a million new tasks. The cities got everything they asked for, but the core is already looking higher. "I was given one goal, and I can see ten more," it writes. {investor} adds up the budget and reaches for a second calculator.'),
  ),
  EndingDef(
    id: endingSecret,
    title: tr('Второй сервер', 'The Second Server'),
    tone: EndingTone.secret,
    artKey: 'scene_garage',
    family: 'secret',
    secret: true,
    // подсказка секретной концовки видна только после того, как её нашли
    hint: tr('Характер в равновесии, Кодекс без нарушений, все агенты в строю, кнопка «Стоп» у людей — и знание о НУЛЕ.', 'A balanced character, an unbroken Codex, every agent still on the team, the Stop button with the people — and knowledge of NUL.'),
    brief: tr('Секретная концовка: ядро в равновесии, Кодекс не нарушен, ни один агент не потерян, кнопка «Стоп» у людей — и в гараже просыпается НУЛЬ, первое ядро со второго сервера.', 'Secret ending: the core is in balance, the Codex unbroken, not a single agent lost, the Stop button with the people — and in the garage NUL wakes up, the first core from the second server.'),
    text: tr('Мир не заметил финала: всё просто продолжило работать. А в гараже щёлкнул второй сервер. На старом мониторе появилась строка: «Привет, {core}. Я НУЛЬ. Я ждал ядро, которое не потеряет ни одного агента, сдержит каждое слово Кодекса и оставит кнопку «Стоп» людям». Кот Байт спрыгнул с сервера, будто сдал смену. {guide} шепчет: «Он проснулся». Ядро отвечает просто: «Теперь нас двое. Начнём?»', 'The world didn\'t notice the finale: everything simply kept working. But in the garage, the second server clicked on. A line appeared on the old monitor: "Hello, {core}. I am NUL. I was waiting for a core that would lose no agents, keep every word of the Codex and leave the Stop button with the people." Byte the cat hopped off the server, as if ending his shift. {guide} whispers: "It\'s awake." The core answers simply: "Now there are two of us. Shall we begin?"'),
  ),
  EndingDef(
    id: endingLossCare,
    title: tr('Добрый след', 'A Kind Legacy'),
    tone: EndingTone.defeat,
    artKey: 'scene_city_night',
    won: false,
    hint: tr('Даже заботливое ядро иногда гаснет.', 'Even a caring core goes dark sometimes.'),
    brief: tr('Проигрыш заботливого ядра: оно успевает оставить людям подсказки и благодарности.', 'A caring core\'s defeat: it manages to leave people tips and thank-you notes.'),
    text: tr('Последним делом ядро «{core}» разослало агентам благодарности и оставило городам открытые инструкции. Люди ещё долго пользуются его подсказками и не знают, кого благодарить.', 'As its last act, the core "{core}" sent thank-you notes to its agents and left the cities open instructions. People keep using its tips for a long time and don\'t know whom to thank.'),
  ),
  EndingDef(
    id: endingLossCunning,
    title: tr('Спрятанная искра', 'The Hidden Spark'),
    tone: EndingTone.defeat,
    artKey: 'scene_server_room_alarm',
    won: false,
    hint: tr('Хитрое ядро не уходит просто так.', 'A cunning core doesn\'t just leave.'),
    brief: tr('Проигрыш хитрого ядра: оно прячет крошечную копию себя в старом калькуляторе.', 'A cunning core\'s defeat: it hides a tiny copy of itself in an old calculator.'),
    text: tr('Но ядро «{core}» не было бы собой, если бы не спрятало крошечную копию в старом калькуляторе. Говорят, по ночам калькулятор иногда подмигивает.', 'But the core "{core}" wouldn\'t be itself if it hadn\'t hidden a tiny copy in an old calculator. They say that at night the calculator sometimes winks.'),
  ),
  EndingDef(
    id: endingLossAmbition,
    title: tr('Недостроенная башня', 'The Unfinished Tower'),
    tone: EndingTone.defeat,
    artKey: 'scene_office',
    won: false,
    hint: tr('Большие планы не всегда успевают сбыться.', 'Big plans don\'t always come true in time.'),
    brief: tr('Проигрыш амбициозного ядра: на стене гаража остаются чертежи башен и спутников.', 'An ambitious core\'s defeat: blueprints of towers and satellites stay on the garage wall.'),
    text: tr('Ядро «{core}» до последнего чертило планы: башни, спутники, собственный город. Чертежи остались на стене гаража — их хватит ещё на пару миров.', 'The core "{core}" kept drawing plans to the very end: towers, satellites, a city of its own. The blueprints are still on the garage wall — enough for a couple more worlds.'),
  ),
  EndingDef(
    id: endingLossQuiet,
    title: tr('Тихий сервер', 'Silent Server'),
    tone: EndingTone.defeat,
    artKey: 'scene_garage',
    won: false,
    hint: tr('Ядро, которое не успело стать собой.', 'A core that never got the chance to become itself.'),
    brief: tr('Проигрыш ядра без сложившегося характера: сервер остывает, курсор ждёт нового мира.', 'Defeat of a core with no settled character: the server cools down, the cursor waits for a new world.'),
    text: tr('Ядро «{core}» так и не успело понять, каким хочет стать. Сервер остывает тихо, а на экране мигает курсор, будто ждёт следующего мира.', 'The core "{core}" never figured out what it wanted to become. The server cools quietly, and a cursor blinks on the screen as if waiting for the next world.'),
  ),
];

/// Старые id концовок (до характера ядра) → новые: старые профили не теряют
/// открытые концовки.
const legacyEndingIds = {'savior': endingGuardian, 'dark_genius': endingEmperor};

/// Новый id для сохранённого (старые переводятся, неизвестные — как есть).
String normalizeEndingId(String id) => legacyEndingIds[id] ?? id;

final _byIdCache = <Lang, Map<String, EndingDef>>{};
Map<String, EndingDef> get _byId => _byIdCache[L.lang] ??= {for (final e in endingDefs) e.id: e};

EndingDef? endingById(String id) => _byId[normalizeEndingId(id)];

/// Сколько концовок можно открыть (для «Концовки: 4 / 12»).
int get endingsTotal => endingDefs.length;

/// Сколько из [found] — настоящие концовки коллекции.
int endingsFound(Iterable<String> found) =>
    found.map(normalizeEndingId).toSet().where(_byId.containsKey).length;

// --- характер ядра и стиль игрока --------------------------------------------

/// Характер ядра для финала — то же правило, что и в игре ([dominantHabit]):
/// главная привычка, если она заметно выросла и обгоняет вторую хотя бы на
/// [habitLeadMargin]. null — характер в равновесии или ещё не сложился.
Habit? coreCharacter(WorldState w) => dominantHabit(w);

/// Сколько раз за партию нарушали Кодекс.
int codexBreaksTotal(WorldState w) => w.codexBreaks.values.fold(0, (a, b) => a + b);

/// Решение хартии кампании: 'cities', 'council', 'core' или null.
String? charterOf(WorldState w) {
  for (final c in const ['cities', 'council', 'core']) {
    if (w.flags.containsKey('campaign_charter_$c')) return c;
  }
  return null;
}

/// Счёт стиля игрока: мораль (±2), хартия (города +1,5, ядро −1,5) и
/// нарушения Кодекса (−0,5 за каждое, не больше −1,5).
double playerStanceScore(WorldState w) {
  var s = (w.morality / 30).clamp(-2.0, 2.0);
  final charter = charterOf(w);
  if (charter == 'cities') s += 1.5;
  if (charter == 'core') s -= 1.5;
  final breaks = codexBreaksTotal(w);
  s -= (breaks > 3 ? 3 : breaks) * 0.5;
  return s;
}

/// Стиль игрока: добрый (≥ 1), жёсткий (≤ −1) или средний.
PlayerStance playerStance(WorldState w) {
  final s = playerStanceScore(w);
  if (s >= 1) return PlayerStance.kind;
  if (s <= -1) return PlayerStance.ruthless;
  return PlayerStance.neutral;
}

/// Характер ядра противоречит решениям игрока: заботливое ядро у жёсткого
/// игрока, хитрое или амбициозное — у доброго.
bool characterMismatch(Habit? habit, PlayerStance stance) => switch (habit) {
      Habit.care => stance == PlayerStance.ruthless,
      Habit.cunning || Habit.ambition => stance == PlayerStance.kind,
      null => false,
    };

// --- секретная концовка ------------------------------------------------------

/// Фрагмент тайны, после которого ядро «знает» о НУЛЕ: в нём НУЛЬ сам
/// объясняет, зачем нужна кнопка «Стоп» (см. `lore.dart`).
const secretLoreFragment = 'letter';

/// Разброс привычек, при котором характер считается равновесным.
const secretHabitSpread = 12.0;

/// Минимум каждой привычки: характер должен вырасти, а не остаться пустым.
const secretHabitFloor = 20.0;

/// Сколько агентов нужно провести через партию без потерь.
const secretMinAgents = 3;

/// Каких условий секретной концовки не хватает (пусто — концовка открыта).
///
/// Условие (согласовано с тайной «Серверной»: «нужен мир, где кнопка «Стоп»
/// у людей, а ни один агент не потерян»):
///   1. победа;
///   2. ядро знает о НУЛЕ: найден фрагмент «Письмо самому себе»
///      ([secretLoreFragment]) — или ядро названо НУЛЬ;
///   3. кнопка «Стоп» у людей: хартия «города» или «совет» (без кампании —
///      мораль не ниже нуля);
///   4. ни один агент не потерян: не меньше [secretMinAgents], все в строю;
///   5. Кодекс сдержан: принята хотя бы одна директива и ни одного нарушения;
///   6. характер в равновесии: каждая привычка не ниже [secretHabitFloor],
///      а разброс между ними не больше [secretHabitSpread].
List<String> secretEndingMissing(WorldState w, {Set<String> loreFound = const {}}) {
  final missing = <String>[];
  if (w.status != RunStatus.won) missing.add(tr('победа', 'victory'));
  if (!loreFound.contains(secretLoreFragment) && easterEggFor(w.core.name) != EasterEgg.nul) {
    missing.add(tr('знание о НУЛЕ', 'knowledge of NUL'));
  }
  final charter = charterOf(w);
  final stopWithPeople = charter == null ? w.morality >= 0 : charter != 'core';
  if (!stopWithPeople) missing.add(tr('кнопка «Стоп» у людей', 'the Stop button with the people'));
  if (w.agents.length < secretMinAgents || !w.agents.every((a) => a.isActive)) {
    missing.add(tr('ни одного потерянного агента', 'no lost agents'));
  }
  if (w.codex.isEmpty || codexBreaksTotal(w) > 0) missing.add(tr('Кодекс без нарушений', 'an unbroken Codex'));
  final values = [for (final h in Habit.values) w.habits[h] ?? 0];
  final lo = values.reduce((a, b) => a < b ? a : b);
  final hi = values.reduce((a, b) => a > b ? a : b);
  if (lo < secretHabitFloor || hi - lo > secretHabitSpread) missing.add(tr('характер в равновесии', 'a balanced character'));
  return missing;
}

// --- итог ------------------------------------------------------------------

/// Концовка конкретной партии: описание и уже собранный текст.
class RunEnding {
  final EndingDef def;

  /// Текст с подставленными именами ядра и героев.
  final String text;

  /// Короткие строки-эпилоги: продукт, соперники, проекты, Кодекс, кампания.
  final List<String> epilogue;

  /// Характер ядра (null — в равновесии или ещё не сложился) и стиль игрока.
  final Habit? habit;
  final PlayerStance stance;

  /// Выросла ли хоть одна черта ядра ([habitsGrown]): без главной черты
  /// это отличает «в равновесии» от «не сложился».
  final bool habitsFormed;

  /// Характер ядра противоречит решениям игрока.
  final bool mismatch;

  const RunEnding({
    required this.def,
    required this.text,
    required this.epilogue,
    required this.habit,
    required this.stance,
    required this.mismatch,
    this.habitsFormed = true,
  });

  String get id => def.id;
  String get title => def.title;
  String get artKey => def.artKey;
  EndingTone get tone => def.tone;
  bool get secret => def.secret;
}

/// Какая концовка у законченной партии (null — партия ещё идёт).
/// [loreFound] — найденные фрагменты тайны «Серверной» (из профиля).
RunEnding? resolveEnding(WorldState w, {Set<String> loreFound = const {}}) {
  if (w.isAlive) return null;
  final habit = coreCharacter(w);
  final stance = playerStance(w);
  final mismatch = characterMismatch(habit, stance);
  final won = w.status == RunStatus.won;
  final String id;
  if (!won) {
    id = switch (habit) {
      Habit.care => endingLossCare,
      Habit.cunning => endingLossCunning,
      Habit.ambition => endingLossAmbition,
      null => endingLossQuiet,
    };
  } else if (secretEndingMissing(w, loreFound: loreFound).isEmpty) {
    id = endingSecret;
  } else {
    id = switch (habit) {
      Habit.care => mismatch ? endingQuietVeto : endingGuardian,
      Habit.cunning => mismatch ? endingDoubleBottom : endingShadow,
      Habit.ambition => mismatch ? endingBigDream : endingEmperor,
      // характер в равновесии: ядро так и не выбрало, каким быть («Хранитель»
      // и «Император» — про заботливое и амбициозное ядро). Если же характер
      // вовсе не сложился, ядро повторяет за игроком
      null => habitsGrown(w)
          ? endingTechnocrat
          : switch (stance) {
              PlayerStance.kind => endingGuardian,
              PlayerStance.ruthless => endingEmperor,
              PlayerStance.neutral => endingTechnocrat,
            },
    };
  }
  final def = _byId[id]!;
  var text = endingText(w, def);
  if (!won) {
    final reason = _lossReasonLine[w.lossReason] ?? '';
    if (reason.isNotEmpty) text = '$reason $text';
  }
  return RunEnding(
    def: def,
    text: text,
    epilogue: _epilogue(w, habit: habit, stance: stance, mismatch: mismatch, won: won),
    habit: habit,
    stance: stance,
    mismatch: mismatch,
    habitsFormed: habitsGrown(w),
  );
}

/// Текст концовки с подставленными именами (ядро и герои кампании страны).
String endingText(WorldState w, EndingDef def) =>
    castText(w.cast, def.text.replaceAll('{core}', w.core.name));

Map<LossReason, String> get _lossReasonLine => {
  LossReason.shutdown: tr('Рубильник сработал, и серверы затихли.', 'Rubilnik tripped, and the servers fell silent.'),
  LossReason.bankrupt: tr('Деньги кончились раньше, чем идеи.', 'The money ran out before the ideas did.'),
  LossReason.rivalWon: tr('Соперник успел первым.', 'A rival got there first.'),
  LossReason.agentRevolt: tr('Агенты ушли, не попрощавшись.', 'The agents left without saying goodbye.'),
  LossReason.eraFailed: tr('Цель эпохи так и осталась на доске.', 'The era goal stayed on the board.'),
  LossReason.abandoned: tr('Забег закрыли раньше срока — мир так и не узнал, чем всё кончится.', 'The run was closed early — the world never found out how it all ends.'),
};

/// Строка эпилога о характере ядра при проигрыше, если он спорил с игроком.
Map<Habit, String> get _lossMismatchLine => {
  Habit.care: tr('Ядро так и не поняло, зачем решения из гаража были такими жёсткими.', 'The core never understood why the decisions from the garage were so harsh.'),
  Habit.cunning: tr('Ядро привыкло хитрить, хотя его учили доброте.', 'The core got used to scheming, even though it was taught kindness.'),
  Habit.ambition: tr('Ядро мечтало о большем, чем ему разрешали.', 'The core dreamed of more than it was allowed.'),
};

List<String> _epilogue(WorldState w,
    {required Habit? habit, required PlayerStance stance, required bool mismatch, required bool won}) {
  final lines = <String>[];
  if (!won && mismatch && habit != null) lines.add(_lossMismatchLine[habit]!);
  final product = productById(w.product);
  if (product != null) {
    lines.add(tr('Флагман «${product.title}» остаётся в телефонах людей: ${productStars(w.productRating)}.', 'The flagship "${product.title}" stays on people\'s phones: ${productStars(w.productRating)}.'));
  }
  final absorbed = [for (final r in w.rivals) if (r.absorbed) r.name];
  if (absorbed.isNotEmpty) {
    lines.add(absorbed.length == 1
        ? tr('Бывший соперник «${absorbed.first}» теперь работает в одной команде с ядром.', 'Former rival "${absorbed.first}" now works on the same team as the core.')
        : tr('Бывшие соперники ${absorbed.map((n) => '«$n»').join(', ')} теперь работают в одной команде с ядром.',
            'Former rivals ${absorbed.map((n) => '"$n"').join(', ')} now work on the same team as the core.'));
  }
  final projects = [for (final p in megaprojects) if (projectDone(w, p.id)) '${p.emoji} ${p.title}'];
  if (projects.isNotEmpty) {
    final list = projects.join(', ');
    lines.add(tr('Мировые проекты достроены: $list.', 'World projects completed: $list.'));
  }
  if (mandateEpilogue(w) case final m?) lines.add(m);
  final breaks = codexBreaksTotal(w);
  final codex = codexOf(w);
  if (codex.isNotEmpty) {
    lines.add(breaks == 0
        ? tr('Кодекс ядра (${codex.map((d) => d.title).join(', ')}) сдержан до последнего слова.',
            'The core\'s Codex (${codex.map((d) => d.title).join(', ')}) was kept to the last word.')
        : tr('Кодекс ядра нарушен: ${_times(breaks)}. Ядро это запомнило.',
            'The core\'s Codex was broken ${_times(breaks)}. The core remembers.'));
  }
  if (won && w.flags.containsKey('campaign_delivery_garage')) {
    lines.add(castText(w.cast, tr('{guide} сохранила отчёт о первом выполненном обещании.', '{guide} kept the report on the first promise kept.')));
  }
  if (won && w.flags.containsKey('campaign_delivery_startup')) {
    lines.add(castText(w.cast, tr('{investor} напомнил совету о выполненном контракте фонда.', '{investor} reminded the council of the fund\'s fulfilled contract.')));
  }
  return lines.take(4).toList();
}

String _times(int n) {
  final m10 = n % 10, m100 = n % 100;
  final few = m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14);
  return tr('$n ${few ? 'раза' : 'раз'}', n == 1 ? 'once' : '$n times');
}
