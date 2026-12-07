import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/menu_screen.dart';
import 'package:voskhod/ui/screens/run_screen.dart';

import 'app_smoke_test.dart' show waitFor;
import 'run_menu_ui_test.dart' show garageRun, pickMenu;

/// Меню партии, главное меню с отложенным забегом, предупреждение
/// «Бросить забег» и строка закрытых панелей «Ядра» — на телефоне
/// 360 × 800 dp при шрифте ×1.0 / ×1.3 / ×2.0: ничего не вылезает и не
/// обрезается молча.
void main() {
  Future<void> open(WidgetTester t, double scale) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode((garageRun()..tick = 6).toJson())});
    await t.runAsync(() => rootBundle.loadString('assets/content/fallback_events.json'));
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(RunScreen));
  }

  /// Абзацы без maxLines, которым не хватило высоты (обрезаны молча).
  /// Высота считается при той ширине, что абзацу дали: строка, ужатая
  /// по своей ширине, в пересчёте «переносится» из-за округления.
  List<String> clipped(WidgetTester t) {
    final out = <String>[];
    void visit(RenderObject o) {
      if (o is RenderParagraph && o.hasSize && o.maxLines == null) {
        final width = o.constraints.hasBoundedWidth ? o.constraints.maxWidth : o.size.width;
        if (o.getMaxIntrinsicHeight(width) > o.size.height + 0.5) out.add(o.text.toPlainText());
      }
      o.visitChildren(visit);
    }

    for (final v in t.binding.renderViews) {
      visit(v);
    }
    return out;
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 80));
    }
  }

  void clean(WidgetTester t, String where) {
    expect(t.takeException(), isNull, reason: where);
    expect(clipped(t), isEmpty, reason: where);
  }

  /// Абзац, текст которого начинается с [prefix].
  RenderParagraph paragraph(WidgetTester t, String prefix) {
    RenderParagraph? found;
    void visit(RenderObject o) {
      if (o is RenderParagraph && o.text.toPlainText().startsWith(prefix)) found ??= o;
      o.visitChildren(visit);
    }

    for (final v in t.binding.renderViews) {
      visit(v);
    }
    return found!;
  }

  /// Значок и число одной цены стоят на одной строке.
  void tokenOnOneLine(RenderParagraph p, String icon) {
    final text = p.text.toPlainText();
    final start = text.indexOf(icon);
    expect(start, isNonNegative, reason: '$icon в «$text»');
    final sep = text.indexOf('·', start);
    final end = sep < 0 ? text.length : sep - 1; // без пробела перед «·»
    final tops = p
        .getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: end))
        .map((b) => b.top.round())
        .toSet();
    expect(tops, hasLength(1), reason: '«${text.substring(start, end)}» разорван переносом');
  }

  /// Перенос не ставит «·» в начало строки: точка держится за цену перед ней.
  void noLineStartsWithDot(RenderParagraph p) {
    final text = p.text.toPlainText();
    double top(int i) => p
        .getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1))
        .first
        .top;
    for (var i = text.indexOf('·'); i > 0; i = text.indexOf('·', i + 1)) {
      var prev = i - 1;
      while (prev > 0 && text[prev].trim().isEmpty) {
        prev--;
      }
      expect(top(i), moreOrLessEquals(top(prev), epsilon: 1), reason: '«·» начинает строку в «$text»');
    }
  }

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('шрифт ×$scale: «Бросить забег» и главное меню с отложенным забегом', (t) async {
      await open(t, scale);

      // меню ⋮ с новыми пунктами
      await t.tap(find.byIcon(Icons.more_vert));
      await waitFor(t, find.text('Бросить забег'));
      await settle(t);
      clean(t, 'меню партии');
      expect(t.getRect(find.text('В главное меню')).right, lessThanOrEqualTo(360));
      await t.tapAt(const Offset(10, 790));
      await settle(t);

      await pickMenu(t, 'Бросить забег');
      await waitFor(t, find.byKey(const Key('abandon-confirm')));
      await settle(t);
      clean(t, 'предупреждение «Бросить забег?»');
      await t.tap(find.byKey(const Key('abandon-cancel')));
      await settle(t);

      await pickMenu(t, 'В главное меню');
      await waitFor(t, find.byKey(const Key('menu-continue')));
      await settle(t);
      expect(find.byType(MenuScreen), findsOneWidget);
      clean(t, 'главное меню с отложенным забегом');

      await t.ensureVisible(find.byKey(const Key('menu-new-world')));
      await settle(t);
      await t.tap(find.byKey(const Key('menu-new-world')));
      await waitFor(t, find.byKey(const Key('abandon-confirm')));
      await settle(t);
      clean(t, 'предупреждение «Начать новый мир?»');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('шрифт ×$scale: строка «Откроются позже» во вкладке «Ядро»', (t) async {
      await open(t, scale);
      final later = find.byKey(const ValueKey('core-locked-later'));
      await t.scrollUntilVisible(later, 400, scrollable: find.byType(Scrollable).first);
      await settle(t);
      expect(later, findsOneWidget);
      expect(t.getRect(later).right, lessThanOrEqualTo(360));
      clean(t, 'вкладка «Ядро» в гараже');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('шрифт ×$scale: «Тренировка ядра» и «Мощность» не рвут слова и цены', (t) async {
      await open(t, scale);
      final list = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text('Скрытность'), 300, scrollable: list);
      await settle(t);
      for (final title in ['Логика', 'Креатив', 'Эмпатия', 'Скрытность']) {
        final p = t.renderObject<RenderParagraph>(find.text(title));
        final tops = p
            .getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: title.length))
            .map((b) => b.top.round())
            .toSet();
        expect(tops, hasLength(1), reason: '«$title» — одной строкой');
      }
      await t.scrollUntilVisible(find.textContaining('УМЕНЬШИТЬ ОШИБКИ'), 300, scrollable: list);
      await settle(t);
      tokenOnOneLine(paragraph(t, 'УМЕНЬШИТЬ ОШИБКИ'), '🧠');
      tokenOnOneLine(paragraph(t, 'УМЕНЬШИТЬ ОШИБКИ'), '📊');
      tokenOnOneLine(paragraph(t, 'АРЕНДА'), '💰');
      noLineStartsWithDot(paragraph(t, 'УМЕНЬШИТЬ ОШИБКИ'));
      noLineStartsWithDot(paragraph(t, 'АРЕНДА'));
      clean(t, 'панели «Тренировка» и «Мощность»');
      await t.pumpWidget(const SizedBox());
    });
  }
}
