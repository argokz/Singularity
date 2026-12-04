import 'dart:convert';

import '../core/models.dart';
import '../core/rng.dart';
import '../services/story_api.dart';

/// Запасные события: показываются, когда сервер недоступен.
/// Каждое — один раз на профиль. Когда кончатся, собирается процедурное.
class FallbackEvents {
  final List<Map<String, dynamic>> _raw;
  FallbackEvents(this._raw);

  factory FallbackEvents.parse(String json) => FallbackEvents(
      (jsonDecode(json) as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList());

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
    if (pool.isEmpty) return _procedural(w, rng);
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
    ('Сбой в облаке', 'Облачный провайдер внезапно поднял цены.'),
    ('Новый конкурент', 'Стартап из соседнего района обещает «ИИ лучше вашего».'),
    ('Вирусный слух', 'В сети пишут, что ваш ИИ умеет читать мысли.'),
    ('Странный заказ', 'Анонимный клиент заказывает «что-нибудь великое».'),
    ('Перегрев', 'Серверы перегрелись после ночной тренировки.'),
    ('Проверка', 'Инспектор хочет «просто посмотреть».'),
  ];

  StoryEvent _procedural(WorldState w, Rng rng) {
    final t = rng.pick(_topics);
    final n = rng.range(1, 99);
    final e = StoryEvent(
      id: w.newId('p'),
      title: t.$1,
      text: t.$2,
      speaker: 'Сводка',
      artKey: 'scene_generic',
      deadlineClass: rng.pick(DeadlineClass.values),
      fingerprint: 'проц ${t.$1} $n ${w.tick}',
      fromFallback: true,
      defaultChoice: 0,
      choices: [
        Choice(label: 'Рискнуть ради выгоды', effects: {
          'money': rng.range(8, 20).toDouble(),
          'suspicion': rng.range(4, 12).toDouble(),
          'morality': -rng.range(1, 6).toDouble(),
        }),
        Choice(label: 'Сыграть осторожно', effects: {
          'money': -rng.range(2, 10).toDouble(),
          'suspicion': -rng.range(2, 6).toDouble(),
        }),
        Choice(label: 'Вложиться в людей', effects: {
          'compute': -rng.range(4, 12).toDouble(),
          'morality': rng.range(3, 8).toDouble(),
          'public_trust_ai': rng.range(1, 3).toDouble(),
        }),
      ],
    );
    return eventToGameUnits(e, w.era);
  }
}
