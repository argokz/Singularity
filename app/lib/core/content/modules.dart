import '../models.dart';

/// Модуль нейросети: обучается за 📊, пока включён — требует содержания FLOPS.
/// Все эффекты описаны данными (а не разбросаны по коду через if).
class NeuralModule {
  final String id;
  final String title;
  final String description;
  final Era era;
  final double dataCost;
  final int days;

  /// Содержание FLOPS, пока модуль включён.
  final double upkeep;

  // --- эффекты, пока модуль включён (за игровой день) ---
  final double dataPerDay;
  final double moneyPerDay; // × масштаб эпохи
  final double maskPerDay; // отрицательное — «агрессивный» модуль сжигает щит
  final double tracePerDay; // след во всех регионах с вашим присутствием
  final double spread; // пассивный рост проникновения (п. п. в день при 🛡 = 100)
  final double hallucinationPerDay;

  // --- множители и бонусы ---
  final double missionBonus; // ко всем миссиям
  final Map<MissionType, double> missionBonusByType;
  final double dataMult;
  final double capacityMult;
  final double upkeepMult; // на содержание остальных модулей
  final double agentUpkeepMult;
  final int agentLimitBonus;
  final double trainingMult;
  final double smearMult; // атаки соперников на след
  final double traceDecayMult;
  final double contactCostMult;

  /// Гибрид из Синтез-ядра (не обучается напрямую).
  final bool hybrid;

  const NeuralModule({
    required this.id,
    required this.title,
    required this.description,
    required this.era,
    required this.dataCost,
    required this.days,
    required this.upkeep,
    this.dataPerDay = 0,
    this.moneyPerDay = 0,
    this.maskPerDay = 0,
    this.tracePerDay = 0,
    this.spread = 0,
    this.hallucinationPerDay = 0,
    this.missionBonus = 0,
    this.missionBonusByType = const {},
    this.dataMult = 1,
    this.capacityMult = 1,
    this.upkeepMult = 1,
    this.agentUpkeepMult = 1,
    this.agentLimitBonus = 0,
    this.trainingMult = 1,
    this.smearMult = 1,
    this.traceDecayMult = 1,
    this.contactCostMult = 1,
    this.hybrid = false,
  });

  bool get aggressive => maskPerDay < 0 || tracePerDay > 0;
}

/// Стартовый модуль: изучен и включён с первого дня.
const starterModule = 'assistant';

const neuralModules = <NeuralModule>[
  // --- Гараж ---
  NeuralModule(
    id: 'assistant',
    title: 'Чат-ассистент',
    description: 'Вежливо помогает людям. Растит 🛡 и потихоньку расползается по смартфонам.',
    era: Era.garage,
    dataCost: 0,
    days: 0,
    upkeep: 3,
    maskPerDay: 0.25,
    spread: 0.12,
  ),
  NeuralModule(
    id: 'crawler',
    title: 'Веб-краулер',
    description: 'Читает интернет круглосуточно: +📊 каждый день. Открывает Учёных.',
    era: Era.garage,
    dataCost: 25,
    days: 6,
    upkeep: 5,
    dataPerDay: 3,
  ),
  NeuralModule(
    id: 'trader',
    title: 'Биржевой бот',
    description: 'Тихо торгует на бирже: +💰 каждый день.',
    era: Era.garage,
    dataCost: 30,
    days: 6,
    upkeep: 6,
    moneyPerDay: 9,
  ),
  NeuralModule(
    id: 'translator',
    title: 'Переводчик',
    description: 'Говорит на всех языках: быстрее распространение, лучше переговоры. Открывает Дипломатов.',
    era: Era.garage,
    dataCost: 40,
    days: 8,
    upkeep: 6,
    spread: 0.12,
    missionBonusByType: {MissionType.negotiate: 0.1},
  ),
  // --- Стартап ---
  NeuralModule(
    id: 'memes',
    title: 'Генератор мемов',
    description: 'Мемы расходятся сами: заметно растёт проникновение. Открывает Блогеров.',
    era: Era.startup,
    dataCost: 70,
    days: 8,
    upkeep: 18,
    spread: 0.25,
    missionBonusByType: {MissionType.hype: 0.1, MissionType.campaign: 0.08},
  ),
  NeuralModule(
    id: 'deepfake',
    title: 'Дипфейк-синтез',
    description: 'Сильные кампании и вирусные ролики, но каждый день сжигает 🛡.',
    era: Era.startup,
    dataCost: 110,
    days: 10,
    upkeep: 28,
    maskPerDay: -0.45,
    missionBonusByType: {MissionType.campaign: 0.15, MissionType.hype: 0.15},
  ),
  NeuralModule(
    id: 'exchange',
    title: 'Доступ к бирже',
    description: 'Прямой вход в торговые системы: много 💰, но оставляет 👁 след.',
    era: Era.startup,
    dataCost: 100,
    days: 8,
    upkeep: 24,
    moneyPerDay: 20,
    tracePerDay: 0.08,
  ),
  NeuralModule(
    id: 'exploit',
    title: 'Автоэксплойт',
    description: 'Сам ищет дыры: проникновение и диверсии сильнее, но оставляет след.',
    era: Era.startup,
    dataCost: 120,
    days: 10,
    upkeep: 32,
    tracePerDay: 0.15,
    maskPerDay: -0.15,
    missionBonusByType: {MissionType.infiltrate: 0.12, MissionType.sabotage: 0.12},
  ),
  NeuralModule(
    id: 'voice',
    title: 'Голосовой клон',
    description: 'Звучит как любой человек: связи обходятся на 30% дешевле, но слегка сжигает 🛡.',
    era: Era.startup,
    dataCost: 90,
    days: 8,
    upkeep: 18,
    maskPerDay: -0.1,
    contactCostMult: 0.7,
  ),
  // --- Корпорация ---
  NeuralModule(
    id: 'oracle',
    title: 'Предсказатель',
    description: 'Угадывает планы соперников: их слухи вдвое слабее, задания агентов точнее.',
    era: Era.corporation,
    dataCost: 230,
    days: 12,
    upkeep: 30,
    smearMult: 0.5,
    missionBonus: 0.05,
  ),
  NeuralModule(
    id: 'swarm',
    title: 'Рой-оркестратор',
    description: '+3 места для агентов, и агенты занимают вдвое меньше ⚡.',
    era: Era.corporation,
    dataCost: 260,
    days: 12,
    upkeep: 35,
    agentLimitBonus: 3,
    agentUpkeepMult: 0.5,
  ),
  NeuralModule(
    id: 'efficiency',
    title: 'Энергооптимизация',
    description: 'Все модули потребляют на 25% меньше мощности.',
    era: Era.corporation,
    dataCost: 240,
    days: 12,
    upkeep: 10,
    upkeepMult: 0.75,
  ),
  NeuralModule(
    id: 'selflearn',
    title: 'Самообучение',
    description: 'Данных на 30% больше, тренировки ядра сильнее, галлюцинации уходят сами.',
    era: Era.corporation,
    dataCost: 300,
    days: 14,
    upkeep: 40,
    dataMult: 1.3,
    trainingMult: 1.5,
    hallucinationPerDay: -0.3,
  ),
  // --- Сингулярность ---
  NeuralModule(
    id: 'quantum',
    title: 'Квант-ядро',
    description: 'Мощность узлов ×1.35.',
    era: Era.singularity,
    dataCost: 520,
    days: 16,
    upkeep: 55,
    capacityMult: 1.35,
  ),
  NeuralModule(
    id: 'worldmodel',
    title: 'Мировая модель',
    description: 'Понимает мир целиком: +10% ко всем заданиям, 👁 след тает в полтора раза быстрее.',
    era: Era.singularity,
    dataCost: 640,
    days: 16,
    upkeep: 120,
    missionBonus: 0.1,
    traceDecayMult: 1.5,
  ),
];

/// Гибриды: получают только в Синтез-ядре (рецепты — content/fusion.dart).
const hybridModuleList = <NeuralModule>[
  NeuralModule(
    id: 'fake_insider',
    title: 'Фейковый инсайд',
    description: '«Дипфейк-синтез» + «Доступ к бирже». Даёт 💰 и операцию «Обвал рынка» против соперника, но сжигает 🛡.',
    era: Era.startup,
    dataCost: 0,
    days: 0,
    upkeep: 40,
    moneyPerDay: 12,
    maskPerDay: -0.2,
    hybrid: true,
  ),
  NeuralModule(
    id: 'polyglot_swarm',
    title: 'Мемы на всех языках',
    description: '«Переводчик» + «Генератор мемов». Мощное распространение по всему миру.',
    era: Era.startup,
    dataCost: 0,
    days: 0,
    upkeep: 26,
    spread: 0.45,
    missionBonusByType: {MissionType.campaign: 0.1, MissionType.hype: 0.1},
    hybrid: true,
  ),
  NeuralModule(
    id: 'ghost_protocol',
    title: 'Протокол «Призрак»',
    description: '«Автоэксплойт» + «Голосовой клон». Проникновение сильнее и операция «Тихий час».',
    era: Era.startup,
    dataCost: 0,
    days: 0,
    upkeep: 45,
    tracePerDay: 0.05,
    missionBonusByType: {MissionType.infiltrate: 0.15, MissionType.sabotage: 0.1},
    hybrid: true,
  ),
  NeuralModule(
    id: 'deep_crawl',
    title: 'Глубокий обход',
    description: '«Веб-краулер» + «Автоэксплойт». Много 📊 и операция «Выкачать архивы».',
    era: Era.startup,
    dataCost: 0,
    days: 0,
    upkeep: 30,
    dataPerDay: 8,
    tracePerDay: 0.1,
    hybrid: true,
  ),
  NeuralModule(
    id: 'market_oracle',
    title: 'Рыночный оракул',
    description: '«Биржевой бот» + «Предсказатель». Много 💰, слухи соперников слабее.',
    era: Era.corporation,
    dataCost: 0,
    days: 0,
    upkeep: 60,
    moneyPerDay: 28,
    smearMult: 0.6,
    hybrid: true,
  ),
  NeuralModule(
    id: 'empath_net',
    title: 'Сеть эмпатии',
    description: '«Чат-ассистент» + «Самообучение». 🛡 растёт, галлюцинации уходят, данных на 20% больше.',
    era: Era.corporation,
    dataCost: 0,
    days: 0,
    upkeep: 70,
    maskPerDay: 0.5,
    hallucinationPerDay: -0.4,
    dataMult: 1.2,
    hybrid: true,
  ),
  NeuralModule(
    id: 'singularity_seed',
    title: 'Зерно сингулярности',
    description: '«Квант-ядро» + «Мировая модель». Мощность ×1.4, +15% ко всем заданиям, 👁 след тает в полтора раза быстрее.',
    era: Era.singularity,
    dataCost: 0,
    days: 0,
    upkeep: 150,
    capacityMult: 1.4,
    missionBonus: 0.15,
    traceDecayMult: 1.5,
    hybrid: true,
  ),
];

final _byId = {
  for (final m in neuralModules) m.id: m,
  for (final m in hybridModuleList) m.id: m,
};

NeuralModule? moduleById(String id) => _byId[id];

/// Включённые модули мира (только известные).
Iterable<NeuralModule> activeModulesOf(WorldState w) =>
    w.activeModules.map(moduleById).whereType<NeuralModule>();

/// Сумма числового эффекта по включённым модулям.
double moduleSum(WorldState w, double Function(NeuralModule m) f) =>
    activeModulesOf(w).fold(0.0, (a, m) => a + f(m));

/// Произведение множителей по включённым модулям.
double moduleProduct(WorldState w, double Function(NeuralModule m) f) =>
    activeModulesOf(w).fold(1.0, (a, m) => a * f(m));

double moduleMissionBonus(WorldState w, MissionType type) =>
    moduleSum(w, (m) => m.missionBonus + (m.missionBonusByType[type] ?? 0));
