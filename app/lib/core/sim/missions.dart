import 'dart:math' as math;

import '../activities/route_case.dart';
import '../content/world_content.dart';
import '../l10n.dart';
import '../models.dart';
import '../content/campaign.dart';
import '../content/codex.dart';
import '../rng.dart';
import 'ai_mind.dart';
import 'balance.dart';
import 'compute.dart';
import 'core_character.dart';
import 'partners.dart';
import 'rescue.dart';
import '../content/modules.dart';
import 'agent_dreams.dart';

/// Шанс успеха миссии. [ignoreCensorship] снимает штраф закрытого региона
/// (связка «Тихий вход», см. `sim/partners.dart`).
double missionChance(WorldState w, Agent a, MissionType type, Region region,
    {bool ignoreCensorship = false}) {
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
  c += codexMissionBonus(w, type);
  if (region.closed && !ignoreCensorship) c -= censorshipPenalty; // цензура: всё сложнее
  // троттлинг: перегруженная модель работает хуже
  c *= 0.5 + 0.5 * throttle(w);
  return clampD(c, 0.08, 0.92);
}

/// Множитель роста 👁 следа от задания агента [a].
double missionTraceMult(WorldState w, Agent a) =>
    traitByTitle(a.trait).suspicionMultiplier *
    w.params.suspicionGain *
    codexProduct(w, (d) => d.traceGainMult) *
    characterTraceMult(w);

/// Опыт и лояльность за удачное задание (с повышением уровня).
void grantMissionXp(WorldState w, Agent a) {
  a.xp += 1;
  a.loyalty = clampD(a.loyalty + 3, 0, 100);
  if (a.xp >= a.level * 3) {
    a.xp = 0;
    a.level++;
    w.addLog(
        tr('${a.name} ${g(a.gender, 'получил', 'получила')} уровень ${a.level}.',
            '${a.name} reached level ${a.level}.'),
        LogKind.good);
    dreamsOnLevel(w, a);
  }
}

/// Разрешает завершившуюся миссию.
void resolveMission(WorldState w, Agent a, Rng rng) {
  final m = a.mission!;
  if (m.type == MissionType.rescue) {
    resolveRescue(w, a, rng);
    return;
  }
  final info = missionInfos[m.type]!;
  final region = w.region(m.regionId) ?? w.regions.first;
  final s = eraScale(w.era);
  // напарник (если он ещё на задании) делит с ведущим итог
  final partner = missionPartner(w, a);
  final combo = partner == null ? null : pairComboInfo(a.cls, partner.cls);
  final susMult = missionTraceMult(w, a) * (combo?.traceMult ?? 1);
  // галлюцинации: модель может «сбредить» даже на удачной миссии
  final glitch = rng.chance(w.hallucination / 400);

  a.mission = null;
  a.status = AgentStatus.idle;
  if (partner != null) {
    partner.mission = null;
    partner.status = AgentStatus.idle;
  }

  if (!glitch && rng.chance(m.successChance)) {
    // Поздние эпохи — масштабнее операции.
    final power = (1 + (a.level - 1) * 0.12) * (1 + w.era.index * 0.35);
    final dataBefore = w.res.data;
    final moneyBefore = w.res.money;
    switch (m.type) {
      case MissionType.infiltrate:
        final gain = rng.range(3, 6) * power * homeTurfMult(w, region) * characterInfiltrateMult(w);
        final got = gainControl(region, gain, world: w);
        w.addLog(tr('${a.name}: проникновение удалось. ${region.name} +${got.toStringAsFixed(0)}%.', '${a.name}: infiltration succeeded. ${region.name} +${got.toStringAsFixed(0)}%.'),
            LogKind.good);
      case MissionType.sabotage:
        final rivals = region.rivalControl.entries.where((e) => e.value > 0.5).toList()
          ..sort((x, y) => y.value.compareTo(x.value));
        if (rivals.isEmpty) {
          w.addLog(tr('${a.name}: у соперников в регионе «${region.name}» нет сил — бить некого.', '${a.name}: rivals in "${region.name}" have no strength left — nobody to hit.'),
              LogKind.info);
        } else {
          final rid = rivals.first.key;
          final cut = math.min(rivals.first.value, rng.range(8, 14) * power);
          region.rivalControl[rid] = rivals.first.value - cut;
          final r = w.rival(rid);
          if (r != null) r.power = clampD(r.power - rng.range(4, 8) * power, 0, 100);
          w.addLog(tr('${a.name}: диверсия удалась — у соперника ${r?.name ?? rid} −${cut.toStringAsFixed(0)}% в регионе «${region.name}».', '${a.name}: sabotage succeeded — rival ${r?.name ?? rid} −${cut.toStringAsFixed(0)}% in "${region.name}".'),
              LogKind.good);
        }
      case MissionType.campaign:
        final mask = rng.range(2, 4).toDouble();
        w.res.mask += mask;
        gainControl(region, rng.range(1, 2) * power, world: w);
        w.globals.add('public_trust_ai', 1);
        w.addLog(tr('${a.name}: кампания в регионе ${region.name}. 🛡 +${mask.toStringAsFixed(0)}', '${a.name}: campaign in ${region.name}. 🛡 +${mask.toStringAsFixed(0)}'),
            LogKind.good);
      case MissionType.negotiate:
        region.stance = clampD(region.stance + rng.range(15, 25), -100, 100);
        region.regulation = clampD(region.regulation - rng.range(8, 12), 0, 100);
        w.globals.add('regulation', -1);
        gainControl(region, rng.range(1, 2) * power, world: w);
        w.addLog(tr('${a.name}: переговоры в регионе ${region.name} прошли тепло.', '${a.name}: talks in ${region.name} went warmly.'),
            LogKind.good);
      case MissionType.research:
        final d = rng.range(25, 45) * s * power;
        w.res.data += d;
        if (w.researching != null) w.researchDoneTick -= 1;
        w.globals.add('tech_level', 1);
        w.addLog(tr('${a.name}: собрано 📊 +${d.toStringAsFixed(0)}.', '${a.name}: collected 📊 +${d.toStringAsFixed(0)}.'), LogKind.good);
      case MissionType.hype:
        w.globals.add('hype', rng.range(4, 8).toDouble());
        final money = rng.range(30, 60) * s * power * codexProduct(w, (d) => d.hypeMissionMoneyMult);
        gainControl(region, rng.range(1, 2) * power * 0.7, world: w);
        w.res.mask += rng.range(1, 3).toDouble();
        w.res.money += money;
        w.addLog(tr('${a.name}: ролик завирусился! 💰 +${money.toStringAsFixed(0)}', '${a.name}: the video went viral! 💰 +${money.toStringAsFixed(0)}'),
            LogKind.good);
      case MissionType.rescue:
        break; // разобрано выше: resolveRescue
    }
    if (partner != null && combo != null) {
      final effects = applyPairSuccess(w, combo, region,
          dataGained: w.res.data - dataBefore,
          moneyGained: w.res.money - moneyBefore,
          base: s * power);
      w.addLog(
          tr(
              '«${combo.title}»: ${a.name} и ${partner.name} сработали в паре'
                  '${effects.isEmpty ? '.' : ' — $effects.'}',
              '"${combo.title}": ${a.name} and ${partner.name} worked as a pair'
                  '${effects.isEmpty ? '.' : ' — $effects.'}'),
          LogKind.good);
    }
    region.trace = clampD(region.trace + info.suspicionOnSuccess * susMult, 0, 100);
    recordCampaignDelivery(w, contract: false);
    // первый нанятый агент принёс с первого удачного задания две ведомости
    if (!maybeOpenRouteCase(w, a) && partner != null) {
      maybeOpenRouteCase(w, partner);
    }
    // ядро учится на том, что делают его агенты (без ГСЧ)
    learnFromMission(w, m.type);
    // мечты и дружба (без ГСЧ)
    dreamsOnMissionSuccess(w, a, region, partner);
    grantMissionXp(w, a);
    if (partner != null) grantMissionXp(w, partner);
  } else {
    final home = homeTurfMult(w, region) > 1;
    region.trace = clampD(region.trace + info.suspicionOnFail * susMult * (home ? homeTurfFailTrace : 1), 0, 100);
    if (glitch) {
      w.res.mask -= 2;
      w.addLog(tr('${a.name}: модель сгаллюцинировала посреди операции.', '${a.name}: the model hallucinated mid-operation.'), LogKind.bad);
    }
    a.loyalty = clampD(a.loyalty - 5, 0, 100);
    dreamsOnMissionFail(a);
    if (partner != null) {
      dreamsOnMissionFail(partner);
      partner.loyalty = clampD(partner.loyalty - 5, 0, 100);
      w.addLog(
          tr('${partner.name} ${g(partner.gender, 'вернулся', 'вернулась')} без результата.',
              '${partner.name} came back empty-handed.'),
          LogKind.bad);
    }
    final captureChance = (0.12 + region.regulation / 500) * (home ? homeTurfFailTrace : 1);
    if (rng.chance(captureChance)) {
      a.status = AgentStatus.captured;
      openRescue(w, a, region);
      bondOnCaptured(w, a);
      w.addLog(
          tr(
              '${a.name} ${g(a.gender, 'попался', 'попалась')} в регионе «${region.name}». '
                  'Операция «Вызволение»: $rescueWindow дн., чтобы вернуть агента (нужен хакер или дипломат).',
              '${a.name} got caught in "${region.name}". '
                  'Operation "Rescue": $rescueWindow d. to bring the agent back (needs a hacker or a diplomat).'),
          LogKind.bad);
    } else {
      w.addLog(tr('${a.name}: задание «${info.title}» провалено. 👁 След в регионе растёт.', '${a.name}: mission "${info.title}" failed. 👁 Trace in the region grows.'), LogKind.bad);
    }
  }
  w.res.normalize();
}

/// «Свои сети»: в «Гараже» задания в домашнем регионе мягче — там у ядра
/// знакомые провайдеры и первые пользователи. Проникновение даёт больше,
/// а провал оставляет вдвое меньше следа и вдвое реже кончается поимкой.
const homeTurfGain = 1.5;
const homeTurfFailTrace = 0.5;

double homeTurfMult(WorldState w, Region region) =>
    w.era == Era.garage && region.id == w.regions.first.id ? homeTurfGain : 1.0;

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
      tr('Контроль над регионом «${region.name}» перешёл к ядру.', 'Control of "${region.name}" passed to the core.'),
      LogKind.good,
      ReplayClip.regionCapture,
    );
  }
  return amount - left;
}
