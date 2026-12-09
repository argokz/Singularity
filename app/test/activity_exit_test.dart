import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/activities.dart';
import 'package:voskhod/core/content/codex.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/services/save_service.dart';
import 'package:voskhod/ui/activities/arcade_games.dart';
import 'package:voskhod/ui/activities/data_sort.dart';

import 'app_smoke_test.dart' show waitFor;

// Сценарии плейтеста 8 декабря (docs/PLAYTEST-2026-12-08.md): выход до
// «Старта» не даёт награды, рекорда и не тратит попытку; выход посреди игры —
// без награды; сворачивание ставит раунд на паузу.

Future<GameController> _openRun(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  await t.runAsync(() => rootBundle.loadString('assets/content/fallback_events.json'));
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, find.text('НОВЫЙ МИР'));
  final game = GameScope.read(t.element(find.text('НОВЫЙ МИР')));
  await game.startRun(Difficulty.engineer, 'Тест');
  await waitFor(t, find.text('ВОПРОС ЭПОХИ'));
  game.world!.pending.clear();
  t.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
  game.world!.res.data = 1000;
  await _settle(t);
  return game;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Открыть мини-игру так же, как экран тренировок: правила бесплатно.
Future<void> _open(WidgetTester t, GameController game, Widget screen) async {
  game.openActivity();
  t.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => screen));
  await waitFor(t, find.text('СТАРТ'));
  await _settle(t);
}

Future<void> _flush(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  test('старые профили: рекорды «Перегрева» и «Ухода от трассировки» сбрасываются один раз', () {
    final old = Profile.fromJson({
      'deviceId': 'old-device',
      'bestScores': {'overheat': 900, 'escape': 100, 'hack': 420},
    });
    expect(old.bestScores, {'hack': 420}, reason: 'рекорды других игр честные');
    final saved = old.toJson();
    expect(saved['recordsAudit'], recordsAuditVersion);
    // после проверки новые рекорды этих игр уже не трогаем
    final fresh = Profile.fromJson({...saved, 'bestScores': {'overheat': 1180, 'escape': 455}});
    expect(fresh.bestScores, {'overheat': 1180, 'escape': 455});
  });

  testWidgets('«Перегрев»: «Выйти» до «Старта» — ни награды, ни рекорда, ни попытки', (t) async {
    final game = await _openRun(t);
    final w = game.world!;
    final data = w.res.data, rent = w.rent.length, log = w.log.length;
    await _open(t, game, arcadeScreenFor(Activity.overheat));
    expect(game.pauseReason, 'activity');
    await t.tap(find.text('Выйти'));
    await _flush(t);
    await _settle(t);
    expect(find.text('СТАРТ'), findsNothing, reason: 'экран закрылся');
    expect(find.text('ЕСТЬ!'), findsNothing);
    expect(game.profile.bestScores[Activity.overheat.name], isNull);
    expect(w.rent.length, rent, reason: 'мощность не выдана');
    expect(w.res.data, data, reason: 'данные не списаны');
    expect(cooldownLeft(w, Activity.overheat), 0, reason: 'попытка не потрачена');
    expect(w.log.length, log);
    expect(game.pauseReason, isNot('activity'), reason: 'часы снова идут');
  });

  testWidgets('«Уход от трассировки»: системное «Назад» до «Старта» — без победы и рекорда', (t) async {
    final game = await _openRun(t);
    final w = game.world!;
    final trace = [for (final r in w.regions) r.trace];
    await _open(t, game, arcadeScreenFor(Activity.escape));
    await t.binding.handlePopRoute();
    await _flush(t);
    await _settle(t);
    expect(find.text('СТАРТ'), findsNothing);
    expect(game.profile.bestScores[Activity.escape.name], isNull);
    expect([for (final r in w.regions) r.trace], trace, reason: 'след не тронут');
    expect(cooldownLeft(w, Activity.escape), 0);
  });

  testWidgets('выход посреди игры: попытка потрачена, награды и рекорда нет', (t) async {
    final game = await _openRun(t);
    final w = game.world!;
    final data = w.res.data, rent = w.rent.length;
    await _open(t, game, arcadeScreenFor(Activity.overheat));
    await t.tap(find.text('СТАРТ'));
    await _flush(t);
    expect(w.res.data, data - activityCost(w, Activity.overheat), reason: '«Старт» списал попытку');
    expect(cooldownLeft(w, Activity.overheat), greaterThan(0));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.text('Выйти'));
    await _flush(t);
    expect(find.text('СОРВАЛОСЬ'), findsOneWidget);
    expect(find.text('Попытка прервана: награды нет.'), findsOneWidget);
    expect(find.text('НОВЫЙ РЕКОРД!'), findsNothing);
    expect(game.profile.bestScores[Activity.overheat.name], isNull);
    expect(w.rent.length, rent, reason: 'мощность не выдана');
    expect(w.log.last.text, contains('попытка прервана'));
    expect(game.pauseReason, isNot('activity'));
  });

  testWidgets('«Сортировка» в «Корпорации»: похожие пары и разбор первой ошибки', (t) async {
    final game = await _openRun(t);
    // старшая эпоха; слот Кодекса занят, чтобы выбор директивы не всплыл
    game.world!
      ..era = Era.corporation
      ..codex[Era.corporation.name] = directives.first.id;
    await _open(t, game, const DataSortScreen());
    expect(find.byKey(const Key('sort-tricky-hint')), findsOneWidget);
    await t.tap(find.text('СТАРТ'));
    await _flush(t);
    // всё в корзину: среди 14 карточек почти наверняка есть полезная
    for (var i = 0; i < 14; i++) {
      await t.tap(find.text('🗑 КОРЗИНА'));
      await t.pump(const Duration(milliseconds: 50));
    }
    for (var i = 0; i < 260; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _flush(t);
    expect(find.textContaining('Первая ошибка: «'), findsOneWidget);
    expect(find.textContaining('стоило оставить', findRichText: true).evaluate().isNotEmpty ||
        trickyDataCards.any((c) => c.useful && find.textContaining(c.why).evaluate().isNotEmpty), isTrue);
  });

  testWidgets('«Сортировка данных»: сворачивание ставит раунд на паузу, время не идёт', (t) async {
    final game = await _openRun(t);
    await _open(t, game, const DataSortScreen());
    await t.tap(find.text('СТАРТ'));
    await _flush(t);
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    String clock() => (t.widget<Text>(find.textContaining(RegExp(r'^\d+(\.\d)? с$')).first)).data!;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(find.byKey(const ValueKey('activity_paused')), findsOneWidget);
    final before = clock();
    // полминуты «в фоне»: раунд в 25 секунд не должен закончиться
    for (var i = 0; i < 300; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('МАЛОВАТО…'), findsNothing);
    expect(clock(), before);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(find.byKey(const ValueKey('activity_paused')), findsOneWidget, reason: 'ждёт «Продолжить»');
    await t.tap(find.byKey(const ValueKey('activity_continue')));
    await t.pump();
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const ValueKey('activity_paused')), findsNothing);
    expect(clock(), isNot(before), reason: 'время снова идёт');
  });

  testWidgets('«Уход от трассировки»: в фоне сим стоит', (t) async {
    final game = await _openRun(t);
    await _open(t, game, arcadeScreenFor(Activity.escape));
    await t.tap(find.text('СТАРТ'));
    await _flush(t);
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(find.byKey(const ValueKey('activity_paused')), findsOneWidget);
    // 40 секунд в фоне: при игре в 30 секунд итог уже наступил бы
    for (var i = 0; i < 400; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('ЕСТЬ!'), findsNothing);
    expect(find.text('СОРВАЛОСЬ'), findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.tap(find.byKey(const ValueKey('activity_continue')));
    await t.pump();
    expect(find.byKey(const ValueKey('activity_paused')), findsNothing);
  });
}
