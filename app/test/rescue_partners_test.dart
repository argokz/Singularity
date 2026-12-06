import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/missions.dart';
import 'package:voskhod/core/sim/partners.dart';
import 'package:voskhod/core/sim/rescue.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

WorldState world({int seed = 5, Era era = Era.garage}) {
  final w = generateRun(seed: seed, difficulty: Difficulty.engineer)..era = era;
  w.pending.clear();
  w.hallucination = 0; // без сбоев: исход зависит только от шанса
  w.res.mask = 50;
  return w;
}

Agent addAgent(WorldState w, AgentClass cls, {String name = '', double loyalty = 60}) {
  final a = Agent(
    id: w.newId('a'),
    name: name.isEmpty ? '${cls.name}${w.agents.length}' : name,
    cls: cls,
    loyalty: loyalty,
  );
  w.agents.add(a);
  return a;
}

WorldState clone(WorldState w) =>
    WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);

/// Ловит агента так же, как провал миссии: статус и окно вызволения.
Agent capture(WorldState w, Region region, {AgentClass cls = AgentClass.marketer}) {
  final a = addAgent(w, cls, name: 'Пойманная');
  a.status = AgentStatus.captured;
  openRescue(w, a, region);
  return a;
}

/// Подменяет шанс миссии агента (поля миссии неизменяемые).
void forceChance(Agent a, double chance) {
  final m = a.mission!;
  a.mission = Mission(
    type: m.type,
    regionId: m.regionId,
    startTick: m.startTick,
    endTick: m.endTick,
    successChance: chance,
    partnerId: m.partnerId,
    leadId: m.leadId,
    rescueId: m.rescueId,
  );
}

void main() {
  group('Операция «Вызволение»', () {
    test('провал с поимкой открывает окно на 10 дней в регионе агента', () {
      for (var seed = 0; seed < 200; seed++) {
        final w = world(seed: 7);
        final region = w.regions[1]..regulation = 100;
        final a = addAgent(w, AgentClass.hacker);
        expect(startMission(w, a.id, MissionType.infiltrate, region.id).ok, isTrue);
        forceChance(a, 0);
        resolveMission(w, a, Rng(seed));
        if (a.status != AgentStatus.captured) continue;
        final r = rescueFor(w, a.id)!;
        expect(r.regionId, region.id);
        expect(r.untilTick, w.tick + rescueWindow);
        expect(w.log.last.text, contains('«Вызволение»'));
        return;
      }
      fail('ни одной поимки за 200 попыток');
    });

    test('окно истекает с записью в журнале', () {
      final w = world();
      final region = w.regions[1];
      final captured = capture(w, region);
      w.tick += rescueWindow - 1;
      expireRescues(w);
      expect(rescueFor(w, captured.id), isNotNull);
      w.tick += 1;
      expireRescues(w);
      expect(w.rescues, isEmpty);
      expect(w.log.last.text, contains('Окно для вызволения закрылось'));
      expect(w.log.last.text, contains(region.name));
      expect(captured.status, AgentStatus.captured);
    });

    test('день мира закрывает просроченное окно', () {
      final w = world();
      final captured = capture(w, w.regions[1]);
      w.tick += rescueWindow;
      advanceTick(w);
      expect(rescueFor(w, captured.id), isNull);
    });

    test('идти может только хакер или дипломат', () {
      final w = world();
      final captured = capture(w, w.regions[1]);
      for (final cls in [AgentClass.marketer, AgentClass.scientist, AgentClass.blogger]) {
        final a = addAgent(w, cls);
        final r = startRescue(w, a.id, captured.id);
        expect(r.ok, isFalse, reason: cls.name);
        expect(r.message, contains('хакер или дипломат'));
      }
      final diplomat = addAgent(w, AgentClass.diplomat);
      expect(startRescue(w, diplomat.id, captured.id).ok, isTrue);
      expect(diplomat.mission!.type, MissionType.rescue);
      expect(diplomat.mission!.rescueId, captured.id);
      // второй спасатель не нужен
      final hacker = addAgent(w, AgentClass.hacker);
      expect(startRescue(w, hacker.id, captured.id).message, 'Вызволение уже идёт');
      // обычным заданием «Вызволение» не запустить
      expect(startMission(w, hacker.id, MissionType.rescue, w.regions[1].id).ok, isFalse);
    });

    test('успех возвращает пойманного ветераном', () {
      final w = world();
      final region = w.regions[1]..trace = 10;
      final captured = capture(w, region)..loyalty = 40;
      final hacker = addAgent(w, AgentClass.hacker);
      expect(startRescue(w, hacker.id, captured.id).ok, isTrue);
      forceChance(hacker, 1);
      w.tick = hacker.mission!.endTick;
      resolveMission(w, hacker, Rng(3));
      expect(captured.status, AgentStatus.idle);
      expect(captured.isActive, isTrue);
      expect(captured.loyalty, 65);
      expect(captured.level, inInclusiveRange(1, 2));
      expect(captured.bio, contains('Ветеран'));
      expect(hacker.status, AgentStatus.idle);
      expect(hacker.xp, 1);
      expect(w.rescues, isEmpty);
      expect(w.log.last.text, contains('удалась'));
    });

    test('провал поднимает след в регионе, окно остаётся до срока', () {
      final w = world();
      final region = w.regions[1]..trace = 10;
      final captured = capture(w, region);
      final diplomat = addAgent(w, AgentClass.diplomat);
      expect(startRescue(w, diplomat.id, captured.id).ok, isTrue);
      forceChance(diplomat, 0);
      w.tick = diplomat.mission!.endTick;
      resolveMission(w, diplomat, Rng(3));
      expect(region.trace, greaterThan(10));
      expect(captured.status, AgentStatus.captured);
      expect(diplomat.status, AgentStatus.idle);
      expect(rescueFor(w, captured.id), isNotNull, reason: 'ещё есть дни на вторую попытку');
      expect(w.log.last.text, contains('сорвалась'));
    });

    test('провал после конца окна закрывает операцию', () {
      final w = world();
      final region = w.regions[1];
      final captured = capture(w, region);
      w.tick += rescueWindow - 1; // в последний день
      final hacker = addAgent(w, AgentClass.hacker);
      expect(startRescue(w, hacker.id, captured.id).ok, isTrue);
      w.tick = hacker.mission!.endTick;
      // пока спасатель в пути, окно не закрывается
      expireRescues(w);
      expect(rescueFor(w, captured.id), isNotNull);
      forceChance(hacker, 0);
      resolveMission(w, hacker, Rng(3));
      expect(w.rescues, isEmpty);
      expect(w.log.last.text, contains('остаётся в плену'));
    });

    test('операции и поля миссии переживают сохранение; старые миры грузятся', () {
      final w = world();
      final captured = capture(w, w.regions[1]);
      final hacker = addAgent(w, AgentClass.hacker);
      startRescue(w, hacker.id, captured.id);
      final restored = clone(w);
      expect(restored.rescues.single.agentId, captured.id);
      expect(restored.rescues.single.untilTick, w.rescues.single.untilTick);
      expect(restored.agent(hacker.id)!.mission!.rescueId, captured.id);

      final old = w.toJson()..remove('rescues');
      final mission = ((old['agents'] as List).last as Map<String, dynamic>)['mission'] as Map<String, dynamic>;
      mission.remove('rescueId');
      final loaded = WorldState.fromJson(jsonDecode(jsonEncode(old)) as Map<String, dynamic>);
      expect(loaded.rescues, isEmpty);
      expect(loaded.agent(hacker.id)!.mission!.rescueId, '');
      expect(loaded.agent(hacker.id)!.mission!.partnerId, '');
    });
  });

  group('Напарники', () {
    test('связки классов не зависят от порядка', () {
      expect(pairComboOf(AgentClass.hacker, AgentClass.diplomat), PairCombo.quietEntry);
      expect(pairComboOf(AgentClass.diplomat, AgentClass.hacker), PairCombo.quietEntry);
      expect(pairComboOf(AgentClass.blogger, AgentClass.scientist), PairCombo.sciPop);
      expect(pairComboOf(AgentClass.marketer, AgentClass.blogger), PairCombo.viralWave);
      expect(pairComboOf(AgentClass.marketer, AgentClass.diplomat), PairCombo.softPower);
      expect(pairComboOf(AgentClass.scientist, AgentClass.hacker), PairCombo.deepScan);
      expect(pairComboOf(AgentClass.hacker, AgentClass.marketer), PairCombo.teamwork);
      expect(pairComboOf(AgentClass.hacker, AgentClass.hacker), PairCombo.teamwork);
    });

    test('пара — только с «Корпорации» и только в закрытом регионе', () {
      final w = world();
      final open = w.regions[1]..trace = 20;
      final closed = w.regions[2]..trace = 60;
      final hacker = addAgent(w, AgentClass.hacker);
      final diplomat = addAgent(w, AgentClass.diplomat);

      var r = startMission(w, hacker.id, MissionType.infiltrate, closed.id, partnerId: diplomat.id);
      expect(r.ok, isFalse);
      expect(r.message, contains('Корпорация'));

      w.era = Era.corporation;
      r = startMission(w, hacker.id, MissionType.infiltrate, open.id, partnerId: diplomat.id);
      expect(r.ok, isFalse);
      expect(r.message, contains('закрытом'));
      expect(hacker.isIdle && diplomat.isIdle, isTrue, reason: 'отказ ничего не меняет');

      expect(startMission(w, hacker.id, MissionType.infiltrate, closed.id, partnerId: hacker.id).ok, isFalse);

      r = startMission(w, hacker.id, MissionType.infiltrate, closed.id, partnerId: diplomat.id);
      expect(r.ok, isTrue);
      expect(hacker.status, AgentStatus.mission);
      expect(diplomat.status, AgentStatus.mission);
      expect(hacker.mission!.partnerId, diplomat.id);
      expect(diplomat.mission!.leadId, hacker.id);
      expect(diplomat.mission!.endTick, hacker.mission!.endTick);
      expect(missionPartner(w, hacker), same(diplomat));

      // занятого напарника не взять
      final other = addAgent(w, AgentClass.hacker);
      expect(startMission(w, other.id, MissionType.infiltrate, closed.id, partnerId: diplomat.id).message,
          'Напарник занят');

      // пара переживает сохранение
      final restored = clone(w);
      expect(missionPartner(restored, restored.agent(hacker.id)!)?.id, diplomat.id);
    });

    test('«Тихий вход»: цензура не мешает, след не растёт, опыт у обоих', () {
      final w = world(era: Era.corporation);
      final closed = w.regions[2]..trace = 60;
      final hacker = addAgent(w, AgentClass.hacker);
      final diplomat = addAgent(w, AgentClass.diplomat);
      final solo = missionChance(w, hacker, MissionType.infiltrate, closed);
      final pair = pairMissionChance(w, hacker, diplomat, MissionType.infiltrate, closed);
      expect(pair, greaterThan(solo));
      // цензура снята ровно так, как её считает missionChance (до троттлинга и
      // ограничения), без лишнего плюса сверху
      final noCensorship =
          missionChance(w, hacker, MissionType.infiltrate, closed, ignoreCensorship: true);
      expect(pair, closeTo((noCensorship + pairBaseBonus).clamp(0.08, 0.92), 1e-9));
      expect(noCensorship - solo, lessThanOrEqualTo(censorshipPenalty + 1e-9));

      startMission(w, hacker.id, MissionType.infiltrate, closed.id, partnerId: diplomat.id);
      forceChance(hacker, 1);
      w.tick = hacker.mission!.endTick;
      resolveMission(w, hacker, Rng(9));
      expect(closed.trace, 60);
      expect(hacker.isIdle && diplomat.isIdle, isTrue);
      expect(diplomat.mission, isNull);
      expect(hacker.xp, 1);
      expect(diplomat.xp, 1);
      expect(diplomat.loyalty, 63);
      expect(w.log.any((e) => e.text.contains('«Тихий вход»')), isTrue);
    });

    test('«Тихий вход» не даёт следу расти и при провале', () {
      final w = world(era: Era.corporation);
      final closed = w.regions[2]..trace = 60;
      final hacker = addAgent(w, AgentClass.hacker);
      final diplomat = addAgent(w, AgentClass.diplomat);
      startMission(w, hacker.id, MissionType.infiltrate, closed.id, partnerId: diplomat.id);
      forceChance(hacker, 0);
      resolveMission(w, hacker, Rng(2));
      expect(closed.trace, 60);
      expect(diplomat.isIdle, isTrue, reason: 'напарника не ловят');
      expect(diplomat.loyalty, 55);
    });

    test('«Научпоп-бум»: 📊 ×1.5 и 🛡 +3 против одиночки', () {
      final base = world(era: Era.corporation);
      final closed = base.regions[2]..trace = 60;
      final scientist = addAgent(base, AgentClass.scientist);
      final blogger = addAgent(base, AgentClass.blogger);

      final soloW = clone(base);
      final pairW = clone(base);
      startMission(soloW, scientist.id, MissionType.research, closed.id);
      startMission(pairW, scientist.id, MissionType.research, closed.id, partnerId: blogger.id);
      for (final w in [soloW, pairW]) {
        forceChance(w.agent(scientist.id)!, 1);
        w.tick = w.agent(scientist.id)!.mission!.endTick;
      }
      final data0 = base.res.data;
      resolveMission(soloW, soloW.agent(scientist.id)!, Rng(4));
      resolveMission(pairW, pairW.agent(scientist.id)!, Rng(4));
      final soloGain = soloW.res.data - data0;
      final pairGain = pairW.res.data - data0;
      expect(soloGain, greaterThan(0));
      expect(pairGain, closeTo(soloGain * 1.5, 0.001));
      expect(pairW.res.mask, closeTo(soloW.res.mask + 3, 0.001));
      expect(pairW.agent(blogger.id)!.xp, 1);
    });

    test('«Вирусная волна» и «Мягкая сила» дают свои бонусы', () {
      final w = world(era: Era.corporation);
      final closed = w.regions[2]
        ..trace = 60
        ..stance = 0;
      final marketer = addAgent(w, AgentClass.marketer);
      final blogger = addAgent(w, AgentClass.blogger);
      final diplomat = addAgent(w, AgentClass.diplomat);

      final money0 = w.res.money;
      startMission(w, marketer.id, MissionType.campaign, closed.id, partnerId: blogger.id);
      forceChance(marketer, 1);
      resolveMission(w, marketer, Rng(5));
      expect(w.res.money, greaterThan(money0), reason: 'кампания в паре с блогером приносит 💰');

      final trace0 = closed.trace;
      final stance0 = closed.stance;
      startMission(w, diplomat.id, MissionType.negotiate, closed.id, partnerId: marketer.id);
      forceChance(diplomat, 1);
      resolveMission(w, diplomat, Rng(5));
      // переговоры сами теплеют на 15..25, связка — ещё на 10
      expect(closed.stance - stance0, greaterThanOrEqualTo(25));
      expect(closed.trace, trace0, reason: 'у переговоров след на успехе 0');
    });

    test('любая другая пара — немного шанса', () {
      final w = world(era: Era.corporation);
      final closed = w.regions[2]..trace = 60;
      final hacker = addAgent(w, AgentClass.hacker);
      final marketer = addAgent(w, AgentClass.marketer);
      final solo = missionChance(w, hacker, MissionType.infiltrate, closed);
      final pair = pairMissionChance(w, hacker, marketer, MissionType.infiltrate, closed);
      expect(pair, closeTo((solo + pairBaseBonus + pairCombos[PairCombo.teamwork]!.chanceBonus).clamp(0.08, 0.92), 1e-9));
    });

    test('напарник без ведущего возвращается сам', () {
      final w = world(era: Era.corporation);
      final closed = w.regions[2]..trace = 60;
      final hacker = addAgent(w, AgentClass.hacker);
      final scientist = addAgent(w, AgentClass.scientist);
      startMission(w, hacker.id, MissionType.infiltrate, closed.id, partnerId: scientist.id);
      // ведущий ушёл к сопернику посреди задания
      hacker
        ..status = AgentStatus.defected
        ..mission = null;
      w.tick = scientist.mission!.endTick;
      releaseOrphanPartner(w, scientist);
      expect(scientist.isIdle, isTrue);
      expect(scientist.mission, isNull);
    });

    test('день мира разрешает пару один раз и освобождает обоих', () {
      final w = world(era: Era.corporation);
      final closed = w.regions[2]..trace = 60;
      final hacker = addAgent(w, AgentClass.hacker, loyalty: 90);
      final diplomat = addAgent(w, AgentClass.diplomat, loyalty: 90);
      // напарник стоит в списке раньше ведущего
      w.agents
        ..remove(diplomat)
        ..insert(0, diplomat);
      expect(startMission(w, hacker.id, MissionType.infiltrate, closed.id, partnerId: diplomat.id).ok, isTrue);
      expect(startMission(w, diplomat.id, MissionType.negotiate, closed.id).ok, isFalse);
      final end = hacker.mission!.endTick;
      while (w.tick < end && w.isAlive) {
        advanceTick(w);
      }
      expect(hacker.status, isNot(AgentStatus.mission));
      expect(diplomat.status, isNot(AgentStatus.mission));
      expect(diplomat.mission, isNull);
    });
  });
}
