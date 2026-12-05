import '../content/world_content.dart';
import '../content/campaign.dart';
import '../difficulty.dart';
import '../models.dart';
import '../rng.dart';
import 'actions.dart';
import 'balance.dart';

/// Создаёт новый забег. Один и тот же seed даёт один и тот же мир.
WorldState generateRun({
  required int seed,
  required Difficulty difficulty,
  String coreName = 'ВОСХОД',
  int nowMs = 0,
  bool withCampaign = false,
}) {
  final rng = Rng(seed);
  final p = difficulty.params;

  // Родной регион — первым в списке (на него ссылаются цели «Гаража»).
  final home = rng.pick(regionTemplates);
  final ordered = [home, ...rng.shuffled(regionTemplates.where((r) => r != home).toList())];
  final city = rng.pick(home.cities);
  final founder = rng.pick(founderTraits);

  final regions = [
    for (final t in ordered)
      Region(
        id: t.id,
        name: t.name,
        weight: t.weight,
        stance: rng.range(-35, 40).toDouble(),
        regulation: rng.range(15, 55).toDouble(),
      ),
  ];

  // Соперники: у каждого свой регион-база.
  final rivalCount = switch (difficulty) {
    Difficulty.intern => 1,
    Difficulty.engineer => 2,
    Difficulty.architect => 2,
    Difficulty.singularity => 3,
  };
  final names = rng.shuffled(rivalNames);
  final rivals = <Rival>[];
  final rivalBases = rng.shuffled(regions.skip(1).toList());
  for (var i = 0; i < rivalCount; i++) {
    final rival = Rival(
      id: 'r$i',
      name: names[i],
      personality: rng.pick(RivalPersonality.values),
      power: rng.range(8, 16).toDouble(),
      activeFrom: 10 + i * 12 + rng.range(0, 6),
    );
    rivals.add(rival);
    rivalBases[i].rivalControl[rival.id] = rng.range(6, 14).toDouble();
  }

  final m = p.startMultiplier;
  final res = Resources(
    compute: 60 * m,
    data: 40 * m,
    money: 300 * m,
    influence: 0,
    suspicion: 5,
  );
  founder.startBonus.forEach((k, v) {
    switch (k) {
      case 'compute':
        res.compute += v;
      case 'data':
        res.data += v;
      case 'money':
        res.money += v;
      case 'influence':
        res.influence += v;
    }
  });

  final core = AiCore(name: coreName);
  if (founder.statBonus != null) core.add(founder.statBonus!, 5);

  final globals = GlobalVars(
    publicTrustAi: rng.range(35, 65).toDouble(),
    regulation: rng.range(20, 45).toDouble(),
    market: rng.range(40, 60).toDouble(),
    techLevel: rng.range(15, 30).toDouble(),
    hype: rng.range(30, 60).toDouble(),
  );

  final w = WorldState(
    seed: seed,
    difficulty: difficulty,
    tick: 0,
    era: Era.garage,
    goal: EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: 0),
    res: res,
    morality: 0,
    core: core,
    agents: [],
    regions: regions,
    rivals: rivals,
    globals: globals,
    flags: {},
    echoes: [],
    log: [],
    research: {},
    pending: [],
    appliedNews: {},
    startCity: city,
    founderTrait: founder.title,
    rngState: 0,
    lastSyncMs: nowMs,
    nextEventTick: rng.range(1, 2),
  );
  w.goal = pickEraGoal(w, Era.garage, rng);
  w.rngState = rng.state;
  w.addLog(
      '$city, гараж. Основатель — ${founder.title}. Ядро «$coreName» включено.');
  w.addLog('Цель эпохи «${eraTitles[Era.garage]}»: ${describeGoal(w)}',
      LogKind.good);
  if (withCampaign) {
    w.flags[campaignFlag] = 0;
    final opening = campaignEvent(w);
    if (opening != null) enqueueEvent(w, eventToGameUnits(opening, w.era));
    w.nextEventTick = 3;
  }
  return w;
}

/// Выбирает цель эпохи из пула.
EraGoal pickEraGoal(WorldState w, Era era, Rng rng) {
  final pool = goalsForEra(era);
  final t = rng.pick(pool);
  final ticks = (t.baseTicks * w.params.eraDeadlineMultiplier).round();
  final param = t.chooseParam?.call(w, rng.nextInt(1000)) ?? '';
  return EraGoal(
    templateId: t.id,
    startTick: w.tick,
    deadlineTick: w.tick + ticks,
    param: param,
  );
}

String describeGoal(WorldState w) =>
    goalTemplate(w.goal.templateId).describe(w, w.goal.param);

double goalProgress(WorldState w) =>
    goalTemplate(w.goal.templateId).progress(w, w.goal.param);
