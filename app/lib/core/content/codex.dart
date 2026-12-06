import '../models.dart';
import '../rng.dart';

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
  });
}

/// Сколько директив принимается за забег (по одной на эпоху после «Гаража»).
const codexSlots = 3;

/// Эпохи, в начале которых предлагается директива.
const codexEras = [Era.startup, Era.corporation, Era.singularity];

/// Обычный порог тревоги, с которого растёт Рубильник.
const defaultRubilnikFrom = 60.0;

const directives = <Directive>[
  Directive(
    id: 'open_source',
    emoji: '🔓',
    title: 'Открытый код',
    boon: 'Модули обучаются на 35% дешевле. 🛡 никогда не падает ниже 30.',
    price: 'Агрессивные модули и операции запрещены: всё, что сжигает 🛡 или оставляет след.',
    learnCostMult: 0.65,
    maskFloor: 30,
    forbidsAggressive: true,
  ),
  Directive(
    id: 'attention',
    emoji: '🔥',
    title: 'Алгоритм внимания',
    boon: 'Хайп приносит 💰 каждый день, вирусные ролики — в полтора раза больше.',
    price: '👁 След растёт на 20% быстрее.',
    hypeMoneyPerDay: 0.12,
    hypeMoneyPerPoint: 3,
    hypeMissionMoneyMult: 1.5,
    traceGainMult: 1.2,
  ),
  Directive(
    id: 'swarm',
    emoji: '🐝',
    title: 'Автономный рой',
    boon: 'Каждый смартфон даёт вдвое больше ⚡ — даже в регионах за цензурой.',
    price: 'Рубильник включается уже при тревоге 50%, а не 60%.',
    phoneFlopsMult: 2,
    rubilnikFrom: 50,
  ),
  Directive(
    id: 'ghost',
    emoji: '🕶',
    title: 'Тихий протокол',
    boon: '👁 След остывает на 35% быстрее, проникновение агентов точнее (+8%).',
    price: 'Распространение по смартфонам медленнее на 30%, доход 💰 −15%.',
    traceDecayMult: 1.35,
    missionBonus: {MissionType.infiltrate: 0.08},
    spreadMult: 0.7,
    incomeMult: 0.85,
  ),
  Directive(
    id: 'empathy',
    emoji: '💗',
    title: 'Эмпатический интерфейс',
    boon: '🛡 растёт сама, агенты преданнее, кампании и переговоры удачнее (+10%).',
    price: 'Диверсии и проникновение даются хуже (−12%), данных 📊 на 20% меньше.',
    maskPerDay: 0.2,
    loyaltyPerDay: 0.4,
    missionBonus: {
      MissionType.campaign: 0.1,
      MissionType.negotiate: 0.1,
      MissionType.sabotage: -0.12,
      MissionType.infiltrate: -0.12,
    },
    dataMult: 0.8,
  ),
  Directive(
    id: 'data_hunger',
    emoji: '🗄',
    title: 'Голод данных',
    boon: 'Данных 📊 на 50% больше.',
    price: 'Люди чувствуют слежку: 🛡 тает каждый день, доход 💰 −10%.',
    dataMult: 1.5,
    maskPerDay: -0.25,
    incomeMult: 0.9,
  ),
  Directive(
    id: 'evolution',
    emoji: '🧬',
    title: 'Ускоренная эволюция',
    boon: 'Модули обучаются на 40% быстрее, тренировки ядра сильнее на 30%.',
    price: '🧠 Галлюцинации растут каждый день.',
    learnDaysMult: 0.6,
    trainingMult: 1.3,
    hallucinationPerDay: 0.2,
  ),
];

final _byId = {for (final d in directives) d.id: d};

Directive? directiveById(String id) => _byId[id];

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
    codexOf(w).fold(1.0, (a, d) => a * f(d));

double codexSum(WorldState w, double Function(Directive d) f) =>
    codexOf(w).fold(0.0, (a, d) => a + f(d));

/// Множитель роста 👁 следа от Кодекса (1 — без изменений).
double codexTraceMult(WorldState w) => codexProduct(w, (d) => d.traceGainMult);

double codexMissionBonus(WorldState w, MissionType type) =>
    codexSum(w, (d) => d.missionBonus[type] ?? 0);

/// Самый высокий «пол» 🛡 среди директив.
double codexMaskFloor(WorldState w) =>
    codexOf(w).fold(0.0, (a, d) => d.maskFloor > a ? d.maskFloor : a);

/// Директива, запрещающая агрессию (или null).
Directive? codexForbidder(WorldState w) {
  for (final d in codexOf(w)) {
    if (d.forbidsAggressive) return d;
  }
  return null;
}

/// Почему агрессивные модули и операции сейчас запрещены (или null).
String? codexAggressionBlock(WorldState w) {
  final d = codexForbidder(w);
  if (d == null) return null;
  return 'Кодекс «${d.title}» запрещает агрессивное: это сжигает 🛡 или оставляет след';
}

/// Порог тревоги, с которого растёт Рубильник.
double rubilnikFrom(WorldState w) {
  var t = defaultRubilnikFrom;
  for (final d in codexOf(w)) {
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
