import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/daily.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/services/save_service.dart';
import 'package:voskhod/services/story_api.dart';
import 'package:voskhod/ui/screens/daily_screen.dart';
import 'package:voskhod/ui/screens/menu_screen.dart';

import 'app_smoke_test.dart' show waitFor;

/// Сервер таблицы дня, который можно «выключить».
class _DailyApi extends StoryApi {
  _DailyApi() : super(baseUrl: 'https://story.invalid', deviceId: 'test-device');

  bool online = false;
  final sent = <int>[];
  int topCalls = 0;

  DailyBoard _board() => DailyBoard([
        for (final s in sent) (name: 'ДЕНЬ', score: s, era: 'garage', days: 10),
      ], sent.isEmpty ? null : (rank: 1, score: sent.last));

  @override
  Future<DailyBoard?> dailyScore(
      {required String date, required String name, required int score, required Era era, required int days}) async {
    if (!online) return null;
    sent.add(score);
    return _board();
  }

  @override
  Future<DailyBoard?> dailyTop(String date) async {
    topCalls++;
    return online ? _board() : null;
  }
}

/// Сыграть попытку дня до победы и закрыть финал.
Future<int> finishDaily(GameController game) async {
  await game.startDaily('ДЕНЬ');
  game.world!.status = RunStatus.won;
  final score = dailyScore(game.world!);
  await game.closeRun();
  return score;
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    (await GameController.create(enableAudio: false)).dispose();
  });

  test('без сети результат дня хранится на устройстве и переживает выход и перезапуск', () async {
    SharedPreferences.setMockInitialValues({});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    final score = await finishDaily(game);
    expect(game.dailyLastScore, score);
    final r = game.profile.dailyResult!;
    expect((r.date, r.name, r.score, r.sent), (game.todayDaily, 'ДЕНЬ', score, false));
    // выход стрелкой больше не стирает очки
    game.leaveDaily();
    game.openDaily();
    expect(game.dailyLastScore, score);

    final again = await GameController.create(enableAudio: false);
    addTearDown(again.dispose);
    expect(again.dailyLastScore, score);
    expect(again.profile.dailyResult!.sent, isFalse);
  });

  test('сервер не ответил — экран знает об отказе; повтор досылает результат один раз', () async {
    SharedPreferences.setMockInitialValues({});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    final api = _DailyApi();
    game.api = api;
    final score = await finishDaily(game);
    expect(game.dailyBoardFailed, isTrue);
    expect(game.dailyBoardLoading, isFalse);
    expect(game.dailyBoard, isNull);
    expect(game.profile.dailyResult!.sent, isFalse);

    api.online = true;
    await game.refreshDailyBoard();
    expect(game.dailyBoardFailed, isFalse);
    expect(api.sent, [score]);
    expect(game.profile.dailyResult!.sent, isTrue);
    expect(game.dailyBoard!.me!.rank, 1);

    // уже отправлен — следующий раз только читаем таблицу
    await game.refreshDailyBoard();
    expect(api.sent, [score]);
    expect(api.topCalls, greaterThanOrEqualTo(1));
  });

  test('старый результат (позавчера) не отправляется и не показывается сегодня', () async {
    SharedPreferences.setMockInitialValues({});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    final api = _DailyApi()..online = true;
    game.api = api;
    game.profile.dailyResult =
        DailyResult(date: dailyDate(DateTime.now().subtract(const Duration(days: 2))), name: 'X', score: 5, era: 'garage', days: 3);
    await game.refreshDailyBoard();
    expect(api.sent, isEmpty);
    expect(game.dailyLastScore, isNull);
  });

  testWidgets('экран дня: «Таблица недоступна», «Повторить» и системная «Назад»', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(MenuScreen), tries: 120);
    final game = GameScope.read(t.element(find.byType(MenuScreen)));
    final api = _DailyApi();
    game.api = api;
    await t.runAsync(() async {
      await finishDaily(game);
    });
    await waitFor(t, find.byType(DailyScreen), tries: 120);
    expect(find.byKey(const Key('daily-board-failed')), findsOneWidget);
    expect(find.byKey(const Key('daily-unsent')), findsOneWidget);
    expect(find.text('Загружаем таблицу…'), findsNothing);
    expect(find.text('Сегодня ещё никто не сыграл. Будьте первым!'), findsNothing);

    api.online = true;
    final retry = find.byKey(const Key('daily-retry'));
    await t.scrollUntilVisible(retry, 200, scrollable: find.byType(Scrollable).first);
    await t.tap(retry);
    await waitFor(t, find.text('место 1'), tries: 120);
    expect(find.byKey(const Key('daily-unsent')), findsNothing);

    // системная «Назад» — в меню, как стрелка
    await t.binding.handlePopRoute();
    await waitFor(t, find.byType(MenuScreen), tries: 120);
    expect(game.dailyOpen, isFalse);
    await t.pumpWidget(const SizedBox());
  });
}
