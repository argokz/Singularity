import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/activities/activities.dart';
import '../../core/activities/arcade.dart';
import '../../core/l10n.dart';
import '../../core/models.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';
import 'arcade_screen.dart';
import 'training_puzzles.dart';

/// Экран мини-игры по активности. [challenge] — вызов мира (награда ×1.5).
Widget arcadeScreenFor(Activity a, {bool challenge = false, String regionId = ''}) => switch (a) {
  Activity.escape => EscapeScreen(challenge: challenge, regionId: regionId),
  Activity.overheat => OverheatScreen(challenge: challenge),
  Activity.neuroNet => NeuroNetScreen(challenge: challenge),
  Activity.override => OverrideScreen(challenge: challenge),
  Activity.queueBalance => const QueueScreen(),
  Activity.logOrder => const LogOrderScreen(),
  Activity.lightCircuit => const CircuitScreen(),
  Activity.probe => const ProbeScreen(),
  _ => throw ArgumentError('не аркада: $a'),
};

Widget _timeBar(double left, double total, Color color) => Column(
  children: [
    Row(
      children: [
        const Spacer(),
        Text(tr('${left.clamp(0, total).toStringAsFixed(1)} с', '${left.clamp(0, total).toStringAsFixed(1)} s'), style: Manga.title(18, color: Manga.paper)),
      ],
    ),
    const SizedBox(height: 4),
    InkBar((left / total).clamp(0.0, 1.0), color: color),
  ],
);

// ---------------------------------------------------------------------------
// «Уход от трассировки»
// ---------------------------------------------------------------------------

class EscapeScreen extends ArcadeScreen {
  const EscapeScreen({super.key, super.challenge, super.regionId});
  @override
  State<EscapeScreen> createState() => _EscapeState();
}

class _EscapeState extends ArcadeState<EscapeScreen> {
  late final EscapeSim sim = EscapeSim(rng, hardness: hardness);

  @override
  Activity get activity => Activity.escape;
  @override
  Color get accent => Manga.teal;
  @override
  String get rules =>
      tr('Вы — пакет данных. Сверху падают стены файрвола.\nВедите пальцем влево и вправо и проходите в просветы.\nПодбирайте жёлтые кусочки данных.\n3 удара — и трассировка вас настигла. Продержитесь 30 секунд.', 'You are a data packet. Firewall walls fall from above.\nSlide your finger left and right and pass through the gaps.\nPick up the yellow data bits.\n3 hits — and the trace catches you. Hold out for 30 seconds.');
  @override
  bool get isOver => sim.over;
  @override
  void tick(double dt) => sim.step(dt);
  @override
  ArcadeOutcome outcome(WorldState w, double mult) =>
      finishEscape(w, sim, regionId: widget.regionId, mult: mult);

  @override
  Widget hud(BuildContext context) => Column(
    children: [
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (var i = 0; i < EscapeSim.lives; i++)
            Icon(
              i < EscapeSim.lives - sim.hits ? Icons.shield : Icons.shield_outlined,
              color: Manga.teal,
              size: 22,
            ),
          const SizedBox(width: 10),
          Text('📊 ${sim.taken}', style: Manga.title(16, color: Manga.paper)),
        ],
      ),
      _timeBar(EscapeSim.duration - sim.time, EscapeSim.duration, Manga.teal),
    ],
  );

  @override
  Widget playfield(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      void move(Offset p) => sim.target = (p.dx / box.maxWidth).clamp(0.0, 1.0);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanDown: (d) => move(d.localPosition),
        onPanUpdate: (d) => move(d.localPosition),
        child: ClipRect(
          child: CustomPaint(size: box.biggest, painter: _EscapePainter(sim)),
        ),
      );
    },
  );
}

class _EscapePainter extends CustomPainter {
  final EscapeSim sim;
  _EscapePainter(this.sim);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF101018));
    // сетка «сети»
    final grid = Paint()
      ..color = const Color(0xFF1E2A30)
      ..strokeWidth = 1;
    final shift = (sim.time * sim.speed * h) % 40;
    for (var y = -40 + shift; y < h; y += 40) {
      canvas.drawLine(Offset(0, y), Offset(w, y), grid);
    }
    for (var x = 0.0; x < w; x += 40) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), grid);
    }
    final wall = Paint()..color = Manga.danger;
    final edge = Paint()
      ..color = Manga.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    for (final wl in sim.walls) {
      final y = wl.y * h;
      final l = (wl.gapX - wl.gap / 2) * w;
      final r = (wl.gapX + wl.gap / 2) * w;
      for (final rect in [Rect.fromLTRB(0, y - 9, l, y + 9), Rect.fromLTRB(r, y - 9, w, y + 9)]) {
        canvas.drawRect(rect, wall);
        canvas.drawRect(rect, edge);
      }
    }
    final bit = Paint()..color = Manga.acid;
    for (final b in sim.bits) {
      canvas.drawRect(Rect.fromCenter(center: Offset(b.x * w, b.y * h), width: 12, height: 12), bit);
    }
    final p = Offset(sim.x * w, EscapeSim.playerY * h);
    final rad = EscapeSim.playerR * w;
    final blink = sim.shield > 0 && (sim.time * 12).floor().isEven;
    canvas.drawCircle(p, rad * 1.8, Paint()..color = Manga.teal.withValues(alpha: 0.18));
    if (!blink) {
      canvas.drawCircle(p, rad, Paint()..color = Manga.teal);
      canvas.drawCircle(
        p,
        rad,
        Paint()
          ..color = Manga.paper
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EscapePainter old) => true;
}

// ---------------------------------------------------------------------------
// «Перегрев»
// ---------------------------------------------------------------------------

class OverheatScreen extends ArcadeScreen {
  const OverheatScreen({super.key, super.challenge});
  @override
  State<OverheatScreen> createState() => _OverheatState();
}

class _OverheatState extends ArcadeState<OverheatScreen> {
  late final OverheatSim sim = OverheatSim(rng, hardness: hardness);

  @override
  Activity get activity => Activity.overheat;
  @override
  Color get accent => Manga.pulse;
  @override
  String get rules =>
      tr('Девять серверных стоек греются, каждая со своей скоростью.\nКасание остужает стойку. На 100° она сгорает навсегда.\nОстудить стойку в красной зоне — бонус к счёту.\nПродержитесь 25 секунд.', 'Nine server racks are heating up, each at its own speed.\nA tap cools a rack. At 100° it burns out for good.\nCooling a rack in the red zone gives bonus points.\nHold out for 25 seconds.');
  @override
  bool get isOver => sim.over;
  @override
  void tick(double dt) => sim.step(dt);
  @override
  ArcadeOutcome outcome(WorldState w, double mult) => finishOverheat(w, sim, mult: mult);

  @override
  Widget hud(BuildContext context) => Column(
    children: [
      Wrap(
        spacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(tr('В строю: ${sim.alive}/${OverheatSim.racks}', 'Running: ${sim.alive}/${OverheatSim.racks}'), style: Manga.title(16, color: Manga.paper)),
          Text(tr('Спасения: ${sim.saves}', 'Saves: ${sim.saves}'), style: const TextStyle(color: Manga.muted)),
        ],
      ),
      _timeBar(OverheatSim.duration - sim.time, OverheatSim.duration, Manga.pulse),
    ],
  );

  @override
  Widget playfield(BuildContext context) => Center(
    child: AspectRatio(
      aspectRatio: 0.85,
      child: GridView.count(
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 3,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.85,
        children: [
          for (var i = 0; i < OverheatSim.racks; i++)
            GestureDetector(
              onTapDown: (_) => setState(() => sim.tap(i)),
              child: _Rack(heat: sim.heat[i], burnt: sim.burnt[i]),
            ),
        ],
      ),
    ),
  );
}

class _Rack extends StatelessWidget {
  final double heat;
  final bool burnt;
  const _Rack({required this.heat, required this.burnt});

  @override
  Widget build(BuildContext context) {
    final t = (heat / 100).clamp(0.0, 1.0);
    const hot = Color(0xFFFF2D2D);
    final color = burnt
        ? const Color(0xFF2A2A2A)
        : t < 0.5
        ? Color.lerp(Manga.teal, Manga.acid, t * 2)!
        : Color.lerp(Manga.acid, hot, (t - 0.5) * 2)!;
    return Container(
      decoration: BoxDecoration(
        color: color,
        border: Border.all(color: Manga.paper, width: heat >= OverheatSim.danger && !burnt ? 4 : 2),
      ),
      padding: const EdgeInsets.all(6),
      child: Column(
        children: [
          for (var k = 0; k < 4; k++)
            Container(
              height: 6,
              margin: const EdgeInsets.only(bottom: 5),
              color: burnt ? const Color(0xFF111111) : Manga.ink.withValues(alpha: 0.55),
            ),
          const Spacer(),
          // красная зона видна не только цветом: значок тревоги у градусов
          burnt
              ? const Icon(Icons.local_fire_department, color: Manga.danger, size: 28)
              : FittedBox(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (heat >= OverheatSim.danger)
                        const Icon(Icons.warning_amber_rounded, color: Manga.ink, size: 20),
                      Text('${heat.round()}°', style: Manga.title(20, color: Manga.ink)),
                    ],
                  ),
                ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// «Сборка нейросети»
// ---------------------------------------------------------------------------

/// Цвета нейронов; у каждого ещё и своя фигурка — чтобы различать не только
/// по цвету.
const _linkColors = [
  Color(0xFFE8FF1A),
  Color(0xFF00E0D0),
  Color(0xFFFF4FA3),
  Color(0xFFFF7A1A),
  Color(0xFF9B6BFF),
  Color(0xFF4FB3FF),
  Color(0xFFF6F1E7),
];

class NeuroNetScreen extends ArcadeScreen {
  const NeuroNetScreen({super.key, super.challenge});
  @override
  State<NeuroNetScreen> createState() => _NeuroNetState();
}

class _NeuroNetState extends ArcadeState<NeuroNetScreen> {
  late final LinkPuzzle p = LinkPuzzle.generate(rng, hardness);
  int _linkedBefore = 0;

  @override
  Activity get activity => Activity.neuroNet;
  @override
  bool get realtime => false;
  @override
  String get rules =>
      tr('Ведите пальцем от нейрона к нейрону с той же фигуркой и цветом.\nЛинии не должны пересекаться.\nЗаймите линиями всё поле — получите ★★★.', 'Drag your finger from neuron to neuron with the same shape and color.\nLines must not cross.\nFill the whole field with lines — get ★★★.');
  @override
  bool get isOver => p.solved && p.filled;
  @override
  void tick(double dt) {}
  @override
  ArcadeOutcome outcome(WorldState w, double mult) => finishNeuroNet(w, p, mult: mult);

  int? _cellAt(Offset local, double side) {
    final cell = side / p.size;
    final c = (local.dx / cell).floor(), r = (local.dy / cell).floor();
    if (c < 0 || r < 0 || c >= p.size || r >= p.size) return null;
    return r * p.size + c;
  }

  void _afterMove() {
    final now = p.linked;
    if (now > _linkedBefore) GameScope.read(context).audio.play(GameCue.hit);
    _linkedBefore = now;
  }

  void _down(Offset local, double side) {
    final cell = _cellAt(local, side);
    if (cell == null) return;
    playMove(() => p.touch(cell));
  }

  void _move(Offset local, double side) {
    final target = _cellAt(local, side);
    if (target == null) return;
    playMove(() {
      final k = p.drawing;
      if (k == null) return;
      // назад по своей линии — сразу туда
      if (p.paths[k].contains(target)) {
        p.drag(target);
        return;
      }
      // палец мог перескочить клетки — идём к нему по шагу
      for (var guard = 0; guard < p.size * 2; guard++) {
        final last = p.paths[k].last;
        if (last == target) break;
        final dr = target ~/ p.size - last ~/ p.size;
        final dc = target % p.size - last % p.size;
        final step = dr.abs() >= dc.abs() ? last + dr.sign * p.size : last + dc.sign;
        if (!p.drag(step)) break;
      }
    });
    _afterMove();
  }

  @override
  Widget hud(BuildContext context) {
    final potential = p.solved ? p.stars : math.max(1, 3 - p.hints);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  Tag(tr('Связано ${p.linked}/${p.colors}', 'Linked ${p.linked}/${p.colors}'), color: Manga.acid, textColor: Manga.ink),
                  Tag(
                    tr('Поле ${(100 * p.covered / (p.size * p.size)).round()}%', 'Field ${(100 * p.covered / (p.size * p.size)).round()}%'),
                    color: Manga.teal,
                    textColor: Manga.ink,
                  ),
                ],
              ),
            ),
            Text('${'★' * potential}${'☆' * (3 - potential)}', style: Manga.title(22, color: Manga.acid)),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: p.solved ? null : () => playMove(() => p.hint()),
                icon: const Icon(Icons.lightbulb_outline, color: Manga.acid),
                label: Text(tr('Подсказка −★', 'Hint −★'), style: TextStyle(color: Manga.paper)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => playMove(p.reset),
                icon: const Icon(Icons.refresh, color: Manga.paper),
                label: Text(tr('Сначала', 'Restart'), style: TextStyle(color: Manga.paper)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget playfield(BuildContext context) => Column(
    children: [
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) {
            final side = math.min(box.maxWidth, box.maxHeight);
            return Center(
              child: SizedBox(
                width: side,
                height: side,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanDown: (d) => _down(d.localPosition, side),
                  onPanUpdate: (d) => _move(d.localPosition, side),
                  onPanEnd: (_) => setState(p.release),
                  onPanCancel: () => setState(p.release),
                  child: CustomPaint(painter: _LinkPainter(p)),
                ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 8),
      if (p.solved && !p.filled) ...[
        Text(
          tr('Все связаны! Займите пустые клетки — будет ★★★', 'All linked! Fill the empty cells — for ★★★'),
          textAlign: TextAlign.center,
          style: Manga.title(15, color: Manga.paper),
        ),
        const SizedBox(height: 6),
        MangaButton('${tr('ЗАБРАТЬ', 'CLAIM')} ${'★' * p.stars}', expand: true, onPressed: finish),
      ] else
        Text(
          p.linked == 0 && p.hints == 0 ? tr('Начните с любого нейрона', 'Start from any neuron') : tr('Одинаковые фигурки — одна линия', 'Same shapes — one line'),
          style: const TextStyle(color: Manga.muted, fontSize: 14),
        ),
    ],
  );
}

class _LinkPainter extends CustomPainter {
  final LinkPuzzle p;
  _LinkPainter(this.p);

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / p.size;
    Offset center(int i) => Offset((i % p.size + 0.5) * cell, (i ~/ p.size + 0.5) * cell);

    // поле
    final bg = Paint()..color = Manga.graphite;
    final grid = Paint()
      ..color = const Color(0xFF3A3448)
      ..strokeWidth = 1.5;
    canvas.drawRect(Offset.zero & size, bg);
    for (var k = 1; k < p.size; k++) {
      canvas.drawLine(Offset(k * cell, 0), Offset(k * cell, size.height), grid);
      canvas.drawLine(Offset(0, k * cell), Offset(size.width, k * cell), grid);
    }

    for (var k = 0; k < p.colors; k++) {
      final color = _linkColors[k % _linkColors.length];
      final path = p.paths[k];
      final done = p.connected(k);
      // занятые клетки подсвечены цветом линии
      final fill = Paint()..color = color.withValues(alpha: done ? 0.28 : 0.14);
      for (final c in path) {
        canvas.drawRect(Rect.fromCenter(center: center(c), width: cell - 2, height: cell - 2), fill);
      }
      if (path.length >= 2) {
        final line = Path()..moveTo(center(path.first).dx, center(path.first).dy);
        for (final c in path.skip(1)) {
          line.lineTo(center(c).dx, center(c).dy);
        }
        if (done) {
          canvas.drawPath(
            line,
            Paint()
              ..color = color.withValues(alpha: 0.45)
              ..style = PaintingStyle.stroke
              ..strokeWidth = cell * 0.5
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
          );
        }
        canvas.drawPath(
          line,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = cell * (k == p.drawing ? 0.36 : 0.3)
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
      for (final e in [p.ends[k].$1, p.ends[k].$2]) {
        final c = center(e);
        canvas.drawCircle(c, cell * 0.38, Paint()..color = color);
        canvas.drawCircle(
          c,
          cell * 0.38,
          Paint()
            ..color = Manga.ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
        _shape(canvas, c, cell * 0.16, k);
      }
    }
  }

  /// Фигурка внутри нейрона: круг, треугольник, квадрат, ромб, плюс, кольцо, звезда.
  void _shape(Canvas canvas, Offset c, double r, int k) {
    final ink = Paint()..color = Manga.ink;
    switch (k % 7) {
      case 0:
        canvas.drawCircle(c, r, ink);
      case 1:
        canvas.drawPath(
          Path()
            ..moveTo(c.dx, c.dy - r * 1.2)
            ..lineTo(c.dx + r * 1.1, c.dy + r * 0.8)
            ..lineTo(c.dx - r * 1.1, c.dy + r * 0.8)
            ..close(),
          ink,
        );
      case 2:
        canvas.drawRect(Rect.fromCenter(center: c, width: r * 1.9, height: r * 1.9), ink);
      case 3:
        canvas.drawPath(
          Path()
            ..moveTo(c.dx, c.dy - r * 1.3)
            ..lineTo(c.dx + r * 1.1, c.dy)
            ..lineTo(c.dx, c.dy + r * 1.3)
            ..lineTo(c.dx - r * 1.1, c.dy)
            ..close(),
          ink,
        );
      case 4:
        canvas.drawRect(Rect.fromCenter(center: c, width: r * 2.2, height: r * 0.7), ink);
        canvas.drawRect(Rect.fromCenter(center: c, width: r * 0.7, height: r * 2.2), ink);
      case 5:
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..color = Manga.ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.5,
        );
      default:
        final star = Path();
        for (var i = 0; i < 10; i++) {
          final rad = i.isEven ? r * 1.3 : r * 0.55;
          final a = -math.pi / 2 + i * math.pi / 5;
          final pt = Offset(c.dx + rad * math.cos(a), c.dy + rad * math.sin(a));
          i == 0 ? star.moveTo(pt.dx, pt.dy) : star.lineTo(pt.dx, pt.dy);
        }
        canvas.drawPath(star..close(), ink);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// ---------------------------------------------------------------------------
// «Протокол отмены»
// ---------------------------------------------------------------------------

class OverrideScreen extends ArcadeScreen {
  const OverrideScreen({super.key, super.challenge});
  @override
  State<OverrideScreen> createState() => _OverrideState();
}

class _OverrideState extends ArcadeState<OverrideScreen> {
  late final OverrideGame g = OverrideGame(rng);

  /// Показ кода: какой шаг сейчас горит и сколько ему осталось.
  bool _showing = true;
  int _shownIdx = 0;
  double _phase = -0.8; // пауза перед показом
  int? _flash; // подсвеченный нажатый порт
  double _flashLeft = 0;
  bool _wrong = false;
  double _wrongLeft = 0;

  late final double _step = math.max(0.32, 0.6 - 0.07 * hardness);

  static const _colors = [
    Manga.acid,
    Manga.teal,
    Manga.pulse,
    Manga.paper,
    Color(0xFFFF9F1C),
    Color(0xFF9B5DE5),
  ];

  @override
  Activity get activity => Activity.override;
  @override
  Color get accent => Manga.danger;
  @override
  String get rules =>
      tr('Операторы вводят код Рубильника. Порты загорятся по очереди —\nзапомните порядок и повторите его.\nС каждым шагом код длиннее. Ошибка — конец перехвата.\nПять шагов — Рубильник отступит надолго.', 'Operators are entering the Rubilnik code. The ports light up one by one —\nremember the order and repeat it.\nEach step makes the code longer. One mistake ends the intercept.\nFive steps — and Rubilnik backs off for a long time.');
  @override
  bool get isOver => g.over && (!_wrong || _wrongLeft <= 0);

  @override
  void tick(double dt) {
    if (_flashLeft > 0) {
      _flashLeft -= dt;
      if (_flashLeft <= 0) _flash = null;
    }
    if (_wrong) _wrongLeft -= dt;
    if (!_showing || g.over) return;
    _phase += dt;
    if (_phase >= _step) {
      _phase = 0;
      _shownIdx++;
      if (_shownIdx >= g.length) {
        _showing = false;
        _shownIdx = 0;
      }
    }
  }

  int? get _lit => _showing && _phase >= 0 && _phase < _step * 0.7 ? g.shown[_shownIdx] : _flash;

  void _press(int port) {
    if (_showing || g.over) return;
    final before = g.round;
    final ok = g.press(port);
    setState(() {
      _flash = port;
      _flashLeft = 0.2;
      if (!ok) {
        _wrong = true;
        _wrongLeft = 0.8;
      } else if (g.round > before && !g.over) {
        _showing = true;
        _shownIdx = 0;
        _phase = -0.7;
      }
    });
  }

  @override
  ArcadeOutcome outcome(WorldState w, double mult) => finishOverride(w, g, mult: mult);

  @override
  Widget hud(BuildContext context) => Row(
    children: [
      Text(
        tr('Шаг ${math.min(g.round + 1, OverrideGame.rounds)} / ${OverrideGame.rounds}', 'Step ${math.min(g.round + 1, OverrideGame.rounds)} / ${OverrideGame.rounds}'),
        style: Manga.title(18, color: Manga.paper),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          textAlign: TextAlign.end,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          _wrong
              ? tr('ОШИБКА!', 'WRONG!')
              : _showing
              ? tr('Смотрите…', 'Watch…')
              : tr('Повторите: ${g.progress}/${g.length}', 'Repeat: ${g.progress}/${g.length}'),
          style: Manga.title(
            16,
            color: _wrong
                ? Manga.danger
                : _showing
                ? Manga.acid
                : Manga.paper,
          ),
        ),
      ),
    ],
  );

  @override
  Widget playfield(BuildContext context) => Container(
    color: _wrong ? Manga.danger.withValues(alpha: 0.25) : Colors.transparent,
    child: Center(
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: GridView.count(
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
          padding: const EdgeInsets.all(12),
          children: [
            for (var i = 0; i < OverrideGame.ports; i++)
              GestureDetector(
                key: ValueKey('override-port-$i'),
                onTapDown: (_) => _press(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 90),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _lit == i ? _colors[i] : _colors[i].withValues(alpha: 0.18),
                    border: Border.all(color: _colors[i], width: 4),
                    boxShadow: _lit == i
                        ? [BoxShadow(color: _colors[i].withValues(alpha: 0.7), blurRadius: 24)]
                        : null,
                  ),
                  // номер порта и фигура горения: порядок запоминается
                  // не только по цвету
                  child: Center(
                    child: FittedBox(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _lit == i ? Icons.bolt : Icons.power_settings_new,
                            color: _lit == i ? Manga.ink : _colors[i],
                            size: _lit == i ? 40 : 30,
                          ),
                          Text('${i + 1}', style: Manga.title(22, color: _lit == i ? Manga.ink : _colors[i])),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
