import '../content/contacts.dart';
import '../content/fusion.dart';
import '../content/modules.dart';
import '../content/world_content.dart';
import '../content/campaign.dart';
import '../content/codex.dart';
import '../content/megaprojects.dart';
import '../content/products.dart';
import '../content/rival_diplomacy.dart';
import '../difficulty.dart';
import '../models.dart';
import '../rng.dart';
import 'actions.dart';
import 'ai_mind.dart';
import 'codex_rules.dart';
import 'contracts.dart';
import 'flagship.dart';
import 'megaprojects.dart';
import 'rescue.dart';
import 'rival_deals.dart';
import 'compute.dart';
import 'balance.dart';
import 'missions.dart';
import 'operations.dart';
import 'partners.dart';
import 'run_generator.dart';
import 'world_tick.dart';

/// Синтетическое событие для бота и тестов (без Claude).
/// Один вариант обычно безопасный, другой — жадный и рискованный.
StoryEvent syntheticEvent(WorldState w, Rng rng) {
  final s = 10.0 * (1 + w.era.index);
  Effects greedy() => {
        'money': rng.range(5, 15) * s,
        'influence': rng.range(2, 8) * s / 2,
        'suspicion': rng.range(4, 14).toDouble(),
        'morality': -rng.range(3, 10).toDouble(),
      };
  Effects safe() => {
        'money': -rng.range(0, 6) * s,
        'suspicion': -rng.range(0, 6).toDouble(),
        'morality': rng.range(2, 8).toDouble(),
      };
  Effects wild() => {
        'compute': rng.range(-5, 12) * s,
        'data': rng.range(-5, 12) * s,
        'suspicion': rng.range(-4, 10).toDouble(),
      };
  final choices = [
    Choice(label: 'Жадно', effects: greedy()),
    Choice(label: 'Осторожно', effects: safe()),
    if (rng.chance(0.5))
      Choice(
        label: 'Рискнуть',
        effects: wild(),
        hiddenConsequence: 'риск аукнулся',
        delayedEffects: {'suspicion': rng.range(-3, 8).toDouble()},
      ),
  ];
  return StoryEvent(
    id: w.newId('e'),
    title: 'Синтетика ${w.tick}',
    text: '',
    speaker: '',
    artKey: 'scene_generic',
    deadlineClass: rng.pick(DeadlineClass.values),
    choices: choices,
    fingerprint: 'synthetic-${w.tick}',
    defaultChoice: 0,
  );
}

/// Как часто бот берёт свою идею ядра (из 100), обычно и при 🧠 > 60.
const botIdeaChance = 25;
const botIdeaHighChance = 50;

/// Насколько задание парой должно быть ценнее одиночного (напарник тоже занят).
const botPairMargin = 0.1;

/// Сколько ценности бот видит в том, что связка не оставляет следа.
const botPairTraceValue = 0.4;

/// Выше этого следа бот не лезет в регион даже парой.
const botPairMaxTrace = 85.0;

/// Выкуп доли: деньги не ниже стольких резервов и доля соперника от стольки %.
const botBuyoutRichness = 5.0;
const botBuyoutMinShare = 20.0;

/// Простой, но разумный бот-игрок. [skill] 0..1: насколько он аккуратен.
class BalanceBot {
  final double skill;

  /// Рычаги, которыми бот не пользуется (для проверки баланса по одному):
  /// 'codex', 'product', 'deals' ('absorb', 'cartel', 'buyout'), 'projects',
  /// 'rescue', 'pairs', 'idea', 'contracts'.
  final Set<String> skip;
  BalanceBot({this.skill = 0.7, this.skip = const {}});

  /// Сколько раз бот воспользовался каждым рычагом (для тестов и отчёта).
  final Map<String, int> used = {};
  void _use(String lever) => used[lever] = (used[lever] ?? 0) + 1;

  /// Сколько 📊 можно тратить: пока идёт контракт на данные, бот копит.
  double _spareData(WorldState w) {
    final c = w.contract;
    if (c == null || c.kind != ContractKind.data) return w.res.data;
    return w.res.data - (c.baseline + c.target);
  }

  /// Решения: обычно выбирает вариант с лучшей оценкой с поправкой на
  /// подозрение; иногда ошибается или не успевает.
  void decide(WorldState w, Rng rng) {
    for (final p in [...w.pending]) {
      if (rng.chance(0.06 * (1 - skill) + 0.01)) {
        resolveDecision(w, p.event.id, 0, timedOut: true);
        continue;
      }
      var best = codexDefaultChoice(w, p.event);
      var bestScore = double.negativeInfinity;
      // ядро может отказаться от варианта («Скучно. Не буду») — как в игре
      final bored = aiBoredChoiceIndex(w, p.event);
      // Кодекс закрывает варианты: бот их не берёт, пока есть свободный
      final locks = codexLocks(w, p.event);
      final allLocked = locks.length >= p.event.choices.length;
      for (var i = 0; i < p.event.choices.length; i++) {
        if (i == bored) continue;
        final e = p.event.choices[i].effects;
        final danger = (w.alarm / 100) * 3 + w.rubilnik / 40;
        var score = (e['money'] ?? 0) / 20 +
            (e['influence'] ?? 0) * 0.5 +
            (e['mask'] ?? 0) * 0.8 +
            (e['compute'] ?? 0) / 30 +
            (e['data'] ?? 0) / 30 -
            (e['suspicion'] ?? 0) * (1 + danger);
        score += (rng.nextDouble() - 0.5) * 10 * (1 - skill);
        // случайность тянем и для закрытых — поток ГСЧ бота не сдвигается
        if (!allLocked && locks.containsKey(i)) continue;
        if (score > bestScore) {
          bestScore = score;
          best = i;
        }
      }
      if (_takeIdea(w, p.event, breaksCodex: locks.containsKey(best))) {
        _use('idea');
        resolveDecision(w, p.event.id, aiOwnChoiceIndex(p.event));
        continue;
      }
      // свободных нет — только тогда бот нарушает Кодекс
      if (locks.containsKey(best)) {
        violateCodex(w, p.event, best);
        _use('codex_break');
      }
      resolveDecision(w, p.event.id, best);
    }
  }

  /// Своя идея ядра (🧠 > 40): исход заранее не виден, поэтому обычный
  /// игрок берёт её иногда — чаще, когда 🧠 высокое и ядро «рвётся» само, и
  /// всегда, когда иначе пришлось бы нарушить Кодекс (идея ему не подчиняется).
  /// «Иногда» — по хэшу карточки, чтобы не сдвигать поток ГСЧ бота.
  bool _takeIdea(WorldState w, StoryEvent e, {required bool breaksCodex}) {
    if (skip.contains('idea') || !aiOwnChoiceAvailable(w, e)) return false;
    if (breaksCodex) return true;
    final roll = stableHash('${w.seed}|${e.id}|bot_idea') % 100;
    return roll < (w.hallucination > 60 ? botIdeaHighChance : botIdeaChance);
  }

  void act(WorldState w, Rng rng) {
    if (!w.isAlive) return;
    final goal = w.goal.templateId;
    final reserve = 60.0 * (1 + w.era.index);

    _newLevers(w, reserve);
    _contracts(w);
    _manageCompute(w, reserve);

    // Обучение слоёв: самый дешёвый доступный модуль.
    if (w.researching == null) {
      final available = neuralModules.where((m) => learnBlocker(w, m) == null).toList()
        ..sort((a, b) => a.dataCost.compareTo(b.dataCost));
      if (available.isNotEmpty &&
          (goal == 'corp_research' || _spareData(w) > available.first.dataCost * 1.3)) {
        startLearning(w, available.first.id);
      }
    }

    _useCycleTools(w, rng, reserve);

    // Дообучение, если модель начала «бредить».
    if (w.hallucination > 45 && _spareData(w) > fineTuneCost(w) * 2) fineTune(w);

    // Найм.
    final hireReserve = goal == 'garage_money' ? 450.0 : reserve;
    final wantAgents = goal == 'garage_agents' ? 3 : (w.era.index + 2);
    if (w.activeAgents.length < wantAgents || goal == 'garage_agents') {
      final order = [
        AgentClass.hacker,
        AgentClass.marketer,
        AgentClass.blogger,
        AgentClass.diplomat,
        AgentClass.scientist,
      ];
      for (final cls in rng.shuffled(order)) {
        final cost = hireCost(w, cls);
        final keep = goal == 'garage_agents' ? 0 : hireReserve;
        if (hireBlocker(w, cls) == null && w.res.money - cost.money >= keep) {
          hireAgent(w, cls, '');
          break;
        }
      }
    }

    // Тренировка ядра.
    final tc = trainCost(w);
    final trainFactor = goal == 'garage_core' ? 1.0 : 3.0;
    for (var i = 0; i < (goal == 'garage_core' ? 3 : 1); i++) {
      if (_spareData(w) >= tc * trainFactor) {
        CoreStat stat;
        if (w.alarm > 40) {
          stat = CoreStat.stealth;
        } else {
          final sorted = [...CoreStat.values]..sort((a, b) => w.core[a].compareTo(w.core[b]));
          stat = sorted.first;
        }
        trainCore(w, stat, 0.4 + rng.nextDouble() * 0.6 * skill + 0.2);
      }
    }

    // Миссии.
    // Осторожный игрок притормаживает, когда 👁 высокое.
    final limit = 35 + 25 * (1 - skill);
    final cautious = w.alarm > limit || w.rubilnik > 20;
    final frozen = w.alarm > limit + 15 || w.rubilnik > 50;
    var missionsThisTick = 0;
    _rescue(w);
    for (final a in w.agents.where((a) => a.isIdle).toList()) {
      if (!a.isIdle) continue; // уже ушёл напарником
      if (a.loyalty < 35 && w.res.money > agentTrainingCost(w, a) + reserve) {
        trainAgent(w, a.id);
        continue;
      }
      if (frozen) continue;
      if (cautious &&
          (a.cls == AgentClass.hacker || missionsThisTick >= 1)) {
        continue;
      }
      missionsThisTick++;
      final types = agentClasses[a.cls]!.missions;
      var bestType = types.first;
      Region? bestRegion;
      var bestValue = double.negativeInfinity;
      for (final t in types) {
        for (final r in w.regions) {
          // аккуратный игрок не лезет туда, где вот-вот закроют границы
          if (r.trace > 40 + 15 * (1 - skill)) continue;
          final chance = missionChance(w, a, t, r);
          var value = chance;
          if (t == MissionType.infiltrate) {
            value += (r.free + r.rivalTotal * 0.5) / 100 * r.weight * 4;
          }
          if (t == MissionType.sabotage) {
            value += r.rivalTotal / 60;
            final target = goalRivalId(w.goal.param);
            if (goal == 'startup_beat_rival' && (r.rivalControl[target] ?? 0) > 0) {
              value += 1;
            }
          }
          value += _regionBonus(w, t, r);
          if (value > bestValue) {
            bestValue = value;
            bestType = t;
            bestRegion = r;
          }
        }
      }
      if (_pairMission(w, a, bestValue, cautious: cautious)) continue;
      if (bestRegion != null) startMission(w, a.id, bestType, bestRegion.id);
    }
  }

  /// Прибавка ценности задания за цель эпохи и контракт.
  double _regionBonus(WorldState w, MissionType t, Region r) {
    var v = 0.0;
    if (w.goal.param == r.id) v += 0.4;
    final goal = w.goal.templateId;
    if (goal == 'corp_three' && r.control >= 15 && r.control < 35) v += 0.5;
    final c = w.contract;
    if (c != null && c.kind == ContractKind.foothold && c.regionId == r.id &&
        t == MissionType.infiltrate) {
      v += 0.6;
    }
    return v;
  }

  /// Напарники: закрытый цензурой регион (👁 ≥ 50) бот в одиночку обходит,
  /// а с известной связкой идёт туда, если это выгоднее лучшего одиночного
  /// задания. Когда тревожно — только «Тихий вход», он не оставляет следа.
  bool _pairMission(WorldState w, Agent lead, double soloValue, {required bool cautious}) {
    if (skip.contains('pairs') || !pairsUnlocked(w)) return false;
    Agent? bestPartner;
    MissionType? bestType;
    Region? bestRegion;
    var bestValue = soloValue + botPairMargin;
    for (final r in w.regions.where((r) => r.closed && r.trace < botPairMaxTrace)) {
      for (final t in agentClasses[lead.cls]!.missions) {
        for (final p in w.agents) {
          if (p.id == lead.id || !p.isIdle || p.loyalty < 35) continue;
          final info = pairComboInfo(lead.cls, p.cls);
          if (info.id == PairCombo.teamwork) continue; // связки нет — не рискуем
          if (cautious && info.traceMult > 0) continue;
          if (info.traceMult >= 1 && r.trace > 65) continue;
          if (partnerBlocker(w, lead, p, t, r) != null) continue;
          final chance = pairMissionChance(w, lead, p, t, r);
          if (chance < 0.45) continue;
          var value = chance;
          if (t == MissionType.infiltrate) {
            value += (r.free + r.rivalTotal * 0.5) / 100 * r.weight * 4;
          }
          if (t == MissionType.sabotage) value += r.rivalTotal / 60;
          value += _regionBonus(w, t, r);
          // одиночное задание оставляет след, а связка его снижает
          value += (1 - info.traceMult) * botPairTraceValue;
          if (value > bestValue) {
            bestValue = value;
            bestPartner = p;
            bestType = t;
            bestRegion = r;
          }
        }
      }
    }
    if (bestPartner == null) return false;
    final ok = startMission(w, lead.id, bestType!, bestRegion!.id, partnerId: bestPartner.id).ok;
    if (ok) _use('pairs');
    return ok;
  }

  /// Контракты: бот берёт только те, что, по прикидке, успеет выполнить.
  void _contracts(WorldState w) {
    // прошлый контракт закрылся: выполнен, если за этот день есть запись
    // о выплате (по сроку не понять — провал тоже снимается в день срока)
    final last = _lastContract;
    if (last != null && w.contract == null) {
      final paid = w.log.reversed
          .takeWhile((l) => l.tick == w.tick)
          .any((l) => l.text.startsWith('Контракт выполнен'));
      if (paid) _use('contracts_done');
      _lastContract = null;
    }
    if (skip.contains('contracts') || w.contract != null) return;
    final offer = contractOffer(w);
    if (offer == null || !_canFulfil(w, offer)) return;
    if (acceptContract(w, contractSlot(w), offer).ok) {
      _use('contracts');
      _lastContract = w.contract;
    }
  }

  CampaignContract? _lastContract;

  bool _canFulfil(WorldState w, CampaignContract c) {
    const days = 18;
    switch (c.kind) {
      case ContractKind.data:
        // пока контракт идёт, бот копит данные: хватает притока за срок
        return dailyIncome(w).data * days >= c.target * 1.4;
      case ContractKind.outreach:
        // 🛡 тянется к доверию к ИИ; кампании и ролики добавляют ещё
        final drift = (w.globals.publicTrustAi - w.res.mask) * 0.3;
        final crew = w.activeAgents
            .where((a) => a.cls == AgentClass.marketer || a.cls == AgentClass.blogger)
            .length;
        return drift + crew * 4 >= c.target * 1.2;
      case ContractKind.foothold:
        final r = w.region(c.regionId);
        if (r == null) return false;
        final hackers = w.activeAgents.where((a) => a.cls == AgentClass.hacker).length;
        return hackers > 0 && r.trace < 35 && r.free >= c.target * 1.5;
    }
  }

  /// Рычаги эпох: Кодекс, флагманский продукт, сделки с соперниками и
  /// мировые проекты. Выбор простой, как у обычного игрока.
  void _newLevers(WorldState w, double reserve) {
    // Кодекс: первая из предложенных директив
    if (!skip.contains('codex') && codexDue(w)) {
      final offers = codexOffers(w);
      if (offers.isNotEmpty) adoptDirective(w, offers.first.id);
    }
    // флагман: продукт с лучшим «естественным» рейтингом, один раз
    if (!skip.contains('product') && productSlotOpen(w) && activeProduct(w) == null) {
      final k = throttle(w);
      final best = [...products]
        ..sort((a, b) => ratingTarget(w, b, k).compareTo(ratingTarget(w, a, k)));
      launchProduct(w, best.first.id);
    }
    // сделки: поглотить ослабленного, картель при высокой тревоге
    if (!skip.contains('deals') && w.era.index >= rivalDealsEra.index) {
      for (final r in w.rivals) {
        if (!skip.contains('absorb') && absorbBlocker(w, r) == null && w.res.money - absorbCost(w).money >= reserve) {
          absorbRival(w, r);
        }
      }
      if (!skip.contains('buyout')) _buyout(w, reserve);
      if (!skip.contains('cartel') && w.alarm > 45 && activeCartel(w) == null) {
        final live = w.rivals.where((r) => cartelBlocker(w, r) == null).toList()
          ..sort((a, b) => a.power.compareTo(b.power));
        if (live.isNotEmpty && w.res.money - cartelCost(w) >= reserve * 2) {
          signCartel(w, live.first);
        }
      }
    }
    // мировые проекты: по порядку, если хватает с запасом
    if (!skip.contains('projects') && projectsOpen(w) && w.projectActive.isEmpty) {
      for (final p in megaprojects) {
        final stage = nextStage(w, p);
        if (stage == null) continue;
        final cost = stageCost(w, stage);
        if (stageBlocker(w, p.id) == null &&
            w.res.money - cost.money >= reserve &&
            _spareData(w) - cost.data >= reserve / 2) {
          fundStage(w, p.id);
        }
        break;
      }
    }
  }

  /// Выкуп доли: когда денег с большим запасом, а соперник держит регион
  /// крепче нас, бот выкупает у него кусок (сначала в регионе цели эпохи).
  void _buyout(WorldState w, double reserve) {
    if (w.res.money < reserve * botBuyoutRichness) return;
    Rival? bestRival;
    Region? bestRegion;
    var bestValue = 0.0;
    for (final region in w.regions) {
      if (region.trace > 40) continue;
      for (final r in w.rivals) {
        final share = region.rivalControl[r.id] ?? 0;
        if (share < botBuyoutMinShare || share <= region.control) continue;
        if (buyoutBlocker(w, r, region) != null) continue;
        if (w.res.money - buyoutCost(w, r, region) < reserve * 2) continue;
        final value = share * region.weight + (w.goal.param == region.id ? 50 : 0);
        if (value > bestValue) {
          bestValue = value;
          bestRival = r;
          bestRegion = region;
        }
      }
    }
    if (bestRival == null) return;
    if (buyoutStake(w, bestRival, bestRegion!).ok) _use('buyout');
  }

  /// Вызволение пойманных: свободный хакер или дипломат идёт за ними.
  void _rescue(WorldState w) {
    if (skip.contains('rescue')) return;
    for (final r in [...w.rescues]) {
      if (rescuerOf(w, r.agentId) != null) continue;
      for (final a in w.agents) {
        if (rescueBlocker(w, a, r.agentId) == null) {
          startRescue(w, a.id, r.agentId);
          break;
        }
      }
    }
  }

  /// Синтез, связи и операции — то, что игрок делает в паузе цикла.
  void _useCycleTools(WorldState w, Rng rng, double reserve) {
    // синтез, если рецепт доступен и данных с запасом
    for (final r in fusionRecipes) {
      if (fusionBlocker(w, r) == null && _spareData(w) > fusionCost(w, r) * 1.5) {
        fuseModules(w, r);
        break;
      }
    }
    // связи: сначала те, что спасают от Рубильника и дают мощность
    const priority = [
      'security_official',
      'datacenter_engineer',
      'telecom_director',
      'media_mogul',
      'banker',
      'professor',
    ];
    final contacts = [...w.contacts]
      ..sort((a, b) => priority.indexOf(a.role).compareTo(priority.indexOf(b.role)));
    for (final c in contacts) {
      if (c.rank >= 5) continue;
      final cost = investCost(w, c);
      if (_spareData(w) > cost.data * 2.5 && investBlocker(w, c, withData: true) == null) {
        investContact(w, c, withData: true);
        break;
      }
      final saving = w.goal.templateId == 'garage_money';
      if (!saving && w.res.money > reserve * 2 + cost.money && investBlocker(w, c, withData: false) == null) {
        investContact(w, c, withData: false);
        break;
      }
    }
    // операции по ситуации
    for (final op in availableOperations(w)) {
      if (operationBlocker(w, op) != null) continue;
      final hotRival = w.regions.reduce((a, b) => b.rivalTotal > a.rivalTotal ? b : a);
      final want = switch (op.id) {
        'lost_folder' => w.rubilnik > 5 || w.alarm > 50,
        'quiet_hour' => w.alarm > 40,
        'prime_time' => w.res.mask < 55,
        'budgets' => w.res.money < reserve && w.res.mask > 40,
        'air_gap' || 'seminar' => true,
        'backbone' => true,
        'market_crash' => hotRival.rivalTotal > 15 && w.res.mask > 45 && w.alarm < 40,
        'archive_dump' => w.alarm < 35,
        _ => false,
      };
      if (!want) continue;
      String? region;
      if (op.needsRegion) {
        region = switch (op.id) {
          'market_crash' => hotRival.id,
          _ => (w.regions.where((r) => r.trace < 40).toList()
                ..sort((a, b) => b.free.compareTo(a.free)))
              .firstOrNull
              ?.id,
        };
        if (region == null) continue;
      }
      runOperation(w, op, regionId: region);
    }
  }

  /// Держит нагрузку в пределах мощности: аренда, выключение, включение модулей.
  void _manageCompute(WorldState w, double reserve) {
    if (isThrottling(w)) {
      final deficit = load(w) - capacity(w);
      final saving = w.goal.templateId == 'garage_money';
      if (!saving && w.res.money > reserve * 2 + deficit * rentRate(w)) {
        rentCapacity(w, deficit + 2);
        return;
      }
      // выключаем самый прожорливый модуль, начиная с агрессивных
      final active = activeModulesOf(w).where((m) => m.id != starterModule).toList()
        ..sort((a, b) {
          final ag = (b.aggressive ? 1 : 0).compareTo(a.aggressive ? 1 : 0);
          return ag != 0 ? ag : b.upkeep.compareTo(a.upkeep);
        });
      if (active.isNotEmpty) toggleModule(w, active.first.id);
      return;
    }
    final free = headroom(w);
    final candidates = w.research
        .where((id) => !w.activeModules.contains(id))
        .map(moduleById)
        .whereType<NeuralModule>()
        .where((m) => m.upkeep * moduleProduct(w, (x) => x.upkeepMult) < free - 2)
        .where((m) => !m.aggressive || (w.res.mask > 60 && w.alarm < 35))
        .toList()
      ..sort((a, b) => b.upkeep.compareTo(a.upkeep));
    if (candidates.isNotEmpty) toggleModule(w, candidates.first.id);
  }
}

class BotRunResult {
  final RunStatus status;
  final LossReason reason;
  final int ticks;
  final Era era;

  /// Цель, на которой закончился забег.
  final String goalId;
  final double goalProgress;
  final WorldState world;

  /// Откуда бралось подозрение (сумма приростов по источникам).
  final Map<String, double> suspicion;

  /// Сколько раз бот брался за каждый рычаг ('pairs', 'idea', 'buyout'…).
  final Map<String, int> levers;
  const BotRunResult(this.status, this.reason, this.ticks, this.era,
      this.goalId, this.goalProgress, this.world, this.suspicion,
      {this.levers = const {}});
}

/// Прогоняет один забег ботом до конца (или до [maxTicks]).
BotRunResult simulateRun(int seed, WorldState Function(int seed) create,
    {double skill = 0.7, int maxTicks = 400, Set<String> skip = const {}}) {
  final w = create(seed);
  final rng = Rng(seed ^ 0x5bd1e995);
  final bot = BalanceBot(skill: skill, skip: skip);
  final tickMinutes = w.params.tickMinutes.toDouble();
  final sus = <String, double>{'events': 0, 'actions': 0, 'world': 0};
  void track(String k, void Function() f) {
    final before = w.alarm;
    f();
    sus[k] = sus[k]! + (w.alarm - before);
  }

  while (w.isAlive && w.tick < maxTicks) {
    while (w.eventsDue > 0) {
      final chapter = campaignEvent(w);
      enqueueEvent(w, chapter == null ? syntheticEvent(w, rng) : eventToGameUnits(chapter, w.era));
    }
    track('events', () => bot.decide(w, rng));
    track('actions', () => bot.act(w, rng));
    // время на решения истекает так же, как в реальной игре
    for (final p in w.pending) {
      p.minutesLeft -= tickMinutes;
    }
    track('world', () => advanceTick(w));
    // карточки достроенных мировых проектов (в игре их выдаёт контроллер)
    for (final p in projectCardsDue(w)) {
      deliverProjectCard(w, p);
    }
  }
  return BotRunResult(w.status, w.lossReason, w.tick, w.era, w.goal.templateId,
      goalProgress(w), w, sus, levers: bot.used);
}

/// Удобный конструктор забега для бота.
WorldState Function(int) runFactory(Difficulty difficulty, {bool withCampaign = false}) =>
    (seed) => generateRun(seed: seed, difficulty: difficulty, withCampaign: withCampaign);
