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

  const PlayWindow(
      {required this.weekdays,
      required this.startMinute,
      required this.endMinute});

  bool get isValid =>
      weekdays.isNotEmpty &&
      startMinute >= 0 &&
      endMinute <= 24 * 60 &&
      endMinute > startMinute;

  Map<String, dynamic> toJson() =>
      {'d': weekdays.toList()..sort(), 's': startMinute, 'e': endMinute};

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
    PlayWindow(weekdays: {1, 2, 3, 4, 5, 6, 7}, startMinute: 18 * 60, endMinute: 20 * 60),
  ]);

  List<PlayWindow> get valid => windows.where((w) => w.isValid).toList();

  bool isActiveAt(DateTime t) {
    final minute = t.hour * 60 + t.minute;
    return valid.any((w) =>
        w.weekdays.contains(t.weekday) &&
        minute >= w.startMinute &&
        minute < w.endMinute);
  }

  /// Сколько активных минут между двумя моментами (локальное время).
  double activeMinutesBetween(DateTime from, DateTime to) {
    if (!to.isAfter(from)) return 0;
    var total = 0.0;
    var day = DateTime(from.year, from.month, from.day);
    final lastDay = DateTime(to.year, to.month, to.day);
    var guard = 0;
    while (!day.isAfter(lastDay) && guard++ < 4000) {
      for (final w in valid) {
        if (!w.weekdays.contains(day.weekday)) continue;
        final ws = DateTime(day.year, day.month, day.day, 0, w.startMinute);
        final we = DateTime(day.year, day.month, day.day, 0, w.endMinute);
        final s = ws.isAfter(from) ? ws : from;
        final e = we.isBefore(to) ? we : to;
        if (e.isAfter(s)) total += e.difference(s).inMilliseconds / 60000.0;
      }
      day = DateTime(day.year, day.month, day.day + 1);
    }
    return total;
  }

  /// Начало ближайшего активного окна после [t] (или сам [t], если активно).
  DateTime? nextActiveStart(DateTime t) {
    if (isActiveAt(t)) return t;
    DateTime? best;
    for (var d = 0; d < 8; d++) {
      final day = DateTime(t.year, t.month, t.day + d);
      for (final w in valid) {
        if (!w.weekdays.contains(day.weekday)) continue;
        final ws = DateTime(day.year, day.month, day.day, 0, w.startMinute);
        if (ws.isAfter(t) && (best == null || ws.isBefore(best))) best = ws;
      }
      if (best != null) return best;
    }
    return best;
  }

  /// Реальный момент, когда пройдёт [minutes] активных минут, начиная с [from].
  DateTime? addActiveMinutes(DateTime from, double minutes) {
    var cursor = from;
    var left = minutes;
    for (var guard = 0; guard < 64; guard++) {
      final start = nextActiveStart(cursor);
      if (start == null) return null;
      final w = valid.firstWhere((w) {
        final m = start.hour * 60 + start.minute;
        return w.weekdays.contains(start.weekday) &&
            m >= w.startMinute &&
            m < w.endMinute;
      });
      final end = DateTime(start.year, start.month, start.day, 0, w.endMinute);
      final avail = end.difference(start).inMilliseconds / 60000.0;
      if (avail >= left) {
        return start.add(Duration(milliseconds: (left * 60000).round()));
      }
      left -= avail;
      cursor = end;
    }
    return null;
  }

  Map<String, dynamic> toJson() =>
      {'windows': windows.map((w) => w.toJson()).toList()};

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
SyncReport syncWorld(WorldState w, PlaySchedule schedule, DateTime now,
    {int maxTicks = 2000, void Function(WorldState w)? onEventDue}) {
  final nowMs = now.millisecondsSinceEpoch;
  if (w.lastSyncMs == 0 || nowMs <= w.lastSyncMs) {
    w.lastSyncMs = math.max(w.lastSyncMs, nowMs);
    return const SyncReport(0, 0);
  }
  final from = DateTime.fromMillisecondsSinceEpoch(w.lastSyncMs);
  var budget = schedule.activeMinutesBetween(from, now);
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
    final expired =
        w.pending.where((p) => p.minutesLeft <= 1e-9).map((p) => p.event.id).toList();
    for (final id in expired) {
      resolveDecision(w, id, 0, timedOut: true);
      timedOut++;
    }

    w.activeMinutesCarry += step;
    budget -= step;
    if (w.activeMinutesCarry >= tickMinutes - 1e-9) {
      w.activeMinutesCarry = 0;
      advanceTick(w);
      ticks++;
      if (onEventDue != null) {
        var guard = 0;
        while (w.eventsDue > 0 && w.isAlive && guard++ < 4) {
          final before = w.eventsDue;
          onEventDue(w);
          if (w.eventsDue >= before) break;
        }
      }
    }
  }
  return SyncReport(ticks, timedOut);
}
