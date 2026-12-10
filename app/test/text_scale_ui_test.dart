import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/codex.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/manga.dart';
import 'package:voskhod/ui/screens/codex_screen.dart';
import 'package:voskhod/ui/screens/event_card.dart';
import 'package:voskhod/ui/screens/run_screen.dart';

import 'app_smoke_test.dart' show waitFor;

/// Телефон 360 × 800 dp с системным масштабом шрифта [scale].
void _phone(WidgetTester t, double scale) {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 3;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _open(WidgetTester t, WorldState w, Finder ready) async {
  SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
  // большой ассет грузится через изолят: со второго теста файла кэш пуст,
  // и без настоящего async загрузка в фейковом времени не завершается
  await t.runAsync(() => rootBundle.loadString('assets/content/fallback_events.json'));
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, ready);
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

/// Текст, который перенёсся сильнее, чем позволяет его коробка постоянной
/// высоты, не бросает исключения — он молча обрезается. Ищем такие абзацы
/// без [Text.maxLines] (с ним обрезка намеренная, с многоточием).
List<String> _clippedTexts(WidgetTester t) {
  final out = <String>[];
  void visit(RenderObject o) {
    if (o is RenderParagraph && o.hasSize && o.maxLines == null) {
      final need = o.getMaxIntrinsicHeight(o.size.width);
      if (need > o.size.height + 0.5) out.add(o.text.toPlainText());
    }
    o.visitChildren(visit);
  }
  for (final v in t.binding.renderViews) {
    visit(v);
  }
  return out;
}

const _scales = [1.0, 1.3, 2.0];

void main() {
  testWidgets('шапка забега одной высоты при ×1.3 и ×2.0: вкладки не сдвигаются', (t) async {
    _phone(t, 1.3);
    final w = generateRun(seed: 11, difficulty: Difficulty.engineer, withCampaign: true);
    w.pending.clear();
    await _open(t, w, find.byType(RunScreen));
    double tabsTop() => t.getTopLeft(find.byType(IndexedStack).first).dy;
    final before = tabsTop();
    t.platformDispatcher.textScaleFactorTestValue = 2.0;
    await t.pump(const Duration(milliseconds: 100));
    expect(t.takeException(), isNull);
    expect(tabsTop(), before);
    await t.pumpWidget(const SizedBox());
  });

  for (final scale in _scales) {
    testWidgets('крупный шрифт ×$scale: шапка забега и нижняя панель без переполнения', (t) async {
      _phone(t, scale);
      final w = generateRun(seed: 11, difficulty: Difficulty.engineer, withCampaign: true);
      w.pending.clear();
      await _open(t, w, find.byType(RunScreen));
      expect(t.takeException(), isNull);
      expect(find.byType(ResourceStrip), findsOneWidget);
      expect(find.textContaining('ЭПОХА:'), findsOneWidget);
      for (final tab in ['Ядро', 'Агенты', 'Карта', 'Лента']) {
        expect(find.text(tab), findsOneWidget);
      }
      expect(_clippedTexts(t), isEmpty, reason: 'обрезанный текст в шапке или панели');
      // цель помещается в свои две строки целиком, без многоточия: в тестовом
      // шрифте каждая буква — квадрат, и уже при ×1.0 цель влезает только
      // благодаря ужатию (при ×1.3 квадратный шрифт шире любого настоящего)
      if (scale == 1.0) {
        final goal = t.renderObject<RenderParagraph>(find.textContaining(describeGoal(w)));
        expect(goal.didExceedMaxLines, isFalse);
      }
      // шапка сжимает только свой шрифт: множитель не выше 1.3
      final header = find.textContaining('ЭПОХА:');
      final clamped = MediaQuery.textScalerOf(t.element(header)).scale(10) / 10;
      expect(clamped, lessThanOrEqualTo(1.3 + 1e-9));
      // переключение вкладок не ломает раскладку
      for (final tab in ['Агенты', 'Карта', 'Лента', 'Ядро']) {
        await t.tap(find.text(tab));
        await t.pump(const Duration(milliseconds: 120));
        expect(t.takeException(), isNull, reason: 'вкладка $tab');
      }
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('крупный шрифт ×$scale: «Договор на салфетке» и его выборы', (t) async {
      _phone(t, scale);
      final w = generateRun(seed: 11, difficulty: Difficulty.engineer, withCampaign: true);
      expect(w.pending.first.event.title, 'Договор на салфетке');
      await _open(t, w, find.byType(EventCardScreen));
      expect(t.takeException(), isNull);
      expect(find.text('ВОПРОС ЭПОХИ'), findsOneWidget);
      expect(find.text('Договор на салфетке'), findsWidgets);
      // ответ закреплён внизу: виден сразу, без прокрутки
      final answer = find.byKey(const Key('campaign-answer'));
      expect(answer.hitTestable(), findsOneWidget);
      expect(_clippedTexts(t), isEmpty);
      await t.tap(answer);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 60));
      }
      expect(t.takeException(), isNull);
      final sheet = find
          .descendant(of: find.byKey(const Key('answer-sheet')), matching: find.byType(Scrollable))
          .first;
      for (final c in w.pending.first.event.choices) {
        final label = find.text(c.label);
        await t.scrollUntilVisible(label, 150, scrollable: sheet);
        await t.pump(const Duration(milliseconds: 100));
        expect(label, findsOneWidget);
        expect(t.takeException(), isNull, reason: c.label);
        expect(_clippedTexts(t), isEmpty, reason: c.label);
      }
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('крупный шрифт ×$scale: экран Кодекса без переполнения', (t) async {
      _phone(t, scale);
      late WorldState w;
      for (var seed = 1;; seed++) {
        w = generateRun(seed: seed, difficulty: Difficulty.engineer)..era = Era.corporation;
        w.codex['startup'] = 'swarm';
        if (codexOffers(w).any((d) => d.id == 'empathy')) break;
      }
      w.pending.clear();
      final offers = codexOffers(w);
      await _open(t, w, find.byType(CodexScreen));
      expect(t.takeException(), isNull);
      for (final d in offers) {
        final card = find.text(d.title.toUpperCase());
        await t.scrollUntilVisible(card, 120, scrollable: find.byType(Scrollable).first);
        await t.ensureVisible(card);
        await t.pump();
        await t.tap(card);
        await t.pump();
        expect(find.text('ПРИНЯТЬ «${d.title.toUpperCase()}»'), findsOneWidget);
        expect(t.takeException(), isNull, reason: d.id);
        expect(_clippedTexts(t), isEmpty, reason: d.id);
      }
      await t.pumpWidget(const SizedBox());
    });
  }
}
