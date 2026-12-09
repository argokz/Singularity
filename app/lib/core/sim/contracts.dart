import '../l10n.dart';
import '../models.dart';
import '../content/campaign.dart';
import '../content/codex.dart';
import '../rng.dart';
import 'actions.dart';
import 'balance.dart';

const _offerTicks = 20;
const _contractTicks = 18;

String contractSponsor(ContractKind kind) => switch (kind) {
  ContractKind.data => tr('Ассоциация исследователей', 'Research Association'),
  ContractKind.outreach => tr('Общественный фонд', 'Community Foundation'),
  ContractKind.foothold => tr('Технологический союз', 'Technology Union'),
};

String contractGoal(WorldState world, CampaignContract contract) {
  final target = contract.target.round();
  return switch (contract.kind) {
    ContractKind.data => tr('Накопить ещё 📊 $target данных', 'Collect 📊 $target more data'),
    ContractKind.outreach => tr('Поднять 🛡 Маскировку доверия ещё на $target%', 'Raise 🛡 Trust mask by $target% more'),
    ContractKind.foothold =>
      tr('Захватить ещё $target% региона «${world.region(contract.regionId)?.name ?? '—'}»',
          'Capture $target% more of "${world.region(contract.regionId)?.name ?? '—'}"'),
  };
}

double _value(WorldState world, ContractKind kind, String regionId) =>
    switch (kind) {
      ContractKind.data => world.res.data,
      ContractKind.outreach => world.res.mask,
      ContractKind.foothold => world.region(regionId)?.control ?? 0,
    };

double contractProgress(WorldState world, CampaignContract contract) => clampD(
  _value(world, contract.kind, contract.regionId) - contract.baseline,
  0,
  contract.target,
);

/// Одно предложение раз в 20 дней (кроме «Сингулярности»). Отдельный ГСЧ не влияет на события мира.
/// Захват региона не предлагается в «Гараже» (агентов ещё нет) и пока Марк
/// ждёт любой выполненный контракт: обещание кампании должно быть выполнимым.
CampaignContract? contractOffer(WorldState world) {
  final slot = world.tick ~/ _offerTicks;
  if (!world.isAlive ||
      // в «Сингулярности» вместо контрактов — мировые проекты
      world.era == Era.singularity ||
      world.contract != null ||
      world.lastContractSlot == slot) {
    return null;
  }
  final rng = Rng(world.seed ^ (slot * 0x9e3779b9));
  final candidates = world.regions.where((r) => r.control <= 90).toList();
  final kinds = [
    ContractKind.data,
    ContractKind.outreach,
    if (candidates.isNotEmpty && world.era != Era.garage && !contractPromiseOpen(world))
      ContractKind.foothold,
  ];
  final kind = rng.pick(kinds);
  final regionId = kind == ContractKind.foothold ? rng.pick(candidates).id : '';
  final scale = eraScale(world.era);
  final target = switch (kind) {
    ContractKind.data => 24 + 8.0 * world.era.index,
    // 🛡 ограничена сотней: цель не должна быть недостижимой
    ContractKind.outreach =>
      clampD(6.0 + 2 * world.era.index, 3, (100 - world.res.mask) * 0.8).roundToDouble(),
    ContractKind.foothold => 6.0 + world.era.index,
  };
  return CampaignContract(
    kind: kind,
    regionId: regionId,
    deadline: world.tick + _contractTicks,
    baseline: _value(world, kind, regionId),
    target: target,
    reward: (44 * scale).roundToDouble(),
  );
}

ActionResult acceptContract(
  WorldState world,
  int offeredSlot,
  CampaignContract offered,
) {
  final contract = contractOffer(world);
  final currentSlot = world.tick ~/ _offerTicks;
  if (contract == null ||
      offeredSlot != currentSlot ||
      contract.kind != offered.kind ||
      contract.regionId != offered.regionId ||
      contract.target != offered.target ||
      contract.reward != offered.reward) {
    return ActionResult.fail(tr('Это предложение уже недоступно', 'This offer is no longer available'));
  }
  world.lastContractSlot = currentSlot;
  world.contract = contract;
  world.addLog(
    tr('Контракт принят: ${contractGoal(world, contract)} за $_contractTicks дн.', 'Contract accepted: ${contractGoal(world, contract)} in $_contractTicks d.'),
  );
  return const ActionResult.ok();
}

int contractSlot(WorldState world) => world.tick ~/ _offerTicks;

double contractPenalty(WorldState world) =>
    4 * world.params.suspicionGain * codexTraceMult(world);

void updateContract(WorldState world) {
  final contract = world.contract;
  if (contract == null || !world.isAlive) return;
  if (contractProgress(world, contract) >= contract.target) {
    world.contract = null;
    world.res.money += contract.reward;
    recordCampaignDelivery(world, contract: true);
    world.addLog(
      tr('Контракт выполнен: +${contract.reward.round()} кредитов.', 'Contract complete: +${contract.reward.round()} credits.'),
      LogKind.good,
    );
  } else if (world.tick >= contract.deadline) {
    world.contract = null;
    final region = world.region(contract.regionId) ?? world.mostExposed;
    region.trace = clampD(region.trace + contractPenalty(world), 0, 100);
    world.addLog(tr('Срок контракта истёк. 👁 След в регионе «${region.name}» вырос.', 'The contract expired. 👁 Trace in "${region.name}" grew.'), LogKind.bad);
  }
}
