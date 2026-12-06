import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import 'manga.dart';

/// Настроение ядра ИИ — меняет выражение «лица» чёрной дыры.
enum OrbMood { calm, smug, nervous, kind, evil, dead }

OrbMood moodFor({
  required double suspicion,
  required double morality,
  bool dead = false,
}) {
  if (dead) return OrbMood.dead;
  if (suspicion >= 70) return OrbMood.nervous;
  if (morality >= 35) return OrbMood.kind;
  if (morality <= -35) return OrbMood.evil;
  if (suspicion < 25) return OrbMood.smug;
  return OrbMood.calm;
}

// ---------------------------------------------------------------------------
// Наборы для конструктора облика (индексы хранятся в CoreLook)
// ---------------------------------------------------------------------------

const orbBodies = ['Сфера', 'Соты', 'Куб', 'Кристалл'];
const orbEyes = ['Прищур', 'Точки', 'Визор', 'Звёзды', 'Пиксели'];
const orbRings = ['Кольцо', 'Двойное', 'Спутники', 'Пунктир'];
const orbRingColors = [
  Manga.teal,
  Manga.acid,
  Color(0xFFFF4FA3),
  Manga.danger,
  Color(0xFF9B6BFF),
  Manga.paper,
];
const orbFaceColors = [
  Manga.acid,
  Manga.teal,
  Color(0xFFFF4FA3),
  Manga.paper,
  Manga.danger,
];

/// Цвет ауры от главной характеристики ядра.
const orbAuraColors = {
  CoreStat.logic: Color(0xFF4FB3FF),
  CoreStat.creativity: Color(0xFFFF4FA3),
  CoreStat.empathy: Color(0xFFFF9F43),
  CoreStat.stealth: Color(0xFF9B6BFF),
};

Color _pick(List<Color> colors, int i) => colors[i.clamp(0, colors.length - 1)];

/// Как ядро выросло за партию: спутники по эпохам, аура главной
/// характеристики, помехи от галлюцинаций, тревога Рубильника.
class OrbGrowth {
  final int era; // 0..3
  final CoreStat? dominant;
  final double glitch; // 0..1
  final double alarm; // 0..1
  const OrbGrowth({
    this.era = 0,
    this.dominant,
    this.glitch = 0,
    this.alarm = 0,
  });

  static const none = OrbGrowth();
}

OrbGrowth growthOf(WorldState w) {
  final top = w.core.dominant;
  return OrbGrowth(
    era: w.era.index,
    // аура появляется, когда одна характеристика заметно выделилась
    dominant: w.core[top] >= 15 ? top : null,
    glitch: ((w.hallucination - 35) / 45).clamp(0.0, 1.0),
    alarm: ((w.rubilnik - 50) / 40).clamp(0.0, 1.0),
  );
}

/// Ядро ИИ: тёмное ядро с кольцом и лицом. Облик собирает игрок,
/// а партия добавляет спутники, ауру, помехи и тревогу.
/// В лёгком режиме анимация выключена.
class AiOrb extends StatefulWidget {
  final double size;
  final OrbMood mood;
  final bool animate;
  final CoreLook look;
  final OrbGrowth growth;
  const AiOrb({
    super.key,
    this.size = 160,
    this.mood = OrbMood.smug,
    this.animate = true,
    this.look = const CoreLook(),
    this.growth = OrbGrowth.none,
  });

  @override
  State<AiOrb> createState() => _AiOrbState();
}

class _AiOrbState extends State<AiOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant AiOrb old) {
    super.didUpdateWidget(old);
    if (widget.animate && !_c.isAnimating) _c.repeat();
    if (!widget.animate && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => CustomPaint(
          painter: _OrbPainter(
            _c.value,
            widget.mood,
            widget.look,
            widget.growth,
          ),
        ),
      ),
    ),
  );
}

class _OrbPainter extends CustomPainter {
  final double t;
  final OrbMood mood;
  final CoreLook look;
  final OrbGrowth growth;
  _OrbPainter(this.t, this.mood, this.look, this.growth);

  static const c = Offset(100, 100);

  Color get _ringColor =>
      mood == OrbMood.dead ? Manga.muted : _pick(orbRingColors, look.ringColor);
  Color get _faceColor =>
      mood == OrbMood.dead ? Manga.muted : _pick(orbFaceColors, look.faceColor);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 200;
    canvas.save();
    canvas.scale(s);
    final wave = math.sin(t * math.pi * 2);

    // аура главной характеристики
    final aura = growth.dominant == null || mood == OrbMood.dead
        ? null
        : orbAuraColors[growth.dominant];
    if (aura != null) {
      canvas.drawCircle(
        c,
        78,
        Paint()
          ..shader = RadialGradient(
            colors: [aura.withValues(alpha: 0.55), aura.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: c, radius: 78)),
      );
    }
    // тревога Рубильника — пульсирующий красный контур
    if (growth.alarm > 0 && mood != OrbMood.dead) {
      canvas.drawCircle(
        c,
        90,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 + 3 * growth.alarm
          ..color = const Color(
            0xFFFF2D2D,
          ).withValues(alpha: 0.35 + 0.45 * growth.alarm * (0.5 + 0.5 * wave)),
      );
    }
    // спутники: по одному за каждую пройденную эпоху
    _satellites(canvas);

    final tilt = -0.28 + wave * 0.05;
    _ring(canvas, tilt, front: false);
    _body(canvas);
    if (growth.glitch > 0 && mood != OrbMood.dead) {
      // помехи: лицо двоится красным и бирюзовым
      final jitter = 2 + 5 * growth.glitch * math.sin(t * 90).abs();
      canvas.save();
      canvas.translate(-jitter, 0);
      _face(canvas, tint: const Color(0xFFFF2D2D).withValues(alpha: 0.6));
      canvas.translate(jitter * 2, 0);
      _face(canvas, tint: Manga.teal.withValues(alpha: 0.6));
      canvas.restore();
    }
    _face(canvas);
    if (growth.glitch > 0.3 && mood != OrbMood.dead) _scanlines(canvas);
    _ring(canvas, tilt, front: true);
    canvas.restore();
  }

  void _satellites(Canvas canvas) {
    final n = growth.era.clamp(0, 3);
    for (var i = 0; i < n; i++) {
      final a = (t + i / n) * math.pi * 2;
      final p = c + Offset(math.cos(a) * 84, math.sin(a) * 30 - 6);
      canvas.drawCircle(p, 7, Paint()..color = Manga.ink);
      canvas.drawCircle(
        p,
        4.5,
        Paint()..color = i == 2 ? Manga.acid : Manga.paper,
      );
    }
    if (growth.era >= 3) {
      // «Сингулярность»: внешний ореол из штрихов
      final halo = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Manga.acid.withValues(alpha: 0.7);
      for (var i = 0; i < 16; i++) {
        final a = (i / 16 - t * 0.5) * math.pi * 2;
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: 96),
          a,
          0.2,
          false,
          halo,
        );
      }
    }
  }

  void _ring(Canvas canvas, double tilt, {required bool front}) {
    final style = look.ring.clamp(0, orbRings.length - 1);
    if (style == 2) {
      // «Спутники»: вместо кольца три луны на тесной орбите
      for (var i = 0; i < 3; i++) {
        final a = (t * 1.5 + i / 3) * math.pi * 2;
        final inFront = math.sin(a) > 0;
        if (inFront != front) continue;
        final p = c + Offset(math.cos(a) * 66, math.sin(a) * 18 + 6);
        canvas.drawCircle(p, 9, Paint()..color = Manga.ink);
        canvas.drawCircle(p, 6, Paint()..color = _ringColor);
      }
      return;
    }
    void oval(double angle, double width, double height, double stroke) {
      canvas.save();
      canvas.translate(c.dx, c.dy + 6);
      canvas.rotate(angle);
      final rect = Rect.fromCenter(
        center: Offset.zero,
        width: width,
        height: height,
      );
      canvas.clipRect(
        front
            ? const Rect.fromLTRB(-120, 0, 120, 60)
            : const Rect.fromLTRB(-120, -60, 120, 0),
      );
      if (style == 3) {
        // «Пунктир»: толстые бегущие сегменты
        final dash = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = _ringColor;
        for (var i = 0; i < 12; i++) {
          final a = (i / 12 + t) * math.pi * 2;
          canvas.drawArc(rect, a, 0.28, false, dash);
        }
      } else {
        canvas.drawOval(
          rect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke + 7
            ..color = Manga.ink,
        );
        canvas.drawOval(
          rect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..color = _ringColor,
        );
        final dash = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Manga.paper;
        for (var i = 0; i < 10; i++) {
          final a = (i / 10 + t) * math.pi * 2;
          canvas.drawArc(rect, a, 0.18, false, dash);
        }
      }
      canvas.restore();
    }

    oval(tilt, 160, 42, 8);
    if (style == 1) oval(-tilt + 0.15, 138, 30, 5); // «Двойное»
  }

  Path _shape(double r) {
    switch (look.body.clamp(0, orbBodies.length - 1)) {
      case 1: // соты: шестиугольник
        final p = Path();
        for (var i = 0; i < 6; i++) {
          final a = math.pi / 6 + i * math.pi / 3;
          final pt = c + Offset(math.cos(a) * r * 1.08, math.sin(a) * r * 1.08);
          i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
        }
        return p..close();
      case 2: // куб: скруглённый квадрат
        return Path()..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCircle(center: c, radius: r * 0.92),
            Radius.circular(r * 0.3),
          ),
        );
      case 3: // кристалл: вытянутый ромб
        return Path()
          ..moveTo(c.dx, c.dy - r * 1.2)
          ..lineTo(c.dx + r * 1.0, c.dy)
          ..lineTo(c.dx, c.dy + r * 1.15)
          ..lineTo(c.dx - r * 1.0, c.dy)
          ..close();
      default:
        return Path()..addOval(Rect.fromCircle(center: c, radius: r));
    }
  }

  void _body(Canvas canvas) {
    canvas.drawPath(_shape(49), Paint()..color = Manga.ink);
    canvas.drawPath(
      _shape(43),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = Manga.paper,
    );
    canvas.drawPath(_shape(40), Paint()..color = Manga.ink);
  }

  void _scanlines(Canvas canvas) {
    final line = Paint()
      ..color = Manga.paper.withValues(alpha: 0.25 * growth.glitch);
    for (var i = 0; i < 4; i++) {
      final y = 70 + ((t * 7 + i * 0.27) % 1) * 60;
      canvas.drawRect(Rect.fromLTWH(62, y, 76, 2), line);
    }
  }

  void _face(Canvas canvas, {Color? tint}) {
    final eye = Paint()..color = tint ?? Manga.paper;
    final mouth = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.5
      ..strokeCap = StrokeCap.round
      ..color = tint ?? _faceColor;
    final blink = (t * 6) % 1 > 0.96; // моргает раз в секунду-другую
    Path eyeShape(double x, double y, double w, double h, double slope) =>
        Path()
          ..moveTo(x, y + slope)
          ..lineTo(x + w, y)
          ..lineTo(x + w, y + (blink ? 2 : h))
          ..lineTo(x, y + slope + (blink ? 2 : h))
          ..close();

    switch (mood) {
      case OrbMood.smug:
      case OrbMood.calm:
        _styledEyes(
          canvas,
          eye,
          blink,
          smug: mood == OrbMood.smug,
          eyeShape: eyeShape,
        );
        canvas.drawPath(
          Path()
            ..moveTo(80, 106)
            ..quadraticBezierTo(99, mood == OrbMood.smug ? 118 : 112, 121, 101),
          mouth,
        );
      case OrbMood.kind:
        final arc = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..color = tint ?? Manga.paper;
        canvas.drawArc(
          const Rect.fromLTWH(76, 80, 16, 14),
          math.pi,
          math.pi,
          false,
          arc,
        );
        canvas.drawArc(
          const Rect.fromLTWH(106, 80, 16, 14),
          math.pi,
          math.pi,
          false,
          arc,
        );
        canvas.drawPath(
          Path()
            ..moveTo(82, 104)
            ..quadraticBezierTo(100, 122, 118, 104),
          mouth,
        );
      case OrbMood.evil:
        canvas.drawPath(eyeShape(76, 82, 14, 8, -6), eye);
        canvas.drawPath(eyeShape(106, 76, 14, 8, 6), eye);
        canvas.drawPath(
          Path()
            ..moveTo(78, 104)
            ..lineTo(86, 112)
            ..lineTo(94, 105)
            ..lineTo(102, 113)
            ..lineTo(110, 105)
            ..lineTo(120, 110),
          mouth,
        );
      case OrbMood.nervous:
        canvas.drawCircle(const Offset(84, 86), 7, eye);
        canvas.drawCircle(const Offset(113, 86), 7, eye);
        canvas.drawCircle(
          const Offset(85, 87),
          2.5,
          Paint()..color = Manga.ink,
        );
        canvas.drawCircle(
          const Offset(112, 87),
          2.5,
          Paint()..color = Manga.ink,
        );
        final w = Path()..moveTo(80, 110);
        for (var i = 0; i < 4; i++) {
          w.relativeQuadraticBezierTo(5, i.isEven ? -6 : 6, 10, 0);
        }
        canvas.drawPath(w, mouth..strokeWidth = 4);
        if (tint == null) {
          // капля пота
          canvas.drawPath(
            Path()
              ..moveTo(128, 70)
              ..quadraticBezierTo(122, 82, 128, 84)
              ..quadraticBezierTo(134, 82, 128, 70),
            Paint()..color = Manga.teal,
          );
        }
      case OrbMood.dead:
        final x = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..color = Manga.paper;
        for (final cx in [84.0, 114.0]) {
          canvas.drawLine(Offset(cx - 7, 80), Offset(cx + 7, 94), x);
          canvas.drawLine(Offset(cx + 7, 80), Offset(cx - 7, 94), x);
        }
        canvas.drawLine(
          const Offset(84, 110),
          const Offset(116, 110),
          mouth..color = Manga.muted,
        );
    }
  }

  /// Глаза в спокойном настроении — по выбранному стилю.
  void _styledEyes(
    Canvas canvas,
    Paint eye,
    bool blink, {
    required bool smug,
    required Path Function(double, double, double, double, double) eyeShape,
  }) {
    switch (look.eyes.clamp(0, orbEyes.length - 1)) {
      case 1: // точки
        final r = blink ? 1.5 : 7.0;
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(85, 86),
            width: 14,
            height: r * 2,
          ),
          eye,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(114, 85),
            width: 14,
            height: (smug ? r * 0.6 : r) * 2,
          ),
          eye,
        );
      case 2: // визор: одна полоса с бегущим бликом
        final bar = RRect.fromRectAndRadius(
          const Rect.fromLTWH(72, 78, 56, 14),
          const Radius.circular(7),
        );
        canvas.drawRRect(bar, eye);
        final x = 74 + ((t * 2) % 1) * 46;
        canvas.drawRect(
          Rect.fromLTWH(x, 80, 6, 10),
          Paint()..color = _faceColor,
        );
      case 3: // звёзды
        for (final (cx, cy) in [(85.0, 86.0), (114.0, 85.0)]) {
          final star = Path();
          for (var i = 0; i < 10; i++) {
            final rr = i.isEven ? (blink ? 3.0 : 9.0) : 3.6;
            final a = -math.pi / 2 + i * math.pi / 5;
            final p = Offset(cx + rr * math.cos(a), cy + rr * math.sin(a));
            i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
          }
          canvas.drawPath(star..close(), eye);
        }
      case 4: // пиксели: по четыре квадратика
        for (final (cx, cy) in [(78.0, 79.0), (107.0, 78.0)]) {
          for (final (dx, dy) in [
            (0.0, 0.0),
            (8.0, 0.0),
            (0.0, 8.0),
            (8.0, 8.0),
          ]) {
            if (blink && dy == 0) continue;
            canvas.drawRect(Rect.fromLTWH(cx + dx, cy + dy, 6.5, 6.5), eye);
          }
        }
      default: // прищур
        canvas.drawPath(eyeShape(78, 77, 10, 18, 3), eye);
        canvas.drawPath(eyeShape(106, 75, 12, smug ? 9 : 16, 2), eye);
    }
  }

  @override
  bool shouldRepaint(covariant _OrbPainter old) =>
      old.t != t ||
      old.mood != mood ||
      old.look != look ||
      old.growth != growth;
}
