import 'dart:convert';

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

  static const _topics = [
    (
      title: 'Перебои с мощностью',
      speaker: 'Облачный провайдер',
      art: 'scene_datacenter',
      problem: 'Облако отменило вашу бронь: серверы простаивают, а работы полно.',
      safe: 'Перенести расчёты на резерв',
      safeFx: {'money': -4.0, 'compute': 3.0},
      risk: 'Купить мощность по срочной цене',
      riskFx: {'money': -8.0, 'compute': 4.0, 'suspicion': 2.0},
      def: 0,
    ),
    (
      title: 'Спорные данные',
      speaker: 'Редакторы каталога',
      art: 'scene_lab',
      problem: 'В новой партии данных попались карточки, где источники спорят друг с другом.',
      safe: 'Проверить источники выборочно',
      safeFx: {'money': -5.0, 'data': 6.0, 'public_trust_ai': 2.0},
      risk: 'Подключить всю партию сразу',
      riskFx: {'data': 10.0, 'suspicion': 6.0, 'public_trust_ai': -3.0},
      def: 1,
    ),
    (
      title: 'Разговор в прямом эфире',
      speaker: 'Местная студия',
      art: 'scene_press',
      problem: 'Студия зовёт вас рассказать, как работает ИИ. Ведущий обещает лёгкие вопросы, но это не точно.',
      safe: 'Показать проверенные результаты',
      safeFx: {'money': -3.0, 'influence': 6.0, 'public_trust_ai': 3.0},
      risk: 'Показать недоделанную функцию',
      riskFx: {'influence': 10.0, 'hype': 5.0, 'suspicion': 6.0},
      def: 0,
    ),
    (
      title: 'Выбор поставщика',
      speaker: 'Союз поставщиков',
      art: 'scene_market',
      problem:
          'Поставщик даёт скидку, если вы откажетесь от других партнёров. Скидка заманчивая, а условия мелким шрифтом.',
      safe: 'Взять двух независимых поставщиков',
      safeFx: {'money': -6.0, 'compute': 3.0, 'public_trust_ai': 2.0},
      risk: 'Подписать договор только с ним',
      riskFx: {'money': 8.0, 'compute': 3.0, 'suspicion': 5.0},
      def: 1,
    ),
    (
      title: 'Двойные уведомления',
      speaker: 'Служба поддержки',
      art: 'scene_social_media',
      problem:
          'После обновления каждый пользователь получает по два уведомления. Один уже успел поссориться сам с собой.',
      safe: 'Откатить обновление и проверить рассылку',
      safeFx: {'money': -5.0, 'suspicion': -4.0, 'public_trust_ai': 4.0},
      risk: 'Отложить починку на потом',
      riskFx: {'influence': 9.0, 'hype': 3.0, 'suspicion': 7.0},
      def: 0,
    ),
    (
      title: 'Совет просит отчёт',
      speaker: 'Совет по технологиям',
      art: 'scene_government',
      problem: 'У соседнего сервиса нашли глупые рекомендации, и совет просит отчёт у вас. Лучше не стать следующим.',
      safe: 'Прислать отчёт с примерами ошибок',
      safeFx: {'data': -4.0, 'suspicion': -4.0, 'public_trust_ai': 4.0},
      risk: 'Показать только удачные примеры',
      riskFx: {'influence': 8.0, 'suspicion': 8.0, 'morality': -5.0},
      def: 1,
    ),
    (
      title: 'Незнакомый диалект',
      speaker: 'Городская библиотека',
      art: 'scene_school',
      problem: 'Библиотека собрала добровольцев, чтобы ваш ИИ лучше понимал местные словечки.',
      safe: 'Заплатить добровольцам за проверку',
      safeFx: {'money': -7.0, 'data': 9.0, 'public_trust_ai': 3.0},
      risk: 'Выпустить сырую версию и ждать отзывов',
      riskFx: {'influence': 7.0, 'data': 10.0, 'suspicion': 5.0},
      def: 0,
    ),
    (
      title: 'Общественный пилот',
      speaker: 'Комиссия пилотных проектов',
      art: 'scene_office',
      problem: 'Организаторы готовы доверить ИИ пробный проект в городской службе.',
      safe: 'Запустить короткий тест с сотрудниками',
      safeFx: {'money': -5.0, 'influence': 7.0, 'morality': 4.0},
      risk: 'Пообещать запуск во всех отделениях',
      riskFx: {'money': 10.0, 'influence': 8.0, 'suspicion': 7.0},
      def: 1,
    ),
  ];

  static const _conditions = [
    (
      text: 'Итоги обещали выложить на всеобщее обозрение.',
      deadline: DeadlineClass.normal,
    ),
    (
      text: 'Ответ нужен прямо сейчас: заседание уже началось.',
      deadline: DeadlineClass.critical,
    ),
    (
      text: 'Скоро городская ярмарка, и внимания будет больше обычного.',
      deadline: DeadlineClass.urgent,
    ),
    (
      text: 'В смете запас на один день, не больше.',
      deadline: DeadlineClass.normal,
    ),
    (
      text: 'Организаторы оставили запасной план на случай сбоя.',
      deadline: DeadlineClass.normal,
    ),
    (
      text: 'К обсуждению подключились независимые эксперты.',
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
              ? 'Эксперты попросили объяснить спорное решение.'
              : '',
          delayedEffects: picked.condition == 5 ? {'suspicion': 5} : const {},
        ),
      ],
    );
    return eventToGameUnits(e, w.era);
  }
}
