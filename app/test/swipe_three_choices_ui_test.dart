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
  testWidgets('три варианта и поворот: без свайпа, кнопки, удар «ВЖУХ!»', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final e = StoryEvent(
      id: 'evt-three',
      title: 'Курьер в кепке',
      text: 'Курьер оказался соседским котом в кепке.',
      speaker: 'Курьер',
      artKey: 'scene_city_night',
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'кот-курьер',
      twist: true,
      choices: [
        Choice(label: 'Расписаться', effects: {'data': 2}),
        Choice(label: 'Позвать хозяйку', effects: {'money': 1}),
        Choice(label: 'Угостить кота', effects: {'morality': 1}),
      ],
    );
    final w = generateRun(seed: 5, difficulty: Difficulty.intern);
    w.pending.clear();
    enqueueEvent(w, e);
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(EventCardScreen));
    expect(find.text('ВЖУХ!'), findsOneWidget, reason: 'поворот открывается ударом');
    expect(find.text('ПОВОРОТ'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('ВЖУХ!'), findsNothing);
    expect(find.byType(SwipeChoice), findsNothing);
    final game = GameScope.read(t.element(find.byType(EventCardScreen)));
    final third = find.text('Угостить кота');
    await t.scrollUntilVisible(
      third,
      150,
      scrollable: find
          .descendant(of: find.byType(EventCardScreen), matching: find.byType(Scrollable))
          .first,
    );
    await t.pump();
    await t.tap(third.hitTestable());
    await waitFor(t, find.text('РЕШЕНО!'));
    expect(game.world!.pending.any((p) => p.event.id == e.id), isFalse);
    await t.pumpWidget(const SizedBox());
  });
}
