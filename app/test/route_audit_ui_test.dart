import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/activities/city_pilots.dart';
import 'package:voskhod/core/activities/route_audit.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/manga.dart';

import 'app_smoke_test.dart' show waitFor;
import 'minigame_access_ui_test.dart' show expectTapTargets;

void main() {
  // запасные события грузятся один раз вне виджет-теста: иначе второй
  // запуск приложения в этом файле ждёт кэш ассета из первого
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    (await GameController.create(enableAudio: false)).dispose();
  });

  testWidgets('София связывает пилот Марка с расследованием ночного рейса', (
    t,
  ) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = generateRun(
      seed: 42,
      difficulty: Difficulty.intern,
      withCampaign: true,
    )..era = Era.corporation;
    // директивы Кодекса уже приняты: экран выбора не заслоняет карточку
    w.codex.addAll({'startup': 'ghost', 'corporation': 'evolution'});
    w.pending.clear();
    w.flags[PilotPackage.logistics.flag] = w.tick;
    enqueueEvent(w, campaignEvent(w)!);
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(w.toJson()),
    });

    await t.pumpWidget(const SingularityApp(enableAudio: false));
    final open = find.text('РАЗОБРАТЬ ИСЧЕЗНОВЕНИЕ РЕЙСА');
    final speaker = find.text(w.cast.journalist.full.nom);
    await waitFor(t, speaker);
    await t.pump(const Duration(milliseconds: 500));
    final game = GameScope.read(t.element(speaker));

    Future<void> tapVisible(Finder target) async {
      await t.scrollUntilVisible(
        target,
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await Scrollable.ensureVisible(t.element(target), alignment: 0.5);
      await t.pump(const Duration(milliseconds: 250));
      await t.tap(target.hitTestable());
      await t.pump(const Duration(milliseconds: 350));
    }

    await tapVisible(open);
    final correct = find.widgetWithText(MangaButton, AuditTheory.dayOnly.label);
    await waitFor(t, find.text('РАЗБОР НОЧНОГО РЕЙСА'));
    await t.pump(const Duration(milliseconds: 500));
    await expectTapTargets(t, 'разбор рейса');
    await t.scrollUntilVisible(
      correct,
      100,
      scrollable: find.byType(Scrollable).last,
    );
    expect(t.widget<MangaButton>(correct).onPressed, isNull);
    await tapVisible(find.text('Работница порта в Маячном'));
    await tapVisible(find.text('Журнал пересчёта'));
    final wrong = find.widgetWithText(MangaButton, AuditTheory.roadworks.label);
    await tapVisible(wrong);
    await waitFor(t, find.text(AuditTheory.roadworks.rebuttal));
    await tapVisible(correct);
    final lead = find.text(AuditLead.test.label);
    await waitFor(t, lead);
    await tapVisible(lead);
    await waitFor(t, find.text('Данные +6'));
    expect(AuditLead.fromFlags(game.world!.flags), AuditLead.test);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('другая причина партии: свои улики, прошлый ответ не подходит', (t) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = generateRun(seed: 42, difficulty: Difficulty.intern, withCampaign: true)
      ..era = Era.corporation
      ..auditCause = AuditCause.renamedStop.name;
    w.codex.addAll({'startup': 'ghost', 'corporation': 'evolution'});
    w.pending.clear();
    enqueueEvent(w, campaignEvent(w)!);
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});

    await t.pumpWidget(const SingularityApp(enableAudio: false));
    final speaker = find.text(w.cast.journalist.full.nom);
    await waitFor(t, speaker);
    await t.pump(const Duration(milliseconds: 500));

    Future<void> tapVisible(Finder target) async {
      await t.scrollUntilVisible(target, 100, scrollable: find.byType(Scrollable).last);
      await Scrollable.ensureVisible(t.element(target), alignment: 0.5);
      await t.pump(const Duration(milliseconds: 250));
      await t.tap(target.hitTestable());
      await t.pump(const Duration(milliseconds: 350));
    }

    await tapVisible(find.text('РАЗОБРАТЬ ИСЧЕЗНОВЕНИЕ РЕЙСА'));
    await waitFor(t, find.text('РАЗБОР НОЧНОГО РЕЙСА'));
    await t.pump(const Duration(milliseconds: 500));
    await tapVisible(find.text('Остановка на карте'));
    expect(find.text(AuditCause.renamedStop.map), findsOneWidget);
    await tapVisible(find.text('Журнал пересчёта'));
    expect(find.text(AuditCause.renamedStop.log), findsOneWidget);
    // ответ прошлой партии здесь неверен
    await tapVisible(find.widgetWithText(MangaButton, AuditTheory.dayOnly.label));
    await waitFor(t, find.text(AuditTheory.dayOnly.rebuttal));
    await tapVisible(find.widgetWithText(MangaButton, AuditTheory.renamedStop.label));
    await waitFor(t, find.text(AuditCause.renamedStop.solved));
    await t.pumpWidget(const SizedBox());
  });
}
