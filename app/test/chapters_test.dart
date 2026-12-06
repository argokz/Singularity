import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/world_content.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

void main() {
  test('выполненная цель открывает следующую главу той же эпохи', () {
    final w = generateRun(seed: 51, difficulty: Difficulty.engineer);
    w.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: 50);
    w.res.money = 5000;
    advanceTick(w);
    // цель нужно удержать несколько дней подряд
    expect(w.chapter, 1);
    expect(w.goalHold, 1);
    for (var i = 1; i < holdDaysFor(Era.garage); i++) {
      advanceTick(w);
      w.pending.clear();
    }
    expect(w.era, Era.garage);
    expect(w.chapter, 2);
    expect(w.doneGoals, contains('garage_money'));
    expect(w.goal.templateId, isNot('garage_money'));
    expect(w.log.any((l) => l.text.startsWith('Глава выполнена')), isTrue);
  });

  test('в «Сингулярности» финальная цель — только в последней главе', () {
    for (var seed = 0; seed < 30; seed++) {
      final w = generateRun(seed: seed, difficulty: Difficulty.engineer);
      w.era = Era.singularity;
      w.chapter = 1;
      expect(goalTemplate(pickEraGoal(w, Era.singularity, Rng(seed)).templateId).finale, isFalse);
      w.chapter = chaptersInEra(Era.singularity);
      expect(goalTemplate(pickEraGoal(w, Era.singularity, Rng(seed)).templateId).finale, isTrue);
    }
  });

  test('в каждой эпохе хватает разных целей на все главы', () {
    for (final era in Era.values) {
      expect(goalsForEra(era).length, greaterThanOrEqualTo(chaptersInEra(era)), reason: '$era');
    }
  });

  test('глава и выполненные цели сохраняются', () {
    final w = generateRun(seed: 52, difficulty: Difficulty.engineer)
      ..chapter = 2
      ..doneGoals.add('garage_core');
    final copy = WorldState.fromJson(w.toJson());
    expect(copy.chapter, 2);
    expect(copy.doneGoals, ['garage_core']);
  });

  test('если цель сорвалась, удержание начинается заново', () {
    final w = generateRun(seed: 53, difficulty: Difficulty.engineer);
    w.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: 50);
    w.res.money = 5000;
    advanceTick(w);
    advanceTick(w);
    expect(w.goalHold, 2);
    w.res.money = 0;
    advanceTick(w);
    expect(w.goalHold, 0);
    expect(w.log.any((l) => l.text.contains('удержание начинается заново')), isTrue);
  });
}
