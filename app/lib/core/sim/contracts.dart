import '../models.dart';
import '../content/campaign.dart';
import '../rng.dart';
import 'actions.dart';
import 'balance.dart';

const _offerTicks = 8;
const _contractTicks = 7;

String contractSponsor(ContractKind kind) => switch (kind) {
  ContractKind.data => 'Ассоциация исследователей',
  ContractKind.outreach => 'Общественный фонд',
  ContractKind.foothold => 'Технологический союз',
};

String contractGoal(WorldState world, CampaignContract contract) {
  final target = contract.target.round();
  return switch (contract.kind) {
    ContractKind.data => 'Увеличить запас данных на $target',
    ContractKind.outreach => 'Увеличить влияние на $target',
    ContractKind.foothold =>
      'Увеличить контроль на $target п. п. в регионе «${world.region(contract.regionId)?.name ?? '—'}»',
  };
}

double _value(WorldState world, ContractKind kind, String regionId) =>
    switch (kind) {
      ContractKind.data => world.res.data,
      ContractKind.outreach => world.res.influence,
      ContractKind.foothold => world.region(regionId)?.control ?? 0,
    };

double contractProgress(WorldState world, CampaignContract contract) => clampD(
  _value(world, contract.kind, contract.regionId) - contract.baseline,
  0,
  contract.target,
);

/// Одно предложение каждые восемь тиков. Отдельный ГСЧ не влияет на события мира.
CampaignContract? contractOffer(WorldState world) {
  final slot = world.tick ~/ _offerTicks;
  if (!world.isAlive ||
      world.contract != null ||
      world.lastContractSlot == slot) {
    return null;
  }
  final rng = Rng(world.seed ^ (slot * 0x9e3779b9));
  final candidates = world.regions.where((r) => r.control <= 90).toList();
  final kinds = [
    ContractKind.data,
    ContractKind.outreach,
    if (candidates.isNotEmpty) ContractKind.foothold,
  ];
  final kind = rng.pick(kinds);
  final regionId = kind == ContractKind.foothold ? rng.pick(candidates).id : '';
  final scale = eraScale(world.era);
  final target = switch (kind) {
    ContractKind.data => 24 + 8.0 * world.era.index,
    ContractKind.outreach => (10 * scale).roundToDouble(),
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
    return const ActionResult.fail('Это предложение уже недоступно');
  }
  world.lastContractSlot = currentSlot;
  world.contract = contract;
  world.addLog(
    'Контракт принят. ${contractGoal(world, contract)} за $_contractTicks тик.',
  );
  return const ActionResult.ok();
}

int contractSlot(WorldState world) => world.tick ~/ _offerTicks;

double contractPenalty(WorldState world) => 4 * world.params.suspicionGain;

void updateContract(WorldState world) {
  final contract = world.contract;
  if (contract == null || !world.isAlive) return;
  if (contractProgress(world, contract) >= contract.target) {
    world.contract = null;
    world.res.money += contract.reward;
    recordCampaignDelivery(world, contract: true);
    world.addLog(
      'Контракт выполнен: +${contract.reward.round()} кредитов.',
      LogKind.good,
    );
  } else if (world.tick >= contract.deadline) {
    world.contract = null;
    world.res.suspicion += contractPenalty(world);
    world.addLog('Срок контракта истёк. Подозрение выросло.', LogKind.bad);
  }
}
