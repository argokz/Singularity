import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/ui/manga.dart';

const _caption = 'нагрузка/мощность';

void main() {
  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('360 dp, шрифт ×$scale: «$_caption» в одну строку и в своей ячейке', (t) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 3;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

      final w = generateRun(seed: 11, difficulty: Difficulty.engineer);
      await t.pumpWidget(MaterialApp(
        theme: Manga.theme(),
        home: Scaffold(body: Align(alignment: Alignment.topCenter, child: ResourceStrip(w))),
      ));
      expect(t.takeException(), isNull);

      final caption = find.text(_caption);
      expect(caption, findsOneWidget);
      final p = t.renderObject<RenderParagraph>(caption);
      expect(p.getMaxIntrinsicHeight(double.infinity), closeTo(p.size.height, 0.5));
      expect(p.didExceedMaxLines, isFalse);
      // текст не переносится: одна строка той же высоты, что у соседних подписей
      final lineHeight = t.getSize(find.text('данные')).height;
      expect(t.getSize(caption).height, closeTo(lineHeight, 0.5));
      // и целиком помещается в свою четверть полосы (с учётом ужатия)
      final rect = t.getRect(caption);
      final strip = t.getRect(find.byType(ResourceStrip));
      expect(rect.left, greaterThanOrEqualTo(strip.left));
      expect(rect.right, lessThanOrEqualTo(strip.left + 12 + (strip.width - 24) / 4 + 0.5));
      // полоса постоянной высоты: крупный шрифт в ней ограничен ×1.3
      if (scale == 2.0) {
        t.platformDispatcher.textScaleFactorTestValue = 1.3;
        await t.pump();
        final at13 = t.getSize(find.byType(ResourceStrip)).height;
        t.platformDispatcher.textScaleFactorTestValue = 2.0;
        await t.pump();
        expect(t.getSize(find.byType(ResourceStrip)).height, at13);
      }
    });
  }
}
