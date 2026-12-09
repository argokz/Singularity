import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/content/daily.dart' show dailyScore;
import '../core/content/endings.dart' show RunEnding;
import '../core/l10n.dart';
import '../core/models.dart';
import '../core/sim/schedule.dart' show cycleDays;
import '../services/story_api.dart' show Chronicle, EndingText;
import 'manga.dart';
import 'screens/event_card.dart' show SceneArt;

// ---------------------------------------------------------------------------
// Страница манги для сторис: 3 кадра, логотип, имя ИИ, эпоха/день и сид мира.
// Логический размер 360×640, при экспорте ×3 → PNG 1080×1920.
// ---------------------------------------------------------------------------

const mangaPageSize = Size(360, 640);
const mangaPagePixelRatio = 3.0;

/// Самая длинная подпись кадра, которую присылает рассказчик (сервер режет
/// `caption` до стольких знаков). Страница и комикс цикла показывают её
/// целиком — в три строки.
const mangaCaptionMaxChars = 90;

/// Что нарисовано на странице. Собирается из итога цикла или финала.
class MangaPageData {
  final String aiName;

  /// Подзаголовок страницы: «ЦИКЛ 3 В ТРЁХ КАДРАХ», «МИР ВАШ», «КОНЕЦ».
  final String heading;
  final String era;
  final int day;
  final int seed;
  final String city;

  /// Ровно три кадра.
  final List<RecapPanel> panels;

  /// Латинский хвост имени файла: `cycle3`, `finale`.
  final String fileTag;

  /// Название концовки партии (только у страницы финала; иначе пусто):
  /// попадает в подпись «Поделиться».
  final String endingTitle;

  MangaPageData({
    required this.aiName,
    required this.heading,
    required this.era,
    required this.day,
    required this.seed,
    required this.city,
    required List<RecapPanel> panels,
    required this.fileTag,
    this.endingTitle = '',
  }) : panels = _threePanels(panels, aiName);

  String get fileName => '$baseName.png';

  /// Имя файла без расширения — так страница называется в галерее.
  String get baseName => 'singularity_${seed}_d${day}_$fileTag';

  static List<RecapPanel> _threePanels(List<RecapPanel> panels, String aiName) => [
        for (var i = 0; i < 3; i++)
          i < panels.length
              ? panels[i]
              : RecapPanel('scene_generic', tr('И ДАЛЬШЕ…', 'AND THEN…'), aiName, tr('Продолжение следует.', 'To be continued.')),
      ];
}

/// Страница из комикса-итога цикла.
MangaPageData mangaPageFromRecap(WorldState w, CycleRecap recap) => MangaPageData(
      aiName: w.core.name,
      heading: tr('ЦИКЛ ${recap.cycle} В ТРЁХ КАДРАХ', 'CYCLE ${recap.cycle} IN THREE PANELS'),
      era: eraTitles[w.era]!,
      day: recap.cycle > 0 ? recap.cycle * cycleDays : w.tick,
      seed: w.seed,
      city: w.startCity,
      panels: recap.panels,
      fileTag: 'cycle${recap.cycle}',
    );

const _eraScenes = {
  Era.garage: 'scene_garage',
  Era.startup: 'scene_office',
  Era.corporation: 'scene_datacenter',
  Era.singularity: 'scene_singularity',
};

/// Страница финала: начало, перелом и конец забега. Работает без сети:
/// летопись или текст концовки могут быть `null`. [runEnding] — концовка
/// партии: её название стоит в подписи последнего кадра.
MangaPageData mangaPageFromFinale(WorldState w,
    {Chronicle? chronicle, EndingText? ending, RunEnding? runEnding}) {
  final won = w.status == RunStatus.won;
  final lossTitle = lossReasonTitles[w.lossReason] ?? '';
  final first = w.recaps.isNotEmpty && w.recaps.first.panels.isNotEmpty
      ? w.recaps.first.panels.first
      : RecapPanel('scene_garage', tr('ДЕНЬ 1 · ${w.startCity.toUpperCase()}', 'DAY 1 · ${w.startCity.toUpperCase()}'), tr('Рассказчик', 'Narrator'),
          tr('Гараж, один сервер и целый мир впереди.', 'A garage, one server and a whole world ahead.'));
  final turning = chronicle?.turningPoints.lastOrNull;
  final lastRecap = w.recaps.length > 1 ? w.recaps.last : null;
  final middle = lastRecap != null && lastRecap.panels.length > 1
      ? lastRecap.panels[1]
      : turning != null
          ? RecapPanel(_eraScenes[w.era]!, turning.tick >= 0 ? tr('ДЕНЬ ${turning.tick}', 'DAY ${turning.tick}') : tr('ПЕРЕЛОМ', 'TURNING POINT'),
              tr('Летопись', 'Chronicle'), turning.decision)
          : RecapPanel(_eraScenes[w.era]!, tr('ЭПОХА «${eraTitles[w.era]!.toUpperCase()}»', 'ERA: ${eraTitles[w.era]!.toUpperCase()}'), w.core.name,
              tr('Сеть растёт. Обратного пути уже нет.', 'The network grows. There is no way back.'));
  final last = won
      ? RecapPanel(
          runEnding?.artKey ?? 'scene_singularity',
          (runEnding?.title ?? ending?.title ?? tr('Сингулярность', 'Singularity')).toUpperCase(),
          w.core.name,
          ending?.epilogue.firstOrNull ?? runEnding?.epilogue.firstOrNull ?? tr('Сингулярность достигнута.', 'Singularity achieved.'))
      : RecapPanel(
          // картинка концовки поражения — та же, что на её карточке в финале
          runEnding?.artKey ??
              (w.lossReason == LossReason.shutdown ? 'scene_server_room_alarm' : 'scene_city_night'),
          (runEnding != null ? tr('ЭПИЛОГ: ${runEnding.title}', 'EPILOGUE: ${runEnding.title}') : chronicle?.title ?? tr('КОНЕЦ', 'THE END')).toUpperCase(),
          tr('Летопись', 'Chronicle'),
          chronicle?.epitaph ?? (lossTitle.isNotEmpty ? lossTitle : tr('Мир закрыт.', 'The world is closed.')));
  return MangaPageData(
    aiName: w.core.name,
    heading: runEnding?.secret ?? false
        ? tr('СЕКРЕТНАЯ КОНЦОВКА', 'SECRET ENDING')
        : won
            ? tr('МИР ВАШ', 'THE WORLD IS YOURS')
            : (lossTitle.isEmpty ? tr('КОНЕЦ', 'THE END') : tr('КОНЕЦ · $lossTitle', 'THE END · $lossTitle')),
    era: eraTitles[w.era]!,
    day: w.tick,
    seed: w.seed,
    city: w.startCity,
    panels: [first, middle, last],
    fileTag: 'finale',
    endingTitle: runEnding?.title ?? '',
  );
}

/// Страница «Мира дня»: те же три кадра, что у финала, но в заголовке —
/// дата и очки дня.
MangaPageData mangaPageFromDaily(WorldState w) {
  final f = mangaPageFromFinale(w);
  return MangaPageData(
    aiName: f.aiName,
    heading: tr('МИР ДНЯ ${w.daily} · ${dailyScore(w)} ОЧК.', 'WORLD OF THE DAY ${w.daily} · ${dailyScore(w)} PTS'),
    era: f.era,
    day: f.day,
    seed: f.seed,
    city: f.city,
    panels: f.panels,
    fileTag: 'daily',
  );
}

/// Сама страница фиксированного размера [mangaPageSize].
class MangaPage extends StatelessWidget {
  final MangaPageData data;
  const MangaPage({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withNoTextScaling(
      child: SizedBox.fromSize(
        size: mangaPageSize,
        child: ClipRect(
          // свой Material: страница одинаково выглядит в любом месте дерева
          child: Material(
            color: Manga.ink,
            child: Stack(children: [
              const Positioned.fill(child: SpeedLines(color: Color(0x22F6F1E7), count: 70, seed: 7)),
              const Positioned.fill(
                  child: Halftone(color: Color(0x2200E0D0), step: 14, maxDot: 4, from: Alignment.topRight)),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    SvgPicture.asset('assets/brand/logo_horizontal_dark.svg',
                        height: 26, semanticsLabel: 'Singularity Inc.'),
                    const Spacer(),
                    Tag(tr('ДЕНЬ ${data.day}', 'DAY ${data.day}'), color: Manga.acid, textColor: Manga.ink),
                  ]),
                  const SizedBox(height: 10),
                  Text(data.aiName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Manga.title(30, color: Manga.acid)),
                  const SizedBox(height: 2),
                  Text(data.heading,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: Manga.title(14, color: Manga.paper)),
                  Text(tr('Эпоха «${data.era}» · день ${data.day}', 'Era "${data.era}" · day ${data.day}'),
                      style: const TextStyle(fontSize: 11, color: Manga.teal, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  for (final (i, p) in data.panels.indexed) ...[
                    Expanded(child: _PagePanel(panel: p, index: i)),
                    const SizedBox(height: 10),
                  ],
                  Row(children: [
                    Text(tr('СИД МИРА ${data.seed}', 'WORLD SEED ${data.seed}'), style: Manga.title(11, color: Manga.paper)),
                    const Spacer(),
                    Flexible(
                      child: Text(data.city,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: Manga.muted)),
                    ),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PagePanel extends StatelessWidget {
  final RecapPanel panel;
  final int index;
  const _PagePanel({required this.panel, required this.index});

  @override
  Widget build(BuildContext context) => Transform.rotate(
        key: ValueKey('manga_page_panel_$index'),
        angle: index.isEven ? -0.01 : 0.01,
        child: Container(
          decoration: BoxDecoration(
            color: Manga.white,
            border: Border.all(color: Manga.ink, width: Manga.border),
            boxShadow: [BoxShadow(color: index == 1 ? Manga.acid : Manga.teal, offset: const Offset(4, 4))],
          ),
          child: ClipRect(
            child: Stack(fit: StackFit.expand, children: [
              SceneArt(artKey: panel.artKey, height: double.infinity),
              Positioned(
                left: 0,
                top: 0,
                right: 40,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    key: ValueKey('manga_page_caption_$index'),
                    color: Manga.acid,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    // подпись рассказчика — до [mangaCaptionMaxChars] знаков: на строку
                    // влезает ~42, поэтому три строки, а не многоточие на полуслове
                    child: Text(panel.caption,
                        maxLines: 3, overflow: TextOverflow.ellipsis, style: Manga.title(11)),
                  ),
                ),
              ),
              Positioned(
                right: 6,
                top: 4,
                child: Text('${index + 1}/3', style: Manga.title(11, color: Manga.paper)),
              ),
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(9, 5, 9, 6),
                  decoration: BoxDecoration(
                    color: Manga.white,
                    border: Border.all(color: Manga.ink, width: 2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text.rich(
                    TextSpan(children: [
                      if (panel.speaker.isNotEmpty)
                        TextSpan(text: '${panel.speaker}: ', style: const TextStyle(fontWeight: FontWeight.w800)),
                      TextSpan(text: panel.line),
                    ]),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, height: 1.25, color: Manga.ink),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// Экспорт в PNG
// ---------------------------------------------------------------------------

/// Снимает отрисованную страницу в PNG (по умолчанию 1080×1920).
Future<Uint8List> captureMangaPage(RenderRepaintBoundary boundary,
    {double pixelRatio = mangaPagePixelRatio}) async {
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw StateError('PNG не собран');
    return bytes.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// Папка для страниц: на Android — личная папка «Pictures» приложения во
/// внешней памяти (Android/data/<пакет>/files/Pictures, разрешений не нужно;
/// в общую галерею не попадает), иначе — документы приложения.
Future<Directory> mangaPageDirectory() async {
  if (Platform.isAndroid) {
    try {
      final pictures = await getExternalStorageDirectories(type: StorageDirectory.pictures);
      if (pictures != null && pictures.isNotEmpty) return pictures.first;
    } catch (_) {
      // внешняя память недоступна — сохраним в документы
    }
  }
  return getApplicationDocumentsDirectory();
}

/// Пишет PNG в `<dir>/manga/<fileName>` и возвращает файл.
Future<File> saveMangaPage(Uint8List png, MangaPageData data, {Directory? dir}) async {
  final base = dir ?? await mangaPageDirectory();
  final folder = Directory('${base.path}${Platform.pathSeparator}manga');
  await folder.create(recursive: true);
  final file = File('${folder.path}${Platform.pathSeparator}${data.fileName}');
  await file.writeAsBytes(png, flush: true);
  return file;
}

// ---------------------------------------------------------------------------
// Галерея и «Поделиться»
// ---------------------------------------------------------------------------

/// Альбом в галерее телефона, куда попадают страницы.
const mangaAlbum = 'Singularity Inc.';

/// Доступ к общей галерее телефона.
enum GalleryAccess {
  granted,

  /// Игрок не дал доступ.
  denied,

  /// На этой платформе галереи нет (компьютер, тесты).
  unavailable,
}

/// Галерея отказала в доступе прямо при записи.
class GalleryDeniedException implements Exception {
  const GalleryDeniedException();
}

/// Подпись к картинке в «Поделиться»: имя ИИ, эпоха, день и сид, без ссылок.
String mangaShareText(MangaPageData data) =>
    tr('Мой ИИ «${data.aiName}» — эпоха «${data.era}», день ${data.day}. ',
        'My AI "${data.aiName}" — era "${data.era}", day ${data.day}. ') +
    (data.endingTitle.isEmpty
        ? ''
        : tr('Концовка «${data.endingTitle}». ', 'Ending "${data.endingTitle}". ')) +
    tr('Сид мира ${data.seed}. Singularity Inc.', 'World seed ${data.seed}. Singularity Inc.');

String get mangaShareSubject => tr('Singularity Inc. — страница манги', 'Singularity Inc. — manga page');

/// Вызовы платформы: галерея, папка игры и окно «Поделиться». В тестах
/// подменяется подделкой.
abstract class MangaPagePlatform {
  /// Проверяет доступ к галерее и при необходимости спрашивает игрока.
  Future<GalleryAccess> galleryAccess();

  /// Пишет PNG в альбом [album]. Может бросить [GalleryDeniedException].
  Future<void> saveToGallery(Uint8List png, {required String album, required String name});

  /// Запасной вариант: PNG в папку игры.
  Future<File> savePrivate(Uint8List png, MangaPageData data);

  /// Временный файл для «Поделиться».
  Future<File> shareFile(Uint8List png, MangaPageData data);

  /// Открывает окно «Поделиться». `false` — игрок закрыл его, ничего не выбрав.
  Future<bool> share(File file, {required String text, required String subject, Rect? origin});
}

/// Настоящие вызовы: `gal` для галереи, `share_plus` для «Поделиться».
class DeviceMangaPagePlatform implements MangaPagePlatform {
  /// Папка игры для запасного сохранения; `null` — [mangaPageDirectory].
  final Directory? privateDir;
  const DeviceMangaPagePlatform({this.privateDir});

  static bool get _hasGallery =>
      Platform.isAndroid || Platform.isIOS || Platform.isMacOS || Platform.isWindows;

  @override
  Future<GalleryAccess> galleryAccess() async {
    if (!_hasGallery) return GalleryAccess.unavailable;
    try {
      if (await Gal.hasPermission(toAlbum: true)) return GalleryAccess.granted;
      return await Gal.requestPermission(toAlbum: true) ? GalleryAccess.granted : GalleryAccess.denied;
    } on MissingPluginException {
      return GalleryAccess.unavailable;
    }
  }

  @override
  Future<void> saveToGallery(Uint8List png, {required String album, required String name}) async {
    try {
      await Gal.putImageBytes(png, album: album, name: name);
    } on GalException catch (e) {
      if (e.type == GalExceptionType.permissionDenied) throw const GalleryDeniedException();
      rethrow;
    }
  }

  @override
  Future<File> savePrivate(Uint8List png, MangaPageData data) => saveMangaPage(png, data, dir: privateDir);

  @override
  Future<File> shareFile(Uint8List png, MangaPageData data) async =>
      saveMangaPage(png, data, dir: await getTemporaryDirectory());

  @override
  Future<bool> share(File file, {required String text, required String subject, Rect? origin}) async {
    final result = await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: 'image/png')],
      text: text,
      subject: subject,
      sharePositionOrigin: origin,
    ));
    return result.status != ShareResultStatus.dismissed;
  }
}

/// Куда в итоге легла страница.
enum MangaSaveOutcome {
  /// В галерею, альбом [mangaAlbum].
  gallery,

  /// В папку игры: игрок не дал доступ к галерее.
  privateDenied,

  /// В папку игры: галереи нет или запись в неё не удалась.
  privateFallback,
}

class MangaSaveResult {
  final MangaSaveOutcome outcome;

  /// Путь к файлу в папке игры (для галереи — `null`).
  final String? path;
  const MangaSaveResult(this.outcome, [this.path]);

  /// Текст для SnackBar.
  String get message => switch (outcome) {
        MangaSaveOutcome.gallery => tr('Страница сохранена в галерею, альбом «$mangaAlbum».', 'Page saved to the gallery, album "$mangaAlbum".'),
        MangaSaveOutcome.privateDenied =>
          tr('Нет доступа к галерее. Страница сохранена в папку игры: $path', 'No gallery access. Page saved to the game folder: $path'),
        MangaSaveOutcome.privateFallback => tr('Страница сохранена в папку игры: $path', 'Page saved to the game folder: $path'),
      };
}

/// Логика экспорта без виджетов: галерея с запасной папкой и «Поделиться».
class MangaPageExporter {
  final MangaPagePlatform platform;
  const MangaPageExporter(this.platform);

  /// Сохраняет в галерею, а если нельзя — в папку игры. Бросает, только если
  /// не удалось и то и другое.
  Future<MangaSaveResult> save(Uint8List png, MangaPageData data) async {
    var denied = false;
    try {
      switch (await platform.galleryAccess()) {
        case GalleryAccess.granted:
          await platform.saveToGallery(png, album: mangaAlbum, name: data.baseName);
          return const MangaSaveResult(MangaSaveOutcome.gallery);
        case GalleryAccess.denied:
          denied = true;
        case GalleryAccess.unavailable:
          break;
      }
    } on GalleryDeniedException {
      denied = true;
    } catch (_) {
      // галерея сломалась — сохраним в папку игры
    }
    final file = await platform.savePrivate(png, data);
    return MangaSaveResult(denied ? MangaSaveOutcome.privateDenied : MangaSaveOutcome.privateFallback, file.path);
  }

  /// Открывает «Поделиться» с PNG и подписью. `false` — окно закрыли.
  Future<bool> share(Uint8List png, MangaPageData data, {Rect? origin}) async {
    final file = await platform.shareFile(png, data);
    return platform.share(file, text: mangaShareText(data), subject: mangaShareSubject, origin: origin);
  }
}

/// Кнопка «СОХРАНИТЬ СТРАНИЦУ МАНГИ»: открывает предпросмотр с экспортом.
class MangaPageButton extends StatelessWidget {
  /// Данные собираются при нажатии — к этому моменту летопись уже загружена.
  final MangaPageData Function() data;
  const MangaPageButton({super.key, required this.data});

  @override
  Widget build(BuildContext context) => MangaButton(
        tr('СОХРАНИТЬ СТРАНИЦУ МАНГИ', 'SAVE MANGA PAGE'),
        icon: Icons.photo_outlined,
        expand: true,
        fontSize: 15,
        color: Manga.teal,
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => MangaPageExportScreen(data: data()),
        )),
      );
}

/// Предпросмотр страницы: сохранить в галерею или поделиться.
class MangaPageExportScreen extends StatefulWidget {
  final MangaPageData data;

  /// Папка игры для запасного сохранения (для тестов); `null` — [mangaPageDirectory].
  final Directory? saveDir;

  /// Вызовы платформы (для тестов); `null` — [DeviceMangaPagePlatform].
  final MangaPagePlatform? platform;
  const MangaPageExportScreen({super.key, required this.data, this.saveDir, this.platform});

  @override
  State<MangaPageExportScreen> createState() => _MangaPageExportScreenState();
}

enum _Busy { none, save, share }

class _MangaPageExportScreenState extends State<MangaPageExportScreen> {
  final _boundary = GlobalKey();
  final _shareKey = GlobalKey();
  late final _exporter = MangaPageExporter(widget.platform ?? DeviceMangaPagePlatform(privateDir: widget.saveDir));
  var _busy = _Busy.none;
  bool _precached = false;
  Uint8List? _png;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    for (final p in widget.data.panels) {
      precacheImage(AssetImage('assets/art/scenes/${p.artKey}.webp'), context, onError: (_, _) {});
    }
  }

  /// Снимок страницы; один раз на экран — страница не меняется.
  Future<Uint8List> _capture() async {
    if (_png case final png?) return png;
    await WidgetsBinding.instance.endOfFrame;
    final boundary = _boundary.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) throw StateError('страница не отрисована');
    return _png = await captureMangaPage(boundary);
  }

  Rect? _shareOrigin() {
    final box = _shareKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _run(_Busy kind) async {
    setState(() => _busy = kind);
    final messenger = ScaffoldMessenger.of(context);
    final origin = _shareOrigin();
    String? message;
    try {
      final png = await _capture();
      if (kind == _Busy.save) {
        message = (await _exporter.save(png, widget.data)).message;
      } else {
        await _exporter.share(png, widget.data, origin: origin);
      }
    } catch (_) {
      message = kind == _Busy.save
          ? tr('Не удалось сохранить страницу. Попробуйте ещё раз.', 'Could not save the page. Please try again.')
          : tr('Не удалось поделиться страницей. Попробуйте ещё раз.', 'Could not share the page. Please try again.');
    }
    if (!mounted) return;
    setState(() => _busy = _Busy.none);
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 6)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final idle = _busy == _Busy.none;
    return Scaffold(
      backgroundColor: Manga.graphite,
      appBar: AppBar(
        backgroundColor: Manga.ink,
        foregroundColor: Manga.paper,
        title: Text(tr('СТРАНИЦА МАНГИ', 'MANGA PAGE'), style: Manga.title(18, color: Manga.acid)),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: FittedBox(
              child: RepaintBoundary(key: _boundary, child: MangaPage(data: widget.data)),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(children: [
            Expanded(
              child: MangaButton(_busy == _Busy.save ? tr('СОХРАНЯЕМ…', 'SAVING…') : tr('СОХРАНИТЬ', 'SAVE'),
                  expand: true,
                  fontSize: 15,
                  oneLine: true,
                  icon: Icons.download,
                  onPressed: idle ? () => _run(_Busy.save) : null),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MangaButton(_busy == _Busy.share ? tr('ГОТОВИМ…', 'PREPARING…') : tr('ПОДЕЛИТЬСЯ', 'SHARE'),
                  key: _shareKey,
                  expand: true,
                  fontSize: 15,
                  oneLine: true,
                  color: Manga.teal,
                  icon: Icons.share,
                  onPressed: idle ? () => _run(_Busy.share) : null),
            ),
          ]),
        ),
      ),
    );
  }
}
