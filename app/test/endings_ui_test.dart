import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/endings.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/services/save_service.dart';
import 'package:voskhod/ui/screens/endings_screen.dart';

import 'app_smoke_test.dart' show waitFor;

/// Закончить текущую партию и дождаться панели концовки.
Future<void> _finish(WidgetTester t, GameController game) async {
  await t.runAsync(() => game.sync(refreshStory: false));
  await waitFor(t, find.byKey(const ValueKey('ending_title')));
}

/// Закрыть финал и вернуться в меню.
Future<void> _close(WidgetTester t, GameController game) async {
  await t.runAsync(game.closeRun);
  game.leaveHub();
  await waitFor(t, find.text('НОВЫЙ МИР'));
}

void main() {
  // Одно приложение на файл (как в остальных тестах UI): партии идут подряд.
  testWidgets('финал: концовка по характеру ядра, эпилог проигрыша, секрет и коллекция', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('НОВЫЙ МИР'));
    final game = GameScope.read(t.element(find.text('НОВЫЙ МИР')));

    // 1. Победа, где заботливое ядро спорит с жёстким игроком
    await game.startRun(Difficulty.engineer, 'Тест');
    var w = game.world!
      ..status = RunStatus.won
      ..morality = -60;
    w.habits
      ..[Habit.care] = 80
      ..[Habit.cunning] = 40
      ..[Habit.ambition] = 50;
    await _finish(t, game);
    expect(find.text('Тихое вето'), findsOneWidget);
    expect(find.text('ЯДРО РЕШИЛО ПО-СВОЕМУ'), findsOneWidget);
    expect(find.text('Характер ядра: Забота'), findsOneWidget);
    expect(find.text('НОВАЯ · 1 / $endingsTotal'), findsOneWidget);
    // текст без сети — из описания концовки, с именем ядра
    await waitFor(t, find.textContaining('ядро «Тест» впервые не выполнило приказ'));
    await _close(t, game);
    expect(game.profile.endings, contains(endingQuietVeto));
    expect(game.profile.history.last.ending, endingQuietVeto);
    // 2. Летопись прошлых миров и коллекция из меню
    final scroll = find.byType(Scrollable).first;
    await t.scrollUntilVisible(find.textContaining('«Тихое вето»'), 200, scrollable: scroll);
    await t.scrollUntilVisible(find.byKey(const ValueKey('endings_button')), 200, scrollable: scroll);
    // меню длиннее экрана (плашка сезона): кнопка должна целиком попасть в кадр
    await t.ensureVisible(find.byKey(const ValueKey('endings_button')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('endings_button')));
    await waitFor(t, find.byType(EndingsScreen));
    expect(find.descendant(of: find.byType(EndingsScreen), matching: find.text('КОНЦОВКИ · 1 / $endingsTotal')),
        findsOneWidget);
    expect(find.descendant(of: find.byType(EndingsScreen), matching: find.text('Тихое вето')), findsOneWidget);
    await t.tap(find.byTooltip('Назад'));
    await waitFor(t, find.byKey(const ValueKey('endings_button')));
    // меню осталось прокрученным вниз: возвращаемся к кнопкам
    await t.scrollUntilVisible(find.text('НОВЫЙ МИР'), -200, scrollable: find.byType(Scrollable).first);

    // 3. Проигрыш: эпилог характера ядра
    await game.startRun(Difficulty.engineer, 'Тест');
    w = game.world!
      ..status = RunStatus.lost
      ..lossReason = LossReason.bankrupt;
    w.habits
      ..[Habit.ambition] = 80
      ..[Habit.care] = 40
      ..[Habit.cunning] = 50;
    await _finish(t, game);
    expect(find.text('Недостроенная башня'), findsOneWidget);
    expect(find.text('ЭПИЛОГ ЯДРА'), findsOneWidget);
    expect(find.text('НОВАЯ · 2 / $endingsTotal'), findsOneWidget);
    await _close(t, game);

    // 4. Секретная концовка: ядро по имени НУЛЬ и всё сделано честно
    await game.startRun(Difficulty.engineer, 'НУЛЬ');
    w = game.world!
      ..status = RunStatus.won
      ..morality = 5;
    for (final h in Habit.values) {
      w.habits[h] = 50;
    }
    w.agents
      ..clear()
      ..addAll([for (var i = 0; i < 3; i++) Agent(id: 'x$i', name: 'Агент $i', cls: AgentClass.values[i])]);
    w.codex['startup'] = 'open_source';
    await _finish(t, game);
    expect(find.text('Второй сервер'), findsOneWidget);
    expect(find.text('НУЛЬ ПРОСНУЛСЯ'), findsOneWidget);
    expect(find.text('СЕКРЕТНАЯ КОНЦОВКА'), findsOneWidget);
    // на телефоне 360 dp метки «СЕКРЕТНАЯ КОНЦОВКА» и «НОВАЯ · N / M» не наезжают друг на друга
    final left = t.getRect(find.text('СЕКРЕТНАЯ КОНЦОВКА'));
    final right = t.getRect(find.text('НОВАЯ · 3 / $endingsTotal'));
    expect(left.overlaps(right), isFalse);
    expect(right.right, lessThanOrEqualTo(360));
    await _close(t, game);
    expect(game.profile.endings, contains(endingSecret));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('коллекция: открытые по названию, остальные — «???», у секретной нет подсказки', (t) async {
    t.view.physicalSize = const Size(1080, 4000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final profile = Profile(deviceId: 'd', endings: {'savior', endingLossQuiet});
    await t.pumpWidget(MaterialApp(home: Scaffold(body: EndingsCollection(profile: profile))));
    expect(find.text('КОНЦОВКИ · 2 / $endingsTotal'), findsOneWidget);
    expect(find.text('Хранитель'), findsOneWidget, reason: 'старый id «savior» засчитан');
    expect(find.text('Тихий сервер'), findsOneWidget);
    expect(find.text('???'), findsNWidgets(endingsTotal - 2));
    final secret = endingById(endingSecret)!;
    expect(find.text(secret.hint), findsNothing);
    expect(find.descendant(of: find.byKey(const ValueKey('ending_tile_secret')), matching: find.byType(Text)),
        findsOneWidget, reason: 'только «???»');
    expect(find.text(endingById(endingShadow)!.hint), findsOneWidget, reason: 'подсказка неизвестной концовки');
  });
}
