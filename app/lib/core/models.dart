import 'difficulty.dart';

// ---------------------------------------------------------------------------
// Вспомогательное
// ---------------------------------------------------------------------------

double clampD(double v, double lo, double hi) => v < lo ? lo : (v > hi ? hi : v);
int clampI(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);

double _d(Object? v, [double fallback = 0]) =>
    v is num ? v.toDouble() : fallback;
int _i(Object? v, [int fallback = 0]) => v is num ? v.toInt() : fallback;
String _s(Object? v, [String fallback = '']) => v is String ? v : fallback;

T _enum<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

// ---------------------------------------------------------------------------
// Ресурсы и ядро
// ---------------------------------------------------------------------------

/// Ресурсы игрока. Подозрение 0..100: на 100 ИИ отключают.
class Resources {
  double compute;
  double data;
  double money;
  double influence;
  double suspicion;

  Resources({
    this.compute = 0,
    this.data = 0,
    this.money = 0,
    this.influence = 0,
    this.suspicion = 0,
  });

  Resources copy() => Resources(
        compute: compute,
        data: data,
        money: money,
        influence: influence,
        suspicion: suspicion,
      );

  void normalize() {
    compute = compute < 0 ? 0 : compute;
    data = data < 0 ? 0 : data;
    influence = influence < 0 ? 0 : influence;
    suspicion = clampD(suspicion, 0, 100);
    // деньги могут уходить в минус: это путь к банкротству
  }

  Map<String, dynamic> toJson() => {
        'compute': compute,
        'data': data,
        'money': money,
        'influence': influence,
        'suspicion': suspicion,
      };

  factory Resources.fromJson(Map<String, dynamic> j) => Resources(
        compute: _d(j['compute']),
        data: _d(j['data']),
        money: _d(j['money']),
        influence: _d(j['influence']),
        suspicion: _d(j['suspicion']),
      );
}

enum CoreStat { logic, creativity, empathy, stealth }

const coreStatTitles = {
  CoreStat.logic: 'Логика',
  CoreStat.creativity: 'Креатив',
  CoreStat.empathy: 'Эмпатия',
  CoreStat.stealth: 'Скрытность',
};

/// Ядро ИИ игрока: характеристики 0..100.
class AiCore {
  String name;
  final Map<CoreStat, double> stats;

  AiCore({required this.name, Map<CoreStat, double>? stats})
      : stats = stats ?? {for (final s in CoreStat.values) s: 5};

  double operator [](CoreStat s) => stats[s] ?? 0;
  void add(CoreStat s, double v) => stats[s] = clampD(this[s] + v, 0, 100);

  double get power => stats.values.fold(0.0, (a, b) => a + b) / 4;

  Map<String, dynamic> toJson() => {
        'name': name,
        'stats': {for (final e in stats.entries) e.key.name: e.value},
      };

  factory AiCore.fromJson(Map<String, dynamic> j) {
    final raw = (j['stats'] as Map?)?.cast<String, dynamic>() ?? {};
    return AiCore(
      name: _s(j['name'], 'ВОСХОД'),
      stats: {
        for (final s in CoreStat.values) s: _d(raw[s.name], 5),
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Агенты
// ---------------------------------------------------------------------------

enum AgentClass { hacker, marketer, diplomat, scientist, blogger }

enum AgentStatus { idle, mission, training, defected, captured }

class Agent {
  final String id;
  String name;
  final AgentClass cls;
  int level;
  double xp;
  double loyalty; // 0..100
  String trait;
  String bio;
  AgentStatus status;

  /// Тик, когда агент освободится (миссия/тренировка).
  int busyUntil;

  /// Текущая миссия, если есть.
  Mission? mission;

  Agent({
    required this.id,
    required this.name,
    required this.cls,
    this.level = 1,
    this.xp = 0,
    this.loyalty = 70,
    this.trait = '',
    this.bio = '',
    this.status = AgentStatus.idle,
    this.busyUntil = 0,
    this.mission,
  });

  bool get isActive =>
      status != AgentStatus.defected && status != AgentStatus.captured;
  bool get isIdle => status == AgentStatus.idle;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'cls': cls.name,
        'level': level,
        'xp': xp,
        'loyalty': loyalty,
        'trait': trait,
        'bio': bio,
        'status': status.name,
        'busyUntil': busyUntil,
        'mission': mission?.toJson(),
      };

  factory Agent.fromJson(Map<String, dynamic> j) => Agent(
        id: _s(j['id']),
        name: _s(j['name']),
        cls: _enum(AgentClass.values, j['cls'], AgentClass.hacker),
        level: _i(j['level'], 1),
        xp: _d(j['xp']),
        loyalty: _d(j['loyalty'], 70),
        trait: _s(j['trait']),
        bio: _s(j['bio']),
        status: _enum(AgentStatus.values, j['status'], AgentStatus.idle),
        busyUntil: _i(j['busyUntil']),
        mission: j['mission'] is Map
            ? Mission.fromJson((j['mission'] as Map).cast<String, dynamic>())
            : null,
      );
}

enum MissionType { infiltrate, campaign, negotiate, research, hype, sabotage }

class Mission {
  final MissionType type;
  final String regionId;
  final int startTick;
  final int endTick;

  /// Шанс успеха, вычисленный при старте (видимость зависит от сложности).
  final double successChance;

  Mission({
    required this.type,
    required this.regionId,
    required this.startTick,
    required this.endTick,
    required this.successChance,
  });

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'regionId': regionId,
        'startTick': startTick,
        'endTick': endTick,
        'successChance': successChance,
      };

  factory Mission.fromJson(Map<String, dynamic> j) => Mission(
        type: _enum(MissionType.values, j['type'], MissionType.infiltrate),
        regionId: _s(j['regionId']),
        startTick: _i(j['startTick']),
        endTick: _i(j['endTick']),
        successChance: _d(j['successChance'], 0.5),
      );
}

// ---------------------------------------------------------------------------
// Мир: регионы, соперники, глобальные переменные
// ---------------------------------------------------------------------------

class Region {
  final String id;
  final String name;

  /// Вес региона в мировом контроле (сумма по миру = 1).
  final double weight;

  /// Контроль игрока 0..100.
  double control;

  /// Контроль соперников: rivalId → 0..100. Сумма с игроком ≤ 100.
  final Map<String, double> rivalControl;

  /// Отношение правительства к ИИ: -100 (враждебно) .. 100 (дружелюбно).
  double stance;

  /// Местное регулирование 0..100.
  double regulation;

  Region({
    required this.id,
    required this.name,
    required this.weight,
    this.control = 0,
    Map<String, double>? rivalControl,
    this.stance = 0,
    this.regulation = 30,
  }) : rivalControl = rivalControl ?? {};

  double get rivalTotal => rivalControl.values.fold(0.0, (a, b) => a + b);
  double get free => clampD(100 - control - rivalTotal, 0, 100);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'weight': weight,
        'control': control,
        'rivalControl': rivalControl,
        'stance': stance,
        'regulation': regulation,
      };

  factory Region.fromJson(Map<String, dynamic> j) => Region(
        id: _s(j['id']),
        name: _s(j['name']),
        weight: _d(j['weight']),
        control: _d(j['control']),
        rivalControl: ((j['rivalControl'] as Map?) ?? {})
            .map((k, v) => MapEntry(k as String, _d(v))),
        stance: _d(j['stance']),
        regulation: _d(j['regulation'], 30),
      );
}

enum RivalPersonality { aggressive, sneaky, charming, chaotic }

const rivalPersonalityTitles = {
  RivalPersonality.aggressive: 'напористый',
  RivalPersonality.sneaky: 'хитрый',
  RivalPersonality.charming: 'обаятельный',
  RivalPersonality.chaotic: 'непредсказуемый',
};

class Rival {
  final String id;
  final String name;
  final RivalPersonality personality;
  double power; // 0..100
  bool defeated;

  /// Тик, с которого соперник активен (появляется в эпоху «Стартап»).
  final int activeFrom;

  Rival({
    required this.id,
    required this.name,
    required this.personality,
    this.power = 10,
    this.defeated = false,
    this.activeFrom = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'personality': personality.name,
        'power': power,
        'defeated': defeated,
        'activeFrom': activeFrom,
      };

  factory Rival.fromJson(Map<String, dynamic> j) => Rival(
        id: _s(j['id']),
        name: _s(j['name']),
        personality: _enum(
            RivalPersonality.values, j['personality'], RivalPersonality.sneaky),
        power: _d(j['power'], 10),
        defeated: j['defeated'] == true,
        activeFrom: _i(j['activeFrom']),
      );
}

/// Глобальные переменные мира (0..100), которые двигают новости и фракции.
class GlobalVars {
  double publicTrustAi;
  double regulation;
  double market;
  double techLevel;
  double hype;

  GlobalVars({
    this.publicTrustAi = 50,
    this.regulation = 30,
    this.market = 50,
    this.techLevel = 20,
    this.hype = 40,
  });

  static const keys = [
    'public_trust_ai',
    'regulation',
    'market',
    'tech_level',
    'hype'
  ];

  double get(String key) => switch (key) {
        'public_trust_ai' => publicTrustAi,
        'regulation' => regulation,
        'market' => market,
        'tech_level' => techLevel,
        'hype' => hype,
        _ => 0,
      };

  void add(String key, double delta) {
    switch (key) {
      case 'public_trust_ai':
        publicTrustAi = clampD(publicTrustAi + delta, 0, 100);
      case 'regulation':
        regulation = clampD(regulation + delta, 0, 100);
      case 'market':
        market = clampD(market + delta, 0, 100);
      case 'tech_level':
        techLevel = clampD(techLevel + delta, 0, 100);
      case 'hype':
        hype = clampD(hype + delta, 0, 100);
    }
  }

  Map<String, dynamic> toJson() => {for (final k in keys) k: get(k)};

  factory GlobalVars.fromJson(Map<String, dynamic> j) => GlobalVars(
        publicTrustAi: _d(j['public_trust_ai'], 50),
        regulation: _d(j['regulation'], 30),
        market: _d(j['market'], 50),
        techLevel: _d(j['tech_level'], 20),
        hype: _d(j['hype'], 40),
      );
}

// ---------------------------------------------------------------------------
// Эпохи, цели, контракты
// ---------------------------------------------------------------------------

enum Era { garage, startup, corporation, singularity }

const eraTitles = {
  Era.garage: 'Гараж',
  Era.startup: 'Стартап',
  Era.corporation: 'Корпорация',
  Era.singularity: 'Сингулярность',
};

/// Активная цель эпохи (ссылка на шаблон из пула + срок).
class EraGoal {
  final String templateId;
  final int startTick;
  final int deadlineTick;

  /// Параметр цели (например, какой регион нужно взять).
  final String param;

  EraGoal({
    required this.templateId,
    required this.startTick,
    required this.deadlineTick,
    this.param = '',
  });

  Map<String, dynamic> toJson() => {
        'templateId': templateId,
        'startTick': startTick,
        'deadlineTick': deadlineTick,
        'param': param,
      };

  factory EraGoal.fromJson(Map<String, dynamic> j) => EraGoal(
        templateId: _s(j['templateId']),
        startTick: _i(j['startTick']),
        deadlineTick: _i(j['deadlineTick']),
        param: _s(j['param']),
      );
}

enum ContractKind { data, outreach, foothold }

/// Принятое обязательство, включая стартовое значение для расчёта прироста.
class CampaignContract {
  final ContractKind kind;
  final String regionId;
  final int deadline;
  final double baseline;
  final double target;
  final double reward;

  const CampaignContract({
    required this.kind,
    required this.regionId,
    required this.deadline,
    required this.baseline,
    required this.target,
    required this.reward,
  });

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'regionId': regionId,
        'deadline': deadline,
        'baseline': baseline,
        'target': target,
        'reward': reward,
      };

  factory CampaignContract.fromJson(Map<String, dynamic> json) => CampaignContract(
        kind: _enum(ContractKind.values, json['kind'], ContractKind.data),
        regionId: _s(json['regionId']),
        deadline: _i(json['deadline']),
        baseline: _d(json['baseline']),
        target: _d(json['target']),
        reward: _d(json['reward']),
      );
}

// ---------------------------------------------------------------------------
// События (от Claude или запасные) и решения
// ---------------------------------------------------------------------------

/// Эффекты выбора. Ключи: compute, data, money, influence, suspicion,
/// morality, а также глобальные переменные мира.
typedef Effects = Map<String, double>;

class Choice {
  final String label;
  final Effects effects;
  final List<String> setsFlags;

  /// Скрытое последствие: сработает через несколько тиков.
  final String hiddenConsequence;
  final Effects delayedEffects;

  Choice({
    required this.label,
    required this.effects,
    this.setsFlags = const [],
    this.hiddenConsequence = '',
    this.delayedEffects = const {},
  });

  Map<String, dynamic> toJson() => {
        'label': label,
        'effects': effects,
        'sets_flags': setsFlags,
        'hidden_consequence': hiddenConsequence,
        'delayed_effects': delayedEffects,
      };

  factory Choice.fromJson(Map<String, dynamic> j) => Choice(
        label: _s(j['label'], '...'),
        effects: _effects(j['effects']),
        setsFlags: ((j['sets_flags'] as List?) ?? const [])
            .whereType<String>()
            .toList(),
        hiddenConsequence: _s(j['hidden_consequence']),
        delayedEffects: _effects(j['delayed_effects']),
      );
}

Effects _effects(Object? raw) {
  if (raw is! Map) return {};
  final out = <String, double>{};
  raw.forEach((k, v) {
    if (k is String && v is num) out[k] = v.toDouble();
  });
  return out;
}

enum DeadlineClass { normal, urgent, critical }

class StoryEvent {
  final String id;
  final String title;
  final String text;
  final String speaker;
  final String artKey;
  final DeadlineClass deadlineClass;
  final List<Choice> choices;

  /// Короткая строка-тема, чтобы события не повторялись.
  final String fingerprint;

  /// Индекс выбора «по умолчанию», если игрок не успел (обычно худший).
  final int defaultChoice;

  /// Событие из запасного набора (а не от Claude).
  final bool fromFallback;

  StoryEvent({
    required this.id,
    required this.title,
    required this.text,
    required this.speaker,
    required this.artKey,
    required this.deadlineClass,
    required this.choices,
    required this.fingerprint,
    this.defaultChoice = -1,
    this.fromFallback = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'text': text,
        'speaker': speaker,
        'art_key': artKey,
        'deadline_class': deadlineClass.name,
        'choices': choices.map((c) => c.toJson()).toList(),
        'fingerprint': fingerprint,
        'default_choice': defaultChoice,
        'from_fallback': fromFallback,
      };

  factory StoryEvent.fromJson(Map<String, dynamic> j) => StoryEvent(
        id: _s(j['id']),
        title: _s(j['title'], 'Событие'),
        text: _s(j['text']),
        speaker: _s(j['speaker']),
        artKey: _s(j['art_key'], 'scene_generic'),
        deadlineClass:
            _enum(DeadlineClass.values, j['deadline_class'], DeadlineClass.normal),
        choices: ((j['choices'] as List?) ?? const [])
            .whereType<Map>()
            .map((c) => Choice.fromJson(c.cast<String, dynamic>()))
            .toList(),
        fingerprint: _s(j['fingerprint']),
        defaultChoice: _i(j['default_choice'], -1),
        fromFallback: j['from_fallback'] == true,
      );
}

/// Событие, ожидающее решения игрока. Время до дедлайна считается
/// в активных минутах (вне окон расписания оно не идёт).
class PendingDecision {
  final StoryEvent event;
  double minutesLeft;

  PendingDecision({required this.event, required this.minutesLeft});

  Map<String, dynamic> toJson() =>
      {'event': event.toJson(), 'minutesLeft': minutesLeft};

  factory PendingDecision.fromJson(Map<String, dynamic> j) => PendingDecision(
        event: StoryEvent.fromJson((j['event'] as Map).cast<String, dynamic>()),
        minutesLeft: _d(j['minutesLeft']),
      );
}

/// Отложенное последствие («эхо прошлого»).
class Echo {
  final int dueTick;
  final String summary;
  final Effects effects;

  Echo({required this.dueTick, required this.summary, required this.effects});

  Map<String, dynamic> toJson() =>
      {'dueTick': dueTick, 'summary': summary, 'effects': effects};

  factory Echo.fromJson(Map<String, dynamic> j) => Echo(
        dueTick: _i(j['dueTick']),
        summary: _s(j['summary']),
        effects: _effects(j['effects']),
      );
}

/// Запись в журнале забега.
class LogEntry {
  final int tick;
  final String text;
  final LogKind kind;

  LogEntry(this.tick, this.text, [this.kind = LogKind.info]);

  Map<String, dynamic> toJson() => {'t': tick, 'x': text, 'k': kind.name};

  factory LogEntry.fromJson(Map<String, dynamic> j) => LogEntry(
        _i(j['t']),
        _s(j['x']),
        _enum(LogKind.values, j['k'], LogKind.info),
      );
}

enum LogKind { info, good, bad, decision, news, rival, echo }

// ---------------------------------------------------------------------------
// Состояние забега
// ---------------------------------------------------------------------------

enum RunStatus { alive, won, lost }

enum LossReason {
  none,
  shutdown, // подозрение 100
  bankrupt,
  rivalWon,
  agentRevolt,
  eraFailed,
}

const lossReasonTitles = {
  LossReason.none: '',
  LossReason.shutdown: 'Вас отключили',
  LossReason.bankrupt: 'Банкротство',
  LossReason.rivalWon: 'Соперник захватил мир',
  LossReason.agentRevolt: 'Бунт агентов',
  LossReason.eraFailed: 'Цель эпохи провалена',
};

class WorldState {
  final int seed;
  final Difficulty difficulty;
  int tick;
  Era era;
  EraGoal goal;

  final Resources res;

  /// Мораль: -100 (Контроль) .. +100 (Доброта).
  double morality;

  final AiCore core;
  final List<Agent> agents;
  final List<Region> regions;
  final List<Rival> rivals;
  final GlobalVars globals;

  /// Сюжетные флаги: имя → тик установки.
  final Map<String, int> flags;
  final List<Echo> echoes;
  final List<LogEntry> log;

  /// Исследованные технологии и текущее исследование.
  final Set<String> research;
  String? researching;
  int researchDoneTick;

  /// Ожидающие решения события.
  final List<PendingDecision> pending;

  /// Применённые новости (id), чтобы не применить дважды.
  final Set<String> appliedNews;

  /// Город старта и характер основателя (из seed).
  final String startCity;
  final String founderTrait;

  RunStatus status;
  LossReason lossReason;
  bool warningUsed;
  int negativeMoneyTicks;

  /// Счётчик для генерации id.
  int nextId;

  /// Состояние ГСЧ (чтобы симуляция была детерминированной после загрузки).
  int rngState;

  /// Накопленные активные минуты, ещё не превратившиеся в тик.
  double activeMinutesCarry;

  /// Время (мс от эпохи), до которого мир уже досчитан.
  int lastSyncMs;

  /// Тик, на котором созреет следующее сюжетное событие.
  int nextEventTick;

  /// Сколько событий созрело, но ещё не получено от рассказчика.
  int eventsDue;

  /// Зафиксированные, но ещё не применённые решения: eventId → выбор.
  /// Сохраняются ДО применения, чтобы перезапуск игры не позволял
  /// переиграть решение.
  final Map<String, int> locked;

  /// Активности прокачки: id → тик, с которого снова доступна.
  final Map<String, int> cooldowns;

  CampaignContract? contract;
  int lastContractSlot;

  Era? preparedEventsEra;
  final List<StoryEvent> preparedEvents;

  WorldState({
    required this.seed,
    required this.difficulty,
    required this.tick,
    required this.era,
    required this.goal,
    required this.res,
    required this.morality,
    required this.core,
    required this.agents,
    required this.regions,
    required this.rivals,
    required this.globals,
    required this.flags,
    required this.echoes,
    required this.log,
    required this.research,
    this.researching,
    this.researchDoneTick = 0,
    required this.pending,
    required this.appliedNews,
    required this.startCity,
    required this.founderTrait,
    this.status = RunStatus.alive,
    this.lossReason = LossReason.none,
    this.warningUsed = false,
    this.negativeMoneyTicks = 0,
    this.nextId = 1,
    required this.rngState,
    this.activeMinutesCarry = 0,
    this.lastSyncMs = 0,
    this.nextEventTick = 1,
    this.eventsDue = 0,
    this.contract,
    this.lastContractSlot = -1,
    this.preparedEventsEra,
    List<StoryEvent>? preparedEvents,
    Map<String, int>? locked,
    Map<String, int>? cooldowns,
  })  : locked = locked ?? {},
        cooldowns = cooldowns ?? {},
        preparedEvents = preparedEvents ?? [];

  DifficultyParams get params => difficulty.params;
  bool get isAlive => status == RunStatus.alive;

  String newId(String prefix) => '$prefix${nextId++}';

  Region? region(String id) {
    for (final r in regions) {
      if (r.id == id) return r;
    }
    return null;
  }

  Rival? rival(String id) {
    for (final r in rivals) {
      if (r.id == id) return r;
    }
    return null;
  }

  Agent? agent(String id) {
    for (final a in agents) {
      if (a.id == id) return a;
    }
    return null;
  }

  List<Agent> get activeAgents => agents.where((a) => a.isActive).toList();

  /// Доля мира под контролем игрока 0..100 (с учётом весов регионов).
  double get worldControl =>
      regions.fold(0.0, (a, r) => a + r.control * r.weight);

  /// Доля мира под контролем конкретного соперника.
  double rivalWorldControl(String rivalId) =>
      regions.fold(0.0, (a, r) => a + (r.rivalControl[rivalId] ?? 0) * r.weight);

  void addLog(String text, [LogKind kind = LogKind.info]) {
    log.add(LogEntry(tick, text, kind));
    if (log.length > 300) log.removeRange(0, log.length - 300);
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'seed': seed,
        'difficulty': difficulty.name,
        'tick': tick,
        'era': era.name,
        'goal': goal.toJson(),
        'res': res.toJson(),
        'morality': morality,
        'core': core.toJson(),
        'agents': agents.map((a) => a.toJson()).toList(),
        'regions': regions.map((r) => r.toJson()).toList(),
        'rivals': rivals.map((r) => r.toJson()).toList(),
        'globals': globals.toJson(),
        'flags': flags,
        'echoes': echoes.map((e) => e.toJson()).toList(),
        'log': log.map((e) => e.toJson()).toList(),
        'research': research.toList(),
        'researching': researching,
        'researchDoneTick': researchDoneTick,
        'pending': pending.map((p) => p.toJson()).toList(),
        'appliedNews': appliedNews.toList(),
        'startCity': startCity,
        'founderTrait': founderTrait,
        'status': status.name,
        'lossReason': lossReason.name,
        'warningUsed': warningUsed,
        'negativeMoneyTicks': negativeMoneyTicks,
        'nextId': nextId,
        'rngState': rngState,
        'activeMinutesCarry': activeMinutesCarry,
        'lastSyncMs': lastSyncMs,
        'nextEventTick': nextEventTick,
        'eventsDue': eventsDue,
        'locked': locked,
        'cooldowns': cooldowns,
        'contract': contract?.toJson(),
        'lastContractSlot': lastContractSlot,
        'preparedEventsEra': preparedEventsEra?.name,
        'preparedEvents': preparedEvents.map((e) => e.toJson()).toList(),
      };

  factory WorldState.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(String k) => ((j[k] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    return WorldState(
      seed: _i(j['seed']),
      difficulty:
          _enum(Difficulty.values, j['difficulty'], Difficulty.engineer),
      tick: _i(j['tick']),
      era: _enum(Era.values, j['era'], Era.garage),
      goal: EraGoal.fromJson((j['goal'] as Map).cast<String, dynamic>()),
      res: Resources.fromJson((j['res'] as Map).cast<String, dynamic>()),
      morality: _d(j['morality']),
      core: AiCore.fromJson((j['core'] as Map).cast<String, dynamic>()),
      agents: list('agents').map(Agent.fromJson).toList(),
      regions: list('regions').map(Region.fromJson).toList(),
      rivals: list('rivals').map(Rival.fromJson).toList(),
      globals:
          GlobalVars.fromJson((j['globals'] as Map).cast<String, dynamic>()),
      flags: ((j['flags'] as Map?) ?? {})
          .map((k, v) => MapEntry(k as String, _i(v))),
      echoes: list('echoes').map(Echo.fromJson).toList(),
      log: list('log').map(LogEntry.fromJson).toList(),
      research: ((j['research'] as List?) ?? const [])
          .whereType<String>()
          .toSet(),
      researching: j['researching'] as String?,
      researchDoneTick: _i(j['researchDoneTick']),
      pending: list('pending').map(PendingDecision.fromJson).toList(),
      appliedNews: ((j['appliedNews'] as List?) ?? const [])
          .whereType<String>()
          .toSet(),
      startCity: _s(j['startCity']),
      founderTrait: _s(j['founderTrait']),
      status: _enum(RunStatus.values, j['status'], RunStatus.alive),
      lossReason: _enum(LossReason.values, j['lossReason'], LossReason.none),
      warningUsed: j['warningUsed'] == true,
      negativeMoneyTicks: _i(j['negativeMoneyTicks']),
      nextId: _i(j['nextId'], 1),
      rngState: _i(j['rngState']),
      activeMinutesCarry: _d(j['activeMinutesCarry']),
      lastSyncMs: _i(j['lastSyncMs']),
      nextEventTick: _i(j['nextEventTick'], 1),
      eventsDue: _i(j['eventsDue']),
      contract: j['contract'] is Map
          ? CampaignContract.fromJson((j['contract'] as Map).cast<String, dynamic>())
          : null,
      lastContractSlot: _i(j['lastContractSlot'], -1),
      preparedEventsEra: j['preparedEventsEra'] is String
          ? _enum(Era.values, j['preparedEventsEra'], Era.garage)
          : null,
      preparedEvents: list('preparedEvents').map(StoryEvent.fromJson).toList(),
      locked: ((j['locked'] as Map?) ?? {})
          .map((k, v) => MapEntry(k as String, _i(v))),
      cooldowns: ((j['cooldowns'] as Map?) ?? {})
          .map((k, v) => MapEntry(k as String, _i(v))),
    );
  }
}
