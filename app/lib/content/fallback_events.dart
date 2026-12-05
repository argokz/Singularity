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
      problem: 'Провайдер отменил забронированные часы вычислений.',
      safe: 'Перенести расчёты на резерв',
      safeFx: {'money': -10.0, 'compute': 8.0},
      risk: 'Купить часы по срочному тарифу',
      riskFx: {'money': -20.0, 'compute': 22.0, 'suspicion': 4.0},
    ),
    (
      title: 'Данные под вопросом',
      speaker: 'Редакторы каталога',
      art: 'scene_lab',
      problem: 'В новой партии данных встречаются карточки с противоречивыми источниками.',
      safe: 'Проверить источники выборочно',
      safeFx: {'compute': -7.0, 'data': 8.0, 'public_trust_ai': 2.0},
      risk: 'Подключить партию сразу',
      riskFx: {'data': 16.0, 'suspicion': 7.0, 'public_trust_ai': -4.0},
    ),
    (
      title: 'Разговор в прямом эфире',
      speaker: 'Местная редакция',
      art: 'scene_press',
      problem: 'Редакция зовёт вашу команду рассказать о работе ИИ.',
      safe: 'Показать проверенные результаты',
      safeFx: {'compute': -5.0, 'influence': 8.0, 'public_trust_ai': 3.0},
      risk: 'Показать незавершённую функцию',
      riskFx: {'influence': 16.0, 'hype': 5.0, 'suspicion': 8.0},
    ),
    (
      title: 'Выбор поставщика',
      speaker: 'Кооператив поставщиков',
      art: 'scene_market',
      problem:
          'Поставщик предлагает скидку в обмен на отказ от других партнёров.',
      safe: 'Выбрать двух независимых поставщиков',
      safeFx: {'money': -9.0, 'compute': 9.0, 'public_trust_ai': 2.0},
      risk: 'Заключить эксклюзивный договор',
      riskFx: {'money': 14.0, 'compute': 6.0, 'suspicion': 6.0},
    ),
    (
      title: 'Лишние уведомления',
      speaker: 'Служба поддержки',
      art: 'scene_social_media',
      problem:
          'После обновления пользователи стали получать по два уведомления.',
      safe: 'Отозвать обновление и проверить рассылку',
      safeFx: {'compute': -8.0, 'suspicion': -5.0, 'public_trust_ai': 4.0},
      risk: 'Отложить исправление до конца кампании',
      riskFx: {'influence': 13.0, 'hype': 3.0, 'suspicion': 9.0},
    ),
    (
      title: 'Очередь на проверку',
      speaker: 'Совет по технологиям',
      art: 'scene_government',
      problem: 'У соседнего сервиса нашли неверные рекомендации. Совет запросил ваш отчёт.',
      safe: 'Подготовить отчёт с примерами ошибок',
      safeFx: {'compute': -9.0, 'suspicion': -4.0, 'public_trust_ai': 4.0},
      risk: 'Представить только лучшие результаты',
      riskFx: {'influence': 12.0, 'suspicion': 10.0, 'morality': -6.0},
    ),
    (
      title: 'Незнакомый диалект',
      speaker: 'Общественная библиотека',
      art: 'scene_school',
      problem: 'Библиотека собрала добровольцев, чтобы улучшить ответы на местном диалекте.',
      safe: 'Оплатить работу проверяющих',
      safeFx: {'money': -10.0, 'data': 12.0, 'public_trust_ai': 3.0},
      risk: 'Выпустить раннюю модель и собрать отзывы',
      riskFx: {'influence': 9.0, 'data': 16.0, 'suspicion': 6.0},
    ),
    (
      title: 'Общественный пилот',
      speaker: 'Комиссия пилотных проектов',
      art: 'scene_office',
      problem: 'Организаторы готовы поручить ИИ ограниченный пилот в публичной службе.',
      safe: 'Запустить короткий тест с сотрудниками',
      safeFx: {'compute': -9.0, 'influence': 9.0, 'morality': 4.0},
      risk: 'Обещать запуск во всех отделениях',
      riskFx: {'money': 16.0, 'influence': 11.0, 'suspicion': 9.0},
    ),
  ];

  static const _conditions = [
    (
      title: 'публично',
      text: 'Итоги обещали опубликовать.',
      deadline: DeadlineClass.normal,
    ),
    (
      title: 'на сегодня',
      text: 'Ответ нужен прямо сейчас, заседание уже началось.',
      deadline: DeadlineClass.critical,
    ),
    (
      title: 'перед ярмаркой',
      text: 'Скоро городская ярмарка, и внимания больше обычного.',
      deadline: DeadlineClass.urgent,
    ),
    (
      title: 'с ограниченным бюджетом',
      text: 'В смете оставили запас только на один день.',
      deadline: DeadlineClass.normal,
    ),
    (
      title: 'с запасным планом',
      text: 'Организаторы оставили резерв на случай сбоя.',
      deadline: DeadlineClass.normal,
    ),
    (
      title: 'с независимой проверкой',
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
    // помнить последние сочетания, чтобы архив не рос вместе с числом забегов.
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
      title: '${topic.title} · ${picked.region.name}, ${condition.title}',
      text: '${topic.problem} ${condition.text}',
      speaker: topic.speaker,
      artKey: topic.art,
      deadlineClass: condition.deadline,
      fingerprint: picked.key,
      fromFallback: true,
      defaultChoice: 1,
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
