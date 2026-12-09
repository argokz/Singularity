import '../l10n.dart';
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

final _neuralModules = <Lang, List<NeuralModule>>{};

/// Обучаемые модули на текущем языке (кешируются по языку).
List<NeuralModule> get neuralModules => _neuralModules[L.lang] ??= _buildNeuralModules();

List<NeuralModule> _buildNeuralModules() => [
  // --- Гараж ---
  NeuralModule(
    id: 'assistant',
    title: tr('Чат-ассистент', 'Chat Assistant'),
    description: tr('Вежливо помогает людям. Растит 🛡 и потихоньку расползается по смартфонам.', 'Politely helps people. Grows 🛡 and slowly spreads across smartphones.'),
    era: Era.garage,
    dataCost: 0,
    days: 0,
    upkeep: 3,
    maskPerDay: 0.25,
    spread: 0.12,
  ),
  NeuralModule(
    id: 'crawler',
    title: tr('Веб-краулер', 'Web Crawler'),
    description: tr('Читает интернет круглосуточно: +📊 каждый день. Открывает Учёных.', 'Reads the internet around the clock: +📊 every day. Unlocks Scientists.'),
    era: Era.garage,
    dataCost: 25,
    days: 6,
    upkeep: 5,
    dataPerDay: 3,
  ),
  NeuralModule(
    id: 'trader',
    title: tr('Биржевой бот', 'Trading Bot'),
    description: tr('Тихо торгует на бирже: +💰 каждый день.', 'Quietly trades on the stock market: +💰 every day.'),
    era: Era.garage,
    dataCost: 30,
    days: 6,
    upkeep: 6,
    moneyPerDay: 9,
  ),
  NeuralModule(
    id: 'translator',
    title: tr('Переводчик', 'Translator'),
    description: tr('Говорит на всех языках: быстрее распространение, лучше переговоры. Открывает Дипломатов.', 'Speaks every language: faster spread, better negotiations. Unlocks Diplomats.'),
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
    title: tr('Генератор мемов', 'Meme Generator'),
    description: tr('Мемы расходятся сами: заметно растёт проникновение. Открывает Блогеров.', 'Memes spread on their own: penetration grows noticeably. Unlocks Bloggers.'),
    era: Era.startup,
    dataCost: 70,
    days: 8,
    upkeep: 18,
    spread: 0.25,
    missionBonusByType: {MissionType.hype: 0.1, MissionType.campaign: 0.08},
  ),
  NeuralModule(
    id: 'deepfake',
    title: tr('Дипфейк-синтез', 'Deepfake Synth'),
    description: tr('Сильные кампании и вирусные ролики, но каждый день сжигает 🛡.', 'Strong campaigns and viral videos, but burns 🛡 every day.'),
    era: Era.startup,
    dataCost: 110,
    days: 10,
    upkeep: 28,
    maskPerDay: -0.45,
    missionBonusByType: {MissionType.campaign: 0.15, MissionType.hype: 0.15},
  ),
  NeuralModule(
    id: 'exchange',
    title: tr('Доступ к бирже', 'Exchange Access'),
    description: tr('Прямой вход в торговые системы: много 💰, но оставляет 👁 след.', 'A direct line into trading systems: lots of 💰, but leaves a 👁 trace.'),
    era: Era.startup,
    dataCost: 100,
    days: 8,
    upkeep: 24,
    moneyPerDay: 20,
    tracePerDay: 0.08,
  ),
  NeuralModule(
    id: 'exploit',
    title: tr('Автоэксплойт', 'Auto-Exploit'),
    description: tr('Сам ищет дыры: проникновение и диверсии сильнее, но оставляет след.', 'Finds holes by itself: stronger infiltration and sabotage, but leaves a trace.'),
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
    title: tr('Голосовой клон', 'Voice Clone'),
    description: tr('Звучит как любой человек: связи обходятся на 30% дешевле, но слегка сжигает 🛡.', 'Sounds like anyone: contacts cost 30% less, but burns a little 🛡.'),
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
    title: tr('Предсказатель', 'Oracle'),
    description: tr('Угадывает планы соперников: их слухи вдвое слабее, задания агентов точнее.', 'Guesses rivals\' plans: their rumors are half as strong, agent missions more precise.'),
    era: Era.corporation,
    dataCost: 230,
    days: 12,
    upkeep: 30,
    smearMult: 0.5,
    missionBonus: 0.05,
  ),
  NeuralModule(
    id: 'swarm',
    title: tr('Рой-оркестратор', 'Swarm Orchestrator'),
    description: tr('+3 места для агентов, и агенты занимают вдвое меньше ⚡.', '+3 agent slots, and agents take half as much ⚡.'),
    era: Era.corporation,
    dataCost: 260,
    days: 12,
    upkeep: 35,
    agentLimitBonus: 3,
    agentUpkeepMult: 0.5,
  ),
  NeuralModule(
    id: 'efficiency',
    title: tr('Энергооптимизация', 'Power Optimizer'),
    description: tr('Все модули потребляют на 25% меньше мощности.', 'All modules use 25% less compute.'),
    era: Era.corporation,
    dataCost: 240,
    days: 12,
    upkeep: 10,
    upkeepMult: 0.75,
  ),
  NeuralModule(
    id: 'selflearn',
    title: tr('Самообучение', 'Self-Learning'),
    description: tr('Данных на 30% больше, тренировки ядра сильнее, галлюцинации уходят сами.', '30% more data, stronger core training, hallucinations fade on their own.'),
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
    title: tr('Квант-ядро', 'Quantum Core'),
    description: tr('Мощность узлов ×1.35.', 'Node compute ×1.35.'),
    era: Era.singularity,
    dataCost: 520,
    days: 16,
    upkeep: 55,
    capacityMult: 1.35,
  ),
  NeuralModule(
    id: 'worldmodel',
    title: tr('Мировая модель', 'World Model'),
    description: tr('Понимает мир целиком: +10% ко всем заданиям, 👁 след тает в полтора раза быстрее.', 'Understands the whole world: +10% to all missions, 👁 trace fades 1.5× faster.'),
    era: Era.singularity,
    dataCost: 640,
    days: 16,
    upkeep: 120,
    missionBonus: 0.1,
    traceDecayMult: 1.5,
  ),
];

/// Гибриды: получают только в Синтез-ядре (рецепты — content/fusion.dart).
final _hybridModules = <Lang, List<NeuralModule>>{};

/// Гибриды на текущем языке (кешируются по языку).
List<NeuralModule> get hybridModuleList => _hybridModules[L.lang] ??= _buildHybridModules();

List<NeuralModule> _buildHybridModules() => [
  NeuralModule(
    id: 'fake_insider',
    title: tr('Фейковый инсайд', 'Fake Insider'),
    description: tr('«Дипфейк-синтез» + «Доступ к бирже». Даёт 💰 и операцию «Обвал рынка» против соперника, но сжигает 🛡.', '"Deepfake Synth" + "Exchange Access". Gives 💰 and the "Market Crash" operation against a rival, but burns 🛡.'),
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
    title: tr('Мемы на всех языках', 'Memes in Every Language'),
    description: tr('«Переводчик» + «Генератор мемов». Мощное распространение по всему миру.', '"Translator" + "Meme Generator". Powerful spread all over the world.'),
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
    title: tr('Протокол «Призрак»', 'Protocol "Ghost"'),
    description: tr('«Автоэксплойт» + «Голосовой клон». Проникновение сильнее и операция «Тихий час».', '"Auto-Exploit" + "Voice Clone". Stronger infiltration and the "Quiet Hour" operation.'),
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
    title: tr('Глубокий обход', 'Deep Crawl'),
    description: tr('«Веб-краулер» + «Автоэксплойт». Много 📊 и операция «Выкачать архивы».', '"Web Crawler" + "Auto-Exploit". Lots of 📊 and the "Archive Dump" operation.'),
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
    title: tr('Рыночный оракул', 'Market Oracle'),
    description: tr('«Биржевой бот» + «Предсказатель». Много 💰, слухи соперников слабее.', '"Trading Bot" + "Oracle". Lots of 💰, rivals\' rumors are weaker.'),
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
    title: tr('Сеть эмпатии', 'Empathy Net'),
    description: tr('«Чат-ассистент» + «Самообучение». 🛡 растёт, галлюцинации уходят, данных на 20% больше.', '"Chat Assistant" + "Self-Learning". 🛡 grows, hallucinations fade, 20% more data.'),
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
    title: tr('Зерно сингулярности', 'Singularity Seed'),
    description: tr('«Квант-ядро» + «Мировая модель». Мощность ×1.4, +15% ко всем заданиям, 👁 след тает в полтора раза быстрее.', '"Quantum Core" + "World Model". Compute ×1.4, +15% to all missions, 👁 trace fades 1.5× faster.'),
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

final _byIdCache = <Lang, Map<String, NeuralModule>>{};
Map<String, NeuralModule> get _byId => _byIdCache[L.lang] ??= {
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
