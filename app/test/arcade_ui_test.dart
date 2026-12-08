import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/activities.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/services/game_audio.dart';
import 'package:voskhod/ui/activities/arcade_games.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  testWidgets('все новые мини-игры открываются, играются и выдают итог', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('НОВЫЙ МИР'));
    final game = GameScope.read(t.element(find.text('НОВЫЙ МИР')));
    await game.startRun(Difficulty.engineer, 'Тест');
    // карточка первого события открывается сама — дождёмся её и уберём
    await waitFor(t, find.text('ВОПРОС ЭПОХИ'));
    game.world!.pending.clear();
    t.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
    game.world!.rubilnik = 50;
    // «Старт» списывает попытку (данные или вызов мира)
    game.world!.res.data = 1e6;
    game.setSpeed(0);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }

    for (final a in arcadeActivities) {
      if (a == Activity.escape) game.world!.challenge = a.name;
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(MaterialPageRoute<void>(builder: (_) => arcadeScreenFor(a, challenge: a == Activity.escape)));
      await waitFor(t, find.text('СТАРТ'));
      // дождаться конца анимации перехода, иначе касание уйдёт на старый экран
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.tap(find.text('СТАРТ'));
      await t.pump();
      expect(find.text('СТАРТ'), findsNothing, reason: '$a: игра началась');
      if (a == Activity.escape) expect(game.audio.currentTheme, MusicTheme.action);
      if (a == Activity.queueBalance) expect(game.audio.currentTheme, MusicTheme.planning);
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.tap(find.text('Выйти'));
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 50));
      }
      await waitFor(t, find.text('ГОТОВО'));
      expect(game.audio.currentTheme, MusicTheme.planning);
      expect(find.textContaining('Счёт:'), findsOneWidget, reason: '$a');
      await t.tap(find.text('ГОТОВО'));
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('ГОТОВО'), findsNothing, reason: '$a: итог закрылся');
    }
    await t.pumpWidget(const SizedBox());
  });
}
