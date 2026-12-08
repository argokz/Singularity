const routeAuditEventId = 'campaign_episode_corporation';
const routeAuditData = 6.0;

enum AuditTheory {
  roadworks(
    'Рейс убрали из-за ремонта',
    'По прогнозу улица открыта. Дневной автобус проходит по тому же маршруту.',
  ),
  fallingDemand(
    'На рейс больше нет спроса',
    'Пассажиры всё ещё ждут автобус. Проверьте, какие поездки учитывает прогноз.',
  ),
  dayOnly('Прогноз считал только дневные поездки', null);

  final String label;
  final String? error;
  const AuditTheory(this.label, this.error);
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
    '{journalist} просит включить в хартию правило проверки на данных ночной смены.',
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
