import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/spread_dots.dart';
import 'package:voskhod/game/world_map.dart';
import 'package:voskhod/ui/spread_layer.dart';

void main() {
  group('точки-смартфоны', () {
    test(
      'у каждого региона есть точки внутри контура, не под кружком региона',
      () {
        for (final id in mapPins.keys) {
          final dots = regionDots(id);
          expect(
            dots.length,
            inInclusiveRange(spreadDotMin, spreadDotMax),
            reason: id,
          );
          final shapes = regionShapes(id);
          for (final d in dots) {
            expect(shapes.any((s) => s.contains(d)), isTrue, reason: '$id $d');
            expect(
              (d - mapPins[id]!).distance,
              greaterThanOrEqualTo(spreadDotClearance * 0.7),
              reason: id,
            );
          }
        }
      },
    );

    test('порядок постоянный и идёт от центра наружу', () {
      final a = regionDots('eu');
      expect(regionDots('eu'), same(a));
      final pin = mapPins['eu']!;
      final near = a
          .take(4)
          .map((d) => (d - pin).distance)
          .reduce((x, y) => x + y);
      final far = a
          .skip(a.length - 4)
          .map((d) => (d - pin).distance)
          .reduce((x, y) => x + y);
      expect(near, lessThan(far));
    });

    test('доля → горящие точки: ноль — ни одной, крошка — одна, всё — все', () {
      expect(litDots(0, 20), 0);
      expect(litDots(0.3, 20), 1);
      expect(litDots(50, 20), 10);
      expect(litDots(100, 20), 20);
      expect(litDots(30, 0), 0);
    });
  });

  testWidgets('рост доли зажигает новые точки со вспышкой', (t) async {
    final w = generateRun(seed: 5, difficulty: Difficulty.engineer);
    final region = w.regions[1];
    region.control = 10;
    Widget layer(bool animate) => Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        width: 640,
        height: 340,
        child: SpreadLayer(world: w, animate: animate),
      ),
    );
    await t.pumpWidget(layer(true));
    final painter = find.byKey(const ValueKey('spread-layer'));
    expect(painter, findsOneWidget);
    // первый показ — без вспышки: старые точки не «рождаются» заново
    expect(t.hasRunningAnimations, isFalse);

    region.control = 60;
    await t.pumpWidget(layer(true));
    expect(t.hasRunningAnimations, isTrue, reason: 'новые огоньки вспыхивают');
    await t.pump(const Duration(seconds: 2));
    expect(t.hasRunningAnimations, isFalse);

    // без анимаций точки просто горят
    region.control = 90;
    await t.pumpWidget(layer(false));
    expect(t.hasRunningAnimations, isFalse);
  });
}
