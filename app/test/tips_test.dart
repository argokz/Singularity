import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/tips.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/services/save_service.dart';
import 'package:voskhod/ui/screens/run_screen.dart';

import 'app_smoke_test.dart' show waitFor;

WorldState fresh() {
  final w = generateRun(seed: 5, difficulty: Difficulty.engineer);
  w.pending.clear();
  w.mode = GameMode.session;
  return w;
}

void main() {
  // запасные события грузятся один раз вне виджет-теста: иначе второй
  // запуск приложения в этом файле ждёт кэш ассета из первого
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    (await GameController.create(enableAudio: false)).dispose();
  });

  group('подсказки первой главы', () {
    test('на старте сессии — про время; увиденная больше не приходит', () {
      final w = fresh();
      expect(currentTip(w, {})?.id, 'time');
      expect(currentTip(w, {'time'}), isNull, reason: 'в первый день больше ничего не случилось');
    });

    test('срочное раньше советов: Рубильник опережает след', () {
      final w = fresh()..tick = 30;
      w.regions[2].trace = 35;
      expect(currentTip(w, {})?.id, 'trace');
      w.rubilnik = 10;
      expect(currentTip(w, {})?.id, 'rubilnik');
    });

    test('подсказка про след называет самый горячий регион', () {
      final w = fresh()..tick = 30;
      w.regions[3].trace = 40;
      w.regions[1].trace = 31;
      final tip = currentTip(w, {})!;
      expect(tip.id, 'trace');
      expect(tip.text(w), contains(w.regions[3].name));
      expect(tip.text(w), contains('40%'));
    });

    test('без агентов и с деньгами на найм — совет нанять', () {
      final w = fresh()..tick = 5;
      w.agents.clear();
      w.res.money = 10000;
      expect(currentTip(w, {'time'})?.id, 'hire');
      expect(currentTip(w, {'time'})?.tab, tipTabAgents);
    });
  });

  testWidgets('подсказка видна над вкладками, «Показать» ведёт на вкладку и гасит её', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    // день 10: срок главы далеко, карточки срока ещё нет
    final w = fresh()..tick = 10;
    w.regions[2].trace = 35;
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(RunScreen));
    await t.pump(const Duration(milliseconds: 500));
    final game = GameScope.read(t.element(find.byType(RunScreen)));
    expect(game.tip?.id, 'trace');
    expect(find.byKey(const ValueKey('tip-trace')), findsOneWidget);
    await t.tap(find.byKey(const Key('tip-show')));
    await t.pump(const Duration(milliseconds: 500));
    expect(game.profile.seenTips, contains('trace'));
    expect(find.byKey(const ValueKey('tip-trace')), findsNothing);
    expect(find.textContaining('ВАШ МИР'), findsOneWidget, reason: '«Показать» открыл карту');

    // опытный игрок подсказок не видит
    game.world!.rubilnik = 10;
    expect(game.tip?.id, 'rubilnik');
    for (var i = 0; i < tipRunsLimit; i++) {
      game.profile.history.add(const RunRecord(
        seed: 1,
        difficulty: Difficulty.engineer,
        status: RunStatus.lost,
        reason: LossReason.shutdown,
        era: Era.garage,
        ticks: 10,
        ending: '',
        finishedAtMs: 0,
      ));
    }
    expect(game.tip, isNull);
    await t.pumpWidget(const SizedBox());
  });
}
