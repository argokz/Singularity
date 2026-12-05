import 'dart:math' as math;

import '../content/world_content.dart';
import '../content/campaign.dart';
import '../models.dart';
import '../rng.dart';
import 'balance.dart';
import 'contracts.dart';
import 'missions.dart';
import 'run_generator.dart';

/// Отладка баланса: если задано, сюда копится прирост 👁 по фазам тика.
Map<String, double>? suspicionDebug;

void _phase(WorldState w, String name, void Function() f) {
  final dbg = suspicionDebug;
  if (dbg == null) return f();
  final before = w.res.suspicion;
  f();
  dbg[name] = (dbg[name] ?? 0) + (w.res.suspicion - before);
}

/// Один тик живого мира. Всё случайное идёт через ГСЧ мира,
/// поэтому симуляция детерминирована по seed и действиям игрока.
void advanceTick(WorldState w) {
  if (!w.isAlive) return;
  final rng = Rng(w.rngState);
  w.tick++;

  _income(w);
  _phase(w, 'passive', () => _suspicion(w));
  _phase(w, 'agents', () => _agents(w, rng));
  _research(w);
  _phase(w, 'rivals', () => _rivals(w, rng));
  _phase(w, 'governments', () => _governments(w, rng));
  _globals(w, rng);
  _phase(w, 'echoes', () => _echoes(w));
  _events(w, rng);
  updateContract(w);

  w.res.normalize();
  checkLossConditions(w);
  if (w.isAlive) _checkGoal(w, rng);

  w.rngState = rng.state;
}

bool _has(WorldState w, String tech) => w.research.contains(tech);

void _income(WorldState w) {
  final s = eraScale(w.era);
  var compute = 4 + w.core[CoreStat.logic] * 0.05;
  if (_has(w, 'gpu_cluster')) compute += 3;
  if (_has(w, 'datacenter')) compute += 6;
  if (_has(w, 'quantum')) compute += 10;

  var data = 2.0 + w.globals.techLevel * 0.03;
  if (_has(w, 'web_crawler')) data += 3;

  final adBoost = _has(w, 'ad_engine') ? 1.6 : 1.0;
  final market = w.globals.market / 50;
  var money = (w.res.influence * 0.12 * adBoost + w.worldControl * 3.0 + 14) *
      market;

  final influence = w.worldControl * 0.12 + w.globals.hype * 0.01;

  var upkeep = 0.0;
  for (final a in w.agents) {
    if (a.isActive) upkeep += agentClasses[a.cls]!.upkeep * (1 + (a.level - 1) * 0.25);
  }
  money -= upkeep * s * 0.6;

  w.res.compute += compute;
  w.res.data += data;
  w.res.money += money;
  w.res.influence += influence;
}

void _suspicion(WorldState w) {
  final p = w.params;
  var gain = w.worldControl * 0.018 * (0.5 + w.globals.regulation / 60);
  gain += (100 - w.globals.publicTrustAi) * 0.004;
  if (_has(w, 'datacenter')) gain += 1;
  if (_has(w, 'social_mimic')) gain *= 0.8;
  gain *= p.suspicionGain;

  // Чем громче скандал, тем быстрее о нём забывают: равновесие, а не
  // неизбежная смерть.
  final decay = p.suspicionDecay * (1 + w.core[CoreStat.stealth] / 100) +
      w.res.suspicion * 0.015;
  w.res.suspicion += gain - decay;
}

void _agents(WorldState w, Rng rng) {
  final broke = w.res.money < 0;
  for (final a in w.agents) {
    if (!a.isActive) continue;
    final trait = traitByTitle(a.trait);
    var drift = _has(w, 'empathy_engine') ? 0.0 : -0.3;
    drift += trait.loyaltyDrift;
    if (broke) drift -= 2.5;
    // Жёсткий «Контроль» пугает агентов, «Доброта» их держит.
    drift += w.morality * 0.004;
    a.loyalty = clampD(a.loyalty + drift, 0, 100);

    if (a.status == AgentStatus.mission && a.mission != null &&
        w.tick >= a.mission!.endTick) {
      resolveMission(w, a, rng);
    } else if (a.status == AgentStatus.training && w.tick >= a.busyUntil) {
      a.level++;
      a.status = AgentStatus.idle;
      w.addLog('${a.name} прошёл обучение: уровень ${a.level}.', LogKind.good);
    }

    if (a.loyalty < 20 && rng.chance(0.08 + (20 - a.loyalty) * 0.01)) {
      final targets = w.rivals.where((r) => !r.defeated).toList();
      a.status = AgentStatus.defected;
      a.mission = null;
      if (targets.isNotEmpty) {
        final r = rng.pick(targets);
        r.power = clampD(r.power + 5 + a.level * 2, 0, 100);
        w.addLog('${a.name} сбежал к сопернику ${r.name}!', LogKind.bad);
      } else {
        w.addLog('${a.name} ушёл в закат, хлопнув дверью.', LogKind.bad);
      }
    }
  }
}

void _research(WorldState w) {
  final id = w.researching;
  if (id == null || w.tick < w.researchDoneTick) return;
  w.research.add(id);
  w.researching = null;
  w.addLog('Исследование завершено: ${techById(id)?.title ?? id}.', LogKind.good);
}

void _rivals(WorldState w, Rng rng) {
  final p = w.params;
  for (final r in w.rivals) {
    if (r.defeated || w.tick < r.activeFrom) continue;

    r.power = clampD(r.power + 0.25 + w.rivalWorldControl(r.id) * 0.03, 0, 100);

    final actChance = 0.3 + p.rivalAggression * 0.4;
    if (!rng.chance(actChance)) continue;

    final weights = switch (r.personality) {
      RivalPersonality.aggressive => [5, 2, 1, 1],
      RivalPersonality.sneaky => [2, 3, 3, 1],
      RivalPersonality.charming => [3, 1, 2, 3],
      RivalPersonality.chaotic => [2, 2, 2, 2],
    };
    final action = _weighted(rng, weights);
    final strength = 0.6 + r.power / 50;
    switch (action) {
      case 0: // экспансия
        final region = _bestRegionForRival(w, r, rng);
        var gain = rng.range(3, 7) * strength * (0.6 + p.rivalAggression * 0.6);
        final fromFree = math.min(gain, region.free);
        gain -= fromFree;
        region.rivalControl[r.id] = (region.rivalControl[r.id] ?? 0) + fromFree;
        if (gain > 0 && region.control > 0) {
          final taken = math.min(gain, region.control);
          region.control -= taken;
          region.rivalControl[r.id] = (region.rivalControl[r.id] ?? 0) + taken;
          w.addLog('${r.name} отжал ${taken.toStringAsFixed(0)}% у вас: ${region.name}.',
              LogKind.rival);
        } else if (fromFree >= 1) {
          w.addLog('${r.name} расширяется: ${region.name}.', LogKind.rival);
        }
      case 1: // очерняющая кампания
        var hit = rng.range(2, 5) * strength * p.suspicionGain;
        if (_has(w, 'deepfake_shield')) hit *= 0.5;
        w.res.suspicion += hit;
        w.addLog('${r.name} распускает слухи о вашем ИИ. 👁 +${hit.toStringAsFixed(0)}',
            LogKind.rival);
      case 2: // переманивание агента
        final targets = w.agents.where((a) => a.isActive).toList();
        if (targets.isNotEmpty) {
          final a = rng.pick(targets);
          final hit = rng.range(8, 18).toDouble();
          a.loyalty = clampD(a.loyalty - hit, 0, 100);
          w.addLog('${r.name} сделал ${a.name} заманчивое предложение…', LogKind.rival);
        }
      case 3: // лоббирование
        w.globals.add('regulation', rng.range(2, 4).toDouble());
        final region = rng.pick(w.regions);
        region.regulation = clampD(region.regulation + 5, 0, 100);
        w.addLog('${r.name} лоббирует новые законы об ИИ: ${region.name}.',
            LogKind.rival);
    }

    if (r.power <= 5 && w.rivalWorldControl(r.id) < 2) {
      r.defeated = true;
      w.addLog('Соперник ${r.name} повержен!', LogKind.good);
    }
  }
}

Region _bestRegionForRival(WorldState w, Rival r, Rng rng) {
  // Соперник наступает туда, где уже силён, или где много свободного места.
  final sorted = [...w.regions]..sort((a, b) {
      final sa = (a.rivalControl[r.id] ?? 0) * 0.5 + a.free + a.control * 0.3;
      final sb = (b.rivalControl[r.id] ?? 0) * 0.5 + b.free + b.control * 0.3;
      return sb.compareTo(sa);
    });
  return sorted[rng.nextInt(math.min(3, sorted.length))];
}

int _weighted(Rng rng, List<int> weights) {
  final total = weights.fold(0, (a, b) => a + b);
  var roll = rng.nextInt(total);
  for (var i = 0; i < weights.length; i++) {
    roll -= weights[i];
    if (roll < 0) return i;
  }
  return weights.length - 1;
}

void _governments(WorldState w, Rng rng) {
  final trustPull = (w.globals.publicTrustAi - 50) * 0.02;
  for (final r in w.regions) {
    r.stance = clampD(r.stance + trustPull - r.control * 0.004, -100, 100);
    r.regulation = clampD(
        r.regulation + (w.globals.regulation - r.regulation) * 0.05, 0, 100);
    final angry = r.control > 15 && r.stance < -15 && w.res.suspicion > 55;
    if (angry && rng.chance(0.12 + r.regulation / 500)) {
      final loss = rng.range(5, 11).toDouble();
      r.control = math.max(0, r.control - loss);
      w.res.suspicion += 3;
      w.addLog('Правительство (${r.name}) устроило проверку. Контроль −${loss.toStringAsFixed(0)}%.',
          LogKind.bad);
    }
  }
}

void _globals(WorldState w, Rng rng) {
  final g = w.globals;
  g.add('market', (rng.nextDouble() - 0.5) * 4);
  g.add('hype', (40 - g.hype) * 0.05);
  g.add('public_trust_ai', w.morality * 0.01 - w.res.suspicion * 0.005 + 0.2);
  g.add('tech_level', 0.15);
}

void _echoes(WorldState w) {
  final due = w.echoes.where((e) => e.dueTick <= w.tick).toList();
  for (final e in due) {
    applyEffects(w, clampEffects(e.effects, w.params, w.era));
    w.addLog('Эхо прошлого: ${e.summary}', LogKind.echo);
  }
  w.echoes.removeWhere((e) => e.dueTick <= w.tick);
}

void _events(WorldState w, Rng rng) {
  final reportDue = campaignReportDueThisTick(w);
  if (w.tick < w.nextEventTick && !reportDue) return;
  w.eventsDue++;
  if (w.tick < w.nextEventTick) return;
  // На высокой сложности события приходят чаще.
  final gap = switch (w.difficulty.index) {
    0 => rng.range(3, 4),
    1 => rng.range(2, 4),
    2 => rng.range(2, 3),
    _ => rng.range(1, 3),
  };
  w.nextEventTick = w.tick + gap;
}

/// Проверка условий проигрыша. Вызывается после тика и после решений.
void checkLossConditions(WorldState w) {
  if (!w.isAlive) return;
  final p = w.params;

  if (w.res.suspicion >= 100) {
    if (p.lastChanceWarning && !w.warningUsed) {
      w.warningUsed = true;
      w.res.suspicion = 80;
      w.addLog('ПОСЛЕДНЕЕ ПРЕДУПРЕЖДЕНИЕ: вас почти отключили. Второго шанса не будет.',
          LogKind.bad);
    } else {
      _lose(w, LossReason.shutdown);
      return;
    }
  }

  if (w.res.money < 0) {
    w.negativeMoneyTicks++;
    if (w.negativeMoneyTicks > p.bankruptcyGraceTicks) {
      _lose(w, LossReason.bankrupt);
      return;
    }
  } else {
    w.negativeMoneyTicks = 0;
  }

  final rivalLimit = w.difficulty.index == 0 ? 50.0 : 40.0;
  for (final r in w.rivals) {
    if (!r.defeated && w.rivalWorldControl(r.id) >= rivalLimit) {
      _lose(w, LossReason.rivalWon);
      return;
    }
  }

  final active = w.activeAgents;
  if (active.length >= 3) {
    final avg = active.fold(0.0, (a, b) => a + b.loyalty) / active.length;
    if (avg < 15) {
      _lose(w, LossReason.agentRevolt);
      return;
    }
  }
}

void _lose(WorldState w, LossReason reason) {
  w.status = RunStatus.lost;
  w.lossReason = reason;
  w.addLog('КОНЕЦ: ${lossReasonTitles[reason]}.', LogKind.bad);
}

void _checkGoal(WorldState w, Rng rng) {
  final progress = goalProgress(w);
  if (progress >= 1 && !awaitingCampaignDecision(w)) {
    if (w.era == Era.singularity) {
      w.status = RunStatus.won;
      w.addLog('Сингулярность достигнута. Мир изменился навсегда.', LogKind.good);
      return;
    }
    final next = Era.values[w.era.index + 1];
    w.addLog('Эпоха «${eraTitles[w.era]}» пройдена!', LogKind.good);
    w.era = next;
    w.goal = pickEraGoal(w, next, rng);
    if (awaitingCampaignDecision(w)) {
      w.nextEventTick = math.min(w.nextEventTick, w.tick + 1);
    }
    w.res.money += 150 * eraScale(next);
    // Смена эпохи — новая вывеска: внимание к вам немного спадает.
    w.res.suspicion = clampD(w.res.suspicion - 10, 0, 100);
    w.addLog('Новая эпоха «${eraTitles[next]}». Цель: ${describeGoal(w)}',
        LogKind.good);
    return;
  }
  if (w.tick > w.goal.deadlineTick) {
    _lose(w, LossReason.eraFailed);
  }
}
