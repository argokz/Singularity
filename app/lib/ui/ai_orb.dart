import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/content/easter_eggs.dart';
import '../core/models.dart';
import 'manga.dart';

/// Настроение ядра ИИ — меняет выражение «лица» чёрной дыры.
enum OrbMood { calm, smug, nervous, kind, evil, dead }

OrbMood moodFor({
  required double suspicion,
  required double morality,
  bool dead = false,
  /// Главная привычка ядра: когда мораль нейтральна, лицо следует характеру.
  Habit? habit,
}) {
  if (dead) return OrbMood.dead;
  if (suspicion >= 70) return OrbMood.nervous;
  if (morality >= 35) return OrbMood.kind;
  if (morality <= -35) return OrbMood.evil;
  if (habit == Habit.care) return OrbMood.kind;
  if (habit == Habit.cunning || habit == Habit.ambition) return OrbMood.smug;
  if (suspicion < 25) return OrbMood.smug;
  return OrbMood.calm;
}

// ---------------------------------------------------------------------------
// Наборы для конструктора облика (индексы хранятся в CoreLook)
// ---------------------------------------------------------------------------

List<String> get orbBodies => [tr('Сфера', 'Sphere'), tr('Соты', 'Honeycomb'), tr('Куб', 'Cube'), tr('Кристалл', 'Crystal')];
List<String> get orbEyes => [tr('Прищур', 'Squint'), tr('Точки', 'Dots'), tr('Визор', 'Visor'), tr('Звёзды', 'Stars'), tr('Пиксели', 'Pixels')];
List<String> get orbRings => [tr('Кольцо', 'Ring'), tr('Двойное', 'Double'), tr('Спутники', 'Satellites'), tr('Пунктир', 'Dashed')];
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

/// Куда смотрит ядро на карточке события: на сторону свайпа ([lean]) или
/// на кнопку, которую игрок трогает ([pointing]). Кнопки лежат ниже лица,
/// поэтому взгляд на них опускается; у пары вариантов он ещё и уходит
/// влево (первый) или вправо (второй) — как при свайпе.
/// Результат в долях: x и y в −1..1, (0, 0) — прямо.
Offset orbGazeFor({int? lean, int? pointing, required int choiceCount}) {
  if (lean != null) return Offset(lean == 0 ? -1 : 1, 0.15);
  if (pointing == null || pointing < 0) return Offset.zero;
  final x = choiceCount == 2 && pointing < 2 ? (pointing == 0 ? -0.6 : 0.6) : 0.0;
  return Offset(x, 1);
}

/// Ядро ИИ: тёмное ядро с кольцом и лицом. Облик собирает игрок,
/// а партия добавляет спутники, ауру, помехи и тревогу.
/// В лёгком режиме анимация выключена.
///
/// [gaze] — куда смотрят глаза (−1..1 по осям). С [onTap] ядро само
/// ловит касание и коротко щурится.
class AiOrb extends StatefulWidget {
  final double size;
  final OrbMood mood;
  final bool animate;
  final CoreLook look;
  final OrbGrowth growth;
  final Offset gaze;
  final VoidCallback? onTap;

  /// Пасхалка на имя ядра: тайная раскраска и деталь облика.
  final EasterEgg? egg;
  const AiOrb({
    super.key,
    this.size = 160,
    this.mood = OrbMood.smug,
    this.animate = true,
    this.look = const CoreLook(),
    this.growth = OrbGrowth.none,
    this.gaze = Offset.zero,
    this.onTap,
    this.egg,
  });

  /// Сколько длится прищур после касания.
  static const squintTime = Duration(milliseconds: 280);

  @override
  State<AiOrb> createState() => _AiOrbState();
}

class _AiOrbState extends State<AiOrb> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  late final AnimationController _squint = AnimationController(
    vsync: this,
    duration: AiOrb.squintTime,
  );

  /// Прищур 0..1: в лёгком режиме — без плавности, просто прикрытые глаза.
  double get _squintAmount {
    if (!_squint.isAnimating) return 0;
    return widget.animate ? math.sin(_squint.value * math.pi) : 1;
  }

  void _tap() {
    _squint.forward(from: 0);
    widget.onTap?.call();
  }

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
    _squint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final orb = RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        // взгляд переводится плавно, в лёгком режиме — сразу
        child: TweenAnimationBuilder<Offset>(
          tween: Tween(end: widget.gaze),
          duration: widget.animate
              ? const Duration(milliseconds: 160)
              : Duration.zero,
          curve: Curves.easeOut,
          builder: (_, gaze, _) => AnimatedBuilder(
            animation: Listenable.merge([_c, _squint]),
            builder: (_, _) => CustomPaint(
              painter: _OrbPainter(
                _c.value,
                widget.mood,
                widget.look,
                widget.growth,
                gaze: gaze,
                squint: _squintAmount,
                egg: widget.egg,
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.onTap == null) return orb;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _tap,
      child: orb,
    );
  }
}

class _OrbPainter extends CustomPainter {
  final double t;
  final OrbMood mood;
  final CoreLook look;
  final OrbGrowth growth;
  final Offset gaze;
  final double squint;
  final EasterEgg? egg;
  _OrbPainter(
    this.t,
    this.mood,
    this.look,
    this.growth, {
    this.gaze = Offset.zero,
    this.squint = 0,
    this.egg,
  });

  bool get _alive => mood != OrbMood.dead;

  /// Граница между глазами и ртом в координатах лица.
  static const _eyeLine = 98.0;

  /// Лицо с учётом взгляда и прищура: глаза (выше [_eyeLine]) сдвигаются
  /// сильнее и сплющиваются, рот поворачивается следом вполовину.
  void _faceLooking(Canvas canvas, {Color? tint}) {
    final g = Offset(gaze.dx.clamp(-1.0, 1.0), gaze.dy.clamp(-1.0, 1.0));
    if (egg == EasterEgg.hal && _alive) {
      // единственный глаз не делится на «глаза и рот» — двигается целиком
      canvas.save();
      canvas.translate(g.dx * 7, g.dy * 6);
      if (squint > 0) {
        canvas.translate(0, 90);
        canvas.scale(1, 1 - 0.8 * squint.clamp(0.0, 1.0));
        canvas.translate(0, -90);
      }
      _halEye(canvas, tint: tint);
      canvas.restore();
      return;
    }
    if ((g == Offset.zero && squint <= 0) || mood == OrbMood.dead) {
      _face(canvas, tint: tint);
      return;
    }
    canvas.save();
    canvas.translate(g.dx * 7, g.dy * 6);
    if (squint > 0) {
      canvas.translate(0, 86);
      canvas.scale(1, 1 - 0.8 * squint.clamp(0.0, 1.0));
      canvas.translate(0, -86);
    }
    canvas.clipRect(const Rect.fromLTRB(0, 0, 200, _eyeLine));
    _face(canvas, tint: tint);
    canvas.restore();
    canvas.save();
    canvas.translate(g.dx * 3.5, g.dy * 3);
    canvas.clipRect(const Rect.fromLTRB(0, _eyeLine, 200, 200));
    _face(canvas, tint: tint);
    canvas.restore();
  }

  static const c = Offset(100, 100);

  Color get _ringColor {
    if (!_alive) return Manga.muted;
    return switch (egg) {
      EasterEgg.hal => _halRed,
      EasterEgg.glados => Manga.white,
      EasterEgg.skynet => _skynetRed,
      EasterEgg.alice => _aliceViolet,
      EasterEgg.nul => _nulGrey,
      _ => _pick(orbRingColors, look.ringColor),
    };
  }

  Color get _faceColor {
    if (!_alive) return Manga.muted;
    return switch (egg) {
      EasterEgg.hal => _halRed,
      EasterEgg.glados => Manga.danger,
      EasterEgg.nul => Manga.paper,
      EasterEgg.alice => const Color(0xFFFF4FA3),
      _ => _pick(orbFaceColors, look.faceColor),
    };
  }

  /// Бегущие штрихи на кольце: у GLADOS — оранжевые.
  Color get _ringDashColor =>
      egg == EasterEgg.glados && _alive ? Manga.danger : Manga.paper;

  static const _halRed = Color(0xFFFF2D2D);
  static const _skynetRed = Color(0xFF8E0E1C);
  static const _aliceViolet = Color(0xFF9B6BFF);
  static const _nulGrey = Color(0xFFB8B8C0);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 200;
    canvas.save();
    canvas.scale(s);
    final wave = math.sin(t * math.pi * 2);

    // аура главной характеристики
    final aura = growth.dominant == null || mood == OrbMood.dead
        ? null
        // НУЛЬ — монохром: даже аура серая
        : (egg == EasterEgg.nul ? _nulGrey : orbAuraColors[growth.dominant]);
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
    if (egg == EasterEgg.byte) _catEars(canvas);
    _body(canvas);
    if (growth.glitch > 0 && mood != OrbMood.dead) {
      // помехи: лицо двоится красным и бирюзовым
      final jitter = 2 + 5 * growth.glitch * math.sin(t * 90).abs();
      canvas.save();
      canvas.translate(-jitter, 0);
      final mono = egg == EasterEgg.nul;
      _faceLooking(canvas,
          tint: (mono ? Manga.muted : const Color(0xFFFF2D2D)).withValues(alpha: 0.6));
      canvas.translate(jitter * 2, 0);
      _faceLooking(canvas, tint: (mono ? _nulGrey : Manga.teal).withValues(alpha: 0.6));
      canvas.restore();
    }
    _faceLooking(canvas);
    if (growth.glitch > 0.3 && mood != OrbMood.dead) _scanlines(canvas);
    if (_alive) {
      switch (egg) {
        case EasterEgg.nul:
          _static(canvas);
        case EasterEgg.skynet:
          _scanner(canvas);
        default:
      }
    }
    _ring(canvas, tilt, front: true);
    if (egg == EasterEgg.alice && _alive) _sparkles(canvas);
    canvas.restore();
  }

  // -------------------------------------------------------------------------
  // Пасхалки на имя
  // -------------------------------------------------------------------------

  /// HAL: один красный светящийся глаз вместо лица.
  void _halEye(Canvas canvas, {Color? tint}) {
    const center = Offset(100, 92);
    final blink = (t * 6) % 1 > 0.96;
    final r = switch (mood) {
      OrbMood.nervous => 8.5,
      OrbMood.evil => 12.5,
      _ => 11.0,
    };
    canvas.save();
    if (blink) {
      canvas.translate(0, center.dy);
      canvas.scale(1, 0.2);
      canvas.translate(0, -center.dy);
    }
    if (tint != null) {
      canvas.drawCircle(center, r, Paint()..color = tint);
      canvas.restore();
      return;
    }
    final pulse = 0.5 + 0.5 * math.sin(t * math.pi * 4);
    canvas.drawCircle(
      center,
      r * 2.4,
      Paint()
        ..shader = RadialGradient(
          colors: [
            _halRed.withValues(alpha: 0.45 + 0.25 * pulse),
            _halRed.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: r * 2.4)),
    );
    canvas.drawCircle(center, r + 3, Paint()..color = const Color(0xFF3A0A0A));
    canvas.drawCircle(center, r, Paint()..color = _halRed);
    canvas.drawCircle(center, r * 0.4, Paint()..color = const Color(0xFFFFD27A));
    canvas.restore();
  }

  /// БАЙТ: кошачьи ушки-антенны над корпусом.
  void _catEars(Canvas canvas) {
    final blink = (t * 3) % 1 > 0.5;
    for (final side in [-1.0, 1.0]) {
      Offset at(double dx, double dy) => Offset(100 + side * dx, dy);
      final ear = Path()
        ..moveTo(at(34, 74).dx, at(34, 74).dy)
        ..lineTo(at(40, 30).dx, at(40, 30).dy)
        ..lineTo(at(8, 56).dx, at(8, 56).dy)
        ..close();
      final inner = Path()
        ..moveTo(at(30, 66).dx, at(30, 66).dy)
        ..lineTo(at(37, 40).dx, at(37, 40).dy)
        ..lineTo(at(16, 56).dx, at(16, 56).dy)
        ..close();
      // антенна на кончике уха: светлый стержень в тёмной обводке
      final stem = Paint()
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..color = Manga.ink;
      canvas.drawLine(at(40, 30), at(44, 16), stem);
      canvas.drawLine(at(40, 30), at(44, 16), stem
        ..strokeWidth = 2
        ..color = Manga.paper);
      canvas.drawCircle(at(44, 16), 5.5, Paint()..color = Manga.ink);
      canvas.drawCircle(
        at(44, 16),
        3.5,
        Paint()
          ..color = !_alive
              ? Manga.muted
              : (blink == (side < 0) ? Manga.acid : Manga.paper),
      );
      canvas.drawPath(
        ear,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeJoin = StrokeJoin.round
          ..color = Manga.ink,
      );
      canvas.drawPath(ear, Paint()..color = Manga.ink);
      canvas.drawPath(
        ear,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round
          ..color = Manga.paper,
      );
      // у погасшего ядра уши серые, как и всё остальное
      canvas.drawPath(inner, Paint()..color = _ringColor);
    }
  }

  /// НУЛЬ: тихие помехи старого экрана поверх монохромного лица.
  void _static(Canvas canvas) {
    final frame = (t * 120).floor();
    var seed = frame * 7919 + 17;
    double next() {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed / 0x7fffffff;
    }

    final dot = Paint()..color = Manga.paper.withValues(alpha: 0.35);
    for (var i = 0; i < 18; i++) {
      canvas.drawRect(
        Rect.fromLTWH(66 + next() * 66, 66 + next() * 66, 1.5 + next() * 2, 1.5),
        dot,
      );
    }
    // редкая полоса-сбой поперёк лица
    if (next() > 0.8) {
      canvas.drawRect(
        Rect.fromLTWH(64, 70 + next() * 56, 72, 1.5),
        Paint()..color = Manga.paper.withValues(alpha: 0.3),
      );
    }
  }

  /// SKYNET: красная линия сканера бежит сверху вниз по корпусу.
  void _scanner(Canvas canvas) {
    final y = 58 + ((t * 3) % 1) * 84;
    canvas.save();
    canvas.clipPath(_shape(44));
    canvas.drawRect(
      Rect.fromLTWH(50, y - 6, 100, 12),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _halRed.withValues(alpha: 0),
            _halRed.withValues(alpha: 0.35),
            _halRed.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromLTWH(50, y - 6, 100, 12)),
    );
    canvas.drawRect(
      Rect.fromLTWH(50, y - 0.75, 100, 1.5),
      Paint()..color = _halRed.withValues(alpha: 0.9),
    );
    canvas.restore();
  }

  /// АЛИСА: мерцающие искорки вокруг ядра.
  void _sparkles(Canvas canvas) {
    const spots = [
      Offset(38, 46),
      Offset(160, 40),
      Offset(170, 128),
      Offset(30, 136),
      Offset(100, 22),
    ];
    for (var i = 0; i < spots.length; i++) {
      final k = (math.sin((t * 2 + i / spots.length) * math.pi * 2) + 1) / 2;
      final r = 3 + 6 * k;
      final p = spots[i];
      final star = Path()
        ..moveTo(p.dx, p.dy - r)
        ..quadraticBezierTo(p.dx, p.dy, p.dx + r, p.dy)
        ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + r)
        ..quadraticBezierTo(p.dx, p.dy, p.dx - r, p.dy)
        ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - r)
        ..close();
      canvas.drawPath(
        star,
        Paint()..color = (i.isEven ? Manga.paper : _aliceViolet).withValues(alpha: 0.4 + 0.6 * k),
      );
    }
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
        // НУЛЬ — монохром: третья луна серая, а не кислотная
        Paint()..color = i == 2 ? (egg == EasterEgg.nul ? _nulGrey : Manga.acid) : Manga.paper,
      );
    }
    if (growth.era >= 3) {
      // «Сингулярность»: внешний ореол из штрихов
      final halo = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = (egg == EasterEgg.nul ? _nulGrey : Manga.acid).withValues(alpha: 0.7);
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
          ..color = _ringDashColor;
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
      old.growth != growth ||
      old.gaze != gaze ||
      old.squint != squint ||
      old.egg != egg;
}
