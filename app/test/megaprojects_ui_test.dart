import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/megaprojects.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/megaprojects.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/manga.dart';
import 'package:voskhod/ui/tabs/megaprojects_panel.dart';

import 'app_smoke_test.dart' show waitFor;

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('«Сингулярность»: проекты в ленте вместо контрактов, значок на карте, карточка', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = generateRun(seed: 31, difficulty: Difficulty.engineer)..era = Era.singularity;
    w.pending.clear();
    w.codex['startup'] = 'ghost';
    w.codex['corporation'] = 'swarm';
    w.codex['singularity'] = 'empathy';
    w.tick = 200;
    w.nextEventTick = 10000;
    w.res.money = 100000;
    w.res.data = 100000;
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(w.toJson()),
    });

    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('Лента'));
    final game = GameScope.read(t.element(find.text('Лента')));
    game.setSpeed(0);
    await t.tap(find.text('Лента'));
    await waitFor(t, find.byType(MegaprojectsPanel));
    expect(find.text('МИРОВЫЕ ПРОЕКТЫ'), findsOneWidget);
    expect(find.text('КОНТРАКТЫ'), findsNothing);
    expect(find.text('Климатическая сеть'), findsOneWidget);

    final fund = find.widgetWithText(MangaButton, 'ОПЛАТИТЬ ЭТАП');
    expect(fund, findsNWidgets(3));
    await t.scrollUntilVisible(fund.first, 200, scrollable: find.byType(Scrollable).first);
    await t.pump();
    await t.tap(fund.first);
    await settle(t);
    expect(game.world!.projectActive, climateNet);
    expect(find.text('Строится: «Датчики в каждом облаке»'), findsOneWidget);
    // другой проект ждёт: одновременно строится один этап
    expect(t.widget<MangaButton>(find.widgetWithText(MangaButton, 'ОПЛАТИТЬ ЭТАП').first).onPressed, isNull);

    // достроили Луну — на карте значок и подпись
    final world = game.world!;
    world.projectActive = '';
    world.projectStages[moonDatacenter] = 2;
    world.projectActive = moonDatacenter;
    world.projectProgress = megaprojectById(moonDatacenter)!.stages.last.days - 0.5;
    megaprojectDay(world, 1);
    expect(projectDone(world, moonDatacenter), isTrue);
    await t.tap(find.text('Карта'));
    await settle(t);
    expect(find.byKey(const ValueKey('project_badge_moon')), findsOneWidget);
    expect(find.text('Мировые проекты: 🌙 Лунный дата-центр'), findsOneWidget);

    // без сервера — сразу запасная карточка о завершении
    await t.runAsync(() => game.sync());
    await settle(t);
    expect(world.pending.single.event.id, 'megaproject_$moonDatacenter');
    expect(projectCardsDue(world), isEmpty);
    await waitFor(t, find.text('Сигнал с Луны'));
    await t.pumpWidget(const SizedBox());
  });
}
