import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/daily.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/compute.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/services/save_service.dart';

/// «В главное меню», «Продолжить», «Мир дня» рядом с отложенной кампанией
/// и «Бросить забег» (проигрыш в летописи, а не бесплатный перезапуск).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<GameController> fresh() async {
    SharedPreferences.setMockInitialValues({});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    return game;
  }

  test('«В главное меню» сохраняет забег, «Продолжить» возвращает его на паузе', () async {
    final game = await fresh();
    await game.startRun(Difficulty.engineer, 'Тест');
    final w = game.world!;
    w.tick = 7;
    w.res.money = 321;
    await game.leaveToMenu();

    expect(game.world, isNull, reason: 'на экране главное меню');
    expect(game.parkedRun, same(w));
    expect(game.hub, isNull);
    final saved = game.saves.loadRun()!;
    expect(saved.tick, 7);
    expect(saved.res.money, 321);

    // пока забег в меню, время в нём не идёт
    await game.sync();
    expect(w.tick, 7);

    game.resumeRun();
    expect(game.world, same(w));
    expect(game.parkedRun, isNull);
    expect(game.paused, isTrue);
    expect(game.pauseReason, 'resume');
    expect(game.resumeNote, isNotNull);
  });

  test('отложенный забег переживает перезапуск приложения', () async {
    final game = await fresh();
    await game.startRun(Difficulty.engineer, 'Тест');
    game.world!.tick = 11;
    await game.leaveToMenu();
    final again = await GameController.create(enableAudio: false);
    addTearDown(again.dispose);
    expect(again.world?.tick, 11);
    expect(again.world?.core.name, 'Тест');
  });

  test('новый мир не стартует поверх отложенного забега', () async {
    final game = await fresh();
    await game.startRun(Difficulty.engineer, 'Первый');
    final w = game.world!;
    await game.leaveToMenu();
    await game.startRun(Difficulty.intern, 'Второй');
    expect(game.world, isNull);
    expect(game.parkedRun, same(w));
    expect(game.saves.loadRun()!.core.name, 'Первый');
  });

  test('«Мир дня» из меню не трогает сохранение кампании', () async {
    final game = await fresh();
    await game.startRun(Difficulty.engineer, 'Кампания');
    final campaign = game.world!;
    campaign.tick = 9;
    await game.leaveToMenu();

    expect(game.dailyAvailable, isTrue);
    await game.startDaily('ДЕНЬ');
    final daily = game.world!;
    expect(daily.daily, game.todayDaily);
    expect(game.parkedRun, same(campaign));
    daily.tick = 3;
    await game.saves.saveRun(daily);

    // два слота: кампания на месте, попытка дня — в своём
    expect(game.saves.loadRun()!.core.name, 'Кампания');
    expect(game.saves.loadRun()!.tick, 9);
    expect(game.saves.loadDaily()!.core.name, 'ДЕНЬ');

    daily.status = RunStatus.won;
    await game.closeRun();
    expect(game.dailyOpen, isTrue);
    expect(game.saves.loadDaily(), isNull);
    expect(game.saves.loadRun()!.tick, 9, reason: 'закрытие дня не стирает кампанию');
    expect(game.profile.history.single.daily, isTrue);

    game.leaveDaily();
    game.resumeRun();
    expect(game.world, same(campaign));
    expect(campaign.tick, 9);
  });

  test('попытку дня тоже можно отложить и продолжить; кампания ждёт рядом', () async {
    final game = await fresh();
    await game.startRun(Difficulty.engineer, 'Кампания');
    await game.leaveToMenu();
    await game.startDaily('ДЕНЬ');
    final daily = game.world!;
    await game.leaveToMenu();
    expect(game.parkedDaily, same(daily));
    expect(game.dailyAvailable, isFalse, reason: 'вторая попытка не затрёт первую');

    // перезапуск: открывается кампания, попытка дня ждёт в меню
    final again = await GameController.create(enableAudio: false);
    addTearDown(again.dispose);
    expect(again.world!.core.name, 'Кампания');
    expect(again.parkedDaily!.core.name, 'ДЕНЬ');

    game.resumeRun(daily: true);
    expect(game.world, same(daily));
    expect(game.parkedRun?.core.name, 'Кампания');
  });

  test('«Бросить забег» — проигрыш «Забег брошен» в летописи, потом новый мир', () async {
    final game = await fresh();
    await game.startRun(Difficulty.engineer, 'Тест');
    final w = game.world!;
    await game.abandonRun();

    expect(game.world, isNull);
    expect(game.hub, isNull, reason: 'сразу главное меню, без «Серверной»');
    expect(w.status, RunStatus.lost);
    expect(w.lossReason, LossReason.abandoned);
    expect(lossReasonTitles[LossReason.abandoned], 'Забег брошен');
    expect(game.saves.loadRun(), isNull);
    final record = game.saves.loadProfile().history.single;
    expect(record.status, RunStatus.lost);
    expect(record.reason, LossReason.abandoned);
    expect(record.daily, isFalse);

    await game.startRun(Difficulty.engineer, 'Заново');
    expect(game.world?.core.name, 'Заново');
  });

  test('бросить можно и отложенную кампанию — из главного меню', () async {
    final game = await fresh();
    await game.startRun(Difficulty.engineer, 'Тест');
    await game.leaveToMenu();
    await game.abandonRun();
    expect(game.parkedRun, isNull);
    expect(game.saves.loadRun(), isNull);
    expect(game.profile.history.single.reason, LossReason.abandoned);
  });

  test('брошенная попытка дня уходит в таблицу дня и не трогает кампанию', () async {
    final game = await fresh();
    await game.startRun(Difficulty.engineer, 'Кампания');
    await game.leaveToMenu();
    await game.startDaily('ДЕНЬ');
    await game.abandonRun();
    expect(game.dailyOpen, isTrue);
    expect(game.dailyLastScore, isNotNull);
    expect(game.saves.loadDaily(), isNull);
    expect(game.parkedRun?.core.name, 'Кампания');
    expect(game.saves.loadRun()!.core.name, 'Кампания');
    expect(game.profile.history.single.daily, isTrue);
  });

  test('старое сохранение с целью «3 агента» получает ноутбуки при загрузке', () async {
    // seed 9: цель гаража — «Собрать команду из 3 агентов»
    final old = generateRun(seed: 9, difficulty: Difficulty.engineer, coreName: 'СТАРЫЙ');
    expect(old.goal.templateId, 'garage_agents');
    old.flags.remove(teamKitFlag);
    final date = dailyDate(DateTime.now());
    final oldDaily = generateRun(seed: 9, difficulty: Difficulty.engineer, daily: date, coreName: 'ДЕНЬ');
    oldDaily.flags.remove(teamKitFlag);
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(old.toJson()),
      'voskhod_daily_v1': jsonEncode(oldDaily.toJson()),
    });
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    expect(teamKitFlopsOf(game.world!), teamKitFlops);
    expect(teamKitFlopsOf(game.parkedDaily!), teamKitFlops, reason: 'отложенная попытка дня — тоже');
    expect(teamKitFlopsOf(game.saves.loadRun()!), teamKitFlops, reason: 'и это сохранено');
  });

  test('отложенный «Живой мир»: уход приложения в фон из меню ничего не ломает', () async {
    final game = await fresh();
    await game.startRun(Difficulty.engineer, 'Живой');
    // «Живой мир» открывается победой; здесь достаточно режима самого мира
    final w = game.world!..mode = GameMode.live;
    await game.leaveToMenu();
    final tick = w.tick;
    await game.onPaused();
    await game.onResumed();
    expect(game.world, isNull, reason: 'из фона возвращаемся в меню');
    expect(game.parkedRun, same(w));
    expect(w.tick, tick);
    game.resumeRun();
    expect(game.world, same(w));
  });

  group('слоты сохранения', () {
    test('попытка дня из старой версии (в слоте кампании) переезжает в свой слот', () async {
      final date = dailyDate(DateTime(2026, 12, 6));
      final daily = generateRun(seed: 4, difficulty: Difficulty.engineer, daily: date, coreName: 'ДЕНЬ');
      SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(daily.toJson())});
      final saves = SaveService(await SharedPreferences.getInstance());
      expect(saves.loadRun(), isNull);
      expect(saves.loadDaily()!.core.name, 'ДЕНЬ');
      expect(saves.loadRun(), isNull);
    });

    test('частые сохранения кампании и дня не вытесняют друг друга', () async {
      SharedPreferences.setMockInitialValues({});
      final saves = SaveService(await SharedPreferences.getInstance());
      final run = generateRun(seed: 3, difficulty: Difficulty.intern, coreName: 'КАМП');
      final daily = generateRun(seed: 5, difficulty: Difficulty.engineer, daily: 'd', coreName: 'ДЕНЬ');
      await Future.wait([
        saves.saveRun(run..tick = 1),
        saves.saveRun(daily..tick = 2),
        saves.saveRun(run..tick = 3),
      ]);
      expect(saves.loadRun()!.tick, 3);
      expect(saves.loadDaily()!.tick, 2);
      await saves.closeRun(daily, saves.loadProfile());
      expect(saves.loadDaily(), isNull);
      expect(saves.loadRun()!.tick, 3);
    });
  });
}
