import '../content/world_content.dart';
import '../content/campaign.dart';
import '../difficulty.dart';
import '../models.dart';
import '../rng.dart';
import 'actions.dart';
import 'balance.dart';
import 'missions.dart';
import 'run_generator.dart';
import 'world_tick.dart';

/// Синтетическое событие для бота и тестов (без Claude).
/// Один вариант обычно безопасный, другой — жадный и рискованный.
StoryEvent syntheticEvent(WorldState w, Rng rng) {
  final s = 10.0 * (1 + w.era.index);
  Effects greedy() => {
        'money': rng.range(5, 15) * s,
        'influence': rng.range(2, 8) * s / 2,
        'suspicion': rng.range(4, 14).toDouble(),
        'morality': -rng.range(3, 10).toDouble(),
      };
  Effects safe() => {
        'money': -rng.range(0, 6) * s,
        'suspicion': -rng.range(0, 6).toDouble(),
        'morality': rng.range(2, 8).toDouble(),
      };
  Effects wild() => {
        'compute': rng.range(-5, 12) * s,
        'data': rng.range(-5, 12) * s,
        'suspicion': rng.range(-4, 10).toDouble(),
      };
  final choices = [
    Choice(label: 'Жадно', effects: greedy()),
    Choice(label: 'Осторожно', effects: safe()),
    if (rng.chance(0.5))
      Choice(
        label: 'Рискнуть',
        effects: wild(),
        hiddenConsequence: 'риск аукнулся',
        delayedEffects: {'suspicion': rng.range(-3, 8).toDouble()},
      ),
  ];
  return StoryEvent(
    id: w.newId('e'),
    title: 'Синтетика ${w.tick}',
    text: '',
    speaker: '',
    artKey: 'scene_generic',
    deadlineClass: rng.pick(DeadlineClass.values),
    choices: choices,
    fingerprint: 'synthetic-${w.tick}',
    defaultChoice: 0,
  );
}

/// Простой, но разумный бот-игрок. [skill] 0..1: насколько он аккуратен.
class BalanceBot {
  final double skill;
  BalanceBot({this.skill = 0.7});

  /// Решения: обычно выбирает вариант с лучшей оценкой с поправкой на
  /// подозрение; иногда ошибается или не успевает.
  void decide(WorldState w, Rng rng) {
    for (final p in [...w.pending]) {
      if (rng.chance(0.06 * (1 - skill) + 0.01)) {
        resolveDecision(w, p.event.id, 0, timedOut: true);
        continue;
      }
      var best = 0;
      var bestScore = double.negativeInfinity;
      for (var i = 0; i < p.event.choices.length; i++) {
        final e = p.event.choices[i].effects;
        final danger = (w.res.suspicion / 100) * 3;
        var score = (e['money'] ?? 0) / 20 +
            (e['influence'] ?? 0) / 15 +
            (e['compute'] ?? 0) / 30 +
            (e['data'] ?? 0) / 30 -
            (e['suspicion'] ?? 0) * (1 + danger);
        score += (rng.nextDouble() - 0.5) * 10 * (1 - skill);
        if (score > bestScore) {
          bestScore = score;
          best = i;
        }
      }
      resolveDecision(w, p.event.id, best);
    }
  }

  void act(WorldState w, Rng rng) {
    if (!w.isAlive) return;
    final goal = w.goal.templateId;
    final reserve = 60.0 * (1 + w.era.index);

    // Подработка: когда денег мало или цель — накопить денег.
    final computeKeep = trainCost(w).compute * 2;
    if ((w.res.money < reserve || goal == 'garage_money') &&
        w.res.compute > computeKeep + 20 &&
        w.res.suspicion < 75) {
      sellCompute(w, (w.res.compute - computeKeep) * 0.7);
    }

    // Исследования: под цель «изучить технологии» — в приоритете.
    if (w.researching == null &&
        (goal == 'corp_research' || w.res.money > reserve)) {
      final available = techs.where((t) => researchBlocker(w, t) == null).toList()
        ..sort((a, b) => (a.costCompute + a.costData).compareTo(b.costCompute + b.costData));
      if (available.isNotEmpty) startResearch(w, available.first.id);
    }

    // Найм.
    final hireReserve = goal == 'garage_money' ? 450.0 : reserve;
    final wantAgents = goal == 'garage_agents' ? 3 : (w.era.index + 2);
    if (w.activeAgents.length < wantAgents || goal == 'garage_agents') {
      final order = [
        AgentClass.hacker,
        AgentClass.marketer,
        AgentClass.blogger,
        AgentClass.diplomat,
        AgentClass.scientist,
      ];
      for (final cls in rng.shuffled(order)) {
        final cost = hireCost(w, cls);
        final keep = goal == 'garage_agents' ? 0 : hireReserve;
        if (hireBlocker(w, cls) == null && w.res.money - cost.money >= keep) {
          hireAgent(w, cls, '');
          break;
        }
      }
    }

    // Тренировка ядра.
    final tc = trainCost(w);
    final trainFactor = goal == 'garage_core' ? 1.0 : 3.0;
    for (var i = 0; i < (goal == 'garage_core' ? 3 : 1); i++) {
      if (w.res.compute >= tc.compute * trainFactor &&
          w.res.data >= tc.data * trainFactor) {
        CoreStat stat;
        if (w.res.suspicion > 50) {
          stat = CoreStat.stealth;
        } else {
          final sorted = [...CoreStat.values]..sort((a, b) => w.core[a].compareTo(w.core[b]));
          stat = sorted.first;
        }
        trainCore(w, stat, 0.4 + rng.nextDouble() * 0.6 * skill + 0.2);
      }
    }

    // Миссии.
    // Осторожный игрок притормаживает, когда 👁 высокое.
    final limit = 45 + 25 * (1 - skill);
    final cautious = w.res.suspicion > limit;
    final frozen = w.res.suspicion > limit + 20;
    var missionsThisTick = 0;
    for (final a in w.agents.where((a) => a.isIdle).toList()) {
      if (a.loyalty < 35 && w.res.money > agentTrainingCost(w, a) + reserve) {
        trainAgent(w, a.id);
        continue;
      }
      if (frozen) continue;
      if (cautious &&
          (a.cls == AgentClass.hacker || missionsThisTick >= 1)) {
        continue;
      }
      missionsThisTick++;
      final types = agentClasses[a.cls]!.missions;
      var bestType = types.first;
      Region? bestRegion;
      var bestValue = double.negativeInfinity;
      for (final t in types) {
        for (final r in w.regions) {
          final chance = missionChance(w, a, t, r);
          var value = chance;
          if (t == MissionType.infiltrate) {
            value += (r.free + r.rivalTotal * 0.5) / 100 * r.weight * 4;
          }
          if (t == MissionType.sabotage) {
            value += r.rivalTotal / 60;
            final target = w.goal.param;
            if (goal == 'startup_beat_rival' && (r.rivalControl[target] ?? 0) > 0) {
              value += 1;
            }
          }
          if (w.goal.param == r.id) value += 0.4;
          if (goal == 'corp_three' && r.control >= 15 && r.control < 35) value += 0.5;
          if (value > bestValue) {
            bestValue = value;
            bestType = t;
            bestRegion = r;
          }
        }
      }
      if (bestRegion != null) startMission(w, a.id, bestType, bestRegion.id);
    }
  }
}

class BotRunResult {
  final RunStatus status;
  final LossReason reason;
  final int ticks;
  final Era era;

  /// Цель, на которой закончился забег.
  final String goalId;
  final double goalProgress;
  final WorldState world;

  /// Откуда бралось подозрение (сумма приростов по источникам).
  final Map<String, double> suspicion;
  const BotRunResult(this.status, this.reason, this.ticks, this.era,
      this.goalId, this.goalProgress, this.world, this.suspicion);
}

/// Прогоняет один забег ботом до конца (или до [maxTicks]).
BotRunResult simulateRun(int seed, WorldState Function(int seed) create,
    {double skill = 0.7, int maxTicks = 400}) {
  final w = create(seed);
  final rng = Rng(seed ^ 0x5bd1e995);
  final bot = BalanceBot(skill: skill);
  final tickMinutes = w.params.tickMinutes.toDouble();
  final sus = <String, double>{'events': 0, 'actions': 0, 'world': 0};
  void track(String k, void Function() f) {
    final before = w.res.suspicion;
    f();
    sus[k] = sus[k]! + (w.res.suspicion - before);
  }

  while (w.isAlive && w.tick < maxTicks) {
    while (w.eventsDue > 0) {
      final chapter = campaignEvent(w);
      enqueueEvent(w, chapter == null ? syntheticEvent(w, rng) : eventToGameUnits(chapter, w.era));
    }
    track('events', () => bot.decide(w, rng));
    track('actions', () => bot.act(w, rng));
    // время на решения истекает так же, как в реальной игре
    for (final p in w.pending) {
      p.minutesLeft -= tickMinutes;
    }
    track('world', () => advanceTick(w));
  }
  return BotRunResult(w.status, w.lossReason, w.tick, w.era, w.goal.templateId,
      goalProgress(w), w, sus);
}

/// Удобный конструктор забега для бота.
WorldState Function(int) runFactory(Difficulty difficulty, {bool withCampaign = false}) =>
    (seed) => generateRun(seed: seed, difficulty: difficulty, withCampaign: withCampaign);
