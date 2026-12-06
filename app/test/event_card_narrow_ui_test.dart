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
  testWidgets('телефон 360 dp: метки, ядро и свайп карточки без переполнения', (
    t,
  ) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final e = StoryEvent(
      id: 'campaign_report_narrow',
      title: 'Очень длинный заголовок события про серверы',
      text: 'Стажёр принёс пиццу прямо к стойкам с серверами.',
      speaker: 'Стажёр',
      artKey: 'scene_office',
      deadlineClass: DeadlineClass.critical,
      fingerprint: 'пицца у серверов узко',
      twist: true,
      choices: [
        Choice(
          label:
              'Продать рецепт пиццы соседнему офису за большие деньги и славу',
          effects: {'money': 20},
        ),
        Choice(
          label: 'Записать в журнал и спрятать коробку под стойку',
          effects: {'data': 15, 'suspicion': 2},
        ),
      ],
    );
    final w = generateRun(seed: 5, difficulty: Difficulty.intern);
    w.pending.clear();
    enqueueEvent(w, e);
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(w.toJson()),
    });
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(EventCardScreen));
    await t.pump(const Duration(seconds: 2));
    expect(find.text('ПОВОРОТ'), findsOneWidget);
    expect(find.text('ОТЧЁТ ПАРТНЁРА'), findsOneWidget);
    final card = find.byType(SwipeChoice);
    var g = await t.startGesture(t.getCenter(card));
    await g.moveBy(const Offset(20, 0));
    await g.moveBy(const Offset(100, 0));
    await t.pump();
    expect(find.byKey(const Key('swipe-stamp')), findsOneWidget);
    await g.moveBy(const Offset(-300, 0));
    await t.pump();
    expect(find.byKey(const Key('swipe-stamp')), findsOneWidget);
    await g.cancel();
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(
      find.byKey(const Key('swipe-stamp')),
      findsNothing,
      reason: 'отмена жеста — карточка на месте',
    );
    await t.pumpWidget(const SizedBox());
  });
}
