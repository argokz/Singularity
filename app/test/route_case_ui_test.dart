import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/route_case.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/activities/route_case_screen.dart';
import 'package:voskhod/ui/screens/event_card.dart';

import 'app_smoke_test.dart' show waitFor;
import 'minigame_access_ui_test.dart' show expectTapTargets;
import 'route_case_test.dart' show addAgent, campaignWorld, succeed;

void main() {
  for (final (label, size, scale) in [
    ('', const Size(1080, 1920), 1.0),
    (' (360dp, крупный шрифт)', const Size(1080, 2220), 1.3),
  ]) {
    testWidgets('карточка агента → «Сшивка журнала» → вечерний рейс$label', (
      t,
    ) async {
      await _flow(t, size, scale);
    });
  }
}

Future<void> _flow(WidgetTester t, Size size, double scale) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 3;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final w = campaignWorld();
  succeed(w, addAgent(w, 'Ника'));
  expect(w.pending.single.event.id, routeCaseEventId);
  final missing = w.routeCase!.missingStop;
  SharedPreferences.setMockInitialValues({
    'voskhod_run_v1': jsonEncode(w.toJson()),
  });

  // запасные события грузятся заранее: второй запуск приложения в файле
  // иначе ждёт ассет за пределами runAsync
  await t.runAsync(
    () => rootBundle.loadString('assets/content/fallback_events.json'),
  );
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  final open = find.text('СШИТЬ ЖУРНАЛ');
  await waitFor(t, find.byType(EventCardScreen), tries: 120);
  await t.pump(const Duration(milliseconds: 500));
  expect(find.text('Две несовпадающие ведомости'), findsWidgets);
  await t.scrollUntilVisible(
    open,
    120,
    scrollable: find
        .descendant(
          of: find.byType(EventCardScreen),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  final game = GameScope.read(t.element(open));
  await Scrollable.ensureVisible(t.element(open), alignment: 0.5);
  await t.pump();
  await t.tap(open.hitTestable());
  await waitFor(t, find.byType(RouteCaseScreen), tries: 120);
  await t.pump(const Duration(milliseconds: 500));
  await expectTapTargets(t, 'сшивка журнала');
  expect(find.text('ОТЧЁТ ДИСПЕТЧЕРА'), findsOneWidget);

  // подсказки раскладывают журнал по времени
  final hint = find.byKey(const Key('case-hint'));
  for (var i = 0; i < 6 && hint.evaluate().isNotEmpty; i++) {
    await t.tap(hint);
    await t.pump();
  }
  expect(find.textContaining('Журнал сшит!'), findsOneWidget);

  Future<void> tapStop(String stop) async {
    final strip = find.text(stop);
    await t.scrollUntilVisible(
      strip,
      90,
      scrollable: find
          .descendant(
            of: find.byType(RouteCaseScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await Scrollable.ensureVisible(t.element(strip.first), alignment: 0.5);
    await t.pump();
    await t.tap(strip.hitTestable().first);
    await t.pump();
  }

  await tapStop('Депо');
  expect(find.textContaining('«Депо» в отчёте есть'), findsOneWidget);
  await tapStop(missing);
  await waitFor(t, find.text('ЕСТЬ!'));
  expect(game.world!.routeCase!.status, RouteCaseStatus.found);
  expect(game.world!.routes, hasLength(1));
  await t.tap(find.text('ГОТОВО'));
  await t.pump(const Duration(milliseconds: 600));
  await t.pump(const Duration(milliseconds: 600));
  expect(find.byType(RouteCaseScreen), findsNothing);
  // дело закрыто — карточка агента закрывается сама
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 300));
  }
  expect(find.byType(EventCardScreen), findsNothing);
  expect(
    game.world!.pending.any((p) => p.event.id == routeCaseEventId),
    isFalse,
  );
  await t.pumpWidget(const SizedBox());
}
