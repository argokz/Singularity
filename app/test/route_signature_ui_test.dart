import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/last_bus.dart';
import 'package:voskhod/core/sim/route_signature.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/event_card.dart';
import 'package:voskhod/ui/screens/run_screen.dart';

import 'app_smoke_test.dart' show waitFor;
import 'route_signature_test.dart' show nightBus;

void main() {
  testWidgets('документы на слушании и досье с метки карты при шрифте 160%', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

    final world = nightBus(toShift: false, byCore: true);
    world.codex['startup'] = 'ghost';
    resolveDecision(world, lastBusReplyId, 0);
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(world.toJson()),
    });
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(EventCardScreen), tries: 100);
    await t.pump(const Duration(milliseconds: 450));
    expect(
      find.descendant(
        of: find.byType(EventCardScreen),
        matching: find.text('Подпись под рейсом'),
      ),
      findsOneWidget,
    );

    final record = find.byKey(const ValueKey('route-evidence-decisionRecord'));
    final scroll = find.descendant(
      of: find.byKey(const Key('event-scroll')),
      matching: find.byType(Scrollable),
    );
    await t.scrollUntilVisible(record, 250, scrollable: scroll);
    await Scrollable.ensureVisible(t.element(record), alignment: 0.4);
    await t.pump();
    await t.tap(find.text('Протокол отправки').hitTestable());
    await t.pump();
    await t.pump(const Duration(milliseconds: 250));
    expect(find.textContaining('меньше шума'), findsOneWidget);

    final decision = find.byKey(const ValueKey('route-signature-choice-1'));
    await t.scrollUntilVisible(decision, 250, scrollable: scroll);
    await Scrollable.ensureVisible(t.element(decision), alignment: 0.4);
    await t.pump();
    await t.tap(decision.hitTestable());
    await waitFor(t, find.text('РЕШЕНО!'));
    expect(find.textContaining('Решение подписано'), findsOneWidget);
    await t.tap(find.text('ДАЛЬШЕ'));
    await t.pump(const Duration(milliseconds: 450));

    final controller = GameScope.read(t.element(find.byType(RunScreen)));
    expect(
      RouteSignatureVerdict.of(controller.world!),
      RouteSignatureVerdict.audit,
    );
    // Свежая партия находится на паузе. Идём на карту до дня проверки.
    await t.tap(find.text('Карта'));
    final marker = find.byKey(const ValueKey('route-signature-map'));
    await waitFor(t, marker.hitTestable());
    await t.tap(marker.hitTestable());
    final status = find.byKey(const ValueKey('route-signature-status'));
    await waitFor(t, status);
    expect(t.widget<Text>(status).data, contains('проверка в день'));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
