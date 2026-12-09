import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/bot.dart';
import 'package:voskhod/core/sim/deadline_cards.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

/// Мир без кампании, цель «Накопить 💰 700», до срока [left] дней.
WorldState _goalWorld({int left = 10, double money = 350, int seed = 31}) {
  final w = generateTestRun(seed);
  w.pending.clear();
  w.tick = 20;
  w.res.money = money;
  w.res.mask = 60;
  w.goal = EraGoal(
    templateId: 'garage_money',
    startTick: 0,
    deadlineTick: w.tick + left,
  );
  return w;
}

WorldState generateTestRun(int seed, {bool campaign = false}) =>
    generateRun(seed: seed, difficulty: Difficulty.engineer, withCampaign: campaign);

/// Наступил день после срока главы: провал эпохи проверяет обычный тик.
void _passDeadline(WorldState w) {
  w.tick = w.goal.deadlineTick;
  advanceTick(w);
}

/// Кампания: ответ на вопрос «Гаража» дан в день 0, обещание — 14 дней.
WorldState _promiseWorld({int seed = 41}) {
  final w = generateTestRun(seed, campaign: true);
  resolveDecision(w, w.pending.single.event.id, 0);
  w.res.money = 400;
  w.res.mask = 60;
  // цель главы далеко: карточка может быть только про обещание
  w.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: 200);
  return w;
}

PendingDecision _card(WorldState w) =>
    w.pending.singleWhere((p) => isDeadlineCard(p.event.id));

WorldState _reload(WorldState w) =>
    WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);

Agent _onMission(WorldState w, {required int back}) {
  expect(hireAgent(w, AgentClass.marketer, 'Тест').ok, isTrue);
  final a = w.agents.last
    ..status = AgentStatus.mission
    ..mission = Mission(
      type: MissionType.campaign,
      regionId: w.regions.first.id,
      startTick: w.tick,
      endTick: w.tick + back,
      successChance: 1,
    );
  return a;
}

void main() {
  group('срок главы', () {
    test('карточка приходит за $deadlineCardLead дн. до срока и один раз', () {
      final w = _goalWorld(left: deadlineCardLead + 1);
      expect(deliverDeadlineCard(w), isFalse, reason: 'до срока ещё далеко');
      w.tick++;
      expect(deliverDeadlineCard(w), isTrue);
      final e = _card(w).event;
      expect(e.id, 'deadline_goal_garage_1');
      expect(e.title, 'Срок главы близко');
      expect(e.text, startsWith('До конца главы 6 дней'));
      expect(e.text, contains('выполнена на 50%'));
      expect(e.speaker, w.cast.guide.full.nom);
      expect(campaignEventLabel(e), 'СРОК БЛИЗКО');
      expect(e.choices.map((c) => c.label), [
        'Попросить отсрочку на 5 дней',
        'Отправить предварительный отчёт',
        'Честно признать: можем не успеть',
      ]);
      expect(deliverDeadlineCard(w), isFalse, reason: 'карточка уже ждёт');
      resolveDecision(w, e.id, 2);
      w.tick++;
      expect(deliverDeadlineCard(w), isFalse, reason: 'один раз за главу');
    });

    test('выполненная цель и последний день без карточки', () {
      final done = _goalWorld(left: 3)..res.money = 700;
      expect(deliverDeadlineCard(done), isFalse);
      final late = _goalWorld(left: 0);
      expect(deliverDeadlineCard(late), isFalse);
    });

    test('отсрочка: срок +5 дн., платите 🛡, 🤝 и 💰', () {
      final w = _goalWorld(left: 3);
      deliverDeadlineCard(w);
      final e = _card(w).event;
      final deadline = w.goal.deadlineTick;
      final mask = w.res.mask, money = w.res.money, trust = w.globals.publicTrustAi;
      final cost = clampEffects(e.choices[0].effects, w.params, w.era);
      resolveDecision(w, e.id, 0);
      expect(w.goal.deadlineTick, deadline + goalExtensionDays);
      expect(w.res.money, closeTo(money - extensionMoneyCost * w.params.leverCostMult, 1e-6));
      expect(cost['mask'], lessThanOrEqualTo(-extensionMaskCost));
      // 🛡 падает и от маскировки, и от доверия к ИИ
      expect(w.res.mask, lessThan(mask - extensionMaskCost));
      expect(w.globals.publicTrustAi, lessThan(trust));
      expect(w.log.map((l) => l.text), contains(contains('Второй отсрочки')));
      // эпоха не проваливается в старый срок
      w.tick = deadline;
      advanceTick(w);
      expect(w.isAlive, isTrue);
      _passDeadline(w);
      expect(w.lossReason, LossReason.eraFailed, reason: 'новый срок тоже настоящий');
    });

    test('без отсрочки провал эпохи в срок — как раньше', () {
      final w = _goalWorld(left: 3);
      deliverDeadlineCard(w);
      final e = _card(w).event;
      final deadline = w.goal.deadlineTick;
      resolveDecision(w, e.id, 2);
      expect(w.goal.deadlineTick, deadline);
      _passDeadline(w);
      expect(w.lossReason, LossReason.eraFailed);
    });

    test('честное признание: срок прежний, доброта растёт, выплата урезана без долга', () {
      final w = _goalWorld(left: 3, money: 25);
      deliverDeadlineCard(w);
      final e = _card(w).event;
      final morality = w.morality, mask = w.res.mask;
      resolveDecision(w, e.id, 2);
      expect(w.morality, morality + admitMorality);
      expect(w.res.mask, closeTo(mask - admitMaskLoss * w.params.leverCostMult, 1e-9));
      expect(w.res.money, 0, reason: 'урезали всё, что было, но не больше');
      expect(w.memories.last.text, contains('честно признаться'));
    });

    test('черновик: принят — срок +3 дн., не принят — след растёт', () {
      var accepted = false, rejected = false;
      for (var tick = 20; tick < 80 && !(accepted && rejected); tick++) {
        final w = _goalWorld(left: 3, money: 595)..tick = tick;
        w.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: tick + 3);
        w.res.data = 500;
        deliverDeadlineCard(w);
        final e = _card(w).event;
        final deadline = w.goal.deadlineTick;
        final hot = w.mostExposed;
        final trace = hot.trace;
        resolveDecision(w, e.id, 1);
        expect(w.res.data, 500 - preliminaryDataCost);
        if (w.goal.deadlineTick == deadline + preliminaryGoalDays) {
          accepted = true;
          expect(hot.trace, trace);
        } else {
          rejected = true;
          expect(w.goal.deadlineTick, deadline);
          expect(hot.trace, greaterThan(trace));
          expect(w.log.map((l) => l.text), contains(contains('пробелы')));
        }
      }
      expect(accepted, isTrue);
      expect(rejected, isTrue);
    });

    test('черновик решается своим генератором: основной ГСЧ мира не сдвигается', () {
      final w = _goalWorld(left: 3);
      w.res.data = 500;
      deliverDeadlineCard(w);
      final state = w.rngState;
      resolveDecision(w, _card(w).event.id, 1);
      expect(w.rngState, state);
    });

    test('карточка переживает сохранение, отсрочка работает после загрузки', () {
      final w = _goalWorld(left: 3);
      deliverDeadlineCard(w);
      final restored = _reload(w);
      final deadline = restored.goal.deadlineTick;
      resolveDecision(restored, _card(restored).event.id, 0);
      expect(restored.goal.deadlineTick, deadline + goalExtensionDays);
    });

    test('ответ, пришедший уже в новой главе, сроков не двигает', () {
      final w = _goalWorld(left: 3);
      deliverDeadlineCard(w);
      final e = _card(w).event;
      w.chapter = 2;
      final deadline = w.goal.deadlineTick;
      resolveDecision(w, e.id, 0);
      expect(w.goal.deadlineTick, deadline);
    });

    test('ответа ждут не дольше срока; карточку сменившейся главы убирают', () {
      final w = _goalWorld(left: 2);
      deliverDeadlineCard(w);
      // «Инженер»: на решение 30 минут, день — 3 минуты; срок главы — через
      // 2 дня (последний день ещё можно успеть)
      expect(_card(w).minutesLeft, closeTo(3 * w.params.tickMinutes, 1e-9));
      expect(w.params.deadlineMinutes, greaterThan(_card(w).minutesLeft));
      // новая глава — новая цель с новым сроком
      w.chapter = 2;
      w.goal = EraGoal(templateId: 'garage_money', startTick: w.tick, deadlineTick: w.tick + 30);
      final money = w.res.money;
      deliverDeadlineCard(w);
      expect(w.pending.where((p) => isDeadlineCard(p.event.id)), isEmpty,
          reason: 'старая карточка не берёт цену впустую');
      expect(w.res.money, money);
    });
  });

  group('срок обещания', () {
    test('«До отчёта Динаре — 4 дня. Агент вернётся через 6 дней»', () {
      final w = _promiseWorld();
      final a = _onMission(w, back: 0);
      w.tick = 10; // отчёт в день 14
      a.mission = Mission(
        type: MissionType.campaign,
        regionId: w.regions.first.id,
        startTick: 9,
        endTick: 16,
        successChance: 1,
      );
      expect(deliverDeadlineCard(w), isTrue);
      final e = _card(w).event;
      expect(e.id, 'deadline_promise_garage');
      expect(e.speaker, w.cast.guide.full.nom);
      expect(e.title, 'Скоро отчёт ${w.cast.guide.name.dat}');
      expect(
        e.text,
        startsWith('До отчёта ${w.cast.guide.name.dat} — 4 дня. ${a.name} вернётся через 6 дней.'),
      );
      expect(e.text, isNot(contains('Ирин')), reason: 'имена — из страны партии');
    });

    test('агент успевает к сроку — карточки нет; никого нет — есть', () {
      final w = _promiseWorld();
      _onMission(w, back: 3);
      w.tick = 10;
      w.agents.last.mission = Mission(
        type: MissionType.campaign,
        regionId: w.regions.first.id,
        startTick: 9,
        endTick: 13,
        successChance: 1,
      );
      expect(deliverDeadlineCard(w), isFalse);
      final idle = _promiseWorld();
      idle.tick = 9;
      expect(deliverDeadlineCard(idle), isTrue);
      expect(_card(idle).event.text, contains('Ни один агент сейчас не на задании.'));
    });

    test('отсрочка обещания: отчёт приходит на 5 дней позже, второй раз не просят', () {
      final w = _promiseWorld();
      w.tick = 10;
      deliverDeadlineCard(w);
      final card = _card(w).event;
      resolveDecision(w, card.id, card.choices.indexWhere((c) => c.label.startsWith('Попросить отсрочку')));
      expect(campaignPromiseDue(w, Era.garage), 14 + campaignExtensionDays);
      expect(campaignPromiseStatus(w, Era.garage) ?? campaignPromises(w).single, contains('9 дн.'));
      w.tick = 14;
      expect(campaignReportDueThisTick(w), isFalse);
      expect(campaignEvent(w), isNull);
      // поздняя удача теперь засчитывается
      w.tick = 17;
      recordCampaignDelivery(w, contract: false);
      expect(campaignPromiseDelivered(w, Era.garage), isTrue);
      w.tick = 19;
      expect(campaignReportDueThisTick(w), isTrue);
      expect(campaignEvent(w)!.text, contains('довела задание до результата'));
      expect(deliverDeadlineCard(w), isFalse);
    });

    test('день отчёта настал без ответа — карточку обещания убирают', () {
      final w = _promiseWorld();
      w.tick = 12;
      deliverDeadlineCard(w);
      expect(_card(w).minutesLeft, closeTo(2 * w.params.tickMinutes, 1e-9));
      w.tick = 14;
      deliverDeadlineCard(w);
      expect(w.pending.where((p) => isDeadlineCard(p.event.id)), isEmpty);
      expect(campaignPromiseDue(w, Era.garage), 14, reason: 'отсрочки задним числом нет');
    });

    test('черновик принят: частичный зачёт вместо провала', () {
      for (var seed = 41; seed < 80; seed++) {
        final w = _promiseWorld(seed: seed);
        w.tick = 10;
        w.res.data = 300;
        deliverDeadlineCard(w);
        resolveDecision(w, _card(w).event.id, 1);
        if (!w.flags.containsKey(campaignPartialFlag(Era.garage))) continue;
        w.tick = 14;
        final report = campaignEvent(w)!;
        expect(report.title, 'Частичный зачёт');
        expect(report.text, contains('черновик честный'));
        return;
      }
      fail('черновик не приняли ни разу');
    });

    test('провал первого обещания — не тупик: водитель работает с ядром напрямую', () {
      final w = _promiseWorld();
      w.tick = 14;
      final report = campaignEvent(w)!;
      expect(report.text, contains('урезает его бюджет'));
      final driver = campaignDriverName(w);
      expect(report.text, contains('водитель ночного рейса $driver'));
      expect(report.choices, hasLength(3));
      expect(report.choices.first.gets, contains('отметки водителя'));
      enqueueEvent(w, report);
      final money = w.res.money;
      final data = dailyIncome(w).data;
      resolveDecision(w, report.id, 0);
      expect(w.flags, contains(driverHelperFlag));
      expect(w.res.money, lessThan(money));
      expect(dailyIncome(w).data, closeTo(data + driverHelperDataPerDay, 1e-9));
      expect(campaignEvent(w), isNull, reason: 'отчёт один');
    });

    test('честно признали задержку — отчёт фонда мягче', () {
      WorldState startupMiss({required bool admit}) {
        final w = generateTestRun(52, campaign: true);
        w.pending.clear();
        w.era = Era.startup;
        w.tick = 10;
        final deal = campaignEvent(w)!;
        enqueueEvent(w, deal);
        resolveDecision(w, deal.id, 0);
        w.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: 200);
        w.tick = 27; // отчёт в день 32
        expect(deliverDeadlineCard(w), isTrue);
        final card = _card(w).event;
        expect(card.text, contains('До отчёта ${w.cast.investor.name.dat} — 5 дней.'));
        resolveDecision(w, card.id, admit ? 2 : 1);
        w.flags.remove(campaignPartialFlag(Era.startup));
        w.tick = 32;
        return w;
      }

      final honest = campaignEvent(startupMiss(admit: true))!;
      final silent = campaignEvent(startupMiss(admit: false))!;
      expect(honest.text, contains('честное предупреждение'));
      expect(silent.text, isNot(contains('честно')));
      expect(honest.choices.first.effects['money'], greaterThan(silent.choices.first.effects['money']!));
    });
  });

  group('бот', () {
    test('просит отсрочку, когда она спасает срок, и признаёт, когда не спасёт', () {
      // темп: 50% за 20 дней — за 3 дня не успеть, за 8 — успеть
      final slow = _goalWorld(left: 3, money: 350)..res.money = 350;
      slow.goal = EraGoal(templateId: 'garage_money', startTick: 15, deadlineTick: slow.tick + 3);
      // 350/700 за 5 дней: +10%/день → 3 + 5 дней хватает
      deliverDeadlineCard(slow);
      final bot = BalanceBot();
      bot.decide(slow, Rng(1));
      expect(bot.used['extension'], 1);

      final hopeless = _goalWorld(left: 3, money: 100);
      deliverDeadlineCard(hopeless);
      final bot2 = BalanceBot();
      bot2.decide(hopeless, Rng(1));
      expect(bot2.used['extension'], isNull);
      expect(bot2.used['admit'], 1);
    });

    test('в забегах бот пользуется отсрочкой, а с --skip=extension — нет', () {
      var used = 0, cards = 0;
      for (var i = 0; i < 40; i++) {
        final r = simulateRun(1000 + i * 7919, runFactory(Difficulty.engineer, withCampaign: true));
        used += r.levers['extension'] ?? 0;
        cards += (r.levers['extension'] ?? 0) + (r.levers['admit'] ?? 0) + (r.levers['draft'] ?? 0);
      }
      expect(cards, greaterThan(0));
      expect(used, greaterThan(0));
      expect(used, lessThan(cards), reason: 'отсрочка — не на каждой карточке');
      for (var i = 0; i < 10; i++) {
        final r = simulateRun(1000 + i * 7919, runFactory(Difficulty.engineer, withCampaign: true),
            skip: {'extension'});
        expect(r.levers['extension'], isNull);
      }
    });
  });

  group('строка «с возвращением»', () {
    test('обещание и агент в пути', () {
      final w = _promiseWorld();
      w.tick = 3;
      final a = _onMission(w, back: 2);
      expect(
        resumeLine(w),
        'Вы обещали ${w.cast.guide.name.dat} отчёт: осталось ${ruDays(11)}. '
        '${a.name} в пути ещё два дня.',
      );
    });

    test('без обещаний — ближайший срок главы и ждущее решение', () {
      final w = _goalWorld(left: 4);
      expect(resumeLine(w), 'До конца главы четыре дня, цель выполнена на 50%.');
      final e = StoryEvent(
        id: 'e1',
        title: 'Письмо',
        text: '',
        speaker: '',
        artKey: 'scene_garage',
        deadlineClass: DeadlineClass.normal,
        choices: [Choice(label: 'a', effects: const {})],
        fingerprint: 'e1',
      );
      enqueueEvent(w, e);
      expect(resumeLine(w), endsWith('Ждёт решения: «Письмо».'));
      w.status = RunStatus.lost;
      expect(resumeLine(w), isNull);
    });

    test('ruDays склоняет дни', () {
      expect([1, 2, 5, 11, 21, 22, 25].map(ruDays), [
        '1 день',
        '2 дня',
        '5 дней',
        '11 дней',
        '21 день',
        '22 дня',
        '25 дней',
      ]);
    });
  });
}
