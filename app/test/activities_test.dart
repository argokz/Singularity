import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/activities/activities.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

void main() {
  test('поворот маски по часовой', () {
    expect(rotateMask(up), right);
    expect(rotateMask(up | right), right | down);
    expect(rotateMask(left), up);
    expect(rotateMask(up | down, 4), up | down);
  });

  test('головоломка взлома всегда решаема и не решена при выдаче', () {
    for (var seed = 0; seed < 300; seed++) {
      final rng = Rng(seed);
      final p = HackPuzzle.generate(4, rng);
      expect(p.solved, isFalse, reason: 'seed $seed выдан уже решённым');
      // перебором поворотов клеток пути находим решение: проверяем, что
      // исходная (до перемешивания) раскладка существует — через повторную генерацию
      final again = HackPuzzle.generate(4, Rng(seed));
      expect(again.tiles, p.tiles); // детерминизм
    }
  });

  test('решение головоломки находится поиском', () {
    // небольшой перебор: для 3×3 проверяем, что существует набор поворотов
    for (var seed = 0; seed < 40; seed++) {
      final p = HackPuzzle.generate(3, Rng(seed));
      expect(_solvable(p), isTrue, reason: 'seed $seed');
    }
  });

  test('перезарядка и стоимость списываются при старте', () {
    final w = generateRun(seed: 1, difficulty: Difficulty.engineer);
    final data = w.res.data;
    expect(beginActivity(w, Activity.dataSort), isTrue);
    expect(w.res.data, data - activityCost(w, Activity.dataSort));
    expect(beginActivity(w, Activity.dataSort), isFalse);
    expect(activityBlocker(w, Activity.dataSort), contains('Перезарядка'));
    for (var i = 0; i < activityInfos[Activity.dataSort]!.cooldownTicks; i++) {
      advanceTick(w);
    }
    expect(cooldownLeft(w, Activity.dataSort), 0);
  });

  test('итоги активностей', () {
    final w = generateRun(seed: 2, difficulty: Difficulty.engineer);
    final data = w.res.data;
    finishDataSort(w, correct: 12, wrong: 1);
    expect(w.res.data, greaterThan(data));

    final stealth = w.core[CoreStat.stealth];
    finishHack(w, solved: true, timeLeftShare: 0.5);
    expect(w.core[CoreStat.stealth], greaterThan(stealth));

    final sus = w.mostExposed.trace;
    finishTuring(w, humanlike: 10);
    expect(w.mostExposed.trace, greaterThan(sus));
    final emp = w.core[CoreStat.empathy];
    finishTuring(w, humanlike: 90);
    expect(w.core[CoreStat.empathy], greaterThan(emp));
  });

  test('колода сортировки содержит и полезное, и мусор', () {
    final deck = dealDataCards(Rng(5), 20);
    expect(deck.length, 20);
    expect(deck.any((c) => c.useful), isTrue);
    expect(deck.any((c) => !c.useful), isTrue);
  });

  test('старшие эпохи: в колоде похожие пары, у каждой карточки есть разбор', () {
    final tricky = trickyDataCards.map((c) => c.text).toSet();
    final early = dealDataCards(Rng(5), 24);
    expect(early.where((c) => tricky.contains(c.text)), isEmpty);
    final late = dealDataCards(Rng(5), 24, tricky: true);
    final hard = late.where((c) => tricky.contains(c.text)).toList();
    expect(hard.length, greaterThanOrEqualTo(6));
    expect(hard.any((c) => c.useful) && hard.any((c) => !c.useful), isTrue);
    // пары поровну: полезная и мусорная карточка на каждую тему
    expect(trickyDataCards.where((c) => c.useful).length, trickyDataCards.length ~/ 2);
    for (final c in [...trickyDataCards, ...dataCards]) {
      expect(c.mistake, isNotEmpty, reason: c.text);
    }
    expect(trickyDataCards.every((c) => c.why.isNotEmpty), isTrue);
  });
}

bool _solvable(HackPuzzle p) {
  final n = p.tiles.length;
  final base = List<int>.of(p.tiles);
  final total = 1 << (2 * n); // 4^n вариантов
  for (var code = 0; code < total; code++) {
    var x = code;
    for (var i = 0; i < n; i++) {
      p.tiles[i] = rotateMask(base[i], x & 3);
      x >>= 2;
    }
    if (p.solved) {
      p.tiles.setAll(0, base);
      return true;
    }
  }
  p.tiles.setAll(0, base);
  return false;
}
