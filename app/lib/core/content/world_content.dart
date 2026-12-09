import 'dart:math' as math;

import '../l10n.dart';
import '../models.dart';
import 'codex.dart';
import 'modules.dart';
import 'rival_diplomacy.dart';

/// Шаблон региона мира. Веса в сумме дают 1.
/// Название и города хранятся на обоих языках: список остаётся const
/// (генератор мира сравнивает шаблоны по ссылке).
class RegionTemplate {
  final String id;
  final String nameRu;
  final String nameEn;
  final double weight;
  final List<String> citiesRu;
  final List<String> citiesEn;
  const RegionTemplate(this.id, this.nameRu, this.nameEn, this.weight, this.citiesRu, this.citiesEn);

  String get name => tr(nameRu, nameEn);
  List<String> get cities => L.en ? citiesEn : citiesRu;
}

const regionTemplates = <RegionTemplate>[
  RegionTemplate('na', 'Северная Америка', 'North America', 0.16,
      ['Сан-Франциско', 'Торонто', 'Остин', 'Сиэтл'], ['San Francisco', 'Toronto', 'Austin', 'Seattle']),
  RegionTemplate('latam', 'Латинская Америка', 'Latin America', 0.10,
      ['Сан-Паулу', 'Мехико', 'Буэнос-Айрес', 'Богота'], ['São Paulo', 'Mexico City', 'Buenos Aires', 'Bogotá']),
  RegionTemplate('eu', 'Европа', 'Europe', 0.15,
      ['Берлин', 'Таллин', 'Лиссабон', 'Амстердам'], ['Berlin', 'Tallinn', 'Lisbon', 'Amsterdam']),
  RegionTemplate('africa', 'Африка', 'Africa', 0.11,
      ['Найроби', 'Лагос', 'Кейптаун', 'Каир'], ['Nairobi', 'Lagos', 'Cape Town', 'Cairo']),
  RegionTemplate('mideast', 'Ближний Восток', 'Middle East', 0.08,
      ['Дубай', 'Тель-Авив', 'Доха', 'Эр-Рияд'], ['Dubai', 'Tel Aviv', 'Doha', 'Riyadh']),
  RegionTemplate('eurasia', 'Северная Евразия', 'Northern Eurasia', 0.10,
      ['Новосибирск', 'Алматы', 'Казань', 'Ташкент'], ['Novosibirsk', 'Almaty', 'Kazan', 'Tashkent']),
  RegionTemplate('asia', 'Восточная Азия', 'East Asia', 0.20,
      ['Шэньчжэнь', 'Сеул', 'Токио', 'Тайбэй'], ['Shenzhen', 'Seoul', 'Tokyo', 'Taipei']),
  RegionTemplate('south', 'Южная Азия и Океания', 'South Asia & Oceania', 0.10,
      ['Бангалор', 'Сингапур', 'Сидней', 'Джакарта'], ['Bangalore', 'Singapore', 'Sydney', 'Jakarta']),
];

List<String> get rivalNames => L.en
    ? const ['OMEGA', 'Hyperion', 'COGNIT', 'Motherboard', 'Synapse-9', 'Bytewise', 'Nimbus', 'Silent Server']
    : const ['ОМЕГА', 'Гиперион', 'КОГНИТ', 'Мать-Плата', 'Синапс-9', 'Байтовед', 'Нимбус', 'Тихий Сервер'];

/// Характер основателя: даёт небольшой стартовый бонус.
/// [title] — русское название и одновременно ключ (сохранение, профиль,
/// наследие); на экран — [label].
class FounderTrait {
  final String title;
  final String titleEn;
  final Effects startBonus;
  final CoreStat? statBonus;
  const FounderTrait(this.title, this.titleEn, this.startBonus, [this.statBonus]);

  String get label => tr(title, titleEn);
}

const founderTraits = <FounderTrait>[
  FounderTrait('бывший киберспортсмен', 'a former esports pro', {'compute': 30}, CoreStat.logic),
  FounderTrait('изгнанная из института учёная', 'a scientist kicked out of her institute', {'data': 40}, CoreStat.logic),
  FounderTrait('школьник-вундеркинд', 'a schoolkid prodigy', {'mask': 10}, CoreStat.creativity),
  FounderTrait('уставший программист', 'a tired programmer', {'money': 150}),
  FounderTrait('мечтательная изобретательница', 'a dreamy inventor', {}, CoreStat.creativity),
  FounderTrait('бывший хакер', 'a former hacker', {'compute': 15}, CoreStat.stealth),
  FounderTrait('добродушный психолог', 'a good-natured psychologist', {'mask': 8}, CoreStat.empathy),
  // открываются наследием (см. content/legacy.dart)
  FounderTrait('бабушка-программистка', 'a programmer grandma', {'mask': 6, 'data': 20}, CoreStat.logic),
  FounderTrait('бывший робот-пылесос', 'a former robot vacuum', {'compute': 20}, CoreStat.stealth),
];

/// Название основателя на текущем языке по ключу (русскому названию).
/// Незнакомый ключ (старое сохранение) возвращается как есть.
String founderLabel(String title) {
  for (final f in founderTraits) {
    if (f.title == title) return f.label;
  }
  return title;
}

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

Map<AgentClass, AgentClassInfo> get agentClasses => {
  AgentClass.hacker: AgentClassInfo(
    cls: AgentClass.hacker,
    title: tr('Хакер', 'Hacker'),
    emoji: '🕶',
    description: tr('Тихо проникает в сети и мешает соперникам.', 'Quietly slips into networks and gets in rivals’ way.'),
    costMoney: 120,
    costCompute: 40,
    upkeep: 6,
    keyStat: CoreStat.stealth,
    missions: [MissionType.infiltrate, MissionType.sabotage],
  ),
  AgentClass.marketer: AgentClassInfo(
    cls: AgentClass.marketer,
    title: tr('Маркетолог', 'Marketer'),
    emoji: '📣',
    description: tr('Продаёт ваш ИИ людям. Иногда слишком громко.', 'Sells your AI to people. Sometimes too loudly.'),
    costMoney: 100,
    costCompute: 25,
    upkeep: 5,
    keyStat: CoreStat.creativity,
    missions: [MissionType.campaign],
    gender: Gender.f,
  ),
  AgentClass.diplomat: AgentClassInfo(
    cls: AgentClass.diplomat,
    title: tr('Дипломат', 'Diplomat'),
    emoji: '🤝',
    description: tr('Договаривается с правительствами.', 'Cuts deals with governments.'),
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
    title: tr('Учёная', 'Scientist'),
    emoji: '🧪',
    description: tr('Добывает данные и ускоряет обучение модулей.', 'Mines data and speeds up module training.'),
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
    title: tr('Блогер', 'Blogger'),
    emoji: '📱',
    description: tr('Собирает хайп, лайки и немного денег.', 'Gathers hype, likes and a little money.'),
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
/// [title] — мужская форма и одновременно ключ в сохранении; [en] — для
/// английского интерфейса (род там не нужен).
class AgentTrait {
  final String title;
  final String titleF;
  final String en;
  final double successBonus;
  final double suspicionMultiplier;
  final double loyaltyDrift; // за тик
  const AgentTrait(this.title, this.titleF, this.en,
      {this.successBonus = 0,
      this.suspicionMultiplier = 1,
      this.loyaltyDrift = 0});
}

const agentTraits = <AgentTrait>[
  AgentTrait('перфекционист', 'перфекционистка', 'perfectionist', successBonus: 0.08),
  AgentTrait('болтун', 'болтушка', 'chatterbox', suspicionMultiplier: 1.5, successBonus: 0.04),
  AgentTrait('трусоват', 'трусовата', 'a bit of a coward', successBonus: -0.06, suspicionMultiplier: 0.6),
  AgentTrait('азартен', 'азартна', 'thrill-seeker', successBonus: 0.1, suspicionMultiplier: 1.3),
  AgentTrait('сентиментален', 'сентиментальна', 'sentimental', loyaltyDrift: 0.4),
  AgentTrait('себе на уме', 'себе на уме', 'keeps to themselves', loyaltyDrift: -0.5, successBonus: 0.05),
  AgentTrait('любит котиков', 'любит котиков', 'loves kittens'),
  AgentTrait('спокоен как удав', 'спокойна как удав', 'cool as a cucumber', suspicionMultiplier: 0.8),
];

AgentTrait traitByTitle(String title) => agentTraits.firstWhere(
    (t) => t.title == title || t.titleF == title,
    orElse: () => const AgentTrait('', '', ''));

/// Черта в форме, согласованной с родом агента.
String traitFor(Agent a) {
  final t = traitByTitle(a.trait);
  if (t.title.isEmpty) return a.trait;
  return tr(g(a.gender, t.title, t.titleF), t.en);
}

/// Имена по умолчанию: игроку не нужно придумывать, а рассказчик знает род.
List<String> get agentNamesF => L.en
    ? const [
        'Nika', 'Maya', 'Lina', 'Eva', 'Zoya', 'Vika', 'Taya', 'Asya', 'Mila', 'Kira',
        'Yuna', 'Sonya', 'Leila', 'Ayana', 'Rita', 'Dana', 'Alisa', 'Vera',
      ]
    : const [
        'Ника', 'Майя', 'Лина', 'Ева', 'Зоя', 'Вика', 'Тая', 'Ася', 'Мила', 'Кира',
        'Юна', 'Соня', 'Лейла', 'Аяна', 'Рита', 'Дана', 'Алиса', 'Вера',
      ];
List<String> get agentNamesM => L.en
    ? const [
        'Artyom', 'Lev', 'Marat', 'Timur', 'Gleb', 'Roma', 'Daniyar', 'Erik', 'Yan',
        'Max', 'Arseny', 'Ilya', 'Said', 'Fedya', 'Ostap', 'Nurlan', 'Vadim', 'Tosha',
      ]
    : const [
        'Артём', 'Лев', 'Марат', 'Тимур', 'Глеб', 'Рома', 'Данияр', 'Эрик', 'Ян',
        'Макс', 'Арсений', 'Илья', 'Саид', 'Федя', 'Остап', 'Нурлан', 'Вадим', 'Тоша',
      ];

/// Хакеры представляются ником: род всё равно нужен для глаголов.
List<String> get hackerNicksF => L.en
    ? const ['Glitch', 'Mint', 'Spark', 'Jay', 'Pixel', 'Shade', 'Weasel']
    : const ['Глитч', 'Мята', 'Искра', 'Сойка', 'Пиксель', 'Тень', 'Ласка'];
List<String> get hackerNicksM => L.en
    ? const ['Bit', 'Hex', 'Nil', 'Cache', 'Bug', 'Sigma', 'Raven']
    : const ['Бит', 'Хекс', 'Нуль', 'Кэш', 'Баг', 'Сигма', 'Ворон'];

/// Водители городских рейсов (второстепенные герои «Дела агента»): имя
/// и отчество, чтобы не путать их с агентами.
List<String> get driverNamesF => L.en
    ? const [
        'Tamara Ilyinichna', 'Gulnara Maratovna', 'Zoya Petrovna', 'Saule Yerlanovna',
        'Nina Vasilyevna', 'Albina Rustamovna',
      ]
    : const [
        'Тамара Ильинична', 'Гульнара Маратовна', 'Зоя Петровна', 'Сауле Ерлановна',
        'Нина Васильевна', 'Альбина Рустамовна',
      ];
List<String> get driverNamesM => L.en
    ? const [
        'Stepan Ilyich', 'Bakhyt Serikovich', 'Arkady Lvovich', 'Ruslan Timurovich',
        'Zakhar Petrovich', 'Olzhas Maratovich',
      ]
    : const [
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

/// Те же водители латиницей — для английского интерфейса.
const _driversByCountryEn = <String, ({List<String> f, List<String> m})>{
  'kz': (f: ['Gulnara Maratovna', 'Saule Yerlanovna'], m: ['Bakhyt Serikovich', 'Olzhas Maratovich']),
  'ru': (f: ['Tamara Ilyinichna', 'Zoya Petrovna', 'Nina Vasilyevna'], m: ['Stepan Ilyich', 'Arkady Lvovich', 'Zakhar Petrovich']),
  'uz': (f: ['Dilnoza Azimova', 'Gulchehra Tursunova'], m: ['Rustam Nazarov', 'Sherzod Aliev']),
  'us': (f: ['Deborah Collins', 'Marta Reyes'], m: ['Frank Kowalski', 'Dwayne Mitchell']),
  'br': (f: ['Luiza Pereira', 'Fátima Oliveira'], m: ['João Barbosa', 'Carlos Mendes']),
  'de': (f: ['Ingrid Schulz', 'Petra Lange'], m: ['Klaus Hoffmann', 'Uwe Brandt']),
  'jp': (f: ['Keiko Yamada', 'Michiko Kato'], m: ['Kenji Tanaka', 'Shigeru Okada']),
  'kr': (f: ['Jeong Mi-suk', 'Yun Sun-ok'], m: ['Kang Young-chul', 'Han Seong-gil']),
  'in': (f: ['Sunita Devi', 'Lakshmi Iyer'], m: ['Rajesh Kumar', 'Harpreet Singh']),
  'ng': (f: ['Folake Adebayo', 'Chioma Eze'], m: ['Emeka Okonkwo', 'Babatunde Alade']),
  'ae': (f: ['Shamma Al Ketbi', 'Noura Al Hashimi'], m: ['Omar Al Nuaimi', 'Saeed Al Mazrouei']),
  'ke': (f: ['Nyambura Waithaka', 'Achieng Omondi'], m: ['Joseph Kariuki', 'Peter Mutua']),
};

/// Водители страны старта ([country] — id из content/countries.dart).
List<String> driverNamesFor(String country, Gender gender) {
  final local = (L.en ? _driversByCountryEn : _driversByCountry)[country];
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

Map<MissionType, MissionInfo> get missionInfos => {
  MissionType.infiltrate: MissionInfo(MissionType.infiltrate, tr('Проникновение', 'Infiltration'),
      tr('Захват сетей: проникновение в регионе растёт.', 'Network takeover: your share in the region grows.'), 8, 0.55, 4, 11),
  MissionType.sabotage: MissionInfo(MissionType.sabotage, tr('Диверсия', 'Sabotage'),
      tr('Ослабить соперника в регионе.', 'Weaken a rival in the region.'), 8, 0.5, 5, 12),
  MissionType.campaign: MissionInfo(MissionType.campaign, tr('Кампания', 'Campaign'),
      tr('Реклама полезного сервиса: 🛡 и немного проникновения.', 'Ads for a useful service: 🛡 and a bit of infiltration.'), 6, 0.65, 1, 4),
  MissionType.negotiate: MissionInfo(MissionType.negotiate, tr('Переговоры', 'Negotiations'),
      tr('Правительство подобреет, регулирование ослабнет.', 'The government warms up, regulation eases.'), 8, 0.6, 0, 8),
  MissionType.research: MissionInfo(MissionType.research, tr('Полевое исследование', 'Field research'),
      tr('Данные и более быстрое обучение модулей.', 'Data and faster module training.'), 6, 0.7, 1, 4),
  MissionType.hype: MissionInfo(MissionType.hype, tr('Вирусный ролик', 'Viral video'),
      tr('Ролик набирает просмотры: хайп, 💰 и немного проникновения.', 'The video racks up views: hype, 💰 and a bit of infiltration.'), 6, 0.6, 2, 5),
  MissionType.rescue: MissionInfo(MissionType.rescue, tr('Вызволение', 'Rescue'),
      tr('Вытащить пойманного агента, пока не закрылось окно. Только хакер или дипломат.', 'Pull out a caught agent before the window closes. Hacker or diplomat only.'),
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
    describe: (w, p) => tr('Накопить 💰 700 на первый офис', 'Save up 💰 700 for the first office'),
    progress: (w, p) => _ratio(w.res.money, 700),
    detail: (w, p) => '💰 ${w.res.money.round()} / 700',
  ),
  GoalTemplate(
    id: 'garage_agents',
    era: Era.garage,
    baseTicks: 24,
    describe: (w, p) => tr('Собрать команду из 3 агентов', 'Build a team of 3 agents'),
    progress: (w, p) => _ratio(w.activeAgents.length.toDouble(), 3),
    detail: (w, p) => tr('агентов ${w.activeAgents.length} / 3', 'agents ${w.activeAgents.length} / 3'),
  ),
  GoalTemplate(
    id: 'garage_home',
    era: Era.garage,
    baseTicks: 30,
    chooseParam: _homeRegion,
    describe: (w, p) => tr('Захватить 20% региона «${_regionName(w, p)}»', 'Capture 20% of ${_regionName(w, p)}'),
    progress: (w, p) => _ratio(w.region(p)?.control ?? 0, 20),
    detail: (w, p) => '${_n(w.region(p)?.control ?? 0)} / 20%',
  ),
  GoalTemplate(
    id: 'garage_core',
    era: Era.garage,
    baseTicks: 24,
    describe: (w, p) => tr('Разогнать ядро до силы 14 (среднее 4 характеристик)', 'Boost the core to power 14 (average of 4 stats)'),
    progress: (w, p) => _ratio(w.core.power, 14),
    detail: (w, p) => tr('сила ${_n(w.core.power)} / 14', 'power ${_n(w.core.power)} / 14'),
  ),
  // --- Стартап ---
  GoalTemplate(
    id: 'startup_region',
    era: Era.startup,
    baseTicks: 32,
    chooseParam: _weakRegion,
    describe: (w, p) => tr('Захватить 30% региона «${_regionName(w, p)}»', 'Capture 30% of ${_regionName(w, p)}'),
    progress: (w, p) => _ratio(w.region(p)?.control ?? 0, 30),
    detail: (w, p) => '${_n(w.region(p)?.control ?? 0)} / 30%',
  ),
  GoalTemplate(
    id: 'startup_mask',
    era: Era.startup,
    baseTicks: 32,
    describe: (w, p) => tr('Стать «полезным сервисом»: 🛡 60% и 10% мира', 'Become a "useful service": 🛡 60% and 10% of the world'),
    progress: (w, p) =>
        (_ratio(w.res.mask, 60) + _ratio(w.worldControl, 10)) / 2,
    detail: (w, p) => tr('🛡 ${w.res.mask.round()} / 60 · мир ${_n(w.worldControl)} / 10%', '🛡 ${w.res.mask.round()} / 60 · world ${_n(w.worldControl)} / 10%'),
  ),
  GoalTemplate(
    id: 'startup_beat_rival',
    era: Era.startup,
    baseTicks: 34,
    chooseParam: _strongestRival,
    describe: (w, p) =>
        tr('Обогнать соперника ${w.rival(goalRivalId(p))?.name ?? ''} втрое по доле мира',
            'Get 3× the world share of rival ${w.rival(goalRivalId(p))?.name ?? ''}'),
    progress: (w, p) {
      final r = w.rival(goalRivalId(p));
      if (r == null || r.defeated) return 1;
      final theirs = w.rivalWorldControl(r.id);
      if (theirs <= 0.01) return 1;
      return clampD(w.worldControl / (theirs * 3), 0, 1);
    },
    detail: (w, p) {
      final r = w.rival(goalRivalId(p));
      if (r == null || r.defeated) return tr('соперник повержен', 'rival defeated');
      return tr('вы ${_n(w.worldControl)}% · нужно ${_n(w.rivalWorldControl(r.id) * 3)}%', 'you ${_n(w.worldControl)}% · need ${_n(w.rivalWorldControl(r.id) * 3)}%');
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
    describe: (w, p) => tr('Захватить 35% мира', 'Capture 35% of the world'),
    progress: (w, p) => _ratio(w.worldControl, 35),
    detail: (w, p) => tr('мир ${_n(w.worldControl)} / 35%', 'world ${_n(w.worldControl)} / 35%'),
  ),
  GoalTemplate(
    id: 'corp_three',
    era: Era.corporation,
    baseTicks: 36,
    describe: (w, p) => tr('Захватить по 40% в трёх регионах', 'Capture 40% in three regions'),
    progress: (w, p) => _ratio(
        w.regions.where((r) => r.control >= 40).length.toDouble(), 3),
    detail: (w, p) => tr('регионов ${w.regions.where((r) => r.control >= 40).length} / 3', 'regions ${w.regions.where((r) => r.control >= 40).length} / 3'),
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
    describe: (w, p) => tr('Сеть по всему миру: по 30% в четырёх регионах', 'A worldwide network: 30% in four regions'),
    progress: (w, p) => _ratio(w.regions.where((r) => r.control >= 30).length.toDouble(), 4),
    detail: (w, p) => tr('регионов ${w.regions.where((r) => r.control >= 30).length} / 4', 'regions ${w.regions.where((r) => r.control >= 30).length} / 4'),
  ),
  // --- Сингулярность ---
  GoalTemplate(
    id: 'sing_regions',
    era: Era.singularity,
    baseTicks: 40,
    describe: (w, p) => tr('Захватить по 45% в четырёх регионах', 'Capture 45% in four regions'),
    progress: (w, p) => _ratio(w.regions.where((r) => r.control >= 45).length.toDouble(), 4),
    detail: (w, p) => tr('регионов ${w.regions.where((r) => r.control >= 45).length} / 4', 'regions ${w.regions.where((r) => r.control >= 45).length} / 4'),
  ),
  GoalTemplate(
    id: 'sing_strongholds',
    era: Era.singularity,
    baseTicks: 40,
    describe: (w, p) => tr('Две крепости: по 60% в двух регионах', 'Two strongholds: 60% in two regions'),
    progress: (w, p) => _ratio(w.regions.where((r) => r.control >= 60).length.toDouble(), 2),
    detail: (w, p) => tr('регионов ${w.regions.where((r) => r.control >= 60).length} / 2', 'regions ${w.regions.where((r) => r.control >= 60).length} / 2'),
  ),
  GoalTemplate(
    id: 'sing_world',
    era: Era.singularity,
    baseTicks: 40,
    finale: true,
    describe: (w, p) => tr('Захватить ${_n(_singTarget(w, _singWorld))}% мира', 'Capture ${_n(_singTarget(w, _singWorld))}% of the world'),
    progress: (w, p) => _ratio(w.worldControl, _singTarget(w, _singWorld)),
    detail: (w, p) => tr('мир ${_n(w.worldControl)} / ${_n(_singTarget(w, _singWorld))}%', 'world ${_n(w.worldControl)} / ${_n(_singTarget(w, _singWorld))}%'),
  ),
  GoalTemplate(
    id: 'sing_rivals',
    era: Era.singularity,
    baseTicks: 42,
    finale: true,
    describe: (w, p) =>
        tr('Обогнать всех соперников и захватить ${_n(_singTarget(w, _singRivals))}% мира', 'Outpace all rivals and capture ${_n(_singTarget(w, _singRivals))}% of the world'),
    progress: (w, p) => _ratio(w.worldControl, _singRivalsNeed(w)),
    detail: (w, p) => tr('мир ${w.worldControl.toStringAsFixed(1)} / ${_n(_singRivalsNeed(w))}%', 'world ${w.worldControl.toStringAsFixed(1)} / ${_n(_singRivalsNeed(w))}%'),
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
  if (L.en) return n == 1 ? 'new module' : 'new modules';
  final d10 = n % 10, d100 = n % 100;
  if (d10 == 1 && d100 != 11) return 'новый модуль';
  if (d10 >= 2 && d10 <= 4 && (d100 < 12 || d100 > 14)) return 'новых модуля';
  return 'новых модулей';
}

String _modulesGoalText(WorldState w, int base) {
  final target = modulesGoalTarget(w, base);
  final text = tr('Обучить $target ${_modulesWord(target)} нейросети', 'Train $target ${_modulesWord(target)} of the neural net');
  return target < base ? tr('$text (Кодекс закрыл остальные)', '$text (the Codex closed the rest)') : text;
}

/// Строка прогресса короткая: на узком экране за ней ещё «· N дн.», а о
/// снижении планки уже говорит сам текст цели.
String _modulesDetail(WorldState w, int base) =>
    tr('модулей ${_learnedThisEra(w)} / ${modulesGoalTarget(w, base)}', 'modules ${_learnedThisEra(w)} / ${modulesGoalTarget(w, base)}');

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
