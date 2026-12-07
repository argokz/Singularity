import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/manga.dart';
import 'package:voskhod/ui/manga_page.dart';
import 'package:voskhod/ui/screens/cycle_screen.dart';
import 'package:voskhod/ui/screens/event_card.dart' show SceneArt;

import 'app_smoke_test.dart' show waitFor;

/// Подпись ровно на 90 знаков — потолок, до которого сервер режет `caption`.
const _caption90 = 'Гараж в Шымкенте гудит: команда растёт, а соперники уже поглядывают на наш гараж и серверы';

/// Худший случай на тот же потолок: широкие буквы (Ш, Щ, Ж, М) занимают
/// больше места, а реплика и имя — на пределе серверного `clip` (120 и 40).
const _wide90 = 'Шумный жаркий щит: машины жужжат, шеф Шамшиев шлёт шифровки, а мы ждём ШИМ-шины шестьдесят';
const _wideSpeaker = 'Шамшиева Жанна Шамильевна, шеф штаба ШИ…';
const _wideLine =
    'Мы шагаем шире, шумим громче и шифруем каждый шаг, чтобы машины в штабе не сумели нас поймать сегодня ночью, держись к…';

/// Настоящий Roboto из SDK Flutter: тестовый шрифт рисует каждую букву
/// квадратом во всю высоту, и по нему нельзя проверить, влезает ли подпись.
Future<void> _loadRoboto() async {
  final roots = [
    if (Platform.environment['FLUTTER_ROOT'] case final r?) '$r/bin/cache/artifacts/material_fonts',
    // flutter_tester лежит в bin/cache/artifacts/engine/<платформа>/
    '${File(Platform.resolvedExecutable).parent.parent.parent.path}/material_fonts',
  ];
  final dir = roots.map(Directory.new).firstWhere((d) => d.existsSync(),
      orElse: () => throw StateError('нет шрифтов Roboto в SDK: $roots'));
  final loader = FontLoader('Roboto');
  for (final f in ['Regular', 'Italic', 'Medium', 'Bold', 'BoldItalic', 'Black', 'BlackItalic']) {
    final bytes = File('${dir.path}/Roboto-$f.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// Телефон 360 dp и заданный масштаб текста.
void _phone(WidgetTester t, double textScale) {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

RenderParagraph _paragraph(WidgetTester t, Finder text) => t.renderObject<RenderParagraph>(text);

void _expectInside(Rect inner, Rect outer, String reason) {
  const eps = 2.0; // кадры чуть повёрнуты
  expect(inner.left, greaterThanOrEqualTo(outer.left - eps), reason: reason);
  expect(inner.top, greaterThanOrEqualTo(outer.top - eps), reason: reason);
  expect(inner.right, lessThanOrEqualTo(outer.right + eps), reason: reason);
  expect(inner.bottom, lessThanOrEqualTo(outer.bottom + eps), reason: reason);
}

void main() {
  setUpAll(_loadRoboto);

  test('подпись для проверки — ровно потолок сервера', () {
    expect(_caption90.length, mangaCaptionMaxChars);
    expect(_wide90.length, mangaCaptionMaxChars);
    expect(_wideSpeaker.length, 40);
    expect(_wideLine.length, lessThanOrEqualTo(120));
  });

  const panels = [
    RecapPanel('scene_garage', _caption90, 'Вика', 'Нас уже трое! Давайте сделаем так, чтобы весь мир нам завидовал!'),
    RecapPanel('scene_office', 'Мята пошла на дело, но замки оказались хитрее.', 'Мята',
        'Всё по плану. Почти. Ладно, пароль тут не сработал.'),
    RecapPanel('scene_datacenter', _caption90, 'ВОСХОД', 'Стойки горячие, лавочники довольны. Что дальше?'),
  ];

  group('SceneArt', () {
    testWidgets('в Stack картинка занимает всю ширину кадра, без белой полосы справа', (t) async {
      for (final key in ['scene_garage', 'scene_no_such_art']) {
        await t.pumpWidget(MaterialApp(
          home: Center(
            child: SizedBox(
              width: 322,
              // как в комиксе цикла и на карточке финала: Stack с вольной шириной
              child: Stack(children: [SceneArt(key: ValueKey(key), artKey: key, height: 150)]),
            ),
          ),
        ));
        await t.pump();
        expect(t.getSize(find.byKey(ValueKey(key))), const Size(322, 150), reason: key);
        expect(t.takeException(), isNull);
      }
    });

    testWidgets('в колонке и с бесконечной высотой — по размеру родителя', (t) async {
      await t.pumpWidget(const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            height: 400,
            child: Column(children: [
              SceneArt(key: ValueKey('col'), artKey: 'scene_garage', height: 170),
              Expanded(child: SceneArt(key: ValueKey('fill'), artKey: 'scene_office', height: double.infinity)),
            ]),
          ),
        ),
      ));
      await t.pump();
      expect(t.getSize(find.byKey(const ValueKey('col'))), const Size(300, 170));
      expect(t.getSize(find.byKey(const ValueKey('fill'))), const Size(300, 230));
      expect(t.takeException(), isNull);
    });
  });

  group('комикс цикла на телефоне 360 dp', () {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('масштаб текста $scale: картинка во всю ширину, подпись внутри кадра', (t) async {
        _phone(t, scale);
        await t.pumpWidget(MaterialApp(
          theme: Manga.theme(),
          home: Scaffold(
            body: ListView(padding: const EdgeInsets.all(16), children: [
              for (final (i, p) in panels.indexed) ...[
                CycleComicPanel(panel: p, index: i),
                const SizedBox(height: 10),
              ],
            ]),
          ),
        ));
        await t.pump();
        expect(t.takeException(), isNull, reason: 'без переполнения');

        for (var i = 0; i < 3; i++) {
          final panel = t.getRect(find.byKey(ValueKey('cycle_comic_panel_$i')));
          expect(panel.width, closeTo(328, 1), reason: '360 − два поля по 16');
          final art = find.descendant(
              of: find.byKey(ValueKey('cycle_comic_panel_$i')), matching: find.byType(SceneArt));
          // рамка панели — по 3 dp с каждой стороны
          expect(t.getSize(art).width, closeTo(panel.width - 2 * Manga.border, 1),
              reason: 'кадр $i: картинка без белой полосы справа');
          expect(t.getSize(art).height, greaterThanOrEqualTo(CycleComicPanel.minHeight),
              reason: 'картинка тянется за кадром, если текст его вырастил');

          final caption = t.getRect(find.byKey(ValueKey('cycle_comic_caption_$i')));
          _expectInside(caption, panel, 'кадр $i: подпись не режется рамкой');
          final line = t.getRect(find.textContaining(panels[i].line));
          _expectInside(line, panel, 'кадр $i: облачко внутри кадра');
          expect(caption.bottom, lessThan(line.top), reason: 'кадр $i: подпись не наезжает на облачко');
        }
        // 90 знаков влезают целиком при любом шрифте: кадр растёт, а не режет подпись
        for (final text in find.text(_caption90).evaluate()) {
          final p = text.renderObject! as RenderParagraph;
          expect(p.didExceedMaxLines, isFalse, reason: 'масштаб $scale: подпись в 90 знаков без многоточия');
        }
        expect(find.text(_caption90), findsNWidgets(2));
      });

      testWidgets('масштаб текста $scale: широкие буквы и реплика на пределе — целиком и внутри кадра', (t) async {
        _phone(t, scale);
        await t.pumpWidget(MaterialApp(
          theme: Manga.theme(),
          home: Scaffold(
            body: ListView(padding: const EdgeInsets.all(16), children: const [
              CycleComicPanel(panel: RecapPanel('scene_no_such_art', _wide90, _wideSpeaker, _wideLine), index: 0),
            ]),
          ),
        ));
        await t.pump();
        expect(t.takeException(), isNull, reason: 'без переполнения');
        expect(_paragraph(t, find.text(_wide90)).didExceedMaxLines, isFalse,
            reason: 'масштаб $scale: широкая подпись без многоточия');
        final panel = t.getRect(find.byKey(const ValueKey('cycle_comic_panel_0')));
        final caption = t.getRect(find.byKey(const ValueKey('cycle_comic_caption_0')));
        final line = t.getRect(find.textContaining(_wideLine));
        _expectInside(caption, panel, 'подпись внутри кадра');
        _expectInside(line, panel, 'облачко внутри кадра');
        expect(caption.bottom, lessThan(line.top), reason: 'подпись не наезжает на облачко');
      });
    }

    testWidgets('след по регионам: зазор перед шкалой, длинное имя переносится', (t) async {
      final w = generateRun(seed: 4242, difficulty: Difficulty.engineer);
      final region = w.regions.reduce((a, b) => a.name.length >= b.name.length ? a : b);
      expect(region.name.length, greaterThanOrEqualTo(18), reason: 'берём самое длинное имя');
      for (final scale in [1.0, 2.0]) {
        _phone(t, scale);
        await t.pumpWidget(MaterialApp(
          theme: Manga.theme(),
          home: Scaffold(
            body: ListView(padding: const EdgeInsets.all(16), children: [
              MangaPanel(child: Column(children: [for (final r in w.regions) RegionTraceRow(region: r)])),
            ]),
          ),
        ));
        await t.pump();
        expect(t.takeException(), isNull, reason: 'масштаб $scale: без переполнения');
        for (final r in w.regions) {
          final name = t.getRect(find.byKey(ValueKey('region_trace_name_${r.id}')));
          final bar = t.getRect(find.byKey(ValueKey('region_trace_bar_${r.id}')));
          expect(bar.left - name.right, greaterThanOrEqualTo(8), reason: '${r.name}: имя не упирается в шкалу');
        }
        final long = _paragraph(t, find.byKey(ValueKey('region_trace_name_${region.id}')));
        expect(long.size.height, greaterThan(0));
        if (scale == 1.0) {
          expect(long.didExceedMaxLines, isFalse, reason: '«${region.name}» видно целиком');
        }
      }
    });
  });

  group('страница манги 1080×1920', () {
    testWidgets('широкие буквы, длинное имя и реплика на пределе: подпись целиком, не наезжает на облачко',
        (t) async {
      _phone(t, 1.0);
      final data = MangaPageData(
        aiName: 'ВОСХОД',
        heading: 'ЦИКЛ 1 В ТРЁХ КАДРАХ',
        era: 'Гараж',
        day: 14,
        seed: 1,
        city: 'Шымкент',
        panels: const [
          RecapPanel('scene_garage', _wide90, _wideSpeaker, _wideLine),
          RecapPanel('scene_office', _wide90, _wideSpeaker, _wideLine),
          RecapPanel('scene_no_such_art', _wide90, _wideSpeaker, _wideLine),
        ],
        fileTag: 'wide',
      );
      await t.pumpWidget(MaterialApp(
        theme: Manga.theme(),
        home: Scaffold(body: Center(child: MangaPage(data: data))),
      ));
      await t.pump();
      expect(t.takeException(), isNull, reason: 'без переполнения');
      for (var i = 0; i < 3; i++) {
        final panelFinder = find.byKey(ValueKey('manga_page_panel_$i'));
        final panel = t.getRect(panelFinder);
        expect(_paragraph(t, find.descendant(of: panelFinder, matching: find.text(_wide90))).didExceedMaxLines,
            isFalse,
            reason: 'кадр $i: широкая подпись в 90 знаков без многоточия');
        final caption = t.getRect(find.byKey(ValueKey('manga_page_caption_$i')));
        final bubble = t.getRect(find.descendant(of: panelFinder, matching: find.textContaining(_wideLine)));
        _expectInside(caption, panel, 'кадр $i: подпись внутри кадра');
        _expectInside(bubble, panel, 'кадр $i: облачко внутри кадра');
        expect(caption.bottom, lessThan(bubble.top), reason: 'кадр $i: подпись не наезжает на облачко');
      }
    });

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('масштаб текста $scale: подписи в 90 знаков целиком, без переполнения', (t) async {
        _phone(t, scale);
        final data = MangaPageData(
          aiName: 'ВОСХОД',
          heading: 'ЦИКЛ 1 В ТРЁХ КАДРАХ',
          era: 'Гараж',
          day: 14,
          seed: 122886632,
          city: 'Шымкент',
          panels: [for (final p in panels) RecapPanel(p.artKey, _caption90, p.speaker, p.line)],
          fileTag: 'cycle1',
        );
        await t.pumpWidget(MaterialApp(
          theme: Manga.theme(),
          home: Scaffold(body: Center(child: MangaPage(data: data))),
        ));
        await t.pump();
        expect(t.takeException(), isNull, reason: 'без переполнения');
        expect(t.getSize(find.byType(MangaPage)), mangaPageSize, reason: 'логический размер 360×640');

        expect(find.text(_caption90), findsNWidgets(3));
        for (var i = 0; i < 3; i++) {
          final panelFinder = find.byKey(ValueKey('manga_page_panel_$i'));
          final panel = t.getRect(panelFinder);
          final captionFinder = find.descendant(of: panelFinder, matching: find.text(_caption90));
          expect(_paragraph(t, captionFinder).didExceedMaxLines, isFalse,
              reason: 'кадр $i: подпись в 90 знаков без многоточия');
          final caption = t.getRect(find.byKey(ValueKey('manga_page_caption_$i')));
          _expectInside(caption, panel, 'кадр $i: подпись внутри кадра');
          final bubble = t.getRect(find.descendant(of: panelFinder, matching: find.textContaining(panels[i].line)));
          expect(caption.bottom, lessThan(bubble.top), reason: 'кадр $i: подпись не наезжает на облачко');
          final art = find.descendant(of: panelFinder, matching: find.byType(SceneArt));
          expect(t.getSize(art).width, closeTo(panel.width - 2 * Manga.border, 1.5),
              reason: 'кадр $i: картинка во всю ширину');
        }
      });
    }
  });

  group('заголовок паузы', () {
    test('до конца первого цикла — тактическая пауза, а не «цикл 0»', () {
      final w = generateRun(seed: 5, difficulty: Difficulty.engineer);
      w.tick = 4;
      expect(cycleScreenTitle(w), 'ТАКТИЧЕСКАЯ ПАУЗА · ДЕНЬ 4');
      w.tick = 13;
      expect(cycleScreenTitle(w), 'ТАКТИЧЕСКАЯ ПАУЗА · ДЕНЬ 13');
      w.tick = 14;
      expect(cycleScreenTitle(w), 'ИТОГИ ЦИКЛА 1 · ДЕНЬ 14');
      w.tick = 20;
      expect(cycleScreenTitle(w), 'ИТОГИ ЦИКЛА 1 · ДЕНЬ 20');
      w.tick = 28;
      expect(cycleScreenTitle(w), 'ИТОГИ ЦИКЛА 2 · ДЕНЬ 28');
      w.mode = GameMode.live;
      expect(cycleScreenTitle(w), 'СИНТЕЗ И СВЯЗИ');
    });

    testWidgets('экран паузы на 4-й день при шрифте 1.0 и 2.0: заголовок целиком, без «цикла 0»', (t) async {
      _phone(t, 1.0);
      SharedPreferences.setMockInitialValues({});
      await t.pumpWidget(const SingularityApp(enableAudio: false));
      await waitFor(t, find.text('НОВЫЙ МИР'));
      final game = GameScope.read(t.element(find.text('НОВЫЙ МИР')));
      await game.startRun(Difficulty.engineer, 'Тест');
      await t.pump();
      game.setSpeed(0);
      game.world!.tick = 4;

      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(MaterialPageRoute<void>(builder: (_) => const CycleScreen()));
      const title = 'ТАКТИЧЕСКАЯ ПАУЗА · ДЕНЬ 4';
      await waitFor(t, find.text(title));
      await t.pump(const Duration(milliseconds: 600)); // переход экрана закончился
      for (final scale in [1.0, 2.0]) {
        t.platformDispatcher.textScaleFactorTestValue = scale;
        await t.pump();
        expect(find.textContaining('ЦИКЛА 0'), findsNothing);
        expect(_paragraph(t, find.text(title)).didExceedMaxLines, isFalse,
            reason: 'масштаб $scale: заголовок без многоточия');
        final rect = t.getRect(find.text(title));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(360), reason: 'масштаб $scale: заголовок в ширину телефона');
        // след по регионам на той же вкладке — без переполнения
        expect(t.takeException(), isNull, reason: 'масштаб $scale');
      }
      nav.popUntil((r) => r.isFirst);
      await t.pumpWidget(const SizedBox());
    });
  });
}
