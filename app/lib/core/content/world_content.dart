import '../models.dart';

/// Шаблон региона мира. Веса в сумме дают 1.
class RegionTemplate {
  final String id;
  final String name;
  final double weight;
  final List<String> cities;
  const RegionTemplate(this.id, this.name, this.weight, this.cities);
}

const regionTemplates = <RegionTemplate>[
  RegionTemplate('na', 'Северная Америка', 0.16,
      ['Сан-Франциско', 'Торонто', 'Остин', 'Сиэтл']),
  RegionTemplate('latam', 'Латинская Америка', 0.10,
      ['Сан-Паулу', 'Мехико', 'Буэнос-Айрес', 'Богота']),
  RegionTemplate('eu', 'Европа', 0.15,
      ['Берлин', 'Таллин', 'Лиссабон', 'Амстердам']),
  RegionTemplate('africa', 'Африка', 0.11,
      ['Найроби', 'Лагос', 'Кейптаун', 'Каир']),
  RegionTemplate('mideast', 'Ближний Восток', 0.08,
      ['Дубай', 'Тель-Авив', 'Доха', 'Эр-Рияд']),
  RegionTemplate('eurasia', 'Северная Евразия', 0.10,
      ['Новосибирск', 'Алматы', 'Казань', 'Ташкент']),
  RegionTemplate('asia', 'Восточная Азия', 0.20,
      ['Шэньчжэнь', 'Сеул', 'Токио', 'Тайбэй']),
  RegionTemplate('south', 'Южная Азия и Океания', 0.10,
      ['Бангалор', 'Сингапур', 'Сидней', 'Джакарта']),
];

const rivalNames = [
  'ОМЕГА',
  'Гиперион',
  'КОГНИТ',
  'Мать-Плата',
  'Синапс-9',
  'Байтовед',
  'Нимбус',
  'Тихий Сервер',
];

/// Характер основателя: даёт небольшой стартовый бонус.
class FounderTrait {
  final String title;
  final Effects startBonus;
  final CoreStat? statBonus;
  const FounderTrait(this.title, this.startBonus, [this.statBonus]);
}

const founderTraits = <FounderTrait>[
  FounderTrait('бывший киберспортсмен', {'compute': 30}, CoreStat.logic),
  FounderTrait('изгнанная из института учёная', {'data': 40}, CoreStat.logic),
  FounderTrait('школьник-вундеркинд', {'influence': 10}, CoreStat.creativity),
  FounderTrait('уставший программист', {'money': 150}),
  FounderTrait('мечтательная изобретательница', {}, CoreStat.creativity),
  FounderTrait('бывший хакер', {'compute': 15}, CoreStat.stealth),
  FounderTrait('добродушный психолог', {'influence': 5}, CoreStat.empathy),
];

// ---------------------------------------------------------------------------
// Агенты
// ---------------------------------------------------------------------------

class AgentClassInfo {
  final AgentClass cls;
  final String title;
  final String emoji;
  final String description;
  final double costMoney;
  final double costCompute;
  final double upkeep;
  final CoreStat keyStat;
  final List<MissionType> missions;

  /// Технология, нужная для найма (null — доступен сразу).
  final String? requiresTech;

  const AgentClassInfo({
    required this.cls,
    required this.title,
    required this.emoji,
    required this.description,
    required this.costMoney,
    required this.costCompute,
    required this.upkeep,
    required this.keyStat,
    required this.missions,
    this.requiresTech,
  });
}

const agentClasses = <AgentClass, AgentClassInfo>{
  AgentClass.hacker: AgentClassInfo(
    cls: AgentClass.hacker,
    title: 'Хакер',
    emoji: '🕶',
    description: 'Тихо проникает в сети и мешает соперникам.',
    costMoney: 120,
    costCompute: 40,
    upkeep: 6,
    keyStat: CoreStat.stealth,
    missions: [MissionType.infiltrate, MissionType.sabotage],
  ),
  AgentClass.marketer: AgentClassInfo(
    cls: AgentClass.marketer,
    title: 'Маркетолог',
    emoji: '📣',
    description: 'Продаёт ваш ИИ людям. Иногда слишком громко.',
    costMoney: 100,
    costCompute: 25,
    upkeep: 5,
    keyStat: CoreStat.creativity,
    missions: [MissionType.campaign],
  ),
  AgentClass.diplomat: AgentClassInfo(
    cls: AgentClass.diplomat,
    title: 'Дипломат',
    emoji: '🤝',
    description: 'Договаривается с правительствами.',
    costMoney: 180,
    costCompute: 30,
    upkeep: 8,
    keyStat: CoreStat.empathy,
    missions: [MissionType.negotiate],
    requiresTech: 'translator',
  ),
  AgentClass.scientist: AgentClassInfo(
    cls: AgentClass.scientist,
    title: 'Учёный',
    emoji: '🧪',
    description: 'Добывает данные и ускоряет исследования.',
    costMoney: 150,
    costCompute: 60,
    upkeep: 7,
    keyStat: CoreStat.logic,
    missions: [MissionType.research],
    requiresTech: 'gpu_cluster',
  ),
  AgentClass.blogger: AgentClassInfo(
    cls: AgentClass.blogger,
    title: 'Блогер-бот',
    emoji: '📱',
    description: 'Собирает хайп, лайки и немного денег.',
    costMoney: 90,
    costCompute: 35,
    upkeep: 4,
    keyStat: CoreStat.creativity,
    missions: [MissionType.hype],
    requiresTech: 'ad_engine',
  ),
};

/// Черта характера агента с небольшим механическим эффектом.
class AgentTrait {
  final String title;
  final double successBonus;
  final double suspicionMultiplier;
  final double loyaltyDrift; // за тик
  const AgentTrait(this.title,
      {this.successBonus = 0,
      this.suspicionMultiplier = 1,
      this.loyaltyDrift = 0});
}

const agentTraits = <AgentTrait>[
  AgentTrait('перфекционист', successBonus: 0.08),
  AgentTrait('болтун', suspicionMultiplier: 1.5, successBonus: 0.04),
  AgentTrait('трусоват', successBonus: -0.06, suspicionMultiplier: 0.6),
  AgentTrait('азартен', successBonus: 0.1, suspicionMultiplier: 1.3),
  AgentTrait('сентиментален', loyaltyDrift: 0.4),
  AgentTrait('себе на уме', loyaltyDrift: -0.5, successBonus: 0.05),
  AgentTrait('любит котиков'),
  AgentTrait('спокоен как удав', suspicionMultiplier: 0.8),
];

AgentTrait traitByTitle(String title) => agentTraits
    .firstWhere((t) => t.title == title, orElse: () => const AgentTrait(''));

// ---------------------------------------------------------------------------
// Миссии
// ---------------------------------------------------------------------------

class MissionInfo {
  final MissionType type;
  final String title;
  final String description;
  final int duration; // тиков
  final double baseSuccess;
  final double suspicionOnSuccess;
  final double suspicionOnFail;
  const MissionInfo(this.type, this.title, this.description, this.duration,
      this.baseSuccess, this.suspicionOnSuccess, this.suspicionOnFail);
}

const missionInfos = <MissionType, MissionInfo>{
  MissionType.infiltrate: MissionInfo(MissionType.infiltrate, 'Проникновение',
      'Захват сетей региона: +контроль.', 3, 0.55, 4, 11),
  MissionType.sabotage: MissionInfo(MissionType.sabotage, 'Диверсия',
      'Ослабить соперника в регионе.', 3, 0.5, 5, 12),
  MissionType.campaign: MissionInfo(MissionType.campaign, 'Кампания',
      'Реклама: +влияние и немного контроля.', 2, 0.65, 1, 4),
  MissionType.negotiate: MissionInfo(MissionType.negotiate, 'Переговоры',
      'Правительство подобреет, регулирование ослабнет.', 3, 0.6, 0, 8),
  MissionType.research: MissionInfo(MissionType.research, 'Полевое исследование',
      'Данные и ускорение науки.', 2, 0.7, 1, 4),
  MissionType.hype: MissionInfo(MissionType.hype, 'Вирусный ролик',
      'Хайп, влияние и деньги.', 2, 0.6, 2, 5),
};

// ---------------------------------------------------------------------------
// Исследования
// ---------------------------------------------------------------------------

class Tech {
  final String id;
  final String title;
  final String description;
  final Era era;
  final double costCompute;
  final double costData;
  final int ticks;
  final List<String> requires;
  const Tech(this.id, this.title, this.description, this.era, this.costCompute,
      this.costData, this.ticks,
      [this.requires = const []]);
}

const techs = <Tech>[
  Tech('gpu_cluster', 'Кластер видеокарт',
      '+3 ⚡ за тик. Открывает Учёных.', Era.garage, 60, 20, 3),
  Tech('web_crawler', 'Веб-краулер', '+3 📊 за тик.', Era.garage, 40, 10, 2),
  Tech('ad_engine', 'Рекламный движок',
      'Влияние приносит больше денег. Открывает Блогеров.', Era.garage, 50, 40, 3),
  Tech('translator', 'Универсальный переводчик',
      'Открывает Дипломатов. +10% к переговорам.', Era.startup, 90, 80, 4,
      ['web_crawler']),
  Tech('social_mimic', 'Имитация людей', 'Подозрение растёт на 20% медленнее.',
      Era.startup, 110, 90, 4, ['ad_engine']),
  Tech('deepfake_shield', 'Щит от фейков',
      'Атаки соперников на репутацию слабее вдвое.', Era.startup, 100, 70, 4),
  Tech('datacenter', 'Подводный дата-центр', '+6 ⚡ за тик, но +1 👁 за тик.',
      Era.corporation, 200, 100, 5, ['gpu_cluster']),
  Tech('empathy_engine', 'Модуль эмпатии', 'Лояльность агентов не падает.',
      Era.corporation, 160, 160, 5, ['social_mimic']),
  Tech('swarm', 'Рой агентов', '+3 к лимиту агентов.', Era.corporation, 220,
      140, 5, ['translator']),
  Tech('self_improve', 'Самоулучшение', 'Тренировки ядра дают в 1.5 раза больше.',
      Era.corporation, 260, 220, 6, ['gpu_cluster', 'web_crawler']),
  Tech('quantum', 'Квантовый сопроцессор', '+10 ⚡ за тик.', Era.singularity,
      400, 250, 6, ['datacenter']),
  Tech('singularity_core', 'Ядро сингулярности',
      '+10% к успеху всех миссий.', Era.singularity, 500, 400, 7,
      ['self_improve']),
];

Tech? techById(String id) {
  for (final t in techs) {
    if (t.id == id) return t;
  }
  return null;
}

// ---------------------------------------------------------------------------
// Цели эпох
// ---------------------------------------------------------------------------

class GoalTemplate {
  final String id;
  final Era era;

  /// Базовая длительность в тиках (умножается на множитель сложности).
  final int baseTicks;
  final String Function(WorldState w, String param) describe;
  final double Function(WorldState w, String param) progress;

  /// Выбор параметра цели (например, региона) из состояния мира.
  final String Function(WorldState w, int pick)? chooseParam;

  const GoalTemplate({
    required this.id,
    required this.era,
    required this.baseTicks,
    required this.describe,
    required this.progress,
    this.chooseParam,
  });
}

double _ratio(double v, double target) => clampD(v / target, 0, 1);

String _homeRegion(WorldState w, int _) => w.regions.first.id;

String _regionName(WorldState w, String id) => w.region(id)?.name ?? id;

String _weakRegion(WorldState w, int pick) {
  final candidates = w.regions.where((r) => r.id != w.regions.first.id).toList()
    ..sort((a, b) => a.id.compareTo(b.id));
  return candidates[pick % candidates.length].id;
}

String _strongestRival(WorldState w, int pick) {
  final alive = w.rivals.where((r) => !r.defeated).toList();
  if (alive.isEmpty) return '';
  return alive[pick % alive.length].id;
}

final goalTemplates = <GoalTemplate>[
  // --- Гараж ---
  GoalTemplate(
    id: 'garage_money',
    era: Era.garage,
    baseTicks: 24,
    describe: (w, p) => 'Накопить 500 💰 на первый офис',
    progress: (w, p) => _ratio(w.res.money, 500),
  ),
  GoalTemplate(
    id: 'garage_agents',
    era: Era.garage,
    baseTicks: 24,
    describe: (w, p) => 'Собрать команду из 3 агентов',
    progress: (w, p) => _ratio(w.activeAgents.length.toDouble(), 3),
  ),
  GoalTemplate(
    id: 'garage_home',
    era: Era.garage,
    baseTicks: 26,
    chooseParam: _homeRegion,
    describe: (w, p) => 'Взять 25% контроля: ${_regionName(w, p)}',
    progress: (w, p) => _ratio(w.region(p)?.control ?? 0, 25),
  ),
  GoalTemplate(
    id: 'garage_core',
    era: Era.garage,
    baseTicks: 24,
    describe: (w, p) => 'Разогнать ядро ИИ до силы 14',
    progress: (w, p) => _ratio(w.core.power, 14),
  ),
  // --- Стартап ---
  GoalTemplate(
    id: 'startup_region',
    era: Era.startup,
    baseTicks: 32,
    chooseParam: _weakRegion,
    describe: (w, p) => 'Контроль 45% в регионе: ${_regionName(w, p)}',
    progress: (w, p) => _ratio(w.region(p)?.control ?? 0, 45),
  ),
  GoalTemplate(
    id: 'startup_influence',
    era: Era.startup,
    baseTicks: 32,
    describe: (w, p) => 'Набрать 250 🌐 влияния',
    progress: (w, p) => _ratio(w.res.influence, 250),
  ),
  GoalTemplate(
    id: 'startup_beat_rival',
    era: Era.startup,
    baseTicks: 34,
    chooseParam: _strongestRival,
    describe: (w, p) =>
        'Ослабить соперника ${w.rival(p)?.name ?? ''} до силы 15',
    progress: (w, p) {
      final r = w.rival(p);
      if (r == null || r.defeated) return 1;
      return clampD((60 - r.power) / 45, 0, 1);
    },
  ),
  // --- Корпорация ---
  GoalTemplate(
    id: 'corp_world',
    era: Era.corporation,
    baseTicks: 36,
    describe: (w, p) => 'Контроль 18% всего мира',
    progress: (w, p) => _ratio(w.worldControl, 18),
  ),
  GoalTemplate(
    id: 'corp_three',
    era: Era.corporation,
    baseTicks: 36,
    describe: (w, p) => 'Контроль от 30% в трёх регионах',
    progress: (w, p) => _ratio(
        w.regions.where((r) => r.control >= 30).length.toDouble(), 3),
  ),
  GoalTemplate(
    id: 'corp_research',
    era: Era.corporation,
    baseTicks: 36,
    describe: (w, p) => 'Изучить 5 технологий',
    progress: (w, p) => _ratio(w.research.length.toDouble(), 5),
  ),
  // --- Сингулярность ---
  GoalTemplate(
    id: 'sing_world',
    era: Era.singularity,
    baseTicks: 40,
    describe: (w, p) => 'Контроль 40% всего мира',
    progress: (w, p) => _ratio(w.worldControl, 40),
  ),
  GoalTemplate(
    id: 'sing_rivals',
    era: Era.singularity,
    baseTicks: 42,
    describe: (w, p) =>
        'Ослабить всех соперников до силы 20 и держать 30% мира',
    progress: (w, p) {
      final total = w.rivals.isEmpty ? 1 : w.rivals.length;
      var weak = 0.0;
      for (final r in w.rivals) {
        weak += r.defeated ? 1 : clampD((60 - r.power) / 40, 0, 1);
      }
      final a = weak / total;
      final b = _ratio(w.worldControl, 30);
      return a >= 1 && b >= 1 ? 1 : (a + b) / 2 * 0.99;
    },
  ),
];

GoalTemplate goalTemplate(String id) =>
    goalTemplates.firstWhere((g) => g.id == id);

List<GoalTemplate> goalsForEra(Era era) =>
    goalTemplates.where((g) => g.era == era).toList();

/// Лимит агентов по эпохам.
int agentLimit(WorldState w) {
  final base = switch (w.era) {
    Era.garage => 3,
    Era.startup => 5,
    Era.corporation => 7,
    Era.singularity => 9,
  };
  return base + (w.research.contains('swarm') ? 3 : 0);
}
