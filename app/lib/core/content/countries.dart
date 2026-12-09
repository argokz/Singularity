/// Страна, за которую начинают партию: родной регион, города старта и
/// местные имена троих героев кампании (проводница, инвестор, журналистка).
///
/// Роли и их род постоянны во всех странах (проводница и журналистка —
/// женщины, инвестор — мужчина), поэтому глаголы в текстах не меняются.
/// Меняются только имена — в нужном падеже.
library;

import '../l10n.dart';
import '../models.dart';

/// Имя во всех шести падежах: им., род., дат., вин., твор., предл.
class NameForms {
  final List<String> _forms;

  /// Английское имя (без падежей); пустое — как по-русски.
  final String en;

  /// Формы через «|». Одна форма — имя не склоняется.
  NameForms(String spec, [this.en = '']) : _forms = _expand(spec);

  static List<String> _expand(String spec) {
    final parts = spec.split('|');
    if (parts.length == 1) return List.filled(6, parts.single);
    assert(parts.length == 6, 'нужно 6 падежей: $spec');
    return parts;
  }

  String _at(int i) => L.en && en.isNotEmpty ? en : _forms[i];

  String get nom => _at(0);
  String get gen => _at(1);
  String get dat => _at(2);
  String get acc => _at(3);
  String get ins => _at(4);
  String get pre => _at(5);

  /// Именительный падеж на обоих языках — чтобы узнать говорящего.
  List<String> get names => [_forms[0], if (en.isNotEmpty) en];

  List<String> get all => List.unmodifiable(_forms);
}

/// Герой кампании: короткое имя и полное (имя + фамилия) в падежах.
class CastMember {
  /// Роль: 'guide', 'investor', 'journalist' (по ней ищется портрет).
  final String role;
  final NameForms name;
  final NameForms full;
  CastMember(this.role, String name, String full, {String en = '', String enFull = ''})
    : name = NameForms(name, en),
      full = NameForms(full, enFull);

  // короткие обращения: ${c.guide} == именительный падеж имени
  @override
  String toString() => name.nom;
}

class Cast {
  final CastMember guide;
  final CastMember investor;
  final CastMember journalist;
  const Cast(this.guide, this.investor, this.journalist);

  List<CastMember> get all => [guide, investor, journalist];
}

class Country {
  final String id;
  final String ruTitle;
  final String enTitle;
  final String flag;
  final String regionId;
  final List<String> ruCities;
  final List<String> enCities;
  final Cast cast;
  const Country(
    this.id,
    this.ruTitle,
    this.flag,
    this.regionId,
    this.ruCities,
    this.cast, {
    this.enTitle = '',
    this.enCities = const [],
  });

  String get title => L.en && enTitle.isNotEmpty ? enTitle : ruTitle;
  List<String> get cities => L.en && enCities.isNotEmpty ? enCities : ruCities;

  /// Папка портретов героев этой страны (иначе — общие портреты).
  String portrait(String role) => 'assets/art/characters/$id/$role.webp';
}

/// Страна по умолчанию — исходные герои (Ирина, Марк, София).
const defaultCountryId = 'ru';

final countries = <Country>[
  Country(
    'kz',
    'Казахстан',
    '🇰🇿',
    'eurasia',
    const ['Алматы', 'Астана', 'Шымкент'],
    Cast(
      CastMember(
        'guide',
        'Динара|Динары|Динаре|Динару|Динарой|Динаре',
        'Динара Сейтказиева|Динары Сейтказиевой|Динаре Сейтказиевой|Динару Сейтказиеву|Динарой Сейтказиевой|Динаре Сейтказиевой',
        en: 'Dinara',
        enFull: 'Dinara Seitkazieva',
      ),
      CastMember(
        'investor',
        'Ерлан|Ерлана|Ерлану|Ерлана|Ерланом|Ерлане',
        'Ерлан Жумабаев|Ерлана Жумабаева|Ерлану Жумабаеву|Ерлана Жумабаева|Ерланом Жумабаевым|Ерлане Жумабаеве',
        en: 'Yerlan',
        enFull: 'Yerlan Zhumabayev',
      ),
      CastMember(
        'journalist',
        'Камила|Камилы|Камиле|Камилу|Камилой|Камиле',
        'Камила Абенова|Камилы Абеновой|Камиле Абеновой|Камилу Абенову|Камилой Абеновой|Камиле Абеновой',
        en: 'Kamila',
        enFull: 'Kamila Abenova',
      ),
    ),
    enTitle: 'Kazakhstan',
    enCities: const ['Almaty', 'Astana', 'Shymkent'],
  ),
  Country(
    'ru',
    'Россия',
    '🇷🇺',
    'eurasia',
    const ['Новосибирск', 'Казань', 'Екатеринбург'],
    Cast(
      CastMember(
        'guide',
        'Ирина|Ирины|Ирине|Ирину|Ириной|Ирине',
        'Ирина Ланская|Ирины Ланской|Ирине Ланской|Ирину Ланскую|Ириной Ланской|Ирине Ланской',
        en: 'Irina',
        enFull: 'Irina Lanskaya',
      ),
      CastMember(
        'investor',
        'Марк|Марка|Марку|Марка|Марком|Марке',
        'Марк Седов|Марка Седова|Марку Седову|Марка Седова|Марком Седовым|Марке Седове',
        en: 'Mark',
        enFull: 'Mark Sedov',
      ),
      CastMember(
        'journalist',
        'София|Софии|Софии|Софию|Софией|Софии',
        'София Рябина|Софии Рябиной|Софии Рябиной|Софию Рябину|Софией Рябиной|Софии Рябиной',
        en: 'Sofia',
        enFull: 'Sofia Ryabina',
      ),
    ),
    enTitle: 'Russia',
    enCities: const ['Novosibirsk', 'Kazan', 'Yekaterinburg'],
  ),
  Country(
    'uz',
    'Узбекистан',
    '🇺🇿',
    'eurasia',
    const ['Ташкент', 'Самарканд', 'Бухара'],
    Cast(
      CastMember(
        'guide',
        'Мадина|Мадины|Мадине|Мадину|Мадиной|Мадине',
        'Мадина Юсупова|Мадины Юсуповой|Мадине Юсуповой|Мадину Юсупову|Мадиной Юсуповой|Мадине Юсуповой',
        en: 'Madina',
        enFull: 'Madina Yusupova',
      ),
      CastMember(
        'investor',
        'Бахтиёр|Бахтиёра|Бахтиёру|Бахтиёра|Бахтиёром|Бахтиёре',
        'Бахтиёр Рахимов|Бахтиёра Рахимова|Бахтиёру Рахимову|Бахтиёра Рахимова|Бахтиёром Рахимовым|Бахтиёре Рахимове',
        en: 'Bakhtiyor',
        enFull: 'Bakhtiyor Rakhimov',
      ),
      CastMember(
        'journalist',
        'Лола|Лолы|Лоле|Лолу|Лолой|Лоле',
        'Лола Каримова|Лолы Каримовой|Лоле Каримовой|Лолу Каримову|Лолой Каримовой|Лоле Каримовой',
        en: 'Lola',
        enFull: 'Lola Karimova',
      ),
    ),
    enTitle: 'Uzbekistan',
    enCities: const ['Tashkent', 'Samarkand', 'Bukhara'],
  ),
  Country(
    'us',
    'США',
    '🇺🇸',
    'na',
    const ['Сан-Франциско', 'Остин', 'Сиэтл'],
    Cast(
      CastMember(
        'guide',
        'Линда|Линды|Линде|Линду|Линдой|Линде',
        'Линда Харрис|Линды Харрис|Линде Харрис|Линду Харрис|Линдой Харрис|Линде Харрис',
        en: 'Linda',
        enFull: 'Linda Harris',
      ),
      CastMember(
        'investor',
        'Джейк|Джейка|Джейку|Джейка|Джейком|Джейке',
        'Джейк Миллер|Джейка Миллера|Джейку Миллеру|Джейка Миллера|Джейком Миллером|Джейке Миллере',
        en: 'Jake',
        enFull: 'Jake Miller',
      ),
      CastMember(
        'journalist',
        'Эмили',
        'Эмили Картер',
        en: 'Emily',
        enFull: 'Emily Carter',
      ),
    ),
    enTitle: 'USA',
    enCities: const ['San Francisco', 'Austin', 'Seattle'],
  ),
  Country(
    'br',
    'Бразилия',
    '🇧🇷',
    'latam',
    const ['Сан-Паулу', 'Рио-де-Жанейро', 'Белу-Оризонти'],
    Cast(
      CastMember(
        'guide',
        'Ана|Аны|Ане|Ану|Аной|Ане',
        'Ана Силва|Аны Силвы|Ане Силве|Ану Силву|Аной Силвой|Ане Силве',
        en: 'Ana',
        enFull: 'Ana Silva',
      ),
      CastMember(
        'investor',
        'Рафаэл|Рафаэла|Рафаэлу|Рафаэла|Рафаэлом|Рафаэле',
        'Рафаэл Коста|Рафаэла Косты|Рафаэлу Косте|Рафаэла Косту|Рафаэлом Костой|Рафаэле Косте',
        en: 'Rafael',
        enFull: 'Rafael Costa',
      ),
      CastMember(
        'journalist',
        'Жулия|Жулии|Жулии|Жулию|Жулией|Жулии',
        'Жулия Сантус|Жулии Сантус|Жулии Сантус|Жулию Сантус|Жулией Сантус|Жулии Сантус',
        en: 'Júlia',
        enFull: 'Júlia Santos',
      ),
    ),
    enTitle: 'Brazil',
    enCities: const ['São Paulo', 'Rio de Janeiro', 'Belo Horizonte'],
  ),
  Country(
    'de',
    'Германия',
    '🇩🇪',
    'eu',
    const ['Берлин', 'Мюнхен', 'Гамбург'],
    Cast(
      CastMember(
        'guide',
        'Хельга|Хельги|Хельге|Хельгу|Хельгой|Хельге',
        'Хельга Беккер|Хельги Беккер|Хельге Беккер|Хельгу Беккер|Хельгой Беккер|Хельге Беккер',
        en: 'Helga',
        enFull: 'Helga Becker',
      ),
      CastMember(
        'investor',
        'Йонас|Йонаса|Йонасу|Йонаса|Йонасом|Йонасе',
        'Йонас Вебер|Йонаса Вебера|Йонасу Веберу|Йонаса Вебера|Йонасом Вебером|Йонасе Вебере',
        en: 'Jonas',
        enFull: 'Jonas Weber',
      ),
      CastMember(
        'journalist',
        'Лена|Лены|Лене|Лену|Леной|Лене',
        'Лена Фишер|Лены Фишер|Лене Фишер|Лену Фишер|Леной Фишер|Лене Фишер',
        en: 'Lena',
        enFull: 'Lena Fischer',
      ),
    ),
    enTitle: 'Germany',
    enCities: const ['Berlin', 'Munich', 'Hamburg'],
  ),
  Country(
    'jp',
    'Япония',
    '🇯🇵',
    'asia',
    const ['Токио', 'Осака', 'Фукуока'],
    Cast(
      CastMember(
        'guide',
        'Юко',
        'Юко Сато',
        en: 'Yuko',
        enFull: 'Yuko Sato',
      ),
      CastMember(
        'investor',
        'Хироси',
        'Хироси Мори',
        en: 'Hiroshi',
        enFull: 'Hiroshi Mori',
      ),
      CastMember(
        'journalist',
        'Мики',
        'Мики Ямамото',
        en: 'Miki',
        enFull: 'Miki Yamamoto',
      ),
    ),
    enTitle: 'Japan',
    enCities: const ['Tokyo', 'Osaka', 'Fukuoka'],
  ),
  Country(
    'kr',
    'Южная Корея',
    '🇰🇷',
    'asia',
    const ['Сеул', 'Пусан', 'Тэджон'],
    Cast(
      CastMember(
        'guide',
        'Мин Ён',
        'Пак Мин Ён',
        en: 'Min-young',
        enFull: 'Park Min-young',
      ),
      CastMember(
        'investor',
        'Джун Хо',
        'Ли Джун Хо',
        en: 'Jun-ho',
        enFull: 'Lee Jun-ho',
      ),
      CastMember(
        'journalist',
        'Со Хи',
        'Ким Со Хи',
        en: 'So-hee',
        enFull: 'Kim So-hee',
      ),
    ),
    enTitle: 'South Korea',
    enCities: const ['Seoul', 'Busan', 'Daejeon'],
  ),
  Country(
    'in',
    'Индия',
    '🇮🇳',
    'south',
    const ['Бангалор', 'Мумбаи', 'Пуна'],
    Cast(
      CastMember(
        'guide',
        'Прия|Прии|Прии|Прию|Прией|Прии',
        'Прия Наир|Прии Наир|Прии Наир|Прию Наир|Прией Наир|Прии Наир',
        en: 'Priya',
        enFull: 'Priya Nair',
      ),
      CastMember(
        'investor',
        'Арджун|Арджуна|Арджуну|Арджуна|Арджуном|Арджуне',
        'Арджун Мехта|Арджуна Мехты|Арджуну Мехте|Арджуна Мехту|Арджуном Мехтой|Арджуне Мехте',
        en: 'Arjun',
        enFull: 'Arjun Mehta',
      ),
      CastMember(
        'journalist',
        'Ананья|Ананьи|Ананье|Ананью|Ананьей|Ананье',
        'Ананья Рао|Ананьи Рао|Ананье Рао|Ананью Рао|Ананьей Рао|Ананье Рао',
        en: 'Ananya',
        enFull: 'Ananya Rao',
      ),
    ),
    enTitle: 'India',
    enCities: const ['Bangalore', 'Mumbai', 'Pune'],
  ),
  Country(
    'ng',
    'Нигерия',
    '🇳🇬',
    'africa',
    const ['Лагос', 'Абуджа', 'Ибадан'],
    Cast(
      CastMember(
        'guide',
        'Нгози',
        'Нгози Адеойе',
        en: 'Ngozi',
        enFull: 'Ngozi Adeoye',
      ),
      CastMember(
        'investor',
        'Чиди',
        'Чиди Окафор|Чиди Окафора|Чиди Окафору|Чиди Окафора|Чиди Окафором|Чиди Окафоре',
        en: 'Chidi',
        enFull: 'Chidi Okafor',
      ),
      CastMember(
        'journalist',
        'Аиша|Аиши|Аише|Аишу|Аишей|Аише',
        'Аиша Бело|Аиши Бело|Аише Бело|Аишу Бело|Аишей Бело|Аише Бело',
        en: 'Aisha',
        enFull: 'Aisha Bello',
      ),
    ),
    enTitle: 'Nigeria',
    enCities: const ['Lagos', 'Abuja', 'Ibadan'],
  ),
  Country(
    'ae',
    'ОАЭ',
    '🇦🇪',
    'mideast',
    const ['Дубай', 'Абу-Даби', 'Шарджа'],
    Cast(
      CastMember(
        'guide',
        'Фатима|Фатимы|Фатиме|Фатиму|Фатимой|Фатиме',
        'Фатима аль-Мансури|Фатимы аль-Мансури|Фатиме аль-Мансури|Фатиму аль-Мансури|Фатимой аль-Мансури|Фатиме аль-Мансури',
        en: 'Fatima',
        enFull: 'Fatima Al Mansoori',
      ),
      CastMember(
        'investor',
        'Халид|Халида|Халиду|Халида|Халидом|Халиде',
        'Халид аль-Найми|Халида аль-Найми|Халиду аль-Найми|Халида аль-Найми|Халидом аль-Найми|Халиде аль-Найми',
        en: 'Khalid',
        enFull: 'Khalid Al Naimi',
      ),
      CastMember(
        'journalist',
        'Мариам',
        'Мариам Хаддад',
        en: 'Mariam',
        enFull: 'Mariam Haddad',
      ),
    ),
    enTitle: 'UAE',
    enCities: const ['Dubai', 'Abu Dhabi', 'Sharjah'],
  ),
  Country(
    'ke',
    'Кения',
    '🇰🇪',
    'africa',
    const ['Найроби', 'Момбаса', 'Кисуму'],
    Cast(
      CastMember(
        'guide',
        'Вамбуи',
        'Вамбуи Мванги',
        en: 'Wambui',
        enFull: 'Wambui Mwangi',
      ),
      CastMember(
        'investor',
        'Отиено',
        'Отиено Камау',
        en: 'Otieno',
        enFull: 'Otieno Kamau',
      ),
      CastMember(
        'journalist',
        'Акинйи',
        'Акинйи Очиенг',
        en: 'Akinyi',
        enFull: 'Akinyi Ochieng',
      ),
    ),
    enTitle: 'Kenya',
    enCities: const ['Nairobi', 'Mombasa', 'Kisumu'],
  ),
];

Country countryById(String id) => countries.firstWhere(
  (c) => c.id == id,
  orElse: () => countries.firstWhere((c) => c.id == defaultCountryId),
);

/// Страны родного региона (для случайного старта, «Мира дня»).
List<Country> countriesIn(String regionId) => [
  for (final c in countries)
    if (c.regionId == regionId) c,
];

/// Герои кампании этой партии: `${w.cast.guide}` — имя проводницы и т. д.
extension CastOfWorld on WorldState {
  Country get homeCountry => countryById(country);
  Cast get cast => homeCountry.cast;
}

/// Роль героя по имени говорящего (полному или короткому) — для портрета
/// и цвета реплики. null — не герой кампании.
CastMember? castMemberBySpeaker(Cast cast, String speaker) {
  final s = speaker.trim();
  for (final m in cast.all) {
    if (m.full.names.contains(s) || m.name.names.contains(s)) return m;
  }
  // старые сохранения: в событиях остались исходные имена
  for (final m in countryById(defaultCountryId).cast.all) {
    if (m.full.names.contains(s) || m.name.names.contains(s)) {
      return cast.all.firstWhere((c) => c.role == m.role);
    }
  }
  return null;
}

final _castToken = RegExp(
  r'\{(guide|investor|journalist)(\.full)?(?:\.(nom|gen|dat|acc|ins|pre))?\}',
);

/// Подставить героев в текст-шаблон: `{guide}`, `{investor.dat}`,
/// `{journalist.full.acc}` (для текстов-констант).
String castText(Cast cast, String template) =>
    template.replaceAllMapped(_castToken, (m) {
      final member = switch (m[1]) {
        'guide' => cast.guide,
        'investor' => cast.investor,
        _ => cast.journalist,
      };
      final forms = m[2] == null ? member.name : member.full;
      return switch (m[3]) {
        'gen' => forms.gen,
        'dat' => forms.dat,
        'acc' => forms.acc,
        'ins' => forms.ins,
        'pre' => forms.pre,
        _ => forms.nom,
      };
    });
