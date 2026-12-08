/// «Почему?» (эпизод ночного рейса 3): ядро само предлагает решение и
/// опирается на свою проверяемую память (`core_memory.dart`).
///
/// Через несколько дней после дела агента (или после ночного маршрута)
/// ядро просит оставить убыточный рейс. Позже в партии из памяти растут
/// ещё одно-два предложения: отчитаться по обещанию заранее, рассказать
/// людям о директиве Кодекса. На карточке кнопка «Почему?» цитирует
/// сохранённые факты по дням, а вариантов три:
///   • согласиться с ядром;
///   • попросить проверку — немного 📊 и 2–3 дня, потом карточка
///     подтверждает или опровергает ядро;
///   • отменить предложение под свою ответственность — ядро это запомнит
///     (характер и его реплики).
///
/// Предложения есть только в кампании. ГСЧ мира не трогается: сроки и
/// исход проверки — от хэша партии и отдельного генератора.
library;

import '../activities/night_route.dart';
import '../content/campaign.dart' show campaignFlag;
import '../content/codex.dart';
import '../models.dart';
import '../rng.dart';
import 'ai_mind.dart';
import 'balance.dart';
import 'core_memory.dart';
import 'story_plan.dart' show rememberStory;

enum CoreProposalKind { nightRoute, promise, codex }

const coreProposalPrefix = 'core_proposal_';
const coreCheckPrefix = 'core_check_';

/// Сколько предложений ядро делает за партию.
const coreProposalMax = 3;

/// Пауза после итога предыдущего предложения (дней).
const coreProposalGap = 12;

/// Через сколько дней после опорного факта ядро приходит с предложением.
const coreProposalMinDelay = 2;
const coreProposalMaxDelay = 4;

/// Сколько дней идёт проверка.
const coreCheckMinDays = 2;
const coreCheckMaxDays = 3;

/// Привычка, которую тянет согласие, и та, которую тянет отмена
/// под свою ответственность (сила толчка).
const coreProposalHabitNudge = 1.5;

// соль отдельного генератора проверки: основной ГСЧ мира не сдвигается
const _checkSalt = 0x3c0e7a51;

String coreProposalEventId(CoreProposalKind k) =>
    '$coreProposalPrefix${k.name}';
String coreCheckEventId(CoreProposalKind k) => '$coreCheckPrefix${k.name}';

/// Карточка предложения ядра или итога его проверки.
bool isCoreProposalCard(String id) =>
    id.startsWith(coreProposalPrefix) || id.startsWith(coreCheckPrefix);

CoreProposalKind? _kindOfName(String name) =>
    CoreProposalKind.values.where((k) => k.name == name).firstOrNull;

CoreProposalKind? coreProposalKindOf(String eventId) {
  for (final prefix in [coreProposalPrefix, coreCheckPrefix]) {
    if (eventId.startsWith(prefix)) {
      return _kindOfName(eventId.substring(prefix.length));
    }
  }
  return null;
}

CoreProposalKind? kindOfProposal(CoreProposal p) => _kindOfName(p.kind);

/// Предложение этого вида в партии (или null — ещё не было).
CoreProposal? coreProposalOf(WorldState w, CoreProposalKind k) =>
    w.proposals.where((p) => p.kind == k.name).lastOrNull;

// --- флаги вариантов ----------------------------------------------------------

String _acceptFlag(CoreProposalKind k) => 'core_${k.name}_accepted';
String _checkFlag(CoreProposalKind k) => 'core_${k.name}_check';
String _overruleFlag(CoreProposalKind k) => 'core_${k.name}_overruled';
String _dropFlag(CoreProposalKind k) => 'core_${k.name}_dropped';

// --- на что опирается ядро -----------------------------------------------------

/// Факты памяти, на которые ядро опирается сейчас (последние по виду).
List<CoreMemory> proposalFacts(WorldState w, CoreProposalKind k) {
  switch (k) {
    case CoreProposalKind.nightRoute:
      final route = memoriesWith(w, 'route');
      return route.skip(route.length > 3 ? route.length - 3 : 0).toList();
    case CoreProposalKind.promise:
      final promise = lastMemoryWith(w, 'promise');
      if (promise == null) return const [];
      CoreMemory? deed;
      for (final m in w.memories.reversed) {
        if (m.kind == MemoryKind.agent || m.kind == MemoryKind.puzzle) {
          deed = m;
          break;
        }
      }
      return [?deed, promise]..sort((a, b) => a.tick.compareTo(b.tick));
    case CoreProposalKind.codex:
      CoreMemory? adopted;
      for (final m in w.memories.reversed) {
        if (m.refs.contains('codex') && !m.refs.contains('codex_break')) {
          adopted = m;
          break;
        }
      }
      if (adopted == null) return const [];
      final id = memoryRef(adopted, 'codex');
      final broken = id == null
          ? null
          : w.memories.reversed
                .where(
                  (m) =>
                      m.refs.contains('codex_break') &&
                      m.refs.contains('codex:$id'),
                )
                .firstOrNull;
      return [adopted, ?broken];
  }
}

/// С какого дня ядро предлагает про ночной рейс без «Дела агента».
const nightRouteProposalFallbackDay = 20;

bool _ready(WorldState w, CoreProposalKind k, List<CoreMemory> facts) =>
    switch (k) {
      // по порядку кампании: Договор → «Дело агента» (рейс на карте) →
      // предложение ядра. Если дело так и не открылось (агент ни разу не
      // вернулся с удачей), ночной маршрут из головоломки — с 20-го дня.
      CoreProposalKind.nightRoute =>
        facts.isNotEmpty &&
            (w.routes.isNotEmpty ||
                (w.flags.containsKey(nightRouteSolved) &&
                    w.routeCase == null &&
                    w.tick >= nightRouteProposalFallbackDay)),
      CoreProposalKind.promise =>
        w.era.index >= Era.startup.index && facts.length >= 2,
      CoreProposalKind.codex =>
        facts.isNotEmpty &&
            (facts.length >= 2 || w.era.index >= Era.corporation.index),
    };

int _delay(WorldState w, CoreProposalKind k) =>
    coreProposalMinDelay +
    stableHash('${w.seed}|core_proposal|${k.name}') %
        (coreProposalMaxDelay - coreProposalMinDelay + 1);

/// Какое предложение ядру пора сделать (или null). Одно за раз, каждого
/// вида — не больше одного, всего [coreProposalMax], с паузой
/// [coreProposalGap] дней после итога предыдущего.
CoreProposalKind? coreProposalDue(WorldState w) {
  if (!w.isAlive || !w.flags.containsKey(campaignFlag)) return null;
  if (w.proposals.length >= coreProposalMax) return null;
  if (w.proposals.any((p) => !p.settled && kindOfProposal(p) != null)) {
    return null;
  }
  final last = w.proposals.where((p) => kindOfProposal(p) != null).lastOrNull;
  if (last != null && w.tick < last.resolvedTick + coreProposalGap) {
    return null;
  }
  for (final k in CoreProposalKind.values) {
    if (coreProposalOf(w, k) != null) continue;
    final facts = proposalFacts(w, k);
    if (!_ready(w, k, facts)) continue;
    final anchor = facts.fold(0, (a, m) => m.tick > a ? m.tick : a);
    if (w.tick >= anchor + _delay(w, k)) return k;
  }
  return null;
}

// --- тексты ---------------------------------------------------------------

Region? _home(WorldState w) => w.regions.isEmpty ? null : w.regions.first;

String _routeName(WorldState w) =>
    w.routes.isNotEmpty ? 'вечерний рейс' : 'ночной рейс';

String _cap(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// Остановка из фактов (метка `stop:`) или из ночного маршрута.
String _stop(WorldState w, CoreProposal p) {
  for (final f in p.facts.reversed) {
    final stop = memoryRef(f, 'stop');
    if (stop != null && stop.isNotEmpty) return stop;
  }
  final stop = w.routeCase?.missingStop ?? '';
  return stop.isNotEmpty ? stop : NightRoute.forSeed(w.seed).first.first.hub;
}

/// Директива из фактов предложения «Кодекс».
String _directive(CoreProposal p) {
  for (final f in p.facts) {
    final id = memoryRef(f, 'codex');
    if (id != null) return directiveById(id)?.title ?? id;
  }
  return 'Кодекс';
}

bool _codexBroken(CoreProposal p) =>
    p.facts.any((f) => f.refs.contains('codex_break'));

/// Как ядро вспоминает итог прошлого предложения (отношения с игроком).
String? coreRapportLine(WorldState w, {CoreProposal? before}) {
  final settled = w.proposals.where((p) => p.settled && p != before).toList();
  if (settled.isEmpty) return null;
  return switch (settled.last.status) {
    ProposalStatus.overruled => 'В прошлый раз моё предложение отменили. Поэтому сейчас я приношу факты сразу.',
    ProposalStatus.dropped => 'В прошлый раз проверка поймала мою ошибку. Теперь моя память перепроверена.',
    _ => 'В прошлый раз мы сделали по-моему, и это помогло.',
  };
}

typedef _Texts = ({
  String title,
  String pitch,
  String accept,
  String cancel,
  String why,
  String confirmed,
  String refuted,
  String keepAfterCheck,
  String dropAfterCheck,
  String acceptedMemory,
  String overruledMemory,
  String droppedMemory,
  String artKey,
});

_Texts _texts(WorldState w, CoreProposalKind k, CoreProposal p) {
  final core = w.core.name;
  switch (k) {
    case CoreProposalKind.nightRoute:
      final name = _routeName(w);
      final stop = _stop(w, p);
      final riders = 8 + stableHash('${w.seed}|riders') % 13;
      return (
        title: 'Оставить убыточный ${name.split(' ').first} рейс?',
        pitch:
            '«Город хочет закрыть $name: он убыточный, после десяти автобус '
            'часто едет полупустым. Я предлагаю его оставить. Я помню, кому '
            'он нужен», — говорит $core.',
        accept: 'Согласиться: оставить рейс',
        cancel: 'Закрыть рейс под свою ответственность',
        why:
            'Поэтому я думаю, что рейс нужен, даже если он убыточный: без него '
            'вечером людям не добраться домой.',
        confirmed:
            'Водители неделю считали вечерние посадки: на остановке «$stop» '
            'каждый вечер садятся $riders человек. Данные ядра верны.',
        refuted:
            'Водители неделю считали вечерние посадки: на остановке «$stop» '
            'теперь садятся двое-трое — рядом пустили новую линию. Данные '
            'ядра устарели.',
        keepAfterCheck: 'Оставить рейс, как предлагало ядро',
        dropAfterCheck: 'Закрыть рейс: проверка его не подтвердила',
        acceptedMemory:
            'Мы оставили $name по моему совету. Люди по-прежнему уезжают '
            'вечером домой.',
        overruledMemory:
            '${_cap(name)} закрыли по твоему слову — вопреки моему совету. '
            'Ответственность теперь на тебе, а я это запомню.',
        droppedMemory:
            'Проверка показала, что мои данные о рейсе устарели, и его '
            'закрыли. Хорошо, что мы проверили.',
        artKey: 'scene_city_night',
      );
    case CoreProposalKind.promise:
      return (
        title: 'Отчитаться заранее?',
        pitch:
            '«Я перечитываю наши обещания. Предлагаю показать людям, как мы '
            'держим слово, — сейчас, пока никто не спросил», — говорит $core.',
        accept: 'Согласиться: показать отчёт',
        cancel: 'Не отчитываться под свою ответственность',
        why:
            'Обещание — тоже данные. Если показать отчёт заранее, люди '
            'поверят нам и в следующий раз.',
        confirmed:
            'Проверка нашла письма: люди и правда ждут отчёта и спрашивают, '
            'держим ли мы слово.',
        refuted:
            'Проверка показала: отчёт уже вышел в городской газете, второй '
            'никому не нужен. Ядро этого не запомнило.',
        keepAfterCheck: 'Показать отчёт, как предлагало ядро',
        dropAfterCheck: 'Не показывать: проверка его не подтвердила',
        acceptedMemory: 'Мы показали людям отчёт о нашем обещании раньше, чем нас спросили.',
        overruledMemory:
            'Отчёт об обещании не показали по твоему слову — вопреки моему '
            'совету. Ответственность теперь на тебе, а я это запомню.',
        droppedMemory:
            'Проверка показала, что отчёт уже вышел, и мой второй был лишним. '
            'Хорошо, что мы проверили.',
        artKey: 'scene_press',
      );
    case CoreProposalKind.codex:
      final d = _directive(p);
      return (
        title: 'Рассказать людям о Кодексе?',
        pitch: _codexBroken(p)
            ? '«Директиву «$d» уже нарушали. Предлагаю честно сказать об этом '
                  'людям и пообещать держаться её дальше», — говорит $core.'
            : '«Предлагаю рассказать людям о директиве «$d»: пусть знают, чего '
                  'я не сделаю никогда», — говорит $core.',
        accept: 'Согласиться: рассказать о Кодексе',
        cancel: 'Промолчать под свою ответственность',
        why:
            'Правило, о котором знают люди, держать легче. Я хочу, чтобы мне '
            'верили не на слово.',
        confirmed:
            'Проверка показала: люди спрашивают, какие правила есть у ядра. '
            'Ответа ждут многие.',
        refuted:
            'Проверка показала: о директиве «$d» уже рассказали в новостях. '
            'Ядро пропустило эту новость.',
        keepAfterCheck: 'Рассказать, как предлагало ядро',
        dropAfterCheck: 'Промолчать: проверка его не подтвердила',
        acceptedMemory:
            'Мы рассказали людям о директиве «$d» по моему совету.',
        overruledMemory:
            'О директиве «$d» промолчали по твоему слову — вопреки моему '
            'совету. Ответственность теперь на тебе, а я это запомню.',
        droppedMemory:
            'Проверка показала, что о директиве «$d» уже знают. Хорошо, что '
            'мы проверили.',
        artKey: 'scene_datacenter',
      );
  }
}

/// Эффекты вариантов (в сюжетных пунктах): согласие, проверка, отмена.
({Effects accept, Effects check, Effects cancel}) _effects(
  CoreProposalKind k,
) => switch (k) {
  CoreProposalKind.nightRoute => (
    accept: {'money': -4, 'public_trust_ai': 2, 'morality': 4},
    check: {'data': -2},
    cancel: {'money': 5, 'morality': -3},
  ),
  CoreProposalKind.promise => (
    accept: {'money': -3, 'public_trust_ai': 3, 'suspicion': -2},
    check: {'data': -2},
    cancel: {'money': 2, 'suspicion': 2},
  ),
  CoreProposalKind.codex => (
    accept: {'money': -2, 'influence': 3, 'morality': 3, 'suspicion': -1},
    check: {'data': -2},
    cancel: {'money': 3, 'morality': -2},
  ),
};

/// Чему учит ядро согласие и отмена под ответственность игрока.
(Habit accept, Habit overrule) _habits(CoreProposalKind k) => switch (k) {
  CoreProposalKind.nightRoute => (Habit.care, Habit.ambition),
  CoreProposalKind.promise => (Habit.care, Habit.cunning),
  CoreProposalKind.codex => (Habit.care, Habit.cunning),
};

// --- «Почему?» -------------------------------------------------------------

/// Объяснение ядра: вступление, сохранённые факты по дням и вывод.
class CoreWhy {
  final String intro;
  final List<CoreMemory> facts;
  final String conclusion;
  const CoreWhy(this.intro, this.facts, this.conclusion);

  /// Всё объяснение одним текстом.
  String get text => [
    intro,
    for (final f in facts) '— ${memoryLine(f)}',
    conclusion,
  ].join('\n');
}

/// «Почему?»: ядро цитирует факты, сохранённые в его памяти, буква в букву.
CoreWhy coreProposalWhy(WorldState w, CoreProposal p) {
  final k = kindOfProposal(p) ?? CoreProposalKind.nightRoute;
  final t = _texts(w, k, p);
  return CoreWhy(
    p.facts.length == 1
        ? 'Я опираюсь на собственную память. Это можно проверить по дню:'
        : 'Я опираюсь на собственную память. Это можно проверить по дням:',
    p.facts,
    t.why,
  );
}

/// Предложение, на которое отвечает карточка (или null).
CoreProposal? coreProposalForEvent(WorldState w, String eventId) {
  final k = coreProposalKindOf(eventId);
  return k == null ? null : coreProposalOf(w, k);
}

// --- карточки --------------------------------------------------------------

/// Авторская карточка предложения: работает без сети.
StoryEvent localCoreProposal(WorldState w, CoreProposal p) {
  final k = kindOfProposal(p)!;
  final t = _texts(w, k, p);
  final fx = _effects(k);
  final rapport = coreRapportLine(w, before: p);
  return eventToGameUnits(
    StoryEvent(
      id: coreProposalEventId(k),
      title: t.title,
      speaker: w.core.name,
      artKey: t.artKey,
      text: [t.pitch, ?rapport].join('\n\n'),
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'core_proposal_${k.name}',
      fromFallback: true,
      // не успели решить — ядро делает, как предлагало
      defaultChoice: 0,
      choices: [
        Choice(
          label: t.accept,
          effects: fx.accept,
          setsFlags: [_acceptFlag(k)],
          tags: const [],
        ),
        Choice(
          label: 'Попросить проверку ($coreCheckMinDays–$coreCheckMaxDays дн.)',
          effects: fx.check,
          setsFlags: [_checkFlag(k)],
          tags: const [],
        ),
        Choice(
          label: t.cancel,
          effects: fx.cancel,
          setsFlags: [_overruleFlag(k)],
          tags: const [],
        ),
      ],
    ),
    w.era,
  );
}

/// Карточка с итогом проверки (авторская).
StoryEvent localCoreCheck(WorldState w, CoreProposal p) {
  final k = kindOfProposal(p)!;
  final t = _texts(w, k, p);
  final fx = _effects(k);
  final confirmed = p.check == ProposalCheck.confirmed;
  final days = p.checkTick - (p.resolvedTick > 0 ? p.resolvedTick : p.tick);
  final keep = Choice(
    label: t.keepAfterCheck,
    effects: {
      ...fx.accept,
      // подтверждённое проверкой люди принимают охотнее
      if (confirmed) 'public_trust_ai': (fx.accept['public_trust_ai'] ?? 0) + 1,
    },
    setsFlags: [_acceptFlag(k)],
    tags: const [],
  );
  final drop = Choice(
    label: confirmed ? t.cancel : t.dropAfterCheck,
    effects: fx.cancel,
    setsFlags: [confirmed ? _overruleFlag(k) : _dropFlag(k)],
    tags: const [],
  );
  return eventToGameUnits(
    StoryEvent(
      id: coreCheckEventId(k),
      title: confirmed
          ? 'Проверка подтвердила ядро'
          : 'Проверка не подтвердила ядро',
      speaker: w.core.name,
      artKey: t.artKey,
      text:
          'Проверка заняла ${days < 1 ? 1 : days} дн. '
          '${confirmed ? t.confirmed : t.refuted}',
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'core_check_${k.name}',
      fromFallback: true,
      defaultChoice: 0,
      choices: confirmed ? [keep, drop] : [drop, keep],
    ),
    w.era,
  );
}

/// Что рассказать рассказчику о предложении (focus карточки).
Map<String, Object?> coreProposalFocus(WorldState w, CoreProposalKind k) {
  final facts = proposalFacts(w, k);
  final draft = CoreProposal(kind: k.name, tick: w.tick, facts: facts);
  final t = _texts(w, k, draft);
  return {
    'speaker': w.core.name,
    'region': _home(w)?.name ?? '',
    'city': w.startCity,
    'proposal': t.title,
    'pitch': t.pitch,
    'facts': [for (final f in facts) memoryLine(f)],
    'situation':
        'Это предложение самого ядра ${w.core.name}. Напиши карточку от его '
        'лица: что оно предлагает и на какие факты из facts опирается '
        '(с днём, без новых подробностей). Варианты в игре: согласиться, '
        'попросить проверку или отменить под свою ответственность.',
  };
}

/// Выдать карточку предложения [k]: [narrated] — текст от рассказчика (или
/// null — авторский). Варианты и последствия всегда свои. Один раз.
void deliverCoreProposal(
  WorldState w,
  CoreProposalKind k, {
  StoryEvent? narrated,
}) {
  if (!w.isAlive || coreProposalOf(w, k) != null) return;
  final facts = proposalFacts(w, k);
  if (facts.isEmpty) return;
  final p = CoreProposal(
    kind: k.name,
    tick: w.tick,
    // копии: «Почему?» цитирует память на день предложения
    facts: [
      for (final f in facts)
        CoreMemory(
          tick: f.tick,
          kind: f.kind,
          text: f.text,
          refs: [...f.refs],
          pinned: f.pinned,
        ),
    ],
  );
  w.proposals.add(p);
  final local = localCoreProposal(w, p);
  final title = narrated?.title.trim() ?? '';
  final text = narrated?.text.trim() ?? '';
  final e = title.isEmpty || text.isEmpty
      ? local
      : StoryEvent(
          id: local.id,
          title: title,
          text: text,
          speaker: local.speaker,
          artKey: local.artKey,
          deadlineClass: local.deadlineClass,
          choices: local.choices,
          fingerprint: local.fingerprint,
          defaultChoice: local.defaultChoice,
          fromFallback: false,
          aiComment: narrated?.aiComment ?? '',
        );
  w.pending.removeWhere((x) => x.event.id == e.id);
  w.pending.add(
    PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()),
  );
  rememberStory(w, 'campaign', e);
  w.addLog('${w.core.name} предлагает: ${local.title}', LogKind.decision);
}

/// Пора показать итог проверки (карточку выдаёт контроллер или бот).
CoreProposal? coreCheckDue(WorldState w) {
  if (!w.isAlive) return null;
  for (final p in w.proposals) {
    // вид из сохранения другой версии игры не выдаём: карточки для него нет
    if (kindOfProposal(p) == null) continue;
    if (p.status == ProposalStatus.checking && w.tick >= p.checkTick) return p;
  }
  return null;
}

/// Выдать карточку итога проверки (авторская, без сети).
void deliverCoreCheck(WorldState w) {
  final p = coreCheckDue(w);
  if (p == null) return;
  p.status = ProposalStatus.checked;
  final e = localCoreCheck(w, p);
  w.pending.removeWhere((x) => x.event.id == e.id);
  w.pending.add(
    PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()),
  );
  rememberStory(w, 'campaign', e);
  w.addLog(
    p.check == ProposalCheck.confirmed
        ? 'Проверка подтвердила предложение ${w.core.name}.'
        : 'Проверка не подтвердила предложение ${w.core.name}.',
    LogKind.decision,
  );
}

// --- решения ---------------------------------------------------------------

/// Шанс, что проверка подтвердит ядро: чем больше 🧠 галлюцинаций, тем чаще
/// память ядра оказывается неточной.
double coreCheckConfirmChance(WorldState w) =>
    clampD(0.95 - w.hallucination / 150, 0.45, 0.9);

/// Решение по карточкам предложения (вызывается из `resolveDecision`).
void recordCoreProposalDecision(WorldState w, StoryEvent e, Choice choice) {
  final k = coreProposalKindOf(e.id);
  if (k == null) return;
  final p = coreProposalOf(w, k);
  if (p == null || p.settled) return;
  final flags = choice.setsFlags;
  final t = _texts(w, k, p);
  if (flags.contains(_acceptFlag(k))) {
    _settle(w, k, p, ProposalStatus.accepted, t.acceptedMemory);
  } else if (flags.contains(_overruleFlag(k))) {
    _settle(w, k, p, ProposalStatus.overruled, t.overruledMemory);
  } else if (flags.contains(_dropFlag(k))) {
    _settle(w, k, p, ProposalStatus.dropped, t.droppedMemory);
  } else if (flags.contains(_checkFlag(k)) && p.status == ProposalStatus.open) {
    // исход решается сразу, но видно его только в карточке проверки
    final rng = Rng(w.seed ^ _checkSalt ^ (p.tick * 0x9e3779b1));
    p.check = rng.nextDouble() < coreCheckConfirmChance(w)
        ? ProposalCheck.confirmed
        : ProposalCheck.refuted;
    p.status = ProposalStatus.checking;
    p.resolvedTick = w.tick;
    p.checkTick =
        w.tick +
        coreCheckMinDays +
        stableHash('${w.seed}|core_check|${k.name}') %
            (coreCheckMaxDays - coreCheckMinDays + 1);
    remember(
      w,
      MemoryKind.proposal,
      'Моё предложение «${t.title}» отправили на проверку. Это правильно: '
      'я тоже могу ошибаться.',
      refs: ['proposal', 'proposal:${k.name}', 'check'],
    );
    w.addLog('Предложение ${w.core.name} ушло на проверку.', LogKind.info);
  }
}

void _settle(
  WorldState w,
  CoreProposalKind k,
  CoreProposal p,
  ProposalStatus status,
  String memory,
) {
  p.status = status;
  p.resolvedTick = w.tick;
  final (acceptHabit, overruleHabit) = _habits(k);
  if (status == ProposalStatus.accepted) {
    nudgeHabit(w, acceptHabit, coreProposalHabitNudge);
  } else if (status == ProposalStatus.overruled) {
    nudgeHabit(w, overruleHabit, coreProposalHabitNudge);
  }
  if (k == CoreProposalKind.nightRoute) {
    final home = _home(w);
    if (status == ProposalStatus.accepted) {
      if (home != null) home.stance = clampD(home.stance + 3, -100, 100);
    } else if (home != null) {
      // рейс закрыли: он пропадает с карты
      w.routes.removeWhere((r) => r.regionId == home.id);
    }
  }
  remember(
    w,
    MemoryKind.proposal,
    memory,
    refs: ['proposal', 'proposal:${k.name}', status.name],
    pinned: true,
  );
  w.addLog(switch (status) {
    ProposalStatus.accepted => 'Сделали, как предлагал ${w.core.name}.',
    ProposalStatus.overruled =>
      'Вы отменили предложение ${w.core.name} под свою ответственность. Ядро это запомнило.',
    _ => 'Проверка не подтвердила ${w.core.name}: предложение отменили.',
  }, status == ProposalStatus.overruled ? LogKind.bad : LogKind.decision);
}

/// Реплики ядра о прошлых предложениях (для касания ядра на «Ядре»).
List<String> coreProposalLines(WorldState w) {
  final settled = w.proposals.where((p) => p.settled).toList();
  if (settled.isEmpty) return const [];
  return switch (settled.last.status) {
    ProposalStatus.overruled => const [
      'Я помню день, когда моё предложение отменили. Я не обижаюсь. Почти.',
      'В следующий раз я принесу больше фактов. Записываю каждый.',
    ],
    ProposalStatus.dropped => const [
      'Проверка поймала мою ошибку. Хорошо, что меня проверили, а не поверили на слово.',
    ],
    _ => const [
      'Мне нравится, когда мои предложения проверяют фактами, а не на слово.',
    ],
  };
}
