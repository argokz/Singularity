import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/content/run_chapter.dart';
import '../../core/l10n.dart';
import '../../main.dart';
import '../manga.dart';
import 'event_card.dart' show SceneArt;

/// Финальная глава манги: кадры листаются нажатием, иллюстрации «живут»
/// (наезд, дождь, неон, глитч, тряска), реплики печатаются, звукопись
/// вспыхивает. В лёгком режиме анимаций всё показывается сразу и статично.
class RunChapterScreen extends StatefulWidget {
  final List<ChapterPanel> panels;
  final String title;
  const RunChapterScreen({super.key, required this.panels, required this.title});

  @override
  State<RunChapterScreen> createState() => _RunChapterScreenState();
}

class _RunChapterScreenState extends State<RunChapterScreen> {
  final _pages = PageController();
  var _index = 0;
  final _typed = <int, bool>{};

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _next() {
    if (_typed[_index] != true) {
      setState(() => _typed[_index] = true); // сначала дописать реплику
      return;
    }
    if (_index < widget.panels.length - 1) {
      _pages.nextPage(duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final reduced = game.profile.lightAnimations || MediaQuery.disableAnimationsOf(context);
    final last = _index == widget.panels.length - 1;
    return Scaffold(
      backgroundColor: Manga.ink,
      appBar: AppBar(
        backgroundColor: Manga.ink,
        foregroundColor: Manga.paper,
        title: Text(widget.title, style: Manga.title(18, color: Manga.acid)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: GestureDetector(
                key: const Key('chapter-tap'),
                behavior: HitTestBehavior.opaque,
                onTap: _next,
                child: PageView.builder(
                  controller: _pages,
                  itemCount: widget.panels.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (_, i) => _LivingPanel(
                    key: ValueKey(i),
                    panel: widget.panels[i],
                    active: i == _index,
                    reduced: reduced,
                    complete: reduced || _typed[i] == true,
                    onTyped: () {
                      if (mounted && _typed[i] != true) setState(() => _typed[i] = true);
                    },
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Row(
                children: [
                  Text('${_index + 1} / ${widget.panels.length}',
                      key: const Key('chapter-page'), style: Manga.title(16, color: Manga.paper)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: last
                        ? MangaButton(
                            tr('КОНЕЦ ГЛАВЫ', 'END OF CHAPTER'),
                            key: const Key('chapter-close'),
                            icon: Icons.check,
                            expand: true,
                            onPressed: () => Navigator.of(context).pop(),
                          )
                        : Text(tr('нажмите, чтобы листать ▶', 'tap to turn the page ▶'),
                            textAlign: TextAlign.right,
                            style: const TextStyle(color: Manga.muted, fontSize: 13)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LivingPanel extends StatefulWidget {
  final ChapterPanel panel;
  final bool active;
  final bool reduced;
  final bool complete;
  final VoidCallback onTyped;

  const _LivingPanel({
    super.key,
    required this.panel,
    required this.active,
    required this.reduced,
    required this.complete,
    required this.onTyped,
  });

  @override
  State<_LivingPanel> createState() => _LivingPanelState();
}

class _LivingPanelState extends State<_LivingPanel> with TickerProviderStateMixin {
  late final AnimationController _loop =
      AnimationController(vsync: this, duration: const Duration(seconds: 9));
  late final AnimationController _pop =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  Timer? _typer;
  var _shown = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(_LivingPanel old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _start();
    if (!widget.active && old.active) _stop();
  }

  void _start() {
    if (!widget.active) return;
    if (widget.reduced) {
      _shown = widget.panel.line.length;
      return;
    }
    _loop.repeat(reverse: true);
    _pop.forward(from: 0);
    _typer?.cancel();
    _typer = Timer.periodic(const Duration(milliseconds: 28), (t) {
      if (!mounted) return t.cancel();
      if (_shown >= widget.panel.line.length) {
        t.cancel();
        widget.onTyped();
        return;
      }
      setState(() => _shown++);
    });
  }

  void _stop() {
    _typer?.cancel();
    _loop.stop();
  }

  @override
  void dispose() {
    _typer?.cancel();
    _loop.dispose();
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.panel;
    final text = widget.complete ? p.line : p.line.substring(0, math.min(_shown, p.line.length));
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(border: Border.all(color: Manga.paper, width: 3)),
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_loop, _pop]),
                  builder: (context, _) => Stack(
                    fit: StackFit.expand,
                    children: [
                      _art(p),
                      if (!widget.reduced) ..._overlays(p.fx),
                      Positioned(left: 0, top: 0, child: _caption(p.caption)),
                      if (p.sfx.isNotEmpty) Positioned(right: 14, top: 44, child: _sfx(p.sfx)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          MangaPanel(
            key: const Key('chapter-bubble'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.speaker, style: Manga.title(14, color: Manga.pulse)),
                const SizedBox(height: 4),
                // место под полную реплику занято сразу: текст не прыгает
                Stack(children: [
                  Opacity(opacity: 0, child: Text(p.line, style: const TextStyle(fontSize: 16, height: 1.3))),
                  Text(text, key: const Key('chapter-line'), style: const TextStyle(fontSize: 16, height: 1.3)),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _art(ChapterPanel p) {
    final t = widget.reduced ? 0.0 : Curves.easeInOut.transform(_loop.value);
    final scale = switch (p.fx) {
      PanelFx.zoom || PanelFx.neon => 1.0 + 0.12 * t,
      _ => 1.08,
    };
    final dx = p.fx == PanelFx.pan ? (t - 0.5) * 40 : 0.0;
    final shake = p.fx == PanelFx.shake && !widget.reduced && _pop.value < 1
        ? math.sin(_pop.value * math.pi * 10) * 7 * (1 - _pop.value)
        : 0.0;
    final glitch = p.fx == PanelFx.glitch && !widget.reduced && (_loop.value * 9 % 1) > 0.93;
    return Transform.translate(
      offset: Offset(dx + shake + (glitch ? 6 : 0), 0),
      child: Transform.scale(
        scale: scale,
        child: LayoutBuilder(
          builder: (_, c) => SceneArt(artKey: p.artKey, height: c.maxHeight),
        ),
      ),
    );
  }

  List<Widget> _overlays(PanelFx fx) => switch (fx) {
        PanelFx.rain => [
            CustomPaint(painter: _RainPainter(_loop.value), size: Size.infinite),
          ],
        PanelFx.neon => [
            IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      Manga.teal.withValues(alpha: 0.10 + 0.18 * (0.5 + 0.5 * math.sin(_loop.value * math.pi * 6))),
                      Colors.transparent,
                    ],
                    radius: 1.1,
                  ),
                ),
              ),
            ),
          ],
        PanelFx.glitch when (_loop.value * 9 % 1) > 0.93 => [
            IgnorePointer(child: Container(color: Manga.pulse.withValues(alpha: 0.18))),
          ],
        _ => const [],
      };

  Widget _caption(String caption) => Container(
        color: Manga.acid,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(caption, style: Manga.title(13)),
      );

  Widget _sfx(String sfx) {
    final s = widget.reduced ? 1.0 : Curves.elasticOut.transform(_pop.value.clamp(0, 1));
    return Transform.rotate(
      angle: -0.18,
      child: Transform.scale(
        scale: s,
        child: Text(
          sfx,
          key: const Key('chapter-sfx'),
          style: Manga.title(34, color: Manga.acid).copyWith(
            shadows: const [Shadow(color: Manga.ink, offset: Offset(3, 3)), Shadow(color: Manga.pulse, blurRadius: 8)],
          ),
        ),
      ),
    );
  }
}

/// Косой дождь поверх кадра (ночная остановка).
class _RainPainter extends CustomPainter {
  final double t;
  _RainPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0x88D8F6FF)
      ..strokeWidth = 1.6;
    final rnd = math.Random(7);
    for (var i = 0; i < 70; i++) {
      final x = rnd.nextDouble() * size.width;
      final speed = 0.6 + rnd.nextDouble();
      final y = (rnd.nextDouble() * size.height + t * size.height * 3 * speed) % size.height;
      canvas.drawLine(Offset(x, y), Offset(x - 6, y + 16), paint);
    }
  }

  @override
  bool shouldRepaint(_RainPainter old) => old.t != t;
}
