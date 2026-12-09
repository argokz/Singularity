import 'dart:async';
import 'package:material_ui/material_ui.dart';

import '../../core/activities/activities.dart';
import '../../core/l10n.dart';
import '../../core/models.dart';
import '../../core/rng.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';
import 'activity_result.dart';
import 'activity_pause.dart';

/// «Взлом»: поворачивай узлы, чтобы ток дошёл от входа к выходу.
class HackScreen extends StatefulWidget {
  const HackScreen({super.key});

  @override
  State<HackScreen> createState() => _HackScreenState();
}

class _HackScreenState extends State<HackScreen> with PauseInBackground<HackScreen> {
  static const _seconds = 35;
  late final HackPuzzle _p;
  late int _left = _seconds * 10;
  Timer? _timer;
  Effects? _result;
  bool _solved = false;

  @override
  void initState() {
    super.initState();
    watchLifecycle();
    final w = GameScope.read(context).world!;
    final size = w.era.index >= 2 ? 5 : 4; // поздние эпохи — сложнее
    _p = HackPuzzle.generate(size, Rng(DateTime.now().microsecondsSinceEpoch & 0x7fffffff));
  }

  bool _started = false;
  VoidCallback? _restoreTheme;

  /// Таймер идёт только после «Старт»: правила можно спокойно прочитать.
  bool _starting = false;

  /// «Старт» списывает попытку; таймер идёт только после него.
  Future<void> _start() async {
    if (_started || _finishing || _starting) return;
    _starting = true;
    final game = GameScope.read(context);
    final ok = await game.startActivity(Activity.hack);
    _starting = false;
    if (!mounted) return;
    if (!ok) {
      Navigator.of(context).pop();
      return;
    }
    _restoreTheme = game.audio.useTheme(MusicTheme.action);
    setState(() => _started = true);
    _runTimer();
  }

  void _runTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_result != null || suspended) return;
      setState(() => _left--);
      if (_left <= 0) _finish();
    });
  }

  @override
  bool get roundRunning => _started && _result == null && !_finishing;

  @override
  void suspendRound() => _timer?.cancel();

  @override
  void resumeRound() {
    if (roundRunning) _runTimer();
  }

  /// «Выйти» до «Старта» — бесплатно; после — итог по сделанному.
  void _exit() {
    if (_result != null || _finishing || _starting) return;
    if (!_started) {
      GameScope.read(context).leaveActivity();
      Navigator.of(context).pop();
      return;
    }
    _finish();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _restoreTheme?.call();
    super.dispose();
  }

  void _tap(int r, int c) {
    if (_result != null || _finishing || suspended) return;
    setState(() => _p.rotate(r, c));
    if (_p.solved) {
      _solved = true;
      _finish();
    }
  }

  /// Итог засчитывается ровно один раз (таймер, последний ход и «назад»
  /// могут сработать одновременно).
  bool _finishing = false;

  Future<void> _finish() async {
    if (_result != null || _finishing) return;
    _finishing = true;
    _timer?.cancel();
    _restoreTheme?.call();
    final share = _left / (_seconds * 10);
    final e = await GameScope.read(context)
        .finishActivity((w) => finishHack(w, solved: _solved, timeLeftShare: share));
    if (mounted) setState(() => _result = e);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _result != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exit();
      },
      child: Scaffold(
        backgroundColor: Manga.ink,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Manga.ink,
          actions: [
            if (_result == null)
              TextButton(
                onPressed: _finishing ? null : _exit,
                child: Text(tr('Выйти', 'Exit'), style: TextStyle(color: Manga.paper)),
              ),
          ],
          title: Text(tr('ВЗЛОМ', 'HACK'), style: Manga.title(18, color: Manga.acid)),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: _result != null
                ? Center(
                    child: ActivityResult(
                      headline: _solved ? tr('ДОСТУП!', 'ACCESS!') : tr('ЗАСЕКЛИ!', 'SPOTTED!'),
                      subtitle: _solved ? tr('Следы заметены.', 'Tracks covered.') : tr('Система успела поднять тревогу.', 'The system managed to raise the alarm.'),
                      effects: _result!,
                      good: _solved,
                    ),
                  )
                : !_started
                    ? FillScroll(children: [
                        const Spacer(),
                        Text(tr('Как играть', 'How to play'), style: Manga.title(24, color: Manga.acid)),
                        const SizedBox(height: 14),
                        Text(
                          tr('Перед вами схема сети. Нажимайте на узлы, чтобы поворачивать трубы,\nи соедините вход слева с выходом справа.\nУ вас 35 секунд. Успели — следы заметены, нет — тревога.', 'This is a network map. Tap nodes to rotate the pipes\nand connect the input on the left to the output on the right.\nYou have 35 seconds. Make it — tracks covered; miss — alarm.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Manga.paper, fontSize: 16, height: 1.4),
                        ),
                        const Spacer(),
                        MangaButton(tr('СТАРТ', 'START'), expand: true, fontSize: 22, onPressed: _start),
                      ])
                    // подписи шапки и низа ужимаются до DenseText.maxScale,
                    // иначе при крупном шрифте поле с узлами сжимается меньше пальца
                    : withPauseOverlay(Column(children: [
                    DenseText(child: Row(children: [
                      // крупный системный шрифт: подпись переносится, а не вылезает за край
                      Expanded(
                        child: Text(tr('Соедините ВХОД и ВЫХОД', 'Connect IN and OUT'), style: TextStyle(color: Manga.paper)),
                      ),
                      const SizedBox(width: 8),
                      Text(tr('${(_left / 10).toStringAsFixed(1)} с', '${(_left / 10).toStringAsFixed(1)} s'), style: Manga.title(20, color: Manga.paper)),
                    ])),
                    const SizedBox(height: 8),
                    InkBar(_left / (_seconds * 10), color: Manga.acid),
                    Expanded(
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: LayoutBuilder(builder: (context, box) {
                            final cell = box.maxWidth / (_p.size + 1);
                            return Stack(children: [
                              for (var r = 0; r < _p.size; r++)
                                for (var c = 0; c < _p.size; c++)
                                  Positioned(
                                    left: cell / 2 + c * cell,
                                    top: cell / 2 + r * cell,
                                    width: cell,
                                    height: cell,
                                    child: GestureDetector(
                                      onTap: () => _tap(r, c),
                                      child: CustomPaint(painter: _PipePainter(_p.at(r, c))),
                                    ),
                                  ),
                              Positioned(
                                left: 0,
                                top: cell / 2 + _p.entryRow * cell + cell / 2 - 12,
                                child: const Icon(Icons.play_arrow, color: Manga.acid, size: 24),
                              ),
                              Positioned(
                                right: 0,
                                top: cell / 2 + _p.exitRow * cell + cell / 2 - 12,
                                child: const Icon(Icons.play_arrow, color: Manga.teal, size: 24),
                              ),
                            ]);
                          }),
                        ),
                      ),
                    ),
                    DenseText(
                      child: Text(tr('Нажмите на узел, чтобы повернуть его.', 'Tap a node to rotate it.'),
                          style: TextStyle(color: Manga.muted, fontSize: 13)),
                    ),
                  ])),
          ),
        ),
      ),
    );
  }
}

class _PipePainter extends CustomPainter {
  final int mask;
  _PipePainter(this.mask);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect.deflate(2), Paint()..color = const Color(0xFF1C1C24));
    canvas.drawRect(
        rect.deflate(2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xFF2E2E3A));
    final c = size.center(Offset.zero);
    final w = size.width * 0.22;
    final p = Paint()
      ..color = Manga.teal
      ..strokeWidth = w
      ..strokeCap = StrokeCap.square;
    final half = size.width / 2;
    for (final (bit, dx, dy) in [(up, 0.0, -1.0), (right, 1.0, 0.0), (down, 0.0, 1.0), (left, -1.0, 0.0)]) {
      if (mask & bit != 0) canvas.drawLine(c, c + Offset(dx * half, dy * half), p);
    }
    canvas.drawCircle(c, w * 0.75, Paint()..color = Manga.acid);
    canvas.drawCircle(
        c,
        w * 0.75,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Manga.ink);
  }

  @override
  bool shouldRepaint(covariant _PipePainter old) => old.mask != mask;
}
