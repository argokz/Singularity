import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/daily.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/manga_page.dart';

import 'app_smoke_test.dart' show waitFor;

const _panels = [
  RecapPanel('scene_garage', 'ГАРАЖ', 'Ядро', 'Я проснулось среди проводов.'),
  RecapPanel('scene_office', 'ОФИС', 'Рассказчик', 'Первый контракт подписан.'),
  RecapPanel('scene_datacenter', 'ДАТАЦЕНТР', 'Ядро', 'Мне стало тесно.'),
];

/// Подделка платформы: галерея, папка игры и «Поделиться» без плагинов.
class FakeMangaPlatform implements MangaPagePlatform {
  GalleryAccess access;

  /// Что бросит запись в галерею (если задано).
  Object? galleryError;
  bool privateFails = false;
  bool shareDismissed = false;
  final Directory dir;

  final gallery = <({String album, String name, int bytes})>[];
  final privateSaves = <String>[];
  final shares = <({String path, String text, String subject})>[];
  int accessChecks = 0;

  FakeMangaPlatform(this.dir, {this.access = GalleryAccess.granted});

  @override
  Future<GalleryAccess> galleryAccess() async {
    accessChecks++;
    return access;
  }

  @override
  Future<void> saveToGallery(Uint8List png, {required String album, required String name}) async {
    if (galleryError case final e?) throw e;
    gallery.add((album: album, name: name, bytes: png.length));
  }

  @override
  Future<File> savePrivate(Uint8List png, MangaPageData data) async {
    if (privateFails) throw const FileSystemException('нет места');
    final file = await saveMangaPage(png, data, dir: dir);
    privateSaves.add(file.path);
    return file;
  }

  @override
  Future<File> shareFile(Uint8List png, MangaPageData data) =>
      saveMangaPage(png, data, dir: Directory('${dir.path}/share'));

  @override
  Future<bool> share(File file, {required String text, required String subject, Rect? origin}) async {
    shares.add((path: file.path, text: text, subject: subject));
    return !shareDismissed;
  }
}

void main() {
  final w = generateRun(seed: 4242, difficulty: Difficulty.engineer, coreName: 'ЗАРЯ');
  final data = mangaPageFromRecap(w, const CycleRecap(2, _panels));
  final png = Uint8List.fromList(List.filled(64, 7));
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('manga_share'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('сохранение', () {
    test('есть доступ — страница уходит в альбом галереи', () async {
      final fake = FakeMangaPlatform(dir);
      final r = await MangaPageExporter(fake).save(png, data);
      expect(r.outcome, MangaSaveOutcome.gallery);
      expect(fake.gallery.single.album, 'Singularity Inc.');
      expect(fake.gallery.single.name, 'singularity_4242_d28_cycle2');
      expect(fake.gallery.single.bytes, png.length);
      expect(fake.privateSaves, isEmpty);
      expect(r.message, contains('галерею'));
      expect(r.message, contains('«Singularity Inc.»'));
    });

    test('доступ не дали — запасная папка игры и честное сообщение', () async {
      final fake = FakeMangaPlatform(dir, access: GalleryAccess.denied);
      final r = await MangaPageExporter(fake).save(png, data);
      expect(r.outcome, MangaSaveOutcome.privateDenied);
      expect(fake.gallery, isEmpty);
      expect(File(r.path!).readAsBytesSync(), png);
      expect(r.message, startsWith('Нет доступа к галерее.'));
      expect(r.message, contains('папку игры'));
      expect(r.message, contains(r.path));
    });

    test('отказ прямо при записи в галерею — тоже запасная папка', () async {
      final fake = FakeMangaPlatform(dir)..galleryError = const GalleryDeniedException();
      final r = await MangaPageExporter(fake).save(png, data);
      expect(r.outcome, MangaSaveOutcome.privateDenied);
      expect(fake.privateSaves, hasLength(1));
    });

    test('галереи нет или она сломалась — папка игры без упрёков', () async {
      final none = FakeMangaPlatform(dir, access: GalleryAccess.unavailable);
      final r1 = await MangaPageExporter(none).save(png, data);
      expect(r1.outcome, MangaSaveOutcome.privateFallback);
      expect(r1.message, startsWith('Страница сохранена в папку игры'));

      final broken = FakeMangaPlatform(dir)..galleryError = StateError('нет места');
      final r2 = await MangaPageExporter(broken).save(png, data);
      expect(r2.outcome, MangaSaveOutcome.privateFallback);
      expect(File(r2.path!).existsSync(), isTrue);
    });

    test('если не вышло ни туда, ни туда — ошибка наружу', () async {
      final fake = FakeMangaPlatform(dir, access: GalleryAccess.denied)..privateFails = true;
      expect(MangaPageExporter(fake).save(png, data), throwsA(isA<FileSystemException>()));
    });
  });

  group('поделиться', () {
    test('подпись: имя ИИ, эпоха, день и сид — без ссылок', () {
      final text = mangaShareText(data);
      expect(text, contains('«ЗАРЯ»'));
      expect(text, contains('эпоха «${eraTitles[w.era]}»'));
      expect(text, contains('день 28'));
      expect(text, contains('4242'));
      expect(text, isNot(contains('http')));
      expect(text, isNot(contains('www')));
    });

    test('PNG пишется во временный файл и уходит в окно «Поделиться»', () async {
      final fake = FakeMangaPlatform(dir);
      expect(await MangaPageExporter(fake).share(png, data), isTrue);
      final s = fake.shares.single;
      expect(s.path, endsWith('singularity_4242_d28_cycle2.png'));
      expect(File(s.path).readAsBytesSync(), png);
      expect(s.text, mangaShareText(data));
      expect(s.subject, mangaShareSubject);
      expect(fake.accessChecks, 0, reason: 'для «Поделиться» галерея не нужна');

      fake.shareDismissed = true;
      expect(await MangaPageExporter(fake).share(png, data), isFalse);
    });
  });

  group('экран', () {
    Future<FakeMangaPlatform> open(WidgetTester t, {GalleryAccess access = GalleryAccess.granted}) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final fake = FakeMangaPlatform(dir, access: access);
      await t.pumpWidget(MaterialApp(home: MangaPageExportScreen(data: data, platform: fake)));
      await t.pump();
      return fake;
    }

    testWidgets('рядом две кнопки: «СОХРАНИТЬ» и «ПОДЕЛИТЬСЯ»', (t) async {
      await open(t);
      expect(find.text('СОХРАНИТЬ'), findsOneWidget);
      expect(find.text('ПОДЕЛИТЬСЯ'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('на телефоне 360 dp надписи кнопок не рвутся на две строки', (t) async {
      await open(t);
      for (final label in ['СОХРАНИТЬ', 'ПОДЕЛИТЬСЯ']) {
        final p = t.renderObject<RenderParagraph>(find.text(label));
        final lineHeight = p.text.style!.fontSize! * p.text.style!.height!;
        expect(p.size.height, lessThan(lineHeight * 1.5), reason: '«$label» в одну строку');
        final box = t.getRect(find.text(label));
        expect(box.right, lessThanOrEqualTo(360), reason: '«$label» не вылезает за экран');
      }
      expect(t.takeException(), isNull);
    });

    testWidgets('сохранение в галерею: сообщение про альбом', (t) async {
      final fake = await open(t);
      await t.tap(find.text('СОХРАНИТЬ'));
      await waitFor(t, find.textContaining('альбом «Singularity Inc.»'));
      expect(fake.gallery, hasLength(1));
      expect(fake.gallery.single.bytes, greaterThan(1000), reason: 'настоящий PNG страницы');
    });

    testWidgets('нет доступа к галерее: файл в папке игры, SnackBar так и говорит', (t) async {
      final fake = await open(t, access: GalleryAccess.denied);
      await t.tap(find.text('СОХРАНИТЬ'));
      await waitFor(t, find.textContaining('Нет доступа к галерее'));
      expect(find.textContaining('папку игры'), findsOneWidget);
      expect(File(fake.privateSaves.single).existsSync(), isTrue);
    });

    testWidgets('«ПОДЕЛИТЬСЯ» отдаёт PNG и подпись, без SnackBar', (t) async {
      final fake = await open(t);
      await t.tap(find.text('ПОДЕЛИТЬСЯ'));
      for (var i = 0; i < 40 && fake.shares.isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(fake.shares.single.text, mangaShareText(data));
      expect(File(fake.shares.single.path).lengthSync(), greaterThan(1000));
      await t.pump();
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('ПОДЕЛИТЬСЯ'), findsOneWidget, reason: 'кнопка снова активна');
    });
  });

  test('страница «Мира дня»: дата и очки в заголовке', () {
    final daily = generateRun(seed: 11, difficulty: Difficulty.engineer, daily: '2026-12-06', coreName: 'ДЕНЬ')
      ..status = RunStatus.lost
      ..lossReason = LossReason.bankrupt;
    final page = mangaPageFromDaily(daily);
    expect(page.heading, 'МИР ДНЯ 2026-12-06 · ${dailyScore(daily)} ОЧК.');
    expect(page.fileName, endsWith('_daily.png'));
    expect(page.panels, hasLength(3));
  });

  testWidgets('финал «Мира дня» показывает «СОХРАНИТЬ СТРАНИЦУ МАНГИ»', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('НОВЫЙ МИР'));
    final game = GameScope.read(t.element(find.text('НОВЫЙ МИР')));
    await game.startRun(Difficulty.engineer, 'Тест');
    await t.pump();
    game.world = generateRun(seed: 11, difficulty: Difficulty.engineer, daily: '2026-12-06', coreName: 'ДЕНЬ')
      ..status = RunStatus.lost
      ..lossReason = LossReason.bankrupt;
    await t.runAsync(() => game.sync(refreshStory: false));
    await waitFor(t, find.text('МИР ДНЯ ЗАКРЫТ'), tries: 200);
    await t.pump(const Duration(seconds: 1)); // смена экрана доиграла
    expect(find.text('СОХРАНИТЬ СТРАНИЦУ МАНГИ'), findsOneWidget);
    expect(find.text('К ТАБЛИЦЕ ДНЯ'), findsOneWidget);
    expect(t.takeException(), isNull);

    await t.tap(find.text('СОХРАНИТЬ СТРАНИЦУ МАНГИ'));
    await waitFor(t, find.text('СТРАНИЦА МАНГИ'));
    expect(find.textContaining('МИР ДНЯ 2026-12-06'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
