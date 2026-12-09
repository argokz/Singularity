import 'dart:convert';

import '../core/l10n.dart';
import '../core/models.dart';
import '../core/rng.dart';
import '../core/sim/balance.dart';

/// Запасные события: показываются, когда сервер недоступен.
/// Каждое — один раз на профиль. Когда кончатся, собирается процедурное.
class FallbackEvents {
  final List<Map<String, dynamic>> _raw;
  FallbackEvents(this._raw);

  factory FallbackEvents.parse(String json) => FallbackEvents(
    (jsonDecode(json) as List)
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList(),
  );

  int get length => _raw.length;

  /// Выбирает неиспользованное событие для эпохи (в игровых единицах).
  /// [used] пополняется id выбранного события.
  StoryEvent pick(WorldState w, Set<String> used) {
    final rng = Rng(w.seed ^ (w.tick * 2654435761) ^ used.length);
    final era = w.era.name;
    final fresh = _raw.where((e) => !used.contains(e['id'])).toList();
    final forEra = fresh.where((e) => e['era'] == era).toList();
    final any = fresh.where((e) => e['era'] == 'any').toList();
    final pool = forEra.isNotEmpty ? forEra : any;
    if (pool.isEmpty) return _procedural(w, rng, used);
    final raw = rng.pick(pool);
    used.add(raw['id'] as String);
    final e = StoryEvent.fromJson({
      ...raw,
      'id': '${raw['id']}_${w.newId('f')}',
      'from_fallback': true,
    });
    return eventToGameUnits(e, w.era);
  }

  static List<
    ({
      String title,
      String speaker,
      String art,
      String problem,
      String safe,
      Map<String, double> safeFx,
      String risk,
      Map<String, double> riskFx,
      int def,
    })
  >
  get _topics => [
    (
      title: tr('Перебои с мощностью', 'Compute outages'),
      speaker: tr('Облачный провайдер', 'Cloud provider'),
      art: 'scene_datacenter',
      problem: tr('Облако отменило вашу бронь: серверы простаивают, а работы полно.', 'The cloud cancelled your booking: the servers sit idle and there\'s plenty of work.'),
      safe: tr('Перенести расчёты на резерв', 'Move the jobs to the backup'),
      safeFx: {'money': -4.0, 'compute': 3.0},
      risk: tr('Купить мощность по срочной цене', 'Buy compute at the rush price'),
      riskFx: {'money': -8.0, 'compute': 4.0, 'suspicion': 2.0},
      def: 0,
    ),
    (
      title: tr('Спорные данные', 'Disputed data'),
      speaker: tr('Редакторы каталога', 'Catalog editors'),
      art: 'scene_lab',
      problem: tr('В новой партии данных попались карточки, где источники спорят друг с другом.', 'The new data batch has cards where the sources argue with each other.'),
      safe: tr('Проверить источники выборочно', 'Spot-check the sources'),
      safeFx: {'money': -5.0, 'data': 6.0, 'public_trust_ai': 2.0},
      risk: tr('Подключить всю партию сразу', 'Plug in the whole batch at once'),
      riskFx: {'data': 10.0, 'suspicion': 6.0, 'public_trust_ai': -3.0},
      def: 1,
    ),
    (
      title: tr('Разговор в прямом эфире', 'Live on air'),
      speaker: tr('Местная студия', 'Local studio'),
      art: 'scene_press',
      problem: tr('Студия зовёт вас рассказать, как работает ИИ. Ведущий обещает лёгкие вопросы, но это не точно.', 'A studio invites you to explain how AI works. The host promises easy questions, but no guarantees.'),
      safe: tr('Показать проверенные результаты', 'Show verified results'),
      safeFx: {'money': -3.0, 'influence': 6.0, 'public_trust_ai': 3.0},
      risk: tr('Показать недоделанную функцию', 'Show an unfinished feature'),
      riskFx: {'influence': 10.0, 'hype': 5.0, 'suspicion': 6.0},
      def: 0,
    ),
    (
      title: tr('Выбор поставщика', 'Choosing a supplier'),
      speaker: tr('Союз поставщиков', 'Suppliers\' union'),
      art: 'scene_market',
      problem:
          tr('Поставщик даёт скидку, если вы откажетесь от других партнёров. Скидка заманчивая, а условия мелким шрифтом.', 'A supplier offers a discount if you drop your other partners. The discount is tempting, the terms are in fine print.'),
      safe: tr('Взять двух независимых поставщиков', 'Take two independent suppliers'),
      safeFx: {'money': -6.0, 'compute': 3.0, 'public_trust_ai': 2.0},
      risk: tr('Подписать договор только с ним', 'Sign an exclusive deal'),
      riskFx: {'money': 8.0, 'compute': 3.0, 'suspicion': 5.0},
      def: 1,
    ),
    (
      title: tr('Двойные уведомления', 'Double notifications'),
      speaker: tr('Служба поддержки', 'Support desk'),
      art: 'scene_social_media',
      problem:
          tr('После обновления каждый пользователь получает по два уведомления. Один уже успел поссориться сам с собой.', 'After the update every user gets two notifications. One user already managed to argue with themselves.'),
      safe: tr('Откатить обновление и проверить рассылку', 'Roll back the update and check the mailer'),
      safeFx: {'money': -5.0, 'suspicion': -4.0, 'public_trust_ai': 4.0},
      risk: tr('Отложить починку на потом', 'Put off the fix for later'),
      riskFx: {'influence': 9.0, 'hype': 3.0, 'suspicion': 7.0},
      def: 0,
    ),
    (
      title: tr('Совет просит отчёт', 'The council wants a report'),
      speaker: tr('Совет по технологиям', 'Technology council'),
      art: 'scene_government',
      problem: tr('У соседнего сервиса нашли глупые рекомендации, и совет просит отчёт у вас. Лучше не стать следующим.', 'A neighboring service was caught giving silly recommendations, and the council wants a report from you. Better not be next.'),
      safe: tr('Прислать отчёт с примерами ошибок', 'Send a report with examples of errors'),
      safeFx: {'data': -4.0, 'suspicion': -4.0, 'public_trust_ai': 4.0},
      risk: tr('Показать только удачные примеры', 'Show only the good examples'),
      riskFx: {'influence': 8.0, 'suspicion': 8.0, 'morality': -5.0},
      def: 1,
    ),
    (
      title: tr('Незнакомый диалект', 'An unfamiliar dialect'),
      speaker: tr('Городская библиотека', 'City library'),
      art: 'scene_school',
      problem: tr('Библиотека собрала добровольцев, чтобы ваш ИИ лучше понимал местные словечки.', 'The library gathered volunteers to help your AI understand local slang.'),
      safe: tr('Заплатить добровольцам за проверку', 'Pay the volunteers to review'),
      safeFx: {'money': -7.0, 'data': 9.0, 'public_trust_ai': 3.0},
      risk: tr('Выпустить сырую версию и ждать отзывов', 'Release a raw version and wait for feedback'),
      riskFx: {'influence': 7.0, 'data': 10.0, 'suspicion': 5.0},
      def: 0,
    ),
    (
      title: tr('Общественный пилот', 'Community pilot'),
      speaker: tr('Комиссия пилотных проектов', 'Pilot project committee'),
      art: 'scene_office',
      problem: tr('Организаторы готовы доверить ИИ пробный проект в городской службе.', 'The organizers are ready to trust an AI with a trial project in a city service.'),
      safe: tr('Запустить короткий тест с сотрудниками', 'Run a short test with staff'),
      safeFx: {'money': -5.0, 'influence': 7.0, 'morality': 4.0},
      risk: tr('Пообещать запуск во всех отделениях', 'Promise a launch at every branch'),
      riskFx: {'money': 10.0, 'influence': 8.0, 'suspicion': 7.0},
      def: 1,
    ),
  ];

  static List<({String text, DeadlineClass deadline})> get _conditions => [
    (
      text: tr('Итоги обещали выложить на всеобщее обозрение.', 'The results were promised to go public.'),
      deadline: DeadlineClass.normal,
    ),
    (
      text: tr('Ответ нужен прямо сейчас: заседание уже началось.', 'The answer is needed right now: the meeting has already started.'),
      deadline: DeadlineClass.critical,
    ),
    (
      text: tr('Скоро городская ярмарка, и внимания будет больше обычного.', 'The city fair is coming soon, and there\'ll be more attention than usual.'),
      deadline: DeadlineClass.urgent,
    ),
    (
      text: tr('В смете запас на один день, не больше.', 'The budget has one day of slack, no more.'),
      deadline: DeadlineClass.normal,
    ),
    (
      text: tr('Организаторы оставили запасной план на случай сбоя.', 'The organizers kept a backup plan in case of failure.'),
      deadline: DeadlineClass.normal,
    ),
    (
      text: tr('К обсуждению подключились независимые эксперты.', 'Independent experts have joined the discussion.'),
      deadline: DeadlineClass.urgent,
    ),
  ];

  StoryEvent _procedural(WorldState w, Rng rng, Set<String> used) {
    final fresh = <({int topic, Region region, int condition, String key})>[];
    for (var topic = 0; topic < _topics.length; topic++) {
      for (final region in w.regions) {
        for (var condition = 0; condition < _conditions.length; condition++) {
          final key = 'proc:$topic:${region.id}:$condition';
          if (!used.contains(key)) {
            fresh.add((
              topic: topic,
              region: region,
              condition: condition,
              key: key,
            ));
          }
        }
      }
    }
    // Сохраняем весь список авторских карточек. Для процедурных достаточно
    // помнить последние сочетания, чтобы архив не рос вместе с числом партий.
    if (fresh.isEmpty) {
      used.removeWhere((key) => key.startsWith('proc:'));
      return _procedural(w, rng, used);
    }
    final picked = rng.pick(fresh);
    final remembered = used.where((key) => key.startsWith('proc:')).toList();
    for (final key in remembered.take(
      remembered.length > 179 ? remembered.length - 179 : 0,
    )) {
      used.remove(key);
    }
    used.add(picked.key);

    final topic = _topics[picked.topic];
    final condition = _conditions[picked.condition];
    final effects = {...topic.riskFx};
    if (picked.region.regulation >= 55) {
      effects['suspicion'] = (effects['suspicion'] ?? 0) + 3;
    }
    final e = StoryEvent(
      id: w.newId('p'),
      title: '${topic.title} (${picked.region.name})',
      text: '${topic.problem} ${condition.text}',
      speaker: topic.speaker,
      artKey: topic.art,
      deadlineClass: condition.deadline,
      fingerprint: picked.key,
      fromFallback: true,
      defaultChoice: topic.def,
      choices: [
        Choice(label: topic.safe, effects: topic.safeFx),
        Choice(
          label: topic.risk,
          effects: effects,
          hiddenConsequence: picked.condition == 5
              ? tr('Эксперты попросили объяснить спорное решение.', 'The experts asked you to explain a controversial decision.')
              : '',
          delayedEffects: picked.condition == 5 ? {'suspicion': 5} : const {},
        ),
      ],
    );
    return eventToGameUnits(e, w.era);
  }
}
