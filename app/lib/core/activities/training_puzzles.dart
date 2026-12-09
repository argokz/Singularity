import 'dart:collection';
import 'dart:math' as math;

import '../l10n.dart';
import '../models.dart';
import '../rng.dart';
import '../sim/balance.dart';
import '../sim/compute.dart';
import 'arcade.dart';

/// «Баланс очередей»: весы с задачами. Все задачи лежат на чаше А,
/// часть надо переложить на чашу Б, чтобы весы выровнялись.
class QueuePuzzle {
  final List<int> jobs;
  final int target;
  final _second = <int>{};
  int moves = 0;
  int hints = 0;

  /// Сколько перекладываний в самом коротком решении — от него считаем звёзды.
  late final int par;

  QueuePuzzle._(this.jobs, this.target);

  /// Сложность по эпохе: (задач, мин. нагрузка, макс. нагрузка, мин. ходов).
  static (int, int, int, int) layoutFor(int hardness) => switch (hardness) {
    0 => (6, 1, 6, 3),
    1 => (8, 1, 9, 3),
    2 => (10, 2, 12, 4),
    _ => (12, 3, 15, 5),
  };

  static int minMovesFor(int hardness) => layoutFor(hardness).$4;

  factory QueuePuzzle.generate(Rng rng, int hardness) {
    final (count, lo, hi, need) = layoutFor(hardness);
    while (true) {
      final jobs = [for (var i = 0; i < count; i++) rng.range(lo, hi)];
      final total = jobs.fold(0, (sum, load) => sum + load);
      if (total.isOdd) continue;
      final puzzle = QueuePuzzle._(jobs, total ~/ 2);
      final best = puzzle.minimalMoves();
      if (best != null && best >= need) return puzzle..par = best;
    }
  }

  /// Ближайшая к текущей раскладке выровненная (маска чаши Б) или null.
  int? _nearest() {
    final n = jobs.length;
    final sums = List.filled(1 << n, 0);
    var current = 0;
    for (final i in _second) {
      current |= 1 << i;
    }
    int? best;
    var bestD = n + 1;
    for (var m = 1; m < 1 << n; m++) {
      final low = m & -m;
      sums[m] = sums[m ^ low] + jobs[low.bitLength - 1];
      if (sums[m] != target) continue;
      var d = 0;
      for (var x = m ^ current; x != 0; x &= x - 1) {
        d++;
      }
      if (d < bestD) {
        bestD = d;
        best = m;
      }
    }
    return best;
  }

  /// Меньше всего перекладываний до решения из текущей раскладки
  /// (null — выровнять нельзя).
  int? minimalMoves() {
    final m = _nearest();
    if (m == null) return null;
    var current = 0;
    for (final i in _second) {
      current |= 1 << i;
    }
    var d = 0;
    for (var x = m ^ current; x != 0; x &= x - 1) {
      d++;
    }
    return d;
  }

  /// Подсказка: какую задачу переложить (по ближайшему решению).
  int? hint() {
    final m = _nearest();
    if (m == null || solved) return null;
    for (var i = 0; i < jobs.length; i++) {
      if ((m & (1 << i) != 0) != inSecond(i)) {
        hints++;
        return i;
      }
    }
    return null;
  }

  bool inSecond(int index) => _second.contains(index);
  int get secondLoad => _second.fold(0, (sum, i) => sum + jobs[i]);
  int get firstLoad => 2 * target - secondLoad;
  bool get solved => secondLoad == target;

  void toggle(int index) {
    if (solved || index < 0 || index >= jobs.length) return;
    if (!_second.remove(index)) _second.add(index);
    moves++;
  }

  /// ★★★ — почти самым коротким путём и без подсказок.
  int get stars {
    if (!solved) return 0;
    final base = moves <= par + 2 ? 3 : (moves <= par + 6 ? 2 : 1);
    return math.max(1, base - hints);
  }

  ArcadeOutcome finish(WorldState w) {
    if (!solved) {
      return ArcadeOutcome(
        good: false,
        lines: [tr('Весы так и не выровнялись.', 'The scales never balanced.')],
        score: 0,
      );
    }
    final reserve = math.max(1, (capacity(w) * (0.06 + 0.03 * stars)).round());
    w.rent.add(Rent(reserve.toDouble(), w.tick + 5));
    final line = tr('⚡ +$reserve мощности на 5 дн.', '⚡ +$reserve compute for 5 d');
    w.addLog(tr('Очереди уравнены. $line', 'Queues balanced. $line'), LogKind.good);
    return ArcadeOutcome(
      good: true,
      lines: [
        '${'★' * stars}${'☆' * (3 - stars)}',
        line,
        tr('Перекладываний: $moves', 'Moves: $moves'),
      ],
      score: stars * 100 + jobs.length * 10,
    );
  }
}

/// «Сшивка журнала»: кадр с камеры из журнала порезан на полосы и
/// перемешан. Игрок меняет полосы местами, пока картинка не соберётся.
class StripPuzzle {
  /// Сколько картинок в наборе (рисуются на экране, здесь только номер).
  static const pictures = 5;

  final int picture;
  final List<int> order; // order[позиция] = номер полосы
  int? selected;
  int moves = 0;
  int hints = 0;
  late final int par;

  StripPuzzle._(this.picture, this.order);

  int get count => order.length;

  /// Полос по эпохе: 4 → 5 → 6 → 7. В первых двух эпохах видна миниатюра.
  static int stripsFor(int hardness) => 4 + hardness.clamp(0, 3);
  static bool previewFor(int hardness) => hardness < 2;

  factory StripPuzzle.generate(Rng rng, int hardness) {
    final n = stripsFor(hardness);
    final picture = rng.nextInt(pictures);
    while (true) {
      final order = rng.shuffled(List.generate(n, (i) => i));
      final puzzle = StripPuzzle._(picture, order);
      final fixed = [
        for (var i = 0; i < n; i++)
          if (order[i] == i) i,
      ].length;
      // почти всё не на месте, но без издевательств
      if (fixed <= 1 && puzzle.swapsLeft >= n - 2) {
        return puzzle..par = puzzle.swapsLeft;
      }
    }
  }

  /// Сколько обменов осталось как минимум (n минус число циклов).
  int get swapsLeft {
    final seen = List.filled(count, false);
    var cycles = 0;
    for (var i = 0; i < count; i++) {
      if (seen[i]) continue;
      cycles++;
      for (var j = i; !seen[j]; j = order[j]) {
        seen[j] = true;
      }
    }
    return count - cycles;
  }

  bool get solved =>
      [for (var i = 0; i < count; i++) order[i] == i].every((x) => x);
  bool inPlace(int position) => order[position] == position;

  /// Касание полосы: первая выделяется, вторая меняется с ней местами.
  void tap(int position) {
    if (solved || position < 0 || position >= count) return;
    final first = selected;
    if (first == null) {
      selected = position;
      return;
    }
    selected = null;
    if (first == position) return;
    final t = order[first];
    order[first] = order[position];
    order[position] = t;
    moves++;
  }

  /// Подсказка: ставит одну полосу на её место.
  bool hint() {
    for (var i = 0; i < count; i++) {
      if (order[i] == i) continue;
      final j = order.indexOf(i);
      order[j] = order[i];
      order[i] = i;
      selected = null;
      hints++;
      return true;
    }
    return false;
  }

  /// ★★★ — почти без лишних обменов и без подсказок.
  int get stars {
    if (!solved) return 0;
    final base = moves <= par + 1 ? 3 : (moves <= par + 4 ? 2 : 1);
    return math.max(1, base - hints);
  }

  ArcadeOutcome finish(WorldState w) {
    if (!solved) {
      return ArcadeOutcome(
        good: false,
        lines: [tr('Кадр так и остался нарезкой.', 'The frame stayed in strips.')],
        score: 0,
      );
    }
    final before = w.core[CoreStat.logic];
    w.core.add(CoreStat.logic, 0.5 + 0.5 * stars);
    final line =
        tr('Логика +${(w.core[CoreStat.logic] - before).toStringAsFixed(1)}', 'Logic +${(w.core[CoreStat.logic] - before).toStringAsFixed(1)}');
    w.addLog(tr('Кадр из журнала восстановлен. $line.', 'The log frame is restored. $line.'), LogKind.good);
    return ArcadeOutcome(
      good: true,
      lines: ['${'★' * stars}${'☆' * (3 - stars)}', line, tr('Обменов: $moves', 'Swaps: $moves')],
      score: stars * 100 + count * 10,
    );
  }
}

class CircuitPuzzle {
  final int size;
  int _mask;
  int moves = 0;
  int hints = 0;

  /// Самое короткое решение на старте — от него считаем звёзды.
  late final int par;

  CircuitPuzzle._(this.size, this._mask);

  /// Сколько нажатий в самом коротком решении по эпохе: 3, 4, 5, 6.
  static int minMovesFor(int hardness) => 3 + hardness.clamp(0, 3);

  factory CircuitPuzzle.generate(Rng rng, int hardness) {
    final size = hardness >= 2 ? 4 : 3;
    final need = minMovesFor(hardness);
    while (true) {
      final puzzle = CircuitPuzzle._(size, 0);
      final presses = rng.shuffled(List.generate(size * size, (i) => i));
      for (final index in presses.take(need + rng.nextInt(2))) {
        puzzle._mask ^= puzzle._switchMask(index);
      }
      // на поле 4×4 у одной картинки бывает несколько решений — берём
      // самое короткое; оно должно быть ровно в меру: need или need+1
      final best = puzzle.minimalPresses();
      if (best >= need && best <= need + 1) return puzzle..par = best;
    }
  }

  /// Для каждой картинки — самый короткий набор нажатий (маска).
  static final _bestPresses = <int, List<int>>{};

  List<int> get _table => _bestPresses.putIfAbsent(size, () {
    final cells = size * size;
    final count = List.filled(1 << cells, cells + 1);
    final best = List.filled(1 << cells, 0);
    final probe = CircuitPuzzle._(size, 0);
    final lit = List.filled(1 << cells, 0);
    count[0] = 0;
    for (var m = 1; m < 1 << cells; m++) {
      final low = m & -m;
      lit[m] = lit[m ^ low] ^ probe._switchMask(low.bitLength - 1);
      var presses = 0;
      for (var x = m; x != 0; x &= x - 1) {
        presses++;
      }
      if (presses < count[lit[m]]) {
        count[lit[m]] = presses;
        best[lit[m]] = m;
      }
    }
    return best;
  });

  /// Самое короткое решение для текущей картинки.
  int minimalPresses() {
    var n = 0;
    for (var x = _table[_mask]; x != 0; x &= x - 1) {
      n++;
    }
    return n;
  }

  /// Подсказка: какую лампу нажать (из самого короткого решения).
  int? hint() {
    final m = _table[_mask];
    if (m == 0) return null;
    hints++;
    return (m & -m).bitLength - 1;
  }

  int _switchMask(int index) {
    final row = index ~/ size;
    final col = index % size;
    return (1 << index) |
        (row > 0 ? 1 << (index - size) : 0) |
        (row < size - 1 ? 1 << (index + size) : 0) |
        (col > 0 ? 1 << (index - 1) : 0) |
        (col < size - 1 ? 1 << (index + 1) : 0);
  }

  bool lit(int index) => _mask & (1 << index) != 0;
  bool get solved => _mask == 0;
  int get remaining =>
      List.generate(size * size, lit).where((lit) => lit).length;

  void toggle(int index) {
    if (solved || index < 0 || index >= size * size) return;
    _mask ^= _switchMask(index);
    moves++;
  }

  /// ★★★ — не больше чем на 2 нажатия длиннее лучшего и без подсказок.
  int get stars {
    if (!solved) return 0;
    final base = moves <= par + 2 ? 3 : (moves <= par + 8 ? 2 : 1);
    return math.max(1, base - hints);
  }

  ArcadeOutcome finish(WorldState w) {
    if (!solved) {
      return ArcadeOutcome(
        good: false,
        lines: [tr('Контур остался активным.', 'The circuit stayed lit.')],
        score: 0,
      );
    }
    final reduction = math.min(w.hallucination, 2.0 + 2 * stars);
    w.hallucination -= reduction;
    final line = reduction < 0.05
        ? tr('Галлюцинаций и так нет', 'No hallucinations anyway')
        : tr('Галлюцинации −${reduction.toStringAsFixed(1)}', 'Hallucinations −${reduction.toStringAsFixed(1)}');
    w.addLog(tr('Контур погашен. $line.', 'Circuit switched off. $line.'), LogKind.good);
    return ArcadeOutcome(
      good: true,
      lines: ['${'★' * stars}${'☆' * (3 - stars)}', line, tr('Нажатий: $moves', 'Taps: $moves')],
      score: stars * 100 + size * 10,
    );
  }
}

class ProbePuzzle {
  static const size = 5;
  final int start;
  final int exit;
  final Set<int> walls;
  final List<int> samples;
  final int capacity;
  int position;
  int moves = 0;
  final collected = <int>{};

  ProbePuzzle._(this.start, this.exit, this.walls, this.samples, this.capacity)
    : position = start;

  factory ProbePuzzle.generate(Rng rng, int hardness) {
    final start = rng.pick([0, size - 1, size * (size - 1), size * size - 1]);
    final exit = size * size - 1 - start;
    final reserve = hardness >= 2 ? 2 : 4;
    for (var attempt = 0; attempt < 16; attempt++) {
      final cells = rng.shuffled([
        for (var i = 0; i < size * size; i++)
          if (i != start && i != exit) i,
      ]);
      final walls = cells.take(5 + hardness).toSet();
      final samples = cells.skip(walls.length).take(2).toList();
      final distance = _shortest(start, exit, walls, samples);
      if (distance != null && distance <= 14) {
        return ProbePuzzle._(start, exit, walls, samples, distance + reserve);
      }
    }
    final samples = [size * 2 + 2, (start + 2) % (size * size)];
    final distance = _shortest(start, exit, {}, samples)!;
    return ProbePuzzle._(start, exit, {}, samples, distance + reserve);
  }

  static Iterable<int> neighbors(int cell) sync* {
    if (cell >= size) yield cell - size;
    if (cell < size * (size - 1)) yield cell + size;
    if (cell % size > 0) yield cell - 1;
    if (cell % size < size - 1) yield cell + 1;
  }

  static int? _shortest(
    int start,
    int exit,
    Set<int> walls,
    List<int> samples,
  ) {
    final visits = <(int, int)>{(start, 0)};
    final queue = Queue.of([(start, 0, 0)]);
    final all = (1 << samples.length) - 1;
    while (queue.isNotEmpty) {
      final (cell, found, distance) = queue.removeFirst();
      if (cell == exit && found == all) return distance;
      for (final next in neighbors(cell)) {
        if (walls.contains(next)) continue;
        final index = samples.indexOf(next);
        final nextFound = index < 0 ? found : found | (1 << index);
        if (visits.add((next, nextFound))) {
          queue.add((next, nextFound, distance + 1));
        }
      }
    }
    return null;
  }

  int get battery => capacity - moves;
  bool get solved => position == exit && collected.length == samples.length;
  bool get over => solved || battery <= 0;

  bool canMove(int cell) =>
      !over && !walls.contains(cell) && neighbors(position).contains(cell);

  void move(int cell) {
    if (!canMove(cell)) return;
    position = cell;
    moves++;
    if (samples.contains(cell)) collected.add(cell);
  }

  ArcadeOutcome finish(WorldState w) {
    if (!solved) {
      return ArcadeOutcome(
        good: false,
        lines: [tr('Доставлено образцов: 0 из ${samples.length}', 'Samples delivered: 0 of ${samples.length}')],
        score: 0,
      );
    }
    final data = 12 * eraScale(w.era);
    w.res.data += data;
    final line = tr('Данные +${data.round()}', 'Data +${data.round()}');
    w.addLog(tr('Зонд доставил оба образца. $line.', 'The probe delivered both samples. $line.'), LogKind.good);
    return ArcadeOutcome(
      good: true,
      lines: [line, tr('Остаток батареи: $battery', 'Battery left: $battery')],
      score: 100 + battery * 15,
    );
  }
}
