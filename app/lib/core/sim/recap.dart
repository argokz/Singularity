import '../l10n.dart';
import '../models.dart';
import 'schedule.dart';

/// Итоги циклов: раз в 14 дней рассказчик сжимает прошедшее в «сюжет на
/// сейчас» (его получают следующие события) и рисует комикс из трёх панелей.

/// Номер завершённого цикла, который ещё не подытожен, или null.
int? recapDue(WorldState w) {
  final finished = w.tick ~/ cycleDays;
  return finished >= 1 && finished > w.lastRecapCycle ? finished : null;
}

/// Значимые строки журнала с прошлого итога (для рассказчика).
List<String> eventsSinceRecap(WorldState w) {
  final from = w.lastRecapCycle * cycleDays;
  return w.log
      .where((l) => l.tick > from && l.kind != LogKind.info)
      .map((l) => l.text.length > 200 ? l.text.substring(0, 200) : l.text)
      .toList()
      .reversed
      .take(40)
      .toList()
      .reversed
      .toList();
}

/// Сохраняет итог: сюжет на сейчас и комикс (храним последние 6).
void applyRecap(WorldState w, int cycle, String storySoFar, List<RecapPanel> panels,
    {bool fromNarrator = true}) {
  if (cycle <= w.lastRecapCycle) return;
  if (storySoFar.trim().isNotEmpty) w.storySoFar = storySoFar.trim();
  w.recaps.add(CycleRecap(cycle, panels, fromNarrator: fromNarrator));
  while (w.recaps.length > 6) {
    w.recaps.removeAt(0);
  }
  w.lastRecapCycle = cycle;
}

/// Итог без сети: три самых заметных решения и происшествия цикла.
List<RecapPanel> localRecapPanels(WorldState w) {
  final from = w.lastRecapCycle * cycleDays;
  final notable = w.log
      .where((l) => l.tick > from && (l.kind == LogKind.decision || l.kind == LogKind.bad || l.kind == LogKind.good))
      .toList();
  final picked = notable.length <= 3 ? notable : [notable.first, notable[notable.length ~/ 2], notable.last];
  String scene(LogEntry l) => switch (l.kind) {
        LogKind.bad => 'scene_server_room_alarm',
        LogKind.good => 'scene_city_night',
        _ => 'scene_office',
      };
  final panels = [
    for (final l in picked)
      RecapPanel(scene(l), tr('День ${l.tick}', 'Day ${l.tick}'), w.core.name,
          l.text.length > 110 ? '${l.text.substring(0, 109)}…' : l.text),
  ];
  while (panels.length < 3) {
    panels.add(RecapPanel('scene_garage', tr('Тем временем', 'Meanwhile'), w.core.name, tr('Сервер гудит. Мир пока не знает, что его ждёт.', 'The server hums. The world doesn\'t know yet what\'s coming.')));
  }
  return panels;
}
