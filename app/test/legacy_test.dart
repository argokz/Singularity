import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/legacy.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/services/save_service.dart';

RunRecord run(Difficulty d, {bool won = false, int legacy = 0}) => RunRecord(
      seed: 1,
      difficulty: d,
      status: won ? RunStatus.won : RunStatus.lost,
      reason: won ? LossReason.none : LossReason.eraFailed,
      era: Era.garage,
      ticks: 10,
      ending: '',
      finishedAtMs: 0,
      legacy: legacy,
    );

void main() {
  test('звук, музыка и вибрация сохраняются отдельно, старый профиль загружается', () {
    final old = Profile.fromJson({'deviceId': 'old-device'});
    expect(old.musicEnabled && old.soundEnabled && old.hapticsEnabled, isTrue);
    old.musicEnabled = false;
    old.hapticsEnabled = false;
    final loaded = Profile.fromJson(old.toJson());
    expect(loaded.musicEnabled, isFalse);
    expect(loaded.soundEnabled, isTrue);
    expect(loaded.hapticsEnabled, isFalse);
  });

  test('сложности открываются по очереди победами', () {
    expect(difficultyUnlocked(Difficulty.engineer, const []), isTrue);
    expect(difficultyUnlocked(Difficulty.architect, const []), isFalse);
    expect(difficultyUnlocked(Difficulty.architect, [(difficulty: Difficulty.intern, won: true)]), isFalse);
    expect(difficultyUnlocked(Difficulty.architect, [(difficulty: Difficulty.engineer, won: true)]), isTrue);
    expect(difficultyUnlocked(Difficulty.singularity, [(difficulty: Difficulty.engineer, won: true)]), isFalse);
    expect(difficultyUnlocked(Difficulty.singularity, [(difficulty: Difficulty.architect, won: true)]), isTrue);
    expect(liveModeUnlocked([(difficulty: Difficulty.engineer, won: false)]), isFalse);
  });

  test('наследие копится и открывает основателей', () {
    final p = Profile(deviceId: 'x');
    expect(p.unlockedFounders, isNot(contains('бабушка-программистка')));
    p.history.add(run(Difficulty.engineer, won: true, legacy: 40));
    expect(p.legacy, 40);
    expect(p.unlockedFounders, contains('бабушка-программистка'));
    expect(nextLegacyUnlock(40)!.need, 45);
  });

  test('проигрыш на поздней эпохе ценнее раннего, победа — ещё ценнее', () {
    final early = legacyFor(era: Era.garage, chapter: 1, won: false, difficulty: Difficulty.engineer);
    final late = legacyFor(era: Era.corporation, chapter: 2, won: false, difficulty: Difficulty.engineer);
    final win = legacyFor(era: Era.singularity, chapter: 3, won: true, difficulty: Difficulty.engineer);
    expect(early, lessThan(late));
    expect(late, lessThan(win));
  });

  test('новый мир берёт основателя только из открытых', () {
    for (var seed = 0; seed < 40; seed++) {
      final w = generateRun(seed: seed, difficulty: Difficulty.engineer, founders: {'уставший программист'});
      expect(w.founderTrait, 'уставший программист');
    }
  });

  test('наследие и рецепты сохраняются в профиле', () {
    final p = Profile(deviceId: 'x')
      ..history.add(run(Difficulty.intern, legacy: 7))
      ..knownRecipes.add('polyglot_swarm');
    final copy = Profile.fromJson(p.toJson());
    expect(copy.legacy, 7);
    expect(copy.knownRecipes, {'polyglot_swarm'});
  });
}
