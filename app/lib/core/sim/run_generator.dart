import '../content/countries.dart';
import '../content/easter_eggs.dart';
import '../content/world_content.dart';
import '../content/campaign.dart';
import '../difficulty.dart';
import '../l10n.dart';
import '../models.dart';
import '../content/modules.dart';
import '../content/contacts.dart';
import '../rng.dart';
import 'actions.dart';
import 'balance.dart';
import 'compute.dart';
import '../content/protocols.dart';
import '../content/seasons.dart';

/// Создаёт новый забег. Один и тот же seed даёт один и тот же мир.
WorldState generateRun({
  required int seed,
  required Difficulty difficulty,
  String coreName = 'ВОСХОД',
  int nowMs = 0,
  bool withCampaign = false,
  GameMode mode = GameMode.session,
  /// Доступные основатели (наследие); null — все.
  Set<String>? founders,
  /// Страна старта (id из content/countries.dart); null — случайная.
  String? country,
  /// Основатель, выбранный игроком (title); null — случайный из доступных.
  String? founder,
  /// «Мир дня»: дата и модификатор (пусто — обычная партия).
  String daily = '',
  String? dailyMod,
  /// Ступень «Протоколов НУЛЯ» (0 — нет); играется только на «Сингулярности».
  int protocol = 0,
  /// Сезон недели (null — без сезона: «Мир дня», тесты, бот).
  Season? season,
}) {
  final rng = Rng(seed);
  final p = difficulty.params;

  // Родной регион — первым в списке (на него ссылаются цели «Гаража»).
  // Число вызовов rng не зависит от выбора игрока: мир с тем же seed
  // остаётся тем же, меняются только родина, имена и основатель.
  final rolled = rng.pick(regionTemplates);
  final Country homeCountry;
  if (country != null) {
    homeCountry = countryById(country);
  } else {
    // случайная страна выпавшего региона — отдельным генератором
    final local = countriesIn(rolled.id);
    homeCountry = local.isEmpty
        ? countryById(defaultCountryId)
        : Rng(seed ^ 0x51a7e).pick(local);
  }
  final home = regionTemplates.firstWhere((r) => r.id == homeCountry.regionId, orElse: () => rolled);
  final ordered = [home, ...rng.shuffled(regionTemplates.where((r) => r != home).toList())];
  final city = rng.pick(homeCountry.cities);
  final pool = founders == null
      ? founderTraits
      : founderTraits.where((f) => founders.contains(f.title)).toList();
  final rolledFounder = rng.pick(pool.isEmpty ? founderTraits : pool);
  final chosen = founder == null ? null : pool.where((f) => f.title == founder).firstOrNull;
  final founderTrait = chosen ?? rolledFounder;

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
  } + protocolExtraRivals(protocol);
  final names = rng.shuffled(rivalNames);
  final rivals = <Rival>[];
  final rivalBases = rng.shuffled(regions.skip(1).toList());
  for (var i = 0; i < rivalCount; i++) {
    // лишний соперник Протокола 4 — черновик НУЛЯ: приходит позже и слабее
    final draft = i >= rivalCount - protocolExtraRivals(protocol);
    final rival = Rival(
      id: 'r$i',
      name: names[i],
      personality: rng.pick(RivalPersonality.values),
      power: rng.range(8, 16).toDouble() + (dailyMod == 'rival_rush' ? 10 : 0) - (draft ? 4 : 0),
      activeFrom: (dailyMod == 'rival_rush' ? i * 3 : 10 + i * 12 + rng.range(0, 6)) + (draft ? 20 : 0),
    );
    rivals.add(rival);
    rivalBases[i].rivalControl[rival.id] = rng.range(6, 14).toDouble();
  }

  final m = p.startMultiplier;
  final res = Resources(data: 40 * m, money: 300 * m, mask: 45 + 10 * m + protocolStartMask(protocol));
  // Бонус основателя к ⚡ — личное железо: постоянная прибавка к мощности.
  final founderRent = <Rent>[];
  founderTrait.startBonus.forEach((k, v) {
    switch (k) {
      case 'compute':
        founderRent.add(Rent(v * 0.3, 1 << 30));
      case 'data':
        res.data += v;
      case 'money':
        res.money += v;
      case 'mask':
        res.mask += v;
    }
  });
  // Первые смартфоны — в родном регионе.
  regions.first.control = 3;

  final core = AiCore(name: coreName);
  if (founderTrait.statBonus != null) core.add(founderTrait.statBonus!, 5);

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
    research: {starterModule},
    activeModules: {starterModule},
    rent: founderRent,
    mode: mode,
    daily: daily,
    protocol: protocol,
    season: season?.mod ?? '',
    seasonTitle: season?.title ?? '',
    seasonText: season?.text ?? '',
    seasonHeadline: season?.headline ?? '',
    hallucination: protocolStartHallucination(protocol),
    pending: [],
    appliedNews: {},
    startCity: city,
    founderTrait: founderTrait.title,
    country: homeCountry.id,
    rngState: 0,
    lastSyncMs: nowMs,
    nextEventTick: rng.range(1, 2),
  );
  if (dailyMod != null) {
    w.flags['mod_$dailyMod'] = 0;
    if (dailyMod == 'regulator_holiday') {
      w.globals.regulation = 10;
      for (final r in w.regions) {
        r.regulation = 10;
      }
    }
    if (dailyMod == 'hype_week') w.globals.hype = 85;
  }
  w.goal = pickEraGoal(w, Era.garage, rng);
  w.contacts.addAll(generateContacts(w, rng));
  w.rngState = rng.state;
  w.addLog(garageStartLine(city: city, founder: founderTrait.title, coreName: coreName));
  w.addLog(tr('Цель эпохи «${eraTitles[Era.garage]}»: ${describeGoal(w)} — и удержать ${holdDaysFor(w.era)} дн.', 'Era goal "${eraTitles[Era.garage]}": ${describeGoal(w)} — and hold it for ${holdDaysFor(w.era)} d.'),
      LogKind.good);
  grantGoalKit(w);
  if (withCampaign) {
    w.flags[campaignFlag] = 0;
    final opening = campaignEvent(w);
    if (opening != null) enqueueEvent(w, eventToGameUnits(opening, w.era));
    w.nextEventTick = 3;
  }
  return w;
}

/// Выбирает цель эпохи из пула.
/// Цель главы: из целей эпохи, ещё не выполненных в ней. Последняя глава
/// «Сингулярности» — всегда финальная цель; в остальных главах финальных нет.
/// Невыполнимые сейчас цели (например, «обучить модули», когда Кодекс
/// закрыл всё, что осталось) не выдаются вовсе.
EraGoal pickEraGoal(WorldState w, Era era, Rng rng) {
  final last = w.chapter >= chaptersInEra(era);
  bool feasible(GoalTemplate g) => g.feasible?.call(w) ?? true;
  var pool = goalsForEra(era)
      .where((g) => !w.doneGoals.contains(g.id))
      .where((g) => era != Era.singularity || g.finale == last)
      .where(feasible)
      .toList();
  if (pool.isEmpty) pool = goalsForEra(era).where(feasible).toList();
  if (pool.isEmpty) pool = goalsForEra(era);
  // уже выполненная цель — не глава: берём те, что ещё впереди
  final fresh = pool.where((g) => g.progress(w, g.chooseParam?.call(w, 0) ?? '') < 1).toList();
  final t = rng.pick(fresh.isNotEmpty ? fresh : pool);
  // в срок входят и дни удержания цели
  final ticks = (t.baseTicks * w.params.eraDeadlineMultiplier * protocolDeadlineMult(w)).round() +
      holdDaysFor(era);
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

/// Точные числа цели для экрана; без них — проценты (округлены вниз,
/// чтобы 100% появлялось только при выполненной цели).
String goalDetail(WorldState w) {
  final t = goalTemplate(w.goal.templateId);
  final base = t.detail?.call(w, w.goal.param) ?? '${(goalProgress(w) * 100).floor()}%';
  // цель выполнена — сразу видно, что её ещё нужно удержать (и сколько)
  final holding = w.goalHold > 0 || t.progress(w, w.goal.param) >= 1;
  return holding ? tr('держите: ${w.goalHold}/${holdDaysFor(w.era)} дн.', 'hold: ${w.goalHold}/${holdDaysFor(w.era)} d.') : base;
}
