import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/codex.dart';
import 'package:voskhod/core/content/fusion.dart';
import 'package:voskhod/core/content/modules.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/compute.dart';
import 'package:voskhod/core/sim/contracts.dart';
import 'package:voskhod/core/sim/missions.dart';
import 'package:voskhod/core/sim/operations.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

WorldState startup([int seed = 11]) =>
    generateRun(seed: seed, difficulty: Difficulty.engineer)..era = Era.startup;

WorldState clone(WorldState w) =>
    WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);

/// Мир с принятой директивой (в обход выбора — для проверки эффектов).
WorldState withDirective(WorldState w, String id) {
  final c = clone(w);
  c.codex[Era.startup.name] = id;
  c.res.maskFloor = codexMaskFloor(c);
  return c;
}

void main() {
  group('Предложение директив', () {
    test('пул из 7 директив с уникальными id и ценой у каждой', () {
      expect(directives.length, greaterThanOrEqualTo(7));
      expect(directives.map((d) => d.id).toSet().length, directives.length);
      for (final d in directives) {
        expect(d.boon, isNotEmpty);
        expect(d.price, isNotEmpty);
      }
    });

    test('три разные директивы, детерминированно по seed и эпохе', () {
      for (var seed = 0; seed < 20; seed++) {
        final a = codexOffers(startup(seed)).map((d) => d.id).toList();
        final b = codexOffers(startup(seed)).map((d) => d.id).toList();
        expect(a, b);
        expect(a.toSet().length, 3);
      }
      final variants = {
        for (var seed = 0; seed < 20; seed++)
          codexOffers(startup(seed)).map((d) => d.id).join(','),
      };
      expect(variants.length, greaterThan(3), reason: 'разные миры — разные предложения');
    });

    test('выбор не трогает основной ГСЧ мира', () {
      final w = startup();
      final state = w.rngState;
      codexOffers(w);
      adoptDirective(w, codexOffers(w).first.id);
      expect(w.rngState, state);
    });

    test('слот эпохи: в «Гараже» нет, в «Стартапе» ждёт, после выбора закрыт', () {
      final garage = generateRun(seed: 5, difficulty: Difficulty.engineer);
      expect(codexDue(garage), isFalse);
      final w = startup(5);
      expect(codexDue(w), isTrue);
      final pick = codexOffers(w)[1];
      final r = adoptDirective(w, pick.id);
      expect(r.ok, isTrue);
      expect(w.codex, {'startup': pick.id});
      expect(codexDue(w), isFalse);
      expect(adoptDirective(w, codexOffers(w).first.id).ok, isFalse);
      // следующая эпоха — новый слот без уже принятой директивы
      w.era = Era.corporation;
      expect(codexDue(w), isTrue);
      expect(codexOffers(w).map((d) => d.id), isNot(contains(pick.id)));
    });

    test('чужую директиву принять нельзя', () {
      final w = startup();
      final offered = codexOffers(w).map((d) => d.id).toSet();
      final other = directives.firstWhere((d) => !offered.contains(d.id));
      final r = adoptDirective(w, other.id);
      expect(r.ok, isFalse);
      expect(r.message, isNotEmpty);
      expect(adoptDirective(w, 'нет_такой').ok, isFalse);
      expect(w.codex, isEmpty);
    });

    test('смена эпохи в тике открывает слот Кодекса', () {
      final w = generateRun(seed: 3, difficulty: Difficulty.engineer);
      w.chapter = 99; // последняя глава: выполненная цель переводит эпоху
      w.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: 999);
      w.res.money = 1e6;
      for (var i = 0; i < 30 && w.era == Era.garage && w.isAlive; i++) {
        advanceTick(w);
      }
      expect(w.era, Era.startup);
      expect(codexDue(w), isTrue);
    });
  });

  group('«Открытый код»', () {
    test('модули учатся на 35% дешевле', () {
      final base = startup();
      final w = withDirective(base, 'open_source');
      final m = moduleById('memes')!;
      expect(learnCost(w, m), closeTo(m.dataCost * 0.65, 1e-9));
      expect(learnCost(base, m), m.dataCost);
      w.res.data = 1000;
      expect(startLearning(w, 'memes').ok, isTrue);
      expect(w.res.data, closeTo(1000 - m.dataCost * 0.65, 1e-9));
    });

    test('🛡 не опускается ниже 30 — ни от событий, ни в тике', () {
      final w = withDirective(startup(), 'open_source');
      w.res.mask = 35;
      applyEffects(w, {'mask': -40});
      expect(w.res.mask, 30);
      w.activeModules.clear();
      w.globals.publicTrustAi = 0;
      for (var i = 0; i < 20 && w.isAlive; i++) {
        advanceTick(w);
        expect(w.res.mask, greaterThanOrEqualTo(30));
      }
      // и после сохранения
      final restored = clone(w);
      applyEffects(restored, {'mask': -40});
      expect(restored.res.mask, 30);
    });

    test('агрессивные модули и операции запрещены с понятной причиной', () {
      final w = withDirective(startup(), 'open_source');
      w.research.add('deepfake');
      final toggle = toggleModule(w, 'deepfake');
      expect(toggle.ok, isFalse);
      expect(toggle.message, contains('Открытый код'));
      expect(w.activeModules, isNot(contains('deepfake')));
      expect(learnBlocker(w, moduleById('exploit')!), contains('Открытый код'));
      expect(learnBlocker(w, moduleById('memes')!), isNull);
      // мирный модуль по-прежнему включается
      w.research.add('memes');
      expect(toggleModule(w, 'memes').ok, isTrue);

      w.research.add('ghost_protocol');
      final quiet = availableOperations(w).firstWhere((o) => o.id == 'quiet_hour');
      expect(operationBlocker(w, quiet), contains('Открытый код'));
      expect(runOperation(w, quiet), isFalse);

      w.research.addAll(['crawler', 'exploit']);
      w.res.data = 1e5;
      expect(fusionBlocker(w, recipeFor('crawler', 'exploit')!), contains('Открытый код'));
    });

    test('принятие директивы выключает уже включённые агрессивные модули', () {
      final w = startup(2);
      w.research.add('deepfake');
      w.activeModules.add('deepfake');
      // подгоняем предложение: ищем мир, где «Открытый код» среди трёх
      var seed = 2;
      var world = w;
      while (!codexOffers(world).any((d) => d.id == 'open_source')) {
        world = startup(++seed)
          ..research.add('deepfake')
          ..activeModules.add('deepfake');
      }
      expect(adoptDirective(world, 'open_source').ok, isTrue);
      expect(world.activeModules, isNot(contains('deepfake')));
      expect(world.res.maskFloor, 30);
    });
  });

  group('«Алгоритм внимания»', () {
    test('хайп приносит деньги, а след растёт на 20% быстрее', () {
      final base = startup();
      final w = withDirective(base, 'attention');
      base.globals.hype = w.globals.hype = 60;
      expect(dailyIncome(w).money, greaterThan(dailyIncome(base).money));

      final moneyBefore = w.res.money;
      applyEffects(w, {'hype': 5});
      expect(w.res.money, greaterThan(moneyBefore));

      final r1 = base.mostExposed, r2 = w.mostExposed;
      r1.trace = r2.trace = 10;
      applyEffects(base, {'suspicion': 5});
      applyEffects(w, {'suspicion': 5});
      expect(r2.trace - 10, closeTo((r1.trace - 10) * 1.2, 1e-9));
    });

    test('в тике след растёт быстрее, чем без директивы', () {
      final base = startup();
      for (final r in base.regions) {
        r.control = 20;
        r.trace = 0;
      }
      final w = withDirective(base, 'attention');
      advanceTick(base);
      advanceTick(w);
      final hot = base.regions.indexWhere((r) => r.trace > 0);
      expect(hot, isNot(-1));
      expect(w.regions[hot].trace, greaterThan(base.regions[hot].trace));
    });

    test('вирусный ролик приносит в полтора раза больше', () {
      final base = startup();
      final region = base.regions.first;
      base.agents.add(Agent(
        id: 'b',
        name: 'Тест',
        cls: AgentClass.blogger,
        status: AgentStatus.mission,
        mission: Mission(
            type: MissionType.hype, regionId: region.id, startTick: 0, endTick: 0, successChance: 1),
      ));
      base.hallucination = 0;
      final w = withDirective(base, 'attention');
      final m0 = base.res.money, m1 = w.res.money;
      resolveMission(base, base.agent('b')!, Rng(7));
      resolveMission(w, w.agent('b')!, Rng(7));
      expect(base.res.money, greaterThan(m0));
      expect(w.res.money - m1, closeTo((base.res.money - m0) * 1.5, 1e-6));
    });
  });

  group('«Алгоритм внимания» — остальные источники', () {
    test('просроченный контракт и проверка властей оставляют на 20% больше следа', () {
      final base = startup();
      final hot = withDirective(base, 'attention');
      expect(contractPenalty(hot), closeTo(contractPenalty(base) * 1.2, 1e-9));
      expect(codexTraceMult(hot), closeTo(1.2, 1e-9));
      expect(codexTraceMult(base), 1.0);
    });

    test('новость о шумихе вокруг ИИ приносит деньги', () {
      final base = startup();
      final hot = withDirective(base, 'attention');
      final news = NewsItem(id: 'n_hype', headline: 'Все обсуждают ИИ', date: '', category: 'pop',
          effects: const {'hype': 5});
      final calm = clone(base);
      applyNews(calm, news);
      final money = hot.res.money;
      applyNews(hot, news);
      expect(hot.res.money, greaterThan(money));
      expect(hot.newsNotes['n_hype'], contains('💰'));
      expect(calm.newsNotes['n_hype'] ?? '', isNot(contains('💰')));
    });
  });

  group('«Автономный рой»', () {
    test('смартфоны дают вдвое больше FLOPS — и за цензурой', () {
      final base = startup();
      base.activeModules.clear();
      base.rent.clear();
      final closed = base.regions.first
        ..control = 60
        ..trace = 70;
      expect(closed.closed, isTrue);
      final w = withDirective(base, 'swarm');
      final phones = nodeTotals(base).phones;
      expect(phones, greaterThan(0));
      expect(capacity(w) - capacity(base), closeTo(phones * phoneFlops, 1e-9));
      expect(regionFlops(closed, phoneFlopsMult(w)) - regionFlops(closed),
          closeTo(phonesOf(closed) * phoneFlops, 1e-9));
    });

    test('Рубильник считает уже с тревоги 50', () {
      final base = startup();
      for (final r in base.regions) {
        r.trace = 55;
      }
      expect(base.alarm, inInclusiveRange(50, 60));
      final w = withDirective(base, 'swarm');
      expect(rubilnikFrom(base), 60);
      expect(rubilnikFrom(w), 50);
      advanceTick(base);
      advanceTick(w);
      expect(base.rubilnik, 0);
      expect(w.rubilnik, greaterThan(0));
    });
  });

  group('Остальные директивы', () {
    test('«Тихий протокол» остужает след быстрее', () {
      final base = startup();
      for (final r in base.regions) {
        r.control = 0;
        r.trace = 40;
      }
      final w = withDirective(base, 'ghost');
      advanceTick(base);
      advanceTick(w);
      final i = base.regions.indexWhere((r) => r.trace < 40);
      expect(w.regions[i].trace, lessThan(base.regions[i].trace));
    });

    test('«Эмпатический интерфейс» помогает переговорам и мешает диверсиям', () {
      final base = startup();
      base.agents.add(Agent(id: 'x', name: 'Тест', cls: AgentClass.diplomat));
      final w = withDirective(base, 'empathy');
      final r = base.regions.first;
      final a = base.agent('x')!;
      expect(missionChance(w, w.agent('x')!, MissionType.negotiate, w.regions.first),
          greaterThan(missionChance(base, a, MissionType.negotiate, r)));
      expect(codexMissionBonus(w, MissionType.sabotage), lessThan(0));
    });

    test('«Голод данных» даёт больше 📊, но 🛡 тает', () {
      final base = startup();
      final w = withDirective(base, 'data_hunger');
      expect(dailyIncome(w).data, closeTo(dailyIncome(base).data * 1.5, 1e-9));
      expect(codexSum(w, (d) => d.maskPerDay), lessThan(0));
    });

    test('«Ускоренная эволюция» учит быстрее, но галлюцинации растут', () {
      final base = startup();
      final w = withDirective(base, 'evolution');
      final m = moduleById('memes')!;
      expect(learnDays(w, m), lessThan(learnDays(base, m)));
      base.hallucination = w.hallucination = 30;
      advanceTick(base);
      advanceTick(w);
      expect(w.hallucination, greaterThan(base.hallucination));
    });
  });

  group('Сохранение', () {
    test('Кодекс и пол маскировки переживают сохранение', () {
      final w = startup();
      final pick = codexOffers(w).first;
      adoptDirective(w, pick.id);
      final restored = clone(w);
      expect(restored.codex, w.codex);
      expect(restored.res.maskFloor, w.res.maskFloor);
      expect(codexOf(restored).single.id, pick.id);
      expect(codexDue(restored), isFalse);
    });

    test('старое сохранение без Кодекса загружается с пустыми слотами', () {
      final json = startup().toJson()..remove('codex');
      (json['res'] as Map).remove('maskFloor');
      final w = WorldState.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
      expect(w.codex, isEmpty);
      expect(w.res.maskFloor, 0);
      expect(codexDue(w), isTrue, reason: 'старый мир в «Стартапе» получит выбор');
    });
  });
}
