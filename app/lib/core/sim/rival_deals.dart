import 'dart:math' as math;

import '../content/codex.dart';
import '../content/rival_diplomacy.dart';
import '../l10n.dart';
import '../models.dart';
import 'actions.dart' show ActionResult;
import 'balance.dart';
import 'missions.dart' show gainControl;

/// Переговоры с соперником вообще возможны? null — да, иначе причина.
String? dealsBlocker(WorldState w, Rival r) {
  if (!w.isAlive) return tr('Игра окончена', 'Game over');
  if (w.era.index < rivalDealsEra.index) {
    return tr('Сделки с соперниками — с эпохи «Корпорация»', 'Rival deals open in the Corporation era');
  }
  if (r.absorbed) return tr('Соперник уже поглощён', 'Rival already absorbed');
  if (r.defeated) return tr('Соперник повержен', 'Rival defeated');
  if (w.tick < r.activeFrom) return tr('Соперник ещё дремлет', 'Rival is still dormant');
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
  if (inCartel(w, r)) return tr('Пока действует картель, доли не продаются', 'No share sales while the cartel is active');
  if ((region.rivalControl[r.id] ?? 0) < 1) return tr('У соперника здесь нет доли', 'The rival has no share here');
  if (w.res.money < buyoutCost(w, r, region)) return tr('Не хватает 💰', 'Not enough 💰');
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
    tr('Сделка: вы выкупили у ${r.name} ${got.toStringAsFixed(0)}% в регионе «${region.name}» за 💰 ${cost.round()}. След там +${trace.toStringAsFixed(0)}.', 'Deal: you bought ${got.toStringAsFixed(0)}% in "${region.name}" from ${r.name} for 💰 ${cost.round()}. Trace there +${trace.toStringAsFixed(0)}.'),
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
        ? tr('Картель уже действует', 'A cartel is already active')
        : tr('Картель уже заключён с ${current.name}', 'Cartel already signed with ${current.name}');
  }
  final wait = cartelCooldownLeft(w);
  if (wait > 0) return tr('Регуляторы ещё настороже: новый картель через $wait дн.', 'Regulators are still on alert: a new cartel in $wait d.');
  if (w.res.money < cartelCost(w)) return tr('Не хватает 💰', 'Not enough 💰');
  return null;
}

ActionResult signCartel(WorldState w, Rival r) {
  final blocker = cartelBlocker(w, r);
  if (blocker != null) return ActionResult.fail(blocker);
  w.res.money -= cartelCost(w);
  r.cartelUntil = w.tick + cartelDays;
  w.addLog(
    tr('Картель с ${r.name} против регуляторов на $cartelDays дн.: след и законы растут медленнее, но соперник крепнет.', 'Cartel with ${r.name} against regulators for $cartelDays d.: trace and laws grow slower, but the rival gets stronger.'),
    LogKind.decision,
  );
  return const ActionResult.ok();
}

String? cartelBreakBlocker(WorldState w, Rival r) {
  if (!w.isAlive) return tr('Игра окончена', 'Game over');
  if (!inCartel(w, r)) return tr('Картеля с этим соперником нет', 'No cartel with this rival');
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
    tr('Вы досрочно разорвали картель с ${r.name}. Партнёры шепчутся: 🛡 −${cartelBreakMask.round()}.', 'You broke the cartel with ${r.name} early. Partners whisper: 🛡 −${cartelBreakMask.round()}.'),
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
        w.addLog(tr('Картель с ${r.name} истёк: регуляторы снова смотрят на всех.', 'Cartel with ${r.name} expired: regulators are watching everyone again.'), LogKind.rival);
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
    return tr('Соперник ещё силён: нужна сила ≤ ${absorbPowerLimit.round()} (сейчас ${r.power.round()})', 'The rival is still strong: needs power ≤ ${absorbPowerLimit.round()} (now ${r.power.round()})');
  }
  final cost = absorbCost(w);
  if (w.res.money < cost.money) return tr('Не хватает 💰', 'Not enough 💰');
  if (w.res.data < cost.data) return tr('Не хватает 📊', 'Not enough 📊');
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
  // поглотить партнёра по картелю — тот же досрочный разрыв: 🛡 падает,
  // и новый картель только после паузы регуляторов
  final betrayal = inCartel(w, r);
  r.absorbed = true;
  r.defeated = true;
  r.cartelUntil = 0;
  r.power = 0;
  if (betrayal) {
    w.flags[cartelEndedFlag] = w.tick;
    w.res.mask -= cartelBreakMask;
    w.res.normalize();
  }
  final perk = rivalPerks[r.personality]!;
  w.addLog(
    tr('Соперник ${r.name} поглощён: мир +${gained.toStringAsFixed(1)}%. Перк «${perk.title}»: ${perk.description}.', 'Rival ${r.name} absorbed: world +${gained.toStringAsFixed(1)}%. Perk "${perk.title}": ${perk.description}.'),
    LogKind.good,
  );
  if (betrayal) {
    w.addLog(
      tr('Поглощение партнёра по картелю — тот же разрыв: 🛡 −${cartelBreakMask.round()}.', 'Absorbing your cartel partner counts as breaking the cartel: 🛡 −${cartelBreakMask.round()}.'),
      LogKind.bad,
    );
  }
  return const ActionResult.ok();
}

// --- Общая точка входа ---------------------------------------------------------

/// Причина, по которой сделку сейчас нельзя заключить (null — можно).
String? rivalDealBlocker(WorldState w, Rival r, RivalDeal deal, {Region? region}) =>
    switch (deal) {
      RivalDeal.buyout => region == null ? tr('Выберите регион', 'Choose a region') : buyoutBlocker(w, r, region),
      RivalDeal.cartel => cartelBlocker(w, r),
      RivalDeal.cartelBreak => cartelBreakBlocker(w, r),
      RivalDeal.absorb => absorbBlocker(w, r),
    };

ActionResult performRivalDeal(WorldState w, String rivalId, RivalDeal deal, {String? regionId}) {
  final r = w.rival(rivalId);
  if (r == null) return ActionResult.fail(tr('Нет такого соперника', 'No such rival'));
  switch (deal) {
    case RivalDeal.buyout:
      final region = regionId == null ? null : w.region(regionId);
      if (region == null) return ActionResult.fail(tr('Выберите регион', 'Choose a region'));
      return buyoutStake(w, r, region);
    case RivalDeal.cartel:
      return signCartel(w, r);
    case RivalDeal.cartelBreak:
      return breakCartel(w, r);
    case RivalDeal.absorb:
      return absorbRival(w, r);
  }
}
