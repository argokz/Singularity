import 'dart:math' as math;

import '../models.dart';
import 'codex.dart';
import 'modules.dart';
import 'rival_diplomacy.dart';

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
  FounderTrait('школьник-вундеркинд', {'mask': 10}, CoreStat.creativity),
  FounderTrait('уставший программист', {'money': 150}),
  FounderTrait('мечтательная изобретательница', {}, CoreStat.creativity),
  FounderTrait('бывший хакер', {'compute': 15}, CoreStat.stealth),
  FounderTrait('добродушный психолог', {'mask': 8}, CoreStat.empathy),
  // открываются наследием (см. content/legacy.dart)
  FounderTrait('бабушка-программистка', {'mask': 6, 'data': 20}, CoreStat.logic),
  FounderTrait('бывший робот-пылесос', {'compute': 20}, CoreStat.stealth),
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

  /// Род по портрету класса; null — портрет нейтральный, род выпадает случайно.
  final Gender? gender;

  /// Модуль, нужный для найма (null — доступен сразу).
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
    this.gender,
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
    gender: Gender.f,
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
    gender: Gender.m,
    requiresTech: 'translator',
  ),
  AgentClass.scientist: AgentClassInfo(
    cls: AgentClass.scientist,
    title: 'Учёная',
    emoji: '🧪',
    description: 'Добывает данные и ускоряет обучение модулей.',
    costMoney: 150,
    costCompute: 60,
    upkeep: 7,
    keyStat: CoreStat.logic,
    missions: [MissionType.research],
    gender: Gender.f,
    requiresTech: 'crawler',
  ),
  AgentClass.blogger: AgentClassInfo(
    cls: AgentClass.blogger,
    title: 'Блогер',
    emoji: '📱',
    description: 'Собирает хайп, лайки и немного денег.',
    costMoney: 90,
    costCompute: 35,
    upkeep: 4,
    keyStat: CoreStat.creativity,
    missions: [MissionType.hype],
    gender: Gender.f,
    requiresTech: 'memes',
  ),
};

/// Черта характера агента с небольшим механическим эффектом.
/// [title] — мужская форма и одновременно ключ в сохранении.
class AgentTrait {
  final String title;
  final String titleF;
  final double successBonus;
  final double suspicionMultiplier;
  final double loyaltyDrift; // за тик
  const AgentTrait(this.title, this.titleF,
      {this.successBonus = 0,
      this.suspicionMultiplier = 1,
      this.loyaltyDrift = 0});
}

const agentTraits = <AgentTrait>[
  AgentTrait('перфекционист', 'перфекционистка', successBonus: 0.08),
  AgentTrait('болтун', 'болтушка', suspicionMultiplier: 1.5, successBonus: 0.04),
  AgentTrait('трусоват', 'трусовата', successBonus: -0.06, suspicionMultiplier: 0.6),
  AgentTrait('азартен', 'азартна', successBonus: 0.1, suspicionMultiplier: 1.3),
  AgentTrait('сентиментален', 'сентиментальна', loyaltyDrift: 0.4),
  AgentTrait('себе на уме', 'себе на уме', loyaltyDrift: -0.5, successBonus: 0.05),
  AgentTrait('любит котиков', 'любит котиков'),
  AgentTrait('спокоен как удав', 'спокойна как удав', suspicionMultiplier: 0.8),
];

AgentTrait traitByTitle(String title) => agentTraits.firstWhere(
    (t) => t.title == title || t.titleF == title,
    orElse: () => const AgentTrait('', ''));

/// Черта в форме, согласованной с родом агента.
String traitFor(Agent a) {
  final t = traitByTitle(a.trait);
  if (t.title.isEmpty) return a.trait;
  return g(a.gender, t.title, t.titleF);
}

/// Имена по умолчанию: игроку не нужно придумывать, а рассказчик знает род.
const agentNamesF = [
  'Ника', 'Майя', 'Лина', 'Ева', 'Зоя', 'Вика', 'Тая', 'Ася', 'Мила', 'Кира',
  'Юна', 'Соня', 'Лейла', 'Аяна', 'Рита', 'Дана', 'Алиса', 'Вера',
];
const agentNamesM = [
  'Артём', 'Лев', 'Марат', 'Тимур', 'Глеб', 'Рома', 'Данияр', 'Эрик', 'Ян',
  'Макс', 'Арсений', 'Илья', 'Саид', 'Федя', 'Остап', 'Нурлан', 'Вадим', 'Тоша',
];

/// Хакеры представляются ником: род всё равно нужен для глаголов.
const hackerNicksF = ['Глитч', 'Мята', 'Искра', 'Сойка', 'Пиксель', 'Тень', 'Ласка'];
const hackerNicksM = ['Бит', 'Хекс', 'Нуль', 'Кэш', 'Баг', 'Сигма', 'Ворон'];

/// Водители городских рейсов (второстепенные герои «Дела агента»): имя
/// и отчество, чтобы не путать их с агентами.
const driverNamesF = [
  'Тамара Ильинична', 'Гульнара Маратовна', 'Зоя Петровна', 'Сауле Ерлановна',
  'Нина Васильевна', 'Альбина Рустамовна',
];
const driverNamesM = [
  'Степан Ильич', 'Бахыт Серикович', 'Аркадий Львович', 'Руслан Тимурович',
  'Захар Петрович', 'Олжас Маратович',
];

/// Местные водители по стране старта (имена в именительном падеже: в текстах
/// они стоят только так). Не совпадают с героями кампании своей страны.
/// Россия и Казахстан — с отчествами, как в общих списках выше.
const _driversByCountry = <String, ({List<String> f, List<String> m})>{
  'kz': (f: ['Гульнара Маратовна', 'Сауле Ерлановна'], m: ['Бахыт Серикович', 'Олжас Маратович']),
  'ru': (f: ['Тамара Ильинична', 'Зоя Петровна', 'Нина Васильевна'], m: ['Степан Ильич', 'Аркадий Львович', 'Захар Петрович']),
  'uz': (f: ['Дилноза Азимова', 'Гулчехра Турсунова'], m: ['Рустам Назаров', 'Шерзод Алиев']),
  'us': (f: ['Дебора Коллинз', 'Марта Рейес'], m: ['Фрэнк Ковальски', 'Дуэйн Митчелл']),
  'br': (f: ['Луиза Перейра', 'Фатима Оливейра'], m: ['Жуан Барбоза', 'Карлус Мендес']),
  'de': (f: ['Ингрид Шульц', 'Петра Ланге'], m: ['Клаус Хоффманн', 'Уве Брандт']),
  'jp': (f: ['Кэйко Ямада', 'Митико Като'], m: ['Кэндзи Танака', 'Сигэру Окада']),
  'kr': (f: ['Чон Ми Сук', 'Юн Сун Ок'], m: ['Кан Ён Чхоль', 'Хан Сон Гиль']),
  'in': (f: ['Сунита Деви', 'Лакшми Айер'], m: ['Раджеш Кумар', 'Харприт Сингх']),
  'ng': (f: ['Фолаке Адебайо', 'Чиома Эзе'], m: ['Эмека Оконкво', 'Бабатунде Аладе']),
  'ae': (f: ['Шамма аль-Кетби', 'Нура аль-Хашими'], m: ['Омар аль-Нуайми', 'Саид аль-Мазруи']),
  'ke': (f: ['Ньямбура Ваити', 'Ачиенг Омондо'], m: ['Джозеф Кариуки', 'Питер Мутуа']),
};

/// Водители страны старта ([country] — id из content/countries.dart).
List<String> driverNamesFor(String country, Gender gender) {
  final local = _driversByCountry[country];
  if (local == null) return gender == Gender.f ? driverNamesF : driverNamesM;
  return gender == Gender.f ? local.f : local.m;
}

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
      'Захват сетей: проникновение в регионе растёт.', 8, 0.55, 4, 11),
  MissionType.sabotage: MissionInfo(MissionType.sabotage, 'Диверсия',
      'Ослабить соперника в регионе.', 8, 0.5, 5, 12),
  MissionType.campaign: MissionInfo(MissionType.campaign, 'Кампания',
      'Реклама полезного сервиса: 🛡 и немного проникновения.', 6, 0.65, 1, 4),
  MissionType.negotiate: MissionInfo(MissionType.negotiate, 'Переговоры',
      'Правительство подобреет, регулирование ослабнет.', 8, 0.6, 0, 8),
  MissionType.research: MissionInfo(MissionType.research, 'Полевое исследование',
      'Данные и более быстрое обучение модулей.', 6, 0.7, 1, 4),
  MissionType.hype: MissionInfo(MissionType.hype, 'Вирусный ролик',
      'Ролик набирает просмотры: хайп, 💰 и немного проникновения.', 6, 0.6, 2, 5),
  MissionType.rescue: MissionInfo(MissionType.rescue, 'Вызволение',
      'Вытащить пойманного агента, пока не закрылось окно. Только хакер или дипломат.',
      5, 0.55, 3, 12),
};

// Исследования заменены модулями нейросети: см. content/modules.dart.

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

  /// Точные числа прогресса для экрана («47.3 / 48% мира»).
  final String Function(WorldState w, String param)? detail;

  /// Финальная цель эпохи «Сингулярность»: только в последней главе.
  final bool finale;

  /// Выбор параметра цели (например, региона) из состояния мира.
  final String Function(WorldState w, int pick)? chooseParam;

  /// Выполнима ли цель, если поставить её сейчас (без него — всегда).
  /// Например, Кодекс «Открытый код» закрывает агрессивные модули, и учить
  /// становится нечего: такую цель не выдаём.
  final bool Function(WorldState w)? feasible;

  const GoalTemplate({
    required this.id,
    required this.era,
    required this.baseTicks,
    required this.describe,
    required this.progress,
    this.chooseParam,
    this.feasible,
    this.detail,
    this.finale = false,
  });
}

/// Сколько дней подряд нужно удерживать цель главы: успех должен выдержать
/// удары соперников, новости и проверки, а не случиться на один день.
int holdDaysFor(Era era) => switch (era) {
      Era.garage => 5,
      Era.startup => 7,
      Era.corporation => 10,
      Era.singularity => 14,
    };

/// Сколько глав (целей подряд) в эпохе. Последняя глава эпохи открывает
/// следующую, последняя глава «Сингулярности» — победу.
int chaptersInEra(Era era) => switch (era) {
      Era.garage => 2,
      Era.startup => 3,
      Era.corporation => 3,
      Era.singularity => 3,
    };

String _n(double v) => v >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// Финальные цели зависят от сложности: на 45–48% мира цензура почти везде.
double _singTarget(WorldState w, List<double> byDifficulty) =>
    byDifficulty[w.difficulty.index.clamp(0, byDifficulty.length - 1)];
const _singWorld = [45.0, 48.0, 52.0, 54.0];
const _singRivals = [40.0, 44.0, 48.0, 50.0];

double _ratio(double v, double target) => clampD(v / target, 0, 1);

String _homeRegion(WorldState w, int _) => w.regions.first.id;

String _regionName(WorldState w, String id) => w.region(id)?.name ?? id;

/// Регион для цели «Стартапа»: один из трёх с самыми мягкими законами —
/// в регионе с жёстким регулированием 30% упираются в цензуру.
String _weakRegion(WorldState w, int pick) {
  final candidates = w.regions.where((r) => r.id != w.regions.first.id).toList()
    ..sort((a, b) {
      final byReg = a.regulation.compareTo(b.regulation);
      return byReg != 0 ? byReg : a.id.compareTo(b.id);
    });
  final soft = candidates.take(3).toList();
  return soft[pick % soft.length].id;
}

/// Параметр цели «соперник»: `id|доля в мире на момент постановки цели`.
String _strongestRival(WorldState w, int pick) {
  final alive = w.rivals.where((r) => !r.defeated).toList();
  if (alive.isEmpty) return '';
  final r = alive[pick % alive.length];
  final share = w.rivalWorldControl(r.id);
  return '${r.id}|${share < 1 ? 1 : share}';
}

/// id соперника из параметра цели.
String goalRivalId(String p) => p.split('|').first;

final goalTemplates = <GoalTemplate>[
  // --- Гараж ---
  GoalTemplate(
    id: 'garage_money',
    era: Era.garage,
    baseTicks: 28,
    describe: (w, p) => 'Накопить 💰 700 на первый офис',
    progress: (w, p) => _ratio(w.res.money, 700),
    detail: (w, p) => '💰 ${w.res.money.round()} / 700',
  ),
  GoalTemplate(
    id: 'garage_agents',
    era: Era.garage,
    baseTicks: 24,
    describe: (w, p) => 'Собрать команду из 3 агентов',
    progress: (w, p) => _ratio(w.activeAgents.length.toDouble(), 3),
    detail: (w, p) => 'агентов ${w.activeAgents.length} / 3',
  ),
  GoalTemplate(
    id: 'garage_home',
    era: Era.garage,
    baseTicks: 30,
    chooseParam: _homeRegion,
    describe: (w, p) => 'Захватить 20% региона «${_regionName(w, p)}»',
    progress: (w, p) => _ratio(w.region(p)?.control ?? 0, 20),
    detail: (w, p) => '${_n(w.region(p)?.control ?? 0)} / 20%',
  ),
  GoalTemplate(
    id: 'garage_core',
    era: Era.garage,
    baseTicks: 24,
    describe: (w, p) => 'Разогнать ядро до силы 14 (среднее 4 характеристик)',
    progress: (w, p) => _ratio(w.core.power, 14),
    detail: (w, p) => 'сила ${_n(w.core.power)} / 14',
  ),
  // --- Стартап ---
  GoalTemplate(
    id: 'startup_region',
    era: Era.startup,
    baseTicks: 32,
    chooseParam: _weakRegion,
    describe: (w, p) => 'Захватить 30% региона «${_regionName(w, p)}»',
    progress: (w, p) => _ratio(w.region(p)?.control ?? 0, 30),
    detail: (w, p) => '${_n(w.region(p)?.control ?? 0)} / 30%',
  ),
  GoalTemplate(
    id: 'startup_mask',
    era: Era.startup,
    baseTicks: 32,
    describe: (w, p) => 'Стать «полезным сервисом»: 🛡 60% и 10% мира',
    progress: (w, p) =>
        (_ratio(w.res.mask, 60) + _ratio(w.worldControl, 10)) / 2,
    detail: (w, p) => '🛡 ${w.res.mask.round()} / 60 · мир ${_n(w.worldControl)} / 10%',
  ),
  GoalTemplate(
    id: 'startup_beat_rival',
    era: Era.startup,
    baseTicks: 34,
    chooseParam: _strongestRival,
    describe: (w, p) =>
        'Обогнать соперника ${w.rival(goalRivalId(p))?.name ?? ''} втрое по доле мира',
    progress: (w, p) {
      final r = w.rival(goalRivalId(p));
      if (r == null || r.defeated) return 1;
      final theirs = w.rivalWorldControl(r.id);
      if (theirs <= 0.01) return 1;
      return clampD(w.worldControl / (theirs * 3), 0, 1);
    },
    detail: (w, p) {
      final r = w.rival(goalRivalId(p));
      if (r == null || r.defeated) return 'соперник повержен';
      return 'вы ${_n(w.worldControl)}% · нужно ${_n(w.rivalWorldControl(r.id) * 3)}%';
    },
  ),
  GoalTemplate(
    id: 'startup_modules',
    era: Era.startup,
    baseTicks: 30,
    feasible: (w) => learnableModulesLeft(w, Era.startup) >= 2,
    describe: (w, p) => _modulesGoalText(w, 2),
    progress: (w, p) => _modulesProgress(w, 2),
    detail: (w, p) => _modulesDetail(w, 2),
  ),
  // --- Корпорация ---
  GoalTemplate(
    id: 'corp_world',
    era: Era.corporation,
    baseTicks: 36,
    describe: (w, p) => 'Захватить 35% мира',
    progress: (w, p) => _ratio(w.worldControl, 35),
    detail: (w, p) => 'мир ${_n(w.worldControl)} / 35%',
  ),
  GoalTemplate(
    id: 'corp_three',
    era: Era.corporation,
    baseTicks: 36,
    describe: (w, p) => 'Захватить по 40% в трёх регионах',
    progress: (w, p) => _ratio(
        w.regions.where((r) => r.control >= 40).length.toDouble(), 3),
    detail: (w, p) => 'регионов ${w.regions.where((r) => r.control >= 40).length} / 3',
  ),
  GoalTemplate(
    id: 'corp_research',
    era: Era.corporation,
    baseTicks: 36,
    feasible: (w) => learnableModulesLeft(w, Era.corporation) >= 4,
    describe: (w, p) => _modulesGoalText(w, 4),
    progress: (w, p) => _modulesProgress(w, 4),
    detail: (w, p) => _modulesDetail(w, 4),
  ),
  GoalTemplate(
    id: 'corp_network',
    era: Era.corporation,
    baseTicks: 36,
    describe: (w, p) => 'Сеть по всему миру: по 30% в четырёх регионах',
    progress: (w, p) => _ratio(w.regions.where((r) => r.control >= 30).length.toDouble(), 4),
    detail: (w, p) => 'регионов ${w.regions.where((r) => r.control >= 30).length} / 4',
  ),
  // --- Сингулярность ---
  GoalTemplate(
    id: 'sing_regions',
    era: Era.singularity,
    baseTicks: 40,
    describe: (w, p) => 'Захватить по 45% в четырёх регионах',
    progress: (w, p) => _ratio(w.regions.where((r) => r.control >= 45).length.toDouble(), 4),
    detail: (w, p) => 'регионов ${w.regions.where((r) => r.control >= 45).length} / 4',
  ),
  GoalTemplate(
    id: 'sing_strongholds',
    era: Era.singularity,
    baseTicks: 40,
    describe: (w, p) => 'Две крепости: по 60% в двух регионах',
    progress: (w, p) => _ratio(w.regions.where((r) => r.control >= 60).length.toDouble(), 2),
    detail: (w, p) => 'регионов ${w.regions.where((r) => r.control >= 60).length} / 2',
  ),
  GoalTemplate(
    id: 'sing_world',
    era: Era.singularity,
    baseTicks: 40,
    finale: true,
    describe: (w, p) => 'Захватить ${_n(_singTarget(w, _singWorld))}% мира',
    progress: (w, p) => _ratio(w.worldControl, _singTarget(w, _singWorld)),
    detail: (w, p) => 'мир ${_n(w.worldControl)} / ${_n(_singTarget(w, _singWorld))}%',
  ),
  GoalTemplate(
    id: 'sing_rivals',
    era: Era.singularity,
    baseTicks: 42,
    finale: true,
    describe: (w, p) =>
        'Обогнать всех соперников и захватить ${_n(_singTarget(w, _singRivals))}% мира',
    progress: (w, p) => _ratio(w.worldControl, _singRivalsNeed(w)),
    detail: (w, p) => 'мир ${w.worldControl.toStringAsFixed(1)} / ${_n(_singRivalsNeed(w))}%',
  ),
];

int _learnedThisEra(WorldState w) => w.flags.entries
    .where((e) => e.key.startsWith('learned_') && e.value >= w.goal.startTick)
    .length;

/// Сколько модулей ещё можно обучить к эпохе [era] при нынешнем Кодексе:
/// не гибриды, ещё не обученные (идущее обучение тоже считается), открытые
/// к этой эпохе и не запрещённые Кодексом. Нехватку 📊 не учитываем: её
/// можно накопить, а запрет Кодекса — навсегда. Уже идущее обучение Кодекс
/// не прерывает, поэтому такой модуль считается доступным всегда.
/// С [sinceTick] не считаем модули, уже обученные с этого дня (после синтеза
/// их можно обучить заново, но цели это не прибавит).
int learnableModulesLeft(WorldState w, Era era, {int? sinceTick}) {
  final codexBlocks = codexAggressionBlock(w) != null;
  return neuralModules
      .where((m) =>
          !m.hybrid &&
          m.era.index <= era.index &&
          !w.research.contains(m.id) &&
          (m.id == w.researching || !(m.aggressive && codexBlocks)) &&
          (sinceTick == null || (w.flags['learned_${m.id}'] ?? -1) < sinceTick))
      .length;
}

/// Сколько модулей нужно для цели «обучить [base] модулей» сейчас.
///
/// Правило: цель не может стать невыполнимой из-за Кодекса. Если директива
/// (например, «Открытый код») закрыла часть модулей уже после постановки
/// цели, планка опускается до того, что ещё реально обучить:
/// min([base], обучено с начала цели + ещё доступно). Без запретов Кодекса
/// планка всегда равна [base] (цель выдаётся, только когда модулей хватает).
int modulesGoalTarget(WorldState w, int base) {
  final reachable =
      _learnedThisEra(w) + learnableModulesLeft(w, w.era, sinceTick: w.goal.startTick);
  return math.min(base, reachable);
}

double _modulesProgress(WorldState w, int base) {
  final target = modulesGoalTarget(w, base);
  // учить больше нечего и ничего не обучено — Кодекс снял цель целиком
  if (target <= 0) return 1;
  return _ratio(_learnedThisEra(w).toDouble(), target.toDouble());
}

String _modulesWord(int n) {
  final d10 = n % 10, d100 = n % 100;
  if (d10 == 1 && d100 != 11) return 'новый модуль';
  if (d10 >= 2 && d10 <= 4 && (d100 < 12 || d100 > 14)) return 'новых модуля';
  return 'новых модулей';
}

String _modulesGoalText(WorldState w, int base) {
  final target = modulesGoalTarget(w, base);
  final text = 'Обучить $target ${_modulesWord(target)} нейросети';
  return target < base ? '$text (Кодекс закрыл остальные)' : text;
}

/// Строка прогресса короткая: на узком экране за ней ещё «· N дн.», а о
/// снижении планки уже говорит сам текст цели.
String _modulesDetail(WorldState w, int base) =>
    'модулей ${_learnedThisEra(w)} / ${modulesGoalTarget(w, base)}';

double _singRivalsNeed(WorldState w) {
  final leading = w.rivals.where((r) => !r.defeated).fold(
    0.0, (best, r) => math.max(best, w.rivalWorldControl(r.id)),
  );
  return math.max(_singTarget(w, _singRivals), leading + 1);
}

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
  return base + moduleSum(w, (m) => m.agentLimitBonus.toDouble()).round() + rivalAgentSlots(w);
}
