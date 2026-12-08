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
/// Ночной рейс — спор, а не предложение: сначала решает игрок
/// (героиня из кооператива спрашивает, закрывать ли рейс), и только если
/// игрок закрывает, ядро возражает, ссылаясь на договор «Гаража». Ведомость приносят на
/// следующий день, и на следующий же день после решения агент (или водитель)
/// приносит итог именно этого решения.
///
/// Предложения есть только в кампании. ГСЧ мира не трогается: сроки и
/// исход проверки — от хэша партии и отдельного генератора.
library;

import '../activities/night_route.dart';
import '../content/campaign.dart' show campaignDriverName, campaignFlag;
import '../content/codex.dart';
import '../content/countries.dart' show CastOfWorld;
import '../models.dart';
import '../rng.dart';
import 'ai_mind.dart';
import 'balance.dart';
import 'core_memory.dart';
import 'story_plan.dart' show rememberStory;

enum CoreProposalKind { nightRoute, promise, codex }

const coreProposalPrefix = 'core_proposal_';
const coreCheckPrefix = 'core_check_';

/// Спор о ночном рейсе: карточка, где решает игрок, и итог решения.
const coreDisputePrefix = 'core_dispute_';
const coreResultPrefix = 'core_result_';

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
String coreDisputeEventId(CoreProposalKind k) =>
    '$coreDisputePrefix${k.name}';
String coreResultEventId(CoreProposalKind k) => '$coreResultPrefix${k.name}';

const _cardPrefixes = [
  coreProposalPrefix,
  coreCheckPrefix,
  coreDisputePrefix,
  coreResultPrefix,
];

/// Карточка предложения ядра, итога его проверки или спора о рейсе.
bool isCoreProposalCard(String id) => _cardPrefixes.any(id.startsWith);

/// Вид, в котором первым решает игрок, а ядро возражает.
bool isCoreDispute(CoreProposalKind k) => k == CoreProposalKind.nightRoute;

CoreProposalKind? _kindOfName(String name) =>
    CoreProposalKind.values.where((k) => k.name == name).firstOrNull;

CoreProposalKind? coreProposalKindOf(String eventId) {
  for (final prefix in _cardPrefixes) {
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

/// Спор: игрок решил закрыть (ядро возразит) или сам оставил рейс.
String _closeFlag(CoreProposalKind k) => 'core_${k.name}_close';
String _keepOwnFlag(CoreProposalKind k) => 'core_${k.name}_kept_own';

/// Итог спора уже принесли.
String _resultFlag(CoreProposalKind k) => 'core_${k.name}_result';

/// Права ли была память ядра (1/0) — решается один раз, при итоге спора.
String _rightFlag(CoreProposalKind k) => 'core_${k.name}_right';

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

/// Сколько дней идёт проверка: ведомость по рейсу приносят на следующий
/// день, остальные проверки — 2–3 дня.
int _checkDays(WorldState w, CoreProposalKind k) => isCoreDispute(k)
    ? 1
    : coreCheckMinDays +
          stableHash('${w.seed}|core_check|${k.name}') %
              (coreCheckMaxDays - coreCheckMinDays + 1);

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

/// Кто приносит ведомость и итог спора: первый агент команды, а если
/// агентов нет — водитель рейса (имя из партии).
String coreMessenger(WorldState w) {
  final agent = w.activeAgents.firstOrNull;
  return agent != null ? agent.name : campaignDriverName(w);
}

/// Сколько человек ездит последним рейсом (по памяти ядра).
int _riders(WorldState w) => 8 + stableHash('${w.seed}|riders') % 13;

/// Довод ядра против закрытия: ссылается на договор «Гаража» — на то, что
/// пообещал сам игрок. Без «ты сказал»: у игрока нет рода, поэтому «мы».
String _objection(WorldState w, String name) {
  final guide = w.cast.guide.name;
  final riders = _riders(w);
  final f = w.flags;
  if (f.containsKey('campaign_pilot_open')) {
    return '«Мы договорились с ${guide.ins}, что жители сами проверяют пилот: '
        'считаем тех, кого не видно в отчёте. Последним автобусом ездят '
        '$riders человек. В отчёте совета их нет, а в отметках жителей есть».';
  }
  if (f.containsKey('campaign_pilot_exclusive')) {
    return '«Мы обещали ${guide.dat} прогноз для её района. $name и есть её '
        'район: последним автобусом оттуда уезжают $riders человек».';
  }
  if (f.containsKey('campaign_pilot_limited')) {
    return '«Мы согласовали с ${guide.ins} тест на одном маршруте. $name и '
        'есть этот маршрут: последним автобусом ездят $riders человек».';
  }
  return '«Последним автобусом ездят $riders человек. В отчёте совета их '
      'нет, а в моей памяти есть».';
}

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

const _checkLabel =
    'Попросить проверку ($coreCheckMinDays–$coreCheckMaxDays дн.)';

String _checkMemory(String title) =>
    'Моё предложение «$title» отправили на проверку. Это правильно: '
    'я тоже могу ошибаться.';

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
  String checkLabel,
  String checkMemory,
  String agreedMemory,
  String artKey,
});

_Texts _texts(WorldState w, CoreProposalKind k, CoreProposal p) {
  final core = w.core.name;
  switch (k) {
    case CoreProposalKind.nightRoute:
      final name = _routeName(w);
      final stop = _stop(w, p);
      final riders = _riders(w);
      final m = coreMessenger(w);
      return (
        title: '$core против закрытия рейса',
        pitch:
            '«Ты хочешь закрыть $name. Я против», — говорит $core.\n\n'
            '${_objection(w, _cap(name))}',
        accept: 'Оставить рейс, как просит ядро',
        cancel: 'Настоять на закрытии',
        why:
            'Поэтому я думаю, что рейс нужен, даже если он убыточный: без него '
            'вечером людям не добраться домой.',
        confirmed:
            '$m приносит ведомость: водители неделю считали вечерние '
            'посадки. На остановке «$stop» каждый вечер садятся $riders '
            'человек. Данные ядра верны.',
        refuted:
            '$m приносит ведомость: водители неделю считали вечерние '
            'посадки. На остановке «$stop» теперь садятся двое-трое — рядом '
            'пустили новую линию. Данные ядра устарели.',
        keepAfterCheck: 'Оставить рейс, как просит ядро',
        dropAfterCheck: 'Закрыть рейс: ведомость его не подтвердила',
        acceptedMemory:
            'Мы оставили $name после моего возражения, хотя сначала его '
            'собирались закрыть. Люди по-прежнему уезжают вечером домой.',
        overruledMemory:
            '${_cap(name)} закрыли по твоему слову — вопреки моему '
            'возражению. Ответственность теперь на тебе, а я это запомню.',
        droppedMemory:
            'Ведомость показала, что мои данные о рейсе устарели, и его '
            'закрыли. Хорошо, что мы проверили.',
        checkLabel: 'Запросить ведомость (1 дн.)',
        checkMemory:
            'Мы заспорили о рейсе и решили запросить ведомость. Это '
            'правильно: я тоже могу ошибаться.',
        agreedMemory:
            'Совет кооператива хотел закрыть $name, но рейс оставили по '
            'твоему решению. Я на твоей стороне: без него людям не добраться '
            'домой.',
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
        checkLabel: _checkLabel,
        checkMemory: _checkMemory('Отчитаться заранее?'),
        agreedMemory: '',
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
        checkLabel: _checkLabel,
        checkMemory: _checkMemory('Рассказать людям о Кодексе?'),
        agreedMemory: '',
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
          label: t.checkLabel,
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
  final dispute = isCoreDispute(k);
  final what = dispute ? 'Ведомость' : 'Проверка';
  return eventToGameUnits(
    StoryEvent(
      id: coreCheckEventId(k),
      title: confirmed
          ? '$what подтвердила ядро'
          : '$what не подтвердила ядро',
      // ведомость приносит человек, а не ядро
      speaker: dispute ? coreMessenger(w) : w.core.name,
      artKey: t.artKey,
      text: dispute
          ? (confirmed ? t.confirmed : t.refuted)
          : 'Проверка заняла ${days < 1 ? 1 : days} дн. '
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

/// Спор о рейсе, шаг 1: решает игрок. ${guide} приносит смету — совет
/// кооператива режет расходы и предлагает закрыть самый дорогой рейс.
StoryEvent localCoreDispute(WorldState w, CoreProposal p) {
  final k = kindOfProposal(p)!;
  final fx = _effects(k);
  final guide = w.cast.guide;
  final name = _routeName(w);
  return eventToGameUnits(
    StoryEvent(
      id: coreDisputeEventId(k),
      title: 'Закрыть ${name.split(' ').first} рейс?',
      speaker: guide.full.nom,
      artKey: 'scene_city_night',
      text:
          '${guide.name.nom} приносит смету пилота: совет кооператива режет '
          'расходы. Самый дорогой пункт — $name: после десяти автобус часто '
          'едет полупустым.\n\n«Закрываем? Решать тебе».',
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'core_dispute_${k.name}',
      fromFallback: true,
      // не успели решить — совет закрывает рейс, как и собирался
      defaultChoice: 0,
      choices: [
        Choice(
          label: 'Закрыть $name',
          effects: const {},
          setsFlags: [_closeFlag(k)],
          gets: '💰 бюджет рейса',
          tags: const [],
        ),
        Choice(
          label: 'Оставить $name',
          effects: fx.accept,
          setsFlags: [_keepOwnFlag(k)],
          gives: '💰 бюджет рейса',
          tags: const [],
        ),
      ],
    ),
    w.era,
  );
}

/// Пора принести итог спора: на следующий день после решения. Итога нет,
/// если решение принимали по ведомости и она подтвердила ядро (люди уже
/// посчитаны) или опровергла его (рейс закрыли по делу).
CoreProposal? coreResultDue(WorldState w) {
  if (!w.isAlive) return null;
  for (final p in w.proposals) {
    final k = kindOfProposal(p);
    if (k == null || !isCoreDispute(k)) continue;
    if (w.flags.containsKey(_resultFlag(k))) continue;
    final shown = p.status == ProposalStatus.overruled ||
        (p.status == ProposalStatus.accepted && p.check == ProposalCheck.none);
    if (shown && w.tick >= p.resolvedTick + 1) return p;
  }
  return null;
}

/// Права ли была память ядра о рейсе. По ведомости — её исход; без неё —
/// тот же расчёт, что у проверки (🧠 делает память неточной), один раз.
bool coreWasRight(WorldState w, CoreProposal p) {
  if (p.check != ProposalCheck.none) return p.check == ProposalCheck.confirmed;
  final k = kindOfProposal(p) ?? CoreProposalKind.nightRoute;
  return w.flags.putIfAbsent(_rightFlag(k), () {
        final rng = Rng(w.seed ^ _checkSalt ^ (p.tick * 0x9e3779b1));
        return rng.nextDouble() < coreCheckConfirmChance(w) ? 1 : 0;
      }) ==
      1;
}

/// Спор о рейсе, итог: агент (или водитель) приносит то, к чему привело
/// именно это решение.
StoryEvent localCoreResult(WorldState w, CoreProposal p) {
  final k = kindOfProposal(p)!;
  final m = coreMessenger(w);
  final stop = _stop(w, p);
  final riders = _riders(w);
  final guide = w.cast.guide.name;
  final closed = p.status == ProposalStatus.overruled;
  final right = coreWasRight(w, p);
  final (title, text, choices) = switch ((closed, right)) {
    (true, true) => (
      'Утро после закрытия',
      '$m приносит новости с остановки «$stop»: вчера после десяти там '
          'ждали $riders человек. Автобус не пришёл. Кто-то ушёл пешком, '
          'кто-то позвонил ${guide.dat}.',
      [
        Choice(
          label: 'Оплатить им такси на неделю',
          effects: const {'money': -4, 'public_trust_ai': 1, 'morality': 2},
          tags: const [],
        ),
        Choice(
          label: 'Ничего не менять',
          effects: const {'public_trust_ai': -2, 'morality': -2},
          tags: const [],
        ),
      ],
    ),
    (true, false) => (
      'Утро после закрытия',
      '$m приносит новости с остановки «$stop»: вчера вечером там никого. '
          'Рядом пустили новую линию, и ядро этого не знало. Рейс закрыли '
          'по делу.',
      [
        Choice(
          label: 'Вернуть бюджет рейса в пилот',
          effects: const {'money': 3},
          tags: const [],
        ),
        Choice(
          label: 'Добавить новую линию в прогноз',
          effects: const {'data': 3},
          tags: const [],
        ),
      ],
    ),
    (false, true) => (
      'Последний рейс',
      '$m приносит отметки водителя: последним рейсом вчера уехали $riders '
          'человек, все добрались домой.',
      [
        Choice(
          label: 'Добавить отметки в модель',
          effects: const {'data': 3},
          tags: const [],
        ),
        Choice(
          label: 'Передать водителю спасибо',
          effects: const {'public_trust_ai': 1, 'morality': 2},
          tags: const [],
        ),
      ],
    ),
    (false, false) => (
      'Последний рейс',
      '$m приносит отметки водителя: последним рейсом вчера уехали двое. '
          'Рядом пустили новую линию, и ядро этого не знало.',
      [
        Choice(
          label: 'Пустить рейс по новой линии',
          effects: const {'money': 2, 'data': 1},
          tags: const [],
        ),
        Choice(
          label: 'Оставить как есть',
          effects: const {'money': -2},
          tags: const [],
        ),
      ],
    ),
  };
  return eventToGameUnits(
    StoryEvent(
      id: coreResultEventId(k),
      title: title,
      speaker: m,
      artKey: 'scene_city_night',
      text: text,
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'core_result_${k.name}_${closed ? 'closed' : 'kept'}_'
          '${right ? 'right' : 'wrong'}',
      fromFallback: true,
      defaultChoice: 1,
      choices: choices,
    ),
    w.era,
  );
}

/// Выдать карточку итога спора (авторская, без сети). Один раз.
void deliverCoreResult(WorldState w) {
  final p = coreResultDue(w);
  if (p == null) return;
  final k = kindOfProposal(p)!;
  w.flags[_resultFlag(k)] = w.tick;
  final e = localCoreResult(w, p);
  _enqueue(w, e);
  w.addLog('${coreMessenger(w)} приносит итог решения о рейсе.', LogKind.info);
}

void _enqueue(WorldState w, StoryEvent e) {
  w.pending.removeWhere((x) => x.event.id == e.id);
  w.pending.add(
    PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()),
  );
  rememberStory(w, 'campaign', e);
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
  if (isCoreDispute(k)) {
    // первым решает игрок: возражение ядра — только если он закроет рейс
    _enqueue(w, localCoreDispute(w, p));
    w.addLog(
      '${w.cast.guide.name.nom} спрашивает, закрывать ли ${_routeName(w)}.',
      LogKind.decision,
    );
    return;
  }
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
  _enqueue(w, localCoreCheck(w, p));
  final what = isCoreDispute(kindOfProposal(p)!) ? 'Ведомость' : 'Проверка';
  w.addLog(
    p.check == ProposalCheck.confirmed
        ? '$what подтвердила ${w.core.name}.'
        : '$what не подтвердила ${w.core.name}.',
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
  if (flags.contains(_closeFlag(k))) {
    // игрок закрывает рейс — ядро возражает сразу
    _enqueue(w, localCoreProposal(w, p));
    w.addLog('${w.core.name} возражает: рейс нужен людям.', LogKind.decision);
  } else if (flags.contains(_keepOwnFlag(k))) {
    _settle(w, k, p, ProposalStatus.accepted, t.agreedMemory, agreed: true);
  } else if (flags.contains(_acceptFlag(k))) {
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
    p.checkTick = w.tick + _checkDays(w, k);
    remember(
      w,
      MemoryKind.proposal,
      t.checkMemory,
      refs: ['proposal', 'proposal:${k.name}', 'check'],
    );
    w.addLog(
      isCoreDispute(k)
          ? 'Запросили ведомость по рейсу: её принесут завтра.'
          : 'Предложение ${w.core.name} ушло на проверку.',
      LogKind.info,
    );
  }
}

void _settle(
  WorldState w,
  CoreProposalKind k,
  CoreProposal p,
  ProposalStatus status,
  String memory, {
  bool agreed = false,
}) {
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
    _ when agreed => 'Рейс остаётся. ${w.core.name} согласно с вашим решением.',
    ProposalStatus.accepted => isCoreDispute(k)
        ? 'Рейс остаётся: вы уступили ${w.core.name}.'
        : 'Сделали, как предлагал ${w.core.name}.',
    ProposalStatus.overruled => isCoreDispute(k)
        ? 'Вы настояли на закрытии рейса вопреки ${w.core.name}. Ядро это запомнило.'
        : 'Вы отменили предложение ${w.core.name} под свою ответственность. Ядро это запомнило.',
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
