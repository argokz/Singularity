import '../content/campaign.dart' show recordCampaignDelivery;
import '../content/countries.dart';
import '../content/megaprojects.dart';
import '../l10n.dart';
import '../models.dart';
import 'actions.dart' show ActionResult;
import 'ai_mind.dart' show fixAiIdea;
import 'balance.dart';
import 'story_plan.dart' show rememberStory;

/// «Мировые проекты» — рычаг эпохи «Сингулярность» вместо контрактов.
///
/// Правила:
/// * открыты только в «Сингулярности»; контракты в эту эпоху не предлагаются;
/// * этап запускается за 📊 и 💰 (× масштаб эпохи) и строится, занимая
///   [MegaStage.flops] ⚡ мощности; каждый день добавляет к прогрессу
///   троттлинг k (1 — полный день, при перегрузке — меньше);
/// * одновременно строится только один этап одного проекта; достроенный
///   этап освобождает стройку, следующий нужно оплатить снова;
/// * последний этап завершает проект: разовые эффекты, постоянные эффекты
///   до конца забега, строка журнала и карточка (от рассказчика или запасная).
///
/// Случайности нет: основной ГСЧ мира от проектов не меняется.

/// С какой эпохи открыты проекты.
const projectsEra = Era.singularity;

bool projectsOpen(WorldState w) => w.era == projectsEra;

/// Флаг «карточка о завершении ещё не показана» (ставит симуляция, снимает
/// [deliverProjectCard]).
String projectCardFlag(String id) => 'megaproject_card_$id';

/// Флаг завершения (виден рассказчику в списке флагов).
String projectDoneFlag(String id) => 'megaproject_done_$id';

/// Следующий этап проекта (null — проект достроен).
MegaStage? nextStage(WorldState w, Megaproject p) {
  final i = projectStagesDone(w, p.id);
  return i < p.stages.length ? p.stages[i] : null;
}

/// Цена этапа в игровых единицах.
({double data, double money}) stageCost(WorldState w, MegaStage s) {
  final k = eraScale(w.era) * w.params.leverCostMult;
  return (data: s.data * k, money: s.money * k);
}

/// Почему нельзя запустить следующий этап проекта [id] (null — можно).
String? stageBlocker(WorldState w, String id) {
  if (!w.isAlive) return tr('Игра окончена', 'Game over');
  if (!projectsOpen(w)) return tr('Мировые проекты откроются в эпоху «Сингулярность»', 'World projects open in the Singularity era');
  final p = megaprojectById(id);
  if (p == null) return tr('Такого проекта нет', 'No such project');
  final stage = nextStage(w, p);
  if (stage == null) return tr('Проект уже завершён', 'Project already complete');
  final building = megaprojectById(w.projectActive);
  if (building != null) {
    return building.id == id
        ? tr('Этап уже строится', 'A stage is already under construction')
        : tr('Сейчас строится «${building.title}»: одновременно — только один этап', '"${building.title}" is under construction: only one stage at a time');
  }
  final cost = stageCost(w, stage);
  if (w.res.data < cost.data) return tr('Не хватает 📊 на этап', 'Not enough 📊 for the stage');
  if (w.res.money < cost.money) return tr('Не хватает 💰 на этап', 'Not enough 💰 for the stage');
  return null;
}

/// Оплатить и запустить следующий этап проекта.
ActionResult fundStage(WorldState w, String id) {
  final blocker = stageBlocker(w, id);
  if (blocker != null) return ActionResult.fail(blocker);
  final p = megaprojectById(id)!;
  final stage = nextStage(w, p)!;
  final cost = stageCost(w, stage);
  w.res.data -= cost.data;
  w.res.money -= cost.money;
  w.projectActive = p.id;
  w.projectProgress = 0;
  final n = projectStagesDone(w, p.id) + 1;
  w.addLog(
      tr('${p.emoji} «${p.title}»: этап $n из ${p.stages.length} «${stage.title}» начат (📊 −${cost.data.round()}, 💰 −${cost.money.round()}, занято ⚡ ${stage.flops.round()} на ${stage.days} дн.).', '${p.emoji} "${p.title}": stage $n of ${p.stages.length} "${stage.title}" started (📊 −${cost.data.round()}, 💰 −${cost.money.round()}, ⚡ ${stage.flops.round()} busy for ${stage.days} d.).'),
      LogKind.good);
  return ActionResult.ok(p.id);
}

/// Доля этапа, который строится сейчас (0..1).
double stageProgress(WorldState w) {
  final s = activeStage(w);
  if (s == null) return 0;
  return clampD(w.projectProgress / s.days, 0, 1);
}

/// Сколько дней осталось стройке при текущем темпе [k].
int stageDaysLeft(WorldState w, [double k = 1]) {
  final s = activeStage(w);
  if (s == null) return 0;
  final left = s.days - w.projectProgress;
  return left <= 0 ? 0 : (left / (k <= 0 ? 0.2 : k)).ceil();
}

/// Один день проектов: постоянные эффекты достроенных и ход стройки.
/// [k] — троттлинг этого дня.
void megaprojectDay(WorldState w, double k) {
  if (!w.isAlive) return;
  _passive(w);
  final p = megaprojectById(w.projectActive);
  final stage = activeStage(w);
  if (p == null || stage == null) {
    w.projectActive = '';
    w.projectProgress = 0;
    return;
  }
  w.projectProgress += clampD(k, 0, 1);
  if (w.projectProgress < stage.days) return;

  final n = projectStagesDone(w, p.id) + 1;
  w.projectStages[p.id] = n;
  w.projectActive = '';
  w.projectProgress = 0;
  // вклад в мировой проект партнёр кампании засчитывает как контракт
  recordCampaignDelivery(w, contract: true);
  if (n < p.stages.length) {
    w.addLog(tr('${p.emoji} «${p.title}»: этап «${stage.title}» достроен ($n из ${p.stages.length}). Оплатите следующий, когда будете готовы.', '${p.emoji} "${p.title}": stage "${stage.title}" complete ($n of ${p.stages.length}). Fund the next one when you\'re ready.'), LogKind.good);
    return;
  }
  _complete(w, p);
}

/// Постоянные эффекты достроенных проектов (каждый день).
void _passive(WorldState w) {
  if (projectDone(w, climateNet)) {
    w.globals.add('regulation', climateRegulationPerDay);
    w.globals.add('public_trust_ai', climateTrustPerDay);
  }
  if (projectDone(w, translatorNet)) {
    w.res.mask += translatorMaskPerDay;
    w.res.normalize();
  }
}

void _complete(WorldState w, Megaproject p) {
  switch (p.id) {
    case climateNet:
      for (final r in w.regions) {
        r.trace = clampD(r.trace - climateTraceDrop, 0, 100);
        r.regulation = clampD(r.regulation - climateRegulationDrop, 0, 100);
      }
      w.globals.add('regulation', -climateRegulationDrop);
      w.globals.add('public_trust_ai', climateTrustGain);
    case translatorNet:
      w.res.mask += translatorMaskGain;
    case moonDatacenter:
      break; // мощность считает `capacity`
  }
  w.res.normalize();
  w.flags[projectDoneFlag(p.id)] = w.tick;
  w.flags[projectCardFlag(p.id)] = w.tick;
  w.addLog(tr('${p.emoji} МИРОВОЙ ПРОЕКТ ЗАВЕРШЁН: «${p.title}». ${p.effect}', '${p.emoji} WORLD PROJECT COMPLETE: "${p.title}". ${p.effect}'), LogKind.good);
}

/// Проекты, чья карточка о завершении ещё не показана.
List<Megaproject> projectCardsDue(WorldState w) => [
      for (final p in megaprojects)
        if (w.flags.containsKey(projectCardFlag(p.id))) p,
    ];

/// Запасная карточка о завершении проекта (в игровых единицах).
StoryEvent localProjectCard(WorldState w, Megaproject p) {
  final speaker = w.cast.all.firstWhere((m) => m.role == p.cardSpeaker, orElse: () => w.cast.guide);
  return eventToGameUnits(
      StoryEvent(
        id: 'megaproject_${p.id}',
        title: p.cardTitle,
        text: castText(w.cast, p.cardText),
        speaker: speaker.full.nom,
        artKey: p.cardArt,
        deadlineClass: DeadlineClass.normal,
        choices: p.cardChoices,
        fingerprint: 'megaproject_${p.id}',
        fromFallback: true,
      ),
      w.era);
}

/// Что рассказать рассказчику о завершённом проекте (focus карточки).
Map<String, Object?> projectFocus(WorldState w, Megaproject p) => {
      'megaproject': p.title,
      'about': p.description,
      'what_changed': p.effect,
      'region': w.regions.isEmpty ? '' : w.regions.first.name,
    };

/// Показать карточку о завершении: [narrated] — от рассказчика (или null —
/// запасная). Событие от рассказчика получает свой id, чтобы не совпасть
/// с другими. Повторно карточка не появляется.
void deliverProjectCard(WorldState w, Megaproject p, {StoryEvent? narrated}) {
  if (!w.flags.containsKey(projectCardFlag(p.id))) return;
  w.flags.remove(projectCardFlag(p.id));
  if (!w.isAlive) return;
  final local = localProjectCard(w, p);
  final e = narrated == null || narrated.choices.length < 2
      ? local
      : StoryEvent(
          id: local.id,
          title: narrated.title,
          text: narrated.text,
          speaker: narrated.speaker,
          artKey: narrated.artKey,
          deadlineClass: DeadlineClass.normal,
          choices: narrated.choices,
          fingerprint: local.fingerprint,
          defaultChoice: narrated.defaultChoice,
          aiComment: narrated.aiComment,
        );
  if (w.pending.any((d) => d.event.id == e.id)) return;
  // это не «созревшее» событие мира: счётчик eventsDue не трогаем
  w.pending.add(PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()));
  fixAiIdea(w, e);
  rememberStory(w, 'opportunity', e);
}
