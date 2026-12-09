import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../core/l10n.dart';
import '../../core/models.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';

/// Campaign cards can have a local MP4. Older builds and scenes without a clip
/// keep their illustrated card.
class CutsceneLink extends StatelessWidget {
  final String? sceneId;
  final String title;
  final ReplayClip? replay;
  final bool onPaper;
  final bool iconOnly;

  /// Короткая ссылка «▶ Кат-сцена» для шапки карточки: не отнимает строку
  /// у вариантов выбора.
  final bool compact;

  const CutsceneLink({
    super.key,
    required this.sceneId,
    required this.title,
    this.compact = false,
  }) : replay = null,
       onPaper = false,
       iconOnly = false;

  const CutsceneLink.replay(
    ReplayClip this.replay, {
    super.key,
    required this.title,
    this.onPaper = false,
    this.iconOnly = false,
  }) : sceneId = null,
       compact = false;

  static final _manifest = AssetManifest.loadFromAssetBundle(rootBundle);
  static const _campaignScenes = {
    'campaign_episode_garage': 'garage',
    'campaign_episode_startup': 'startup',
    'campaign_episode_corporation': 'corporation',
    'campaign_episode_singularity': 'singularity',
    // финалы партии
    'finale_won': 'victory',
    'finale_shutdown': 'shutdown',
    // секретная концовка: в гараже просыпается второй сервер
    'finale_secret': 'garage',
  };

  @override
  Widget build(BuildContext context) {
    final (name, label, theme) = switch (replay) {
      ReplayClip.regionCapture => (
        'region_capture',
        tr('Смотреть захват', 'Watch the takeover'),
        MusicTheme.action,
      ),
      ReplayClip.rackBurnout => (
        'rack_burnout',
        tr('Смотреть вспышку', 'Watch the flare'),
        MusicTheme.pressure,
      ),
      null => (_campaignScenes[sceneId], tr('Смотреть кат-сцену', 'Watch the cutscene'), null),
    };
    if (name == null) return const SizedBox.shrink();
    final asset = 'assets/cutscenes/$name.mp4';
    final icon = Icon(
      Icons.play_circle_outline,
      color: onPaper ? Manga.ink : Manga.teal,
    );

    Future<void> open() async {
      final game = GameScope.read(context);
      final resume = replay == null ? null : game.pauseForReplay();
      final restore = theme == null ? null : game.audio.useTheme(theme);
      try {
        final autoplay =
            replay != null &&
            !game.profile.lightAnimations &&
            !MediaQuery.disableAnimationsOf(context);
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) =>
                CutsceneScreen(asset: asset, title: title, autoplay: autoplay),
          ),
        );
      } finally {
        restore?.call();
        resume?.call();
      }
    }

    return FutureBuilder<AssetManifest>(
      future: _manifest,
      builder: (context, snapshot) {
        if (snapshot.data?.getAssetVariants(asset) == null) {
          return const SizedBox.shrink();
        }
        if (iconOnly) {
          return IconButton(tooltip: label, onPressed: open, icon: icon);
        }
        if (compact) {
          return Tooltip(
            message: label,
            child: TextButton.icon(
              key: const Key('cutscene-link'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 36),
              ),
              icon: icon,
              label: Text(
                tr('Кат-сцена', 'Cutscene'),
                style: TextStyle(
                  color: onPaper ? Manga.ink : Manga.paper,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: open,
            ),
          );
        }
        return TextButton.icon(
          icon: icon,
          label: Text(
            label,
            style: TextStyle(color: onPaper ? Manga.ink : Manga.paper),
          ),
          onPressed: open,
        );
      },
    );
  }
}

class CutsceneScreen extends StatefulWidget {
  final String asset;
  final String title;
  final bool autoplay;

  const CutsceneScreen({
    super.key,
    required this.asset,
    required this.title,
    this.autoplay = false,
  });

  @override
  State<CutsceneScreen> createState() => _CutsceneScreenState();
}

class _CutsceneScreenState extends State<CutsceneScreen> {
  late final _player = VideoPlayerController.asset(widget.asset);
  late final Future<void> _ready = _prepare();

  Future<void> _prepare() async {
    await _player.initialize();
    if (!mounted) return;
    await _player.setVolume(0);
    if (mounted && widget.autoplay) {
      try {
        await _player.play();
      } on PlatformException {
        // The play button remains available if autoplay is blocked.
      }
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Manga.ink,
    appBar: AppBar(
      // полоса заголовка фиксированной высоты: длинное имя сцены в две строки
      title: DenseText(
        child: Text(
          widget.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Manga.title(18, color: Manga.paper),
        ),
      ),
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: FutureBuilder<void>(
              future: _ready,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text(
                    tr('Видео недоступно на этом устройстве. Вернитесь к карточке события.', 'Video is unavailable on this device. Go back to the event card.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Manga.paper),
                  );
                }
                if (snapshot.connectionState != ConnectionState.done) {
                  return const CircularProgressIndicator(color: Manga.acid);
                }
                return ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: _player,
                  builder: (context, value, _) => Column(
                    children: [
                      AspectRatio(
                        aspectRatio: value.aspectRatio,
                        child: VideoPlayer(_player),
                      ),
                      VideoProgressIndicator(_player, allowScrubbing: true),
                      const SizedBox(height: 12),
                      MangaButton(
                        value.isPlaying
                            ? tr('ПАУЗА', 'PAUSE')
                            : value.isCompleted
                            ? tr('ПОВТОРИТЬ', 'REPLAY')
                            : tr('ВОСПРОИЗВЕСТИ', 'PLAY'),
                        icon: value.isPlaying ? Icons.pause : Icons.play_arrow,
                        expand: true,
                        onPressed: () async {
                          if (value.isPlaying) {
                            await _player.pause();
                          } else {
                            if (value.isCompleted) {
                              await _player.seekTo(Duration.zero);
                            }
                            if (mounted) await _player.play();
                          }
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}
