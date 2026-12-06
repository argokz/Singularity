import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/ui/ai_orb.dart';
import 'package:voskhod/ui/manga.dart';
import 'package:voskhod/ui/swipe_choice.dart';

void main() {
  group('свайп: чистые правила', () {
    test('порог — доля ширины, влево первый, вправо второй', () {
      expect(swipeChoiceFor(-120, 400), 0);
      expect(swipeChoiceFor(120, 400), 1);
      expect(swipeChoiceFor(-100, 400), isNull, reason: 'не дотянули до 28%');
      expect(swipeChoiceFor(100, 400), isNull);
      expect(swipeChoiceFor(50, 0), isNull);
    });

    test('склон — по знаку, мелкая дрожь пальца не считается', () {
      expect(swipeLeanFor(5), isNull);
      expect(swipeLeanFor(-20), 0);
      expect(swipeLeanFor(20), 1);
    });

    test('взгляд ядра: на сторону свайпа или вниз, на кнопку', () {
      expect(orbGazeFor(choiceCount: 2), Offset.zero);
      expect(orbGazeFor(lean: 0, choiceCount: 2).dx, -1);
      expect(orbGazeFor(lean: 1, choiceCount: 2).dx, 1);
      // свайп важнее кнопки под пальцем
      expect(orbGazeFor(lean: 1, pointing: 0, choiceCount: 2).dx, 1);
      expect(orbGazeFor(pointing: 0, choiceCount: 2), const Offset(-0.6, 1));
      expect(orbGazeFor(pointing: 1, choiceCount: 3), const Offset(0, 1));
    });
  });

  testWidgets('ядро ловит касание, щурится и смотрит в сторону', (t) async {
    var taps = 0;
    Widget orb(Offset gaze, {bool animate = true}) => MaterialApp(
      home: Center(
        child: AiOrb(size: 120, animate: animate, gaze: gaze, onTap: () => taps++),
      ),
    );
    await t.pumpWidget(orb(Offset.zero));
    await t.tap(find.byType(AiOrb));
    await t.pump(AiOrb.squintTime ~/ 2);
    expect(taps, 1);
    // взгляд в сторону и прищур рисуются без ошибок, в том числе в лёгком режиме
    await t.pumpWidget(orb(const Offset(-1, 1)));
    await t.pump(const Duration(milliseconds: 80));
    await t.pumpWidget(orb(const Offset(1, 0.2), animate: false));
    await t.tap(find.byType(AiOrb));
    await t.pump(const Duration(milliseconds: 50));
    expect(taps, 2);
    await t.pump(AiOrb.squintTime);
    expect(t.takeException(), isNull);
  });

  group('SwipeChoice', () {
    Future<(List<int>, List<int?>)> pump(WidgetTester t, {bool animate = true}) async {
      final chosen = <int>[];
      final leans = <int?>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: SwipeChoice(
                  labels: const ['Налево', 'Направо'],
                  animate: animate,
                  onChoose: chosen.add,
                  onLean: leans.add,
                  child: const SizedBox(height: 300, child: Text('КАРТОЧКА')),
                ),
              ),
            ),
          ),
        ),
      );
      return (chosen, leans);
    }

    double cardX(WidgetTester t) => t.getTopLeft(find.text('КАРТОЧКА')).dx;

    testWidgets('влево за порог — первый вариант', (t) async {
      final (chosen, _) = await pump(t);
      await t.drag(find.text('КАРТОЧКА'), const Offset(-160, 0));
      await t.pumpAndSettle();
      expect(chosen, [0]);
    });

    testWidgets('вправо за порог — второй вариант', (t) async {
      final (chosen, _) = await pump(t);
      await t.drag(find.text('КАРТОЧКА'), const Offset(160, 0));
      await t.pumpAndSettle();
      expect(chosen, [1]);
    });

    testWidgets('не дотянули — выбора нет, карточка пружинит назад', (t) async {
      final (chosen, leans) = await pump(t);
      final rest = cardX(t);
      final g = await t.startGesture(t.getCenter(find.text('КАРТОЧКА')));
      await g.moveBy(const Offset(30, 0));
      await g.moveBy(const Offset(50, 0));
      await t.pump();
      expect(cardX(t), greaterThan(rest + 40), reason: 'карточка едет за пальцем');
      // плашка показывает, какой вариант будет выбран
      expect(find.text('Направо'), findsOneWidget);
      expect(leans.last, 1);
      await g.up();
      await t.pump(const Duration(milliseconds: 60));
      expect(cardX(t), isNot(rest), reason: 'возвращается пружиной, а не скачком');
      await t.pumpAndSettle();
      expect(chosen, isEmpty);
      expect(cardX(t), closeTo(rest, 0.01));
      expect(leans.last, isNull);
      expect(find.text('Направо'), findsNothing);
    });

    testWidgets('лёгкий режим: без пружины, сразу на место', (t) async {
      final (chosen, _) = await pump(t, animate: false);
      final rest = cardX(t);
      await t.drag(find.text('КАРТОЧКА'), const Offset(-60, 0));
      await t.pump();
      expect(cardX(t), rest);
      expect(chosen, isEmpty);
      await t.drag(find.text('КАРТОЧКА'), const Offset(-200, 0));
      await t.pump();
      expect(chosen, [0]);
    });
  });

  group('подсветка ресурсов выбора', () {
    WorldState world(Difficulty d) => generateRun(seed: 3, difficulty: d);

    test('эффекты ложатся на ячейки строки со своим направлением', () {
      final w = world(Difficulty.intern);
      final h = choiceHighlights(
        w,
        Choice(label: 'x', effects: {
          'money': 30,
          'data': -10,
          'suspicion': 4,
          'influence': -3,
          'morality': 5,
          'compute': -20,
        }),
      );
      expect(h, {
        StripSlot.money: 1,
        StripSlot.data: -1,
        StripSlot.alarm: 1,
        StripSlot.mask: -1,
        StripSlot.compute: -1,
      });
      // мораль в строке не живёт
      expect(h.length, 5);
    });

    test('доверие к ИИ двигает маскировку; мелочь не подсвечивается', () {
      final w = world(Difficulty.intern);
      expect(choiceHighlights(w, Choice(label: 'x', effects: {'public_trust_ai': 5})), {StripSlot.mask: 1});
      expect(choiceHighlights(w, Choice(label: 'x', effects: {'money': 0.2})), isEmpty);
      // маскировка +2 весит больше, чем влияние −3 (×0.35)
      expect(
        choiceHighlights(w, Choice(label: 'x', effects: {'mask': 2, 'influence': -3})),
        {StripSlot.mask: 1},
      );
    });

    test('сложность прячет намёки — подсветки нет', () {
      final c = Choice(label: 'x', effects: {'money': 30});
      expect(choiceHighlights(world(Difficulty.engineer), c), {StripSlot.money: 1}, reason: 'намёки есть');
      expect(choiceHighlights(world(Difficulty.architect), c), isEmpty);
    });

    test('рост следа — плохо, рост денег — хорошо', () {
      expect(stripChangeGood(StripSlot.alarm, 1), isFalse);
      expect(stripChangeGood(StripSlot.alarm, -1), isTrue);
      expect(stripChangeGood(StripSlot.money, 1), isTrue);
      expect(stripChangeGood(StripSlot.mask, -1), isFalse);
    });
  });
}
