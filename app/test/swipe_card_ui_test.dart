import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/event_card.dart';
import 'package:voskhod/ui/swipe_choice.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  testWidgets('карточка из двух вариантов: короткий свайп пружинит, длинный решает', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final e = StoryEvent(
      id: 'evt-swipe',
      title: 'Пицца в серверной',
      text: 'Стажёр принёс пиццу прямо к стойкам с серверами.',
      speaker: 'Стажёр',
      artKey: 'scene_office',
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'пицца у серверов',
      defaultChoice: 1,
      choices: [
        Choice(label: 'Продать рецепт', effects: {'money': 20}),
        Choice(label: 'Записать в журнал', effects: {'data': 15, 'suspicion': 2}),
      ],
    );
    final w = generateRun(seed: 5, difficulty: Difficulty.intern);
    w.pending.clear();
    enqueueEvent(w, e);
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(EventCardScreen));
    await t.pump(const Duration(milliseconds: 500));
    final game = GameScope.read(t.element(find.byType(EventCardScreen)));
    final money = game.world!.res.money;
    final card = find.byType(SwipeChoice);
    expect(card, findsOneWidget);
    expect(find.byKey(const Key('event-orb')), findsOneWidget, reason: 'ядро смотрит на выбор');

    // короткий свайп вправо: видно след второго варианта, но решения нет
    var g = await t.startGesture(t.getCenter(card));
    await g.moveBy(const Offset(20, 0));
    await g.moveBy(const Offset(30, 0));
    await t.pump();
    expect(find.byKey(const Key('swipe-stamp')), findsOneWidget);
    expect(find.byKey(const Key('strip-glow-data')), findsOneWidget);
    expect(find.byKey(const Key('strip-glow-alarm')), findsOneWidget);
    expect(find.byKey(const Key('strip-glow-money')), findsNothing);
    await g.up();
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(game.world!.pending.any((p) => p.event.id == e.id), isTrue);
    expect(find.byKey(const Key('strip-glow-data')), findsNothing, reason: 'карточка вернулась');
    expect(find.byKey(const Key('swipe-stamp')), findsNothing);

    // длинный свайп влево: первый вариант, светятся деньги
    g = await t.startGesture(t.getCenter(card));
    await g.moveBy(const Offset(-40, 0));
    await g.moveBy(const Offset(-120, 0));
    await t.pump();
    expect(find.byKey(const Key('strip-glow-money')), findsOneWidget);
    expect(find.byKey(const Key('strip-glow-data')), findsNothing);
    await g.up();
    await waitFor(t, find.text('РЕШЕНО!'));
    expect(game.world!.pending.any((p) => p.event.id == e.id), isFalse);
    expect(game.world!.res.money, greaterThan(money));
    await t.pumpWidget(const SizedBox());
  });
}
