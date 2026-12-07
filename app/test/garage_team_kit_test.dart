import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/compute.dart';
import 'package:voskhod/core/sim/run_generator.dart';

/// Учебная цель «Собрать команду из 3 агентов» не должна сама включать
/// ТРОТТЛИНГ: раньше стартовый модуль ⚡3 + три агента по ⚡3 = 12 при
/// стартовой мощности 8–9.
void main() {
  WorldState withAgentsGoal(int seed, {String? country, Difficulty d = Difficulty.intern}) {
    final w = generateRun(seed: seed, difficulty: d, country: country);
    w.goal = EraGoal(templateId: 'garage_agents', startTick: w.tick, deadlineTick: w.tick + 30);
    grantGoalKit(w);
    return w;
  }

  void hireThree(WorldState w) {
    w.res.money = 100000;
    for (var i = 0; i < 3; i++) {
      final cls = AgentClass.values.firstWhere((c) => hireBlocker(w, c) == null);
      expect(hireAgent(w, cls, '').ok, isTrue);
    }
    expect(w.activeAgents, hasLength(3));
  }

  test('без ноутбуков три агента в гараже — это троттлинг (исходная ловушка)', () {
    // seed 9: цель «3 агента» и мощность 8 (у двух третей стартов она 8–9)
    final w = generateRun(seed: 9, difficulty: Difficulty.engineer);
    expect(w.goal.templateId, 'garage_agents');
    w.flags.remove(teamKitFlag);
    hireThree(w);
    // цифры из плейтеста: модуль ⚡3 + 3 × ⚡3 = 12 при мощности около 8–9
    expect(agentFlopsAt(1), 3);
    expect(load(w), greaterThanOrEqualTo(12));
    expect(capacity(w), lessThan(12));
    expect(isThrottling(w), isTrue);
  });

  test('цель «3 агента» приносит ноутбуки: команда из трёх без троттлинга', () {
    for (final c in countries) {
      for (var seed = 0; seed < 40; seed++) {
        for (final d in Difficulty.values) {
          final w = withAgentsGoal(seed, country: c.id, d: d);
          hireThree(w);
          expect(isThrottling(w), isFalse,
              reason: '${c.id} seed $seed ${d.name}: ${load(w)} / ${capacity(w)}');
        }
      }
    }
  });

  test('ноутбуки выдаются один раз, видны в журнале и переживают сохранение', () {
    final w = withAgentsGoal(9);
    final before = capacity(w);
    grantGoalKit(w);
    expect(capacity(w), before, reason: 'второй раз мощность не прибавляется');
    expect(w.log.where((l) => l.text.contains('старые ноутбуки')), hasLength(1));
    final back = WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);
    expect(teamKitFlopsOf(back), teamKitFlops);
    // ноутбуки не исчезают со сменой цели: иначе троттлинг пришёл бы позже
    back.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: 30);
    expect(capacity(back), closeTo(before, 1e-9));
  });

  test('другие цели гаража ноутбуков не дают', () {
    for (var seed = 0; seed < 200; seed++) {
      final w = generateRun(seed: seed, difficulty: Difficulty.engineer);
      expect(w.flags.containsKey(teamKitFlag), w.goal.templateId == 'garage_agents',
          reason: 'seed $seed: ${w.goal.templateId}');
    }
  });
}
