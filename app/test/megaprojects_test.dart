import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/content/megaprojects.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/compute.dart';
import 'package:voskhod/core/sim/contracts.dart';
import 'package:voskhod/core/sim/megaprojects.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

WorldState singularity({int seed = 21, String country = 'ru'}) {
  final w = generateRun(seed: seed, difficulty: Difficulty.engineer, country: country)
    ..era = Era.singularity;
  w.pending.clear();
  w.res.money = 100000;
  w.res.data = 100000;
  return w;
}

/// Достроить все этапы проекта, кроме последнего, и запустить последний.
void almostDone(WorldState w, String id) {
  final p = megaprojectById(id)!;
  w.projectStages[id] = p.stages.length - 1;
  w.projectActive = id;
  w.projectProgress = p.stages.last.days - 1.0;
}

void main() {
  test('три проекта, у каждого этапы с ценой и карточкой без чужих имён', () {
    expect(megaprojects.map((p) => p.id), [climateNet, translatorNet, moonDatacenter]);
    for (final p in megaprojects) {
      expect(p.stages.length, greaterThanOrEqualTo(2));
      expect(p.cardChoices.length, 2);
      for (final s in p.stages) {
        expect(s.days, greaterThan(0));
        expect(s.flops, greaterThan(0));
        expect(s.data + s.money, greaterThan(0));
      }
      for (final t in [p.description, p.effect, p.cardText, p.cardTitle]) {
        expect(t, isNot(matches(RegExp('Ирин|Марк|Софи'))));
      }
    }
  });

  test('проекты доступны только в «Сингулярности»', () {
    for (final era in [Era.garage, Era.startup, Era.corporation]) {
      final w = singularity()..era = era;
      expect(projectsOpen(w), isFalse);
      final r = fundStage(w, climateNet);
      expect(r.ok, isFalse);
      expect(r.message, contains('Сингулярность'));
      expect(w.projectActive, isEmpty);
    }
    final w = singularity();
    expect(projectsOpen(w), isTrue);
    expect(stageBlocker(w, climateNet), isNull);
    expect(fundStage(w, climateNet).ok, isTrue);
  });

  test('в «Сингулярности» контракты не предлагаются', () {
    final corp = generateRun(seed: 5, difficulty: Difficulty.engineer)..era = Era.corporation;
    corp.tick = 40;
    expect(contractOffer(corp), isNotNull);
    final sing = generateRun(seed: 5, difficulty: Difficulty.engineer)..era = Era.singularity;
    sing.tick = 40;
    expect(contractOffer(sing), isNull);
    final offered = contractOffer(corp)!;
    expect(acceptContract(sing, contractSlot(sing), offered).ok, isFalse);
    expect(sing.contract, isNull);
  });

  test('этап: оплата, занятая ⚡, один за раз и прогресс по дням мощности', () {
    final w = singularity();
    final stage = megaprojectById(climateNet)!.stages.first;
    final cost = stageCost(w, stage);
    expect(cost.data, closeTo(stage.data * eraScale(Era.singularity) * w.params.leverCostMult, 1e-9));
    final data = w.res.data, money = w.res.money, loadBefore = load(w);

    expect(fundStage(w, climateNet).ok, isTrue);
    expect(w.res.data, data - cost.data);
    expect(w.res.money, money - cost.money);
    expect(w.projectActive, climateNet);
    expect(load(w), closeTo(loadBefore + stage.flops, 1e-9));

    // одновременно — только один этап
    final other = fundStage(w, translatorNet);
    expect(other.ok, isFalse);
    expect(other.message, contains('Климатическая сеть'));
    expect(fundStage(w, climateNet).message, 'Этап уже строится');

    // троттлинг замедляет стройку
    megaprojectDay(w, 0.5);
    expect(w.projectProgress, 0.5);
    expect(stageProgress(w), closeTo(0.5 / stage.days, 1e-9));
    for (var i = 0; i < stage.days; i++) {
      megaprojectDay(w, 1);
    }
    expect(projectStagesDone(w, climateNet), 1);
    expect(w.projectActive, isEmpty);
    expect(w.projectProgress, 0);
    expect(projectDone(w, climateNet), isFalse);
    expect(load(w), closeTo(loadBefore, 1e-9));
    expect(w.log.last.text, contains('достроен (1 из 3)'));

    // следующий этап — снова за плату; теперь можно и другой проект
    expect(fundStage(w, translatorNet).ok, isTrue);
    expect(w.projectActive, translatorNet);
  });

  test('не хватает ресурсов — этап не начинается', () {
    final w = singularity();
    w.res.data = 1;
    expect(stageBlocker(w, moonDatacenter), contains('📊'));
    w.res.data = 100000;
    w.res.money = 1;
    expect(fundStage(w, moonDatacenter).message, contains('💰'));
    expect(w.res.data, 100000);
    expect(w.projectActive, isEmpty);
  });

  test('стройка идёт в обычном дне мира', () {
    final w = singularity();
    w.nextEventTick = 10000;
    w.rent.add(const Rent(100000, 100000)); // без троттлинга
    expect(fundStage(w, moonDatacenter).ok, isTrue);
    advanceTick(w);
    expect(w.isAlive, isTrue);
    expect(w.projectProgress, 1);
  });

  test('климатическая сеть: след и законы ниже, доверие выше — навсегда', () {
    final w = singularity();
    for (final r in w.regions) {
      r.trace = 30;
      r.regulation = 40;
    }
    w.globals.regulation = 50;
    w.globals.publicTrustAi = 40;
    almostDone(w, climateNet);
    megaprojectDay(w, 1);

    expect(projectDone(w, climateNet), isTrue);
    expect(w.projectActive, isEmpty);
    for (final r in w.regions) {
      expect(r.trace, 30 - climateTraceDrop);
      expect(r.regulation, 40 - climateRegulationDrop);
    }
    expect(w.globals.regulation, 50 - climateRegulationDrop);
    expect(w.globals.publicTrustAi, 40 + climateTrustGain);
    expect(projectTraceDecayMult(w), climateTraceDecayMult);
    expect(w.flags, contains(projectDoneFlag(climateNet)));
    expect(w.log.last.text, contains('ЗАВЕРШЁН'));
    expect(w.log.last.kind, LogKind.good);

    // постоянный эффект каждый день
    final reg = w.globals.regulation;
    megaprojectDay(w, 1);
    expect(w.globals.regulation, closeTo(reg + climateRegulationPerDay, 1e-9));
  });

  test('переводчик: 🛡 выше и распространение сквозь цензуру', () {
    final w = singularity();
    w.res.mask = 50;
    expect(translatorOpensBorders(w), isFalse);
    almostDone(w, translatorNet);
    megaprojectDay(w, 1);
    expect(projectDone(w, translatorNet), isTrue);
    expect(w.res.mask, 50 + translatorMaskGain);
    expect(translatorOpensBorders(w), isTrue);
    megaprojectDay(w, 1);
    expect(w.res.mask, closeTo(50 + translatorMaskGain + translatorMaskPerDay, 1e-9));
  });

  test('переводчик в дне мира: регион под цензурой снова растёт', () {
    WorldState closedWorld({required bool translator}) {
      final w = singularity(seed: 9);
      w.nextEventTick = 10000;
      w.rent.add(const Rent(100000, 100000)); // без троттлинга
      w.res.mask = 80;
      final r = w.regions[1];
      r.trace = 90; // цензура
      r.control = 10;
      if (translator) w.projectStages[translatorNet] = megaprojectById(translatorNet)!.stages.length;
      return w;
    }

    final shut = closedWorld(translator: false);
    final open = closedWorld(translator: true);
    expect(shut.regions[1].closed, isTrue);
    final before = shut.regions[1].control;
    advanceTick(shut);
    advanceTick(open);
    expect(shut.regions[1].closed && open.regions[1].closed, isTrue);
    expect(open.regions[1].control, greaterThan(shut.regions[1].control));
    expect(open.regions[1].control, greaterThan(before));
  });

  test('лунный дата-центр: большая постоянная мощность', () {
    final w = singularity();
    final before = capacity(w);
    almostDone(w, moonDatacenter);
    megaprojectDay(w, 1);
    expect(projectDone(w, moonDatacenter), isTrue);
    expect(projectFlops(w), moonFlops);
    expect(capacity(w), greaterThanOrEqualTo(before + moonFlops));
    // проект закрыт: этапов больше нет
    expect(fundStage(w, moonDatacenter).message, 'Проект уже завершён');
  });

  test('карточка о завершении: запасная, с героями страны, один раз', () {
    final w = singularity(country: 'kz');
    almostDone(w, climateNet);
    megaprojectDay(w, 1);
    expect(projectCardsDue(w).map((p) => p.id), [climateNet]);

    deliverProjectCard(w, megaprojectById(climateNet)!);
    expect(projectCardsDue(w), isEmpty);
    final card = w.pending.single.event;
    expect(card.id, 'megaproject_$climateNet');
    expect(card.fromFallback, isTrue);
    expect(card.speaker, w.cast.journalist.full.nom);
    expect(card.text, contains(w.cast.journalist.name.nom));
    expect(card.text, isNot(contains('{')));
    expect(card.choices, hasLength(2));
    // эффекты — уже в игровых единицах эпохи
    expect(card.choices[1].effects['money'], 8 * 5 * eraScale(Era.singularity));

    deliverProjectCard(w, megaprojectById(climateNet)!);
    expect(w.pending, hasLength(1));

    final morality = w.morality;
    resolveDecision(w, card.id, 0);
    expect(w.morality, greaterThan(morality));
    expect(w.pending, isEmpty);
  });

  test('карточка от рассказчика сохраняет свой id', () {
    final w = singularity();
    almostDone(w, moonDatacenter);
    megaprojectDay(w, 1);
    final narrated = StoryEvent(
      id: 'srv_1',
      title: 'Луна на связи',
      text: 'Текст рассказчика.',
      speaker: 'Диспетчер',
      artKey: 'scene_space',
      deadlineClass: DeadlineClass.urgent,
      choices: [
        Choice(label: 'А', effects: {'data': 10}),
        Choice(label: 'Б', effects: {'money': 10}),
      ],
      fingerprint: 'moon_srv',
    );
    deliverProjectCard(w, megaprojectById(moonDatacenter)!, narrated: narrated);
    final card = w.pending.single.event;
    expect(card.id, 'megaproject_$moonDatacenter');
    expect(card.title, 'Луна на связи');
    expect(card.fromFallback, isFalse);
    expect(card.choices.map((c) => c.label), ['А', 'Б']);
  });

  test('сохранение и загрузка: стройка и достроенные проекты', () {
    final w = singularity();
    w.projectStages[climateNet] = 3;
    w.projectStages[moonDatacenter] = 1;
    w.projectActive = moonDatacenter;
    w.projectProgress = 4.5;
    w.flags[projectCardFlag(climateNet)] = w.tick;

    final back = WorldState.fromJson(
        (jsonDecode(jsonEncode(w.toJson())) as Map).cast<String, dynamic>());
    expect(back.projectStages, {climateNet: 3, moonDatacenter: 1});
    expect(back.projectActive, moonDatacenter);
    expect(back.projectProgress, 4.5);
    expect(projectDone(back, climateNet), isTrue);
    expect(projectCardsDue(back).single.id, climateNet);
    expect(load(back), closeTo(load(w), 1e-9));
  });

  test('старое сохранение без проектов загружается', () {
    final w = singularity();
    final json = (jsonDecode(jsonEncode(w.toJson())) as Map).cast<String, dynamic>()
      ..remove('projectStages')
      ..remove('projectActive')
      ..remove('projectProgress');
    final back = WorldState.fromJson(json);
    expect(back.projectStages, isEmpty);
    expect(back.projectActive, isEmpty);
    expect(back.projectProgress, 0);
    expect(projectLoad(back), 0);
    // пустая стройка не пишется в сохранение
    expect(back.toJson().containsKey('projectStages'), isFalse);
  });
}
