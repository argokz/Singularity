import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/bot.dart';
import 'package:voskhod/core/sim/run_generator.dart';

/// Бот баланса пользуется рычагами эпох, иначе проценты побед не отражают игру.
void main() {
  const all = {
    'codex',
    'product',
    'deals',
    'projects',
    'rescue',
    'pairs',
    'idea',
    'contracts',
  };

  BotRunResult firstWin() {
    for (var i = 0; i < 40; i++) {
      final r = simulateRun(1000 + i * 7919, runFactory(Difficulty.intern, withCampaign: true));
      if (r.status == RunStatus.won) return r;
    }
    fail('бот не выиграл ни одного забега');
  }

  test('победный забег: директивы, продукт и мировые проекты', () {
    final w = firstWin().world;
    expect(w.codex.length, 3, reason: 'директива в каждой эпохе после «Гаража»');
    expect(w.product, isNotEmpty);
    expect(w.projectStages.values.fold(0, (a, b) => a + b), greaterThan(0));
  });

  test('с --skip рычаги не трогаются', () {
    for (var i = 0; i < 10; i++) {
      final r = simulateRun(1000 + i * 7919, runFactory(Difficulty.intern, withCampaign: true),
          skip: all);
      expect(r.world.codex, isEmpty);
      expect(r.world.product, isEmpty);
      expect(r.world.projectStages, isEmpty);
      expect(r.world.rivals.where((x) => x.absorbed || x.cartelUntil > 0), isEmpty);
      expect(r.world.lastContractSlot, -1, reason: 'контракты не принимались');
      expect(r.world.agents.where((a) => a.mission?.partnerId.isNotEmpty ?? false), isEmpty);
      expect(r.levers.keys.toSet().intersection({'pairs', 'idea', 'buyout', 'contracts'}), isEmpty);
    }
  });

  /// Какими рычагами бот воспользовался хотя бы раз за первые [runs] забегов.
  Map<String, int> leversUsed(Difficulty d, int runs, {Set<String> skip = const {}}) {
    final out = <String, int>{};
    for (var i = 0; i < runs; i++) {
      final r = simulateRun(1000 + i * 7919, runFactory(d, withCampaign: true), skip: skip);
      r.levers.forEach((k, v) => out[k] = (out[k] ?? 0) + v);
    }
    return out;
  }

  test('бот берёт напарников, свою идею ядра, выкуп доли и контракты', () {
    final intern = leversUsed(Difficulty.intern, 80);
    expect(intern['pairs'] ?? 0, greaterThan(0), reason: 'пары в закрытых регионах');
    expect(intern['idea'] ?? 0, greaterThan(0), reason: 'своя идея ядра при 🧠 > 25');
    expect(intern['contracts'] ?? 0, greaterThan(0));
    // бот берёт только посильные контракты: почти все выполнены
    expect(intern['contracts_done']!, greaterThanOrEqualTo(intern['contracts']! * 0.8));
    final hard = leversUsed(Difficulty.singularity, 20);
    expect(hard['buyout'] ?? 0, greaterThan(0), reason: 'выкуп доли, когда соперник держит регион');
  });

  test('на «Инженере» и выше идеи ядра и выкуп долей — заметные рычаги', () {
    // цель баланса: в среднем ≥ 1 идеи и заметный выкуп долей. На 400 забегах
    // выкуп — 0.36–0.52 за забег (с личными историями и без), поэтому планка
    // 0.4: на 80 забегах 0.5 колебалась у самой границы
    for (final d in [Difficulty.engineer, Difficulty.architect]) {
      const runs = 80;
      var ideaRuns = 0, buyoutRuns = 0, ideas = 0, buyouts = 0;
      for (var i = 0; i < runs; i++) {
        final r = simulateRun(1000 + i * 7919, runFactory(d, withCampaign: true));
        ideas += r.levers['idea'] ?? 0;
        buyouts += r.levers['buyout'] ?? 0;
        if ((r.levers['idea'] ?? 0) > 0) ideaRuns++;
        if ((r.levers['buyout'] ?? 0) > 0) buyoutRuns++;
      }
      expect(ideas, greaterThanOrEqualTo(runs), reason: '${d.name}: идеи ядра');
      expect(ideaRuns, greaterThanOrEqualTo(runs ~/ 2), reason: '${d.name}: идеи в половине забегов');
      expect(buyouts, greaterThanOrEqualTo(runs * 2 ~/ 5), reason: '${d.name}: выкуп долей');
      expect(buyoutRuns, greaterThanOrEqualTo(5), reason: '${d.name}: выкуп не в одном забеге');
    }
  });

  group('выкуп доли', () {
    /// «Корпорация», денег с запасом, у соперника 30% в регионе, где у нас 10%.
    ({WorldState w, Region region}) corp(String goal) {
      final w = generateRun(seed: 7, difficulty: Difficulty.engineer);
      w.era = Era.corporation;
      w.tick = 200;
      w.goal = EraGoal(templateId: goal, startTick: 200, deadlineTick: 260);
      w.res.money = 3000;
      w.res.mask = 60;
      for (final r in w.regions) {
        r.rivalControl.clear();
        r.trace = 10;
      }
      w.rivals
        ..clear()
        ..add(Rival(id: 'r1', name: 'Нейрон', personality: RivalPersonality.sneaky, power: 40));
      final region = w.regions[1]
        ..control = 10
        ..rivalControl['r1'] = 30;
      return (w: w, region: region);
    }

    int buyouts(WorldState w) {
      final bot = BalanceBot();
      bot.act(w, Rng(1));
      return bot.used['buyout'] ?? 0;
    }

    test('бот выкупает долю, когда цели эпохи нужен регион', () {
      for (final goal in ['corp_world', 'corp_three', 'sing_regions']) {
        final (:w, :region) = corp(goal);
        expect(buyouts(w), 1, reason: goal);
        expect(region.rivalControl['r1'], 20, reason: goal);
      }
    });

    test('не выкупает без нужды для цели, при высоком следе и без запаса денег', () {
      expect(buyouts(corp('corp_research').w), 0, reason: 'цели не нужны регионы');

      final hot = corp('corp_world');
      hot.region.trace = botBuyoutMaxTrace - 1; // после сделки след перевалит порог
      expect(buyouts(hot.w), 0);

      final poor = corp('corp_world');
      poor.w.res.money = 60.0 * (1 + Era.corporation.index) * botBuyoutRichness - 1;
      expect(buyouts(poor.w), 0);
    });
  });

  test('бот не нарушает Кодекс, пока есть свободный вариант', () {
    // codexLocks всегда оставляет свободным хотя бы один вариант
    expect(leversUsed(Difficulty.engineer, 20)['codex_break'], isNull);
  });

  test('без своей идеи ядра бот выбирает только обычные варианты', () {
    for (var i = 0; i < 80; i++) {
      final r = simulateRun(1000 + i * 7919, runFactory(Difficulty.intern, withCampaign: true),
          skip: {'idea'});
      expect(r.levers['idea'], isNull);
      expect(r.world.log.where((l) => l.text.contains('→ идея ')), isEmpty);
    }
  });
}
