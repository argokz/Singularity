import 'dart:math' as math;
import 'dart:ui';

import '../core/models.dart';
import 'world_map.dart';

/// «Точки-смартфоны» на карте: устройства, где уже живёт ядро. Загораются
/// от точки региона наружу — рост видно, а не только число процентов.

/// Шаг сетки точек в координатах карты.
const spreadDotStep = 11.0;

/// Точки не ложатся под кружок региона (он закрывает центр области).
const spreadDotClearance = 30.0;

/// Не больше стольких точек на регион: карта не превращается в шум.
const spreadDotMax = 28;

final _dots = <String, List<Offset>>{};

/// Меньше точек — и огоньки идут слишком крупными шагами.
const spreadDotMin = 12;

/// Точки устройств в регионе, от ближних к точке региона к дальним.
/// Порядок постоянный: та же доля — те же огоньки. В маленьком регионе
/// сетка гуще, а зазор вокруг кружка уже.
List<Offset> regionDots(String regionId) => _dots.putIfAbsent(regionId, () {
  final roomy = _layDots(regionId, spreadDotStep, spreadDotClearance);
  return roomy.length >= spreadDotMin
      ? roomy
      : _layDots(regionId, spreadDotStep * 0.8, spreadDotClearance * 0.7);
});

List<Offset> _layDots(String regionId, double step, double clearance) {
  final shapes = regionShapes(regionId);
  final pin = mapPins[regionId];
  if (shapes.isEmpty || pin == null) return const [];
  var bounds = shapes.first.getBounds();
  for (final s in shapes.skip(1)) {
    bounds = bounds.expandToInclude(s.getBounds());
  }
  final rnd = math.Random(
    regionId.codeUnits.fold<int>(7, (h, c) => h * 31 + c),
  );
  final found = <({Offset at, double order})>[];
  for (var y = bounds.top + step / 2; y < bounds.bottom; y += step) {
    // ряды со сдвигом — сетка не выглядит линейкой
    final shift = ((y - bounds.top) ~/ step).isOdd ? step / 2 : 0.0;
    for (var x = bounds.left + step / 2 + shift; x < bounds.right; x += step) {
      final at = Offset(
        x + (rnd.nextDouble() - 0.5) * 3,
        y + (rnd.nextDouble() - 0.5) * 3,
      );
      if (!shapes.any((s) => s.contains(at))) continue;
      final d = (at - pin).distance;
      if (d < clearance) continue;
      // распространение идёт волной от центра, но не идеальным кругом
      found.add((at: at, order: d + rnd.nextDouble() * step * 2));
    }
  }
  found.sort((a, b) => a.order.compareTo(b.order));
  return [for (final f in found.take(spreadDotMax)) f.at];
}

/// Сколько точек региона горит при доле ядра [control] (0–100).
/// Хоть крошечная доля — уже один огонёк.
int litDots(double control, int total) {
  if (total == 0 || control <= 0) return 0;
  return (control / 100 * total).round().clamp(1, total);
}

/// Горящие точки по регионам мира.
Map<String, int> litByRegion(WorldState w) => {
  for (final r in w.regions) r.id: litDots(r.control, regionDots(r.id).length),
};
