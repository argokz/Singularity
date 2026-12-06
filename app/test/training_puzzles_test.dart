import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/activities/training_puzzles.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/run_generator.dart';

void main() {
  test('очереди из разных эпох имеют решение и дают временную мощность', () {
    for (var seed = 0; seed < 30; seed++) {
      final puzzle = QueuePuzzle.generate(Rng(seed), seed % 4);
      expect(puzzle.solved, isFalse);
      final solution = List.generate(1 << puzzle.jobs.length, (mask) => mask)
          .firstWhere(
            (mask) =>
                _selected(
                  mask,
                  puzzle.jobs.length,
                ).fold(0, (sum, i) => sum + puzzle.jobs[i]) ==
                puzzle.target,
          );
      for (final index in _selected(solution, puzzle.jobs.length)) {
        puzzle.toggle(index);
      }
      expect(puzzle.firstLoad, puzzle.secondLoad);
      final world = _world();
      expect(puzzle.finish(world).good, isTrue);
      expect(world.rent.last.untilTick, world.tick + 5);
    }
  });

  test('весы: сложность растёт с эпохой, наугад не решить', () {
    for (var seed = 0; seed < 60; seed++) {
      final hardness = seed % 4;
      final puzzle = QueuePuzzle.generate(Rng(seed), hardness);
      final (count, lo, hi, need) = QueuePuzzle.layoutFor(hardness);
      expect(puzzle.jobs, hasLength(count));
      expect(puzzle.jobs.every((j) => j >= lo && j <= hi), isTrue);
      final n = puzzle.jobs.length;
      var fewest = n + 1;
      for (var mask = 1; mask < 1 << n; mask++) {
        final chosen = _selected(mask, n).toList();
        if (chosen.length >= fewest) continue;
        if (chosen.fold(0, (sum, i) => sum + puzzle.jobs[i]) == puzzle.target) {
          fewest = chosen.length;
        }
      }
      expect(fewest, greaterThanOrEqualTo(need), reason: 'seed $seed');
      expect(puzzle.par, fewest, reason: 'seed $seed');
    }
  });

  test('весы: подсказки ведут к решению, но стоят звёзд', () {
    final puzzle = QueuePuzzle.generate(Rng(4), 1);
    while (!puzzle.solved) {
      puzzle.toggle(puzzle.hint()!);
    }
    expect(puzzle.stars, 1);
    expect(puzzle.moves, puzzle.par);
  });

  test('контур: от 3 нажатий в «Гараже» до 6 в «Сингулярности»', () {
    final fewest = {3: _fewestPresses(3), 4: _fewestPresses(4)};
    for (var seed = 0; seed < 80; seed++) {
      final hardness = seed % 4;
      final puzzle = CircuitPuzzle.generate(Rng(seed), hardness);
      final presses = fewest[puzzle.size]![_selectedBoard(puzzle)];
      final need = 3 + hardness;
      expect(presses, inInclusiveRange(need, need + 1), reason: 'seed $seed');
      expect(puzzle.par, presses);
    }
  });

  test('контур: подсказки гасят панель за самое короткое число нажатий', () {
    final puzzle = CircuitPuzzle.generate(Rng(9), 2);
    final par = puzzle.par;
    while (!puzzle.solved) {
      puzzle.toggle(puzzle.hint()!);
    }
    expect(puzzle.moves, par);
    expect(puzzle.stars, 1);
    final clean = CircuitPuzzle.generate(Rng(10), 0);
    while (!clean.solved) {
      clean.toggle(clean.hint()!);
    }
    clean.hints = 0;
    expect(clean.stars, 3);
  });

  test('журнал: полос больше с каждой эпохой, всё перемешано', () {
    for (var seed = 0; seed < 80; seed++) {
      final hardness = seed % 4;
      final puzzle = StripPuzzle.generate(Rng(seed), hardness);
      expect(puzzle.count, 4 + hardness);
      expect(puzzle.solved, isFalse);
      expect(puzzle.par, greaterThanOrEqualTo(puzzle.count - 2));
      expect(puzzle.picture, inInclusiveRange(0, StripPuzzle.pictures - 1));
      expect(StripPuzzle.previewFor(hardness), hardness < 2);
    }
  });

  test('журнал: обмены двумя касаниями собирают кадр на три звезды', () {
    final puzzle = StripPuzzle.generate(Rng(3), 2);
    final world = _world();
    final logic = world.core[CoreStat.logic];
    expect(puzzle.finish(world).good, isFalse);
    while (!puzzle.solved) {
      final pos = [
        for (var i = 0; i < puzzle.count; i++)
          if (!puzzle.inPlace(i)) i,
      ].first;
      puzzle.tap(pos);
      puzzle.tap(puzzle.order.indexOf(pos));
    }
    expect(puzzle.moves, puzzle.par);
    expect(puzzle.stars, 3);
    final out = puzzle.finish(world);
    expect(out.good, isTrue);
    expect(world.core[CoreStat.logic], closeTo(logic + 2, 1e-9));
  });

  test('журнал: повторное касание снимает выбор, подсказка ставит полосу и стоит звезды', () {
    final puzzle = StripPuzzle.generate(Rng(8), 0);
    puzzle.tap(0);
    expect(puzzle.selected, 0);
    puzzle.tap(0);
    expect(puzzle.selected, isNull);
    expect(puzzle.moves, 0);
    while (puzzle.hint()) {}
    expect(puzzle.solved, isTrue);
    expect(puzzle.stars, 1);
  });

  test('каждый сгенерированный световой контур гасится', () {
    final solutions = {3: _circuitSolutions(3), 4: _circuitSolutions(4)};
    for (var seed = 0; seed < 80; seed++) {
      final puzzle = CircuitPuzzle.generate(Rng(seed), seed % 4);
      expect(puzzle.solved, isFalse);
      final lit = _selectedBoard(puzzle);
      final mask = solutions[puzzle.size]![lit];
      expect(mask, isNotNull, reason: 'seed $seed');
      for (final index in _selected(mask!, puzzle.size * puzzle.size)) {
        puzzle.toggle(index);
      }
      expect(puzzle.solved, isTrue);
      final world = _world()..hallucination = 3;
      expect(puzzle.finish(world).good, isTrue);
      expect(world.hallucination, 0);
    }
  });

  test(
    'зонд успевает собрать оба образца, стены и прыжки не расходуют заряд',
    () {
      for (var seed = 0; seed < 80; seed++) {
        final puzzle = ProbePuzzle.generate(Rng(seed), seed % 4);
        puzzle.move(puzzle.exit);
        expect(puzzle.moves, 0);
        final route = _findProbeRoute(puzzle);
        expect(route.length, lessThanOrEqualTo(puzzle.capacity));
        for (final cell in route) {
          puzzle.move(cell);
        }
        expect(puzzle.solved, isTrue, reason: 'seed $seed');
        final world = _world();
        final data = world.res.data;
        expect(puzzle.finish(world).good, isTrue);
        expect(world.res.data, data + 12);
      }
    },
  );
}

WorldState _world() => generateRun(seed: 4, difficulty: Difficulty.intern);

Iterable<int> _selected(int mask, int length) sync* {
  for (var i = 0; i < length; i++) {
    if (mask & (1 << i) != 0) yield i;
  }
}

int _selectedBoard(CircuitPuzzle puzzle) => [
  for (var i = 0; i < puzzle.size * puzzle.size; i++)
    if (puzzle.lit(i)) (1 << i),
].fold(0, (mask, cell) => mask | cell);

Map<int, int> _circuitSolutions(int size) {
  final count = size * size;
  final toggles = List.generate(count, (cell) {
    final row = cell ~/ size;
    final col = cell % size;
    return [
      for (var i = 0; i < count; i++)
        if ((row - i ~/ size).abs() + (col - i % size).abs() <= 1) 1 << i,
    ].fold(0, (mask, bit) => mask | bit);
  });
  final masks = List.filled(1 << count, 0);
  final solutions = <int, int>{};
  for (var i = 1; i < masks.length; i++) {
    final bit = i & -i;
    masks[i] = masks[i ^ bit] ^ toggles[bit.bitLength - 1];
    solutions.putIfAbsent(masks[i], () => i);
  }
  return solutions;
}

/// Картинка → самое короткое число нажатий, которым её можно погасить.
Map<int, int> _fewestPresses(int size) {
  final count = size * size;
  final result = <int, int>{};
  for (var presses = 0; presses < 1 << count; presses++) {
    var board = 0;
    var taps = 0;
    for (final cell in _selected(presses, count)) {
      taps++;
      for (var i = 0; i < count; i++) {
        if ((cell ~/ size - i ~/ size).abs() + (cell % size - i % size).abs() <=
            1) {
          board ^= 1 << i;
        }
      }
    }
    if (taps < (result[board] ?? count + 1)) result[board] = taps;
  }
  return result;
}

List<int> _findProbeRoute(ProbePuzzle puzzle) {
  final queue = Queue.of([(puzzle.start, 0, <int>[])]);
  final seen = {(puzzle.start, 0)};
  while (queue.isNotEmpty) {
    final (cell, found, route) = queue.removeFirst();
    if (cell == puzzle.exit && found == 3) return route;
    for (final next in ProbePuzzle.neighbors(cell)) {
      if (puzzle.walls.contains(next)) continue;
      final sampleIndex = puzzle.samples.indexOf(next);
      final bag = sampleIndex < 0 ? found : found | (1 << sampleIndex);
      if (seen.add((next, bag))) queue.add((next, bag, [...route, next]));
    }
  }
  throw StateError('Зонд застрял');
}
