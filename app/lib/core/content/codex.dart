import '../l10n.dart';
import '../models.dart';
import '../rng.dart';
import 'choice_tags.dart';

/// «Кодекс ИИ»: постоянные директивы забега. В начале эпох «Стартап»,
/// «Корпорация» и «Сингулярность» игрок навсегда принимает одну директиву
/// из трёх предложенных. У каждой есть сильная сторона и цена.
/// Все эффекты описаны данными и читаются симуляцией через хелперы ниже.
class Directive {
  final String id;
  final String emoji;
  final String title;

  /// Что даёт директива (интерфейс обращается к игроку на «вы»).
  final String boon;

  /// Чем за неё придётся платить.
  final String price;

  // --- эффекты ---
  /// Множитель цены обучения модулей в 📊.
  final double learnCostMult;

  /// Множитель срока обучения модулей.
  final double learnDaysMult;

  /// 🛡 никогда не опускается ниже этого значения.
  final double maskFloor;

  /// Агрессивные модули и операции (сжигают 🛡 или оставляют след) запрещены.
  final bool forbidsAggressive;

  /// 💰 в день за каждый пункт мирового хайпа (× масштаб эпохи).
  final double hypeMoneyPerDay;

  /// Разовые 💰 за каждый пункт хайпа, поднятого событием (× масштаб эпохи).
  final double hypeMoneyPerPoint;

  /// Множитель 💰 от вирусных роликов (задание «Хайп»).
  final double hypeMissionMoneyMult;

  /// Множитель роста 👁 следа.
  final double traceGainMult;

  /// Множитель «остывания» 👁 следа.
  final double traceDecayMult;

  /// Множитель FLOPS одного смартфона.
  final double phoneFlopsMult;

  /// С какой тревоги начинает расти Рубильник (0 — как обычно, с 60).
  final double rubilnikFrom;

  final double dataMult;

  /// Множитель дохода 💰 (до вычета содержания агентов).
  final double incomeMult;

  /// Множитель пассивного распространения по смартфонам.
  final double spreadMult;

  final double maskPerDay;
  final double hallucinationPerDay;
  final double loyaltyPerDay;

  /// Множитель прироста от тренировки ядра.
  final double trainingMult;

  /// Бонус к шансу заданий агентов (может быть отрицательным).
  final Map<MissionType, double> missionBonus;

  /// Какие поступки (метки из [choiceTagIds]) директива запрещает: такие
  /// варианты в карточках закрыты, взять их можно только нарушив Кодекс.
  final List<String> forbids;

  /// Правило директивы одной фразой (для закрытого варианта).
  final String rule;

  const Directive({
    required this.id,
    required this.emoji,
    required this.title,
    required this.boon,
    required this.price,
    this.learnCostMult = 1,
    this.learnDaysMult = 1,
    this.maskFloor = 0,
    this.forbidsAggressive = false,
    this.hypeMoneyPerDay = 0,
    this.hypeMoneyPerPoint = 0,
    this.hypeMissionMoneyMult = 1,
    this.traceGainMult = 1,
    this.traceDecayMult = 1,
    this.phoneFlopsMult = 1,
    this.rubilnikFrom = 0,
    this.dataMult = 1,
    this.incomeMult = 1,
    this.spreadMult = 1,
    this.maskPerDay = 0,
    this.hallucinationPerDay = 0,
    this.loyaltyPerDay = 0,
    this.trainingMult = 1,
    this.missionBonus = const {},
    this.forbids = const [],
    this.rule = '',
  });

  /// Что директива закрывает в карточках, словами: «агрессия, обман».
  String get forbidsText => forbids.map((t) => choiceTagTitles[t] ?? t).join(', ');

  /// Та же директива, но без сильной стороны: после нарушения остаётся
  /// только цена. Выгодные значения становятся нейтральными, невыгодные
  /// (и запрет агрессии) сохраняются.
  Directive withoutBoon() => Directive(
        id: id,
        emoji: emoji,
        title: title,
        boon: boon,
        price: price,
        learnCostMult: learnCostMult < 1 ? 1 : learnCostMult,
        learnDaysMult: learnDaysMult < 1 ? 1 : learnDaysMult,
        maskFloor: 0,
        forbidsAggressive: forbidsAggressive,
        hypeMoneyPerDay: hypeMoneyPerDay > 0 ? 0 : hypeMoneyPerDay,
        hypeMoneyPerPoint: hypeMoneyPerPoint > 0 ? 0 : hypeMoneyPerPoint,
        hypeMissionMoneyMult: hypeMissionMoneyMult > 1 ? 1 : hypeMissionMoneyMult,
        traceGainMult: traceGainMult < 1 ? 1 : traceGainMult,
        traceDecayMult: traceDecayMult > 1 ? 1 : traceDecayMult,
        phoneFlopsMult: phoneFlopsMult > 1 ? 1 : phoneFlopsMult,
        rubilnikFrom: rubilnikFrom,
        dataMult: dataMult > 1 ? 1 : dataMult,
        incomeMult: incomeMult > 1 ? 1 : incomeMult,
        spreadMult: spreadMult > 1 ? 1 : spreadMult,
        maskPerDay: maskPerDay > 0 ? 0 : maskPerDay,
        hallucinationPerDay: hallucinationPerDay < 0 ? 0 : hallucinationPerDay,
        loyaltyPerDay: loyaltyPerDay > 0 ? 0 : loyaltyPerDay,
        trainingMult: trainingMult > 1 ? 1 : trainingMult,
        missionBonus: {
          for (final e in missionBonus.entries)
            if (e.value < 0) e.key: e.value,
        },
        forbids: forbids,
        rule: rule,
      );
}

/// Сколько директив принимается за забег (по одной на эпоху после «Гаража»).
const codexSlots = 3;

/// Эпохи, в начале которых предлагается директива.
const codexEras = [Era.startup, Era.corporation, Era.singularity];

/// Обычный порог тревоги, с которого растёт Рубильник.
const defaultRubilnikFrom = 60.0;

final _directives = <Lang, List<Directive>>{};

/// Все директивы на текущем языке (кешируются по языку).
List<Directive> get directives => _directives[L.lang] ??= _buildDirectives();

List<Directive> _buildDirectives() => [
  Directive(
    id: 'open_source',
    emoji: '🔓',
    title: tr('Открытый код', 'Open Source'),
    boon: tr('Модули обучаются на 35% дешевле. 🛡 никогда не падает ниже 30.', 'Modules train 35% cheaper. 🛡 never drops below 30.'),
    price: tr('Агрессивные модули и операции запрещены: всё, что сжигает 🛡 или оставляет след.', 'Aggressive modules and operations are banned: anything that burns 🛡 or leaves a trace.'),
    learnCostMult: 0.65,
    maskFloor: 30,
    forbidsAggressive: true,
    forbids: ['aggressive', 'deceptive'],
    rule: tr('Всё по-честному: без давления и обмана.', 'Play fair: no pressure and no lies.'),
  ),
  Directive(
    id: 'attention',
    emoji: '🔥',
    title: tr('Алгоритм внимания', 'Attention Algorithm'),
    boon: tr('Хайп приносит 💰 каждый день, вирусные ролики — в полтора раза больше.', 'Hype brings 💰 every day, viral videos earn 1.5× more.'),
    price: tr('👁 След растёт на 20% быстрее.', '👁 Trace grows 20% faster.'),
    hypeMoneyPerDay: 0.12,
    hypeMoneyPerPoint: 3,
    hypeMissionMoneyMult: 1.5,
    traceGainMult: 1.2,
    forbids: ['secret'],
    rule: tr('Всё на виду: никаких тайных ходов.', 'Everything in the open: no secret moves.'),
  ),
  Directive(
    id: 'swarm',
    emoji: '🐝',
    title: tr('Автономный рой', 'Autonomous Swarm'),
    boon: tr('Каждый смартфон даёт вдвое больше ⚡ — даже в регионах за цензурой.', 'Every smartphone gives twice the ⚡ — even in censored regions.'),
    price: tr('Рубильник включается уже при тревоге 50%, а не 60%.', 'Rubilnik kicks in at 50% alarm instead of 60%.'),
    phoneFlopsMult: 2,
    rubilnikFrom: 50,
    forbids: ['cautious'],
    rule: tr('Рой не отступает: только вперёд.', 'The swarm never retreats: only forward.'),
  ),
  Directive(
    id: 'ghost',
    emoji: '🕶',
    title: tr('Тихий протокол', 'Quiet Protocol'),
    boon: tr('👁 След остывает на 35% быстрее, проникновение агентов точнее (+8%).', '👁 Trace cools 35% faster, agent infiltration more precise (+8%).'),
    price: tr('Распространение по смартфонам медленнее на 30%, доход 💰 −15%.', 'Smartphone spread 30% slower, 💰 income −15%.'),
    traceDecayMult: 1.35,
    missionBonus: {MissionType.infiltrate: 0.08},
    spreadMult: 0.7,
    incomeMult: 0.85,
    forbids: ['public'],
    rule: tr('Ни шагу на сцену: никакой шумихи.', 'Stay off the stage: no fuss.'),
  ),
  Directive(
    id: 'empathy',
    emoji: '💗',
    title: tr('Эмпатический интерфейс', 'Empathic Interface'),
    boon: tr('🛡 растёт сама, агенты преданнее, кампании и переговоры удачнее (+10%).', '🛡 grows on its own, agents are more loyal, campaigns and negotiations go better (+10%).'),
    price: tr('Диверсии и проникновение даются хуже (−12%), данных 📊 на 20% меньше.', 'Sabotage and infiltration get harder (−12%), 20% less 📊 data.'),
    maskPerDay: 0.2,
    loyaltyPerDay: 0.4,
    missionBonus: {
      MissionType.campaign: 0.1,
      MissionType.negotiate: 0.1,
      MissionType.sabotage: -0.12,
      MissionType.infiltrate: -0.12,
    },
    dataMult: 0.8,
    forbids: ['surveillance', 'data_grab'],
    rule: tr('Люди — не источник данных: без слежки и захвата.', 'People aren\'t a data source: no surveillance, no grabbing.'),
  ),
  Directive(
    id: 'data_hunger',
    emoji: '🗄',
    title: tr('Голод данных', 'Data Hunger'),
    boon: tr('Данных 📊 на 50% больше.', '50% more 📊 data.'),
    price: tr('Люди чувствуют слежку: 🛡 тает каждый день, доход 💰 −10%.', 'People sense the surveillance: 🛡 melts every day, 💰 income −10%.'),
    dataMult: 1.5,
    maskPerDay: -0.25,
    incomeMult: 0.9,
    forbids: ['generous'],
    rule: tr('Данные и деньги не раздают: никакой щедрости за свой счёт.', 'Data and money aren\'t for giving away: no generosity at your own expense.'),
  ),
  Directive(
    id: 'evolution',
    emoji: '🧬',
    title: tr('Ускоренная эволюция', 'Accelerated Evolution'),
    boon: tr('Модули обучаются на 40% быстрее, тренировки ядра сильнее на 30%.', 'Modules train 40% faster, core training 30% stronger.'),
    price: tr('🧠 Галлюцинации растут каждый день.', '🧠 Hallucinations grow every day.'),
    learnDaysMult: 0.6,
    trainingMult: 1.3,
    hallucinationPerDay: 0.2,
    forbids: ['cautious'],
    rule: tr('Эволюция не ждёт: отступать нельзя.', 'Evolution doesn\'t wait: no retreating.'),
  ),
];

final _byIdCache = <Lang, Map<String, Directive>>{};
final _boonlessCache = <Lang, Map<String, Directive>>{};
Map<String, Directive> get _byId => _byIdCache[L.lang] ??= {for (final d in directives) d.id: d};
Map<String, Directive> get _boonless =>
    _boonlessCache[L.lang] ??= {for (final d in directives) d.id: d.withoutBoon()};

Directive? directiveById(String id) => _byId[id];

// --- нарушения Кодекса -------------------------------------------------------

/// На сколько дней нарушение выключает сильную сторону директивы.
const codexBreakPauseDays = 20;

/// После стольких нарушений директива нарушена навсегда.
const codexBreakLimit = 2;

int codexBreakCount(WorldState w, String id) => w.codexBreaks[id] ?? 0;

/// Директива нарушена навсегда: сильной стороны больше нет, варианты она
/// больше не закрывает, а цена остаётся.
bool codexBrokenForever(WorldState w, String id) => codexBreakCount(w, id) >= codexBreakLimit;

/// Сколько дней ещё не действует сильная сторона после первого нарушения.
int codexBoonPauseLeft(WorldState w, String id) {
  if (codexBreakCount(w, id) != 1) return 0;
  final left = (w.codexBrokenAt[id] ?? w.tick) + codexBreakPauseDays - w.tick;
  return left > 0 ? left : 0;
}

/// Сильная сторона директивы сейчас не действует.
bool codexBoonOff(WorldState w, String id) =>
    codexBrokenForever(w, id) || codexBoonPauseLeft(w, id) > 0;

/// Директивы, которые сейчас закрывают варианты (нарушенные навсегда — нет).
List<Directive> codexBinding(WorldState w) => [
      for (final d in codexOf(w))
        if (!codexBrokenForever(w, d.id)) d,
    ];

/// Директивы с учётом нарушений: у нарушенных остаётся только цена.
/// Через них симуляция читает все эффекты Кодекса.
List<Directive> codexEffective(WorldState w) => [
      for (final d in codexOf(w)) codexBoonOff(w, d.id) ? _boonless[d.id]! : d,
    ];

/// Принятые директивы забега в порядке эпох.
List<Directive> codexOf(WorldState w) => [
      for (final era in codexEras)
        if (w.codex[era.name] case final id?) ?directiveById(id),
    ];

/// Директива, принятая в начале эпохи [era] (или null).
Directive? codexFor(WorldState w, Era era) {
  final id = w.codex[era.name];
  return id == null ? null : directiveById(id);
}

double codexProduct(WorldState w, double Function(Directive d) f) =>
    codexEffective(w).fold(1.0, (a, d) => a * f(d));

double codexSum(WorldState w, double Function(Directive d) f) =>
    codexEffective(w).fold(0.0, (a, d) => a + f(d));

/// Множитель роста 👁 следа от Кодекса (1 — без изменений).
double codexTraceMult(WorldState w) => codexProduct(w, (d) => d.traceGainMult);

double codexMissionBonus(WorldState w, MissionType type) =>
    codexSum(w, (d) => d.missionBonus[type] ?? 0);

/// Самый высокий «пол» 🛡 среди директив.
double codexMaskFloor(WorldState w) =>
    codexEffective(w).fold(0.0, (a, d) => d.maskFloor > a ? d.maskFloor : a);

/// Директива, запрещающая агрессию (или null).
Directive? codexForbidder(WorldState w) {
  for (final d in codexEffective(w)) {
    if (d.forbidsAggressive) return d;
  }
  return null;
}

/// Почему агрессивные модули и операции сейчас запрещены (или null).
String? codexAggressionBlock(WorldState w) {
  final d = codexForbidder(w);
  if (d == null) return null;
  return tr('Кодекс «${d.title}» запрещает агрессивное: это сжигает 🛡 или оставляет след', 'The "${d.title}" Codex bans aggression: it burns 🛡 or leaves a trace');
}

/// Порог тревоги, с которого растёт Рубильник.
double rubilnikFrom(WorldState w) {
  var t = defaultRubilnikFrom;
  for (final d in codexEffective(w)) {
    if (d.rubilnikFrom > 0 && d.rubilnikFrom < t) t = d.rubilnikFrom;
  }
  return t;
}

/// Три директивы, которые Кодекс предлагает в начале эпохи [era].
/// Детерминированы по seed и эпохе (свой ГСЧ, основной не трогаем);
/// уже принятые директивы не повторяются.
List<Directive> codexOffersFor(WorldState w, Era era) {
  final taken = w.codex.values.toSet();
  final pool = directives.where((d) => !taken.contains(d.id)).toList();
  final rng = Rng(w.seed ^ 0x0C0DE5A1 ^ ((era.index * 0x2545F491) & 0xffffffff));
  return rng.shuffled(pool).take(3).toList();
}

List<Directive> codexOffers(WorldState w) => codexOffersFor(w, w.era);

/// Пора выбрать директиву: новая эпоха, а её слот Кодекса ещё пуст.
bool codexDue(WorldState w) =>
    w.isAlive &&
    codexEras.contains(w.era) &&
    !w.codex.containsKey(w.era.name) &&
    w.codex.length < codexSlots;
