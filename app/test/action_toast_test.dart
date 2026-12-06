import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/main.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  testWidgets('ошибка действия видна всплывашкой и на вкладке «Агенты»', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('НОВЫЙ МИР'));
    final game = GameScope.read(t.element(find.text('НОВЫЙ МИР')));
    await game.startRun(Difficulty.engineer, 'Тест');
    await waitFor(t, find.text('ВОПРОС ЭПОХИ'));
    game.world!.pending.clear();
    t.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
    game.setSpeed(0);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.tap(find.text('Агенты'));
    await t.pump();
    game.world!.res.money = 0;
    final r = await game.rent(5);
    expect(r.ok, isFalse);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.widgetWithText(SnackBar, r.message), findsOneWidget);
    expect(game.toast, isNull, reason: 'подсказку забрали и показали один раз');
    await t.pumpWidget(const SizedBox());
  });
}
