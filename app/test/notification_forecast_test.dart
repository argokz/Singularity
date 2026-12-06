import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/content/fallback_events.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/schedule.dart';
import 'package:voskhod/game/notification_forecast.dart';

void main() {
  final fallback = FallbackEvents.parse(
    File('assets/content/fallback_events.json').readAsStringSync(),
  );

  test('пересечение окон не ускоряет дедлайн', () {
    final schedule = const PlaySchedule([
      PlayWindow(weekdays: {1}, startMinute: 18 * 60, endMinute: 20 * 60),
      PlayWindow(weekdays: {1}, startMinute: 19 * 60, endMinute: 21 * 60),
      PlayWindow(weekdays: {1}, startMinute: 21 * 60, endMinute: 22 * 60),
    ]);
    final start = DateTime(2026, 12, 7, 18);
    expect(
      schedule.activeMinutesBetween(start, DateTime(2026, 12, 7, 22)),
      240,
    );
    expect(
      schedule.addActiveMinutes(start, 195),
      DateTime(2026, 12, 7, 21, 15),
    );
  });

  test('прогноз очереди совпадает с досчётом после загрузки', () {
    final now = DateTime(2026, 12, 7, 17, 55);
    final schedule = const PlaySchedule([
      PlayWindow(weekdays: {1}, startMinute: 18 * 60, endMinute: 19 * 60),
      PlayWindow(weekdays: {2}, startMinute: 18 * 60, endMinute: 19 * 60),
    ]);
    final world =
        generateRun(
            seed: 4,
            difficulty: Difficulty.intern,
            nowMs: now.millisecondsSinceEpoch,
          )
          ..nextEventTick = 1
          ..preparedEventsEra = Era.garage;
    world.preparedEvents.add(
      StoryEvent(
        id: 'prepared-1',
        title: 'Обзор в эфире',
        text: 'Выберите план.',
        speaker: '',
        artKey: 'scene_garage',
        deadlineClass: DeadlineClass.urgent,
        choices: [
          Choice(label: 'Показать демо', effects: {}),
          Choice(label: 'Отложить', effects: {}),
        ],
        fingerprint: 'демо в эфире',
      ),
    );
    final original = jsonEncode(world.toJson());
    final used = <String>{};
    final forecast = forecastNotifications(
      world: world,
      schedule: schedule,
      fallback: fallback,
      usedFallbacks: used,
      now: now,
    );
    expect(jsonEncode(world.toJson()), original);
    expect(used, isEmpty);
    final ready = forecast.firstWhere(
      (notice) => notice.body.contains('Обзор в эфире'),
    );
    // событие созревает через один тик после начала окна
    final tickAt = DateTime(2026, 12, 7, 18, world.params.tickMinutes);
    expect(ready.at, tickAt);
    expect(
      forecast.where((n) => n.title == 'Новое событие').length,
      greaterThan(2),
    );
    expect(
      forecast.any(
        (n) =>
            n.title == 'Срок решения истёк' &&
            n.at ==
                tickAt.add(Duration(
                    minutes: (world.params.deadlineMinutes * 0.6).round())),
      ),
      isTrue,
    );

    final restored = WorldState.fromJson(
      jsonDecode(original) as Map<String, dynamic>,
    );
    syncWorld(
      restored,
      schedule,
      ready.at,
      onEventDue: (w) => enqueueEvent(w, nextStoryEvent(w, fallback, used)),
    );
    expect(restored.pending.single.event.title, 'Обзор в эфире');
    expect(restored.preparedEvents, isEmpty);
    final limited = forecastNotifications(
      world: world,
      schedule: schedule,
      fallback: fallback,
      usedFallbacks: used,
      now: now,
      limit: 2,
    );
    expect(limited.map((n) => n.at), forecast.take(2).map((n) => n.at));
  });

  test('подготовленные события прежней эпохи пропускаются', () {
    final world = generateRun(seed: 7, difficulty: Difficulty.engineer)
      ..preparedEventsEra = Era.garage
      ..era = Era.startup;
    world.preparedEvents.add(fallback.pick(world, {}));
    final outcome = nextStoryEvent(world, fallback, {});
    expect(world.preparedEvents, isEmpty);
    expect(world.preparedEventsEra, Era.startup);
    expect(outcome.fromFallback, isTrue);
  });
}
