import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/witness_case.dart';
import 'package:voskhod/core/sim/witness_hearing.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/activities/witness_hearing_screen.dart';
import 'package:voskhod/ui/screens/event_card.dart';
import 'package:voskhod/ui/screens/run_screen.dart';

import 'app_smoke_test.dart' show waitFor;
import 'witness_hearing_test.dart' show finishedShift;

void main() {
  testWidgets(
    'два вопроса открывают свои аргументы и итог на карте при шрифте 160%',
    (t) async {
      t.view.physicalSize = const Size(360, 780);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final w = finishedShift(linkMiss: true);
      w.tick++;
      w.codex['startup'] = 'ghost';
      deliverWitnessCase(w);
      SharedPreferences.setMockInitialValues({
        'voskhod_run_v1': jsonEncode(w.toJson()),
        'voskhod_profile_v1': jsonEncode({
          'lightAnimations': true,
          'cyclePause': false,
        }),
      });
      await t.pumpWidget(const SingularityApp(enableAudio: false));
      await waitFor(t, find.byType(EventCardScreen), tries: 100);
      await t.pump(const Duration(milliseconds: 450));

      Future<void> pressVisible(Finder finder, Finder scroll) async {
        await t.scrollUntilVisible(finder, 225, scrollable: scroll);
        await Scrollable.ensureVisible(t.element(finder), alignment: 0.35);
        await t.pump();
        await t.tap(finder.hitTestable());
      }

      final announceScroll = find.descendant(
        of: find.byKey(const Key('event-scroll')),
        matching: find.byType(Scrollable),
      );
      await pressVisible(
        find.byKey(const ValueKey('witness-open')),
        announceScroll,
      );
      await waitFor(t, find.byType(WitnessHearingScreen));
      await t.pump(const Duration(milliseconds: 450));
      final board = find.byType(WitnessHearingScreen);
      final boardScroll = find.descendant(
        of: board,
        matching: find.byType(Scrollable),
      );

      await pressVisible(
        find.byKey(const ValueKey('witness-question-dispatcher-observation')),
        boardScroll,
      );
      await waitFor(t, find.textContaining('перевести на ручное управление'));
      await pressVisible(
        find.byKey(const ValueKey('witness-question-driver-record')),
        boardScroll,
      );
      await waitFor(t, find.text('СЛУШАНИЕ'));
      expect(
        find.byKey(const ValueKey('witness-argument-protectTraining')),
        findsNothing,
      );

      final argument = find.byKey(
        const ValueKey('witness-argument-reserveChannel'),
      );
      final semantics = t.ensureSemantics();
      try {
        await t.pump();
        expect(
          find.bySemanticsLabel('Внести в протокол · Оплатить резервный канал'),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
      await pressVisible(argument, boardScroll);
      await waitFor(t, find.text('ВНЕСЕНО В ПРОТОКОЛ'));
      expect(find.text('Оплатить резервный канал'), findsOneWidget);
      await t.tap(find.text('ГОТОВО').hitTestable());
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await waitFor(t, find.text('Карта').hitTestable());
      final controller = GameScope.read(t.element(find.byType(RunScreen)));
      expect(
        controller.world!.witnessCase!.verdict,
        WitnessArgument.reserveChannel,
      );

      await t.tap(find.text('Карта').hitTestable());
      final marker = find.byKey(const ValueKey('route-signature-map'));
      await waitFor(t, marker.hitTestable());
      await t.tap(marker.hitTestable());
      final mapStatus = find.byKey(const ValueKey('witness-map-status'));
      await waitFor(t, mapStatus);
      expect(t.widget<Text>(mapStatus).data, 'Слушание завершено');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}
