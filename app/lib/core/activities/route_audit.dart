import '../models.dart';

const routeAuditEventId = 'campaign_episode_corporation';
const routeAuditData = 6.0;

/// Версия игрока о том, почему рейс исчез. Все версии видны в каждой
/// партии, а верная зависит от причины партии ([AuditCause]): ответ из
/// прошлой партии не подходит, решает только сверка улик.
enum AuditTheory {
  roadworks(
    'Рейс убрали из-за ремонта',
    'По прогнозу улица открыта. Дневной автобус проходит по тому же маршруту.',
  ),
  fallingDemand(
    'На рейс больше нет спроса',
    'Пассажиры всё ещё ждут автобус. Проверьте, какие поездки учитывает прогноз.',
  ),
  dayOnly(
    'Прогноз считал только дневные поездки',
    'В журнале учтены поездки за все часы, ночные тоже. Ищите, каких поездок не хватает.',
  ),
  renamedStop(
    'Поездки записаны под новым названием остановки',
    'У остановки одна метка, и её название не менялось. Ищите причину в журнале.',
  ),
  cardOnly(
    'Прогноз видел только оплату картой',
    'У ночного рейса в журнале есть оплаты картой. Значит, дело не в способе оплаты.',
  );

  final String label;

  /// Что отвечает журналистка, если причина партии другая.
  final String rebuttal;
  const AuditTheory(this.label, this.rebuttal);
}

/// Настоящая причина исчезновения рейса в этой партии — со своими уликами.
/// Пассажир, карта и журнал вместе указывают ровно на одну версию.
enum AuditCause {
  dayOnly(
    AuditTheory.dayOnly,
    '«Вчера в 22:10 нас было восемь. Сегодня автобус пропал из приложения».',
    'Два рейса на карте',
    'Улица открыта. Дневной рейс по ней остался в прогнозе, ночной исключили из-за нулевого спроса.',
    'При пересчёте учитывались поездки до 20:00. С полной выборкой прогноз вернул рейс на 22:10.',
    'Ночные поездки исключили из расчёта. После повторного прогона рейс вернулся.',
  ),
  renamedStop(
    AuditTheory.renamedStop,
    '«Каждый вечер сажусь на «Больнице» в 22:10. Вчера нас было восемь, а приложение пишет, что там никто не ездит».',
    'Остановка на карте',
    'Улица открыта. У остановки две метки в одной точке: «Больница» и «Медгородок». Ночной рейс привязан к «Больнице».',
    'Пересчёт за все часы. С метки «Больница» с 1-го числа — ноль поездок. С метки «Медгородок» — 240 поездок, не привязанных ни к одному рейсу.',
    'Поездки с переименованной остановки не попали в рейс. После привязки новой метки рейс вернулся.',
  ),
  cardOnly(
    AuditTheory.cardOnly,
    '«Вчера в 22:10 нас было восемь. Водитель опять ворчал, что все с мелочью».',
    'Два рейса на карте',
    'Улица открыта. Ночной автобус идёт той же дорогой, что и дневной, и останавливается там же.',
    'Пересчёт за все часы. Пассажиров считают по оплатам картой: у ночного рейса их ноль с октября, терминал в салоне отключён.',
    'Пассажиров с наличными прогноз не видел. С отметками водителя рейс вернулся.',
  );

  final AuditTheory theory;
  final String witness;
  final String mapTitle;
  final String map;
  final String log;
  final String solved;
  const AuditCause(this.theory, this.witness, this.mapTitle, this.map, this.log, this.solved);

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
  rider(
    'campaign_sofia_lead_rider',
    'Начать со слов пассажира',
    '«Начну с остановки. Почему людям никто не сообщил об отмене?»',
    'Почему людям никто не сообщил об отмене?',
    'На слушаниях снова звучит вопрос {journalist.gen}: кто предупреждает людей, когда ИИ меняет маршрут?',
  ),
  test(
    'campaign_sofia_lead_test',
    'Начать с повторного прогона',
    '«Покажу оба прогона. Кто должен проверять прогноз перед публикацией?»',
    'Кто должен проверять прогноз перед публикацией?',
    '{journalist} просит включить в хартию правило: прогноз проверяют на полных данных до публикации.',
  );

  final String flag;
  final String label;
  final String reply;

  /// Вопрос журналистки из дела — к нему возвращается «Последняя подпись».
  final String question;
  /// Шаблон с героями: подставлять через castText(w.cast, hearing).
  final String hearing;
  const AuditLead(this.flag, this.label, this.reply, this.question, this.hearing);

  static AuditLead? fromFlags(Map<String, int> flags) {
    for (final lead in values) {
      if (flags.containsKey(lead.flag)) return lead;
    }
    return null;
  }
}
