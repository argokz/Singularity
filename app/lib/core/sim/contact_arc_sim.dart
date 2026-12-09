import '../l10n.dart';
import '../content/contact_arcs.dart';
import '../content/contacts.dart';
import '../models.dart';
import 'ai_mind.dart';
import 'balance.dart';
import 'core_memory.dart';
import 'story_plan.dart';

/// Как личные линии «Связей» приходят в партию: сцена — обычная карточка
/// решения, когда ранг фигуры дорос до следующей сцены. Одна сцена за раз
/// и не чаще раза в [arcGapDays] дней, чтобы линии не толпились.

const arcGapDays = 4;

/// До какого ранга падает связь после плохой развязки.
const brokenArcRank = 3;
const _arcLastFlag = 'arc_last';
final _arcId = RegExp(r'^arc_(.+)_([1-4])$');

/// Картинка сцены — по роли фигуры.
const arcArt = {
  'datacenter_engineer': 'scene_datacenter',
  'media_mogul': 'scene_press',
  'security_official': 'scene_government',
  'professor': 'scene_lab',
  'banker': 'scene_investor',
  'telecom_director': 'scene_city_night',
};

String arcEventId(Contact c, int step) => 'arc_${c.id}_$step';

bool isArcCard(String eventId) => _arcId.hasMatch(eventId);

/// Фигура, чья следующая сцена созрела (или null).
Contact? contactArcDue(WorldState w) {
  if (!w.isAlive) return null;
  if (w.pending.any((p) => isArcCard(p.event.id))) return null;
  final last = w.flags[_arcLastFlag];
  if (last != null && w.tick - last < arcGapDays) return null;
  for (final c in w.contacts) {
    if (c.arcOutcome.isNotEmpty || c.arcStep >= 4) continue;
    final step = c.arcStep + 1;
    if (c.rank >= arcRankFor(step) && arcScene(c.role, step) != null) return c;
  }
  return null;
}

/// Сцена в игровых единицах (запасная — от каркаса).
StoryEvent localArcCard(WorldState w, Contact c) {
  final step = c.arcStep + 1;
  final scene = arcScene(c.role, step)!;
  return eventToGameUnits(
      StoryEvent(
        id: arcEventId(c, step),
        title: scene.title,
        text: scene.text(c),
        speaker: '${roleOf(c).emoji} ${c.name}',
        artKey: arcArt[c.role] ?? 'scene_generic',
        deadlineClass: DeadlineClass.normal,
        choices: [for (final o in scene.options) Choice(label: o.label, effects: o.effects)],
        fingerprint: 'arc_${c.role}_$step',
        fromFallback: true,
      ),
      w.era);
}

/// Что рассказать рассказчику: он пересказывает ситуацию своими словами,
/// но варианты остаются ровно такими.
Map<String, Object?> arcFocus(WorldState w, Contact c) {
  final step = c.arcStep + 1;
  final scene = arcScene(c.role, step)!;
  return {
    'name': c.name,
    'role': roleTitle(c),
    'gender': c.gender.name,
    'region': w.region(c.regionId)?.name ?? '',
    'arc_scene': {
      'step': step,
      'stage': arcStepTitles[step],
      'title': scene.title,
      'situation': scene.text(c),
      'choices': [for (final o in scene.options) o.label],
    },
  };
}

/// Показать сцену: [narrated] — от рассказчика (берём только заголовок и
/// текст), иначе — каркас.
void deliverContactArc(WorldState w, Contact c, {StoryEvent? narrated}) {
  if (contactArcDue(w) != c) return;
  final local = localArcCard(w, c);
  final ok = narrated != null && narrated.title.trim().isNotEmpty && narrated.text.trim().isNotEmpty;
  final e = !ok
      ? local
      : StoryEvent(
          id: local.id,
          title: narrated.title,
          text: narrated.text,
          speaker: local.speaker,
          artKey: local.artKey,
          deadlineClass: DeadlineClass.normal,
          choices: local.choices,
          fingerprint: local.fingerprint,
          aiComment: narrated.aiComment,
        );
  w.flags[_arcLastFlag] = w.tick;
  w.pending.add(PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()));
  fixAiIdea(w, e);
  rememberStory(w, 'contact', e);
}

/// Решение по сцене: доверие и шаг линии; после развязки — итог.
void recordContactArcDecision(WorldState w, StoryEvent event, Choice choice) {
  final m = _arcId.firstMatch(event.id);
  if (m == null) return;
  final c = w.contact(m.group(1)!);
  final step = int.parse(m.group(2)!);
  if (c == null || c.arcStep >= step) return;
  final scene = arcScene(c.role, step);
  final idx = event.choices.indexOf(choice);
  // своя идея ядра — не из каркаса: доверие не меняется
  final trust = scene != null && idx >= 0 && idx < scene.options.length ? scene.options[idx].trust : 0;
  c.arcStep = step;
  c.arcTrust += trust;
  if (step < 4) {
    if (trust != 0) {
      w.addLog(
          '${roleOf(c).emoji} ${c.name} ${trust > 0 ? tr('запомнит это: доверие растёт', 'will remember this: trust grows') : tr('промолчит, но запомнит', 'will stay quiet, but will remember')}.',
          trust > 0 ? LogKind.good : LogKind.bad);
    }
    return;
  }
  c.arcOutcome = arcOutcomeFor(c.arcTrust);
  // разочарование стоит двух рангов, но не всего, что вложено
  if (c.arcOutcome == 'broken' && c.rank > brokenArcRank) c.rank = brokenArcRank;
  w.addLog('${roleOf(c).emoji} ${arcOutcomeText(c)}', c.arcOutcome == 'broken' ? LogKind.bad : LogKind.good);
  remember(w, MemoryKind.decision, arcOutcomeStory(c), pinned: c.arcOutcome != 'neutral');
}

/// Связь-союзник больше не остывает при низкой 🛡.
bool contactNeverCools(Contact c) => c.arcOutcome == 'ally';
