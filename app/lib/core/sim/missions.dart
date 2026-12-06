import 'dart:math' as math;

import '../content/world_content.dart';
import '../models.dart';
import '../content/campaign.dart';
import '../rng.dart';
import 'balance.dart';
import 'compute.dart';
import '../content/modules.dart';

/// Шанс успеха миссии.
double missionChance(WorldState w, Agent a, MissionType type, Region region) {
  final info = missionInfos[type]!;
  final cls = agentClasses[a.cls]!;
  var c = info.baseSuccess;
  c += (a.level - 1) * 0.05;
  c += w.core[cls.keyStat] / 250;
  c += traitByTitle(a.trait).successBonus;
  c += region.stance / 500;
  c -= region.regulation / 400;
  c -= w.difficulty.index * 0.03;
  c += moduleMissionBonus(w, type);
  if (region.closed) c -= 0.12; // цензура: всё сложнее
  // троттлинг: перегруженная модель работает хуже
  c *= 0.5 + 0.5 * throttle(w);
  return clampD(c, 0.08, 0.92);
}

/// Разрешает завершившуюся миссию.
void resolveMission(WorldState w, Agent a, Rng rng) {
  final m = a.mission!;
  final info = missionInfos[m.type]!;
  final region = w.region(m.regionId) ?? w.regions.first;
  final trait = traitByTitle(a.trait);
  final s = eraScale(w.era);
  final susMult = trait.suspicionMultiplier * w.params.suspicionGain;
  // галлюцинации: модель может «сбредить» даже на удачной миссии
  final glitch = rng.chance(w.hallucination / 400);

  a.mission = null;
  a.status = AgentStatus.idle;

  if (!glitch && rng.chance(m.successChance)) {
    // Поздние эпохи — масштабнее операции.
    final power = (1 + (a.level - 1) * 0.12) * (1 + w.era.index * 0.35);
    switch (m.type) {
      case MissionType.infiltrate:
        final gain = rng.range(3, 6) * power;
        final got = gainControl(region, gain, world: w);
        w.addLog('${a.name}: проникновение удалось. ${region.name} +${got.toStringAsFixed(0)}%.',
            LogKind.good);
      case MissionType.sabotage:
        final rivals = region.rivalControl.entries.where((e) => e.value > 0.5).toList()
          ..sort((x, y) => y.value.compareTo(x.value));
        if (rivals.isEmpty) {
          w.addLog('${a.name}: у соперников в регионе «${region.name}» нет сил — бить некого.',
              LogKind.info);
        } else {
          final rid = rivals.first.key;
          final cut = math.min(rivals.first.value, rng.range(8, 14) * power);
          region.rivalControl[rid] = rivals.first.value - cut;
          final r = w.rival(rid);
          if (r != null) r.power = clampD(r.power - rng.range(4, 8) * power, 0, 100);
          w.addLog('${a.name}: диверсия удалась — у соперника ${r?.name ?? rid} −${cut.toStringAsFixed(0)}% в регионе «${region.name}».',
              LogKind.good);
        }
      case MissionType.campaign:
        final mask = rng.range(2, 4).toDouble();
        w.res.mask += mask;
        gainControl(region, rng.range(1, 2) * power, world: w);
        w.globals.add('public_trust_ai', 1);
        w.addLog('${a.name}: кампания в регионе ${region.name}. 🛡 +${mask.toStringAsFixed(0)}',
            LogKind.good);
      case MissionType.negotiate:
        region.stance = clampD(region.stance + rng.range(15, 25), -100, 100);
        region.regulation = clampD(region.regulation - rng.range(8, 12), 0, 100);
        w.globals.add('regulation', -1);
        gainControl(region, rng.range(1, 2) * power, world: w);
        w.addLog('${a.name}: переговоры в регионе ${region.name} прошли тепло.',
            LogKind.good);
      case MissionType.research:
        final d = rng.range(25, 45) * s * power;
        w.res.data += d;
        if (w.researching != null) w.researchDoneTick -= 1;
        w.globals.add('tech_level', 1);
        w.addLog('${a.name}: собрано 📊 +${d.toStringAsFixed(0)}.', LogKind.good);
      case MissionType.hype:
        w.globals.add('hype', rng.range(4, 8).toDouble());
        final money = rng.range(30, 60) * s * power;
        gainControl(region, rng.range(1, 2) * power * 0.7, world: w);
        w.res.mask += rng.range(1, 3).toDouble();
        w.res.money += money;
        w.addLog('${a.name}: ролик завирусился! 💰 +${money.toStringAsFixed(0)}',
            LogKind.good);
    }
    region.trace = clampD(region.trace + info.suspicionOnSuccess * susMult, 0, 100);
    recordCampaignDelivery(w, contract: false);
    a.xp += 1;
    a.loyalty = clampD(a.loyalty + 3, 0, 100);
    if (a.xp >= a.level * 3) {
      a.xp = 0;
      a.level++;
      w.addLog('${a.name} ${g(a.gender, 'получил', 'получила')} уровень ${a.level}.', LogKind.good);
    }
  } else {
    region.trace = clampD(region.trace + info.suspicionOnFail * susMult, 0, 100);
    if (glitch) {
      w.res.mask -= 2;
      w.addLog('${a.name}: модель сгаллюцинировала посреди операции.', LogKind.bad);
    }
    a.loyalty = clampD(a.loyalty - 5, 0, 100);
    final captureChance = 0.12 + region.regulation / 500;
    if (rng.chance(captureChance)) {
      a.status = AgentStatus.captured;
      w.addLog('${a.name} ${g(a.gender, 'попался', 'попалась')} в регионе «${region.name}». Агент потерян.',
          LogKind.bad);
    } else {
      w.addLog('${a.name}: задание «${info.title}» провалено. 👁 След в регионе растёт.', LogKind.bad);
    }
  }
  w.res.normalize();
}

/// Увеличивает контроль игрока в регионе: сначала за счёт свободной доли,
/// потом отнимая у соперников. Возвращает фактический прирост.
double gainControl(Region region, double amount, {WorldState? world}) {
  final before = region.control;
  var left = amount;
  final fromFree = math.min(left, region.free);
  region.control += fromFree;
  left -= fromFree;
  if (left > 0) {
    final total = region.rivalTotal;
    if (total > 0) {
      final take = math.min(left, total);
      for (final key in region.rivalControl.keys.toList()) {
        final share = region.rivalControl[key]! / total;
        region.rivalControl[key] = math.max(0, region.rivalControl[key]! - take * share);
      }
      region.control += take;
      left -= take;
    }
  }
  region.control = clampD(region.control, 0, 100);
  if (before <= 50 && region.control > 50) {
    world?.addLog(
      'Контроль над регионом «${region.name}» перешёл к ядру.',
      LogKind.good,
      ReplayClip.regionCapture,
    );
  }
  return amount - left;
}
