import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/core_character.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

WorldState run() => generateRun(seed: 7, difficulty: Difficulty.architect);

/// Ставит характер: [h] главная черта силы [value], остальные по 2.
WorldState withHabit(Habit? h, double value) {
  final w = run();
  for (final x in Habit.values) {
    w.habits[x] = x == h ? value : 2;
  }
  return w;
}

void main() {
  test('эффект только у устоявшегося характера', () {
    expect(activePerk(withHabit(null, 0)), isNull);
    // черта главная, но ещё слабая
    expect(activePerk(withHabit(Habit.cunning, characterPerkMin - 1)), isNull);
    expect(activePerk(withHabit(Habit.cunning, characterPerkMin)), Habit.cunning);
    // равновесие: две черты почти равны — эффекта нет
    final tie = withHabit(Habit.care, 30)..habits[Habit.ambition] = 28;
    expect(activePerk(tie), isNull);
  });

  test('каждая черта меняет только свою механику', () {
    final none = withHabit(null, 0);
    final cunning = withHabit(Habit.cunning, 30);
    final ambition = withHabit(Habit.ambition, 30);
    final care = withHabit(Habit.care, 30);

    expect(characterTraceMult(cunning), cunningTrace);
    expect(characterInfiltrateMult(cunning), cunningInfiltrateGain);
    expect(characterIncomeMult(cunning), 1.0);

    expect(characterIncomeMult(ambition), ambitionIncome);
    expect(characterRubilnikMult(ambition), ambitionRubilnik);
    expect(characterTraceMult(ambition), 1.0);

    expect(characterLoyaltyPerDay(care), careLoyaltyPerDay);
    expect(characterIncomeMult(care), 1.0);

    expect(characterTraceMult(none), 1.0);
    expect(characterInfiltrateMult(none), 1.0);
    expect(characterIncomeMult(none), 1.0);
    expect(characterRubilnikMult(none), 1.0);
    expect(characterLoyaltyPerDay(none), 0.0);
  });

  test('амбиции поднимают дневной доход', () {
    final plain = withHabit(null, 0);
    final ambition = withHabit(Habit.ambition, 30);
    final a = dailyIncome(plain, 1).money;
    final b = dailyIncome(ambition, 1).money;
    expect(b, greaterThan(a));
  });

  test('хитрость: след в регионах копится медленнее', () {
    final plain = withHabit(null, 0);
    final cunning = withHabit(Habit.cunning, 30);
    for (final w in [plain, cunning]) {
      w.res.mask = 40;
      w.regions.first.control = 30;
      w.regions.first.trace = 20;
    }
    advanceTick(plain);
    advanceTick(cunning);
    expect(cunning.regions.first.trace, lessThan(plain.regions.first.trace));
  });

  test('лента объявляет эффект один раз и при смене характера', () {
    final w = withHabit(Habit.care, 30);
    int count() => w.log.where((l) => l.text.startsWith('Характер ядра устоялся')).length;
    announceCharacterPerk(w);
    announceCharacterPerk(w);
    expect(count(), 1);
    expect(w.log.last.text, contains(characterPerk(Habit.care)));
    // характер ушёл в равновесие — тишина; вернулся тот же — тоже тишина
    w.habits[Habit.ambition] = 29;
    announceCharacterPerk(w);
    w.habits[Habit.ambition] = 2;
    announceCharacterPerk(w);
    expect(count(), 1);
    // сменился — новая запись
    w.habits[Habit.care] = 2;
    w.habits[Habit.ambition] = 30;
    announceCharacterPerk(w);
    expect(count(), 2);
  });

  test('текст эффекта без рода ядра и с числами из констант', () {
    for (final h in Habit.values) {
      final s = characterPerk(h);
      expect(s, isNot(matches(RegExp(r'(сделал|стал|смог)а?\b'))));
      expect(s.length, lessThan(140));
    }
    expect(characterPerk(Habit.cunning), contains('${((1 - cunningTrace) * 100).round()}%'));
    expect(characterPerk(Habit.ambition), contains('${((ambitionIncome - 1) * 100).round()}%'));
  });
}
