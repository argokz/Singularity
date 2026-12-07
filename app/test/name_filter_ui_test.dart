import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/name_filter.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/main.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  // одно приложение на файл, как в остальных тестах UI
  testWidgets('новый мир: грубое имя не принимается, пасхалка — принимается', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3; // 360 dp в ширину
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('НОВЫЙ МИР'));
    await t.tap(find.text('НОВЫЙ МИР'));
    await waitFor(t, find.text('НАСКОЛЬКО ВЫ ХРАБРЫ?'));
    final game = GameScope.read(t.element(find.text('НАСКОЛЬКО ВЫ ХРАБРЫ?')));
    final field = find.byType(TextField).first;

    final fieldHint = find.descendant(of: field, matching: find.text(coreNameRejectedHint));

    await t.enterText(field, 'Х.У.Й');
    await t.pump();
    expect(fieldHint, findsOneWidget);
    await t.tap(find.text('ВКЛЮЧИТЬ ЯДРО'));
    await t.pump(const Duration(milliseconds: 100));
    expect(game.world, isNull, reason: 'забег не начался');
    expect(find.descendant(of: find.byType(SnackBar), matching: find.text(coreNameRejectedHint)), findsWidgets);

    await t.enterText(field, 'GLaDOS');
    await t.pump();
    expect(fieldHint, findsNothing);
    expect(find.text('ВКЛЮЧИТЬ ЯДРО'), findsOneWidget);

    // если неподходящее имя всё же дошло до startRun — ядро зовут «ВОСХОД»
    await game.startRun(Difficulty.engineer, 'fuсk bot');
    expect(game.world!.core.name, defaultCoreName);
    await t.pumpWidget(const SizedBox());
  });
}
