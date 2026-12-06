import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../game/impact.dart';
import 'manga.dart';

/// Кадр, который умеет «получать удар»: 180 мс встряски и диагональная
/// надпись-звук поверх. При [reduced] (лёгкие анимации или системное
/// «уменьшить движение») кадр не трясётся, а надпись — неподвижная плашка.
///
/// Удар играет, когда меняется [impact]; при первом построении — только
/// с [playOnInit] (иначе старый удар повторился бы на новом экране).
class MangaImpactFrame extends StatefulWidget {
  final Widget child;
  final MangaImpact? impact;
  final bool reduced;
  final bool playOnInit;

  const MangaImpactFrame({
    super.key,
    required this.child,
    this.impact,
    this.reduced = false,
    this.playOnInit = false,
  });

  /// Сколько висит надпись.
  static const wordTime = Duration(milliseconds: 750);

  /// Сколько висит неподвижная плашка в лёгком режиме.
  static const badgeTime = Duration(milliseconds: 1800);

  @override
  State<MangaImpactFrame> createState() => _MangaImpactFrameState();
}

class _MangaImpactFrameState extends State<MangaImpactFrame>
    with TickerProviderStateMixin {
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: impactShake,
  );
  late final AnimationController _word = AnimationController(vsync: this);
  MangaImpact? _showing;
  bool _still = false;

  bool _started = false;
  bool _systemReduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _systemReduced = MediaQuery.disableAnimationsOf(context);
    if (_started) return;
    _started = true;
    if (widget.playOnInit && widget.impact != null) _play(widget.impact!);
  }

  @override
  void didUpdateWidget(covariant MangaImpactFrame old) {
    super.didUpdateWidget(old);
    final next = widget.impact;
    if (next != null &&
        (old.impact == null ||
            next.serial != old.impact!.serial ||
            next.kind != old.impact!.kind)) {
      _play(next);
    }
  }

  void _play(MangaImpact impact) {
    final still = widget.reduced || _systemReduced;
    _showing = impact;
    _still = still;
    _word
      ..duration = still
          ? MangaImpactFrame.badgeTime
          : MangaImpactFrame.wordTime
      ..forward(from: 0).whenCompleteOrCancel(() {
        // новый удар прерывает старый: гасим только свою надпись
        if (mounted && identical(_showing, impact)) {
          setState(() => _showing = null);
        }
      });
    if (!still) _shake.forward(from: 0);
  }

  @override
  void dispose() {
    _shake.dispose();
    _word.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showing = _showing;
    final reduced = _still;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        AnimatedBuilder(
          animation: _shake,
          child: widget.child,
          builder: (_, child) {
            if (reduced || !_shake.isAnimating) return child!;
            return Transform.translate(
              offset: impactShakeOffset(_shake.value),
              child: child,
            );
          },
        ),
        if (showing != null)
          Positioned.fill(
            child: IgnorePointer(
              child: Semantics(
                liveRegion: true,
                label: showing.word,
                child: ExcludeSemantics(
                  child: reduced
                      ? _ImpactBadge(showing.word)
                      : AnimatedBuilder(
                          animation: _word,
                          builder: (_, _) =>
                              _ImpactFlash(showing.word, _word.value),
                        ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Смещение кадра в момент удара: затухающая дрожь (в пикселях).
Offset impactShakeOffset(double t) {
  final amp = 9 * (1 - t);
  return Offset(
    math.sin(t * math.pi * 8) * amp,
    math.cos(t * math.pi * 6) * amp * 0.5,
  );
}

/// Диагональная вспышка: полоса через кадр и крупное слово-звук.
class _ImpactFlash extends StatelessWidget {
  final String word;
  final double t;
  const _ImpactFlash(this.word, this.t);

  @override
  Widget build(BuildContext context) {
    // слово «влетает» крупным за первые 20% и гаснет на последних 30%
    final pop = t < 0.2 ? 1.5 - 2.5 * t : 1.0;
    final fade = t > 0.7 ? (1 - (t - 0.7) / 0.3).clamp(0.0, 1.0) : 1.0;
    return Opacity(
      opacity: fade,
      child: Center(
        child: Transform.rotate(
          angle: -0.32,
          child: OverflowBox(
            maxWidth: double.infinity,
            child: Container(
              width: 2000,
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: const BoxDecoration(
                color: Manga.pulse,
                border: Border.symmetric(
                  horizontal: BorderSide(color: Manga.ink, width: 4),
                ),
              ),
              alignment: Alignment.center,
              child: Transform.scale(scale: pop, child: _StrokedWord(word)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Слово с чернильной обводкой, как звук в манге.
class _StrokedWord extends StatelessWidget {
  final String word;
  const _StrokedWord(this.word);

  @override
  Widget build(BuildContext context) => Text(
    word,
    style: Manga.title(58, color: Manga.acid).copyWith(
      shadows: [
        for (var i = 0; i < 8; i++)
          Shadow(
            color: Manga.ink,
            offset: Offset.fromDirection(i * math.pi / 4, 3.5),
          ),
      ],
    ),
  );
}

/// Лёгкий режим: та же надпись неподвижной плашкой сверху кадра.
class _ImpactBadge extends StatelessWidget {
  final String word;
  const _ImpactBadge(this.word);

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: Padding(
      padding: const EdgeInsets.only(top: 56),
      child: Tag(word, color: Manga.pulse, textColor: Manga.acid, angle: -0.08),
    ),
  );
}
