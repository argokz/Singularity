import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/activities/neuro_rhythm.dart';
import '../../core/l10n.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';
import 'activity_result.dart';
import 'activity_pause.dart';

/// Мини-игра «Нейро-ритм»: тапай вспыхивающие нейроны.
/// Возвращает качество тренировки 0..1.2 через Navigator.pop.
///
/// Играется без звука: удар такта виден по пульсу полоски и «дыханию»
/// нейронов, следующий нейрон заранее обведён сужающимся кольцом, горящий
/// отмечен молнией и тающей дугой, а касание даёт вспышку с ✔ или ✘.
/// Ни одно состояние не держится только на цвете — у каждого своя фигура.
class NeuroRhythmScreen extends StatefulWidget {
  final String statTitle;
  final int seconds;
  const NeuroRhythmScreen({
    super.key,
    required this.statTitle,
    this.seconds = 8,
  });

  @override
  State<NeuroRhythmScreen> createState() => _NeuroRhythmScreenState();
}

class _NeuroRhythmScreenState extends State<NeuroRhythmScreen>
    with SingleTickerProviderStateMixin, PauseInBackground<NeuroRhythmScreen> {
  late final NeuroRhythm _game = NeuroRhythm(
    seconds: widget.seconds,
    seed: DateTime.now().microsecondsSinceEpoch & 0x7fffffff,
  );
  late final Ticker _ticker = createTicker(_onTick);
  bool _started = false;
  bool _done = false;
  VoidCallback? _restoreTheme;

  /// Сколько мс раунда уже прошло до паузы: тикер после паузы считает с нуля.
  int _offsetMs = 0;
  int _nowMs = 0;

  @override
  void initState() {
    super.initState();
    watchLifecycle();
  }

  @override
  bool get roundRunning => _started && !_done;

  @override
  void suspendRound() {
    _ticker.stop();
    _offsetMs = _nowMs;
  }

  @override
  void resumeRound() {
    if (roundRunning) _ticker.start();
  }

  void _start() {
    if (_started) return;
    _restoreTheme = GameScope.read(context).audio.useTheme(MusicTheme.action);
    setState(() => _started = true);
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    if (_done) return;
    _nowMs = _offsetMs + elapsed.inMilliseconds;
    setState(() => _game.advanceTo(_nowMs));
    if (_game.over) _finish();
  }

  void _finish() {
    _ticker.stop();
    _restoreTheme?.call();
    _restoreTheme = null;
    setState(() => _done = true);
  }

  void _tap(int i) {
    if (!_started || _done || suspended) return;
    final r = _game.tap(i);
    if (r == null) return;
    GameScope.read(context).audio
        .play(r == RhythmTap.hit ? GameCue.hit : GameCue.miss);
    setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    _restoreTheme?.call();
    super.dispose();
  }

  String _cellLabel(int i) {
    final n = i + 1;
    if (_game.lit.containsKey(i)) return tr('Нейрон $n: горит, нажмите', 'Neuron $n: lit, tap it');
    if (_game.next == i) return tr('Нейрон $n: загорится следующим', 'Neuron $n: lights up next');
    return tr('Нейрон $n: ждёт', 'Neuron $n: waiting');
  }

  @override
  Widget build(BuildContext context) {
    final flash = _started && !_done ? _game.flash : null;
    return Scaffold(
      backgroundColor: Manga.ink,
      appBar: AppBar(
        backgroundColor: Manga.ink,
        foregroundColor: Manga.paper,
        title: Text(
          tr('НЕЙРО-РИТМ · ${widget.statTitle.toUpperCase()}', 'NEURO-RHYTHM · ${widget.statTitle.toUpperCase()}'),
          style: Manga.title(18, color: Manga.acid),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: !_started
              ? _Rules(onStart: _start)
              : withPauseOverlay(Column(
                  children: [
                    HitMissBar(
                      hits: _game.hits,
                      misses: _game.misses,
                      secondsLeft: _game.secondsLeft,
                    ),
                    const SizedBox(height: 10),
                    _BeatStrip(
                      key: const ValueKey('rhythm-beat'),
                      active: _started && !_done,
                      beat: _game.beat,
                      phase: _game.beatPhase,
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 34),
                      child: Center(
                        child: Text(
                          key: const ValueKey('rhythm-feedback'),
                          switch (flash) {
                            RhythmTap.hit => tr('✔ ТОЧНО!', '✔ PERFECT!'),
                            RhythmTap.miss => tr('✘ МИМО', '✘ MISS'),
                            null => '',
                          },
                          style: Manga.title(
                            22,
                            color: flash == RhythmTap.miss
                                ? Manga.danger
                                : Manga.acid,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: GridView.count(
                            crossAxisCount: 3,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            children: [
                              for (var i = 0; i < NeuroRhythm.cells; i++)
                                Semantics(
                                  button: true,
                                  label: _cellLabel(i),
                                  child: GestureDetector(
                                    key: ValueKey('rhythm-cell-$i'),
                                    behavior: HitTestBehavior.opaque,
                                    onTapDown: (_) => _tap(i),
                                    child: _Neuron(
                                      lit: _game.remaining(i),
                                      approach:
                                          _game.next == i && _started && !_done
                                          ? _game.approach
                                          : null,
                                      breath: _started && !_done
                                          ? _game.beatPhase
                                          : 1,
                                      // вновь загоревшийся нейрон важнее
                                      // старой вспышки: молния не прячется
                                      flash:
                                          _started &&
                                              !_done &&
                                              !_game.lit.containsKey(i)
                                          ? _game.flashAt(i)
                                          : null,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_done) ...[
                      Text(
                        tr('Качество обучения: ${(_game.quality * 100 / 1.2).round()}%', 'Training quality: ${(_game.quality * 100 / 1.2).round()}%'),
                        style: Manga.title(20, color: Manga.acid),
                      ),
                      const SizedBox(height: 12),
                      MangaButton(
                        tr('ЗАБРАТЬ РЕЗУЛЬТАТ', 'CLAIM RESULT'),
                        expand: true,
                        onPressed: () =>
                            Navigator.of(context).pop(_game.quality),
                      ),
                    ] else
                      Text(
                        tr('Жмите на ⚡. Кольцо сужается — там вспыхнет следующий.', 'Tap the ⚡. Where the ring shrinks, the next one flashes.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Manga.paper),
                      ),
                  ],
                )),
        ),
      ),
    );
  }
}

/// Правила с живой легендой: те же фигуры, что и в игре.
class _Rules extends StatelessWidget {
  final VoidCallback onStart;
  const _Rules({required this.onStart});

  @override
  Widget build(BuildContext context) => FillScroll(
    children: [
      const Spacer(),
      Text(tr('Как играть', 'How to play'), style: Manga.title(24, color: Manga.acid)),
      const SizedBox(height: 14),
      Text(
        tr('Нейроны вспыхивают в такт. Жмите на нейрон с молнией, пока он горит.\nПромахи снижают качество обучения. Звук не обязателен — всё видно на экране.', 'Neurons flash to the beat. Tap the neuron with the lightning while it glows.\nMisses lower training quality. Sound is optional — everything is shown on screen.'),
        textAlign: TextAlign.center,
        style: TextStyle(color: Manga.paper, fontSize: 16, height: 1.4),
      ),
      const SizedBox(height: 18),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 18,
        runSpacing: 12,
        children: [
          _LegendItem(_Neuron(lit: null, approach: null, breath: 1), tr('ждёт', 'waiting')),
          _LegendItem(
            _Neuron(lit: null, approach: 0.4, breath: 1),
            tr('кольцо: скоро\nзагорится', 'ring: lights up\nsoon'),
          ),
          _LegendItem(
            _Neuron(lit: 0.6, approach: null, breath: 1),
            tr('молния: жмите!', 'lightning: tap!'),
          ),
          _LegendItem(
            _Neuron(lit: null, approach: null, breath: 1, flash: RhythmTap.hit),
            tr('попали', 'hit'),
          ),
          _LegendItem(
            _Neuron(
              lit: null,
              approach: null,
              breath: 1,
              flash: RhythmTap.miss,
            ),
            tr('мимо', 'miss'),
          ),
        ],
      ),
      const Spacer(),
      const SizedBox(height: 14),
      MangaButton(tr('СТАРТ', 'START'), expand: true, fontSize: 22, onPressed: onStart),
    ],
  );
}

class _LegendItem extends StatelessWidget {
  final Widget neuron;
  final String label;
  const _LegendItem(this.neuron, this.label);

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 96,
    child: Column(
      children: [
        SizedBox(width: 56, height: 56, child: neuron),
        const SizedBox(height: 4),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Manga.paper, fontSize: 13),
        ),
      ],
    ),
  );
}

/// Полоска такта: четыре метки, текущая доля залита и подпрыгивает на ударе.
class _BeatStrip extends StatelessWidget {
  final bool active;
  final int beat;
  final double phase;
  const _BeatStrip({
    super.key,
    required this.active,
    required this.beat,
    required this.phase,
  });

  @override
  Widget build(BuildContext context) {
    // на ударе метка больше, к следующей доле опадает
    final kick = active ? math.pow(1 - phase, 2).toDouble() : 0.0;
    return ExcludeSemantics(
      child: SizedBox(
        height: 30,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var k = 0; k < 4; k++) ...[
              if (k > 0) const SizedBox(width: 14),
              _beatDot(
                on: active && beat > 0 && (beat - 1) % 4 == k,
                kick: kick,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _beatDot({required bool on, required double kick}) {
    final size = on ? 16 + 12 * kick : 14.0;
    return SizedBox(
      width: 30,
      height: 30,
      child: Center(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            // включённая доля — сплошная, остальные — пустые кольца
            color: on ? Manga.acid : Colors.transparent,
            shape: on ? BoxShape.rectangle : BoxShape.circle,
            border: Border.all(color: on ? Manga.paper : Manga.muted, width: 2),
          ),
        ),
      ),
    );
  }
}

/// Нейрон: пустое кольцо — ждёт; сужающееся внешнее кольцо — загорится
/// следующим; заливка с молнией и тающей дугой — горит; ✔ или ✘ — итог касания.
class _Neuron extends StatelessWidget {
  /// Остаток горения 1..0 или null.
  final double? lit;

  /// Близость вспышки 0..1 для следующего нейрона или null.
  final double? approach;

  /// Фаза такта: нейроны «дышат» в такт.
  final double breath;
  final RhythmTap? flash;

  const _Neuron({
    required this.lit,
    required this.approach,
    required this.breath,
    this.flash,
  });

  @override
  Widget build(BuildContext context) {
    final icon = switch (flash) {
      RhythmTap.hit => Icons.check,
      RhythmTap.miss => Icons.close,
      null => lit != null ? Icons.bolt : null,
    };
    return CustomPaint(
      painter: _NeuronPainter(
        lit: lit,
        approach: approach,
        breath: breath,
        flash: flash,
      ),
      child: Center(
        child: icon == null
            ? null
            : FractionallySizedBox(
                widthFactor: 0.42,
                heightFactor: 0.42,
                child: FittedBox(
                  child: Icon(
                    icon,
                    color: flash == RhythmTap.miss ? Manga.paper : Manga.ink,
                  ),
                ),
              ),
      ),
    );
  }
}

class _NeuronPainter extends CustomPainter {
  final double? lit;
  final double? approach;
  final double breath;
  final RhythmTap? flash;
  _NeuronPainter({
    required this.lit,
    required this.approach,
    required this.breath,
    this.flash,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final half = size.shortestSide / 2;
    final core = half * 0.7;

    // вспышка касания поверх всего: попал — светлая, мимо — оранжевая
    if (flash != null) {
      final fill = flash == RhythmTap.hit ? Manga.paper : Manga.danger;
      canvas.drawCircle(
        c,
        half * 0.98,
        Paint()..color = fill.withValues(alpha: 0.35),
      );
      canvas.drawCircle(c, core, Paint()..color = fill);
      canvas.drawCircle(
        c,
        core,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = flash == RhythmTap.hit ? Manga.teal : Manga.paper,
      );
    } else if (lit != null) {
      canvas.drawCircle(
        c,
        half * 0.95,
        Paint()
          ..color = Manga.teal.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
      );
      canvas.drawCircle(c, core, Paint()..color = Manga.acid);
      canvas.drawCircle(
        c,
        core,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = Manga.paper,
      );
      // тающая дуга: сколько ещё горит
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: core + 8),
        -math.pi / 2,
        2 * math.pi * lit!,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..color = Manga.paper,
      );
      return;
    } else {
      // ждёт: тёмная заливка и кольцо, которое чуть «дышит» в такт
      final kick = math.pow(1 - breath, 3).toDouble();
      canvas.drawCircle(c, core, Paint()..color = const Color(0xFF1C1C24));
      canvas.drawCircle(
        c,
        core,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 + 3 * kick
          ..color = Color.lerp(Manga.teal, Manga.paper, kick)!,
      );
    }

    // следующий: внешнее кольцо сжимается к нейрону к моменту вспышки —
    // и поверх вспышки касания, чтобы подсказка не пропадала
    if (approach != null) {
      final a = approach!.clamp(0.0, 1.0);
      final r = core + (half * 0.98 - core) * (1 - a);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 + 2 * a
          ..color = Manga.acid.withValues(alpha: 0.45 + 0.55 * a),
      );
      // метки-засечки по кругу: видно даже на слабом контрасте
      final tick = Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = Manga.acid;
      for (var k = 0; k < 4; k++) {
        final ang = k * math.pi / 2 - math.pi / 4;
        final dir = Offset(math.cos(ang), math.sin(ang));
        canvas.drawLine(c + dir * (r - 6), c + dir * (r + 2), tick);
      }
    }
  }

  @override
  bool shouldRepaint(_NeuronPainter old) =>
      old.lit != lit ||
      old.approach != approach ||
      old.breath != breath ||
      old.flash != flash;
}
