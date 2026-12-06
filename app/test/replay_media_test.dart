import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/activities/arcade.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/missions.dart';
import 'package:voskhod/core/sim/run_generator.dart';

void main() {
  test('ролик захвата появляется при переходе через половину контроля и сохраняется', () {
    final world = generateRun(seed: 3, difficulty: Difficulty.intern);
    final region = world.regions.first..control = 49;
    gainControl(region, 1, world: world);
    expect(world.log.where((entry) => entry.replay != null), isEmpty);
    gainControl(region, 2, world: world);
    gainControl(region, 2, world: world);
    final restored = WorldState.fromJson(world.toJson());
    final entry = restored.log.where((entry) => entry.replay != null).single;
    expect(entry.replay, ReplayClip.regionCapture);
    expect(entry.text, contains(region.name));
    expect(
      LogEntry.fromJson({...entry.toJson(), 'replay': 'future'}).replay,
      isNull,
    );
  });

  test('ролик аварии соответствует реально сгоревшей стойке', () {
    final world = generateRun(seed: 4, difficulty: Difficulty.intern);
    final sim = OverheatSim(Rng(2));
    expect(finishOverheat(world, sim).replay, isNull);
    sim.burnt[0] = true;
    final result = finishOverheat(world, sim);
    expect(result.good, isTrue);
    expect(result.replay, ReplayClip.rackBurnout);
    expect(world.log.last.replay, result.replay);
  });
}
