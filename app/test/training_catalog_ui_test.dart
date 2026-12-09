import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/activities.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/manga.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  testWidgets('Ядро → мини-игры → баланс очередей → награда и рекорд', (
    t,
  ) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = generateRun(seed: 8, difficulty: Difficulty.intern);
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(w.toJson()),
    });
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    final catalog = find.text('МИНИ-ИГРЫ');
    await waitFor(t, catalog);
    final game = GameScope.read(t.element(catalog));
    // партия открыта заново и стоит на паузе: запускаем часы, чтобы
    // проверить, что мини-игра сама их останавливает
    expect(game.pauseReason, 'resume');
    game.setSpeed(1);
    final data = game.world!.res.data;
    final rentCount = game.world!.rent.length;
    await t.tap(catalog);
    final title = find.text('Баланс очередей');
    await waitFor(t, title);
    await t.pump(const Duration(milliseconds: 500));
    final tile = find
        .ancestor(of: title, matching: find.byType(MangaPanel))
        .first;
    final play = find.descendant(of: tile, matching: find.text('ИГРАТЬ'));
    await t.tap(play.hitTestable());
    final start = find.text('СТАРТ');
    await waitFor(t, start);
    await t.pump(const Duration(milliseconds: 500));
    // часы встали ещё в каталоге: пока выбирали, событие не выскочило
    expect(game.pauseReason, 'menu');
    expect(game.paused, isTrue);
    // правила читаются бесплатно: данные списывает «Старт»
    expect(game.world!.res.data, data);
    final cost = activityCost(game.world!, Activity.queueBalance);
    await t.tap(start);
    await t.pump();
    expect(game.world!.res.data, data - cost);
    final jobs = <int>[];
    for (
      var i = 0;
      find.byKey(ValueKey('queue-job-$i')).evaluate().isNotEmpty;
      i++
    ) {
      final load = find.descendant(
        of: find.byKey(ValueKey('queue-job-$i')),
        matching: find.byType(Text),
      );
      jobs.add(int.parse(t.widget<Text>(load.first).data!));
    }
    expect(jobs, hasLength(6), reason: 'гараж: 6 задач');
    final target = jobs.fold(0, (sum, load) => sum + load) ~/ 2;
    final subset = List.generate(1 << jobs.length, (mask) => mask).firstWhere(
      (mask) =>
          [
            for (var i = 0; i < jobs.length; i++)
              if (mask & (1 << i) != 0) jobs[i],
          ].fold(0, (sum, load) => sum + load) ==
          target,
    );
    for (var i = 0; i < jobs.length; i++) {
      if (subset & (1 << i) == 0) continue;
      await t.tap(find.byKey(ValueKey('queue-job-$i')).hitTestable());
      await t.pump();
    }
    final done = find.text('ГОТОВО');
    await waitFor(t, done);
    expect(game.world!.rent, hasLength(rentCount + 1));
    // игра кончилась, но мы ещё в каталоге — часы стоят до выхода из него
    expect(game.pauseReason, 'menu');
    expect(game.profile.bestScores[Activity.queueBalance.name], greaterThan(0));
    await t.tap(done);
    await waitFor(t, find.textContaining('Перезарядка'));
    // назад до вкладки «Ядро»: экран итога, затем каталог
    for (var i = 0; i < 3 && find.text('МИНИ-ИГРЫ').hitTestable().evaluate().isEmpty; i++) {
      await t.pageBack();
      await t.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('МИНИ-ИГРЫ').hitTestable(), findsOneWidget);
    expect(game.pauseReason, isNull, reason: 'из каталога вышли — время снова идёт');
    await t.pumpWidget(const SizedBox());
  });
}
