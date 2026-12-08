import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/models.dart';
import 'core/l10n.dart';
import 'game/game_controller.dart';
import 'ui/manga.dart';
import 'ui/screens/finale_screen.dart';
import 'ui/screens/daily_screen.dart';
import 'ui/screens/hub_screen.dart';
import 'ui/screens/menu_screen.dart';
import 'ui/screens/run_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(portraitOrientations(defaultTargetPlatform));
  // до первого кадра: светлые значки строки состояния над тёмной заставкой
  SystemChrome.setSystemUIOverlayStyle(Manga.statusBar);
  runApp(const SingularityApp());
}

/// Игра вертикальная. Android и iPhone — только «портрет»; iOS получает и
/// перевёрнутый портрет: Info.plist разрешает его лишь на iPad.
List<DeviceOrientation> portraitOrientations(TargetPlatform platform) => [
  DeviceOrientation.portraitUp,
  if (platform == TargetPlatform.iOS) DeviceOrientation.portraitDown,
];

class SingularityApp extends StatefulWidget {
  const SingularityApp({super.key, this.enableAudio = true});

  /// Widget tests do not provide the native platform channels for playback.
  final bool enableAudio;

  @override
  State<SingularityApp> createState() => _SingularityAppState();
}

class _SingularityAppState extends State<SingularityApp> {
  GameController? _game;
  Object? _error;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    GameController.create(enableAudio: widget.enableAudio).then(
      (g) {
        if (!mounted) {
          g.dispose();
          return;
        }
        _lifecycle = AppLifecycleListener(
          onPause: g.onPaused,
          onHide: g.onPaused,
          onResume: g.onResumed,
        );
        setState(() => _game = g);
      },
      onError: (Object e) {
        if (mounted) setState(() => _error = e);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _game?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = _game;
    return MaterialApp(
      title: 'Singularity Inc.',
      debugShowCheckedModeBanner: false,
      theme: Manga.theme(),
      // GameScope над навигатором: его видят все экраны, включая открытые через push.
      // корневая разметка строки состояния: экраны без AppBar (карточка
      // события, забег, меню) тоже получают светлые значки; AppBar и экраны
      // со своей AnnotatedRegion перекрывают её
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Manga.statusBar,
        child: game == null
            ? child!
            : GameScope(
                game: game,
                child: Listener(
                  onPointerDown: (_) => game.audio.activate(),
                  child: child!,
                ),
              ),
      ),
      home: _error != null
          ? Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr('Не удалось запустить игру:\n$_error', 'Could not start the game:\n$_error')),
                ),
              ),
            )
          : game == null
          ? const _Splash()
          : const _Root(),
    );
  }
}

/// Доступ к контроллеру игры из любого экрана.
class GameScope extends InheritedNotifier<GameController> {
  const GameScope({
    super.key,
    required GameController game,
    required super.child,
  }) : super(notifier: game);

  static GameController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GameScope>()!.notifier!;

  static GameController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<GameScope>()!.notifier!;
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final game = GameScope.of(context);
    final w = game.world;
    if (w == null) {
      if (game.dailyOpen) return const DailyScreen();
      return game.hub != null ? const HubScreen() : const MenuScreen();
    }
    if (w.status != RunStatus.alive) return const FinaleScreen();
    return const RunScreen();
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: Manga.ink,
    body: Center(child: CircularProgressIndicator(color: Manga.acid)),
  );
}
