import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/activities/activities.dart';
import '../../core/activities/arcade.dart';
import '../../core/activities/training_puzzles.dart';
import '../../core/l10n.dart';
import '../../core/models.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';
import 'arcade_screen.dart';

abstract class _PuzzleState<T extends ArcadeScreen> extends ArcadeState<T> {
  @override
  bool get realtime => false;

  @override
  void tick(double dt) {}

  Widget status(String label) =>
      Text(label, style: Manga.title(16, color: Manga.paper));

  /// Звёзды, которые ещё можно получить, и кнопка подсказки.
  Widget hintBar({required int stars, required VoidCallback? onHint}) => Row(
    children: [
      Text(
        '${'★' * stars}${'☆' * (3 - stars)}',
        style: Manga.title(22, color: Manga.acid),
      ),
      const SizedBox(width: 8),
      // кнопка прижата вправо; при крупном шрифте подпись переносится внутри неё
      Expanded(
        child: Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
            onPressed: onHint == null ? null : () => playMove(onHint),
            icon: const Icon(Icons.lightbulb_outline, color: Manga.acid),
            label: Text(
              tr('Подсказка −★', 'Hint −★'),
              style: TextStyle(color: Manga.paper),
            ),
          ),
        ),
      ),
    ],
  );
}

class QueueScreen extends ArcadeScreen {
  const QueueScreen({super.key});

  @override
  State<QueueScreen> createState() => _QueueState();
}

class _QueueState extends _PuzzleState<QueueScreen> {
  late final _puzzle = QueuePuzzle.generate(rng, hardness);
  int? _hinted;

  @override
  Activity get activity => Activity.queueBalance;
  @override
  String get rules =>
      tr('Все задачи свалены на чашу А — сервер перекосило.\nКасайтесь задач, чтобы перекладывать их на чашу Б и обратно.\nВыровняйте весы! Чем меньше перекладываний — тем больше звёзд.', 'All tasks are piled on pan A — the server is lopsided.\nTap tasks to move them to pan B and back.\nBalance the scales! Fewer moves — more stars.');
  @override
  bool get isOver => _puzzle.solved;
  @override
  ArcadeOutcome outcome(WorldState w, double mult) => _puzzle.finish(w);

  int get _potential => math.max(1, 3 - _puzzle.hints);

  @override
  Widget hud(BuildContext context) =>
      hintBar(stars: _potential, onHint: () => _hinted = _puzzle.hint());

  Widget _job(int i) => _queueJob(
    index: i,
    load: _puzzle.jobs[i],
    second: _puzzle.inSecond(i),
    hinted: _hinted == i,
    onTap: () => playMove(() {
      _puzzle.toggle(i);
      if (_hinted == i) _hinted = null;
    }),
  );

  Widget _pan(String name, bool second, Color color) {
    final load = second ? _puzzle.secondLoad : _puzzle.firstLoad;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          border: Border.all(color: color, width: 3),
          color: color.withValues(alpha: 0.08),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('$name · $load', style: Manga.title(18, color: color)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < _puzzle.jobs.length; i++)
                  if (_puzzle.inSecond(i) == second) _job(i),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget playfield(BuildContext context) {
    final diff = _puzzle.firstLoad - _puzzle.secondLoad;
    return ListView(
      children: [
        SizedBox(
          height: 150,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: (diff / _puzzle.target).clamp(-1.0, 1.0) * 0.22),
            duration: const Duration(milliseconds: 350),
            curve: Curves.elasticOut,
            builder: (_, tilt, _) =>
                CustomPaint(painter: _ScalePainter(tilt), size: Size.infinite),
          ),
        ),
        Center(
          child: Text(
            diff == 0
                ? tr('Ровно!', 'Balanced!')
                : diff > 0
                ? tr('Чаша А тяжелее на $diff', 'Pan A is heavier by $diff')
                : tr('Чаша Б тяжелее на ${-diff}', 'Pan B is heavier by ${-diff}'),
            style: Manga.title(18, color: Manga.paper),
          ),
        ),
        const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _pan(tr('А', 'A'), false, Manga.acid),
              const SizedBox(width: 8),
              _pan(tr('Б', 'B'), true, Manga.teal),
            ],
          ),
        ),
      ],
    );
  }
}

/// Весы: коромысло наклоняется к тяжёлой чаше.
class _ScalePainter extends CustomPainter {
  final double tilt; // >0 — тяжелее левая чаша (А)
  _ScalePainter(this.tilt);

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = Offset(size.width / 2, 48);
    final stand = Paint()..color = Manga.paper;
    canvas.drawPath(
      Path()
        ..moveTo(pivot.dx, pivot.dy)
        ..lineTo(pivot.dx - 22, size.height - 6)
        ..lineTo(pivot.dx + 22, size.height - 6)
        ..close(),
      stand,
    );
    final half = size.width * 0.36;
    final dx = half * math.cos(tilt), dy = half * math.sin(tilt);
    final left = Offset(pivot.dx - dx, pivot.dy + dy);
    final right = Offset(pivot.dx + dx, pivot.dy - dy);
    canvas.drawLine(
      left,
      right,
      Paint()
        ..color = Manga.paper
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round,
    );
    void pan(Offset at, Color color) {
      final rope = Paint()
        ..color = Manga.muted
        ..strokeWidth = 2;
      final bowl = Offset(at.dx, at.dy + 46);
      canvas.drawLine(at, bowl.translate(-30, 0), rope);
      canvas.drawLine(at, bowl.translate(30, 0), rope);
      canvas.drawArc(
        Rect.fromCenter(center: bowl, width: 72, height: 30),
        0,
        math.pi,
        true,
        Paint()..color = color,
      );
    }

    pan(left, Manga.acid);
    pan(right, Manga.teal);
    canvas.drawCircle(pivot, 8, Paint()..color = Manga.danger);
  }

  @override
  bool shouldRepaint(_ScalePainter old) => old.tilt != tilt;
}

Widget _queueJob({
  required int index,
  required int load,
  required bool second,
  required bool hinted,
  required VoidCallback onTap,
}) => Semantics(
  key: ValueKey('queue-job-$index'),
  button: true,
  label: tr('Задача с нагрузкой $load, на чаше ${second ? 'Б' : 'А'}', 'Task with load $load, on pan ${second ? 'B' : 'A'}'),
  child: Material(
    color: second ? Manga.teal : Manga.acid,
    shape: hinted
        ? const RoundedRectangleBorder(
            side: BorderSide(color: Manga.danger, width: 4),
          )
        : null,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        width: 52,
        height: 52,
        child: Center(
          child: Text('$load', style: Manga.title(22, color: Manga.ink)),
        ),
      ),
    ),
  ),
);

class LogOrderScreen extends ArcadeScreen {
  const LogOrderScreen({super.key});

  @override
  State<LogOrderScreen> createState() => _LogOrderState();
}

class _LogOrderState extends _PuzzleState<LogOrderScreen> {
  late final _puzzle = StripPuzzle.generate(rng, hardness);
  bool _glued = false;

  @override
  Activity get activity => Activity.logOrder;
  @override
  String get rules =>
      tr('Кадр с камеры из журнала порезали на полосы и перемешали.\nКоснитесь двух полос — они поменяются местами.\nСоберите картинку целиком!', 'A camera frame from the log was cut into strips and shuffled.\nTap two strips to swap them.\nRebuild the whole picture!');
  // итог показываем не сразу: пусть картинка «склеится» у игрока на глазах
  @override
  bool get isOver => false;
  @override
  ArcadeOutcome outcome(WorldState w, double mult) => _puzzle.finish(w);

  void _afterMove() {
    if (!_puzzle.solved || _glued) return;
    _glued = true;
    GameScope.read(context).audio.play(GameCue.success);
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (mounted) finish();
    });
  }

  int get _placed => [
    for (var i = 0; i < _puzzle.count; i++)
      if (_puzzle.inPlace(i)) i,
  ].length;

  @override
  Widget hud(BuildContext context) => Column(
    children: [
      status(
        tr('На месте: $_placed/${_puzzle.count}  ·  Обменов: ${_puzzle.moves}',
            'In place: $_placed/${_puzzle.count}  ·  Swaps: ${_puzzle.moves}'),
      ),
      const SizedBox(height: 4),
      hintBar(
        stars: math.max(1, 3 - _puzzle.hints),
        onHint: _glued ? null : () => _puzzle.hint(),
      ),
    ],
  );

  @override
  Widget playfield(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final preview = StripPuzzle.previewFor(hardness);
      final width = box.maxWidth;
      final height = math.min(
        width * 1.1,
        box.maxHeight - (preview ? 120 : 20),
      );
      final gap = _glued ? 0.0 : 4.0;
      // касание — вся ячейка вместе с зазором: семь полос поздней эпохи
      // на телефоне 360 dp всё равно шире пальца (48 dp)
      final slotW = width / _puzzle.count;
      return Column(
        children: [
          if (preview) ...[
            Row(
              children: [
                SizedBox(
                  width: 90,
                  height: 90,
                  child: CustomPaint(
                    painter: _SnapshotPainter(_puzzle.picture),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr('Вот как кадр выглядел целиком', 'This is how the whole frame looked'),
                    style: TextStyle(color: Manga.muted, fontSize: 14),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            width: width,
            height: height,
            child: Row(
              children: [
                for (var pos = 0; pos < _puzzle.count; pos++)
                  _strip(pos, slotW, gap, height),
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _strip(int pos, double slot, double gap, double h) {
    final id = _puzzle.order[pos];
    final chosen = _puzzle.selected == pos;
    return SizedBox(
      width: slot,
      height: h,
      child: Semantics(
        key: ValueKey('strip-$pos'),
        button: true,
        label: chosen
            ? tr('Полоса ${pos + 1}, выбрана', 'Strip ${pos + 1}, selected')
            : tr('Полоса ${pos + 1}', 'Strip ${pos + 1}'),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => playMove(() {
            _puzzle.tap(pos);
            _afterMove();
          }),
          // зазор между полосами — внутри касания; при склейке он схлопывается
          child: AnimatedPadding(
            duration: const Duration(milliseconds: 300),
            padding: EdgeInsets.symmetric(horizontal: gap / 2),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              transform: Matrix4.translationValues(0, chosen ? -14 : 0, 0),
              foregroundDecoration: BoxDecoration(
                border: chosen ? Border.all(color: Manga.acid, width: 4) : null,
              ),
              child: ClipRect(
                child: CustomPaint(
                  painter: _SnapshotPainter(
                    _puzzle.picture,
                    strip: id,
                    strips: _puzzle.count,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Кадры с камер. Рисуем целиком или одну вертикальную полосу [strip].
class _SnapshotPainter extends CustomPainter {
  final int picture;
  final int? strip;
  final int strips;
  _SnapshotPainter(this.picture, {this.strip, this.strips = 1});

  @override
  void paint(Canvas canvas, Size size) {
    // полоса: растягиваем «полотно» на всю ширину кадра и сдвигаем
    final full = strip == null ? size : Size(size.width * strips, size.height);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (strip != null) canvas.translate(-size.width * strip!, 0);
    switch (picture % StripPuzzle.pictures) {
      case 0:
        _mascot(canvas, full);
      case 1:
        _city(canvas, full);
      case 2:
        _rocket(canvas, full);
      case 3:
        _mountains(canvas, full);
      default:
        _servers(canvas, full);
    }
    canvas.restore();
  }

  Paint _p(Color c) => Paint()..color = c;
  Paint _line(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round;

  void _sky(Canvas canvas, Size s, Color top, Color bottom) {
    canvas.drawRect(
      Offset.zero & s,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ).createShader(Offset.zero & s),
    );
  }

  /// ИИ ВОСХОД: лицо с кольцом и звёздами.
  void _mascot(Canvas canvas, Size s) {
    _sky(canvas, s, const Color(0xFF1A1030), Manga.pulse);
    final c = Offset(s.width * 0.5, s.height * 0.48);
    final r = s.shortestSide * 0.3;
    for (var i = 0; i < 14; i++) {
      canvas.drawCircle(
        Offset(
          s.width * ((i * 37) % 100) / 100,
          s.height * ((i * 53) % 90) / 100,
        ),
        2.5 + i % 3,
        _p(Manga.paper),
      );
    }
    canvas.drawCircle(c, r * 1.15, _p(Manga.acid));
    canvas.drawCircle(c, r, _p(Manga.ink));
    canvas.drawRect(
      Rect.fromCenter(
        center: c.translate(-r * 0.35, -r * 0.2),
        width: r * 0.22,
        height: r * 0.4,
      ),
      _p(Manga.paper),
    );
    canvas.drawRect(
      Rect.fromCenter(
        center: c.translate(r * 0.35, -r * 0.25),
        width: r * 0.3,
        height: r * 0.16,
      ),
      _p(Manga.paper),
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: c.translate(0, r * 0.15),
        width: r * 1.1,
        height: r * 0.8,
      ),
      0.3,
      2.5,
      false,
      _line(Manga.acid, r * 0.12),
    );
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-0.35);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: s.width * 1.0,
        height: r * 0.7,
      ),
      _line(Manga.teal, r * 0.16),
    );
    canvas.restore();
  }

  /// Ночной город: дома с окнами, луна, падающая звезда.
  void _city(Canvas canvas, Size s) {
    _sky(canvas, s, const Color(0xFF0B1030), const Color(0xFF3A2470));
    canvas.drawCircle(
      Offset(s.width * 0.78, s.height * 0.2),
      s.shortestSide * 0.12,
      _p(Manga.paper),
    );
    canvas.drawLine(
      Offset(s.width * 0.05, s.height * 0.08),
      Offset(s.width * 0.6, s.height * 0.32),
      _line(Manga.acid, 4),
    );
    const heights = [0.45, 0.6, 0.38, 0.72, 0.5, 0.65, 0.42, 0.55];
    const colors = [Manga.graphite, Color(0xFF2B2440), Color(0xFF1E2A3A)];
    final w = s.width / heights.length;
    for (var i = 0; i < heights.length; i++) {
      final top = s.height * (1 - heights[i]);
      canvas.drawRect(
        Rect.fromLTWH(i * w, top, w + 1, s.height - top),
        _p(colors[i % 3]),
      );
      for (var y = top + 12; y < s.height - 14; y += 22) {
        for (var x = i * w + 8; x < (i + 1) * w - 10; x += 16) {
          if ((x * 7 + y * 3).round() % 5 != 0) {
            canvas.drawRect(
              Rect.fromLTWH(x, y, 7, 9),
              _p(i.isEven ? Manga.acid : Manga.teal),
            );
          }
        }
      }
    }
    canvas.drawRect(
      Rect.fromLTWH(0, s.height * 0.9, s.width, s.height * 0.1),
      _p(Manga.danger),
    );
  }

  /// Ракета летит по диагонали мимо планеты.
  void _rocket(Canvas canvas, Size s) {
    _sky(canvas, s, const Color(0xFF060814), const Color(0xFF14304A));
    for (var i = 0; i < 18; i++) {
      canvas.drawCircle(
        Offset(
          s.width * ((i * 29 + 7) % 100) / 100,
          s.height * ((i * 41 + 13) % 100) / 100,
        ),
        2 + i % 2,
        _p(Manga.paper),
      );
    }
    canvas.drawCircle(
      Offset(s.width * 0.2, s.height * 0.78),
      s.shortestSide * 0.28,
      _p(Manga.pulse),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(s.width * 0.2, s.height * 0.78),
        width: s.shortestSide * 0.9,
        height: s.shortestSide * 0.16,
      ),
      _line(Manga.acid, 6),
    );
    canvas.save();
    canvas.translate(s.width * 0.6, s.height * 0.5);
    canvas.rotate(0.7);
    final b = s.shortestSide * 0.85;
    canvas.drawPath(
      Path()
        ..moveTo(0, -b * 0.34)
        ..quadraticBezierTo(b * 0.13, -b * 0.18, b * 0.11, b * 0.18)
        ..lineTo(-b * 0.11, b * 0.18)
        ..quadraticBezierTo(-b * 0.13, -b * 0.18, 0, -b * 0.34),
      _p(Manga.paper),
    );
    canvas.drawCircle(Offset(0, -b * 0.08), b * 0.05, _p(Manga.teal));
    canvas.drawPath(
      Path()
        ..moveTo(-b * 0.09, b * 0.18)
        ..lineTo(0, b * 0.42)
        ..lineTo(b * 0.09, b * 0.18)
        ..close(),
      _p(Manga.danger),
    );
    canvas.restore();
  }

  /// Горы, солнце и река.
  void _mountains(Canvas canvas, Size s) {
    _sky(canvas, s, const Color(0xFF7FD6FF), const Color(0xFFFFE3A3));
    canvas.drawCircle(
      Offset(s.width * 0.72, s.height * 0.26),
      s.shortestSide * 0.14,
      _p(Manga.danger),
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, s.height * 0.75)
        ..lineTo(s.width * 0.3, s.height * 0.3)
        ..lineTo(s.width * 0.55, s.height * 0.62)
        ..lineTo(s.width * 0.8, s.height * 0.38)
        ..lineTo(s.width, s.height * 0.7)
        ..lineTo(s.width, s.height)
        ..lineTo(0, s.height)
        ..close(),
      _p(const Color(0xFF3A6B4A)),
    );
    canvas.drawPath(
      Path()
        ..moveTo(s.width * 0.24, s.height * 0.39)
        ..lineTo(s.width * 0.3, s.height * 0.3)
        ..lineTo(s.width * 0.36, s.height * 0.38)
        ..close(),
      _p(Manga.paper),
    );
    canvas.drawPath(
      Path()
        ..moveTo(-10, s.height * 0.95)
        ..cubicTo(
          s.width * 0.3,
          s.height * 0.7,
          s.width * 0.6,
          s.height * 1.05,
          s.width + 10,
          s.height * 0.8,
        ),
      _line(Manga.teal, s.shortestSide * 0.07),
    );
  }

  /// Серверная: стойки с огоньками и кабели дугами.
  void _servers(Canvas canvas, Size s) {
    _sky(canvas, s, Manga.ink, Manga.graphite);
    const racks = 5;
    final w = s.width / racks;
    for (var i = 0; i < racks; i++) {
      final r = Rect.fromLTWH(
        i * w + w * 0.12,
        s.height * (0.2 + 0.06 * (i % 2)),
        w * 0.76,
        s.height * 0.7,
      );
      canvas.drawRect(r, _p(const Color(0xFF2E2840)));
      for (var y = r.top + 14; y < r.bottom - 10; y += 26) {
        canvas.drawRect(
          Rect.fromLTWH(r.left + 8, y, r.width - 16, 14),
          _p(Manga.ink),
        );
        canvas.drawCircle(
          Offset(r.right - 16, y + 7),
          4,
          _p([Manga.acid, Manga.teal, Manga.danger][(i + y.round()) % 3]),
        );
      }
    }
    for (var k = 0; k < 3; k++) {
      canvas.drawPath(
        Path()
          ..moveTo(0, s.height * (0.12 + 0.05 * k))
          ..quadraticBezierTo(
            s.width * 0.5,
            s.height * (0.45 + 0.1 * k),
            s.width,
            s.height * (0.1 + 0.06 * k),
          ),
        _line([Manga.pulse, Manga.acid, Manga.teal][k], 6),
      );
    }
  }

  @override
  bool shouldRepaint(_SnapshotPainter old) =>
      old.picture != picture || old.strip != strip || old.strips != strips;
}

class CircuitScreen extends ArcadeScreen {
  const CircuitScreen({super.key});

  @override
  State<CircuitScreen> createState() => _CircuitState();
}

class _CircuitState extends _PuzzleState<CircuitScreen> {
  late final _puzzle = CircuitPuzzle.generate(rng, hardness);
  int? _hinted;

  @override
  Activity get activity => Activity.lightCircuit;
  @override
  String get rules =>
      tr('Погасите все лампы!\nНажатие переключает лампу и её соседей крестиком: сверху, снизу, слева и справа.\nЧем меньше нажатий — тем больше звёзд.', 'Turn off all the lamps!\nA tap toggles the lamp and its neighbors in a cross: above, below, left and right.\nFewer taps — more stars.');
  @override
  bool get isOver => _puzzle.solved;
  @override
  ArcadeOutcome outcome(WorldState w, double mult) => _puzzle.finish(w);

  @override
  Widget hud(BuildContext context) => Column(
    children: [
      status(tr('Горит: ${_puzzle.remaining}  ·  Нажатий: ${_puzzle.moves}', 'Lit: ${_puzzle.remaining}  ·  Taps: ${_puzzle.moves}')),
      const SizedBox(height: 4),
      hintBar(
        stars: math.max(1, 3 - _puzzle.hints),
        onHint: () => _hinted = _puzzle.hint(),
      ),
    ],
  );

  @override
  Widget playfield(BuildContext context) => _Board(
    size: _puzzle.size,
    buildCell: (index) {
      final lit = _puzzle.lit(index);
      final hinted = _hinted == index;
      return _Cell(
        label:
            '${tr('Ряд ${index ~/ _puzzle.size + 1}, столбец ${index % _puzzle.size + 1}', 'Row ${index ~/ _puzzle.size + 1}, column ${index % _puzzle.size + 1}')}, '
            '${lit ? tr('горит', 'lit') : tr('погасла', 'off')}'
            '${hinted ? tr(', подсказка', ', hint') : ''}',
        icon: hinted
            ? Icons.touch_app
            : (lit ? Icons.light_mode : Icons.circle_outlined),
        color: hinted ? Manga.danger : (lit ? Manga.acid : Manga.graphite),
        foreground: lit || hinted ? Manga.ink : Manga.paper,
        onTap: () => playMove(() {
          _puzzle.toggle(index);
          _hinted = null;
        }),
      );
    },
  );
}

class ProbeScreen extends ArcadeScreen {
  const ProbeScreen({super.key});

  @override
  State<ProbeScreen> createState() => _ProbeState();
}

class _ProbeState extends _PuzzleState<ProbeScreen> {
  late final _puzzle = ProbePuzzle.generate(rng, hardness);

  @override
  Activity get activity => Activity.probe;
  @override
  String get rules =>
      tr('Перемещайте зонд на соседние клетки в белой рамке. Возьмите оба образца и доберитесь до выхода. Каждый шаг тратит заряд.', 'Move the probe to neighboring cells in the white frame. Grab both samples and reach the exit. Every step uses charge.');
  @override
  bool get isOver => _puzzle.over;
  @override
  ArcadeOutcome outcome(WorldState w, double mult) => _puzzle.finish(w);

  @override
  Widget hud(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 6,
    children: [
      Tag(
        tr('Заряд ${_puzzle.battery}', 'Charge ${_puzzle.battery}'),
        color: _puzzle.battery <= 3 ? Manga.pulse : Manga.acid,
        textColor: Manga.ink,
      ),
      Tag(
        tr('Образцы ${_puzzle.collected.length}/${_puzzle.samples.length}', 'Samples ${_puzzle.collected.length}/${_puzzle.samples.length}'),
        color: Manga.teal,
        textColor: Manga.ink,
      ),
    ],
  );

  @override
  Widget playfield(BuildContext context) => ListView(
    children: [
      const SizedBox(height: 8),
      _Board(size: ProbePuzzle.size, buildCell: _tile),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 7,
        children: [
          _Legend(Icons.diamond_outlined, tr('Образец', 'Sample')),
          _Legend(Icons.flag_outlined, tr('Выход', 'Exit')),
          _Legend(Icons.block, tr('Стена', 'Wall')),
        ],
      ),
    ],
  );

  Widget _tile(int index) {
    final movable = _puzzle.canMove(index);
    final (label, icon) = switch (index) {
      _ when index == _puzzle.position => (tr('зонд', 'probe'), Icons.explore),
      _ when index == _puzzle.exit => (tr('выход', 'exit'), Icons.flag_outlined),
      _ when _puzzle.walls.contains(index) => (tr('стена', 'wall'), Icons.block),
      _
          when _puzzle.samples.contains(index) &&
              !_puzzle.collected.contains(index) =>
        (tr('образец', 'sample'), Icons.diamond_outlined),
      _ => (tr('свободно', 'empty'), Icons.circle_outlined),
    };
    final on = movable || index == _puzzle.position;
    return _Cell(
      label:
          '${tr('Ряд ${index ~/ ProbePuzzle.size + 1}, столбец ${index % ProbePuzzle.size + 1}', 'Row ${index ~/ ProbePuzzle.size + 1}, column ${index % ProbePuzzle.size + 1}')}, $label'
          '${movable ? tr(', можно шагнуть', ', can step') : ''}',
      icon: icon,
      outlined: movable,
      color: index == _puzzle.position
          ? Manga.acid
          : movable
          ? Manga.teal
          : Manga.graphite,
      foreground: on ? Manga.ink : Manga.paper,
      onTap: movable ? () => playMove(() => _puzzle.move(index)) : null,
    );
  }
}

class _Board extends StatelessWidget {
  final int size;
  final Widget Function(int) buildCell;

  const _Board({required this.size, required this.buildCell});

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 328),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: size * size,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: size,
          crossAxisSpacing: 5,
          mainAxisSpacing: 5,
        ),
        itemBuilder: (_, index) => buildCell(index),
      ),
    ),
  );
}

class _Cell extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final Color foreground;
  final VoidCallback? onTap;

  /// Рамка-подсказка «сюда можно» — чтобы это читалось не только цветом.
  final bool outlined;

  const _Cell({
    required this.label,
    required this.icon,
    required this.color,
    required this.foreground,
    required this.onTap,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    enabled: onTap != null,
    child: Material(
      color: color,
      shape: outlined
          ? const Border.fromBorderSide(
              BorderSide(color: Manga.paper, width: 3),
            )
          : null,
      child: InkWell(
        onTap: onTap,
        child: Center(child: Icon(icon, color: foreground, size: 24)),
      ),
    ),
  );
}

class _Legend extends StatelessWidget {
  final IconData icon;
  final String label;
  const _Legend(this.icon, this.label);

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 17, color: Manga.paper),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(color: Manga.paper, fontSize: 12)),
    ],
  );
}
