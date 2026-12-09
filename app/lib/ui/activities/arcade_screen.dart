import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/activities/activities.dart';
import '../../core/activities/arcade.dart';
import '../../core/l10n.dart';
import '../../core/models.dart';
import '../../core/rng.dart';
import '../../main.dart';
import '../../services/game_audio.dart';
import '../manga.dart';
import '../screens/cutscene_screen.dart';
import 'activity_pause.dart';

/// Общая основа: правила → игра → итог с рекордом.
abstract class ArcadeScreen extends StatefulWidget {
  final bool challenge;
  final String regionId;
  const ArcadeScreen({super.key, this.challenge = false, this.regionId = ''});
}

abstract class ArcadeState<T extends ArcadeScreen> extends State<T>
    with SingleTickerProviderStateMixin, PauseInBackground<T> {
  Activity get activity;
  String get rules;
  Color get accent => Manga.acid;

  /// Сложность по эпохе (0..3) и генератор для этой попытки.
  late final int hardness;
  final rng = Rng(DateTime.now().microsecondsSinceEpoch & 0x7fffffff);

  bool get isOver;
  void tick(double dt);
  bool get realtime => true;
  Widget playfield(BuildContext context);
  Widget hud(BuildContext context);
  ArcadeOutcome outcome(WorldState w, double mult);

  late final Ticker _ticker;
  Duration _last = Duration.zero;
  bool started = false;
  bool _starting = false;
  bool _finishing = false;
  ArcadeOutcome? _result;
  bool _record = false;
  VoidCallback? _restoreTheme;

  @override
  void initState() {
    super.initState();
    hardness = arcadeHardness(GameScope.read(context).world!);
    _ticker = createTicker(_onTick);
    watchLifecycle();
  }

  @override
  bool get roundRunning => started && _result == null && !_finishing;

  @override
  void suspendRound() {
    if (realtime) _ticker.stop();
  }

  @override
  void resumeRound() {
    // тикер начнёт отсчёт заново: пауза не съедает время раунда
    _last = Duration.zero;
    if (realtime && roundRunning) _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    if (_result != null || _finishing) return;
    setState(() => tick(dt));
    if (isOver) finish();
  }

  /// «Старт» списывает попытку (цену и перезарядку или вызов мира).
  Future<void> start() async {
    if (started || _finishing || _starting) return;
    _starting = true;
    final game = GameScope.read(context);
    final ok = await game.startActivity(activity, challenge: widget.challenge);
    _starting = false;
    if (!mounted) return;
    if (!ok) {
      Navigator.of(context).pop();
      return;
    }
    _restoreTheme = game.audio.useTheme(
      realtime ? MusicTheme.action : MusicTheme.planning,
    );
    setState(() => started = true);
    if (realtime) _ticker.start();
  }

  void playMove(VoidCallback move) {
    if (!started || _finishing || _result != null || suspended) return;
    setState(move);
    if (isOver) finish();
  }

  Future<void> finish() async {
    if (_result != null || _finishing) return;
    _finishing = true;
    _ticker.stop();
    _restoreTheme?.call();
    final mult = widget.challenge ? challengeMult : 1.0;
    final (r, record) = await GameScope.read(context)
        .finishArcade(activity, (w) => outcome(w, mult));
    if (mounted) {
      setState(() {
        _result = r;
        _record = record;
      });
    }
  }

  /// «Выйти» или «Назад»: до «Старта» — бесплатно, во время игры —
  /// попытка прервана, без награды и рекорда.
  Future<void> exit() async {
    if (_result != null || _finishing || _starting) return;
    final game = GameScope.read(context);
    if (!started) {
      game.leaveActivity();
      Navigator.of(context).pop();
      return;
    }
    _finishing = true;
    _ticker.stop();
    _restoreTheme?.call();
    _restoreTheme = null;
    await game.forfeitActivity(activity);
    if (mounted) {
      setState(() => _result = ArcadeOutcome(
            good: false,
            lines: [tr('Попытка прервана: награды нет.', 'Attempt aborted: no reward.')],
            score: 0,
          ));
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _restoreTheme?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final info = activityInfos[activity]!;
    final best = GameScope.read(context).profile.bestScores[activity.name];
    return PopScope(
      canPop: _result != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) exit();
      },
      child: Scaffold(
        backgroundColor: Manga.ink,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Manga.ink,
          title: Text(
            info.title.toUpperCase(),
            style: Manga.title(18, color: accent),
          ),
          actions: [
            if (_result == null)
              TextButton(
                onPressed: _finishing ? null : exit,
                child: Text(
                  tr('Выйти', 'Exit'),
                  style: TextStyle(color: Manga.paper),
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            // по бокам 12 dp: семь полос «Сшивки журнала» и поле 7×7
            // «Сборки нейросети» на телефоне 360 dp — по 48 dp на палец
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            child: _result != null
                ? _ResultView(result: _result!, record: _record, accent: accent)
                : !started
                ? FillScroll(
                    children: [
                      const Spacer(),
                      if (widget.challenge)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            tr('ВЫЗОВ · награда ×1.5', 'CHALLENGE · reward ×1.5'),
                            style: Manga.title(16, color: Manga.danger),
                          ),
                        ),
                      Text(tr('Как играть', 'How to play'), style: Manga.title(24, color: accent)),
                      const SizedBox(height: 14),
                      Text(
                        rules,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Manga.paper,
                          fontSize: 16,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        best == null ? tr('Рекорда пока нет', 'No record yet') : tr('Ваш рекорд: $best', 'Your record: $best'),
                        style: const TextStyle(
                          color: Manga.muted,
                          fontSize: 14,
                        ),
                      ),
                      const Spacer(),
                      MangaButton(
                        tr('СТАРТ', 'START'),
                        expand: true,
                        fontSize: 22,
                        onPressed: start,
                      ),
                    ],
                  )
                : Column(
                    children: [
                      // шапка плотная: крупный шрифт растёт в ней не выше
                      // DenseText.maxScale, чтобы поле игры не сжималось
                      DenseText(child: hud(context)),
                      const SizedBox(height: 8),
                      Expanded(child: withPauseOverlay(playfield(context))),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _ResultView extends StatelessWidget {
  final ArcadeOutcome result;
  final bool record;
  final Color accent;
  const _ResultView({
    required this.result,
    required this.record,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Transform.rotate(
          angle: -0.06,
          child: Text(
            result.good ? tr('ЕСТЬ!', 'GOT IT!') : tr('СОРВАЛОСЬ', 'FAILED'),
            style: Manga.title(42, color: result.good ? accent : Manga.danger),
          ),
        ),
        const SizedBox(height: 12),
        for (final l in result.lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              l,
              textAlign: TextAlign.center,
              style: Manga.title(17, color: Manga.paper),
            ),
          ),
        const SizedBox(height: 10),
        Text(
          tr('Счёт: ${result.score}', 'Score: ${result.score}'),
          style: const TextStyle(color: Manga.paper, fontSize: 15),
        ),
        if (record)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Transform.rotate(
              angle: 0.05,
              child: Text(
                tr('НОВЫЙ РЕКОРД!', 'NEW RECORD!'),
                style: Manga.title(22, color: Manga.acid),
              ),
            ),
          ),
        if (result.replay case final replay?)
          CutsceneLink.replay(replay, title: tr('Сбой серверной стойки', 'Server rack failure')),
        const SizedBox(height: 20),
        MangaButton(tr('ГОТОВО', 'DONE'), onPressed: () => Navigator.of(context).pop()),
      ],
    ),
  );
}
