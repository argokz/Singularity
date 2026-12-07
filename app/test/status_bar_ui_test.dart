import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/manga.dart';
import 'package:voskhod/ui/screens/event_card.dart';
import 'package:voskhod/ui/screens/run_screen.dart';

import 'app_smoke_test.dart' show waitFor;

/// Телефон 360 × 800 dp с вырезом под строку состояния 24 dp.
void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 3;
  t.view.padding = const FakeViewPadding(top: 72);
  t.view.viewPadding = const FakeViewPadding(top: 72);
  addTearDown(t.view.reset);
}

/// Стиль строки состояния, который фреймворк отдаст системе: та же разметка,
/// которую RenderView ищет у верхнего края экрана.
SystemUiOverlayStyle? _statusBarStyle(WidgetTester t) {
  final view = t.binding.renderViews.first;
  return view.debugLayer!.find<SystemUiOverlayStyle>(const Offset(180, 10));
}

Future<void> _open(WidgetTester t, WorldState w, Finder ready) async {
  SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
  await t.runAsync(() => rootBundle.loadString('assets/content/fallback_events.json'));
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, ready);
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  test('тема: светлые значки строки состояния над тёмными AppBar', () {
    final style = Manga.theme().appBarTheme.systemOverlayStyle!;
    expect(style.statusBarIconBrightness, Brightness.light);
    expect(style.statusBarBrightness, Brightness.dark);
    expect(Manga.statusBar.statusBarColor, const Color(0x00000000));
  });

  testWidgets('карточка события: значки строки состояния светлые', (t) async {
    _phone(t);
    final w = generateRun(seed: 11, difficulty: Difficulty.engineer, withCampaign: true);
    await _open(t, w, find.byType(EventCardScreen));
    expect(t.takeException(), isNull);
    expect(_statusBarStyle(t)?.statusBarIconBrightness, Brightness.light);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('экран забега: под строкой состояния тёмная полоса, значки светлые', (t) async {
    _phone(t);
    final w = generateRun(seed: 11, difficulty: Difficulty.engineer, withCampaign: true);
    w.pending.clear();
    await _open(t, w, find.byType(RunScreen));
    expect(t.takeException(), isNull);
    expect(_statusBarStyle(t)?.statusBarIconBrightness, Brightness.light);
    // зона под системными значками закрашена цветом полосы ресурсов
    final inset = find.descendant(
      of: find.byType(RunScreen),
      matching: find.byWidgetPredicate((w) => w is ColoredBox && w.color == Manga.graphite),
    );
    final top = t.getRect(inset.first);
    expect(top.top, 0);
    expect(top.height, 24);
    expect(top.width, 360);
    // полоса ресурсов начинается сразу под строкой состояния
    expect(t.getTopLeft(find.byType(ResourceStrip)).dy, 24);
    await t.pumpWidget(const SizedBox());
  });
}
