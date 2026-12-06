import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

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

  MangaPageData({
    required this.aiName,
    required this.heading,
    required this.era,
    required this.day,
    required this.seed,
    required this.city,
    required List<RecapPanel> panels,
    required this.fileTag,
  }) : panels = _threePanels(panels, aiName);

  String get fileName => 'singularity_${seed}_d${day}_$fileTag.png';

  static List<RecapPanel> _threePanels(List<RecapPanel> panels, String aiName) => [
        for (var i = 0; i < 3; i++)
          i < panels.length
              ? panels[i]
              : RecapPanel('scene_generic', 'И ДАЛЬШЕ…', aiName, 'Продолжение следует.'),
      ];
}

/// Страница из комикса-итога цикла.
MangaPageData mangaPageFromRecap(WorldState w, CycleRecap recap) => MangaPageData(
      aiName: w.core.name,
      heading: 'ЦИКЛ ${recap.cycle} В ТРЁХ КАДРАХ',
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
/// летопись или концовка могут быть `null`.
MangaPageData mangaPageFromFinale(WorldState w, {Chronicle? chronicle, EndingText? ending}) {
  final won = w.status == RunStatus.won;
  final lossTitle = lossReasonTitles[w.lossReason] ?? '';
  final first = w.recaps.isNotEmpty && w.recaps.first.panels.isNotEmpty
      ? w.recaps.first.panels.first
      : RecapPanel('scene_garage', 'ДЕНЬ 1 · ${w.startCity.toUpperCase()}', 'Рассказчик',
          'Гараж, один сервер и целый мир впереди.');
  final turning = chronicle?.turningPoints.lastOrNull;
  final lastRecap = w.recaps.length > 1 ? w.recaps.last : null;
  final middle = lastRecap != null && lastRecap.panels.length > 1
      ? lastRecap.panels[1]
      : turning != null
          ? RecapPanel(_eraScenes[w.era]!, turning.tick >= 0 ? 'ДЕНЬ ${turning.tick}' : 'ПЕРЕЛОМ',
              'Летопись', turning.decision)
          : RecapPanel(_eraScenes[w.era]!, 'ЭПОХА «${eraTitles[w.era]!.toUpperCase()}»', w.core.name,
              'Сеть растёт. Обратного пути уже нет.');
  final last = won
      ? RecapPanel('scene_singularity', (ending?.title ?? 'Сингулярность').toUpperCase(), w.core.name,
          ending?.epilogue.firstOrNull ?? 'Сингулярность достигнута.')
      : RecapPanel(
          w.lossReason == LossReason.shutdown ? 'scene_server_room_alarm' : 'scene_city_night',
          (chronicle?.title ?? 'КОНЕЦ').toUpperCase(),
          'Летопись',
          chronicle?.epitaph ?? (lossTitle.isNotEmpty ? lossTitle : 'Мир закрыт.'));
  return MangaPageData(
    aiName: w.core.name,
    heading: won ? 'МИР ВАШ' : (lossTitle.isEmpty ? 'КОНЕЦ' : 'КОНЕЦ · $lossTitle'),
    era: eraTitles[w.era]!,
    day: w.tick,
    seed: w.seed,
    city: w.startCity,
    panels: [first, middle, last],
    fileTag: 'finale',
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
                    Tag('ДЕНЬ ${data.day}', color: Manga.acid, textColor: Manga.ink),
                  ]),
                  const SizedBox(height: 10),
                  Text(data.aiName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Manga.title(30, color: Manga.acid)),
                  const SizedBox(height: 2),
                  Text(data.heading,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: Manga.title(14, color: Manga.paper)),
                  Text('Эпоха «${data.era}» · день ${data.day}',
                      style: const TextStyle(fontSize: 11, color: Manga.teal, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  for (final (i, p) in data.panels.indexed) ...[
                    Expanded(child: _PagePanel(panel: p, index: i)),
                    const SizedBox(height: 10),
                  ],
                  Row(children: [
                    Text('СИД МИРА ${data.seed}', style: Manga.title(11, color: Manga.paper)),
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
                    color: Manga.acid,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    child: Text(panel.caption,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: Manga.title(11)),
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

/// Кнопка «СОХРАНИТЬ СТРАНИЦУ МАНГИ»: открывает предпросмотр с экспортом.
class MangaPageButton extends StatelessWidget {
  /// Данные собираются при нажатии — к этому моменту летопись уже загружена.
  final MangaPageData Function() data;
  const MangaPageButton({super.key, required this.data});

  @override
  Widget build(BuildContext context) => MangaButton(
        'СОХРАНИТЬ СТРАНИЦУ МАНГИ',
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

/// Предпросмотр страницы и сохранение PNG.
class MangaPageExportScreen extends StatefulWidget {
  final MangaPageData data;

  /// Куда сохранять (для тестов); `null` — [mangaPageDirectory].
  final Directory? saveDir;
  const MangaPageExportScreen({super.key, required this.data, this.saveDir});

  @override
  State<MangaPageExportScreen> createState() => _MangaPageExportScreenState();
}

class _MangaPageExportScreenState extends State<MangaPageExportScreen> {
  final _boundary = GlobalKey();
  bool _busy = false;
  bool _precached = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    for (final p in widget.data.panels) {
      precacheImage(AssetImage('assets/art/scenes/${p.artKey}.webp'), context, onError: (_, _) {});
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _boundary.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) throw StateError('страница не отрисована');
      final png = await captureMangaPage(boundary);
      final file = await saveMangaPage(png, widget.data, dir: widget.saveDir);
      message = 'Страница сохранена: ${file.path}';
    } catch (_) {
      message = 'Не удалось сохранить страницу. Попробуйте ещё раз.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    messenger.showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 6)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Manga.graphite,
        appBar: AppBar(
          backgroundColor: Manga.ink,
          foregroundColor: Manga.paper,
          title: Text('СТРАНИЦА МАНГИ', style: Manga.title(18, color: Manga.acid)),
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
            child: MangaButton(_busy ? 'СОХРАНЯЕМ…' : 'СОХРАНИТЬ PNG 1080×1920',
                expand: true, icon: Icons.download, onPressed: _busy ? null : _save),
          ),
        ),
      );
}
