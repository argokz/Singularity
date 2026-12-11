import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/l10n.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/core_proposals.dart';
import 'package:voskhod/core/sim/last_bus.dart';
import 'package:voskhod/core/sim/run_generator.dart';

/// Кампания в «Стартапе», глава идёт [day] дней.
WorldState startup({int day = lastBusDay}) {
  final w = generateRun(seed: 41, difficulty: Difficulty.engineer, withCampaign: true)
    ..era = Era.startup;
  w.pending.clear();
  w.flags[campaignFlag] = 0;
  w.goal = EraGoal(templateId: w.goal.templateId, startTick: 10, deadlineTick: 60, param: w.goal.param);
  w.tick = 10 + day;
  return w;
}

void settleDispute(WorldState w, ProposalStatus status, {ProposalCheck check = ProposalCheck.none}) {
  w.proposals.add(CoreProposal(
    kind: CoreProposalKind.nightRoute.name,
    tick: 3,
    facts: const [],
    status: status,
    check: check,
    resolvedTick: 4,
  ));
}

void main() {
  group('когда ломается автобус', () {
    test('кампания, «Стартап», четвёртый день главы — один раз', () {
      expect(lastBusDue(startup(day: lastBusDay - 1)), isFalse);
      final w = startup();
      expect(lastBusDue(w), isTrue);
      deliverLastBusStory(w);
      expect(w.pending.single.event.id, lastBusEventId);
      w.pending.clear();
      w.tick += 5;
      deliverLastBusStory(w);
      expect(w.pending, isEmpty, reason: 'сцена — одна за партию');
    });

    test('без кампании и в другой эпохе сцены нет', () {
      expect(lastBusDue(startup()..flags.remove(campaignFlag)), isFalse);
      expect(lastBusDue(startup()..era = Era.garage), isFalse);
    });
  });

  group('правило ядра — из спора о ночном рейсе', () {
    test('рейс оставили — ядро отдаёт машину смене', () {
      final w = startup();
      settleDispute(w, ProposalStatus.accepted);
      expect(lastBusRule(w).toShift, isTrue);
      expect(lastBusRule(w).rule, contains('не отменяют'));
    });

    test('запросили ведомость — ядро считает людей', () {
      final w = startup();
      settleDispute(w, ProposalStatus.accepted, check: ProposalCheck.confirmed);
      expect(lastBusRule(w).toShift, isFalse);
      expect(lastBusRule(w).rule, contains('данные'));
    });

    test('спора не было — решает характер ядра', () {
      final w = startup()..habits[Habit.care] = 40;
      expect(dominantHabit(w), Habit.care);
      expect(lastBusRule(w).toShift, isTrue);
    });
  });

  test('решение ядра: его правило на кнопке, маршрут на карте, память, ответ наутро', () {
    final w = startup();
    settleDispute(w, ProposalStatus.accepted);
    deliverLastBusStory(w);
    final e = w.pending.single.event;
    expect(e.choices, hasLength(3));
    expect(e.defaultChoice, 2, reason: 'не успели — решает ядро');
    expect(e.choices[2].gets, contains(lastBusRule(w).rule));
    final routes = w.routes.length;
    resolveDecision(w, e.id, 2);
    expect(w.flags.containsKey(lastBusCoreFlag), isTrue);
    expect(w.flags.containsKey(lastBusShiftFlag), isTrue);
    expect(w.routes, hasLength(routes + 1));
    expect(w.routes.last.title, 'Рейс ночной смены');
    expect(w.memories.last.text, contains('доверили мне'));
    expect(w.memories.last.refs, isNot(contains('route')), reason: 'спор о рейсе не берёт эту память');

    // в тот же день ответа нет, наутро — есть
    deliverLastBusStory(w);
    expect(w.pending, isEmpty);
    w.tick++;
    deliverLastBusStory(w);
    final reply = w.pending.single.event;
    expect(reply.id, lastBusReplyId);
    expect(reply.text, contains('${lastBusShiftRiders(w)}'));
    expect(reply.text, contains('решало ядро'));

    // всё переживает сохранение
    final back = WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);
    expect(back.routes.last.title, 'Рейс ночной смены');
  });

  group('правило фиксируется при выдаче сцены', () {
    // хитрость 29, амбиции 24: после эффектов выбора ведущая привычка меняется
    WorldState cunning() => startup()
      ..habits[Habit.cunning] = 29
      ..habits[Habit.ambition] = 24
      ..habits[Habit.care] = 0;

    test('кнопка и память называют одно и то же правило', () {
      final w = cunning();
      expect(dominantHabit(w), Habit.cunning);
      deliverLastBusStory(w);
      final e = w.pending.single.event;
      expect(e.choices[2].gets, contains('меньше шума'));
      resolveDecision(w, e.id, 2);
      expect(dominantHabit(w), isNot(Habit.cunning), reason: 'сценарий бага: характер сменился после выбора');
      final memory = w.memories.lastWhere((m) => m.refs.contains('last_bus'));
      expect(memory.text, contains('меньше шума'));
      expect(lastBusRule(w).rule, contains('меньше шума'));
    });

    test('правило переживает сохранение и смену характера до решения', () {
      final w = cunning();
      deliverLastBusStory(w);
      final back = WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);
      back.habits[Habit.care] = 60;
      expect(lastBusRule(back).rule, contains('меньше шума'));
      resolveDecision(back, lastBusEventId, 2);
      expect(back.flags.containsKey(lastBusStationFlag), isTrue);
      expect(back.memories.lastWhere((m) => m.refs.contains('last_bus')).text, contains('меньше шума'));
    });

    test('старое сохранение без записи правила берёт его с кнопки', () {
      final w = cunning();
      deliverLastBusStory(w);
      w.flags.remove(lastBusRuleFlag);
      w.habits[Habit.care] = 60;
      resolveDecision(w, lastBusEventId, 2);
      expect(w.memories.lastWhere((m) => m.refs.contains('last_bus')).text, contains('меньше шума'));
    });

    test('старое решение из английской карточки восстанавливает ID на русском', () {
      final w = cunning();
      addTearDown(() => L.lang = Lang.ru);
      L.lang = Lang.en;
      deliverLastBusStory(w);
      w.flags.remove(lastBusRuleFlag);
      L.lang = Lang.ru;
      w.habits[Habit.care] = 60;
      resolveDecision(w, lastBusEventId, 2);
      expect(recordedLastBusRule(w), LastBusRuleId.cunning);
      expect(w.memories.lastWhere((m) => m.refs.contains('last_bus')).text, contains('меньше шума'));
    });
  });

  test('вокзал: свой ответ наутро и свой маршрут', () {
    final w = startup();
    deliverLastBusStory(w);
    resolveDecision(w, lastBusEventId, 1);
    expect(w.routes.last.title, 'Пересадка на вокзале');
    w.tick++;
    deliverLastBusStory(w);
    expect(w.pending.single.event.speaker, 'Пассажиры с вокзала');
    expect(w.pending.single.event.text, contains('${lastBusStationRiders(w)}'));
    // вторая машина наутро — на карте ходят оба рейса
    resolveDecision(w, lastBusReplyId, 1);
    expect(w.routes.map((r) => r.title), containsAll(['Пересадка на вокзале', 'Рейс ночной смены']));
  });

  test('у сцены нет «идеи ядра»: вариант ядра там уже есть', () {
    final w = startup();
    deliverLastBusStory(w);
    expect(aiOwnChoiceFits(w.pending.single.event), isFalse);
  });
}
