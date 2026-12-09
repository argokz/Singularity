import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../game/spread_dots.dart';
import '../game/world_map.dart';

/// Слой карты с «точками-смартфонами»: где ядро уже живёт. Когда доля
/// в регионе растёт, новые огоньки вспыхивают — распространение видно
/// глазами. Без анимаций (лёгкий режим, системная настройка) точки просто
/// горят.
class SpreadLayer extends StatefulWidget {
  final WorldState world;
  final bool animate;
  const SpreadLayer({super.key, required this.world, required this.animate});

  @override
  State<SpreadLayer> createState() => _SpreadLayerState();
}

class _SpreadLayerState extends State<SpreadLayer>
    with SingleTickerProviderStateMixin {
  late final _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  /// Сколько точек горело в прошлый раз (с ним сравнивается новый день).
  late Map<String, int> _lit = litByRegion(widget.world);

  /// Только что загоревшиеся точки: регион → номера.
  Map<String, Set<int>> _fresh = const {};

  @override
  void didUpdateWidget(SpreadLayer old) {
    super.didUpdateWidget(old);
    final now = litByRegion(widget.world);
    final fresh = <String, Set<int>>{};
    now.forEach((id, n) {
      final before = _lit[id] ?? 0;
      if (n > before) fresh[id] = {for (var i = before; i < n; i++) i};
    });
    _lit = now;
    if (fresh.isNotEmpty && widget.animate) {
      _fresh = fresh;
      // только перерисовка слоя: forward не перестраивает дерево виджетов
      _flash.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: CustomPaint(
        key: const ValueKey('spread-layer'),
        painter: _SpreadPainter(widget.world, _lit, _fresh, _flash),
      ),
    ),
  );
}

class _SpreadPainter extends CustomPainter {
  final WorldState world;
  final Map<String, int> lit;
  final Map<String, Set<int>> fresh;
  final Animation<double> flash;

  _SpreadPainter(this.world, this.lit, this.fresh, this.flash)
    : super(repaint: flash);

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / mapSize.width;
    final sy = size.height / mapSize.height;
    final t = flash.isAnimating ? Curves.easeOut.transform(flash.value) : 1.0;
    final glow = Paint()..color = mapPlayer.withValues(alpha: 0.28);
    final dot = Paint()..color = mapPlayer;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final r in world.regions) {
      final dots = regionDots(r.id);
      final n = lit[r.id] ?? 0;
      final born = fresh[r.id] ?? const <int>{};
      for (var i = 0; i < n && i < dots.length; i++) {
        final at = Offset(dots[i].dx * sx, dots[i].dy * sy);
        final isNew = born.contains(i) && t < 1;
        if (isNew) {
          // вспышка: кислотное кольцо расходится и гаснет
          ring.color = mapAccent.withValues(alpha: 1 - t);
          canvas.drawCircle(at, 2.4 + 8 * t, ring);
          dot.color = Color.lerp(mapAccent, mapPlayer, t)!;
        } else {
          dot.color = mapPlayer;
        }
        canvas.drawCircle(at, 4, glow);
        canvas.drawCircle(at, 2.2, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_SpreadPainter old) =>
      old.lit != lit || old.fresh != fresh || old.world != world;
}
