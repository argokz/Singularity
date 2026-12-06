import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/content/megaprojects.dart';
import 'package:voskhod/core/sim/compute.dart';
import 'package:voskhod/core/sim/megaprojects.dart';
import 'package:voskhod/core/sim/rival_deals.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

WorldState fresh() => generateRun(seed: 31, difficulty: Difficulty.engineer);

void main() {
  test('сбой от события — не больше 15% мощности и на 3 дня', () {
    final w = fresh();
    final before = capacity(w);
    applyEffects(w, {'compute': -1000});
    expect(capacity(w), closeTo(before * (1 - maxOutageShare), 0.01));
    expect(w.rent.last.untilTick, w.tick + outageDays);
  });

  test('аренда не умножается на бонус модулей мощности', () {
    final w = fresh();
    w.research.add('quantum');
    w.activeModules.add('quantum');
    final base = capacity(w);
    w.rent.add(Rent(10, w.tick + 5));
    expect(capacity(w), closeTo(base + 10, 1e-9));
  });

  test('мировое регулирование без поводов возвращается к 35', () {
    final w = fresh();
    w.globals.regulation = 80;
    for (var i = 0; i < 30; i++) {
      advanceTick(w);
      w.pending.clear();
    }
    expect(w.globals.regulation, lessThan(70));
  });

  test('при тревоге 40–60 Рубильник медленно откатывается', () {
    final w = fresh();
    for (final r in w.regions) {
      r.trace = 50;
    }
    w.rubilnik = 30;
    advanceTick(w);
    expect(w.rubilnik, lessThan(30));
  });

  test('за 2 дня до конца аренды приходит предупреждение', () {
    final w = fresh();
    w.res.money = 1000;
    rentCapacity(w, 10);
    for (var i = 0; i < rentDays - 2; i++) {
      advanceTick(w);
      w.pending.clear();
    }
    expect(w.log.any((l) => l.text.contains('закончится через 2 дн.')), isTrue);
  });

  test('падение лояльности ниже 35 предупреждает игрока', () {
    final w = fresh();
    w.res.money = 1000;
    final a = w.agent(hireAgent(w, AgentClass.marketer, '').message)!;
    a.loyalty = 35.1;
    advanceTick(w);
    expect(w.log.any((l) => l.text.contains('теряет веру')), isTrue);
  });

  test('сроки эпох строже от «Стажёра» к «Архитектору»', () {
    // «Сингулярность» трудна следом и Рубильником, а не сроками
    final m = [for (final d in Difficulty.values) d.params.eraDeadlineMultiplier];
    expect(m[1], lessThanOrEqualTo(m[0]));
    expect(m[2], lessThanOrEqualTo(m[1]));
  });

  test('поздние рычаги дороже на трудных уровнях, «Стажёр» без наценки', () {
    final m = [for (final d in Difficulty.values) d.params.leverCostMult];
    expect(m.first, 1.0);
    for (var i = 1; i < m.length; i++) {
      expect(m[i], greaterThanOrEqualTo(m[i - 1]));
    }
    final easy = generateRun(seed: 7, difficulty: Difficulty.intern)..era = Era.singularity;
    final hard = generateRun(seed: 7, difficulty: Difficulty.architect)..era = Era.singularity;
    expect(cartelCost(hard), closeTo(cartelCost(easy) * m[2], 1e-9));
    expect(absorbCost(hard).money, closeTo(absorbCost(easy).money * m[2], 1e-9));
    final stage = megaprojects.first.stages.first;
    expect(stageCost(hard, stage).money, closeTo(stageCost(easy, stage).money * m[2], 1e-9));
  });
}
