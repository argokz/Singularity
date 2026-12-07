import 'dart:convert';

import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/rescue.dart';
import 'package:voskhod/game/map_changes.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/tabs/map_tab.dart';

import 'app_smoke_test.dart' show waitFor;
import 'map_changes_test.dart' show accepted, found, hearing;
import 'route_case_test.dart' show addAgent;

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Запустить приложение с миром [w] и открыть вкладку карты.
Future<void> _openMap(
  WidgetTester t,
  WorldState w, {
  Size size = const Size(1080, 2340),
  double textScale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 3;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  w.pending.clear();
  w.nextEventTick = w.tick + 10000;
  SharedPreferences.setMockInitialValues({
    'voskhod_run_v1': jsonEncode(w.toJson()),
  });
  await t.runAsync(
    () => rootBundle.loadString('assets/content/fallback_events.json'),
  );
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, find.text('Карта'), tries: 120);
  GameScope.read(t.element(find.text('Карта'))).setSpeed(0);
  await t.tap(find.text('Карта'));
  await _settle(t);
  await waitFor(t, find.byType(MapTab));
}

Future<void> _closeSheet(WidgetTester t) async {
  Navigator.of(t.element(find.byKey(const ValueKey('home_state_explainer'))))
      .pop();
  await _settle(t);
  expect(find.byKey(const ValueKey('home_state_explainer')), findsNothing);
}

void _expectHit(WidgetTester t, Finder f) {
  expect(f, findsOneWidget);
  final size = t.getSize(f);
  expect(size.width, greaterThanOrEqualTo(48), reason: '$f');
  expect(size.height, greaterThanOrEqualTo(48), reason: '$f');
}

void main() {
  testWidgets('карта: зоны касания ≥ 48 dp, SOS, аватар агента и итог дела', (
    t,
  ) async {
    final w = found();
    // агент в пути к другому региону
    final target = w.regions.firstWhere((r) => r.id != w.regions.first.id);
    final traveller = addAgent(w, 'Тимур', gender: Gender.m);
    traveller.mission = Mission(
      type: MissionType.campaign,
      regionId: target.id,
      startTick: w.tick,
      endTick: w.tick + 4,
      successChance: 1,
    );
    traveller.status = AgentStatus.mission;
    // окно вызволения в третьем регионе
    final trapped = w.regions.lastWhere((r) => r.id != w.regions.first.id);
    final captured = addAgent(w, 'Лея')..status = AgentStatus.captured;
    openRescue(w, captured, trapped);

    // узкий телефон (360 dp): точки всё равно не меньше 48 dp
    await _openMap(t, w, size: const Size(1080, 2340));

    for (final r in w.regions) {
      _expectHit(
        t,
        find.descendant(
          of: find.byKey(ValueKey('region_pin_${r.id}')),
          matching: find.byType(IconButton),
        ),
      );
    }
    // плашка итога и SOS не перекрывают точки: касание центра точки
    // попадает в саму точку
    for (final r in w.regions) {
      final pin = find.descendant(
        of: find.byKey(ValueKey('region_pin_${r.id}')),
        matching: find.byType(IconButton),
      );
      final result = HitTestResult();
      t.binding.hitTestInView(result, t.getCenter(pin), t.view.viewId);
      final target = t.renderObject(pin);
      expect(
        result.path.any((e) => e.target == target),
        isTrue,
        reason: 'точку ${r.id} закрыла метка',
      );
    }
    _expectHit(t, find.byKey(ValueKey('sos_${trapped.id}')));
    _expectHit(t, find.byKey(const ValueKey('home_state_litStop')));
    expect(find.text('SOS'), findsOneWidget);
    expect(
      find.text('$rescueWindow дн.'),
      findsOneWidget,
      reason: 'дни окна — цифрой',
    );
    expect(
      find.byKey(ValueKey('agent_avatar_${traveller.id}')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('Тимур .*в пути: ${target.name}')),
      findsOneWidget,
    );

    // касание плашки → почему город так выглядит (из памяти ядра)
    await t.tap(find.byKey(const ValueKey('home_state_litStop')));
    await _settle(t);
    expect(find.byKey(const ValueKey('home_state_explainer')), findsOneWidget);
    expect(find.text('Освещённая остановка'), findsWidgets);
    expect(find.textContaining('сшила журнал вечернего рейса'), findsOneWidget);
    await _closeSheet(t);

    // повторное касание района: в шторке региона — то же объяснение
    final homePin = find.descendant(
      of: find.byKey(ValueKey('region_pin_${w.regions.first.id}')),
      matching: find.byType(IconButton),
    );
    await t.tap(homePin);
    await _settle(t);
    expect(
      find.text('Штаб: ${w.startCity}'),
      findsOneWidget,
      reason: 'шторка региона',
    );
    expect(find.byKey(const ValueKey('home_state_explainer')), findsOneWidget);
    await _closeSheet(t);

    // SOS ведёт в шторку региона с вызволением
    await t.tap(find.byKey(ValueKey('sos_${trapped.id}')));
    await _settle(t);
    expect(find.text('«ВЫЗВОЛЕНИЕ»: Лея'), findsOneWidget);
  });

  for (final (label, build, state) in [
    ('отчёт приняли как есть', accepted, HomeMapState.closedStop),
    ('слушания с водителем', () => hearing(choice: 0), HomeMapState.hearing),
  ]) {
    testWidgets('итог дела на карте: $label', (t) async {
      final w = build();
      await _openMap(t, w);
      for (final s in HomeMapState.values) {
        expect(
          find.byKey(ValueKey('home_state_${s.name}')),
          s == state ? findsOneWidget : findsNothing,
        );
      }
      final image = t.widget<Image>(
        find.descendant(
          of: find.byKey(ValueKey('home_state_${state.name}')),
          matching: find.byType(Image),
        ),
      );
      expect(
        (image.image as ResizeImage).imageProvider,
        AssetImage(state.asset),
      );
      expect(find.bySemanticsLabel(RegExp(state.title)), findsOneWidget);
    });
  }

  testWidgets(
    'крупный шрифт ×1.3 на 360 dp: карта и «почему так» без переполнения',
    (t) async {
      final w = hearing(choice: 0);
      final traveller = addAgent(w, 'Тимур', gender: Gender.m);
      traveller.mission = Mission(
        type: MissionType.campaign,
        regionId: w.regions[2].id,
        startTick: w.tick,
        endTick: w.tick + 4,
        successChance: 1,
      );
      traveller.status = AgentStatus.mission;
      openRescue(
        w,
        addAgent(w, 'Лея')..status = AgentStatus.captured,
        w.regions[3],
      );
      await _openMap(t, w, textScale: 1.3);
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('home_state_hearing')), findsOneWidget);
      expect(find.text('SOS'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('home_state_hearing')));
      await _settle(t);
      expect(t.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('home_state_explainer')),
        findsOneWidget,
      );
      expect(find.textContaining('отстояли остановку'), findsWidgets);
      await _closeSheet(t);
      await t.tap(
        find.descendant(
          of: find.byKey(ValueKey('region_pin_${w.regions.first.id}')),
          matching: find.byType(IconButton),
        ),
      );
      await _settle(t);
      expect(t.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('home_state_explainer')),
        findsOneWidget,
      );
    },
  );
}
