/// Перемены мира на карте (эпизод ночного рейса 4): чем кончилось
/// «Дело агента», видно прямо на родном городе — маленькой иллюстрацией
/// с объяснением из памяти ядра. Тут же — метки, по которым статус на
/// карте читается без цвета: чей регион и открыто ли окно вызволения.
library;

import 'dart:math' as math;
import 'dart:ui';

import '../core/l10n.dart';
import '../core/models.dart';
import '../core/sim/core_memory.dart' show memoriesWith;
import '../core/sim/rescue.dart' show rescueDaysLeft;
import 'world_map.dart' show missionArcPoint, mapPins;

/// Как выглядит родной город после дела о ведомостях.
enum HomeMapState {
  /// Журнал сшили, остановку нашли: вечерний рейс ходит.
  litStop(
    'lit_stop',
    'Освещённая остановка',
    'Вечерний рейс ходит: остановку нашли.',
    'A lit bus stop',
    'The evening bus runs: the stop was found.',
  ),

  /// Отчёт приняли как есть: остановку закрыли, люди ждут зря.
  closedStop(
    'closed_stop',
    'Очередь у закрытой остановки',
    'Остановку потеряли в отчёте — люди ждут зря.',
    'A queue at a closed stop',
    'The stop got lost in the report — people wait in vain.',
  ),

  /// Водитель пришёл на слушания, горожане его слушают.
  hearing(
    'hearing',
    'Жители на слушаниях',
    'Водитель рассказал горожанам о пропавшей остановке.',
    'Residents at the hearing',
    'The driver told the townspeople about the missing stop.',
  );

  const HomeMapState(this.file, this._titleRu, this._captionRu, this._titleEn, this._captionEn);
  final String file;
  final String _titleRu;
  final String _captionRu;
  final String _titleEn;
  final String _captionEn;
  String get title => tr(_titleRu, _titleEn);
  String get caption => tr(_captionRu, _captionEn);

  String get asset => 'assets/art/map/$file.webp';
}

/// Состояние родного города на карте или null — дела ещё не было или
/// оно не решено (агент только вернулся).
HomeMapState? homeMapState(WorldState w) {
  final c = w.routeCase;
  if (c == null || w.regions.isEmpty) return null;
  return switch (c.status) {
    RouteCaseStatus.open => null,
    RouteCaseStatus.found => HomeMapState.litStop,
    RouteCaseStatus.accepted => switch (c.hearing) {
      RouteHearing.restored => HomeMapState.hearing,
      RouteHearing.kept => HomeMapState.closedStop,
      RouteHearing.none =>
        c.hearingDelivered ? HomeMapState.hearing : HomeMapState.closedStop,
    },
  };
}

/// Подпись к иллюстрации с учётом исхода слушаний.
String homeMapCaption(WorldState w, HomeMapState state) {
  final c = w.routeCase;
  if (c == null) return state.caption;
  final stop = c.missingStop.isEmpty
      ? ''
      : tr(' «${c.missingStop}»', ' "${c.missingStop}"');
  return switch (state) {
    HomeMapState.litStop => tr(
      'Остановка$stop снова светится: вечерний рейс ходит.',
      'The stop$stop is lit again: the evening bus runs.',
    ),
    HomeMapState.closedStop =>
      c.hearing == RouteHearing.kept
          ? tr(
              'Остановку$stop так и не вернули: люди ждут зря.',
              'The stop$stop was never restored: people wait in vain.',
            )
          : tr(
              'Остановки$stop нет в отчёте: люди ждут автобус зря.',
              'The stop$stop is missing from the report: people wait for a bus in vain.',
            ),
    HomeMapState.hearing =>
      c.hearing == RouteHearing.restored
          ? tr(
              'Жители отстояли остановку$stop на слушаниях.',
              'Residents defended the stop$stop at the hearing.',
            )
          : tr(
              'Водитель ${c.driverName} ${g(c.driverGender, 'пришёл', 'пришла')} '
                  'на слушания с ведомостью.',
              'Driver ${c.driverName} came to the hearing with the log sheet.',
            ),
  };
}

/// Почему город выглядит так: факты дела из памяти ядра (с днём),
/// по порядку. Если память уже вытеснила их — короткая сводка дела.
List<String> homeMapReasons(WorldState w) {
  final c = w.routeCase;
  if (c == null) return const [];
  final facts = memoriesWith(w, 'route_case')
    ..sort((a, b) => a.tick.compareTo(b.tick));
  if (facts.isNotEmpty) {
    return [
      for (final m in facts) tr('День ${m.tick}. ${m.text}', 'Day ${m.tick}. ${m.text}'),
    ];
  }
  final stop = c.missingStop.isEmpty
      ? tr('остановку', 'the stop')
      : tr('остановку «${c.missingStop}»', 'the stop "${c.missingStop}"');
  return [
    switch (c.status) {
      RouteCaseStatus.found => tr(
        '${c.agentName} ${g(c.agentGender, 'сшил', 'сшила')} журнал вечернего рейса и '
            '${g(c.agentGender, 'нашёл', 'нашла')} $stop.',
        '${c.agentName} stitched together the evening bus log and found $stop.',
      ),
      _ => tr(
        'Город принял отчёт о вечернем рейсе как есть и потерял $stop.',
        'The city accepted the evening bus report as is and lost $stop.',
      ),
    },
  ];
}

/// Насколько агент прошёл путь задания (0 — только вышел, 1 — на месте).
double missionProgress(WorldState w, Mission m) {
  final length = m.endTick - m.startTick;
  if (length <= 0) return 1;
  return ((w.tick - m.startTick) / length).clamp(0.0, 1.0);
}

/// Где на карте (в координатах [mapSize]) сейчас аватар агента: на дуге
/// задания от штаба до цели; задание дома — круг вокруг штаба.
Offset? agentMapPosition(WorldState w, Agent a) {
  final m = a.mission;
  if (m == null || w.regions.isEmpty) return null;
  final home = mapPins[w.regions.first.id];
  final pin = mapPins[m.regionId];
  if (home == null || pin == null) return null;
  final t = missionProgress(w, m);
  if (pin == home) {
    final angle = -math.pi / 2 + t * 2 * math.pi;
    return home + Offset(math.cos(angle) * 26, math.sin(angle) * 26);
  }
  return missionArcPoint(home, pin, t);
}

/// Видимый кружок точки региона на экране (dp) вместе с меткой владельца.
const mapPinDisc = 34.0;

/// Кружок точки региона [at] (в dp экрана): его метки на карте не закрывают.
Rect pinDisc(Offset at) =>
    Rect.fromCenter(center: at, width: mapPinDisc, height: mapPinDisc);

/// Куда поставить метку размера [size] у точки [anchor] (всё в dp экрана,
/// карта — [bounds]): перебираем места вокруг точки на расстоянии [gap] —
/// сначала справа и слева (или, с [aboveFirst], сверху и снизу) — и берём
/// то, что меньше всего закрывает [avoid]: кружки других точек и уже
/// поставленные метки. На узком телефоне точки стоят тесно, и плашка у
/// штаба иначе накрыла бы соседний регион — его нельзя было бы коснуться.
Rect placeMarker(
  Offset anchor,
  Size size,
  Size bounds,
  List<Rect> avoid, {
  double gap = 24,
  bool aboveFirst = false,
}) {
  final w = size.width;
  final h = size.height;
  final x = anchor.dx;
  final y = anchor.dy;
  final sides = [
    for (final left in [x + gap, x - gap - w])
      for (final top in [y - h / 2, y - h + gap / 2, y - gap / 2])
        Offset(left, top),
  ];
  final vertical = [
    for (final top in [y - gap - h, y + gap])
      for (final left in [x - w / 2, x - gap / 2, x - w + gap / 2])
        Offset(left, top),
  ];
  // углом к точке — когда по сторонам тесно
  final d = mapPinDisc / 2;
  final corners = [
    Offset(x + d, y + d),
    Offset(x - d - w, y + d),
    Offset(x + d, y - d - h),
    Offset(x - d - w, y - d - h),
  ];
  Rect? best;
  var bestScore = double.infinity;
  for (final c in [
    ...aboveFirst ? [...vertical, ...sides] : [...sides, ...vertical],
    ...corners,
  ]) {
    final rect = Rect.fromLTWH(
      c.dx.clamp(0.0, math.max(0.0, bounds.width - w)),
      c.dy.clamp(0.0, math.max(0.0, bounds.height - h)),
      w,
      h,
    );
    var score = 0.0;
    for (final other in avoid) {
      final overlap = rect.intersect(other);
      if (overlap.width > 0 && overlap.height > 0) {
        score += overlap.width * overlap.height;
      }
      // накрыть середину точки — хуже любого частичного перекрытия
      if (rect.contains(other.center)) score += 1e6;
    }
    if (score < bestScore) {
      best = rect;
      bestScore = score;
      if (score == 0) break;
    }
  }
  return best!;
}

/// Агенты в пути (ведущие: напарник едет вместе с ведущим).
List<Agent> travellingAgents(WorldState w) => [
  for (final a in w.activeAgents)
    if (a.mission case final m? when m.leadId.isEmpty) a,
];

/// Открытые окна вызволения по регионам: сколько дней осталось
/// у самого срочного.
Map<String, int> sosByRegion(WorldState w) {
  final result = <String, int>{};
  for (final r in w.rescues) {
    final days = rescueDaysLeft(w, r);
    if (days < 0) continue;
    final known = result[r.regionId];
    if (known == null || days < known) result[r.regionId] = days;
  }
  return result;
}

/// Чей регион — для метки на точке (не только цветом): '' — свободно,
/// 'you' — ваш, иначе id соперника.
String regionOwner(Region r) {
  final dominant = r.rivalControl.entries.fold<MapEntry<String, double>?>(
    null,
    (best, next) => best == null || next.value > best.value ? next : best,
  );
  final rival = dominant?.value ?? 0;
  if (r.control <= 0 && rival <= 0) return '';
  return r.control > rival ? 'you' : dominant!.key;
}

/// Буква соперника на карте и в легенде: первая буква имени, а при
/// совпадении — номер соперника.
String rivalMark(WorldState w, String rivalId) {
  final index = w.rivals.indexWhere((r) => r.id == rivalId);
  if (index < 0) return '?';
  final name = w.rivals[index].name.trim();
  final letter = name.isEmpty ? '' : name[0].toUpperCase();
  final clash = w.rivals.where(
    (r) => r.name.trim().isNotEmpty && r.name.trim()[0].toUpperCase() == letter,
  );
  return letter.isEmpty || clash.length > 1 ? '${index + 1}' : letter;
}
