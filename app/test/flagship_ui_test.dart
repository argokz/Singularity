import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/flagship.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/tabs/flagship_panel.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  testWidgets('вкладка «Ядро»: запуск флагманского продукта и его звёзды', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = generateRun(seed: 23, difficulty: Difficulty.engineer)..era = Era.startup;
    w.pending.clear();
    w.codex['startup'] = 'ghost';
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(w.toJson()),
    });

    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(FlagshipPanel, skipOffstage: false));
    final list = find.byType(Scrollable).first;
    final header = find.text('ФЛАГМАНСКИЙ ПРОДУКТ');
    await t.scrollUntilVisible(header, 200, scrollable: list);
    await t.pump();
    final game = GameScope.read(t.element(header));
    game.setSpeed(0);

    final launch = find.descendant(
      of: find.byType(FlagshipPanel),
      matching: find.widgetWithText(TextButton, 'Запустить'),
    );
    expect(launch, findsNWidgets(4));
    await t.scrollUntilVisible(launch.at(1), 120, scrollable: list);
    await t.pump();
    await t.tap(launch.at(1));
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 100));
    }

    expect(game.world!.product, 'memes');
    expect(find.text('РАБОТАЕТ'), findsOneWidget);
    expect(find.textContaining('★★★☆☆'), findsOneWidget);
    expect(find.textContaining('В день: 💰'), findsOneWidget);
    // сменить сразу нельзя — кнопки «Сменить» неактивны
    final change = find.widgetWithText(TextButton, 'Сменить');
    expect(change, findsNWidgets(3));
    expect(t.widget<TextButton>(change.first).onPressed, isNull);
    expect(find.text('Сменить продукт можно через $productCooldownDays дн.'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
