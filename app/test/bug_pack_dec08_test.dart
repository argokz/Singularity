
import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/activities/night_route.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/content/world_content.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/core_memory.dart';
import 'package:voskhod/core/sim/core_proposals.dart';
import 'package:voskhod/core/sim/deadline_cards.dart';
import 'package:voskhod/core/sim/run_generator.dart';

// Пакет багов по плейтестам 8 декабря (docs/PLAYTEST-2026-12-08.md и
// разбор второго плейтеста).

WorldState _promiseWorld({int seed = 41}) {
  final w = generateRun(seed: seed, difficulty: Difficulty.engineer, withCampaign: true);
  resolveDecision(w, w.pending.single.event.id, 0);
  w.res.money = 400;
  w.res.mask = 60;
  w.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: 200);
  return w;
}

void main() {
  group('карточка срока: «Успею: отправлю агента сегодня»', () {
    test('есть свободный агент и задание успевает — первый вариант бесплатный', () {
      final w = _promiseWorld();
      expect(hireAgent(w, AgentClass.marketer, 'Тест').ok, isTrue);
      w.tick = campaignPromiseDue(w, Era.garage)! - deadlineCardLead;
      expect(deliverDeadlineCard(w), isTrue);
      final e = w.pending.singleWhere((p) => isDeadlineCard(p.event.id)).event;
      expect(e.choices.first.label, 'Успею: отправлю агента сегодня');
      expect(e.choices.first.effects, isEmpty);
      // по таймауту — как раньше, честное признание, а не бесплатный вариант
      expect(e.choices[e.defaultChoice].label, 'Честно признать задержку');
      final mask = w.res.mask, money = w.res.money;
      resolveDecision(w, e.id, 0);
      expect(w.res.mask, mask);
      expect(w.res.money, money);
      expect(campaignPromiseDue(w, Era.garage), w.tick + deadlineCardLead, reason: 'срок прежний');
      expect(w.log.any((l) => l.text.contains('вкладке «Агенты»')), isTrue);
    });

    test('задание уже не успевает или агентов нет — варианта нет', () {
      final w = _promiseWorld();
      w.tick = campaignPromiseDue(w, Era.garage)! - deadlineCardLead;
      deliverDeadlineCard(w);
      final e = w.pending.singleWhere((p) => isDeadlineCard(p.event.id)).event;
      expect(e.choices.first.label, startsWith('Попросить отсрочку'));
      expect(agentWhoCanStillMakeIt(w, 3), isNull);
      expect(hireAgent(w, AgentClass.marketer, 'Тест').ok, isTrue);
      expect(agentWhoCanStillMakeIt(w, 3), isNull, reason: 'самое короткое задание — 6 дней');
      expect(agentWhoCanStillMakeIt(w, 6), isNotNull);
    });
  });

  test('предложение про ночной рейс — после «Дела агента», а не на 5-й день', () {
    final w = _promiseWorld();
    w.flags[nightRouteSolved] = 0;
    remember(w, MemoryKind.puzzle, 'Ночной маршрут собран: последний автобус в 22:25', refs: ['route']);
    w.tick = 5;
    expect(coreProposalDue(w), isNot(CoreProposalKind.nightRoute));
    // без «Дела агента» — только с 20-го дня
    w.tick = nightRouteProposalFallbackDay + 10;
    expect(coreProposalDue(w), CoreProposalKind.nightRoute);
  });

  test('местные водители: в Осаке нет «Тамары Ильиничны»', () {
    for (final c in countries) {
      final names = [...driverNamesFor(c.id, Gender.f), ...driverNamesFor(c.id, Gender.m)];
      expect(names.length, greaterThanOrEqualTo(4), reason: c.id);
      for (final m in c.cast.all) {
        expect(names, isNot(contains(m.full.nom)), reason: '${c.id}: водитель не совпадает с героем');
      }
    }
    final jp = generateRun(seed: 3, difficulty: Difficulty.engineer, withCampaign: true, country: 'jp');
    final driver = campaignDriverName(jp);
    expect([...driverNamesFor('jp', Gender.f), ...driverNamesFor('jp', Gender.m)], contains(driver));
    expect(driver, isNot(contains('Ильинична')));
  });

  test('цель выполнена — сразу видно «держите», даже на паузе до следующего дня', () {
    final w = generateRun(seed: 7, difficulty: Difficulty.engineer);
    w.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: 40);
    expect(goalDetail(w), isNot(contains('держите')));
    w.res.money = 1e6;
    expect(goalDetail(w), 'держите: 0/${holdDaysFor(Era.garage)} дн.');
  });
}
