import 'dart:math' as math;
import 'dart:ui';

import 'package:flame/game.dart';

import '../core/content/megaprojects.dart';
import '../core/models.dart';

const mapSize = Size(640, 340);

/// Упрощённые границы игровых областей. Координаты едины для карты и кнопок.
const mapPins = <String, Offset>{
  'na': Offset(118, 104),
  'latam': Offset(195, 225),
  'eu': Offset(318, 105),
  'africa': Offset(334, 201),
  'mideast': Offset(396, 153),
  'eurasia': Offset(447, 81),
  'asia': Offset(538, 122),
  'south': Offset(524, 230),
};

const mapPlayer = Color(0xFF00E0D0);
const mapRivals = [Color(0xFFBF80FF), Color(0xFFFF9A59), Color(0xFF6A9FFF)];
const mapAccent = Color(0xFFE8FF1A);
const _ocean = Color(0xFF14121D);
const _neutral = Color(0xFF363044);
const _coast = Color(0xFF696077);

Color mapRivalColor(WorldState world, String id) {
  final index = world.rivals.indexWhere((r) => r.id == id);
  return mapRivals[index < 0 ? 0 : index % mapRivals.length];
}

class WorldMapGame extends FlameGame {
  WorldState snapshot;
  double _phase = 0;

  WorldMapGame(this.snapshot);

  @override
  Color backgroundColor() => _ocean;

  @override
  void update(double dt) {
    super.update(dt);
    _phase = (_phase + dt / 2.4) % 1;
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    paintWorldMap(canvas, Size(size.x, size.y), snapshot, progress: _phase);
  }
}

final _land = <String, Path>{
  'na': _shape([
    28,
    69,
    62,
    50,
    102,
    56,
    124,
    34,
    164,
    44,
    187,
    65,
    219,
    55,
    203,
    89,
    172,
    106,
    153,
    140,
    164,
    159,
    151,
    168,
    125,
    153,
    104,
    136,
    88,
    110,
    61,
    96,
    35,
    99,
  ]),
  'latam': _shape([
    154,
    170,
    177,
    173,
    201,
    190,
    228,
    196,
    242,
    221,
    225,
    247,
    206,
    275,
    194,
    312,
    179,
    303,
    171,
    267,
    166,
    235,
    145,
    212,
  ]),
  'eu': _shape([
    270,
    108,
    291,
    86,
    306,
    87,
    311,
    54,
    334,
    43,
    345,
    60,
    331,
    82,
    363,
    92,
    368,
    118,
    345,
    132,
    322,
    133,
    307,
    144,
    286,
    130,
  ]),
  'africa': _shape([
    283,
    152,
    311,
    145,
    345,
    148,
    361,
    174,
    378,
    195,
    360,
    217,
    354,
    248,
    332,
    279,
    318,
    266,
    309,
    232,
    291,
    216,
    275,
    185,
  ]),
  'mideast': _shape([
    352,
    133,
    374,
    121,
    408,
    125,
    436,
    149,
    416,
    184,
    392,
    190,
    372,
    171,
  ]),
  'eurasia': _shape([
    348,
    54,
    388,
    40,
    442,
    38,
    484,
    48,
    516,
    38,
    560,
    51,
    613,
    55,
    595,
    78,
    566,
    85,
    539,
    101,
    501,
    91,
    464,
    112,
    423,
    117,
    396,
    105,
    369,
    113,
    363,
    90,
  ]),
  'asia': _shape([
    500,
    99,
    537,
    108,
    561,
    94,
    593,
    92,
    584,
    113,
    596,
    132,
    575,
    152,
    548,
    157,
    531,
    183,
    509,
    164,
    488,
    137,
    466,
    119,
  ]),
  'south': _shape([
    439,
    143,
    474,
    144,
    500,
    164,
    512,
    179,
    536,
    190,
    528,
    209,
    498,
    201,
    475,
    188,
    456,
    190,
  ]),
};

final _australia = _shape([
  518,
  242,
  534,
  226,
  560,
  217,
  573,
  227,
  600,
  229,
  614,
  251,
  605,
  274,
  580,
  291,
  561,
  278,
  527,
  277,
  513,
  260,
]);

/// Контур области в координатах [mapSize] (у «south» — с Австралией).
List<Path> regionShapes(String id) => [
      ?_land[id],
      if (id == 'south') _australia,
    ];

Path _shape(List<double> coordinates) {
  final path = Path()..moveTo(coordinates[0], coordinates[1]);
  for (var i = 2; i < coordinates.length; i += 2) {
    path.lineTo(coordinates[i], coordinates[i + 1]);
  }
  return path..close();
}

void paintWorldMap(
  Canvas canvas,
  Size size,
  WorldState world, {
  double? progress,
}) {
  canvas.save();
  canvas.scale(size.width / mapSize.width, size.height / mapSize.height);
  final paint = Paint();
  canvas.drawRect(Offset.zero & mapSize, paint..color = _ocean);
  paint
    ..color = const Color(0x334F819A)
    ..strokeWidth = 1;
  for (var x = 16.0; x < mapSize.width; x += 32) {
    canvas.drawLine(Offset(x, 12), Offset(x, 328), paint);
  }
  for (var y = 16.0; y < mapSize.height; y += 32) {
    canvas.drawLine(Offset(12, y), Offset(628, y), paint);
  }

  final outline = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = 2;
  for (final region in world.regions) {
    final shape = _land[region.id];
    if (shape == null) continue;
    final dominant = region.rivalControl.entries
        .fold<MapEntry<String, double>?>(
          null,
          (best, next) => best == null || next.value > best.value ? next : best,
        );
    final yours = region.control > (dominant?.value ?? 0);
    final influence = yours
        ? mapPlayer
        : mapRivalColor(world, dominant?.key ?? '');
    final share = (yours ? region.control : (dominant?.value ?? 0)) / 100;
    final fill = Color.lerp(
      _neutral,
      influence,
      (share * 0.95).clamp(0.0, 1.0),
    )!;
    outline.color = region.id == world.goal.param ? mapAccent : _coast;
    canvas.drawPath(shape, paint..color = fill);
    if (region.trace > 5) _drawTrace(canvas, shape, region.trace);
    if (region.closed) {
      outline
        ..color = mapDanger
        ..strokeWidth = 3;
    }
    canvas.drawPath(shape, outline);
    outline.strokeWidth = 2;
    if (region.id == 'south') {
      canvas.drawPath(_australia, paint);
      canvas.drawPath(_australia, outline);
    }
    final pin = mapPins[region.id];
    if (region.closed && pin != null) _drawLock(canvas, pin);
  }

  _drawProjects(canvas, world);
  _drawCityRoutes(canvas, world, progress);
  if (world.regions.isNotEmpty) {
    final home = mapPins[world.regions.first.id];
    if (home != null) _drawMissions(canvas, world, home, progress, paint);
  }
  canvas.restore();
}

/// Цвет климатической сети на карте.
const mapClimate = Color(0xFF7CFF8A);

/// Где на карте висит Луна.
const mapMoon = Offset(600, 40);

/// Достроенные мировые проекты навсегда меняют карту: климатическая сеть
/// связывает регионы, переводчик обводит их кольцами, на небе — Луна
/// с дата-центром и лучом связи до штаба.
void _drawProjects(Canvas canvas, WorldState world) {
  final pins = [
    for (final r in world.regions) ?mapPins[r.id],
  ];
  if (projectDone(world, climateNet) && pins.length > 1) {
    final net = Paint()
      ..style = PaintingStyle.stroke
      ..color = mapClimate.withValues(alpha: 0.55)
      ..strokeWidth = 1.5;
    for (var i = 0; i < pins.length; i++) {
      canvas.drawLine(pins[i], pins[(i + 1) % pins.length], net);
    }
  }
  if (projectDone(world, translatorNet)) {
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = mapAccent.withValues(alpha: 0.7)
      ..strokeWidth = 1.5;
    for (final pin in pins) {
      canvas.drawCircle(pin, 17, ring);
    }
  }
  if (projectDone(world, moonDatacenter)) {
    // луч связи — до штаба (первый регион мира)
    final home = world.regions.isEmpty ? null : mapPins[world.regions.first.id];
    if (home != null) {
      final beam = Paint()
        ..color = mapPlayer.withValues(alpha: 0.6)
        ..strokeWidth = 1.5;
      final from = mapMoon;
      final to = home;
      for (var t = 0.0; t < 1; t += 0.06) {
        canvas.drawLine(Offset.lerp(from, to, t)!, Offset.lerp(from, to, t + 0.03)!, beam);
      }
    }
    canvas.drawCircle(mapMoon, 16, Paint()..color = const Color(0xFFF6F1E7));
    canvas.drawCircle(mapMoon + const Offset(7, -4), 13, Paint()..color = _ocean);
    canvas.drawRect(Rect.fromCenter(center: mapMoon + const Offset(-6, 6), width: 6, height: 4),
        Paint()..color = mapPlayer);
  }
}

/// Цвет вечерних городских маршрутов на карте (светлое золото: не путать
/// с оранжевым соперником из [mapRivals]).
const mapEvening = Color(0xFFFFE08A);

/// Городские маршруты («Дело агента»): петля рейса с остановками вокруг
/// своего региона и автобус, который по ней едет.
void _drawCityRoutes(Canvas canvas, WorldState world, double? progress) {
  if (world.routes.isEmpty) return;
  final line = Paint()
    ..style = PaintingStyle.stroke
    ..color = mapEvening.withValues(alpha: 0.9)
    ..strokeWidth = 2;
  final stop = Paint()..color = mapEvening;
  final bus = Paint()..color = const Color(0xFFF6F1E7);
  for (var i = 0; i < world.routes.length; i++) {
    final pin = mapPins[world.routes[i].regionId];
    if (pin == null) continue;
    final loop = Rect.fromCenter(
      center: pin + Offset(0, 4.0 + i * 6),
      width: 40 + i * 8,
      height: 20 + i * 4,
    );
    // пунктир по эллипсу: рейс, а не граница
    const dashes = 18;
    for (var d = 0; d < dashes; d++) {
      canvas.drawArc(loop, d * 2 * math.pi / dashes, math.pi / dashes, false, line);
    }
    for (var k = 0; k < 4; k++) {
      final a = k * math.pi / 2 + 0.4;
      canvas.drawCircle(
        loop.center + Offset(math.cos(a) * loop.width / 2, math.sin(a) * loop.height / 2),
        2.5,
        stop,
      );
    }
    final t = (progress ?? 0.2) * 2 * math.pi;
    canvas.drawCircle(
      loop.center + Offset(math.cos(t) * loop.width / 2, math.sin(t) * loop.height / 2),
      3.5,
      bus,
    );
  }
}

/// Цвет тревоги на карте.
const mapDanger = Color(0xFFFF4D2E);

/// След: косая штриховка, тем гуще, чем выше след в регионе.
void _drawTrace(Canvas canvas, Path shape, double trace) {
  canvas.save();
  canvas.clipPath(shape);
  final bounds = shape.getBounds();
  final p = Paint()
    ..color = mapDanger.withValues(alpha: (0.15 + trace / 160).clamp(0.0, 0.75))
    ..strokeWidth = 1.5 + trace / 50;
  final gap = 14 - trace / 12; // 14 → 6
  for (var x = bounds.left - bounds.height; x < bounds.right; x += gap) {
    canvas.drawLine(Offset(x, bounds.bottom), Offset(x + bounds.height, bounds.top), p);
  }
  canvas.restore();
}

/// Замок на регионе с цензурой (след ≥ 50).
void _drawLock(Canvas canvas, Offset at) {
  final p = Paint()..color = mapDanger;
  final body = RRect.fromRectAndRadius(Rect.fromCenter(center: at + const Offset(0, 4), width: 14, height: 10),
      const Radius.circular(2));
  canvas.drawRRect(body, p);
  canvas.drawArc(Rect.fromCenter(center: at, width: 10, height: 12), 3.14, 3.14, false,
      Paint()
        ..color = mapDanger
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5);
}

/// Изгиб дуги задания между штабом [home] и целью [pin].
Offset missionArcBend(Offset home, Offset pin) => Offset(
  (home.dx + pin.dx) / 2,
  ((home.dy + pin.dy) / 2 - 68).clamp(12.0, 328.0),
);

/// Точка на дуге задания при доле пути [t] (0 — штаб, 1 — цель): та же
/// кривая, что рисует карта, — по ней едет аватар агента.
Offset missionArcPoint(Offset home, Offset pin, double t) {
  final bend = missionArcBend(home, pin);
  final middle = Offset.lerp(home, bend, t)!;
  final end = Offset.lerp(bend, pin, t)!;
  return Offset.lerp(middle, end, t)!;
}

void _drawMissions(
  Canvas canvas,
  WorldState world,
  Offset home,
  double? progress,
  Paint paint,
) {
  final route = Paint()
    ..style = PaintingStyle.stroke
    ..color = mapPlayer.withValues(alpha: 0.8)
    ..strokeWidth = 2;
  final destinations = world.activeAgents
      .map((a) => a.mission?.regionId)
      .whereType<String>()
      .toSet();
  for (final destination in destinations) {
    final pin = mapPins[destination];
    if (pin == null) continue;
    if (pin == home) {
      final phase = progress ?? 0.35;
      canvas.drawCircle(
        pin,
        20 + phase * 14,
        route..color = mapPlayer.withValues(alpha: (1 - phase) * 0.75),
      );
      route.color = mapPlayer.withValues(alpha: 0.8);
      continue;
    }

    final bend = missionArcBend(home, pin);
    final path = Path()
      ..moveTo(home.dx, home.dy)
      ..quadraticBezierTo(bend.dx, bend.dy, pin.dx, pin.dy);
    canvas.drawPath(path, route);
    // сигнал бежит по дуге (сам агент — аватар поверх карты)
    if (progress != null) {
      canvas.drawCircle(
        missionArcPoint(home, pin, progress),
        2.5,
        paint..color = mapAccent.withValues(alpha: 0.8),
      );
    }
  }
}
