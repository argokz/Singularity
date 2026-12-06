import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/manga.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  testWidgets('Рубильник за 80% встряхивает экран партии надписью «СТОП!»', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = generateRun(seed: 11, difficulty: Difficulty.intern);
    w.pending.clear();
    w.rubilnik = 70;
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(ResourceStrip));
    await t.pump(const Duration(milliseconds: 300));
    final game = GameScope.read(t.element(find.byType(ResourceStrip)));
    expect(find.text('СТОП!'), findsNothing, reason: 'загрузка не бьёт');

    game.world!.rubilnik = 84;
    game.setSpeed(0);
    await t.pump();
    await t.pump(const Duration(milliseconds: 40));
    expect(find.text('СТОП!'), findsOneWidget);
    expect(game.impact.value?.word, 'СТОП!');
    await t.pump(const Duration(seconds: 1));
    expect(find.text('СТОП!'), findsNothing);

    // выше порога повторного удара нет
    game.world!.rubilnik = 90;
    game.setSpeed(0);
    await t.pump(const Duration(milliseconds: 40));
    expect(find.text('СТОП!'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
