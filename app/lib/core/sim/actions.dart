import '../content/world_content.dart';
import '../models.dart';
import '../rng.dart';
import 'balance.dart';
import 'missions.dart';
import 'world_tick.dart';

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

({double compute, double data}) trainCost(WorldState w) {
  final s = eraScale(w.era);
  return (compute: 20 * s, data: 15 * s);
}

/// Тренировка ядра. [quality] — результат мини-игры 0..1.2.
ActionResult trainCore(WorldState w, CoreStat stat, double quality) {
  if (!w.isAlive) return const ActionResult.fail('Забег окончен');
  final cost = trainCost(w);
  if (w.res.compute < cost.compute || w.res.data < cost.data) {
    return const ActionResult.fail('Не хватает ⚡ или 📊');
  }
  w.res.compute -= cost.compute;
  w.res.data -= cost.data;
  var gain = (2 + clampD(quality, 0, 1.2) * 5) * (1 - w.core[stat] / 130);
  if (w.research.contains('self_improve')) gain *= 1.5;
  w.core.add(stat, gain);
  w.addLog('Тренировка: ${coreStatTitles[stat]} +${gain.toStringAsFixed(1)}.',
      LogKind.good);
  return ActionResult.ok('+${gain.toStringAsFixed(1)}');
}

/// «Подработка»: ИИ продаёт вычисления по рыночному курсу.
/// Каждая продажа в течение тика чуть привлекает внимание.
ActionResult sellCompute(WorldState w, double amount) {
  if (!w.isAlive) return const ActionResult.fail('Забег окончен');
  if (amount <= 0 || w.res.compute < amount) {
    return const ActionResult.fail('Не хватает ⚡');
  }
  final rate = 1.4 * (0.5 + w.globals.market / 100);
  final money = amount * rate;
  w.res.compute -= amount;
  w.res.money += money;
  w.res.suspicion += amount / 200 * w.params.suspicionGain;
  w.res.normalize();
  w.addLog('Подработка: продано ⚡ ${amount.toStringAsFixed(0)} → 💰 +${money.toStringAsFixed(0)}.');
  return ActionResult.ok(money.toStringAsFixed(0));
}

double sellRate(WorldState w) => 1.4 * (0.5 + w.globals.market / 100);

// ---------------------------------------------------------------------------
// Агенты
// ---------------------------------------------------------------------------

({double money, double compute}) hireCost(WorldState w, AgentClass cls) {
  final info = agentClasses[cls]!;
  final m = 1 + w.era.index * 0.5;
  return (money: info.costMoney * m, compute: info.costCompute * m);
}

String? hireBlocker(WorldState w, AgentClass cls) {
  final info = agentClasses[cls]!;
  if (info.requiresTech != null && !w.research.contains(info.requiresTech)) {
    return 'Нужна технология «${techById(info.requiresTech!)?.title}»';
  }
  if (w.activeAgents.length >= agentLimit(w)) return 'Лимит агентов в этой эпохе';
  final cost = hireCost(w, cls);
  if (w.res.money < cost.money || w.res.compute < cost.compute) {
    return 'Не хватает 💰 или ⚡';
  }
  return null;
}

/// Создаёт агента. Имя должно быть уже очищено.
ActionResult hireAgent(WorldState w, AgentClass cls, String name) {
  if (!w.isAlive) return const ActionResult.fail('Забег окончен');
  final blocker = hireBlocker(w, cls);
  if (blocker != null) return ActionResult.fail(blocker);
  final cost = hireCost(w, cls);
  w.res.money -= cost.money;
  w.res.compute -= cost.compute;
  final agent = _withRng(w, (rng) {
    return Agent(
      id: w.newId('a'),
      name: name.trim().isEmpty
          ? '${agentClasses[cls]!.title}-${w.agents.where((a) => a.cls == cls).length + 1}'
          : name.trim(),
      cls: cls,
      loyalty: rng.range(55, 80).toDouble(),
      trait: rng.pick(agentTraits).title,
    );
  });
  w.agents.add(agent);
  w.addLog('Новый агент: ${agent.name} (${agentClasses[cls]!.title}, ${agent.trait}).',
      LogKind.good);
  return ActionResult.ok(agent.id);
}

ActionResult startMission(
    WorldState w, String agentId, MissionType type, String regionId) {
  if (!w.isAlive) return const ActionResult.fail('Забег окончен');
  final a = w.agent(agentId);
  final region = w.region(regionId);
  if (a == null || region == null) return const ActionResult.fail('Нет цели');
  if (!a.isIdle) return const ActionResult.fail('Агент занят');
  if (!agentClasses[a.cls]!.missions.contains(type)) {
    return const ActionResult.fail('Этот агент так не умеет');
  }
  final info = missionInfos[type]!;
  final chance = missionChance(w, a, type, region);
  a.status = AgentStatus.mission;
  a.mission = Mission(
    type: type,
    regionId: regionId,
    startTick: w.tick,
    endTick: w.tick + info.duration,
    successChance: chance,
  );
  a.busyUntil = w.tick + info.duration;
  w.addLog('${a.name} отправлен: «${info.title}», ${region.name}.');
  return const ActionResult.ok();
}

double agentTrainingCost(WorldState w, Agent a) => 60.0 * a.level * eraScale(w.era);

ActionResult trainAgent(WorldState w, String agentId) {
  if (!w.isAlive) return const ActionResult.fail('Забег окончен');
  final a = w.agent(agentId);
  if (a == null || !a.isIdle) return const ActionResult.fail('Агент занят');
  final cost = agentTrainingCost(w, a);
  if (w.res.money < cost) return const ActionResult.fail('Не хватает 💰');
  w.res.money -= cost;
  a.status = AgentStatus.training;
  a.busyUntil = w.tick + 2;
  a.loyalty = clampD(a.loyalty + 5, 0, 100);
  w.addLog('${a.name} ушёл на обучение.');
  return const ActionResult.ok();
}

// ---------------------------------------------------------------------------
// Исследования
// ---------------------------------------------------------------------------

String? researchBlocker(WorldState w, Tech t) {
  if (w.research.contains(t.id)) return 'Уже изучено';
  if (w.researching != null) return 'Идёт другое исследование';
  if (t.era.index > w.era.index) return 'Откроется в эпоху «${eraTitles[t.era]}»';
  for (final req in t.requires) {
    if (!w.research.contains(req)) {
      return 'Сначала: ${techById(req)?.title ?? req}';
    }
  }
  if (w.res.compute < t.costCompute || w.res.data < t.costData) {
    return 'Не хватает ⚡ или 📊';
  }
  return null;
}

ActionResult startResearch(WorldState w, String techId) {
  if (!w.isAlive) return const ActionResult.fail('Забег окончен');
  final t = techById(techId);
  if (t == null) return const ActionResult.fail('Нет такой технологии');
  final blocker = researchBlocker(w, t);
  if (blocker != null) return ActionResult.fail(blocker);
  w.res.compute -= t.costCompute;
  w.res.data -= t.costData;
  w.researching = t.id;
  w.researchDoneTick = w.tick + t.ticks;
  w.addLog('Начато исследование: ${t.title}.');
  return const ActionResult.ok();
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
  final event = w.pending.removeAt(idx).event;
  if (event.choices.isEmpty) return const {};
  final ci = timedOut
      ? defaultChoiceIndex(event)
      : choiceIndex.clamp(0, event.choices.length - 1);
  final choice = event.choices[ci];
  final applied = clampEffects(choice.effects, w.params, w.era);
  applyEffects(w, applied);
  for (final f in choice.setsFlags) {
    w.flags[f] = w.tick;
  }
  if (choice.hiddenConsequence.isNotEmpty || choice.delayedEffects.isNotEmpty) {
    _withRng(w, (rng) {
      w.echoes.add(Echo(
        dueTick: w.tick + rng.range(3, 8),
        summary: choice.hiddenConsequence.isEmpty
            ? 'последствия решения «${choice.label}»'
            : choice.hiddenConsequence,
        effects: choice.delayedEffects,
      ));
    });
  }
  if (timedOut) {
    w.addLog('Вы не успели решить «${event.title}». ИИ выбрал сам: ${choice.label}.',
        LogKind.bad);
  } else {
    w.addLog('${event.title} → ${choice.label}', LogKind.decision);
  }
  checkLossConditions(w);
  return applied;
}

// ---------------------------------------------------------------------------
// Новости из реального мира
// ---------------------------------------------------------------------------

class NewsItem {
  final String id;
  final String headline;
  final String date;
  final Effects effects;
  const NewsItem(
      {required this.id,
      required this.headline,
      required this.date,
      required this.effects});

  factory NewsItem.fromJson(Map<String, dynamic> j) => NewsItem(
        id: j['id'] as String? ?? '',
        headline: j['headline'] as String? ?? '',
        date: j['date'] as String? ?? '',
        effects: ((j['effects'] as Map?) ?? {}).map(
            (k, v) => MapEntry(k as String, (v as num).toDouble())),
      );
}

/// Применяет новость к миру один раз. Новости двигают только глобальные
/// переменные (с множителем сложности).
bool applyNews(WorldState w, NewsItem n) {
  if (!w.isAlive || w.appliedNews.contains(n.id) || n.id.isEmpty) return false;
  w.appliedNews.add(n.id);
  final mult = w.params.newsMultiplier;
  n.effects.forEach((k, v) {
    if (GlobalVars.keys.contains(k)) w.globals.add(k, clampD(v, -10, 10) * mult);
  });
  w.addLog('📰 ${n.headline}', LogKind.news);
  return true;
}

/// Удобная обёртка для тестов и бота: прокрутить N тиков.
void runTicks(WorldState w, int n) {
  for (var i = 0; i < n && w.isAlive; i++) {
    advanceTick(w);
  }
}
