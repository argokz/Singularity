import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/rival_diplomacy.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/rival_deals.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/manga.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  testWidgets('карта → соперник → шторка сделок → поглощение', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = generateRun(seed: 11, difficulty: Difficulty.engineer);
    w.pending.clear();
    w.era = Era.corporation;
    w.codex['startup'] = 'ghost';
    w.codex['corporation'] = 'swarm';
    w.tick = 150;
    w.nextEventTick = 10000;
    w.res.money = 5000;
    w.res.data = 5000;
    w.rivals
      ..clear()
      ..add(Rival(id: 'r1', name: 'Нейрон', personality: RivalPersonality.aggressive, power: 18))
      ..add(Rival(id: 'r2', name: 'Глитч', personality: RivalPersonality.sneaky, power: 60));
    for (final region in w.regions) {
      region.rivalControl.clear();
    }
    w.regions[1].rivalControl['r1'] = 14;
    w.regions[2].rivalControl['r2'] = 20;
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(w.toJson()),
    });

    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('Карта'));
    await t.tap(find.text('Карта'));
    await t.pump(const Duration(milliseconds: 200));
    final game = GameScope.read(t.element(find.text('Карта')));

    // сильный соперник: поглотить нельзя, кнопка выключена, причина видна
    final strong = find.byKey(const ValueKey('rival-r2'));
    await t.scrollUntilVisible(strong, 200, scrollable: find.byType(Scrollable).first);
    await t.pump();
    await t.tap(strong);
    await waitFor(t, find.text('ПОГЛОТИТЬ'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final absorbButton = find.ancestor(
      of: find.textContaining('ПОГЛОТИТЬ ·'),
      matching: find.byType(MangaButton),
    );
    expect(t.widget<MangaButton>(absorbButton).onPressed, isNull);
    expect(find.textContaining('Соперник ещё силён'), findsOneWidget);
    expect(find.textContaining(rivalPerks[RivalPersonality.sneaky]!.title), findsWidgets);
    Navigator.of(t.element(find.text('ПОГЛОТИТЬ'))).pop();
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }

    // слабый соперник: выкупаем долю, затем поглощаем
    final weak = find.byKey(const ValueKey('rival-r1'));
    await t.scrollUntilVisible(weak, 200, scrollable: find.byType(Scrollable).first);
    await t.pump();
    await t.tap(weak);
    await waitFor(t, find.text('ПОГЛОТИТЬ'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final rival = game.world!.rival('r1')!;
    final region = game.world!.regions[1];
    final buy = find.textContaining('10% · 💰');
    expect(buy, findsOneWidget);
    await t.tap(buy);
    await waitFor(t, find.textContaining('«${localRivalLine(rival, RivalDeal.buyout, region: region.name)}»'));
    expect(region.rivalControl['r1'], closeTo(4, 1e-9));

    final absorb = find.textContaining('ПОГЛОТИТЬ ·');
    await t.scrollUntilVisible(absorb, 200, scrollable: find.byType(Scrollable).last);
    await t.pump();
    await t.tap(absorb);
    await waitFor(t, find.textContaining('Поглощён'));
    expect(rival.absorbed, isTrue);
    expect(dealsBlocker(game.world!, rival), isNotNull);
    expect(find.textContaining(localRivalLine(rival, RivalDeal.absorb)), findsOneWidget);

    await t.pumpWidget(const SizedBox());
  });
}
