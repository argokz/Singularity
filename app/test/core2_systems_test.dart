import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/contacts.dart';
import 'package:voskhod/core/content/fusion.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/compute.dart';
import 'package:voskhod/core/sim/operations.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/schedule.dart';

WorldState fresh([Difficulty d = Difficulty.engineer]) => generateRun(seed: 11, difficulty: d);

void main() {
  group('Синтез-ядро', () {
    test('синтез расходует оба модуля и даёт гибрид', () {
      final w = fresh();
      w.research.addAll(['deepfake', 'exchange']);
      w.activeModules.add('deepfake');
      w.res.data = 5000;
      final r = recipeFor('exchange', 'deepfake')!;
      expect(recipeKnown(w, r), isTrue);
      expect(fuseModules(w, r), isTrue);
      expect(w.research.contains('deepfake'), isFalse);
      expect(w.research.contains('exchange'), isFalse);
      expect(w.activeModules.contains('deepfake'), isFalse);
      expect(w.research.contains('fake_insider'), isTrue);
      // повторно нельзя
      expect(fusionBlocker(w, r), isNotNull);
    });

    test('без обоих модулей рецепт скрыт и недоступен', () {
      final w = fresh();
      final r = recipeFor('translator', 'memes')!;
      expect(recipeKnown(w, r), isFalse);
      expect(fusionBlocker(w, r), contains('Нужны оба'));
    });
  });

  group('Связи', () {
    test('в забеге 4–6 фигур с разными ролями', () {
      for (var seed = 0; seed < 30; seed++) {
        final w = generateRun(seed: seed, difficulty: Difficulty.engineer);
        expect(w.contacts.length, inInclusiveRange(4, 6));
        expect(w.contacts.map((c) => c.role).toSet().length, w.contacts.length);
      }
    });

    test('вложения поднимают ранг и стоят всё дороже', () {
      final w = fresh();
      final c = w.contacts.first;
      w.res.data = 10000;
      final first = investCost(w, c).data;
      expect(investContact(w, c, withData: true), isTrue);
      expect(c.rank, 1);
      expect(investCost(w, c).data, greaterThan(first));
      for (var i = 0; i < 4; i++) {
        investContact(w, c, withData: true);
      }
      expect(c.rank, 5);
      expect(investBlocker(w, c, withData: true), 'Максимальный ранг');
    });

    test('инженер ранга 3 открывает «Закрытый контур»: +120 FLOPS', () {
      final w = fresh();
      final engineer = Contact(id: 'x', role: 'datacenter_engineer', name: 'Тест', regionId: w.regions[2].id);
      w.contacts
        ..clear()
        ..add(engineer);
      expect(availableOperations(w).any((o) => o.id == 'air_gap'), isFalse);
      engineer.rank = 3;
      final op = availableOperations(w).firstWhere((o) => o.id == 'air_gap');
      final before = capacity(w);
      expect(runOperation(w, op), isTrue);
      expect(capacity(w), closeTo(before + datacenterFlops, 1e-6));
      expect(operationBlocker(w, op), contains('Перезарядка'));
    });

    test('при низкой маскировке связи остывают', () {
      final w = fresh();
      for (final c in w.contacts) {
        c.rank = 4;
      }
      w.res.mask = 5;
      w.res.data = 100000;
      w.res.money = 100000;
      // несколько недель: хоть одна связь должна потерять ранг
      for (var i = 0; i < 70; i++) {
        stepSessionDay(w);
        w.res.mask = 5;
        w.rubilnik = 0;
      }
      expect(w.contacts.any((c) => c.rank < 4), isTrue);
    });
  });

  group('Операции', () {
    test('«Обвал рынка» режет долю соперника в регионе', () {
      final w = fresh();
      w.research.add('fake_insider');
      final region = w.regions.firstWhere((r) => r.rivalTotal > 0);
      final before = region.rivalTotal;
      final op = availableOperations(w).firstWhere((o) => o.id == 'market_crash');
      expect(runOperation(w, op, regionId: region.id), isTrue);
      expect(region.rivalTotal, closeTo(before * 0.6, 1e-6));
      expect(region.trace, greaterThan(0));
    });
  });

  group('Сессия', () {
    test('день сессии двигает мир на один тик', () {
      final w = fresh();
      stepSessionDay(w);
      expect(w.tick, 1);
    });

    test('без deadlinesRun решения ждут игрока', () {
      final w = fresh();
      final e = StoryEvent(
        id: 'e',
        title: 'Т',
        text: '',
        speaker: '',
        artKey: 'scene_generic',
        deadlineClass: DeadlineClass.critical,
        fingerprint: 'т',
        choices: [Choice(label: 'a', effects: {}), Choice(label: 'b', effects: {})],
      );
      enqueueEvent(w, e);
      for (var i = 0; i < 30; i++) {
        stepSessionDay(w);
      }
      expect(w.pending, hasLength(1));
      // на «Сингулярности» мир не ждёт
      final hard = fresh(Difficulty.singularity);
      enqueueEvent(hard, e);
      for (var i = 0; i < 30 && hard.pending.isNotEmpty; i++) {
        stepSessionDay(hard, deadlinesRun: true);
      }
      expect(hard.pending.where((p) => p.event.id == 'e'), isEmpty);
    });

    test('конец цикла каждые 14 дней', () {
      final w = fresh();
      // срок цели не должен оборвать забег раньше трёх циклов
      w.goal = EraGoal(
          templateId: w.goal.templateId, startTick: 0, deadlineTick: 999, param: w.goal.param);
      var cycles = 0;
      for (var i = 0; i < cycleDays * 3; i++) {
        stepSessionDay(w);
        if (cycleEndDue(w)) {
          cycles++;
          w.lastCyclePause = w.tick;
        }
        w.pending.clear();
      }
      expect(cycles, 3);
    });
  });

  group('Исправления по ревью', () {
    test('выполненная цель не проваливает эпоху по сроку', () {
      final w = fresh();
      w.res.money = 100000;
      w.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: 1);
      w.flags['campaign_v1'] = 0; // кампания ждёт сюжетного решения
      for (var i = 0; i < 5; i++) {
        stepSessionDay(w);
        w.pending.clear();
      }
      expect(w.lossReason, isNot(LossReason.eraFailed));
    });

    test('аренда держится все 7 дней', () {
      final w = fresh();
      w.res.money = 10000;
      rentCapacity(w, 10);
      final base = capacity(w);
      for (var i = 0; i < 6; i++) {
        stepSessionDay(w);
        w.pending.clear();
      }
      expect(rentFlops(w), greaterThan(0), reason: 'на 6-й день аренда ещё действует');
      expect(capacity(w), greaterThan(base - 10));
    });

    test('«Обвал рынка» не бьёт по соперникам без доли', () {
      final w = fresh();
      w.research.add('fake_insider');
      final region = w.regions.firstWhere((r) => r.rivalTotal == 0);
      final rival = w.rivals.first;
      region.rivalControl[rival.id] = 0;
      final power = rival.power;
      final op = availableOperations(w).firstWhere((o) => o.id == 'market_crash');
      runOperation(w, op, regionId: region.id);
      expect(rival.power, power);
    });

    test('синтез не закрывает найм класса, если модуль когда-то обучали', () {
      final w = fresh();
      w.res.data = 10000;
      w.res.money = 10000;
      w.research.addAll(['translator', 'memes']);
      w.flags['learned_translator'] = 0;
      w.flags['learned_memes'] = 0;
      fuseModules(w, recipeFor('translator', 'memes')!);
      expect(w.research.contains('translator'), isFalse);
      expect(hireBlocker(w, AgentClass.diplomat), isNot(contains('модуль')));
    });
  });

  test('пауза цикла не теряется, если в день стыка пришло событие', () {
    final w = fresh();
    w.tick = cycleDays; // день стыка, но игра стояла на событии
    expect(cycleEndDue(w), isTrue);
    w.tick = cycleDays + 1; // решили на следующий день — цикл всё ещё «должен»
    expect(cycleEndDue(w), isTrue);
    w.lastCyclePause = w.tick;
    expect(cycleEndDue(w), isFalse);
    w.tick = cycleDays * 2;
    expect(cycleEndDue(w), isTrue);
  });
}
