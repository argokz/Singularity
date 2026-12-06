import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/services/story_api.dart';
import 'package:voskhod/ui/manga_page.dart';
import 'package:voskhod/ui/screens/cycle_screen.dart';

import 'app_smoke_test.dart' show waitFor;

const _panels = [
  RecapPanel('scene_garage', 'ГАРАЖ', 'Ядро', 'Я проснулось среди проводов.'),
  RecapPanel('scene_office', 'ОФИС', 'Рассказчик', 'Первый контракт подписан.'),
  RecapPanel('scene_datacenter', 'ДАТАЦЕНТР', 'Ядро', 'Мне стало тесно.'),
];

(int, int) _pngSize(Uint8List png) {
  final d = ByteData.sublistView(png);
  return (d.getUint32(16), d.getUint32(20));
}

void main() {
  final w = generateRun(seed: 4242, difficulty: Difficulty.engineer, coreName: 'ЗАРЯ');

  test('страница из итога цикла: метаданные и ровно три кадра', () {
    final data = mangaPageFromRecap(w, const CycleRecap(2, _panels));
    expect(data.aiName, 'ЗАРЯ');
    expect(data.heading, 'ЦИКЛ 2 В ТРЁХ КАДРАХ');
    expect(data.day, 28);
    expect(data.seed, 4242);
    expect(data.panels, hasLength(3));
    expect(data.fileName, 'singularity_4242_d28_cycle2.png');

    final short = mangaPageFromRecap(w, CycleRecap(1, _panels.sublist(0, 2)));
    expect(short.panels, hasLength(3), reason: 'недостающий кадр дорисовывается');
  });

  test('страница финала собирается и без сети (без летописи)', () {
    final lost = generateRun(seed: 7, difficulty: Difficulty.engineer)
      ..status = RunStatus.lost
      ..lossReason = LossReason.shutdown;
    final page = mangaPageFromFinale(lost);
    expect(page.panels, hasLength(3));
    expect(page.heading, startsWith('КОНЕЦ'));
    expect(page.panels.last.artKey, 'scene_server_room_alarm');

    final chronicled = mangaPageFromFinale(lost,
        chronicle: const Chronicle('Летопись', 'Тихо погасло', 'итог', [(tick: 12, decision: 'Рискнули', whyFatal: '')], 'урок'));
    expect(chronicled.panels[1].line, 'Рискнули');
    expect(chronicled.panels.last.line, 'Тихо погасло');

    final won = generateRun(seed: 8, difficulty: Difficulty.engineer)..status = RunStatus.won;
    final victory = mangaPageFromFinale(won, ending: const EndingText('Технократ', 'текст', ['Поезда вовремя.']));
    expect(victory.heading, 'МИР ВАШ');
    expect(victory.panels.last.caption, 'ТЕХНОКРАТ');
    expect(victory.panels.last.line, 'Поезда вовремя.');
  });

  testWidgets('страница рисует три кадра, логотип, имя ИИ, эпоху/день и сид', (t) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final data = mangaPageFromRecap(w, const CycleRecap(2, _panels));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: MangaPage(data: data)))));
    await t.pump();

    for (var i = 0; i < 3; i++) {
      expect(find.byKey(ValueKey('manga_page_panel_$i')), findsOneWidget);
    }
    expect(find.text('ГАРАЖ'), findsOneWidget);
    expect(find.text('ДАТАЦЕНТР'), findsOneWidget);
    expect(find.text('ЗАРЯ'), findsOneWidget);
    expect(find.text('ЦИКЛ 2 В ТРЁХ КАДРАХ'), findsOneWidget);
    expect(find.text('Эпоха «${eraTitles[w.era]}» · день 28'), findsOneWidget);
    expect(find.text('СИД МИРА 4242'), findsOneWidget);
    expect(find.bySemanticsLabel('Singularity Inc.'), findsOneWidget);
    expect(t.getSize(find.byType(MangaPage)), mangaPageSize);
    expect(t.takeException(), isNull);
  });

  test('финал без причины проигрыша: заголовок без висящего разделителя', () {
    final lost = generateRun(seed: 9, difficulty: Difficulty.engineer)..status = RunStatus.lost;
    final page = mangaPageFromFinale(lost);
    expect(page.heading, 'КОНЕЦ');
    expect(page.panels.last.line, isNotEmpty);
  });

  testWidgets('длинные тексты и телефон 360 dp: без переполнения', (t) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final long = 'Очень длинная реплика, которая никак не помещается в одно облачко ' * 4;
    final data = MangaPageData(
      aiName: 'СВЕРХДЛИННОЕ ИМЯ ИСКУССТВЕННОГО ИНТЕЛЛЕКТА',
      heading: 'КОНЕЦ · Не успели выполнить цель эпохи и ещё немного текста',
      era: 'Сингулярность',
      day: 999,
      seed: 9223372036854775807,
      city: 'Очень-очень длинное название стартового города',
      panels: [
        RecapPanel('scene_unknown', 'ПОДПИСЬ, КОТОРАЯ ДЛИННЕЕ ЛЮБОГО КАДРА НА СТРАНИЦЕ', 'Рассказчик', long),
        RecapPanel('scene_garage', 'ДЕНЬ 1', '', long),
      ],
      fileTag: 'finale',
    );
    // предпросмотр на узком телефоне: страница ужимается, кнопка видна
    await t.pumpWidget(MaterialApp(home: MangaPageExportScreen(data: data)));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('СОХРАНИТЬ PNG 1080×1920'), findsOneWidget);
    expect(find.byKey(const ValueKey('manga_page_panel_2')), findsOneWidget);
  });

  testWidgets('экспорт даёт PNG 1080×1920 и пишет файл', (t) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    final data = mangaPageFromRecap(w, const CycleRecap(2, _panels));
    await t.pumpWidget(MaterialApp(
      home: Center(child: RepaintBoundary(key: key, child: MangaPage(data: data))),
    ));
    await t.pump();
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;

    final png = (await t.runAsync(() => captureMangaPage(boundary)))!;
    expect(png, isNotEmpty);
    expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47], reason: 'сигнатура PNG');
    expect(_pngSize(png), (1080, 1920));

    final dir = Directory.systemTemp.createTempSync('manga_page_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = (await t.runAsync(() => saveMangaPage(png, data, dir: dir)))!;
    expect(file.path, endsWith('singularity_4242_d28_cycle2.png'));
    expect(file.lengthSync(), png.length);
  });

  testWidgets('кнопка экспорта сохраняет PNG и сообщает путь', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('manga_page_ui');
    addTearDown(() => dir.deleteSync(recursive: true));
    final data = mangaPageFromRecap(w, const CycleRecap(3, _panels));
    await t.pumpWidget(MaterialApp(home: MangaPageExportScreen(data: data, saveDir: dir)));
    await t.pump();

    await t.tap(find.text('СОХРАНИТЬ PNG 1080×1920'));
    await waitFor(t, find.textContaining('Страница сохранена'));
    final saved = File('${dir.path}/manga/${data.fileName}');
    expect(saved.existsSync(), isTrue);
    expect(saved.lengthSync(), greaterThan(1000));
  });

  testWidgets('итоги цикла и финал показывают «СОХРАНИТЬ СТРАНИЦУ МАНГИ»', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('НОВЫЙ МИР'));
    final game = GameScope.read(t.element(find.text('НОВЫЙ МИР')));
    await game.startRun(Difficulty.engineer, 'Тест');
    await t.pump();
    final world = game.world!;
    world.recaps.add(CycleRecap(world.tick ~/ 14, _panels));

    // итоги цикла: кнопка под комиксом, открывает предпросмотр
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(builder: (_) => const CycleScreen()));
    await waitFor(t, find.text('СОХРАНИТЬ СТРАНИЦУ МАНГИ'));
    await t.ensureVisible(find.text('СОХРАНИТЬ СТРАНИЦУ МАНГИ'));
    await t.pump();
    await t.tap(find.text('СОХРАНИТЬ СТРАНИЦУ МАНГИ'));
    await waitFor(t, find.text('СТРАНИЦА МАНГИ'));
    expect(find.byType(MangaPage), findsOneWidget);
    expect(find.descendant(of: find.byType(MangaPage), matching: find.text('Тест')), findsOneWidget);
    nav.popUntil((r) => r.isFirst);
    await t.pump(const Duration(milliseconds: 400));

    // финал: летопись из локального запасного варианта
    world.status = RunStatus.lost;
    world.lossReason = LossReason.bankrupt;
    await t.runAsync(() => game.sync(refreshStory: false));
    await waitFor(t, find.text('СОХРАНИТЬ СТРАНИЦУ МАНГИ'), tries: 200);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
