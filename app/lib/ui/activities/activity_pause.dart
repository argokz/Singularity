import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../manga.dart';

/// Мини-игра на телефоне: ответ на сообщение не должен стоить раунда.
/// Когда приложение уходит в фон (или его перекрывает системное окно),
/// идущая игра замирает и ждёт нажатия «Продолжить».
mixin PauseInBackground<T extends StatefulWidget> on State<T> {
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);

  /// Игра стоит на паузе после сворачивания.
  bool suspended = false;

  /// Идёт ли сейчас раунд (после «Старта», до итога).
  bool get roundRunning;

  /// Остановить таймеры и тикеры.
  void suspendRound();

  /// Запустить их снова (время паузы не засчитывается).
  void resumeRound();

  /// Вызвать в initState.
  void watchLifecycle() => _lifecycle;

  void _onLifecycle(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed || suspended || !roundRunning || !mounted) return;
    suspendRound();
    setState(() => suspended = true);
  }

  void continueRound() {
    if (!suspended || !mounted) return;
    setState(() => suspended = false);
    resumeRound();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Поле игры с плашкой паузы поверх.
  Widget withPauseOverlay(Widget child) => Stack(children: [
        // на паузе поле не видно и не читается скринридером: края кнопок
        // не торчат из-под плашки, а TalkBack не зачитывает скрытый ход
        Visibility(
          visible: !suspended,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: child,
        ),
        if (suspended)
          Positioned.fill(
            child: ColoredBox(
              key: const ValueKey('activity_paused'),
              color: Manga.ink,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(tr('ПАУЗА', 'PAUSE'), style: Manga.title(34, color: Manga.acid)),
                    const SizedBox(height: 10),
                    Text(
                      tr('Вы отвлеклись — игра подождала. Время на паузе не шло.', 'You stepped away — the game waited. Time stood still during the pause.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Manga.paper, fontSize: 16),
                    ),
                    const SizedBox(height: 20),
                    MangaButton(tr('ПРОДОЛЖИТЬ', 'CONTINUE'),
                        key: const ValueKey('activity_continue'),
                        icon: Icons.play_arrow,
                        fontSize: 20,
                        onPressed: continueRound),
                  ]),
                ),
              ),
            ),
          ),
      ]);
}
