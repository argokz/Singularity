import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/codex.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/codex_screen.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  testWidgets('новая эпоха: Кодекс останавливает время до выбора директивы', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = generateRun(seed: 21, difficulty: Difficulty.engineer)..era = Era.startup;
    w.pending.clear();
    final offers = codexOffers(w);
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(w.toJson()),
    });

    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(CodexScreen));
    final game = GameScope.read(t.element(find.byType(CodexScreen)));
    // кадры сессии: время встаёт на паузу Кодекса
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 260)));
      await t.pump(const Duration(milliseconds: 260));
    }
    expect(game.paused, isTrue);
    expect(game.pauseReason, 'codex');
    final day = game.world!.tick;

    for (final d in offers) {
      // карточки с запретами Кодекса выше — нижнюю докручиваем
      await t.scrollUntilVisible(find.text(d.title.toUpperCase()), 120,
          scrollable: find.byType(Scrollable).first);
      expect(find.text(d.title.toUpperCase()), findsOneWidget);
    }
    // назад без выбора уйти нельзя
    await t.binding.handlePopRoute();
    await t.pump();
    expect(find.byType(CodexScreen), findsOneWidget);

    final pick = offers[1];
    await t.scrollUntilVisible(find.text(pick.title.toUpperCase()), -120,
        scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(find.text(pick.title.toUpperCase()));
    await t.pump();
    await t.tap(find.text(pick.title.toUpperCase()));
    await t.pump();
    final accept = find.text('ПРИНЯТЬ «${pick.title.toUpperCase()}»');
    expect(accept, findsOneWidget);
    await t.tap(accept);
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(CodexScreen), findsNothing);
    expect(game.world!.codex, {'startup': pick.id});
    expect(game.world!.tick, day);
    expect(game.pauseReason, isNot('codex'));
    // директива видна на вкладке «Ядро»
    expect(find.byType(CodexPanel), findsOneWidget);
    expect(find.text(pick.title, skipOffstage: false), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });
}
