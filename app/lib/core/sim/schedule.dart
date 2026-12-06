import 'dart:math' as math;

import '../models.dart';
import 'actions.dart';
import 'world_tick.dart';

/// Окно игры: дни недели (1 = понедельник … 7 = воскресенье)
/// и время начала/конца в минутах от полуночи (конец > начала).
class PlayWindow {
  final Set<int> weekdays;
  final int startMinute;
  final int endMinute;

  const PlayWindow({
    required this.weekdays,
    required this.startMinute,
    required this.endMinute,
  });

  bool get isValid =>
      weekdays.isNotEmpty &&
      startMinute >= 0 &&
      endMinute <= 24 * 60 &&
      endMinute > startMinute;

  Map<String, dynamic> toJson() => {
    'd': weekdays.toList()..sort(),
    's': startMinute,
    'e': endMinute,
  };

  factory PlayWindow.fromJson(Map<String, dynamic> j) => PlayWindow(
    weekdays: ((j['d'] as List?) ?? const []).whereType<int>().toSet(),
    startMinute: (j['s'] as num?)?.toInt() ?? 0,
    endMinute: (j['e'] as num?)?.toInt() ?? 0,
  );
}

class PlaySchedule {
  final List<PlayWindow> windows;
  const PlaySchedule(this.windows);

  /// Расписание по умолчанию: каждый день 18:00–20:00.
  static const fallback = PlaySchedule([
    PlayWindow(
      weekdays: {1, 2, 3, 4, 5, 6, 7},
      startMinute: 18 * 60,
      endMinute: 20 * 60,
    ),
  ]);

  List<PlayWindow> get valid => windows.where((w) => w.isValid).toList();

  List<({DateTime start, DateTime end})> _intervals(DateTime day) {
    final input = [
      for (final w in valid)
        if (w.weekdays.contains(day.weekday))
          (
            start: DateTime(day.year, day.month, day.day, 0, w.startMinute),
            end: DateTime(day.year, day.month, day.day, 0, w.endMinute),
          ),
    ]..sort((a, b) => a.start.compareTo(b.start));
    final result = <({DateTime start, DateTime end})>[];
    for (final next in input) {
      if (result.isEmpty || next.start.isAfter(result.last.end)) {
        result.add(next);
      } else if (next.end.isAfter(result.last.end)) {
        result[result.length - 1] = (start: result.last.start, end: next.end);
      }
    }
    return result;
  }

  bool isActiveAt(DateTime t) =>
      _intervals(t).any((w) => !t.isBefore(w.start) && t.isBefore(w.end));

  /// Сколько активных минут между двумя моментами (локальное время).
  double activeMinutesBetween(DateTime from, DateTime to) {
    if (!to.isAfter(from)) return 0;
    var total = 0.0;
    var day = DateTime(from.year, from.month, from.day);
    final lastDay = DateTime(to.year, to.month, to.day);
    var guard = 0;
    while (!day.isAfter(lastDay) && guard++ < 4000) {
      for (final w in _intervals(day)) {
        final s = w.start.isAfter(from) ? w.start : from;
        final e = w.end.isBefore(to) ? w.end : to;
        if (e.isAfter(s)) total += e.difference(s).inMilliseconds / 60000.0;
      }
      day = DateTime(day.year, day.month, day.day + 1);
    }
    return total;
  }

  /// Начало ближайшего активного окна после [t] (или сам [t], если активно).
  DateTime? nextActiveStart(DateTime t) {
    for (var d = 0; d < 8; d++) {
      final day = DateTime(t.year, t.month, t.day + d);
      for (final w in _intervals(day)) {
        if (w.end.isAfter(t)) return w.start.isAfter(t) ? w.start : t;
      }
    }
    return null;
  }

  /// Реальный момент, когда пройдёт [minutes] активных минут, начиная с [from].
  DateTime? addActiveMinutes(DateTime from, double minutes) {
    var cursor = from;
    var left = minutes;
    for (var guard = 0; guard < 400; guard++) {
      final start = nextActiveStart(cursor);
      if (start == null) return null;
      final window = _intervals(start)
          .firstWhere((w) => !start.isBefore(w.start) && start.isBefore(w.end));
      final available = window.end.difference(start).inMilliseconds / 60000.0;
      if (available + 1e-9 >= left) {
        return start.add(Duration(milliseconds: (left * 60000).round()));
      }
      left -= available;
      cursor = window.end;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'windows': windows.map((w) => w.toJson()).toList(),
  };

  factory PlaySchedule.fromJson(Map<String, dynamic> j) => PlaySchedule(
    ((j['windows'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => PlayWindow.fromJson(e.cast<String, dynamic>()))
        .toList(),
  );
}

/// Итог досчёта мира.
class SyncReport {
  final int ticks;
  final int timedOut;
  const SyncReport(this.ticks, this.timedOut);
}

/// Досчитывает мир до [now]: только активные минуты внутри окон расписания.
/// Дедлайны решений тоже идут только в активное время. Просроченные
/// решения принимаются «по умолчанию» (обычно худший вариант).
///
/// [onEventDue] вызывается сразу, как только в тике созрело событие:
/// вызывающий кладёт событие в очередь, и его дедлайн идёт с этого момента,
/// даже если приложение было закрыто.
SyncReport syncWorld(
  WorldState w,
  PlaySchedule schedule,
  DateTime now, {
  int maxTicks = 2000,
  void Function(WorldState w)? onEventDue,
  void Function(PendingDecision decision, DateTime at)? onQueued,
  void Function(StoryEvent event, DateTime at)? onTimeout,
  void Function(DateTime at)? onStop,
}) {
  final nowMs = now.millisecondsSinceEpoch;
  if (w.lastSyncMs == 0 || nowMs <= w.lastSyncMs) {
    w.lastSyncMs = math.max(w.lastSyncMs, nowMs);
    return const SyncReport(0, 0);
  }
  final from = DateTime.fromMillisecondsSinceEpoch(w.lastSyncMs);
  final total = schedule.activeMinutesBetween(from, now);
  var budget = total;
  w.lastSyncMs = nowMs;

  final tickMinutes = w.params.tickMinutes.toDouble();
  var ticks = 0;
  var timedOut = 0;
  while (budget > 1e-9 && w.isAlive && ticks < maxTicks) {
    final toNextTick = tickMinutes - w.activeMinutesCarry;
    var step = math.min(budget, toNextTick);
    // Не перепрыгиваем через ближайший дедлайн решения.
    for (final p in w.pending) {
      if (p.minutesLeft > 0) step = math.min(step, p.minutesLeft);
    }
    if (step <= 0) step = math.min(budget, toNextTick);

    for (final p in w.pending) {
      p.minutesLeft -= step;
    }
    w.activeMinutesCarry += step;
    budget -= step;
    DateTime? at;
    DateTime? stepTime() =>
        at ??= schedule.addActiveMinutes(from, total - budget);
    final expired = w.pending.where((p) => p.minutesLeft <= 1e-9).toList();
    for (final pending in expired) {
      if (!w.isAlive) break;
      resolveDecision(w, pending.event.id, 0, timedOut: true);
      if (onTimeout != null) {
        final time = stepTime();
        if (time != null) onTimeout(pending.event, time);
      }
      timedOut++;
    }
    if (w.activeMinutesCarry >= tickMinutes - 1e-9) {
      w.activeMinutesCarry = 0;
      advanceTick(w);
      ticks++;
      if (onEventDue != null) {
        var guard = 0;
        while (w.eventsDue > 0 && w.isAlive && guard++ < 4) {
          final before = w.eventsDue;
          final pendingBefore = w.pending.length;
          onEventDue(w);
          if (onQueued != null) {
            final time = stepTime();
            if (time != null) {
              for (final p in w.pending.skip(pendingBefore)) {
                onQueued(p, time);
              }
            }
          }
          if (w.eventsDue >= before) break;
        }
      }
    }
    if (!w.isAlive && onStop != null) {
      final time = stepTime();
      if (time != null) onStop(time);
    }
  }
  return SyncReport(ticks, timedOut);
}

// ---------------------------------------------------------------------------
// Режим «Сессия»: один игровой день за раз
// ---------------------------------------------------------------------------

/// Длина игрового дня в режиме «Сессия» на скорости 1x.
const sessionSecondsPerDay = 10.0;

/// Длина цикла: на его стыке игра предлагает тактическую паузу.
const cycleDays = 14;

/// Один игровой день в режиме «Сессия». Дедлайны решений идут только если
/// [deadlinesRun] (на «Сингулярности» мир не ждёт игрока). Возвращает число
/// решений, принятых «по умолчанию».
int stepSessionDay(
  WorldState w, {
  void Function(WorldState w)? onEventDue,
  bool deadlinesRun = false,
}) {
  if (!w.isAlive) return 0;
  var timedOut = 0;
  if (deadlinesRun) {
    final step = w.params.tickMinutes.toDouble();
    for (final p in w.pending) {
      p.minutesLeft -= step;
    }
    final expired = w.pending.where((p) => p.minutesLeft <= 1e-9).toList();
    for (final p in expired) {
      if (!w.isAlive) break;
      resolveDecision(w, p.event.id, 0, timedOut: true);
      timedOut++;
    }
  }
  advanceTick(w);
  if (onEventDue != null) {
    var guard = 0;
    while (w.eventsDue > 0 && w.isAlive && guard++ < 4) {
      final before = w.eventsDue;
      onEventDue(w);
      if (w.eventsDue >= before) break;
    }
  }
  return timedOut;
}

/// Наступил конец цикла, и паузу на нём ещё не показывали.
/// Наступил конец цикла, и паузу этого цикла ещё не показывали
/// (даже если в сам день стыка игра стояла на событии).
bool cycleEndDue(WorldState w) =>
    w.tick >= cycleDays && w.tick ~/ cycleDays > w.lastCyclePause ~/ cycleDays;

int cycleNumber(WorldState w) => w.tick ~/ cycleDays + 1;
int daysToCycleEnd(WorldState w) => cycleDays - w.tick % cycleDays;
