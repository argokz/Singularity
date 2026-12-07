import 'dart:math' as math;

import '../content/codex.dart';
import '../content/rival_diplomacy.dart';
import '../models.dart';
import 'actions.dart' show ActionResult;
import 'balance.dart';
import 'missions.dart' show gainControl;

/// Переговоры с соперником вообще возможны? null — да, иначе причина.
String? dealsBlocker(WorldState w, Rival r) {
  if (!w.isAlive) return 'Игра окончена';
  if (w.era.index < rivalDealsEra.index) {
    return 'Сделки с соперниками — с эпохи «Корпорация»';
  }
  if (r.absorbed) return 'Соперник уже поглощён';
  if (r.defeated) return 'Соперник повержен';
  if (w.tick < r.activeFrom) return 'Соперник ещё дремлет';
  return null;
}

// --- Выкуп доли ---------------------------------------------------------------

/// Сколько процентов доли соперника в регионе можно выкупить за раз.
double buyoutShare(Rival r, Region region) =>
    math.min(buyoutChunk, region.rivalControl[r.id] ?? 0);

/// 💰 за выкуп: сильный соперник продаёт дороже.
double buyoutCost(WorldState w, Rival r, Region region) =>
    buyoutShare(r, region) * buyoutPricePerShare * eraScale(w.era) * (0.8 + r.power / 100) *
    w.params.leverCostMult;

/// Регионы, где у соперника есть что выкупить.
List<Region> buyoutRegions(WorldState w, Rival r) =>
    w.regions.where((region) => (region.rivalControl[r.id] ?? 0) >= 1).toList();

String? buyoutBlocker(WorldState w, Rival r, Region region) {
  final base = dealsBlocker(w, r);
  if (base != null) return base;
  if (inCartel(w, r)) return 'Пока действует картель, доли не продаются';
  if ((region.rivalControl[r.id] ?? 0) < 1) return 'У соперника здесь нет доли';
  if (w.res.money < buyoutCost(w, r, region)) return 'Не хватает 💰';
  return null;
}

ActionResult buyoutStake(WorldState w, Rival r, Region region) {
  final blocker = buyoutBlocker(w, r, region);
  if (blocker != null) return ActionResult.fail(blocker);
  final share = buyoutShare(r, region);
  final cost = buyoutCost(w, r, region);
  w.res.money -= cost;
  region.rivalControl[r.id] = (region.rivalControl[r.id] ?? 0) - share;
  // освобождённая доля сразу переходит к ядру
  final got = gainControl(region, share, world: w);
  r.power = clampD(r.power - share * 0.5, 0, 100);
  // «Тихие каналы» и картель с другим соперником смягчают и этот след
  final trace = buyoutTrace * w.params.suspicionGain * codexTraceMult(w) * rivalTraceGainMult(w);
  region.trace = clampD(region.trace + trace, 0, 100);
  w.addLog(
    'Сделка: вы выкупили у ${r.name} ${got.toStringAsFixed(0)}% в регионе «${region.name}» '
    'за 💰 ${cost.round()}. След там +${trace.toStringAsFixed(0)}.',
    LogKind.good,
  );
  return ActionResult.ok(cost.round().toString());
}

// --- Картель -----------------------------------------------------------------

double cartelCost(WorldState w) => 80 * eraScale(w.era) * w.params.leverCostMult;

String? cartelBlocker(WorldState w, Rival r) {
  final base = dealsBlocker(w, r);
  if (base != null) return base;
  final current = activeCartel(w);
  if (current != null) {
    return current.id == r.id
        ? 'Картель уже действует'
        : 'Картель уже заключён с ${current.name}';
  }
  final wait = cartelCooldownLeft(w);
  if (wait > 0) return 'Регуляторы ещё настороже: новый картель через $wait дн.';
  if (w.res.money < cartelCost(w)) return 'Не хватает 💰';
  return null;
}

ActionResult signCartel(WorldState w, Rival r) {
  final blocker = cartelBlocker(w, r);
  if (blocker != null) return ActionResult.fail(blocker);
  w.res.money -= cartelCost(w);
  r.cartelUntil = w.tick + cartelDays;
  w.addLog(
    'Картель с ${r.name} против регуляторов на $cartelDays дн.: '
    'след и законы растут медленнее, но соперник крепнет.',
    LogKind.decision,
  );
  return const ActionResult.ok();
}

String? cartelBreakBlocker(WorldState w, Rival r) {
  if (!w.isAlive) return 'Игра окончена';
  if (!inCartel(w, r)) return 'Картеля с этим соперником нет';
  return null;
}

/// Досрочный разрыв: картель кончается сразу, 🛡 падает.
ActionResult breakCartel(WorldState w, Rival r) {
  final blocker = cartelBreakBlocker(w, r);
  if (blocker != null) return ActionResult.fail(blocker);
  r.cartelUntil = 0;
  w.flags[cartelEndedFlag] = w.tick;
  w.res.mask -= cartelBreakMask;
  w.res.normalize();
  w.addLog(
    'Вы досрочно разорвали картель с ${r.name}. Партнёры шепчутся: 🛡 −${cartelBreakMask.round()}.',
    LogKind.bad,
  );
  return const ActionResult.ok();
}

/// Картели, срок которых вышел: вызывается каждый день.
void expireCartels(WorldState w) {
  for (final r in w.rivals) {
    if (r.cartelUntil > 0 && w.tick >= r.cartelUntil) {
      r.cartelUntil = 0;
      w.flags[cartelEndedFlag] = w.tick;
      if (!r.defeated) {
        w.addLog('Картель с ${r.name} истёк: регуляторы снова смотрят на всех.', LogKind.rival);
      }
    }
  }
}

// --- Поглощение --------------------------------------------------------------

({double money, double data}) absorbCost(WorldState w) {
  final s = eraScale(w.era) * w.params.leverCostMult;
  return (money: 70 * s, data: 40 * s);
}

String? absorbBlocker(WorldState w, Rival r) {
  final base = dealsBlocker(w, r);
  if (base != null) return base;
  if (r.power > absorbPowerLimit) {
    return 'Соперник ещё силён: нужна сила ≤ ${absorbPowerLimit.round()} (сейчас ${r.power.round()})';
  }
  final cost = absorbCost(w);
  if (w.res.money < cost.money) return 'Не хватает 💰';
  if (w.res.data < cost.data) return 'Не хватает 📊';
  return null;
}

/// Поглощение: соперник выбывает, половина его долей переходит к ядру,
/// его фирменный перк работает до конца забега.
ActionResult absorbRival(WorldState w, Rival r) {
  final blocker = absorbBlocker(w, r);
  if (blocker != null) return ActionResult.fail(blocker);
  final cost = absorbCost(w);
  w.res.money -= cost.money;
  w.res.data -= cost.data;
  var gained = 0.0;
  for (final region in w.regions) {
    final share = region.rivalControl.remove(r.id) ?? 0;
    if (share > 0) gained += gainControl(region, share * 0.5, world: w) * region.weight;
  }
  r.absorbed = true;
  r.defeated = true;
  r.cartelUntil = 0;
  r.power = 0;
  final perk = rivalPerks[r.personality]!;
  w.addLog(
    'Соперник ${r.name} поглощён: мир +${gained.toStringAsFixed(1)}%. '
    'Перк «${perk.title}»: ${perk.description}.',
    LogKind.good,
  );
  return const ActionResult.ok();
}

// --- Общая точка входа ---------------------------------------------------------

/// Причина, по которой сделку сейчас нельзя заключить (null — можно).
String? rivalDealBlocker(WorldState w, Rival r, RivalDeal deal, {Region? region}) =>
    switch (deal) {
      RivalDeal.buyout => region == null ? 'Выберите регион' : buyoutBlocker(w, r, region),
      RivalDeal.cartel => cartelBlocker(w, r),
      RivalDeal.cartelBreak => cartelBreakBlocker(w, r),
      RivalDeal.absorb => absorbBlocker(w, r),
    };

ActionResult performRivalDeal(WorldState w, String rivalId, RivalDeal deal, {String? regionId}) {
  final r = w.rival(rivalId);
  if (r == null) return const ActionResult.fail('Нет такого соперника');
  switch (deal) {
    case RivalDeal.buyout:
      final region = regionId == null ? null : w.region(regionId);
      if (region == null) return const ActionResult.fail('Выберите регион');
      return buyoutStake(w, r, region);
    case RivalDeal.cartel:
      return signCartel(w, r);
    case RivalDeal.cartelBreak:
      return breakCartel(w, r);
    case RivalDeal.absorb:
      return absorbRival(w, r);
  }
}
