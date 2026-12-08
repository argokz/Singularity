import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/content/fallback_events.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/content/endings.dart';
import 'package:voskhod/core/content/world_content.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/contracts.dart';
import 'package:voskhod/core/sim/missions.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';
import 'package:voskhod/game/notification_forecast.dart';

void main() {
  test('первое решение меняет следующую сцену, включая загрузку', () {
    final w = generateRun(seed: 6, difficulty: Difficulty.engineer);
    w.flags[campaignFlag] = w.tick;
    final first = nextStoryEvent(w, FallbackEvents.parse('[]'), {});
    expect(first.title, 'Договор на салфетке');

    enqueueEvent(w, first);
    expect(campaignEvent(w), isNull);
    resolveDecision(w, first.id, 0);
    expect(awaitingCampaignDecision(w), isFalse);
    expect(w.echoes.single.summary, contains('исправления жителей'));

    final restored = WorldState.fromJson(
      jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>,
    )..era = Era.startup;
    final followup = campaignEvent(restored)!;
    expect(followup.text, contains('которые проверяли пилот'));
    expect(campaignEvent(w), isNull);
  });

  test('переход требует стратегической цели и сюжетного решения', () {
    final w = generateRun(seed: 7, difficulty: Difficulty.engineer);
    w.flags[campaignFlag] = 0;
    w.goal = EraGoal(
      templateId: 'garage_money',
      startTick: 0,
      deadlineTick: 30,
    );
    w.res.money = 700;
    w.chapter = chaptersInEra(Era.garage); // последняя глава «Гаража»
    w.goalHold = holdDaysFor(Era.garage) - 1; // цель уже удерживается
    advanceTick(w);
    expect(w.era, Era.garage);
    final event = campaignEvent(w)!;
    enqueueEvent(w, event);
    resolveDecision(w, event.id, 0, timedOut: true);
    expect(w.flags, contains('campaign_pilot_exclusive'));
    advanceTick(w);
    expect(w.era, Era.startup);
    expect(w.nextEventTick, lessThanOrEqualTo(w.tick + 1));
  });

  test('отчёт Ирины учитывает результат к сроку и не выдаётся дважды', () {
    final w = generateRun(
      seed: 10,
      difficulty: Difficulty.engineer,
      withCampaign: true,
    );
    resolveDecision(w, w.pending.single.event.id, 0);
    // обещание записано словами: статус стоит под ним, а не отдельной строкой
    expect(campaignPromises(w), isEmpty);
    expect(campaignPromiseStatus(w, Era.garage), contains('до отчёта 14 дн.'));
    expect(hireAgent(w, AgentClass.marketer, 'Тест').ok, isTrue);
    final agent = w.agents.single;
    agent.mission = Mission(
      type: MissionType.campaign,
      regionId: w.regions.first.id,
      startTick: 0,
      endTick: 2,
      successChance: 1,
    );
    w.tick = 2;
    resolveMission(w, agent, Rng(42));
    final restored = WorldState.fromJson(
      jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>,
    )..tick = 14;
    expect(campaignReportDueThisTick(restored), isTrue);
    final report = campaignEvent(restored)!;
    expect(report.text, contains('довела задание до результата'));
    enqueueEvent(restored, report);
    expect(campaignEvent(restored), isNull);
    resolveDecision(restored, report.id, 0);
    expect(campaignEvent(restored), isNull);
    expect(campaignPromises(restored), isEmpty);
  });

  test('поздний результат не меняет отчёт об обязательстве', () {
    final w = generateRun(
      seed: 11,
      difficulty: Difficulty.engineer,
      withCampaign: true,
    );
    resolveDecision(w, w.pending.single.event.id, 0);
    w.tick = 15;
    recordCampaignDelivery(w, contract: false);
    expect(campaignEvent(w)!.text, contains('нет ни одного'));
  });

  test('выплата по контракту попадает в отчёт Марка', () {
    final w = generateRun(
      seed: 12,
      difficulty: Difficulty.engineer,
      withCampaign: true,
    );
    w.pending.clear();
    w.era = Era.startup;
    w.tick = 10;
    final deal = campaignEvent(w)!;
    enqueueEvent(w, deal);
    resolveDecision(w, deal.id, 0);
    w.contract = CampaignContract(
      kind: ContractKind.data,
      regionId: '',
      deadline: 17,
      baseline: w.res.data,
      target: 10,
      reward: 30,
    );
    w.res.data += 10;
    w.tick = 16;
    updateContract(w);
    w.tick = 32; // отчёт Марка — через 22 дня после решения
    expect(campaignEvent(w)!.text, contains('контракт выполнен'));
  });

  test('хартия задаёт финал, пока характер ядра не сложился', () {
    final start = generateRun(seed: 8, difficulty: Difficulty.intern);
    start.flags[campaignFlag] = 0;
    start.era = Era.singularity;
    for (final (choice, expected) in [
      (0, 'guardian'),
      (1, 'technocrat'),
      (2, 'emperor'),
    ]) {
      final w = WorldState.fromJson(
        jsonDecode(jsonEncode(start.toJson())) as Map<String, dynamic>,
      );
      final event = campaignEvent(w)!;
      enqueueEvent(w, event);
      resolveDecision(w, event.id, choice);
      // характер ядра не сложился: финал следует решению игрока
      for (final h in Habit.values) {
        w.habits[h] = 0;
      }
      w.status = RunStatus.won;
      expect(resolveEnding(w)!.id, expected);
      // а у выросшего, но равновесного ядра — «Технократ» при любой хартии
      for (final h in Habit.values) {
        w.habits[h] = 35;
      }
      expect(resolveEnding(w)!.id, 'technocrat');
    }
  });

  test('обещание Ирины выполнимо: задание длится меньше срока', () {
    final w = generateRun(seed: 21, difficulty: Difficulty.engineer, withCampaign: true);
    resolveDecision(w, w.pending.single.event.id, 0);
    final longest = missionInfos.values.map((m) => m.duration).reduce(max);
    // нанять агента в тот же день и дождаться самого долгого задания
    expect(longest + 1, lessThan(14));
  });

  test('пока Марк ждёт контракт, захват региона не предлагается', () {
    final w = generateRun(seed: 22, difficulty: Difficulty.engineer, withCampaign: true);
    w.pending.clear();
    w.era = Era.startup;
    w.tick = 10;
    final deal = campaignEvent(w)!;
    enqueueEvent(w, deal);
    resolveDecision(w, deal.id, 0);
    for (var slot = 0; slot < 2; slot++) {
      w.tick = 20 + slot * 20;
      w.lastContractSlot = -1;
      final offer = contractOffer(w);
      if (offer != null && w.tick <= 32) expect(offer.kind, isNot(ContractKind.foothold));
    }
  });
}

