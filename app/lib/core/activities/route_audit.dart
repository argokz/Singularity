import '../l10n.dart';
import '../models.dart';

const routeAuditEventId = 'campaign_episode_corporation';
const routeAuditData = 6.0;

/// Версия игрока о том, почему рейс исчез. Все версии видны в каждой
/// партии, а верная зависит от причины партии ([AuditCause]): ответ из
/// прошлой партии не подходит, решает только сверка улик.
enum AuditTheory {
  roadworks,
  fallingDemand,
  dayOnly,
  renamedStop,
  cardOnly;

  String get label => switch (this) {
    roadworks => tr('Рейс убрали из-за ремонта', 'The bus was cut because of roadworks'),
    fallingDemand => tr('На рейс больше нет спроса', 'Nobody rides the bus anymore'),
    dayOnly => tr('Прогноз считал только дневные поездки', 'The forecast only counted daytime trips'),
    renamedStop => tr('Поездки записаны под новым названием остановки',
      'Trips were logged under a new stop name',
    ),
    cardOnly => tr('Прогноз видел только оплату картой', 'The forecast only saw card payments'),
  };

  /// Что отвечает журналистка, если причина партии другая.
  String get rebuttal => switch (this) {
    roadworks => tr('По прогнозу улица открыта. Дневной автобус проходит по тому же маршруту.',
      'The forecast says the street is open. The day bus runs the same route.',
    ),
    fallingDemand => tr('Пассажиры всё ещё ждут автобус. Проверьте, какие поездки учитывает прогноз.',
      'Riders are still waiting for the bus. Check which trips the forecast counts.',
    ),
    dayOnly => tr('В журнале учтены поездки за все часы, ночные тоже. Ищите, каких поездок не хватает.',
      'The log counts trips at all hours, night ones too. Look for which trips are missing.',
    ),
    renamedStop => tr('У остановки одна метка, и её название не менялось. Ищите причину в журнале.',
      'The stop has one tag, and its name never changed. Look for the cause in the log.',
    ),
    cardOnly => tr('У ночного рейса в журнале есть оплаты картой. Значит, дело не в способе оплаты.',
      'The night bus has card payments in the log. So the payment method isn\'t the issue.',
    ),
  };
}

/// Настоящая причина исчезновения рейса в этой партии — со своими уликами.
/// Пассажир, карта и журнал вместе указывают ровно на одну версию.
enum AuditCause {
  dayOnly(AuditTheory.dayOnly),
  renamedStop(AuditTheory.renamedStop),
  cardOnly(AuditTheory.cardOnly);

  final AuditTheory theory;
  const AuditCause(this.theory);

  String get witness => switch (this) {
    dayOnly => tr('«Вчера в 22:10 нас было восемь. Сегодня автобус пропал из приложения».',
      '"Last night at 22:10 there were eight of us. Today the bus vanished from the app."',
    ),
    renamedStop => tr('«Каждый вечер сажусь на «Больнице» в 22:10. Вчера нас было восемь, а приложение пишет, что там никто не ездит».',
      '"Every evening I get on at Hospital at 22:10. Last night there were eight of us, but the app says nobody rides from there."',
    ),
    cardOnly => tr('«Вчера в 22:10 нас было восемь. Водитель опять ворчал, что все с мелочью».',
      '"Last night at 22:10 there were eight of us. The driver grumbled again that everyone pays in coins."',
    ),
  };

  String get mapTitle => switch (this) {
    renamedStop => tr('Остановка на карте', 'The stop on the map'),
    _ => tr('Два рейса на карте', 'Two buses on the map'),
  };

  String get map => switch (this) {
    dayOnly => tr('Улица открыта. Дневной рейс по ней остался в прогнозе, ночной исключили из-за нулевого спроса.',
      'The street is open. The day bus on it stayed in the forecast; the night bus was dropped for zero demand.',
    ),
    renamedStop => tr('Улица открыта. У остановки две метки в одной точке: «Больница» и «Медгородок». Ночной рейс привязан к «Больнице».',
      'The street is open. The stop has two tags at one spot: "Hospital" and "Medical Campus". The night bus is linked to "Hospital".',
    ),
    cardOnly => tr('Улица открыта. Ночной автобус идёт той же дорогой, что и дневной, и останавливается там же.',
      'The street is open. The night bus takes the same road as the day bus and stops at the same places.',
    ),
  };

  String get log => switch (this) {
    dayOnly => tr('При пересчёте учитывались поездки до 20:00. С полной выборкой прогноз вернул рейс на 22:10.',
      'The recount only included trips before 20:00. With the full sample, the forecast brought back the 22:10 bus.',
    ),
    renamedStop => tr('Пересчёт за все часы. С метки «Больница» с 1-го числа — ноль поездок. С метки «Медгородок» — 240 поездок, не привязанных ни к одному рейсу.',
      'Recount for all hours. Zero trips from the "Hospital" tag since the 1st. 240 trips from the "Medical Campus" tag, not linked to any bus.',
    ),
    cardOnly => tr('Пересчёт за все часы. Пассажиров считают по оплатам картой: у ночного рейса их ноль с октября, терминал в салоне отключён.',
      'Recount for all hours. Riders are counted by card payments: the night bus has had zero since October, and its card reader is switched off.',
    ),
  };

  String get solved => switch (this) {
    dayOnly => tr('Ночные поездки исключили из расчёта. После повторного прогона рейс вернулся.',
      'Night trips were left out of the calculation. After a rerun, the bus came back.',
    ),
    renamedStop => tr('Поездки с переименованной остановки не попали в рейс. После привязки новой метки рейс вернулся.',
      'Trips from the renamed stop never reached the bus. After linking the new tag, the bus came back.',
    ),
    cardOnly => tr('Пассажиров с наличными прогноз не видел. С отметками водителя рейс вернулся.',
      'The forecast never saw riders paying cash. With the driver\'s tallies, the bus came back.',
    ),
  };

  /// Старые сохранения (до вариантов дела) — исходная причина.
  static AuditCause of(WorldState w) =>
      values.where((c) => c.name == w.auditCause).firstOrNull ?? dayOnly;
}

/// Ошибка версии для этой партии или null, если версия верна.
String? auditError(WorldState w, AuditTheory theory) {
  final cause = AuditCause.of(w);
  return theory == cause.theory ? null : theory.rebuttal;
}

/// Причина для новой партии: первая ещё не разгаданная игроком; все
/// разгаданы — по сиду, но не та, что была в прошлый раз.
AuditCause pickAuditCause(Iterable<String> solved, int seed, {String last = ''}) {
  for (final c in AuditCause.values) {
    if (!solved.contains(c.name)) return c;
  }
  final pool = AuditCause.values.where((c) => c.name != last).toList();
  return pool[seed.abs() % pool.length];
}

enum AuditLead {
  rider('campaign_sofia_lead_rider'),
  test('campaign_sofia_lead_test');

  final String flag;
  const AuditLead(this.flag);

  String get label => switch (this) {
    rider => tr('Начать со слов пассажира', 'Start with the rider\'s words'),
    test => tr('Начать с повторного прогона', 'Start with the rerun'),
  };

  String get reply => switch (this) {
    rider => tr('«Начну с остановки. Почему людям никто не сообщил об отмене?»',
      '"I\'ll start at the stop. Why did nobody tell people about the cancellation?"',
    ),
    test => tr('«Покажу оба прогона. Кто должен проверять прогноз перед публикацией?»',
      '"I\'ll show both runs. Who should check the forecast before it\'s published?"',
    ),
  };

  /// Вопрос журналистки из дела — к нему возвращается «Последняя подпись».
  String get question => switch (this) {
    rider => tr('Почему людям никто не сообщил об отмене?',
      'Why did nobody tell people about the cancellation?',
    ),
    test => tr('Кто должен проверять прогноз перед публикацией?',
      'Who should check the forecast before it\'s published?',
    ),
  };

  /// Шаблон с героями: подставлять через castText(w.cast, hearing).
  String get hearing => switch (this) {
    rider => tr('На слушаниях снова звучит вопрос {journalist.gen}: кто предупреждает людей, когда ИИ меняет маршрут?',
      'At the hearing, the question from {journalist} comes up again: who warns people when AI changes a route?',
    ),
    test => tr('{journalist} просит включить в хартию правило: прогноз проверяют на полных данных до публикации.',
      '{journalist} asks to add a rule to the charter: forecasts are checked on full data before publishing.',
    ),
  };

  static AuditLead? fromFlags(Map<String, int> flags) {
    for (final lead in values) {
      if (flags.containsKey(lead.flag)) return lead;
    }
    return null;
  }
}
