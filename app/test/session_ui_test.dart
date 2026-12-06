import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/main.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  testWidgets('сессия: после решения «Дальше» закрывает карточку, пока часы идут', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('НОВЫЙ МИР'));
    final game = GameScope.read(t.element(find.text('НОВЫЙ МИР')));
    await game.startRun(Difficulty.engineer, 'Тест');
    await waitFor(t, find.text('ВОПРОС ЭПОХИ'));
    final choice = find.text('Дать жителям право проверять пилот');
    await t.scrollUntilVisible(choice, 170, scrollable: find.byType(Scrollable).last);
    await Scrollable.ensureVisible(t.element(choice), alignment: 0.5);
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(choice);
    await waitFor(t, find.text('РЕШЕНО!'));
    expect(game.paused, isFalse, reason: 'после решения часы идут');
    // реальное время идёт: кадры сессии перерисовывают экран
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 260)));
      await t.pump(const Duration(milliseconds: 260));
    }
    await t.tap(find.text('ДАЛЬШЕ'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('РЕШЕНО!'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
