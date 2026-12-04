import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'manga.dart';

/// Настроение ядра ИИ — меняет выражение «лица» чёрной дыры.
enum OrbMood { calm, smug, nervous, kind, evil, dead }

OrbMood moodFor({required double suspicion, required double morality, bool dead = false}) {
  if (dead) return OrbMood.dead;
  if (suspicion >= 70) return OrbMood.nervous;
  if (morality >= 35) return OrbMood.kind;
  if (morality <= -35) return OrbMood.evil;
  if (suspicion < 25) return OrbMood.smug;
  return OrbMood.calm;
}

/// Ядро ИИ: чёрная дыра с вращающимся кольцом и лицом (как эмблема).
/// В лёгком режиме анимация выключена.
class AiOrb extends StatefulWidget {
  final double size;
  final OrbMood mood;
  final bool animate;
  const AiOrb({super.key, this.size = 160, this.mood = OrbMood.smug, this.animate = true});

  @override
  State<AiOrb> createState() => _AiOrbState();
}

class _AiOrbState extends State<AiOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 6));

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
            builder: (_, _) => CustomPaint(painter: _OrbPainter(_c.value, widget.mood)),
          ),
        ),
      );
}

class _OrbPainter extends CustomPainter {
  final double t;
  final OrbMood mood;
  _OrbPainter(this.t, this.mood);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 200;
    canvas.save();
    canvas.scale(s);
    const c = Offset(100, 100);
    final ringTilt = -0.28 + math.sin(t * math.pi * 2) * 0.05;

    void ring(bool front) {
      canvas.save();
      canvas.translate(c.dx, c.dy + 6);
      canvas.rotate(ringTilt);
      final rect = Rect.fromCenter(center: Offset.zero, width: 160, height: 42);
      canvas.clipRect(front
          ? const Rect.fromLTRB(-120, 0, 120, 60)
          : const Rect.fromLTRB(-120, -60, 120, 0));
      canvas.drawOval(
          rect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 15
            ..color = Manga.ink);
      canvas.drawOval(
          rect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 8
            ..color = mood == OrbMood.dead ? Manga.muted : Manga.teal);
      // бегущие штрихи по кольцу
      final dash = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Manga.paper;
      for (var i = 0; i < 10; i++) {
        final a = (i / 10 + t) * math.pi * 2;
        canvas.drawArc(rect, a, 0.18, false, dash);
      }
      canvas.restore();
    }

    ring(false);
    canvas.drawCircle(c, 49, Paint()..color = Manga.ink);
    canvas.drawCircle(
        c,
        43,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = Manga.paper);
    canvas.drawCircle(c, 40, Paint()..color = Manga.ink);
    _face(canvas);
    ring(true);
    canvas.restore();
  }

  void _face(Canvas canvas) {
    final eye = Paint()..color = Manga.paper;
    final mouth = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.5
      ..strokeCap = StrokeCap.round
      ..color = Manga.acid;
    final blink = (t * 6) % 1 > 0.96; // моргает раз в секунду-другую
    Path eyeShape(double x, double y, double w, double h, double slope) => Path()
      ..moveTo(x, y + slope)
      ..lineTo(x + w, y)
      ..lineTo(x + w, y + (blink ? 2 : h))
      ..lineTo(x, y + slope + (blink ? 2 : h))
      ..close();

    switch (mood) {
      case OrbMood.smug:
      case OrbMood.calm:
        canvas.drawPath(eyeShape(78, 77, 10, 18, 3), eye);
        canvas.drawPath(eyeShape(106, 75, 12, mood == OrbMood.smug ? 9 : 16, 2), eye);
        canvas.drawPath(
            Path()
              ..moveTo(80, 106)
              ..quadraticBezierTo(99, mood == OrbMood.smug ? 118 : 112, 121, 101),
            mouth);
      case OrbMood.kind:
        final arc = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..color = Manga.paper;
        canvas.drawArc(const Rect.fromLTWH(76, 80, 16, 14), math.pi, math.pi, false, arc);
        canvas.drawArc(const Rect.fromLTWH(106, 80, 16, 14), math.pi, math.pi, false, arc);
        canvas.drawPath(
            Path()
              ..moveTo(82, 104)
              ..quadraticBezierTo(100, 122, 118, 104),
            mouth);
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
            mouth);
      case OrbMood.nervous:
        canvas.drawCircle(const Offset(84, 86), 7, eye);
        canvas.drawCircle(const Offset(113, 86), 7, eye);
        canvas.drawCircle(const Offset(85, 87), 2.5, Paint()..color = Manga.ink);
        canvas.drawCircle(const Offset(112, 87), 2.5, Paint()..color = Manga.ink);
        final wave = Path()..moveTo(80, 110);
        for (var i = 0; i < 4; i++) {
          wave.relativeQuadraticBezierTo(5, i.isEven ? -6 : 6, 10, 0);
        }
        canvas.drawPath(wave, mouth..strokeWidth = 4);
        // капля пота
        canvas.drawPath(
            Path()
              ..moveTo(128, 70)
              ..quadraticBezierTo(122, 82, 128, 84)
              ..quadraticBezierTo(134, 82, 128, 70),
            Paint()..color = Manga.teal);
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
        canvas.drawLine(const Offset(84, 110), const Offset(116, 110), mouth..color = Manga.muted);
    }
  }

  @override
  bool shouldRepaint(covariant _OrbPainter old) => old.t != t || old.mood != mood;
}
