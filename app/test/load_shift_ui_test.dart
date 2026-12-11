import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/sim/route_signature.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/activities/load_shift_screen.dart';
import 'package:voskhod/ui/screens/run_screen.dart';
import 'package:voskhod/ui/screens/event_card.dart';

import 'app_smoke_test.dart' show waitFor;
import 'load_shift_test.dart' show startShift;

void main() {
  testWidgets(
    'смену можно начать с карточки и продолжить с карты при шрифте 160%',
    (t) async {
      t.view.physicalSize = const Size(360, 780);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

      final w = startShift(RouteSignatureVerdict.audit, spare: false);
      w.codex['startup'] = 'ghost';
      SharedPreferences.setMockInitialValues({
        'voskhod_run_v1': jsonEncode(w.toJson()),
        'voskhod_profile_v1': jsonEncode({
          'lightAnimations': true,
          'cyclePause': false,
        }),
      });
      await t.pumpWidget(const SingularityApp(enableAudio: false));
      final launch = find.byKey(const ValueKey('load-shift-open'));
      await waitFor(t, find.byType(EventCardScreen), tries: 100);
      await t.pump(const Duration(milliseconds: 400));
      final scroll = find.descendant(
        of: find.byKey(const Key('event-scroll')),
        matching: find.byType(Scrollable),
      );
      await t.scrollUntilVisible(launch, 300, scrollable: scroll);
      await Scrollable.ensureVisible(t.element(launch), alignment: 0.3);
      await t.pump();
      await t.tap(launch.hitTestable());
      await waitFor(t, find.byType(LoadShiftScreen));
      await t.pump(const Duration(milliseconds: 400));

      final commit = find.byKey(const ValueKey('load-shift-commit'));
      expect(find.text('Резерв 2'), findsOneWidget);
      await t.tap(commit.hitTestable());
      await waitFor(t, find.text('ПОДГОТОВКА · 2/3'));
      Navigator.of(t.element(find.byType(LoadShiftScreen))).pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      final later = find.text('Отложить до карты');
      await t.scrollUntilVisible(later, 200, scrollable: scroll);
      await Scrollable.ensureVisible(t.element(later), alignment: 0.4);
      await t.pump();
      await t.tap(later.hitTestable());
      await waitFor(t, find.text('РЕШЕНО!'));
      await t.tap(find.text('ДАЛЬШЕ').hitTestable());
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(find.byType(EventCardScreen), findsNothing);
      await t.tap(find.text('Карта').hitTestable());
      final marker = find.byKey(const ValueKey('route-signature-map'));
      await waitFor(t, marker.hitTestable());
      await t.tap(marker.hitTestable());
      final mapLaunch = find.byKey(const ValueKey('load-shift-map-open'));
      await waitFor(t, mapLaunch);
      await t.pump(const Duration(milliseconds: 400));
      await Scrollable.ensureVisible(t.element(mapLaunch), alignment: 0.3);
      await t.pump();
      await t.tap(mapLaunch.hitTestable());
      await waitFor(t, find.text('ПОДГОТОВКА · 2/3'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));

      await waitFor(t, commit.hitTestable());
      await t.tap(commit.hitTestable());
      await waitFor(t, find.text('ПИК · 3/3'));
      await waitFor(t, commit.hitTestable());
      await t.tap(commit.hitTestable());
      await waitFor(t, find.text('Службы выдержали пик'));
      expect(find.text('Обучение отложено'), findsOneWidget);
      await t.tap(find.text('ГОТОВО').hitTestable());
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      final status = find.byKey(const ValueKey('load-shift-map-status'));
      await waitFor(t, status);
      expect(t.widget<Text>(status).data, 'Депо и связь выдержали пик');
      expect(
        GameScope.read(t.element(find.byType(RunScreen)))
            .world!
            .loadShiftOrders,
        hasLength(3),
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}
