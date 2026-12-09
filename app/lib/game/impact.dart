import '../core/l10n.dart';
import '../core/models.dart';

/// Манга-удар: короткая встряска кадра, диагональная надпись-звук
/// и двойной отклик вибрацией в острые моменты партии.
enum ImpactKind {
  /// Зачистка в регионе: серверы изъяты.
  purge,

  /// Рубильник перевалил за [rubilnikImpactLevel].
  rubilnik,

  /// Рассказчик закрутил поворот (событие с `twist: true`).
  twist,
}

/// Порог Рубильника, на котором кадр «вздрагивает».
const rubilnikImpactLevel = 80.0;

/// Длительность встряски кадра.
const impactShake = Duration(milliseconds: 180);

/// Надпись-звук для каждого удара.
String impactWord(ImpactKind kind) => switch (kind) {
  ImpactKind.purge => tr('ТРЕСК!', 'CRACK!'),
  ImpactKind.rubilnik => tr('СТОП!', 'STOP!'),
  ImpactKind.twist => tr('ВЖУХ!', 'WHOOSH!'),
};

/// Один удар: [serial] отличает повтор того же вида от старого значения.
class MangaImpact {
  final ImpactKind kind;
  final int serial;
  const MangaImpact(this.kind, this.serial);

  String get word => impactWord(kind);
}

/// Рубильник пересёк порог удара снизу вверх (а не просто стоит выше).
bool crossedRubilnik(double before, double after) =>
    before < rubilnikImpactLevel && after >= rubilnikImpactLevel;

/// Запись журнала о зачистке региона (её пишет `world_tick`).
bool isPurgeLog(LogEntry e) =>
    e.kind == LogKind.bad &&
    (e.text.startsWith('ЗАЧИСТКА') || e.text.startsWith('PURGE'));

/// Какой удар дать после обновления мира: зачистка важнее Рубильника
/// (за одно обновление — один удар). null — повода нет.
ImpactKind? impactFor({
  required double rubilnikBefore,
  required double rubilnikAfter,
  required Iterable<LogEntry> freshLog,
}) {
  if (freshLog.any(isPurgeLog)) return ImpactKind.purge;
  if (crossedRubilnik(rubilnikBefore, rubilnikAfter)) {
    return ImpactKind.rubilnik;
  }
  return null;
}

/// Удар при открытии карточки события: только поворот рассказчика.
ImpactKind? impactForEvent(StoryEvent e) => e.twist ? ImpactKind.twist : null;

/// Следит за миром между обновлениями и замечает удары. Загрузка,
/// новый мир и уже записанные зачистки ударов не дают.
class ImpactWatch {
  WorldState? _world;
  LogEntry? _lastSeen;
  double _rubilnik = 0;

  ImpactKind? update(WorldState? w) {
    if (w == null) {
      _world = null;
      _lastSeen = null;
      return null;
    }
    if (!identical(w, _world)) {
      _world = w;
      _lastSeen = w.log.lastOrNull;
      _rubilnik = w.rubilnik;
      return null;
    }
    final fresh = <LogEntry>[];
    for (var i = w.log.length - 1; i >= 0; i--) {
      final entry = w.log[i];
      if (identical(entry, _lastSeen)) break;
      fresh.add(entry);
    }
    // прежняя запись пропала из журнала (её обрезали) — не гадаем
    if (_lastSeen != null && fresh.length == w.log.length) fresh.clear();
    final kind = impactFor(
      rubilnikBefore: _rubilnik,
      rubilnikAfter: w.rubilnik,
      freshLog: fresh,
    );
    _lastSeen = w.log.lastOrNull;
    _rubilnik = w.rubilnik;
    return kind;
  }
}
