import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/daily.dart';
import 'package:voskhod/core/content/lore.dart';
import 'package:voskhod/core/content/world_content.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/recap.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/schedule.dart';
import 'package:voskhod/core/sim/world_tick.dart';
import 'package:voskhod/game/game_controller.dart';

LoreHistory hist({int runs = 0, int wins = 0, Set<Difficulty> wonOn = const {}, Set<String> endings = const {}}) =>
    (runs: runs, wins: wins, wonOn: wonOn, endings: endings);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Итог цикла', () {
    test('итог нужен раз в 14 дней и не повторяется', () {
      final w = generateRun(seed: 61, difficulty: Difficulty.engineer);
      expect(recapDue(w), isNull);
      w.tick = cycleDays;
      expect(recapDue(w), 1);
      applyRecap(w, 1, 'Ирина ждёт отчёт.', localRecapPanels(w));
      expect(recapDue(w), isNull);
      expect(w.storySoFar, 'Ирина ждёт отчёт.');
      expect(w.recaps.single.panels, hasLength(3));
      final copy = WorldState.fromJson(w.toJson());
      expect(copy.recaps.single.cycle, 1);
      expect(copy.storySoFar, w.storySoFar);
    });

    test('без сети комикс собирается из журнала цикла', () {
      final w = generateRun(seed: 62, difficulty: Difficulty.engineer);
      w.tick = 3;
      w.addLog('Решение про автобусы', LogKind.decision);
      w.tick = 9;
      w.addLog('Зачистка в Европе', LogKind.bad);
      w.tick = cycleDays;
      final panels = localRecapPanels(w);
      expect(panels.map((p) => p.line), containsAll(['Решение про автобусы', 'Зачистка в Европе']));
    });
  });

  group('Тайна «Серверной»', () {
    test('фрагменты идут по порядку, поздние требуют побед', () {
      final found = <String>{};
      for (var i = 0; i < 8; i++) {
        final f = nextLoreFragment(found, hist(runs: i))!;
        found.add(f.id);
      }
      expect(nextLoreFragment(found, hist(runs: 8)), isNull, reason: 'девятая запись — после победы');
      expect(loreLockHint(found, hist(runs: 8)), contains('первой победы'));
      expect(nextLoreFragment(found, hist(runs: 9, wins: 1))!.id, 'the_test');
    });

    test('после партии — «Серверная» с репликами и найденной записью', () async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create();
      addTearDown(game.dispose);
      await game.startRun(Difficulty.engineer, 'Тест');
      game.world!.status = RunStatus.lost;
      game.world!.lossReason = LossReason.bankrupt;
      await game.closeRun();
      expect(game.world, isNull);
      expect(game.hub, isNotNull);
      expect(game.hub!.lines, isNotEmpty);
      expect(game.hub!.fragment!.id, 'second_server');
      expect(game.profile.loreFound, ['second_server']);
      game.leaveHub();
      expect(game.hub, isNull);
    });
  });

  group('Мир дня', () {
    test('у всех один мир и одно правило в этот день', () {
      const date = '2026-12-06';
      final a = generateRun(seed: dailySeed(date), difficulty: Difficulty.engineer, daily: date, dailyMod: dailyModFor(date).id);
      final b = generateRun(seed: dailySeed(date), difficulty: Difficulty.engineer, daily: date, dailyMod: dailyModFor(date).id);
      expect(a.toJson(), b.toJson());
      expect(hasMod(a, dailyModFor(date).id), isTrue);
      expect(dailySeed('2026-12-07'), isNot(dailySeed(date)));
    });

    test('«Чиповый кризис» удваивает цену аренды', () {
      final normal = generateRun(seed: 5, difficulty: Difficulty.engineer);
      final crisis = generateRun(seed: 5, difficulty: Difficulty.engineer, daily: 'd', dailyMod: 'chip_crisis');
      expect(rentRate(crisis), closeTo(rentRate(normal) * 2, 1e-9));
    });

    test('пройденный «Стартап» — победа дня с очками', () {
      final w = generateRun(seed: 7, difficulty: Difficulty.engineer, daily: 'd', dailyMod: 'data_flood');
      w.era = Era.startup;
      w.chapter = chaptersInEra(Era.startup);
      w.goal = EraGoal(templateId: 'startup_modules', startTick: 0, deadlineTick: 500);
      w.flags['learned_a'] = 1;
      w.flags['learned_b'] = 1;
      w.goalHold = holdDaysFor(Era.startup) - 1;
      w.tick = 100;
      advanceTick(w);
      expect(w.status, RunStatus.won);
      expect(dailyScore(w), greaterThan(400));
    });

    test('одна попытка в день, и дневная победа не открывает сложности', () async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create();
      addTearDown(game.dispose);
      expect(game.dailyAvailable, isTrue);
      await game.startDaily('ДЕНЬ');
      expect(game.world!.daily, game.todayDaily);
      game.world!.status = RunStatus.won;
      await game.closeRun();
      expect(game.dailyOpen, isTrue);
      expect(game.hub, isNull);
      expect(game.dailyAvailable, isFalse);
      expect(game.profile.pastRuns, isEmpty);
      await game.startDaily('ЕЩЁ');
      expect(game.world, isNull);
    });
  });
}
