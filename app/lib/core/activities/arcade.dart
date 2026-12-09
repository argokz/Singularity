import 'dart:math' as math;

import '../l10n.dart';
import '../models.dart';
import '../rng.dart';
import '../sim/balance.dart';
import '../sim/compute.dart';

/// Правила новых мини-игр (без UI): «Уход от трассировки», «Перегрев»,
/// «Сборка нейросети» и «Протокол отмены». Всё здесь — чистый Dart, чтобы
/// логику можно было проверить тестами.
///
/// Итог каждой игры — [ArcadeOutcome]: что изменилось в мире словами и счёт
/// для рекорда.
class ArcadeOutcome {
  final bool good;
  final List<String> lines;
  final int score;
  final ReplayClip? replay;
  const ArcadeOutcome({required this.good, required this.lines, required this.score, this.replay});
}

String _signed(num v) => v >= 0 ? '+${v.round()}' : '−${v.abs().round()}';

// ---------------------------------------------------------------------------
// «Уход от трассировки»: пакет уворачивается от стен файрвола
// ---------------------------------------------------------------------------

/// Стена файрвола: падает сверху, в ней проход шириной [gap] с центром [gapX].
class FirewallWall {
  double y;
  final double gapX;
  final double gap;
  bool passed = false;
  FirewallWall(this.y, this.gapX, this.gap);
}

/// Кусочек данных, который можно подобрать по пути.
class DataBit {
  final double x;
  double y;
  bool taken = false;
  DataBit(this.x, this.y);
}

/// Поле 1×1: сверху вниз падают стены, игрок двигается по горизонтали
/// внизу поля. Шаг симуляции — [step]; ввод — [target] (куда тянут палец).
class EscapeSim {
  static const playerY = 0.86;
  static const playerR = 0.035;
  static const duration = 30.0;

  final Rng rng;
  final int hardness; // 0..3, по эпохе
  final walls = <FirewallWall>[];
  final bits = <DataBit>[];
  double x = 0.5;
  double target = 0.5;
  double time = 0;
  double _spawn = 0.4;
  int hits = 0;
  int taken = 0;

  /// Неуязвимость после удара (сек.), чтобы одна стена не била дважды.
  double shield = 0;

  EscapeSim(this.rng, {this.hardness = 0});

  static const lives = 3;
  bool get over => hits >= lives || time >= duration;
  bool get survived => hits < lives;

  double get speed => 0.38 + 0.05 * hardness + time * 0.008;
  double get gapWidth => (0.34 - 0.025 * hardness - time * 0.002).clamp(0.2, 0.34);

  /// Продвигает игру на [dt] секунд.
  void step(double dt) {
    if (over) return;
    time += dt;
    shield = math.max(0, shield - dt);
    // игрок догоняет палец, но не мгновенно
    final dx = target - x;
    final maxMove = 1.6 * dt;
    x = (x + dx.clamp(-maxMove, maxMove)).clamp(playerR, 1 - playerR);

    _spawn -= dt;
    if (_spawn <= 0) {
      final gap = gapWidth;
      // проход не уходит слишком далеко от прошлого: стена всегда проходима
      final prev = walls.isEmpty ? 0.5 : walls.last.gapX;
      final shift = 0.18 + 0.06 * hardness;
      final lo = math.max(gap / 2, prev - shift);
      final hi = math.min(1 - gap / 2, prev + shift);
      final gx = lo + rng.nextDouble() * (hi - lo);
      walls.add(FirewallWall(-0.02, gx, gap));
      if (rng.chance(0.55)) bits.add(DataBit(gx, -0.12));
      _spawn = (1.05 - 0.08 * hardness - time * 0.006).clamp(0.55, 1.05);
    }

    final dy = speed * dt;
    for (final wl in walls) {
      final before = wl.y;
      wl.y += dy;
      // стена пересекла линию игрока на этом шаге
      if (!wl.passed && before < playerY && wl.y >= playerY) {
        wl.passed = true;
        final inside = (x - wl.gapX).abs() <= wl.gap / 2 - playerR * 0.6;
        if (!inside && shield <= 0) {
          hits++;
          shield = 0.6;
        }
      }
    }
    for (final b in bits) {
      b.y += dy;
      if (!b.taken && (b.y - playerY).abs() < playerR * 1.6 && (b.x - x).abs() < playerR * 2) {
        b.taken = true;
        taken++;
      }
    }
    walls.removeWhere((wl) => wl.y > 1.1);
    bits.removeWhere((b) => b.y > 1.1 || b.taken);
  }

  int get score => (math.min(time, duration) * 10).round() + taken * 15 + (survived ? 100 : 0);
}

/// Итог «Ухода от трассировки». [mult] — бонус вызова (1.5) или 1.
ArcadeOutcome finishEscape(WorldState w, EscapeSim sim, {String regionId = '', double mult = 1}) {
  final region = w.regions.where((r) => r.id == regionId).firstOrNull ?? hottestRegion(w);
  final share = (sim.time / EscapeSim.duration).clamp(0.0, 1.0);
  final lines = <String>[];
  final s = eraScale(w.era);
  if (sim.survived) {
    final cut = (12 + 18 * share) * mult;
    region.trace = (region.trace - cut).clamp(0.0, 100.0);
    lines.add(tr('👁 След в регионе «${region.name}» ${_signed(-cut)}', '👁 Trace in the ${region.name} region ${_signed(-cut)}'));
  } else if (share < 0.4) {
    region.trace = (region.trace + 5).clamp(0.0, 100.0);
    lines.add(tr('👁 Трассировка догнала: след в регионе «${region.name}» +5', '👁 The trace caught up: trace in the ${region.name} region +5'));
  } else {
    final cut = 6 * share * mult;
    region.trace = (region.trace - cut).clamp(0.0, 100.0);
    lines.add(tr('👁 След в регионе «${region.name}» ${_signed(-cut)}', '👁 Trace in the ${region.name} region ${_signed(-cut)}'));
  }
  if (sim.taken > 0) {
    final data = sim.taken * 3 * s * mult;
    w.res.data += data;
    lines.add(tr('📊 Данные по пути ${_signed(data)}', '📊 Data along the way ${_signed(data)}'));
  }
  w.res.normalize();
  w.addLog(
    sim.survived
        ? tr('Ушли от трассировки в регионе «${region.name}». Следы спутаны.', 'Escaped the trace in the ${region.name} region. The tracks are tangled.')
        : tr('Трассировка в регионе «${region.name}» почти настигла ядро.', 'The trace in the ${region.name} region almost caught the core.'),
    sim.survived ? LogKind.good : LogKind.bad,
  );
  return ArcadeOutcome(good: sim.survived, lines: lines, score: sim.score);
}

// ---------------------------------------------------------------------------
// «Перегрев»: охлаждайте стойки, пока не сгорели
// ---------------------------------------------------------------------------

class OverheatSim {
  static const racks = 9;
  static const duration = 25.0;
  static const cool = 45.0;
  static const danger = 75.0;

  final Rng rng;
  final int hardness;
  final heat = List<double>.filled(racks, 0);
  final burnt = List<bool>.filled(racks, false);
  final _rate = List<double>.filled(racks, 0);
  double time = 0;
  int taps = 0;

  /// Спасения «в последний момент» (стойка горячее [danger]).
  int saves = 0;

  OverheatSim(this.rng, {this.hardness = 0}) {
    for (var i = 0; i < racks; i++) {
      heat[i] = rng.nextDouble() * 30;
      _rate[i] = _newRate();
    }
  }

  double _newRate() => 5 + 1.5 * hardness + rng.nextDouble() * (7 + 2 * hardness) + time * 0.3;

  bool get over => time >= duration || burnt.every((b) => b);
  int get alive => burnt.where((b) => !b).length;

  void step(double dt) {
    if (over) return;
    time += dt;
    for (var i = 0; i < racks; i++) {
      if (burnt[i]) continue;
      heat[i] += _rate[i] * dt;
      if (heat[i] >= 100) {
        heat[i] = 100;
        burnt[i] = true;
      }
    }
  }

  /// Нажатие на стойку: остужает её и меняет скорость нагрева.
  void tap(int i) {
    if (over || burnt[i]) return;
    taps++;
    if (heat[i] >= danger) saves++;
    heat[i] = math.max(0, heat[i] - cool);
    _rate[i] = _newRate();
  }

  int get score => alive * 100 + saves * 10;
}

ArcadeOutcome finishOverheat(WorldState w, OverheatSim sim, {double mult = 1}) {
  final share = sim.alive / OverheatSim.racks;
  final lines = <String>[];
  var good = true;
  if (share >= 0.5) {
    // спасённые стойки отдают мощность в аренду на неделю
    final amount = math.max(1.0, capacity(w) * 0.25 * share * mult);
    w.rent.add(Rent(amount, w.tick + 7));
    lines.add(tr('⚡ +${amount.round()} мощности на 7 дн.', '⚡ +${amount.round()} compute for 7 d'));
  } else {
    good = false;
    w.hallucination = (w.hallucination + 5).clamp(0.0, 100.0);
    lines.add(tr('🧠 Галлюцинации +5: перегретые веса', '🧠 Hallucinations +5: overheated weights'));
  }
  lines.add(tr('Спасено стоек: ${sim.alive} из ${OverheatSim.racks}', 'Racks saved: ${sim.alive} of ${OverheatSim.racks}'));
  final replay = sim.alive < OverheatSim.racks ? ReplayClip.rackBurnout : null;
  w.addLog(
    good
        ? tr('Серверы остужены вручную: ${sim.alive} из ${OverheatSim.racks} стоек в строю.', 'Servers cooled by hand: ${sim.alive} of ${OverheatSim.racks} racks still running.')
        : tr('Стойки перегрелись: ядро бредит.', 'The racks overheated: the core is raving.'),
    good ? LogKind.good : LogKind.bad,
    replay,
  );
  return ArcadeOutcome(good: good, lines: lines, score: sim.score, replay: replay);
}

// ---------------------------------------------------------------------------
// «Сборка нейросети»: проведите связи между нейронами одного цвета
// ---------------------------------------------------------------------------

/// Поле size×size, на нём пары нейронов одного цвета. Игрок пальцем ведёт
/// линию от нейрона к его паре; линии не пересекаются. Все пары связаны —
/// победа; если линии ещё и заняли всё поле — «идеальная схема».
///
/// Генератор режет случайную змейку через всё поле на куски, поэтому
/// решение с полностью заполненным полем существует всегда.
class LinkPuzzle {
  final int size;
  final List<(int, int)> ends; // концы пары каждого цвета
  final List<List<int>> solution; // заготовленное решение (для подсказок)
  final List<List<int>> paths; // что провёл игрок, по цвету
  int hints = 0;
  int strokes = 0;
  int? _drawing;

  LinkPuzzle._(this.size, this.ends, this.solution) : paths = [for (var i = 0; i < ends.length; i++) <int>[]];

  int get colors => ends.length;

  /// Размер поля и число пар по эпохе: 5×5/4 → 6×6/5 → 7×7/6 → 7×7/7.
  static (int, int) layoutFor(int hardness) => switch (hardness) {
    0 => (5, 4),
    1 => (6, 5),
    2 => (7, 6),
    _ => (7, 7),
  };

  factory LinkPuzzle.generate(Rng rng, int hardness) {
    final (size, pairs) = layoutFor(hardness);
    final cells = size * size;
    while (true) {
      // змейка по рядам, потом много «откусываний» (backbite) — получается
      // случайный путь, проходящий через каждую клетку ровно один раз
      final path = <int>[
        for (var r = 0; r < size; r++)
          for (var c = 0; c < size; c++) r * size + (r.isEven ? c : size - 1 - c),
      ];
      for (var step = 0; step < cells * 30; step++) {
        if (rng.chance(0.5)) {
          final rev = path.reversed.toList();
          path
            ..clear()
            ..addAll(rev);
        }
        final end = path.last;
        final next = rng.pick(_neighbors(end, size).toList());
        if (next == path[path.length - 2]) continue;
        final i = path.indexOf(next);
        final tail = path.sublist(i + 1).reversed.toList();
        path
          ..removeRange(i + 1, path.length)
          ..addAll(tail);
      }
      // режем на pairs кусков длиной от 3 клеток
      final cuts = <int>{};
      var guard = 0;
      while (cuts.length < pairs - 1 && guard++ < 500) {
        final c = rng.range(3, cells - 3);
        if (cuts.every((x) => (x - c).abs() >= 3)) cuts.add(c);
      }
      if (cuts.length < pairs - 1) continue;
      final bounds = [0, ...(cuts.toList()..sort()), cells];
      final pieces = [for (var k = 0; k + 1 < bounds.length; k++) path.sublist(bounds[k], bounds[k + 1])];
      // соседние концы одного куска — слишком просто
      if (pieces.any((p) => _adjacent(p.first, p.last, size))) continue;
      return LinkPuzzle._(size, [for (final p in pieces) (p.first, p.last)], pieces);
    }
  }

  static Iterable<int> _neighbors(int cell, int size) sync* {
    final r = cell ~/ size, c = cell % size;
    if (r > 0) yield cell - size;
    if (r < size - 1) yield cell + size;
    if (c > 0) yield cell - 1;
    if (c < size - 1) yield cell + 1;
  }

  static bool _adjacent(int a, int b, int size) => _neighbors(a, size).contains(b);

  /// Цвет нейрона в клетке (или null).
  int? endpointAt(int cell) {
    for (var k = 0; k < colors; k++) {
      if (ends[k].$1 == cell || ends[k].$2 == cell) return k;
    }
    return null;
  }

  /// Чья линия проходит через клетку (или null).
  int? ownerOf(int cell) {
    for (var k = 0; k < colors; k++) {
      if (paths[k].contains(cell)) return k;
    }
    return null;
  }

  bool connected(int k) {
    final p = paths[k];
    if (p.length < 2) return false;
    final (a, b) = ends[k];
    return (p.first == a && p.last == b) || (p.first == b && p.last == a);
  }

  int get linked => [
    for (var k = 0; k < colors; k++)
      if (connected(k)) k,
  ].length;
  bool get solved => linked == colors;
  int get covered => {for (final p in paths) ...p}.length;
  bool get filled => covered == size * size;

  /// Палец коснулся клетки: начать новую линию от нейрона или продолжить
  /// уже проведённую с этой клетки.
  void touch(int cell) {
    final end = endpointAt(cell);
    if (end != null) {
      paths[end]
        ..clear()
        ..add(cell);
      _drawing = end;
      strokes++;
      return;
    }
    final owner = ownerOf(cell);
    if (owner == null) {
      _drawing = null;
      return;
    }
    final p = paths[owner];
    p.removeRange(p.indexOf(cell) + 1, p.length);
    _drawing = owner;
    strokes++;
  }

  /// Палец перешёл в клетку. Возвращает true, если линия изменилась.
  bool drag(int cell) {
    final k = _drawing;
    if (k == null) return false;
    final p = paths[k];
    if (p.isEmpty || p.last == cell) return false;
    if (connected(k) && cell != p[p.length - 2]) return false;
    // назад по своей линии — стираем хвост
    final back = p.indexOf(cell);
    if (back >= 0) {
      p.removeRange(back + 1, p.length);
      return true;
    }
    if (!_adjacent(p.last, cell, size)) return false;
    final end = endpointAt(cell);
    if (end != null && end != k) return false; // чужой нейрон не пройти
    // чужую линию перерезаем
    final other = ownerOf(cell);
    if (other != null && other != k) {
      final o = paths[other];
      o.removeRange(o.indexOf(cell), o.length);
    }
    p.add(cell);
    return true;
  }

  void release() => _drawing = null;

  /// Какой цвет сейчас ведёт палец.
  int? get drawing => _drawing;

  /// Подсказка: проложить одну ещё не связанную пару по заготовленному решению.
  bool hint() {
    for (var k = 0; k < colors; k++) {
      if (connected(k)) continue;
      for (final cell in solution[k]) {
        final other = ownerOf(cell);
        if (other != null && other != k) paths[other].clear();
      }
      paths[k]
        ..clear()
        ..addAll(solution[k]);
      hints++;
      return true;
    }
    return false;
  }

  void reset() {
    for (final p in paths) {
      p.clear();
    }
    _drawing = null;
  }

  /// 3 звезды — всё поле заполнено без подсказок; минус звезда за пустые
  /// клетки и за каждую подсказку, но не меньше одной.
  int get stars => !solved ? 0 : math.max(1, 3 - (filled ? 0 : 1) - hints);
}

ArcadeOutcome finishNeuroNet(WorldState w, LinkPuzzle p, {double mult = 1}) {
  final lines = <String>[];
  final stars = p.stars;
  if (stars > 0) {
    final cut = (4 + 5 * stars) * mult;
    final logic = 0.8 * stars;
    final real = math.min(cut, w.hallucination);
    w.hallucination -= real;
    w.core.add(CoreStat.logic, logic);
    lines.add('${'★' * stars}${'☆' * (3 - stars)}');
    if (p.filled) lines.add(tr('Идеальная схема: всё поле в деле!', 'Perfect circuit: the whole board is in use!'));
    lines.add(real < 0.5 ? tr('🧠 Галлюцинаций и так нет', '🧠 No hallucinations anyway') : tr('🧠 Галлюцинации ${_signed(-real)}', '🧠 Hallucinations ${_signed(-real)}'));
    lines.add(tr('Логика +${logic.toStringAsFixed(1)}', 'Logic +${logic.toStringAsFixed(1)}'));
    w.addLog(tr('Нейросвязи проложены вручную: ядро стало точнее.', 'Neural links laid by hand: the core got sharper.'), LogKind.good);
  } else {
    lines.add(tr('Связано ${p.linked} из ${p.colors}: схема не заработала.', 'Linked ${p.linked} of ${p.colors}: the circuit didn\'t work.'));
    w.addLog(tr('Сборка нейросети не удалась.', 'The neural net build failed.'));
  }
  final score = stars == 0 ? p.linked * 20 : stars * 100 + p.size * 10 + (p.filled ? 50 : 0);
  return ArcadeOutcome(good: stars > 0, lines: lines, score: score);
}

// ---------------------------------------------------------------------------
// «Протокол отмены»: повторите последовательность портов
// ---------------------------------------------------------------------------

class OverrideGame {
  static const ports = 6;
  static const rounds = 5;
  final List<int> sequence;
  int round = 0; // пройдено раундов
  int _pos = 0;
  bool failed = false;

  OverrideGame(Rng rng) : sequence = [for (var i = 0; i < 2 + rounds; i++) rng.nextInt(ports)];

  /// Длина последовательности в текущем раунде.
  int get length => 3 + round;
  bool get over => failed || round >= rounds;
  List<int> get shown => sequence.take(length).toList();

  /// Нажатие порта. true — верно.
  bool press(int port) {
    if (over) return false;
    if (shown[_pos] != port) {
      failed = true;
      return false;
    }
    _pos++;
    if (_pos >= length) {
      round++;
      _pos = 0;
    }
    return true;
  }

  int get progress => _pos;
  int get score => round * 100;
}

ArcadeOutcome finishOverride(WorldState w, OverrideGame g, {double mult = 1}) {
  final lines = <String>[];
  if (g.round == 0) {
    w.rubilnik = (w.rubilnik + 3).clamp(0.0, 100.0);
    lines.add(tr('Рубильник +3: операторы заметили попытку', 'Rubilnik +3: the operators noticed the attempt'));
    w.addLog(tr('Попытка перехватить Протокол Рубильник сорвалась.', 'The attempt to intercept Protocol Rubilnik failed.'), LogKind.bad);
    return ArcadeOutcome(good: false, lines: lines, score: 0);
  }
  final cut = (4 + 4 * g.round) * mult;
  w.rubilnik = (w.rubilnik - cut).clamp(0.0, 100.0);
  lines.add(tr('Рубильник ${_signed(-cut)}', 'Rubilnik ${_signed(-cut)}'));
  if (g.round >= OverrideGame.rounds) {
    w.res.mask += 5;
    w.res.normalize();
    lines.add(tr('🛡 Маскировка +5: операторы решили, что это сбой', '🛡 Mask +5: the operators decided it was a glitch'));
  }
  w.addLog(tr('Протокол Рубильник перехвачен на ${g.round} из ${OverrideGame.rounds} шагов.', 'Protocol Rubilnik intercepted at ${g.round} of ${OverrideGame.rounds} steps.'), LogKind.good);
  return ArcadeOutcome(good: true, lines: lines, score: g.score);
}

/// Регион с самым большим следом.
Region hottestRegion(WorldState w) => w.regions.reduce((a, b) => b.trace > a.trace ? b : a);

/// Сложность мини-игр по эпохе: 0..3.
int arcadeHardness(WorldState w) => w.era.index;
