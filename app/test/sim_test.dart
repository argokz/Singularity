import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/bot.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/schedule.dart';
import 'package:voskhod/core/sim/world_tick.dart';

String snapshot(WorldState w) => jsonEncode(w.toJson());

StoryEvent testEvent(WorldState w,
    {int defaultChoice = -1, DeadlineClass dc = DeadlineClass.normal}) {
  return StoryEvent(
    id: w.newId('e'),
    title: 'Тест',
    text: 'Текст',
    speaker: 'Журналист',
    artKey: 'scene_generic',
    deadlineClass: dc,
    defaultChoice: defaultChoice,
    fingerprint: 'test',
    choices: [
      Choice(label: 'Мирно', effects: {'suspicion': -5, 'morality': 5}),
      Choice(label: 'Жадно', effects: {'money': 9999, 'suspicion': 50}),
    ],
  );
}

void main() {
  group('ГСЧ', () {
    test('одинаковый seed — одинаковая последовательность', () {
      final a = Rng(42), b = Rng(42);
      for (var i = 0; i < 100; i++) {
        expect(a.nextUint32(), b.nextUint32());
      }
    });
    test('числа в диапазоне', () {
      final r = Rng(7);
      for (var i = 0; i < 1000; i++) {
        final v = r.range(3, 5);
        expect(v, inInclusiveRange(3, 5));
        expect(r.nextDouble(), lessThan(1));
      }
    });
  });

  group('Генерация забега', () {
    test('один seed даёт тот же мир', () {
      final a = generateRun(seed: 123, difficulty: Difficulty.engineer);
      final b = generateRun(seed: 123, difficulty: Difficulty.engineer);
      expect(snapshot(a), snapshot(b));
    });

    test('разные seed дают разные миры', () {
      final worlds = {
        for (var s = 1; s <= 30; s++)
          snapshot(generateRun(seed: s, difficulty: Difficulty.engineer))
      };
      expect(worlds.length, 30);
      final cities = {
        for (var s = 1; s <= 30; s++)
          generateRun(seed: s, difficulty: Difficulty.engineer).startCity
      };
      expect(cities.length, greaterThan(5));
    });

    test('веса регионов дают 1', () {
      final w = generateRun(seed: 9, difficulty: Difficulty.intern);
      final sum = w.regions.fold(0.0, (a, r) => a + r.weight);
      expect(sum, closeTo(1, 1e-9));
    });

    test('количество соперников зависит от сложности', () {
      expect(generateRun(seed: 1, difficulty: Difficulty.intern).rivals.length, 1);
      expect(generateRun(seed: 1, difficulty: Difficulty.singularity).rivals.length, 3);
    });
  });

  group('Детерминизм и сохранения', () {
    test('сохранение посреди забега продолжает мир точно так же', () {
      final w = generateRun(seed: 77, difficulty: Difficulty.engineer);
      hireAgent(w, AgentClass.hacker, 'Тень');
      startMission(w, w.agents.first.id, MissionType.infiltrate, w.regions.first.id);
      runTicks(w, 10);
      final loaded = WorldState.fromJson(
          jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);
      expect(snapshot(loaded), snapshot(w));
      runTicks(w, 15);
      runTicks(loaded, 15);
      expect(snapshot(loaded), snapshot(w));
    });

    test('бот-забег воспроизводим', () {
      final f = runFactory(Difficulty.architect);
      final a = simulateRun(555, f);
      final b = simulateRun(555, f);
      expect(a.ticks, b.ticks);
      expect(a.status, b.status);
      expect(snapshot(a.world), snapshot(b.world));
    });
  });

  group('Баланс', () {
    test('эффекты рассказчика ограничены', () {
      final p = Difficulty.engineer.params;
      final e = clampEffects(
          {'money': 1e9, 'suspicion': -500, 'hacked': 5, 'market': 99},
          p,
          Era.garage);
      expect(e['money'], p.maxEffect * 10.0);
      expect(e['suspicion'], -p.maxEffect.toDouble());
      expect(e.containsKey('hacked'), isFalse);
      expect(e['market']!, lessThanOrEqualTo(p.maxEffect * 0.6));
    });

    test('рост подозрения усиливается на хардкоре', () {
      final easy = clampEffects({'suspicion': 10}, Difficulty.intern.params, Era.garage);
      final hard =
          clampEffects({'suspicion': 10}, Difficulty.singularity.params, Era.garage);
      expect(hard['suspicion']!, greaterThan(easy['suspicion']!));
    });
  });

  group('Решения', () {
    test('решение применяется один раз и убирается из очереди', () {
      final w = generateRun(seed: 5, difficulty: Difficulty.engineer);
      final e = testEvent(w);
      enqueueEvent(w, e);
      w.mostExposed.trace = 20;
      final before = w.mostExposed.trace;
      resolveDecision(w, e.id, 0);
      expect(w.pending, isEmpty);
      expect(w.mostExposed.trace, lessThan(before));
      final again = resolveDecision(w, e.id, 1);
      expect(again, isEmpty);
    });

    test('не успел — выбирается худший вариант', () {
      final w = generateRun(seed: 5, difficulty: Difficulty.engineer);
      final e = testEvent(w);
      expect(defaultChoiceIndex(e), 1);
      enqueueEvent(w, e);
      resolveDecision(w, e.id, 0, timedOut: true);
      expect(w.mostExposed.trace, greaterThan(5));
    });

    test('зафиксированное решение переживает перезапуск игры', () {
      final w = generateRun(seed: 31, difficulty: Difficulty.engineer);
      final e = testEvent(w);
      enqueueEvent(w, e);
      lockDecision(w, e.id, 1);
      // «приложение убили» сразу после сохранения, до применения
      final loaded = WorldState.fromJson(
          jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);
      expect(loaded.locked[e.id], 1);
      applyLockedDecisions(loaded);
      expect(loaded.pending, isEmpty);
      expect(loaded.locked, isEmpty);
      expect(loaded.log.last.text, contains('Жадно'));
    });

    test('скрытое последствие срабатывает позже', () {
      final w = generateRun(seed: 8, difficulty: Difficulty.engineer);
      final e = StoryEvent(
        id: 'x',
        title: 'Сделка',
        text: '',
        speaker: '',
        artKey: 'scene_generic',
        deadlineClass: DeadlineClass.normal,
        fingerprint: 'deal',
        choices: [
          Choice(
              label: 'Подписать',
              effects: {},
              setsFlags: ['deal_signed'],
              hiddenConsequence: 'Сделка всплыла в прессе',
              delayedEffects: {'suspicion': 10}),
        ],
      );
      enqueueEvent(w, e);
      resolveDecision(w, 'x', 0);
      expect(w.flags.containsKey('deal_signed'), isTrue);
      expect(w.echoes, hasLength(1));
      runTicks(w, 9);
      expect(w.echoes, isEmpty);
      expect(w.log.any((l) => l.text.contains('Сделка всплыла')), isTrue);
    });
  });

  group('Проигрыш', () {
    test('Рубильник 100 — отключение', () {
      final w = generateRun(seed: 3, difficulty: Difficulty.engineer);
      w.rubilnik = 100;
      checkLossConditions(w);
      expect(w.status, RunStatus.lost);
      expect(w.lossReason, LossReason.shutdown);
    });

    test('Стажёр получает одно предупреждение, но только одно', () {
      final w = generateRun(seed: 3, difficulty: Difficulty.intern);
      w.rubilnik = 100;
      checkLossConditions(w);
      expect(w.isAlive, isTrue);
      expect(w.rubilnik, 70);
      w.rubilnik = 100;
      checkLossConditions(w);
      expect(w.lossReason, LossReason.shutdown);
    });

    test('банкротство после льготных тиков', () {
      final w = generateRun(seed: 3, difficulty: Difficulty.architect);
      for (var i = 0; i <= w.params.bankruptcyGraceTicks + 1 && w.isAlive; i++) {
        w.res.money = -100000;
        advanceTick(w);
      }
      expect(w.lossReason, LossReason.bankrupt);
    });

    test('решения в долгу не съедают льготные дни', () {
      final w = generateRun(seed: 3, difficulty: Difficulty.singularity);
      w.res.money = -100000;
      for (var i = 0; i < 10; i++) {
        checkLossConditions(w); // как десять решений за один день
      }
      expect(w.isAlive, isTrue);
      expect(w.negativeMoneyTicks, 0);
    });

    test('провал цели эпохи по сроку', () {
      final w = generateRun(seed: 3, difficulty: Difficulty.engineer);
      w.goal = EraGoal(templateId: 'garage_agents', startTick: 0, deadlineTick: 2);
      runTicks(w, 5);
      expect(w.lossReason, LossReason.eraFailed);
    });

    test('после проигрыша действия не работают', () {
      final w = generateRun(seed: 3, difficulty: Difficulty.engineer);
      w.rubilnik = 100;
      checkLossConditions(w);
      expect(hireAgent(w, AgentClass.hacker, 'X').ok, isFalse);
      final tick = w.tick;
      advanceTick(w);
      expect(w.tick, tick);
    });
  });

  group('Расписание', () {
    const daily = PlaySchedule([
      PlayWindow(weekdays: {1, 2, 3, 4, 5, 6, 7}, startMinute: 18 * 60, endMinute: 20 * 60),
    ]);

    test('считаются только минуты внутри окна', () {
      final from = DateTime(2026, 12, 3, 17, 0);
      expect(daily.activeMinutesBetween(from, DateTime(2026, 12, 3, 21, 0)), 120);
      expect(daily.activeMinutesBetween(from, DateTime(2026, 12, 3, 18, 30)), 30);
      expect(daily.activeMinutesBetween(DateTime(2026, 12, 3, 21), DateTime(2026, 12, 4, 17)), 0);
      expect(daily.activeMinutesBetween(from, DateTime(2026, 12, 6, 17, 0)), 360);
    });

    test('будни и выходные', () {
      const weekdays = PlaySchedule([
        PlayWindow(weekdays: {1, 2, 3, 4, 5}, startMinute: 0, endMinute: 60),
      ]);
      // 2026-12-05 — суббота, 2026-12-07 — понедельник
      expect(weekdays.activeMinutesBetween(DateTime(2026, 12, 5), DateTime(2026, 12, 7)), 0);
      expect(weekdays.activeMinutesBetween(DateTime(2026, 12, 5), DateTime(2026, 12, 7, 2)), 60);
    });

    test('ближайшее окно и добавление активных минут', () {
      final t = DateTime(2026, 12, 3, 12, 0);
      expect(daily.nextActiveStart(t), DateTime(2026, 12, 3, 18, 0));
      expect(daily.addActiveMinutes(t, 30), DateTime(2026, 12, 3, 18, 30));
      expect(daily.addActiveMinutes(t, 150), DateTime(2026, 12, 4, 18, 30));
    });

    test('мир тикает только в окнах', () {
      final w = generateRun(
          seed: 11,
          difficulty: Difficulty.engineer,
          nowMs: DateTime(2026, 12, 3, 9).millisecondsSinceEpoch);
      // утро → вечер до окна: ни одного тика
      var r = syncWorld(w, daily, DateTime(2026, 12, 3, 17, 59));
      expect(r.ticks, 0);
      // через всё окно: 120 мин / 8 мин = 15 тиков
      r = syncWorld(w, daily, DateTime(2026, 12, 3, 23));
      expect(r.ticks, 120 ~/ w.params.tickMinutes);
    });

    test('просроченное решение принимается по умолчанию', () {
      final w = generateRun(
          seed: 12,
          difficulty: Difficulty.singularity,
          nowMs: DateTime(2026, 12, 3, 18).millisecondsSinceEpoch);
      final e = testEvent(w, defaultChoice: 0);
      enqueueEvent(w, e);
      final r = syncWorld(w, daily, DateTime(2026, 12, 3, 18, 10));
      expect(r.timedOut, 1);
      expect(w.pending, isEmpty);
      expect(w.log.any((l) => l.text.contains('Вы не успели')), isTrue);
    });

    test('вне окна дедлайн не идёт', () {
      final w = generateRun(
          seed: 13,
          difficulty: Difficulty.singularity,
          nowMs: DateTime(2026, 12, 3, 21).millisecondsSinceEpoch);
      enqueueEvent(w, testEvent(w));
      syncWorld(w, daily, DateTime(2026, 12, 4, 17));
      expect(w.pending, hasLength(1));
    });
  });

  group('Новости', () {
    test('новость применяется один раз', () {
      final w = generateRun(seed: 21, difficulty: Difficulty.engineer);
      const n = NewsItem(
          id: 'n1',
          headline: 'Глава ракетной компании написал, что ИИ опасен',
          date: '2026-12-03',
          effects: {'public_trust_ai': -8, 'money': 1000});
      final trust = w.globals.publicTrustAi;
      expect(applyNews(w, n), isTrue);
      expect(applyNews(w, n), isFalse);
      expect(w.globals.publicTrustAi, closeTo((trust - 8).clamp(0, 100), 1e-9));
      // новости не трогают ресурсы игрока напрямую
      expect(w.log.last.kind, LogKind.news);
    });
  });
}
