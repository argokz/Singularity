import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/content/fallback_events.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/schedule.dart';
import 'package:voskhod/core/sim/actions.dart';

void main() {
  final fb = FallbackEvents.parse(File('assets/content/fallback_events.json').readAsStringSync());

  test('набор разбирается и корректен', () {
    expect(fb.length, greaterThanOrEqualTo(60));
    final w = generateRun(seed: 1, difficulty: Difficulty.engineer);
    final used = <String>{};
    for (var i = 0; i < fb.length; i++) {
      final e = fb.pick(w, used);
      expect(e.choices.length, inInclusiveRange(2, 3));
      expect(e.fromFallback, isTrue);
      expect(e.fingerprint, isNotEmpty);
    }
  });

  test('запасные события не повторяются, потом идут процедурные', () {
    for (final era in Era.values) {
      final w = generateRun(seed: 2, difficulty: Difficulty.engineer)..era = era;
      final used = <String>{};
      final titles = <String>{};
      for (var i = 0; i < 40; i++) {
        final e = fb.pick(w, used);
        if (!e.id.startsWith('p')) {
          expect(titles.add(e.title), isTrue, reason: 'повтор: ${e.title}');
        }
      }
    }
  });

  test('процедурные дилеммы сохраняют разнообразие между забегами', () {
    final procedural = FallbackEvents.parse('[]');
    final used = <String>{'fb_first_client'};
    final titles = <String>{};
    for (var seed = 0; seed < 120; seed++) {
      final w = generateRun(seed: seed, difficulty: Difficulty.engineer);
      final event = procedural.pick(w, used);
      expect(titles.add(event.fingerprint), isTrue);
      expect(event.choices.length, 2);
    }
    expect(used, contains('fb_first_client'));
  });

  test('событие встаёт в очередь в момент созревания, даже без игрока', () {
    const always = PlaySchedule([
      PlayWindow(weekdays: {1, 2, 3, 4, 5, 6, 7}, startMinute: 0, endMinute: 24 * 60),
    ]);
    final start = DateTime(2026, 12, 4, 10);
    final w = generateRun(
        seed: 3,
        difficulty: Difficulty.engineer,
        mode: GameMode.live,
        nowMs: start.millisecondsSinceEpoch);
    final used = <String>{};
    // игрок не открывал игру 2 часа: события созрели, дедлайны истекли
    final r = syncWorld(w, always, start.add(const Duration(hours: 2)),
        onEventDue: (w) => enqueueEvent(w, fb.pick(w, used)));
    expect(used, isNotEmpty);
    expect(r.timedOut, greaterThan(0));
    expect(w.eventsDue, 0);
    expect(w.log.where((l) => l.text.contains('Вы не успели')), isNotEmpty);
  });
}
