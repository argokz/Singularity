import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/city_pilots.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/manga.dart';
import 'package:voskhod/ui/screens/event_card.dart';

import 'app_smoke_test.dart' show waitFor;
import 'minigame_access_ui_test.dart' show expectTapTargets;

void main() {
  testWidgets('карточка Марка → превышение срока → аванс за пилоты', (t) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = generateRun(
      seed: 42,
      difficulty: Difficulty.intern,
      withCampaign: true,
    );
    resolveDecision(w, w.pending.single.event.id, 0);
    w.era = Era.startup;
    // директива Кодекса уже принята: экран выбора не заслоняет карточку
    w.codex['startup'] = 'ghost';
    enqueueEvent(w, campaignEvent(w)!);
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(w.toJson()),
    });

    await t.pumpWidget(const SingularityApp(enableAudio: false));
    final open = find.text('ПОДОБРАТЬ ГОРОДСКИЕ ПИЛОТЫ');
    // над карточкой — строка ресурсов: кнопка задания может быть ниже экрана
    await waitFor(t, find.byType(EventCardScreen));
    await t.pump(const Duration(milliseconds: 500));
    await t.scrollUntilVisible(
      open,
      120,
      scrollable: find
          .descendant(of: find.byType(EventCardScreen), matching: find.byType(Scrollable))
          .first,
    );
    final game = GameScope.read(t.element(open));
    await Scrollable.ensureVisible(t.element(open), alignment: 0.5);
    await t.pump();
    await t.tap(open.hitTestable());
    final confirm = find.widgetWithText(MangaButton, 'УТВЕРДИТЬ ПЛАН');
    await waitFor(t, confirm);
    await t.pump(const Duration(milliseconds: 500));
    await expectTapTargets(t, 'пилоты города');
    expect(t.widget<MangaButton>(confirm).onPressed, isNull);

    Future<void> choose(CityPilot city) async {
      final card = find.widgetWithText(CheckboxListTile, city.title);
      await t.scrollUntilVisible(
        card,
        90,
        scrollable: find.byType(Scrollable).last,
      );
      await t.pump();
      await t.tap(card.hitTestable());
      await t.pump();
    }

    await choose(CityPilot.lipovsk);
    await choose(CityPilot.kedrovsk);
    expect(find.text('За пределами лимита · срок'), findsOneWidget);
    expect(t.widget<MangaButton>(confirm).onPressed, isNull);
    await choose(CityPilot.lipovsk);
    await choose(CityPilot.mayachny);
    expect(find.text('Кредиты +8'), findsOneWidget);
    await t.tap(confirm);
    await waitFor(t, find.text(PilotPackage.logistics.reply));
    expect(PilotPackage.fromFlags(game.world!.flags), PilotPackage.logistics);
    expect(
      game.world!.pending.any((p) => p.event.id == cityPilotsEventId),
      isTrue,
    );
    await t.pumpWidget(const SizedBox());
  });
}
