import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/sim/ai_mind.dart' show stableHash;

// ---------------------------------------------------------------------------
// «Живые кадры»: статичная иллюстрация сцены слегка оживает без новых
// ассетов. Камера медленно наезжает и смещается (как в документальном кино),
// а поверх — эффект по месту действия: тревожный свет в серверной, огни
// ночного города, бегущая полоса сканера в дата-центре, вспышки камер у
// прессы, искры над соцсетями, свечение в космосе.
//
// Эффекты тихие и редкие: кадр — фон для текста, а не мультфильм. При
// «Лёгком режиме анимаций» и системном «уменьшить движение» кадр статичен
// (решают вызывающие: см. `SceneArt.animate`).
// ---------------------------------------------------------------------------

/// Какой эффект у сцены.
enum SceneFx { none, alarm, lights, scanner, flash, sparks, glow }

/// Эффект по ключу сцены (`content/art_keys.dart`).
SceneFx sceneFxFor(String artKey) => switch (artKey) {
      'scene_server_room_alarm' => SceneFx.alarm,
      'scene_city_night' || 'scene_family' => SceneFx.lights,
      'scene_datacenter' || 'scene_hacker_den' || 'scene_lab' || 'scene_garage' => SceneFx.scanner,
      'scene_press' || 'scene_protest' || 'scene_government' => SceneFx.flash,
      'scene_social_media' || 'scene_market' || 'scene_world_map' => SceneFx.sparks,
      'scene_space' || 'scene_singularity' || 'scene_rival' => SceneFx.glow,
      _ => SceneFx.none,
    };

/// Один круг движения камеры и эффектов.
const liveSceneLoop = Duration(seconds: 14);

/// Наезд камеры: на сколько кадр крупнее в середине круга.
const liveSceneZoom = 0.07;

/// Оживлённый кадр: [child] (картинка) с наездом камеры и эффектом сцены.
class LiveScene extends StatefulWidget {
  final String artKey;
  final Widget child;
  const LiveScene({super.key, required this.artKey, required this.child});

  @override
  State<LiveScene> createState() => _LiveSceneState();
}

class _LiveSceneState extends State<LiveScene> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: liveSceneLoop)..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fx = sceneFxFor(widget.artKey);
    final seed = stableHash(widget.artKey);
    // у каждой сцены своё направление проезда
    final dir = seed.isEven ? 1.0 : -1.0;
    return RepaintBoundary(
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _c,
          child: widget.child,
          builder: (context, child) {
            final t = _c.value;
            final wave = 0.5 - 0.5 * math.cos(2 * math.pi * t); // 0 → 1 → 0
            return Stack(
              fit: StackFit.expand,
              children: [
                Transform.scale(
                  scale: 1 + liveSceneZoom * wave,
                  alignment: Alignment(dir * math.sin(2 * math.pi * t) * 0.6, -0.2 * wave),
                  child: child,
                ),
                if (fx != SceneFx.none)
                  IgnorePointer(
                    child: CustomPaint(
                      key: Key('scene-fx-${fx.name}'),
                      painter: SceneFxPainter(fx, t, seed),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Рисует эффект сцены в момент [t] (0..1 одного круга).
class SceneFxPainter extends CustomPainter {
  final SceneFx fx;
  final double t;
  final int seed;
  SceneFxPainter(this.fx, this.t, this.seed);

  /// Детерминированные точки сцены: одни и те же на каждом кадре.
  List<(double, double, double)> _points(int n) {
    final r = math.Random(seed);
    return [for (var i = 0; i < n; i++) (r.nextDouble(), r.nextDouble(), r.nextDouble())];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final full = Offset.zero & size;
    switch (fx) {
      case SceneFx.none:
        return;
      case SceneFx.alarm:
        // красная лампа: шесть вспышек за круг
        final pulse = math.max(0.0, math.sin(2 * math.pi * t * 6));
        canvas.drawRect(full, Paint()..color = const Color(0xFFFF2A3C).withValues(alpha: 0.06 + 0.16 * pulse));
      case SceneFx.lights:
        // окна загораются и гаснут
        for (final (x, y, phase) in _points(18)) {
          final a = math.max(0.0, math.sin(2 * math.pi * (t * 3 + phase)));
          canvas.drawCircle(
            Offset(x * size.width, (0.15 + 0.7 * y) * size.height),
            1.6 + 1.4 * a,
            Paint()..color = const Color(0xFFFFE27A).withValues(alpha: 0.75 * a),
          );
        }
      case SceneFx.scanner:
        // полоса сканера сверху вниз дважды за круг и мигающие диоды
        final y = ((t * 2) % 1) * (size.height + 40) - 20;
        canvas.drawRect(
          Rect.fromLTWH(0, y - 18, size.width, 36),
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x0000E0D0), Color(0x3300E0D0), Color(0x0000E0D0)],
            ).createShader(Rect.fromLTWH(0, y - 18, size.width, 36)),
        );
        for (final (x, py, phase) in _points(10)) {
          final on = ((t * 8 + phase * 8) % 1) < 0.5;
          if (!on) continue;
          canvas.drawCircle(
            Offset(x * size.width, py * size.height),
            1.8,
            Paint()..color = const Color(0xCC39FF88),
          );
        }
      case SceneFx.flash:
        // вспышки камер: две за круг, гаснут быстро
        for (final at in const [0.31, 0.74]) {
          final d = t - at;
          if (d < 0 || d > 0.03) continue;
          final a = 0.45 * (1 - d / 0.03);
          canvas.drawRect(full, Paint()..color = Colors.white.withValues(alpha: a));
        }
      case SceneFx.sparks:
        // искры поднимаются снизу вверх
        for (final (x, phase, s) in _points(14)) {
          final p = (t * 2 + phase) % 1;
          canvas.drawCircle(
            Offset((x + 0.03 * math.sin(2 * math.pi * (p + s))) * size.width, (1 - p) * size.height),
            1.5 + 2 * s,
            Paint()..color = const Color(0xFF00E0D0).withValues(alpha: 0.7 * math.sin(math.pi * p)),
          );
        }
      case SceneFx.glow:
        // свечение из центра кадра
        final a = 0.10 + 0.14 * (0.5 - 0.5 * math.cos(2 * math.pi * t * 2));
        canvas.drawRect(
          full,
          Paint()
            ..shader = RadialGradient(
              colors: [const Color(0xFF00E0D0).withValues(alpha: a), const Color(0x0000E0D0)],
            ).createShader(full),
        );
    }
  }

  @override
  bool shouldRepaint(SceneFxPainter old) => old.t != t || old.fx != fx || old.seed != seed;
}
