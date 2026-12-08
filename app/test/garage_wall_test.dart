import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/content/modules.dart';
import 'package:voskhod/core/content/world_content.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/compute.dart';
import 'package:voskhod/core/sim/era_pressure.dart';
import 'package:voskhod/core/sim/missions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

/// «Стена в Гараже — тишина в Корпорации»: учебная эпоха не должна отсеивать
/// большинство партий, а давление мира — расти к «Корпорации».
void main() {
  WorldState withMoneyGoal(int seed, {String? country, Difficulty d = Difficulty.intern}) {
    final w = generateRun(seed: seed, difficulty: d, country: country);
    w.goal = EraGoal(templateId: 'garage_money', startTick: w.tick, deadlineTick: w.tick + 30);
    grantGoalKit(w);
    return w;
  }

  /// Один агент и обученный «Биржевой бот» — ровно то, что советует цель.
  void oneAgentAndTrader(WorldState w) {
    w.res.money = 100000;
    final cls = AgentClass.values.firstWhere((c) => hireBlocker(w, c) == null);
    expect(hireAgent(w, cls, '').ok, isTrue);
    w.research.add('trader');
  }

  group('цель «Накопить на офис»', () {
    test('без железа соседа «Биржевой бот» рядом с агентом — троттлинг (исходная ловушка)', () {
      // ассистент ⚡3 + агент ⚡3 + «Биржевой бот» ⚡6 = 12 при риге 8 и паре смартфонов
      expect(moduleById('trader')!.upkeep, 6);
      var throttled = 0;
      for (var seed = 0; seed < 40; seed++) {
        final w = withMoneyGoal(seed, d: Difficulty.engineer);
        w.flags.remove(moneyKitFlag);
        oneAgentAndTrader(w);
        toggleModule(w, 'trader');
        if (isThrottling(w)) throttled++;
      }
      expect(throttled, greaterThan(20), reason: 'ловушка была у большинства стартов');
    });

    test('цель приносит компьютер соседа: «Биржевой бот» включается без троттлинга', () {
      for (final c in countries) {
        for (var seed = 0; seed < 30; seed++) {
          for (final d in Difficulty.values) {
            final w = withMoneyGoal(seed, country: c.id, d: d);
            oneAgentAndTrader(w);
            expect(toggleModule(w, 'trader').ok, isTrue, reason: '${c.id} seed $seed ${d.name}');
            expect(w.activeModules, contains('trader'));
            expect(isThrottling(w), isFalse,
                reason: '${c.id} seed $seed ${d.name}: ${load(w)} / ${capacity(w)}');
          }
        }
      }
    });

    test('компьютер выдаётся один раз, виден в журнале и переживает сохранение', () {
      final w = withMoneyGoal(9);
      final before = capacity(w);
      grantGoalKit(w);
      expect(capacity(w), before);
      expect(w.log.where((l) => l.text.contains('игровой компьютер')), hasLength(1));
      final back = WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);
      expect(moneyKitFlopsOf(back), moneyKitFlops);
    });

    test('другие цели компьютер не приносят', () {
      for (var seed = 0; seed < 200; seed++) {
        final w = generateRun(seed: seed, difficulty: Difficulty.engineer);
        expect(w.flags.containsKey(moneyKitFlag), w.goal.templateId == 'garage_money',
            reason: 'seed $seed: ${w.goal.templateId}');
      }
    });

    test('сроки учебных целей длиннее прочих целей «Гаража»', () {
      expect(goalTemplate('garage_money').baseTicks, 28);
      expect(goalTemplate('garage_home').baseTicks, 30);
      expect(goalTemplate('garage_agents').baseTicks, 24);
    });
  });

  group('«Свои сети» в домашнем регионе', () {
    test('только в «Гараже» и только в домашнем регионе', () {
      final w = generateRun(seed: 3, difficulty: Difficulty.engineer);
      final home = w.regions.first;
      final away = w.regions.last;
      expect(homeTurfMult(w, home), homeTurfGain);
      expect(homeTurfMult(w, away), 1);
      w.era = Era.startup;
      expect(homeTurfMult(w, home), 1);
    });
  });

  group('коалиция надзора', () {
    WorldState atEra(Era era) {
      final w = generateRun(seed: 11, difficulty: Difficulty.engineer);
      w.era = era;
      return w;
    }

    test('действует только в «Корпорации»', () {
      for (final era in Era.values) {
        expect(coalitionActive(atEra(era)), era == Era.corporation, reason: era.name);
      }
      final w = atEra(Era.startup);
      final r = w.regions.first..control = 40;
      expect(coalitionTraceMult(w, r), 1);
      w.res.mask = 10;
      expect(coalitionRubilnikEarlier(w), 0);
      expect(coalitionRubilnikMult(w), 1);
    });

    test('след быстрее в заметных регионах, Рубильник раньше при слабой 🛡', () {
      final w = atEra(Era.corporation);
      final big = w.regions.first..control = coalitionWatchFrom;
      final small = w.regions.last..control = coalitionWatchFrom - 1;
      expect(coalitionTraceMult(w, big), coalitionTraceGain);
      expect(coalitionTraceMult(w, small), 1);
      expect(coalitionRubilnikMult(w), coalitionRubilnikSpeed);
      w.res.mask = coalitionMaskLine - 1;
      expect(coalitionRubilnikEarlier(w), coalitionRubilnikShift);
      w.res.mask = coalitionMaskLine;
      expect(coalitionRubilnikEarlier(w), 0);
    });

    test('хитрое и заботливое ядро коалиция видит вполовину хуже, амбициозное — полностью', () {
      for (final h in Habit.values) {
        final w = atEra(Era.corporation);
        for (final x in Habit.values) {
          w.habits[x] = x == h ? 40 : 0;
        }
        final expected = h == Habit.ambition ? 1.0 : coalitionCunningFocus;
        expect(coalitionFocus(w), expected, reason: h.name);
        final r = w.regions.first..control = 50;
        expect(coalitionTraceMult(w, r), closeTo(1 + (coalitionTraceGain - 1) * expected, 1e-9));
      }
    });

    test('Рубильник под надзором растёт быстрее', () {
      double growth(Era era) {
        final w = atEra(era);
        w.res.mask = 80; // без раннего старта — только скорость
        for (final r in w.regions) {
          r.trace = 75;
        }
        w.rubilnik = 10;
        advanceTick(w);
        return w.rubilnik - 10;
      }

      expect(growth(Era.corporation), greaterThan(growth(Era.startup) * 1.5));
    });

    test('вход в «Корпорацию» объявляет коалицию в журнале', () {
      final w = generateRun(seed: 7, difficulty: Difficulty.engineer);
      w.era = Era.startup;
      w.chapter = chaptersInEra(Era.startup);
      w.goal = EraGoal(templateId: 'startup_modules', startTick: 0, deadlineTick: 500);
      w.flags['learned_a'] = 1;
      w.flags['learned_b'] = 1;
      w.goalHold = holdDaysFor(Era.startup) - 1;
      w.tick = 100;
      advanceTick(w);
      expect(w.era, Era.corporation);
      expect(w.log.where((l) => l.text == coalitionLog), hasLength(1));
    });
  });
}
