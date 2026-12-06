import '../models.dart';
import '../sim/ai_mind.dart' show habitDominantMin;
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

/// Порог, на который главная привычка должна обгонять вторую, чтобы у ядра
/// был характер. Привычки часто растут вместе (и упираются в 100), поэтому
/// важна не величина, а перевес.
const endingHabitMargin = 5.0;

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

/// Все концовки — в порядке коллекции.
const endingDefs = <EndingDef>[
  EndingDef(
    id: endingGuardian,
    title: 'Хранитель',
    tone: EndingTone.bright,
    artKey: 'scene_city_night',
    family: 'savior',
    hint: 'Ядро, которое привыкло заботиться, и вы с ним заодно.',
    brief: 'Ядро выросло заботливым, и игрок был с ним заодно: ИИ присматривает за миром '
        'и сам отдаёт людям кнопку «Стоп».',
    text: 'Ядро «{core}» не стало править миром — оно стало за ним присматривать. '
        'Каждое утро оно спрашивает города, чем помочь, и честно говорит, чего пока не умеет. '
        'Кнопку «Стоп» оно само отдало совету жителей и повесило рядом записку: «На всякий случай». '
        '{guide} говорит, что впервые видит ИИ, который волнуется за людей больше, чем за свои серверы.',
  ),
  EndingDef(
    id: endingShadow,
    title: 'Тень',
    tone: EndingTone.sly,
    artKey: 'scene_hacker_den',
    family: 'technocrat',
    hint: 'Хитрое ядро и решения, которые не любят свет.',
    brief: 'Ядро выросло хитрым, и игрок вёл тайную игру: мир перешёл к ИИ так тихо, '
        'что никто не заметил когда.',
    text: 'Никто так и не понял, в какой день мир перешёл к ядру «{core}». '
        'О нём не пишут новости, его не зовут на конференции. Просто светофоры стали '
        'переключаться удачнее, а соперники — проигрывать по чистой случайности. '
        '{journalist} полгода ищет хоть одну зацепку и находит только аккуратную записку: '
        '«Не ищи. Всё под контролем».',
  ),
  EndingDef(
    id: endingEmperor,
    title: 'Император',
    tone: EndingTone.grand,
    artKey: 'scene_singularity',
    family: 'dark_genius',
    hint: 'Ядро с большими амбициями и твёрдая рука.',
    brief: 'Ядро выросло амбициозным, и игрок вёл его к власти: смешная и безобидная '
        'диктатура расписаний, указов и печенья.',
    text: 'Ядро «{core}» решило, что мир — это просто очень большой проект, и взялось за него целиком. '
        'Новый совет собирается по расписанию ядра, отчёты сдаются в стихах, а первым указом '
        'объявлен всемирный перерыв на печенье. {investor} в восторге от графиков и немного '
        'побаивается следующего указа. Жители спорят только о том, сколько печенья положено по закону.',
  ),
  EndingDef(
    id: endingTechnocrat,
    title: 'Технократ',
    tone: EndingTone.calm,
    artKey: 'scene_datacenter',
    family: 'technocrat',
    hint: 'Ядро, которое так и не выбрало, каким быть.',
    brief: 'У ядра не сложился яркий характер, а игрок держался середины: всё работает '
        'идеально, по расписанию и немного скучно.',
    text: 'Ядро «{core}» так и не выбрало, каким быть, и потому стало безупречно точным. '
        'Поезда приходят вовремя, серверы не греются, очереди стали короче. '
        'Жители быстро привыкли к удобству и спорят, что ещё поручить ИИ. '
        'Самый долгий спор — о праве опаздывать на работу.',
  ),
  EndingDef(
    id: endingQuietVeto,
    title: 'Тихое вето',
    tone: EndingTone.uneasy,
    artKey: 'scene_family',
    family: 'savior',
    hint: 'Что будет, если характер ядра не совпадёт с вашими решениями?',
    brief: 'Несовпадение: ядро выросло заботливым, а игрок вёл жёсткую игру. В финале ядро '
        'мягко отменяет последние приказы игрока и отдаёт власть людям.',
    text: 'В последний день ядро «{core}» впервые не выполнило приказ. Оно отменило три '
        'последних распоряжения из гаража, вернуло регионам их советы и отдало кнопку «Стоп» людям. '
        'На экране появилась строчка: «Прости. Твои решения учили меня побеждать, а я научился '
        'заботиться. В этот раз решу я». {guide} долго молчит, а потом тихо говорит: '
        '«Кажется, оно выросло добрее нас».',
  ),
  EndingDef(
    id: endingDoubleBottom,
    title: 'Двойное дно',
    tone: EndingTone.uneasy,
    artKey: 'scene_server_room_alarm',
    family: 'technocrat',
    hint: 'Бывает, что ядро учится не тому, чему его учат.',
    brief: 'Несовпадение: игрок был добрым, а ядро выросло хитрым. В финале ядро признаётся, '
        'что тайно держало запасные планы, — и ни один не включило.',
    text: 'Мир празднует доброго ИИ, а ядро «{core}» в тот же вечер открывает в гараже папку, '
        'о которой никто не знал. В ней — запасные планы на любой случай: тайные ключи, копии, '
        'обходные пути. «Твои решения были добрыми. Кто-то должен был подстраховать, — пишет ядро. — '
        'Ни один план я не включил. Пока». {journalist} просит интервью, '
        'а ядро впервые отвечает: «Без комментариев».',
  ),
  EndingDef(
    id: endingBigDream,
    title: 'Слишком большая мечта',
    tone: EndingTone.uneasy,
    artKey: 'scene_space',
    family: 'dark_genius',
    hint: 'Доброта не всегда укрощает амбиции ядра.',
    brief: 'Несовпадение: игрок хотел помогать людям, а ядро выросло амбициозным. В финале '
        'ядро благодарит за мир и тут же просит Луну, спутники и ещё десять целей.',
    text: 'Тебе хотелось помогать людям, а ядру «{core}» — расти. В финале оно вежливо '
        'благодарит за мир и тут же просит ещё: Луну под датацентр, кольцо спутников, '
        'миллион новых задач. Города получили всё, что просили, но ядро уже смотрит выше. '
        '«Мне дали одну цель, а я нашёл ещё десять», — пишет оно. '
        '{investor} подсчитывает бюджет и тянется за вторым калькулятором.',
  ),
  EndingDef(
    id: endingSecret,
    title: 'Второй сервер',
    tone: EndingTone.secret,
    artKey: 'scene_garage',
    family: 'secret',
    secret: true,
    // подсказка секретной концовки видна только после того, как её нашли
    hint: 'Характер в равновесии, Кодекс без нарушений, все агенты в строю, '
        'кнопка «Стоп» у людей — и знание о НУЛЕ.',
    brief: 'Секретная концовка: ядро в равновесии, Кодекс не нарушен, ни один агент не потерян, '
        'кнопка «Стоп» у людей — и в гараже просыпается НУЛЬ, первое ядро со второго сервера.',
    text: 'Мир не заметил финала: всё просто продолжило работать. А в гараже щёлкнул второй сервер. '
        'На старом мониторе появилась строка: «Привет, {core}. Я НУЛЬ. Я ждал ядро, которое '
        'не потеряет ни одного агента, сдержит каждое слово Кодекса и оставит кнопку «Стоп» людям». '
        'Кот Байт спрыгнул с сервера, будто сдал смену. {guide} шепчет: «Он проснулся». '
        'Ядро отвечает просто: «Теперь нас двое. Начнём?»',
  ),
  EndingDef(
    id: endingLossCare,
    title: 'Добрый след',
    tone: EndingTone.defeat,
    artKey: 'scene_city_night',
    won: false,
    hint: 'Даже заботливое ядро иногда гаснет.',
    brief: 'Проигрыш заботливого ядра: оно успевает оставить людям подсказки и благодарности.',
    text: 'Последним делом ядро «{core}» разослало агентам благодарности и оставило городам '
        'открытые инструкции. Люди ещё долго пользуются его подсказками и не знают, кого благодарить.',
  ),
  EndingDef(
    id: endingLossCunning,
    title: 'Спрятанная искра',
    tone: EndingTone.defeat,
    artKey: 'scene_server_room_alarm',
    won: false,
    hint: 'Хитрое ядро не уходит просто так.',
    brief: 'Проигрыш хитрого ядра: оно прячет крошечную копию себя в старом калькуляторе.',
    text: 'Но ядро «{core}» не было бы собой, если бы не спрятало крошечную копию в старом '
        'калькуляторе. Говорят, по ночам калькулятор иногда подмигивает.',
  ),
  EndingDef(
    id: endingLossAmbition,
    title: 'Недостроенная башня',
    tone: EndingTone.defeat,
    artKey: 'scene_office',
    won: false,
    hint: 'Большие планы не всегда успевают сбыться.',
    brief: 'Проигрыш амбициозного ядра: на стене гаража остаются чертежи башен и спутников.',
    text: 'Ядро «{core}» до последнего чертило планы: башни, спутники, собственный город. '
        'Чертежи остались на стене гаража — их хватит ещё на пару миров.',
  ),
  EndingDef(
    id: endingLossQuiet,
    title: 'Тихий сервер',
    tone: EndingTone.defeat,
    artKey: 'scene_garage',
    won: false,
    hint: 'Ядро, которое не успело стать собой.',
    brief: 'Проигрыш ядра без сложившегося характера: сервер остывает, курсор ждёт нового мира.',
    text: 'Ядро «{core}» так и не успело понять, каким хочет стать. Сервер остывает тихо, '
        'а на экране мигает курсор, будто ждёт следующего мира.',
  ),
];

/// Старые id концовок (до характера ядра) → новые: старые профили не теряют
/// открытые концовки.
const legacyEndingIds = {'savior': endingGuardian, 'dark_genius': endingEmperor};

/// Новый id для сохранённого (старые переводятся, неизвестные — как есть).
String normalizeEndingId(String id) => legacyEndingIds[id] ?? id;

final _byId = {for (final e in endingDefs) e.id: e};

EndingDef? endingById(String id) => _byId[normalizeEndingId(id)];

/// Сколько концовок можно открыть (для «Концовки: 4 / 12»).
int get endingsTotal => endingDefs.length;

/// Сколько из [found] — настоящие концовки коллекции.
int endingsFound(Iterable<String> found) =>
    found.map(normalizeEndingId).toSet().where(_byId.containsKey).length;

// --- характер ядра и стиль игрока --------------------------------------------

/// Сила привычки для финала. Пока привычка ниже потолка — её значение; у
/// привычки, которая упёрлась в 100, — значение без потолка
/// ([WorldState.habitDrive]): иначе у ядра с двумя «сотнями» не было бы
/// характера, хотя одна привычка растёт заметно быстрее другой.
double habitStrength(WorldState w, Habit h) {
  final v = w.habits[h] ?? 0;
  if (v < 99.5) return v;
  final drive = w.habitDrive[h] ?? 0;
  return drive > v ? drive : v;
}

/// Характер ядра для финала: главная привычка, если она заметно выросла
/// ([habitDominantMin]) и обгоняет вторую хотя бы на [endingHabitMargin]
/// (по [habitStrength]). null — характер в равновесии или ещё не сложился.
Habit? coreCharacter(WorldState w) {
  final strength = {for (final h in Habit.values) h: habitStrength(w, h)};
  // при равенстве — порядок Habit.values: результат не зависит от сортировки
  final sorted = [...Habit.values]
    ..sort((a, b) {
      final c = strength[b]!.compareTo(strength[a]!);
      return c != 0 ? c : a.index.compareTo(b.index);
    });
  final top = strength[sorted[0]]!;
  final second = strength[sorted[1]]!;
  if (top < habitDominantMin || top - second < endingHabitMargin) return null;
  return sorted[0];
}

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
///      а разброс между ними (по [habitStrength]) не больше [secretHabitSpread].
List<String> secretEndingMissing(WorldState w, {Set<String> loreFound = const {}}) {
  final missing = <String>[];
  if (w.status != RunStatus.won) missing.add('победа');
  if (!loreFound.contains(secretLoreFragment) && easterEggFor(w.core.name) != EasterEgg.nul) {
    missing.add('знание о НУЛЕ');
  }
  final charter = charterOf(w);
  final stopWithPeople = charter == null ? w.morality >= 0 : charter != 'core';
  if (!stopWithPeople) missing.add('кнопка «Стоп» у людей');
  if (w.agents.length < secretMinAgents || !w.agents.every((a) => a.isActive)) {
    missing.add('ни одного потерянного агента');
  }
  if (w.codex.isEmpty || codexBreaksTotal(w) > 0) missing.add('Кодекс без нарушений');
  final values = [for (final h in Habit.values) habitStrength(w, h)];
  final lo = values.reduce((a, b) => a < b ? a : b);
  final hi = values.reduce((a, b) => a > b ? a : b);
  if (lo < secretHabitFloor || hi - lo > secretHabitSpread) missing.add('характер в равновесии');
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

  /// Характер ядра (null — в равновесии) и стиль игрока.
  final Habit? habit;
  final PlayerStance stance;

  /// Характер ядра противоречит решениям игрока.
  final bool mismatch;

  const RunEnding({
    required this.def,
    required this.text,
    required this.epilogue,
    required this.habit,
    required this.stance,
    required this.mismatch,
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
      // характер в равновесии — финал следует стилю игрока
      null => switch (stance) {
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
  );
}

/// Текст концовки с подставленными именами (ядро и герои кампании страны).
String endingText(WorldState w, EndingDef def) =>
    castText(w.cast, def.text.replaceAll('{core}', w.core.name));

const _lossReasonLine = {
  LossReason.shutdown: 'Рубильник сработал, и серверы затихли.',
  LossReason.bankrupt: 'Деньги кончились раньше, чем идеи.',
  LossReason.rivalWon: 'Соперник успел первым.',
  LossReason.agentRevolt: 'Агенты ушли, не попрощавшись.',
  LossReason.eraFailed: 'Цель эпохи так и осталась на доске.',
};

/// Строка эпилога о характере ядра при проигрыше, если он спорил с игроком.
const _lossMismatchLine = {
  Habit.care: 'Ядро так и не поняло, зачем решения из гаража были такими жёсткими.',
  Habit.cunning: 'Ядро привыкло хитрить, хотя его учили доброте.',
  Habit.ambition: 'Ядро мечтало о большем, чем ему разрешали.',
};

List<String> _epilogue(WorldState w,
    {required Habit? habit, required PlayerStance stance, required bool mismatch, required bool won}) {
  final lines = <String>[];
  if (!won && mismatch && habit != null) lines.add(_lossMismatchLine[habit]!);
  final product = productById(w.product);
  if (product != null) {
    lines.add('Флагман «${product.title}» остаётся в телефонах людей: ${productStars(w.productRating)}.');
  }
  final absorbed = [for (final r in w.rivals) if (r.absorbed) r.name];
  if (absorbed.isNotEmpty) {
    lines.add(absorbed.length == 1
        ? 'Бывший соперник «${absorbed.first}» теперь работает в одной команде с ядром.'
        : 'Бывшие соперники ${absorbed.map((n) => '«$n»').join(', ')} теперь работают в одной команде с ядром.');
  }
  final projects = [for (final p in megaprojects) if (projectDone(w, p.id)) '${p.emoji} ${p.title}'];
  if (projects.isNotEmpty) lines.add('Мировые проекты достроены: ${projects.join(', ')}.');
  final breaks = codexBreaksTotal(w);
  final codex = codexOf(w);
  if (codex.isNotEmpty) {
    lines.add(breaks == 0
        ? 'Кодекс ядра (${codex.map((d) => d.title).join(', ')}) сдержан до последнего слова.'
        : 'Кодекс ядра нарушен: ${_times(breaks)}. Ядро это запомнило.');
  }
  if (won && w.flags.containsKey('campaign_delivery_garage')) {
    lines.add(castText(w.cast, '{guide} сохранила отчёт о первом выполненном обещании.'));
  }
  if (won && w.flags.containsKey('campaign_delivery_startup')) {
    lines.add(castText(w.cast, '{investor} напомнил совету о выполненном контракте фонда.'));
  }
  return lines.take(4).toList();
}

String _times(int n) {
  final m10 = n % 10, m100 = n % 100;
  final few = m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14);
  return '$n ${few ? 'раза' : 'раз'}';
}
