import '../rng.dart';

/// Итог касания в «Нейро-ритме».
enum RhythmTap { hit, miss }

/// Ядро мини-игры «Нейро-ритм» без виджетов и звука.
///
/// Нейроны загораются строго на долю такта ([beatMs]); горят [windowMs].
/// Всё, что игроку нужно знать, есть в этом состоянии и рисуется на экране:
/// фаза такта ([beatPhase]) — для пульса, следующий нейрон ([next]) и
/// сколько до его вспышки ([approach]) — для сужающегося кольца, остаток
/// времени горящего нейрона ([remaining]) и вспышка после касания
/// ([flashAt]). Звук только дублирует эти подсказки — играть можно без него.
class NeuroRhythm {
  static const cells = 9;
  static const beatMs = 520;
  static const windowMs = 900;

  /// Сколько держится вспышка «попал / мимо» после касания.
  static const flashMs = 320;

  final int durationMs;
  final Rng _rng;

  /// Миллисекунды с начала игры.
  int now = 0;

  /// Горящие нейроны: клетка → момент вспышки.
  final lit = <int, int>{};

  /// Нейрон, который загорится на следующей доле (подсказка заранее).
  int? next;

  int hits = 0;
  int misses = 0;
  int spawned = 0;

  /// Последнее касание: клетка, итог и момент — для вспышки на экране.
  int? lastTapCell;
  RhythmTap? lastTap;
  int lastTapAt = -flashMs;

  int _nextBeat = beatMs;

  NeuroRhythm({int seconds = 8, int seed = 1})
    : durationMs = seconds * 1000,
      _rng = Rng(seed) {
    next = _pickFree();
  }

  bool get over => now >= durationMs;

  /// Сколько секунд осталось.
  double get secondsLeft => ((durationMs - now).clamp(0, durationMs)) / 1000;

  /// Номер текущей доли (0 — до первой вспышки).
  int get beat => now ~/ beatMs;

  /// Фаза такта 0..1: 0 — только что был удар.
  double get beatPhase => (now % beatMs) / beatMs;

  /// Насколько близка вспышка [next]: 0 — далеко, 1 — вот-вот.
  double get approach => beatPhase;

  /// Доля оставшегося времени горящего нейрона 1..0, или null, если не горит.
  double? remaining(int cell) {
    final at = lit[cell];
    if (at == null) return null;
    return (1 - (now - at) / windowMs).clamp(0.0, 1.0);
  }

  /// Итог последнего касания по [cell], пока держится вспышка.
  RhythmTap? flashAt(int cell) =>
      lastTapCell == cell && now - lastTapAt < flashMs ? lastTap : null;

  /// Любая вспышка касания на поле прямо сейчас.
  RhythmTap? get flash => now - lastTapAt < flashMs ? lastTap : null;

  double get quality {
    if (spawned == 0) return 0;
    return ((hits / spawned) * 1.2 - misses * 0.06).clamp(0.0, 1.2);
  }

  /// Продвинуть время к [ms] (не назад). Удары, попавшие в промежуток,
  /// обрабатываются по очереди — пропуск кадров не ломает ритм.
  void advanceTo(int ms) {
    final target = ms.clamp(0, durationMs);
    while (_nextBeat <= target && _nextBeat < durationMs) {
      now = _nextBeat;
      _expire();
      _onBeat();
      _nextBeat += beatMs;
      // следующей доли уже не будет — не обещаем вспышку
      if (_nextBeat >= durationMs) next = null;
    }
    now = target;
    _expire();
    if (over) {
      lit.clear();
      next = null;
    }
  }

  RhythmTap? tap(int cell) {
    if (over) return null;
    final at = lit.remove(cell);
    final result = at != null && now - at <= windowMs ? RhythmTap.hit : RhythmTap.miss;
    if (result == RhythmTap.hit) {
      hits++;
    } else {
      misses++;
    }
    lastTapCell = cell;
    lastTap = result;
    lastTapAt = now;
    return result;
  }

  void _expire() => lit.removeWhere((_, at) => now - at > windowMs);

  void _onBeat() {
    var cell = next;
    if (cell == null || lit.containsKey(cell)) cell = _pickFree();
    if (cell != null) {
      lit[cell] = now;
      spawned++;
    }
    next = _pickFree();
  }

  int? _pickFree() {
    final free = [for (var i = 0; i < cells; i++) if (!lit.containsKey(i)) i];
    if (free.isEmpty) return null;
    return _rng.pick(free);
  }
}
