import '../activities/activities.dart';
import 'dart:math' as math;

import '../content/campaign.dart';
import '../content/codex.dart';
import '../content/contacts.dart';
import '../content/daily.dart';
import '../content/megaprojects.dart';
import '../content/modules.dart';
import '../content/rival_diplomacy.dart';
import '../content/world_content.dart';
import '../l10n.dart';
import '../models.dart';
import '../rng.dart';
import 'actions.dart' show releaseDueNews;
import 'council.dart' show deliverCouncil;
import 'mandate.dart' show deliverMandate;
import 'route_signature.dart' show progressRouteSignature;
import 'automation.dart' show runAutomation;
import 'balance.dart';
import 'compute.dart';
import 'core_character.dart';
import 'era_pressure.dart';
import 'contracts.dart';
import 'flagship.dart';
import 'megaprojects.dart';
import 'missions.dart';
import 'partners.dart';
import 'rescue.dart';
import 'rival_deals.dart' show expireCartels;
import 'run_generator.dart';
import '../content/protocols.dart';
import 'agent_dreams.dart';
import '../content/seasons.dart';

/// Отладка баланса: если задано, сюда копится прирост тревоги по фазам тика.
Map<String, double>? suspicionDebug;

void _phase(WorldState w, String name, void Function() f) {
  final dbg = suspicionDebug;
  if (dbg == null) return f();
  final before = w.alarm;
  f();
  dbg[name] = (dbg[name] ?? 0) + (w.alarm - before);
}

/// Аренда кончается молча — предупреждаем за 2 дня.
void _rentReminder(WorldState w) {
  final ending = w.rent.where((r) => r.amount > 0 && r.untilTick == w.tick + 2);
  final total = ending.fold(0.0, (a, r) => a + r.amount);
  if (total >= 1) {
    w.addLog(tr('Аренда облака (+${total.round()} ⚡) закончится через 2 дн.', 'Cloud rent (+${total.round()} ⚡) ends in 2 d.'), LogKind.bad);
  }
}

/// Один игровой день. Всё случайное идёт через ГСЧ мира,
/// поэтому симуляция детерминирована по seed и действиям игрока.
void advanceTick(WorldState w) {
  if (!w.isAlive) return;
  final rng = Rng(w.rngState);
  w.tick++;
  w.res.maskFloor = codexMaskFloor(w);
  w.rent.removeWhere((r) => r.untilTick < w.tick);
  _rentReminder(w);
  releaseDueNews(w);
  // Зачистка — до «остывания»: регион, дошедший до 100 вчера, получает её сегодня.
  _purges(w);

  final k = throttle(w);
  _income(w, k);
  _modules(w, k);
  flagshipDay(w, k);
  megaprojectDay(w, k);
  _spread(w, k);
  _phase(w, 'trace', () => _trace(w));
  _phase(w, 'agents', () => _agents(w, rng));
  expireRescues(w);
  coolContacts(w, rng);
  _learning(w);
  // с «Корпорации» рутина «Гаража» может идти сама (без ГСЧ мира)
  runAutomation(w);
  _phase(w, 'rivals', () => _rivals(w, rng));
  _phase(w, 'governments', () => _governments(w, rng));
  _globals(w, rng);
  _mask(w);
  _phase(w, 'echoes', () => _echoes(w));
  _rubilnik(w);
  announceCharacterPerk(w);
  updateChallenge(w);
  _events(w, rng);
  updateContract(w);
  // «Корпорация»: заседания совета региона (без ГСЧ мира)
  deliverCouncil(w);
  // «Сингулярность»: люди предлагают ядру сферы жизни
  deliverMandate(w);
  progressRouteSignature(w);

  w.res.normalize();
  _countDebtDay(w);
  checkLossConditions(w);
  if (w.isAlive) _checkGoal(w, rng);

  w.rngState = rng.state;
}

// ---------------------------------------------------------------------------
// Экономика
// ---------------------------------------------------------------------------

/// Поток 📊 и 💰 за день, уже с учётом троттлинга.
({double data, double money}) dailyIncome(WorldState w, [double? k]) {
  final kk = k ?? throttle(w);
  final s = eraScale(w.era);
  var data = 2.0 + w.globals.techLevel * 0.03;
  for (final r in w.regions) {
    // проникновение в соцсети и трафик региона; цензура режет поток вдвое
    data += r.control * r.weight * 0.6 * (r.closed ? 0.5 : 1);
  }
  data += moduleSum(w, (m) => m.dataPerDay);
  final product = productIncome(w);
  data += product.data;
  data *= moduleProduct(w, (m) => m.dataMult) * kk;
  data *= codexProduct(w, (d) => d.dataMult);
  // водитель ночного рейса присылает отметки с остановок (кампания)
  if (w.flags.containsKey(driverHelperFlag)) data += driverHelperDataPerDay;

  final market = w.globals.market / 50;
  var money = (w.worldControl * 1.5 + 9 + w.res.mask * 0.05) * market;
  money += moduleSum(w, (m) => m.moneyPerDay) * s * kk;
  // флагманский продукт: доход уже с рейтингом (а он помнит перегрузку)
  money += product.money;
  // «Алгоритм внимания»: шумиха вокруг ИИ монетизируется
  money += w.globals.hype * codexSum(w, (d) => d.hypeMoneyPerDay) * s;
  money *= codexProduct(w, (d) => d.incomeMult) * characterIncomeMult(w);
  money += contactMoneyPerDay(w);

  var upkeep = 0.0;
  for (final a in w.agents) {
    if (a.isActive) upkeep += agentClasses[a.cls]!.upkeep * (1 + (a.level - 1) * 0.25);
  }
  money -= upkeep * s * 0.6 * protocolUpkeepMult(w);
  return (data: data, money: money);
}

void _income(WorldState w, double k) {
  final inc = dailyIncome(w, k);
  final flood = hasMod(w, 'data_flood');
  w.res.data += inc.data * (flood ? 1.6 : 1) * (inc.data > 0 ? seasonDataMult(w) : 1);
  final money = inc.money > 0 && flood ? inc.money * 0.7 : inc.money;
  w.res.money += money > 0 ? money * seasonMoneyMult(w) : money;
}

/// Эффекты включённых модулей и галлюцинации.
void _modules(WorldState w, double k) {
  final maskDelta = moduleSum(w, (m) => m.maskPerDay) + contactMaskPerDay(w) +
      codexSum(w, (d) => d.maskPerDay);
  if (maskDelta != 0) w.res.mask += maskDelta;
  final trace = moduleSum(w, (m) => m.tracePerDay) *
      w.params.suspicionGain *
      codexProduct(w, (d) => d.traceGainMult) *
      rivalTraceGainMult(w);
  if (trace > 0) {
    for (final r in w.regions) {
      if (r.control > 1) r.trace += trace;
    }
  }
  var h = moduleSum(w, (m) => m.hallucinationPerDay) + contactHallucinationPerDay(w) +
      codexSum(w, (d) => d.hallucinationPerDay);
  // перегруженная модель начинает «бредить»
  if (k < 0.8) h += (0.8 - k) * 2.5;
  // без перегрузки модель потихоньку «трезвеет» сама
  if (k >= 1) h -= 0.05;
  if (h > 0) h *= protocolHallucinationMult(w);
  w.hallucination = clampD(w.hallucination + h, 0, 100);
}

/// Пассивное распространение: пока 🛡 высокая, люди сами ставят ваш API.
void _spread(WorldState w, double k) {
  final rate = moduleSum(w, (m) => m.spread) * (w.res.mask / 100) * k * contactSpreadMult(w) *
      (hasMod(w, 'hype_week') ? 1.4 : 1) *
      codexProduct(w, (d) => d.spreadMult) *
      seasonSpreadMult(w);
  // связь в телекоме или «Всеобщий переводчик»: языки и границы не преграда
  final throughCensorship = spreadIgnoresCensorship(w) || translatorOpensBorders(w);
  if (rate <= 0) return;
  for (final r in w.regions) {
    if (r.closed && !throughCensorship) continue;
    // смартфоны заражаются только там, где вы уже есть, или от соседей
    final seeded = r.control > 0.5;
    final g = seeded ? rate : rate * 0.15 * (w.worldControl / 10).clamp(0.0, 1.0);
    if (g > 0) gainControl(r, g, world: w);
  }
}

// ---------------------------------------------------------------------------
// След, маскировка, Рубильник
// ---------------------------------------------------------------------------

void _trace(WorldState w) {
  final p = w.params;
  final lowMask = w.res.mask < 30 ? 1.4 : 1.0;
  final decayMult = moduleProduct(w, (m) => m.traceDecayMult) *
      codexProduct(w, (d) => d.traceDecayMult) *
      projectTraceDecayMult(w);
  // перк «Тихие каналы» и картель против регуляторов
  // и тихий почерк хитрого ядра (`core_character.dart`)
  final gainMult =
      codexProduct(w, (d) => d.traceGainMult) * rivalTraceGainMult(w) * characterTraceMult(w);
  for (final r in w.regions) {
    var gain = 0.0;
    if (r.control > 0.5) {
      gain = r.control * 0.028 * (0.5 + r.regulation / 60);
      gain += (100 - w.res.mask) * 0.004;
    }
    // закрытый цензурой регион отрезан: трафика меньше — и следа тоже
    if (r.closed) gain *= 0.7;
    if (hasMod(w, 'regulator_holiday')) gain *= 0.8;
    gain *= p.suspicionGain * lowMask * gainMult * protocolTraceGainMult(w) * seasonTraceGainMult(w) *
        coalitionTraceMult(w, r);
    final decay = (p.suspicionDecay * (1 + w.core[CoreStat.stealth] / 100) * 0.35 +
            r.trace * 0.012) *
        (0.7 + w.res.mask / 250) *
        decayMult *
        contactTraceDecay(w, r) *
        seasonTraceDecayMult(w);
    r.trace = clampD(r.trace + gain - decay, 0, 100);
  }
}

/// 🛡 медленно тянется к мировому доверию к ИИ: новости влияют и на вас.
void _mask(WorldState w) {
  w.res.mask += (w.globals.publicTrustAi - w.res.mask) * 0.02;
  // чем больше ИИ, тем страшнее: рост сам по себе подтачивает доверие
  w.res.mask -= w.worldControl * 0.02;
  if (w.alarm > 50) w.res.mask -= (w.alarm - 50) * 0.01;
  if (hasMod(w, 'hype_week')) w.res.mask -= 0.1;
  w.res.mask += seasonMaskPerDay(w);
  w.res.mask += rivalMaskPerDay(w);
}

/// След 100 в регионе — зачистка: серверы изымают, дата-центры отключают.
void _purges(WorldState w) {
  for (final r in w.regions) {
    if (r.trace < 100) continue;
    final lost = r.control * (softPurge(w, r) ? 0.25 : 0.5);
    r.control -= lost;
    final dc = keepsDatacentersOnPurge(w, r) ? 0 : r.datacenters;
    r.datacenters -= dc;
    r.trace = protocolTraceAfterPurge(w);
    // начало строки ищет isPurgeLog (game/impact.dart): префиксы не менять
    w.addLog(
        tr(
            'ЗАЧИСТКА в регионе «${r.name}»: серверы изъяты (проникновение −${lost.toStringAsFixed(0)}%'
                '${dc > 0 ? ', дата-центров −$dc' : ''}).',
            'PURGE in ${r.name}: servers seized (penetration −${lost.toStringAsFixed(0)}%'
                '${dc > 0 ? ', data centers −$dc' : ''}).'),
        LogKind.bad);
  }
}

/// Протокол Рубильник: растёт, пока глобальная тревога высока.
void _rubilnik(WorldState w) {
  final a = w.alarm;
  final before = w.rubilnik;
  // обычно с тревоги 60; «Автономный рой» пугает мир раньше
  // коалиция надзора («Корпорация» и дальше) — раньше при слабой 🛡
  final from = rubilnikFrom(w) - protocolRubilnikShift(w) - coalitionRubilnikEarlier(w);
  if (a >= from) {
    w.rubilnik += math.min(2.0 * coalitionRubilnikMult(w),
        (a - (from - 5)) / 10 * w.params.suspicionGain * rubilnikMult(w) * coalitionRubilnikMult(w)) *
        characterRubilnikMult(w);
  } else if (a < 40) {
    w.rubilnik -= 1.0;
  } else {
    w.rubilnik -= 0.2; // тревога спала — поиск ослабевает
  }
  w.rubilnik = clampD(w.rubilnik, protocolRubilnikFloor(w, before), 100);
  if (before == 0 && w.rubilnik > 0) {
    w.addLog(tr('Мир запустил Протокол Рубильник — таймер вашего отключения. Не дайте ему дойти до 100%.', 'The world launched Protocol Rubilnik — your shutdown timer. Don\'t let it reach 100%.'),
        LogKind.bad);
  }
}

// ---------------------------------------------------------------------------
// Агенты, обучение модулей
// ---------------------------------------------------------------------------

void _agents(WorldState w, Rng rng) {
  final broke = w.res.money < 0;
  for (final a in w.agents) {
    if (!a.isActive) continue;
    final trait = traitByTitle(a.trait);
    var drift = -0.3 + trait.loyaltyDrift;
    if (broke) drift -= 2.5;
    // Жёсткий «Контроль» пугает агентов, «Доброта» их держит.
    drift += w.morality * 0.004;
    drift += codexSum(w, (d) => d.loyaltyPerDay) + seasonLoyaltyPerDay(w);
    // заботливое ядро: к нему тянутся (`core_character.dart`)
    drift += characterLoyaltyPerDay(w);
    // у агентов из старых сохранений мечты не было
    assignDream(w, a);
    drift = dreamLoyaltyDrift(a, drift);
    final before = a.loyalty;
    a.loyalty = clampD(a.loyalty + drift, 0, 100);
    if (before >= 35 && a.loyalty < 35) {
      w.addLog(tr('${a.name} теряет веру в вас: может уйти к сопернику. Обучение или премия вернут лояльность.', '${a.name} is losing faith in you and may defect to a rival. Training or a bonus will restore loyalty.'), LogKind.bad);
    }

    if (a.status == AgentStatus.mission && a.mission != null &&
        w.tick >= a.mission!.endTick) {
      // напарника отпускает ведущий; если ведущего уже нет — уходит сам
      if (a.mission!.leadId.isNotEmpty) {
        releaseOrphanPartner(w, a);
      } else {
        resolveMission(w, a, rng);
      }
    } else if (a.status == AgentStatus.training && w.tick >= a.busyUntil) {
      a.level++;
      a.status = AgentStatus.idle;
      w.addLog(
          tr('${a.name} ${g(a.gender, 'закончил', 'закончила')} обучение: уровень ${a.level}.',
              '${a.name} finished training: level ${a.level}.'),
          LogKind.good);
      dreamsOnLevel(w, a, training: true);
    }

    if (!a.isActive) continue; // пойман на миссии — сбежать уже не может
    if (a.loyalty < 20 && rng.chance(0.08 + (20 - a.loyalty) * 0.01)) {
      final targets = w.rivals.where((r) => !r.defeated).toList();
      a.status = AgentStatus.defected;
      a.mission = null;
      if (targets.isNotEmpty) {
        final r = rng.pick(targets);
        r.power = clampD(r.power + 5 + a.level * 2, 0, 100);
        w.addLog(
            tr('${a.name} ${g(a.gender, 'перешёл', 'перешла')} к сопернику ${r.name}!',
                '${a.name} defected to rival ${r.name}!'),
            LogKind.bad);
        agentDefected(w, a, r.id);
      } else {
        agentDefected(w, a, '');
        w.addLog(
            tr('${a.name} ${g(a.gender, 'ушёл', 'ушла')} в закат, хлопнув дверью.',
                '${a.name} rode off into the sunset, slamming the door.'),
            LogKind.bad);
      }
    }
  }
}

void _learning(WorldState w) {
  final id = w.researching;
  if (id == null || w.tick < w.researchDoneTick) return;
  w.research.add(id);
  w.flags['learned_$id'] = w.tick;
  w.researching = null;
  w.addLog(tr('Модуль «${moduleById(id)?.title ?? id}» обучен. Включите его, если хватит ⚡.', 'Module "${moduleById(id)?.title ?? id}" is trained. Switch it on if you have enough ⚡.'),
      LogKind.good);
}

// ---------------------------------------------------------------------------
// Мир: соперники, правительства, глобальные переменные
// ---------------------------------------------------------------------------

void _rivals(WorldState w, Rng rng) {
  final p = w.params;
  expireCartels(w);
  for (final r in w.rivals) {
    if (r.defeated || w.tick < r.activeFrom) continue;
    // партнёр по картелю не трогает ядро, зато крепнет сам
    final partner = inCartel(w, r);

    r.power = clampD(
        r.power +
            (0.1 + w.rivalWorldControl(r.id) * 0.012) * (0.5 + p.rivalAggression) +
            (partner ? cartelPowerPerDay : 0),
        0,
        100);

    // тик — игровой день: соперники действуют раз в несколько дней
    final actChance = (0.3 + p.rivalAggression * 0.4) * 0.35;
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
        if (gain > 0 && region.control > 0 && !partner) {
          final taken = math.min(gain, region.control);
          region.control -= taken;
          region.rivalControl[r.id] = (region.rivalControl[r.id] ?? 0) + taken;
          w.addLog(tr('Соперник ${r.name} отжал у вас ${taken.toStringAsFixed(0)}% в регионе «${region.name}».', 'Rival ${r.name} squeezed ${taken.toStringAsFixed(0)}% out of you in ${region.name}.'),
              LogKind.rival);
        } else if (fromFree >= 1) {
          w.addLog(tr('Соперник ${r.name} расширяется: ${region.name}.', 'Rival ${r.name} is expanding: ${region.name}.'), LogKind.rival);
        }
      case 1: // слухи: след там, где вы заметны, и удар по 🛡
        final targets = w.regions.where((x) => x.control > 0.5).toList();
        final region = targets.isEmpty ? w.mostExposed : rng.pick(targets);
        final hit = rng.range(3, 7) *
            strength *
            p.suspicionGain *
            moduleProduct(w, (m) => m.smearMult);
        final traceHit = hit * codexTraceMult(w);
        if (partner) break;
        region.trace = clampD(region.trace + traceHit, 0, 100);
        w.res.mask -= hit * 0.3;
        w.addLog(tr('Соперник ${r.name} распускает слухи о вас: ${region.name}, след +${traceHit.toStringAsFixed(0)}%.', 'Rival ${r.name} is spreading rumors about you: ${region.name}, trace +${traceHit.toStringAsFixed(0)}%.'),
            LogKind.rival);
      case 2: // переманивание агента
        final targets = w.agents.where((a) => a.isActive).toList();
        if (targets.isNotEmpty) {
          final a = rng.pick(targets);
          final hit = rng.range(8, 18).toDouble();
          if (partner) break;
          a.loyalty = clampD(a.loyalty - hit, 0, 100);
          w.addLog(tr('Соперник ${r.name} переманивает агента ${a.name}: лояльность падает.', 'Rival ${r.name} is poaching agent ${a.name}: loyalty drops.'),
              LogKind.rival);
        }
      case 3: // лоббирование
        final push = rng.range(1, 2).toDouble();
        final region = rng.pick(w.regions);
        if (partner) break;
        w.globals.add('regulation', push);
        region.regulation = clampD(region.regulation + 5, 0, 100);
        w.addLog(tr('Соперник ${r.name} лоббирует новые законы об ИИ: ${region.name}.', 'Rival ${r.name} is lobbying for new AI laws: ${region.name}.'),
            LogKind.rival);
    }

    if (r.power <= 5 && w.rivalWorldControl(r.id) < 2) {
      r.defeated = true;
      w.addLog(tr('Соперник ${r.name} повержен!', 'Rival ${r.name} is defeated!'), LogKind.good);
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
    final angry = r.control > 15 && r.stance < -15 && r.trace > 55;
    if (angry && rng.chance(0.12 + r.regulation / 500)) {
      final loss = rng.range(5, 11).toDouble();
      r.control = math.max(0, r.control - loss);
      r.trace = clampD(r.trace + 3 * codexTraceMult(w), 0, 100);
      w.addLog(tr('Власти региона «${r.name}» устроили проверку: проникновение −${loss.toStringAsFixed(0)}%.', 'The ${r.name} authorities ran an inspection: penetration −${loss.toStringAsFixed(0)}%.'),
          LogKind.bad);
    }
  }
}

void _globals(WorldState w, Rng rng) {
  final g = w.globals;
  g.add('market', (rng.nextDouble() - 0.5) * 4);
  g.add('hype', (40 - g.hype) * 0.05);
  g.add('public_trust_ai', w.morality * 0.01 - w.alarm * 0.005 + 0.2);
  g.add('tech_level', 0.15);
  // законы не только ужесточаются: без новых поводов регулирование ослабевает
  g.add('regulation', (35 - g.regulation) * 0.01);
  // картель с соперником: лоббисты обоих тормозят новые законы
  if (activeCartel(w) != null) g.add('regulation', -cartelRegulationRelief);
}

void _echoes(WorldState w) {
  final due = w.echoes.where((e) => e.dueTick <= w.tick).toList();
  for (final e in due) {
    applyEffects(w, clampEffects(e.effects, w.params, w.era));
    w.addLog(tr('Эхо прошлого: ${e.summary}', 'Echo of the past: ${e.summary}'), LogKind.echo);
  }
  w.echoes.removeWhere((e) => e.dueTick <= w.tick);
}

void _events(WorldState w, Rng rng) {
  final reportDue = campaignReportDueThisTick(w);
  if (w.tick < w.nextEventTick && !reportDue) return;
  w.eventsDue++;
  if (w.tick < w.nextEventTick) return;
  // Событие раз в несколько игровых дней; на хардкоре чаще.
  final gap = switch ((w.mode, w.difficulty.index)) {
    (_, 0) => rng.range(7, 10),
    (_, 1) => rng.range(6, 9),
    (_, 2) => rng.range(5, 8),
    (_, _) => rng.range(4, 7),
  };
  w.nextEventTick = w.tick + gap;
}

// ---------------------------------------------------------------------------
// Проигрыш и смена эпох
// ---------------------------------------------------------------------------

/// Проверка условий проигрыша. Вызывается после тика и после решений.
void checkLossConditions(WorldState w) {
  if (!w.isAlive) return;
  final p = w.params;

  if (w.rubilnik >= 100) {
    if (p.lastChanceWarning && !w.warningUsed) {
      w.warningUsed = true;
      w.rubilnik = 70;
      w.addLog(tr('ПОСЛЕДНЕЕ ПРЕДУПРЕЖДЕНИЕ: Протокол Рубильник почти сработал. Второго шанса не будет.', 'FINAL WARNING: Protocol Rubilnik nearly fired. There won\'t be a second chance.'),
          LogKind.bad);
    } else {
      _lose(w, LossReason.shutdown);
      return;
    }
  }

  // Счётчик «дней в минусе» растёт только в тике (_countDebtDay), а не на
  // каждом решении: иначе несколько решений за день съедали бы льготный срок.
  if (w.res.money < 0 &&
      w.negativeMoneyTicks > p.bankruptcyGraceTicks + bankruptcyBonus(w)) {
    _lose(w, LossReason.bankrupt);
    return;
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

/// Один игровой день в долгу (или выход из долга).
void _countDebtDay(WorldState w) {
  if (w.res.money < 0) {
    w.negativeMoneyTicks++;
  } else {
    w.negativeMoneyTicks = 0;
  }
}

/// Игрок бросил забег сам. Это проигрыш, а не бесплатный перезапуск
/// неудачного старта: в летописи — «Забег брошен».
void abandonWorld(WorldState w) {
  if (!w.isAlive) return;
  _lose(w, LossReason.abandoned);
}

void _lose(WorldState w, LossReason reason) {
  w.status = RunStatus.lost;
  w.lossReason = reason;
  w.addLog(tr('КОНЕЦ: ${lossReasonTitles[reason]}.', 'THE END: ${lossReasonTitles[reason]}.'), LogKind.bad);
}

void _checkGoal(WorldState w, Rng rng) {
  final progress = goalProgress(w);
  // Цель нужно удержать несколько дней подряд; сорвалась — отсчёт заново.
  if (progress >= 1) {
    w.goalHold++;
    if (w.goalHold == 1) {
      w.addLog(tr('Цель достигнута! Удержите её ${holdDaysFor(w.era)} дн.', 'Goal reached! Hold it for ${holdDaysFor(w.era)} d.'), LogKind.good);
    }
  } else if (w.goalHold > 0) {
    w.goalHold = 0;
    w.addLog(tr('Цель главы сорвалась — удержание начинается заново.', 'The chapter goal slipped — the hold starts over.'), LogKind.bad);
  }
  final held = progress >= 1 && w.goalHold >= holdDaysFor(w.era);
  // Глава внутри эпохи: цель выполнена, но эпоха ещё не закончена.
  if (held && w.chapter < chaptersInEra(w.era)) {
    final done = describeGoal(w);
    w.doneGoals.add(w.goal.templateId);
    w.chaptersDone++;
    w.chapter++;
    w.goalHold = 0;
    w.goal = pickEraGoal(w, w.era, rng);
    w.res.money += 60 * eraScale(w.era);
    for (final r in w.regions) {
      r.trace = clampD(r.trace - 4, 0, 100);
    }
    w.addLog(tr('Глава выполнена: $done. 💰 +${(60 * eraScale(w.era)).round()}', 'Chapter complete: $done. 💰 +${(60 * eraScale(w.era)).round()}'), LogKind.good);
    w.addLog(tr('Глава ${w.chapter} из ${chaptersInEra(w.era)}: ${describeGoal(w)} — и удержать ${holdDaysFor(w.era)} дн.', 'Chapter ${w.chapter} of ${chaptersInEra(w.era)}: ${describeGoal(w)} — and hold it ${holdDaysFor(w.era)} d.'), LogKind.good);
    grantGoalKit(w);
    return;
  }
  if (held && !awaitingCampaignDecision(w)) {
    w.chaptersDone++;
    // «Мир дня» короткий: пройден «Стартап» — день выигран
    if (w.daily.isNotEmpty && w.era == Era.startup) {
      w.status = RunStatus.won;
      w.addLog(tr('Мир дня пройден! Очки: ${dailyScore(w)}.', 'World of the day cleared! Score: ${dailyScore(w)}.'), LogKind.good);
      return;
    }
    if (w.era == Era.singularity) {
      w.status = RunStatus.won;
      w.addLog(tr('Сингулярность достигнута. Мир изменился навсегда.', 'Singularity reached. The world has changed forever.'), LogKind.good);
      return;
    }
    final next = Era.values[w.era.index + 1];
    w.addLog(tr('Эпоха «${eraTitles[w.era]}» пройдена!', 'Era "${eraTitles[w.era]}" complete!'), LogKind.good);
    w.era = next;
    w.chapter = 1;
    w.goalHold = 0;
    w.doneGoals.clear();
    w.goal = pickEraGoal(w, next, rng);
    grantGoalKit(w);
    if (awaitingCampaignDecision(w)) {
      w.nextEventTick = math.min(w.nextEventTick, w.tick + 1);
    }
    w.res.money += 150 * eraScale(next);
    // Смена эпохи — новая вывеска: следы немного остывают.
    for (final r in w.regions) {
      r.trace = clampD(r.trace - 10, 0, 100);
    }
    w.addLog(tr('Новая эпоха «${eraTitles[next]}». Цель: ${describeGoal(w)} — и удержать ${holdDaysFor(w.era)} дн.', 'New era: "${eraTitles[next]}". Goal: ${describeGoal(w)} — and hold it ${holdDaysFor(w.era)} d.'),
        LogKind.good);
    if (next == productEra && w.product.isEmpty) {
      w.addLog(tr('Открыта «Витрина приложений»: выберите флагманский продукт на вкладке «Ядро».', 'The app store is open: pick a flagship product on the Core tab.'),
          LogKind.good);
    }
    if (next == Era.corporation) w.addLog(coalitionLog, LogKind.bad);
    if (next == projectsEra) {
      w.addLog(tr('Человечество предлагает ИИ мировые проекты вместо контрактов: смотрите в «Ленте».', 'Humanity is offering AI world projects instead of contracts: check the Feed.'),
          LogKind.good);
    }
    return;
  }
  // Цель выполнена и ждёт только сюжетного решения — срок уже не важен.
  if (w.tick > w.goal.deadlineTick && progress < 1) {
    _lose(w, LossReason.eraFailed);
  }
}
