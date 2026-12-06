import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/ai_lines.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/ui/ai_orb.dart';

void main() {
  test('облик ядра и голос переживают сохранение', () {
    final w = generateRun(seed: 2, difficulty: Difficulty.intern, country: 'kz');
    w.core.look = const CoreLook(body: 3, eyes: 2, ring: 1, ringColor: 2, faceColor: 4, voice: 'masha');
    final back = WorldState.fromJson(w.toJson());
    expect(back.core.look, w.core.look);
    // старое сохранение без облика — облик по умолчанию
    final json = w.toJson();
    (json['core'] as Map).remove('look');
    expect(WorldState.fromJson(json).core.look, const CoreLook());
  });

  test('облик растёт с партией: спутники, аура, помехи, тревога', () {
    final w = generateRun(seed: 2, difficulty: Difficulty.intern);
    expect(growthOf(w).era, 0);
    expect(growthOf(w).glitch, 0);
    w
      ..era = Era.corporation
      ..hallucination = 80
      ..rubilnik = 90;
    w.core.add(CoreStat.empathy, 40);
    final g = growthOf(w);
    expect(g.era, 2);
    expect(g.dominant, CoreStat.empathy);
    expect(g.glitch, greaterThan(0.9));
    expect(g.alarm, 1);
  });

  test('ядро говорит о своём состоянии и называет героев своей страны', () {
    final w = generateRun(seed: 4, difficulty: Difficulty.intern, country: 'kz');
    final lines = {for (var i = 0; i < 200; i++) aiLine(w, Random(i))};
    expect(lines.any((l) => l.contains('Динара')), isTrue);
    w.rubilnik = 80;
    final worried = {for (var i = 0; i < 200; i++) aiLine(w, Random(i))};
    expect(worried.any((l) => l.contains('рубильник')), isTrue);
  });
}
