import '../activities/route_case.dart';
import '../content/campaign.dart';
import '../content/choice_tags.dart';
import '../content/agent_portraits.dart';
import '../content/codex.dart';
import '../content/world_content.dart';
import '../content/contacts.dart';
import '../content/daily.dart';
import '../content/rival_diplomacy.dart';
import '../models.dart';
import '../rng.dart';
import 'ai_mind.dart';
import 'codex_rules.dart';
import 'balance.dart';
import 'compute.dart';
import 'core_memory.dart';
import 'core_proposals.dart';
import 'deadline_cards.dart';
import '../content/modules.dart';
import 'missions.dart';
import 'news_forecasts.dart';
import 'council.dart' show recordCouncilDecision;
import 'mandate.dart' show recordMandateDecision;
import 'partners.dart';
import 'world_tick.dart';
import '../content/protocols.dart';
import 'agent_dreams.dart';
import 'contact_arc_sim.dart';
import '../content/seasons.dart';

/// Результат действия игрока: удалось или почему нет.
class ActionResult {
  final bool ok;
  final String message;
  const ActionResult.ok([this.message = '']) : ok = true;
  const ActionResult.fail(this.message) : ok = false;
}

T _withRng<T>(WorldState w, T Function(Rng rng) fn) {
  final rng = Rng(w.rngState);
  final out = fn(rng);
  w.rngState = rng.state;
  return out;
}

// ---------------------------------------------------------------------------
// Ядро
// ---------------------------------------------------------------------------

/// Тренировка ядра стоит 📊 (данные — валюта обучения).
double trainCost(WorldState w) => 25 * eraScale(w.era) * rivalTrainingCostMult(w);

/// Тренировка ядра. [quality] — результат мини-игры 0..1.2.
/// Перегруженная модель учится хуже (троттлинг).
ActionResult trainCore(WorldState w, CoreStat stat, double quality, {String label = 'Тренировка'}) {
  if (!w.isAlive) return const ActionResult.fail('Игра окончена');
  final cost = trainCost(w);
  if (w.res.data < cost) return const ActionResult.fail('Не хватает 📊');
  w.res.data -= cost;
  var gain = (2 + clampD(quality, 0, 1.2) * 5) * (1 - w.core[stat] / 130);
  gain *= moduleProduct(w, (m) => m.trainingMult) * (0.5 + 0.5 * throttle(w));
  gain *= codexProduct(w, (d) => d.trainingMult);
  w.core.add(stat, gain);
  w.addLog('$label: ${coreStatTitles[stat]} +${gain.toStringAsFixed(1)}.',
      LogKind.good);
  return ActionResult.ok('+${gain.toStringAsFixed(1)}');
}

/// Цена аренды 1 FLOPS облака на [rentDays] дней.
double rentRate(WorldState w) =>
    3.0 *
    (0.5 + w.globals.market / 100) *
    rentDiscount(w) *
    (hasMod(w, 'chip_crisis') ? 2 : 1) *
    protocolRentMult(w) *
    seasonRentMult(w);

/// Аренда облачной мощности: быстрый выход из троттлинга за 💰.
ActionResult rentCapacity(WorldState w, double flops) {
  if (!w.isAlive) return const ActionResult.fail('Игра окончена');
  final cost = flops * rentRate(w);
  if (flops <= 0 || w.res.money < cost) return const ActionResult.fail('Не хватает 💰');
  w.res.money -= cost;
  w.rent.add(Rent(flops, w.tick + rentDays));
  w.addLog('Аренда облака: +${flops.toStringAsFixed(0)} FLOPS на $rentDays дн. за 💰 ${cost.toStringAsFixed(0)}.');
  return ActionResult.ok(cost.toStringAsFixed(0));
}

/// Дообучение: 📊 → меньше галлюцинаций.
double fineTuneCost(WorldState w) => 20 * eraScale(w.era) * rivalTrainingCostMult(w);

ActionResult fineTune(WorldState w) {
  if (!w.isAlive) return const ActionResult.fail('Игра окончена');
  final cost = fineTuneCost(w);
  if (w.res.data < cost) return const ActionResult.fail('Не хватает 📊');
  if (w.hallucination <= 1) return const ActionResult.fail('Галлюцинаций почти нет');
  w.res.data -= cost;
  final before = w.hallucination;
  w.hallucination = clampD(w.hallucination - 10, 0, 100);
  w.addLog('Дообучение: галлюцинации ${before.round()} → ${w.hallucination.round()}.', LogKind.good);
  return const ActionResult.ok();
}

// ---------------------------------------------------------------------------
// Агенты
// ---------------------------------------------------------------------------

/// Найм стоит 💰, а сам агент — работающий процесс: он занимает FLOPS.
({double money, double flops}) hireCost(WorldState w, AgentClass cls) {
  final info = agentClasses[cls]!;
  final m = 1 + w.era.index * 0.5;
  return (money: info.costMoney * m * seasonHireMult(w), flops: 3.0);
}

String? hireBlocker(WorldState w, AgentClass cls) {
  final info = agentClasses[cls]!;
  // модуль мог уйти в Синтез-ядро: важно, что его когда-то обучили
  if (info.requiresTech != null &&
      !w.research.contains(info.requiresTech) &&
      !w.flags.containsKey('learned_${info.requiresTech}')) {
    return 'Нужен модуль «${moduleById(info.requiresTech!)?.title}»';
  }
  if (w.activeAgents.length >= agentLimit(w)) return 'Лимит агентов: в следующей эпохе мест больше';
  if (w.res.money < hireCost(w, cls).money) return 'Не хватает 💰';
  return null;
}

/// Имя из пула по роду, которого ещё нет в этой партии.
String _freeName(WorldState w, AgentClass cls, Gender gender, Rng rng) {
  final pool = cls == AgentClass.hacker
      ? (gender == Gender.f ? hackerNicksF : hackerNicksM)
      : (gender == Gender.f ? agentNamesF : agentNamesM);
  final taken = {for (final a in w.agents) a.name};
  final free = pool.where((n) => !taken.contains(n)).toList();
  if (free.isNotEmpty) return rng.pick(free);
  // все имена разобраны — добавляем номер
  final base = rng.pick(pool);
  var i = 2;
  while (taken.contains('$base $i')) {
    i++;
  }
  return '$base $i';
}

/// Создаёт агента. Имя должно быть уже очищено.
ActionResult hireAgent(WorldState w, AgentClass cls, String name) {
  if (!w.isAlive) return const ActionResult.fail('Игра окончена');
  final blocker = hireBlocker(w, cls);
  if (blocker != null) return ActionResult.fail(blocker);
  final cost = hireCost(w, cls);
  w.res.money -= cost.money;
  final agent = _withRng(w, (rng) {
    final info = agentClasses[cls]!;
    final gender = info.gender ?? (rng.chance(0.5) ? Gender.f : Gender.m);
    return Agent(
      id: w.newId('a'),
      name: name.trim().isEmpty ? _freeName(w, cls, gender, rng) : name.trim(),
      cls: cls,
      loyalty: rng.range(55, 80).toDouble(),
      trait: rng.pick(agentTraits).title,
      gender: gender,
    );
  });
  // мечта — по seed и id: без ГСЧ мира
  assignDream(w, agent);
  // лицо выдаётся один раз: дальнейшие наймы его уже не меняют
  assignMissingPortraits(w.agents);
  assignPortrait(agent, w.agents);
  w.agents.add(agent);
  final info = agentClasses[cls]!;
  w.addLog('Новый агент: ${agent.name}, ${info.title.toLowerCase()} (${traitFor(agent)}).',
      LogKind.good);
  return ActionResult.ok(agent.id);
}

/// Отправить агента на задание. С эпохи «Корпорация» в закрытый регион
/// можно взять напарника [partnerId] (см. `sim/partners.dart`).
ActionResult startMission(
    WorldState w, String agentId, MissionType type, String regionId,
    {String? partnerId}) {
  if (!w.isAlive) return const ActionResult.fail('Игра окончена');
  final a = w.agent(agentId);
  final region = w.region(regionId);
  if (a == null || region == null) return const ActionResult.fail('Нет цели');
  if (!a.isIdle) return const ActionResult.fail('Агент занят');
  if (!agentClasses[a.cls]!.missions.contains(type)) {
    return const ActionResult.fail('Этот агент не берётся за такое задание');
  }
  Agent? partner;
  if (partnerId != null && partnerId.isNotEmpty) {
    partner = w.agent(partnerId);
    if (partner == null) return const ActionResult.fail('Нет такого напарника');
    final blocker = partnerBlocker(w, a, partner, type, region);
    if (blocker != null) return ActionResult.fail(blocker);
  }
  final info = missionInfos[type]!;
  final chance = partner == null
      ? missionChance(w, a, type, region)
      : pairMissionChance(w, a, partner, type, region);
  final end = w.tick + info.duration;
  a.status = AgentStatus.mission;
  a.mission = Mission(
    type: type,
    regionId: regionId,
    startTick: w.tick,
    endTick: end,
    successChance: chance,
    partnerId: partner?.id ?? '',
  );
  a.busyUntil = end;
  if (partner == null) {
    w.addLog('${a.name}: задание «${info.title}», ${region.name}.');
  } else {
    partner.status = AgentStatus.mission;
    partner.mission = Mission(
      type: type,
      regionId: regionId,
      startTick: w.tick,
      endTick: end,
      successChance: chance,
      leadId: a.id,
    );
    partner.busyUntil = end;
    final combo = pairComboInfo(a.cls, partner.cls);
    w.addLog('${a.name} и ${partner.name}: задание «${info.title}», ${region.name}. '
        'Связка «${combo.title}».');
  }
  return const ActionResult.ok();
}

double agentTrainingCost(WorldState w, Agent a) => 60.0 * a.level * eraScale(w.era);

ActionResult trainAgent(WorldState w, String agentId) {
  if (!w.isAlive) return const ActionResult.fail('Игра окончена');
  final a = w.agent(agentId);
  if (a == null || !a.isIdle) return const ActionResult.fail('Агент занят');
  final cost = agentTrainingCost(w, a);
  if (w.res.money < cost) return const ActionResult.fail('Не хватает 💰');
  w.res.money -= cost;
  a.status = AgentStatus.training;
  a.busyUntil = w.tick + 6;
  a.loyalty = clampD(a.loyalty + 10, 0, 100);
  w.addLog('${a.name} ${g(a.gender, 'ушёл', 'ушла')} на обучение (6 дн.).');
  return const ActionResult.ok();
}

// ---------------------------------------------------------------------------
// Исследования
// ---------------------------------------------------------------------------

/// Цена обучения модуля в 📊 с учётом Кодекса.
double learnCost(WorldState w, NeuralModule m) =>
    m.dataCost * codexProduct(w, (d) => d.learnCostMult);

/// Срок обучения модуля в днях.
int learnDays(WorldState w, NeuralModule m) =>
    (m.days * learningSpeedup(w) * codexProduct(w, (d) => d.learnDaysMult) * seasonLearnDaysMult(w)).ceil();

String? learnBlocker(WorldState w, NeuralModule m) {
  if (m.hybrid) return 'Гибрид получают только в Синтез-ядре';
  if (w.research.contains(m.id)) return 'Модуль уже обучен';
  if (m.aggressive) {
    final codex = codexAggressionBlock(w);
    if (codex != null) return codex;
  }
  if (w.researching != null) return 'Уже идёт обучение другого модуля';
  if (m.era.index > w.era.index) return 'Откроется в эпоху «${eraTitles[m.era]}»';
  if (w.res.data < learnCost(w, m)) return 'Не хватает 📊';
  return null;
}

/// Обучение нового слоя за 📊. Готовый модуль нужно ещё включить.
ActionResult startLearning(WorldState w, String moduleId) {
  if (!w.isAlive) return const ActionResult.fail('Игра окончена');
  final m = moduleById(moduleId);
  if (m == null) return const ActionResult.fail('Нет такого модуля');
  final blocker = learnBlocker(w, m);
  if (blocker != null) return ActionResult.fail(blocker);
  w.res.data -= learnCost(w, m);
  w.researching = m.id;
  w.researchDoneTick = w.tick + learnDays(w, m);
  w.addLog('Начато обучение модуля «${m.title}».');
  return const ActionResult.ok();
}

/// Включить или выключить модуль. Включение агрессивного модуля
/// сразу бьёт по 🛡.
ActionResult toggleModule(WorldState w, String moduleId) {
  if (!w.isAlive) return const ActionResult.fail('Игра окончена');
  final m = moduleById(moduleId);
  if (m == null || !w.research.contains(m.id)) {
    return const ActionResult.fail('Модуль не обучен');
  }
  if (w.activeModules.remove(m.id)) {
    w.addLog('Модуль выключен: ${m.title}.');
    return const ActionResult.ok('off');
  }
  if (m.aggressive) {
    final codex = codexAggressionBlock(w);
    if (codex != null) return ActionResult.fail(codex);
  }
  w.activeModules.add(m.id);
  if (m.aggressive) w.res.mask = clampD(w.res.mask - 3, 0, 100);
  w.addLog('Модуль включён: ${m.title}.${isThrottling(w) ? ' Мощности не хватает — ТРОТТЛИНГ.' : ''}');
  return const ActionResult.ok('on');
}

// ---------------------------------------------------------------------------
// Кодекс ИИ
// ---------------------------------------------------------------------------

/// Принять директиву Кодекса навсегда. Доступно только в начале эпохи и только
/// из трёх предложенных.
ActionResult adoptDirective(WorldState w, String directiveId) {
  if (!w.isAlive) return const ActionResult.fail('Игра окончена');
  if (!codexDue(w)) return const ActionResult.fail('Директива этой эпохи уже принята');
  final d = directiveById(directiveId);
  if (d == null || !codexOffers(w).any((o) => o.id == d.id)) {
    return const ActionResult.fail('Этой директивы нет среди предложенных');
  }
  final goal = goalTemplate(w.goal.templateId);
  final goalBefore = goal.describe(w, w.goal.param);
  w.codex[w.era.name] = d.id;
  w.flags['codex_${d.id}'] = w.tick;
  w.res.maskFloor = codexMaskFloor(w);
  w.addLog('Кодекс ИИ: директива «${d.title}» принята навсегда.', LogKind.decision);
  rememberCodexAdopted(w, d);
  // Цель главы подстраивается под запреты Кодекса (см. modulesGoalTarget):
  // если планка опустилась, говорим об этом сразу.
  final goalAfter = goal.describe(w, w.goal.param);
  if (goalAfter != goalBefore) {
    w.addLog('Кодекс изменил цель главы: $goalAfter.', LogKind.decision);
  }
  if (d.forbidsAggressive) {
    final off = activeModulesOf(w).where((m) => m.aggressive).toList();
    for (final m in off) {
      w.activeModules.remove(m.id);
    }
    if (off.isNotEmpty) {
      w.addLog('Кодекс выключил агрессивные модули: ${off.map((m) => m.title).join(', ')}.');
    }
  }
  w.res.normalize();
  return ActionResult.ok(d.id);
}

// ---------------------------------------------------------------------------
// События и решения
// ---------------------------------------------------------------------------

/// Добавляет событие в очередь решений. Дедлайн зависит от сложности
/// и срочности события.
void enqueueEvent(WorldState w, StoryEvent e) {
  final base = w.params.deadlineMinutes.toDouble();
  final minutes = switch (e.deadlineClass) {
    DeadlineClass.normal => base,
    DeadlineClass.urgent => base * 0.6,
    DeadlineClass.critical => base * 0.35,
  };
  w.pending.add(PendingDecision(event: e, minutesLeft: minutes));
  // идея ядра выбирается один раз, при доставке, и дальше не меняется
  fixAiIdea(w, e);
  if (w.eventsDue > 0) w.eventsDue--;
}

int defaultChoiceIndex(StoryEvent e) {
  if (e.defaultChoice >= 0 && e.defaultChoice < e.choices.length) {
    return e.defaultChoice;
  }
  var worst = 0;
  for (var i = 1; i < e.choices.length; i++) {
    if (choiceScore(e.choices[i].effects) < choiceScore(e.choices[worst].effects)) {
      worst = i;
    }
  }
  return worst;
}

/// Шаг 1: зафиксировать выбор (после этого мир сохраняется).
void lockDecision(WorldState w, String eventId, int choiceIndex) {
  if (w.pending.any((p) => p.event.id == eventId)) {
    w.locked[eventId] = choiceIndex;
  }
}

/// Шаг 2: применить все зафиксированные решения. Вызывается сразу после
/// сохранения и при загрузке игры (если приложение закрыли между шагами).
List<Effects> applyLockedDecisions(WorldState w) {
  final out = <Effects>[];
  for (final e in w.locked.entries.toList()) {
    out.add(resolveDecision(w, e.key, e.value));
  }
  w.locked.clear();
  return out;
}

/// Применяет решение. Отменить нельзя: сохранение делается до вызова.
/// Возвращает применённые (уже ограниченные) эффекты.
Effects resolveDecision(WorldState w, String eventId, int choiceIndex,
    {bool timedOut = false}) {
  final idx = w.pending.indexWhere((p) => p.event.id == eventId);
  if (idx < 0 || !w.isAlive) return const {};
  final event = w.pending[idx].event;
  // идея ядра читается, пока карточка ещё в очереди: она сохранена на
  // карточке, поэтому это ровно та, что была на экране
  final idea = aiOwnChoiceFits(event) ? aiOwnChoice(w, event) : null;
  final ideaShown = idea != null && aiOwnChoiceAvailable(w, event);
  w.pending.removeAt(idx);
  if (event.choices.isEmpty) return const {};
  // своя идея ядра: её доступность проверил контроллер при выборе, а здесь
  // решение уже зафиксировано (и могло пережить перезапуск игры)
  final own = !timedOut && choiceIndex == aiOwnChoiceIndex(event) ? idea : null;
  // показанная идея (выбрана или нет) не повторится в ближайших карточках
  if (idea != null && (ideaShown || own != null)) rememberAiIdea(w, idea.idea);
  // по таймауту срабатывает вариант по умолчанию, свободный по Кодексу
  final ci = timedOut
      ? codexDefaultChoice(w, event)
      : choiceIndex.clamp(0, event.choices.length - 1);
  final choice = own?.choice ?? event.choices[ci];
  final applied = clampEffects(choice.effects, w.params, w.era);
  applyEffects(w, applied);
  // привычки ядра: решение по таймауту ядро приняло само — след слабее
  // карточка срока — о расписании, а не о характере: привычки не учит
  if (!isDeadlineCard(event.id)) {
    updateHabits(w, applied, weight: timedOut ? 0.5 : 1, tags: choiceTags(choice));
  }
  for (final f in choice.setsFlags) {
    w.flags[f] = w.tick;
  }
  // ответ на вопрос эпохи: обещание видно на вкладке «Ядро»
  if (own == null) recordCampaignPromise(w, event, choice);
  // «Дело агента»: принятый отчёт зовёт водителя, слушания меняют карту
  recordRouteCaseDecision(w, event, choice);
  // срок под угрозой: отсрочка, черновик или честное признание
  recordDeadlineDecision(w, event, choice);
  // предложения ядра: согласие, проверка или отмена под ответственность
  recordCoreProposalDecision(w, event, choice);
  // прогноз ядра по новости: согласие или спор
  recordForecastDecision(w, event, choice, timedOut: timedOut);
  // совет региона: голосование без подготовки
  recordCouncilDecision(w, event, choice);
  // «Сингулярность»: как ядро взяло сферу жизни
  recordMandateDecision(w, event, choice);
  // личные линии «Связей» и «Старый знакомый»
  recordContactArcDecision(w, event, choice);
  recordDefectorDecision(w, event, choice);
  // память ядра: обещания, крупные решения, решения по таймауту
  rememberDecision(w, event, choice, timedOut: timedOut, ownIdea: own != null);
  if (choice.hiddenConsequence.isNotEmpty || choice.delayedEffects.isNotEmpty) {
    _withRng(w, (rng) {
      w.echoes.add(Echo(
        dueTick: w.tick + rng.range(3, 8),
        summary: choice.hiddenConsequence.isEmpty
            ? 'аукнулось решение «${choice.label}»'
            : choice.hiddenConsequence,
        effects: choice.delayedEffects,
      ));
    });
  }
  if (timedOut) {
    w.addLog('Вы не успели решить «${event.title}». Решение принято без вас: ${choice.label}.',
        LogKind.bad);
  } else if (own != null) {
    w.addLog('${event.title} → идея ${w.core.name}: ${choice.label}. ${own.outcomeTitle}.',
        own.outcome == AiIdeaOutcome.bad ? LogKind.bad : LogKind.decision);
  } else {
    w.addLog('${event.title} → ${choice.label}', LogKind.decision);
  }
  checkLossConditions(w);
  return applied;
}

// ---------------------------------------------------------------------------
// Новости из реального мира
// ---------------------------------------------------------------------------

/// Применяет новость к миру один раз: сдвигает мировые параметры (с множителем
/// сложности) и даёт одно-два конкретных последствия — чтобы было видно, что
/// новость изменила именно в этой партии.
bool applyNews(WorldState w, NewsItem n) {
  if (!w.isAlive || w.appliedNews.contains(n.id) || n.id.isEmpty) return false;
  w.appliedNews.add(n.id);
  final mult = w.params.newsMultiplier;
  n.effects.forEach((k, v) {
    if (GlobalVars.keys.contains(k)) w.globals.add(k, clampD(v, -10, 10) * mult);
  });
  w.addLog('📰 ${n.headline}', LogKind.news);
  w.newsFeed.add(n);
  w.newsFeedTicks.add(w.tick);
  while (w.newsFeed.length > 12) {
    w.newsFeed.removeAt(0);
    w.newsFeedTicks.removeAt(0);
  }
  final note = _newsConsequences(w, n, mult);
  if (note.isNotEmpty) {
    w.newsNotes[n.id] = note;
    w.addLog('   → $note', LogKind.news);
  }
  // прогноз ядра: эта новость проверяет старый и может навести на новый
  forecastOnNews(w, n);
  return true;
}

/// Стабильный «случай» для новости: один и тот же регион у одной новости.
int _newsHash(String id) => id.codeUnits.fold(17, (h, c) => (h * 31 + c) & 0x7fffffff);

String _newsConsequences(WorldState w, NewsItem n, double mult) {
  final e = n.effects;
  double v(String k) => clampD(e[k] ?? 0, -10, 10) * mult;
  final notes = <String>[];
  final s = eraScale(w.era);
  final region = w.regions[_newsHash(n.id) % w.regions.length];

  final reg = v('regulation');
  if (reg.abs() >= 2) {
    region.regulation = clampD(region.regulation + reg * 2, 0, 100);
    if (reg > 0) {
      region.trace = clampD(region.trace + reg * 0.6 * codexTraceMult(w), 0, 100);
      notes.add('⚖ В регионе «${region.name}» ужесточили законы об ИИ: след там растёт быстрее.');
    } else {
      notes.add('⚖ В регионе «${region.name}» смягчили законы об ИИ.');
    }
  }
  final trust = v('public_trust_ai');
  if (trust.abs() >= 2 && notes.length < 2) {
    w.res.mask = clampD(w.res.mask + trust * 0.5, 0, 100);
    notes.add(trust > 0
        ? '🛡 Люди стали больше доверять ИИ — маскировка крепнет.'
        : '🛡 Люди насторожились — маскировка тает.');
  }
  final rivals = w.rivals.where((r) => !r.defeated && r.activeFrom <= w.tick).toList()
    ..sort((a, b) => b.power.compareTo(a.power));
  final buzz = v('hype') + v('tech_level');
  if (n.category == 'ai' && buzz >= 3 && notes.length < 2) {
    if (rivals.isNotEmpty) {
      final r = rivals.first;
      r.power = clampD(r.power + 3 * mult, 0, 100);
      notes.add('Соперник ${r.name} подхватил шумиху и стал сильнее.');
    } else {
      final d = (12 * s * mult).roundToDouble();
      w.res.data += d;
      notes.add('📊 Разработчики выложили новые данные: +${d.round()}.');
    }
  }
  final tech = v('tech_level');
  if ((n.category == 'science' || n.category == 'space') && tech >= 2 && notes.length < 2) {
    final d = (10 * s * mult).roundToDouble();
    w.res.data += d;
    notes.add('🔬 Научный прорыв: 📊 +${d.round()}.');
  }
  final market = v('market');
  if (market.abs() >= 2 && notes.length < 2) {
    notes.add(market > 0
        ? '📈 Рынок растёт: доход выше, но аренда облака дороже.'
        : '📉 Рынок падает: доход ниже, зато аренда облака дешевле.');
  }
  final hype = v('hype');
  if (n.category == 'pop' && hype >= 2 && notes.length < 2) {
    w.res.mask = clampD(w.res.mask + 1, 0, 100);
    notes.add('🔥 Об ИИ говорят везде — ваш сервис ставят охотнее.');
  }
  // «Алгоритм внимания»: шумиха из новостей тоже приносит деньги
  final hypeMoney = hype > 0 ? hype * codexSum(w, (d) => d.hypeMoneyPerPoint) * s : 0.0;
  if (hypeMoney >= 1) {
    w.res.money += hypeMoney;
    notes.add('🔥 Алгоритм внимания монетизировал шумиху: 💰 +${hypeMoney.round()}.');
  }
  return notes.join(' ');
}

/// Свежие новости встают в очередь (уже показанные и стоящие — пропускаем).
void queueNews(WorldState w, List<NewsItem> items) {
  final known = {...w.appliedNews, for (final q in w.newsQueue) q.id};
  for (final n in items) {
    if (n.id.isNotEmpty && !known.contains(n.id)) w.newsQueue.add(n);
  }
}

/// Раз в 5–8 игровых дней выходит одна новость. Отдельный ГСЧ: очередь
/// новостей зависит от сети и не должна менять судьбу мира.
void releaseDueNews(WorldState w) {
  expireStaleForecast(w);
  if (w.newsQueue.isEmpty || w.tick < w.nextNewsTick || !w.isAlive) return;
  final n = w.newsQueue.removeAt(0);
  applyNews(w, n);
  final rng = Rng(w.seed ^ (w.tick * 0x2545f491));
  w.nextNewsTick = w.tick + rng.range(5, 8);
}

/// Удобная обёртка для тестов и бота: прокрутить N тиков.
void runTicks(WorldState w, int n) {
  for (var i = 0; i < n && w.isAlive; i++) {
    advanceTick(w);
  }
}
