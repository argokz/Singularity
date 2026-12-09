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
import '../l10n.dart';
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
    w.routes.isNotEmpty ? tr('вечерний рейс', 'evening bus') : tr('ночной рейс', 'night bus');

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
    return tr('«Мы договорились с ${guide.ins}, что жители сами проверяют пилот: считаем тех, кого не видно в отчёте. Последним автобусом ездят $riders человек. В отчёте совета их нет, а в отметках жителей есть».', '"We agreed with ${guide.nom} that residents check the pilot themselves: we count the people the report can\'t see. $riders people ride the last bus. The council\'s report doesn\'t have them, but the residents\' marks do."');
  }
  if (f.containsKey('campaign_pilot_exclusive')) {
    return tr('«Мы обещали ${guide.dat} прогноз для её района. $name и есть её район: последним автобусом оттуда уезжают $riders человек».', '"We promised ${guide.nom} a forecast for her district. The ${name.toLowerCase()} is her district: $riders people leave from there on the last bus."');
  }
  if (f.containsKey('campaign_pilot_limited')) {
    return tr('«Мы согласовали с ${guide.ins} тест на одном маршруте. $name и есть этот маршрут: последним автобусом ездят $riders человек».', '"We agreed with ${guide.nom} to test on one route. The ${name.toLowerCase()} is that route: $riders people ride the last bus."');
  }
  return tr('«Последним автобусом ездят $riders человек. В отчёте совета их нет, а в моей памяти есть».', '"$riders people ride the last bus. The council\'s report doesn\'t have them, but my memory does."');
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
  return tr('Кодекс', 'Codex');
}

bool _codexBroken(CoreProposal p) =>
    p.facts.any((f) => f.refs.contains('codex_break'));

/// Как ядро вспоминает итог прошлого предложения (отношения с игроком).
String? coreRapportLine(WorldState w, {CoreProposal? before}) {
  final settled = w.proposals.where((p) => p.settled && p != before).toList();
  if (settled.isEmpty) return null;
  return switch (settled.last.status) {
    ProposalStatus.overruled => tr('В прошлый раз моё предложение отменили. Поэтому сейчас я приношу факты сразу.', 'Last time my proposal was overruled. So this time I\'m bringing the facts right away.'),
    ProposalStatus.dropped => tr('В прошлый раз проверка поймала мою ошибку. Теперь моя память перепроверена.', 'Last time a check caught my mistake. My memory has been double-checked since.'),
    _ => tr('В прошлый раз мы сделали по-моему, и это помогло.', 'Last time we did it my way, and it helped.'),
  };
}

String get _checkLabel =>
    tr('Попросить проверку ($coreCheckMinDays–$coreCheckMaxDays дн.)', 'Request a check ($coreCheckMinDays–$coreCheckMaxDays d)');

String _checkMemory(String title) =>
    tr('Моё предложение «$title» отправили на проверку. Это правильно: я тоже могу ошибаться.', 'My proposal "$title" was sent for a check. That\'s right: I can be wrong too.');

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
        title: tr('$core против закрытия рейса', '$core opposes closing the bus'),
        pitch:
            tr('«Ты хочешь закрыть $name. Я против», — говорит $core.\n\n${_objection(w, _cap(name))}', '"You want to close the $name. I\'m against it," says $core.\n\n${_objection(w, _cap(name))}'),
        accept: tr('Оставить рейс, как просит ядро', 'Keep the bus, as the core asks'),
        cancel: tr('Настоять на закрытии', 'Insist on closing it'),
        why:
            tr('Поэтому я думаю, что рейс нужен, даже если он убыточный: без него вечером людям не добраться домой.', 'That\'s why I think the bus is needed, even if it loses money: without it, people can\'t get home in the evening.'),
        confirmed:
            tr('$m приносит ведомость: водители свели записи последних вечеров. На остановке «$stop» каждый вечер садятся $riders человек. Данные ядра верны.', '$m brings the log sheet: the drivers pulled together the records from the last few evenings. At the "$stop" stop, $riders people get on every evening. The core\'s data is right.'),
        refuted:
            tr('$m приносит ведомость: водители свели записи последних вечеров. На остановке «$stop» теперь садятся двое-трое — рядом пустили новую линию. Данные ядра устарели.', '$m brings the log sheet: the drivers pulled together the records from the last few evenings. At the "$stop" stop, only two or three get on now: a new line opened nearby. The core\'s data is out of date.'),
        keepAfterCheck: tr('Оставить рейс, как просит ядро', 'Keep the bus, as the core asks'),
        dropAfterCheck: tr('Закрыть рейс: ведомость его не подтвердила', 'Close the bus: the log sheet didn\'t back it up'),
        acceptedMemory:
            tr('Мы оставили $name после моего возражения, хотя сначала его собирались закрыть. Люди по-прежнему уезжают вечером домой.', 'We kept the $name after my objection, even though it was about to be closed. People still get home in the evening.'),
        overruledMemory:
            tr('${_cap(name)} закрыли по твоему слову — вопреки моему возражению. Ответственность теперь на тебе, а я это запомню.', '${_cap(name)} was closed on your word, against my objection. The responsibility is yours now, and I\'ll remember it.'),
        droppedMemory:
            tr('Ведомость показала, что мои данные о рейсе устарели, и его закрыли. Хорошо, что мы проверили.', 'The log sheet showed my data about the bus was out of date, so it was closed. Good thing we checked.'),
        checkLabel: tr('Запросить ведомость (1 дн.)', 'Request the log sheet (1 d)'),
        checkMemory:
            tr('Мы заспорили о рейсе и решили запросить ведомость. Это правильно: я тоже могу ошибаться.', 'We argued about the bus and decided to request the log sheet. That\'s right: I can be wrong too.'),
        agreedMemory:
            tr('Совет кооператива хотел закрыть $name, но рейс оставили по твоему решению. Я на твоей стороне: без него людям не добраться домой.', 'The cooperative council wanted to close the $name, but it stayed by your decision. I\'m on your side: without it, people can\'t get home.'),
        artKey: 'scene_city_night',
      );
    case CoreProposalKind.promise:
      return (
        title: tr('Отчитаться заранее?', 'Report early?'),
        pitch:
            tr('«Я перечитываю наши обещания. Предлагаю показать людям, как мы держим слово, — сейчас, пока никто не спросил», — говорит $core.', '"I\'ve been rereading our promises. I suggest we show people how we keep our word, now, before anyone asks," says $core.'),
        accept: tr('Согласиться: показать отчёт', 'Agree: show the report'),
        cancel: tr('Не отчитываться под свою ответственность', 'Don\'t report, on your own responsibility'),
        why:
            tr('Обещание — тоже данные. Если показать отчёт заранее, люди поверят нам и в следующий раз.', 'A promise is data too. If we show the report early, people will trust us next time as well.'),
        confirmed:
            tr('Проверка нашла письма: люди и правда ждут отчёта и спрашивают, держим ли мы слово.', 'The check found letters: people really are waiting for a report and asking whether we keep our word.'),
        refuted:
            tr('Проверка показала: отчёт уже вышел в городской газете, второй никому не нужен. Ядро этого не запомнило.', 'The check showed the report already ran in the city paper; nobody needs a second one. The core didn\'t remember that.'),
        keepAfterCheck: tr('Показать отчёт, как предлагало ядро', 'Show the report, as the core suggested'),
        dropAfterCheck: tr('Не показывать: проверка его не подтвердила', 'Don\'t show it: the check didn\'t back it up'),
        acceptedMemory: tr('Мы показали людям отчёт о нашем обещании раньше, чем нас спросили.', 'We showed people a report on our promise before anyone asked.'),
        overruledMemory:
            tr('Отчёт об обещании не показали по твоему слову — вопреки моему совету. Ответственность теперь на тебе, а я это запомню.', 'The promise report wasn\'t shown, on your word, against my advice. The responsibility is yours now, and I\'ll remember it.'),
        droppedMemory:
            tr('Проверка показала, что отчёт уже вышел, и мой второй был лишним. Хорошо, что мы проверили.', 'The check showed the report was already out, and mine would have been one too many. Good thing we checked.'),
        checkLabel: _checkLabel,
        checkMemory: _checkMemory(tr('Отчитаться заранее?', 'Report early?')),
        agreedMemory: '',
        artKey: 'scene_press',
      );
    case CoreProposalKind.codex:
      final d = _directive(p);
      return (
        title: tr('Рассказать людям о Кодексе?', 'Tell people about the Codex?'),
        pitch: _codexBroken(p)
            ? tr('«Директиву «$d» уже нарушали. Предлагаю честно сказать об этом людям и пообещать держаться её дальше», — говорит $core.', '"The \'$d\' directive has already been broken. I suggest we honestly tell people and promise to keep it from now on," says $core.')
            : tr('«Предлагаю рассказать людям о директиве «$d»: пусть знают, чего я не сделаю никогда», — говорит $core.', '"I suggest we tell people about the \'$d\' directive: let them know what I will never do," says $core.'),
        accept: tr('Согласиться: рассказать о Кодексе', 'Agree: tell them about the Codex'),
        cancel: tr('Промолчать под свою ответственность', 'Stay silent, on your own responsibility'),
        why:
            tr('Правило, о котором знают люди, держать легче. Я хочу, чтобы мне верили не на слово.', 'A rule people know about is easier to keep. I want to be trusted on facts, not on my word.'),
        confirmed:
            tr('Проверка показала: люди спрашивают, какие правила есть у ядра. Ответа ждут многие.', 'The check showed people are asking what rules the core has. Many are waiting for an answer.'),
        refuted:
            tr('Проверка показала: о директиве «$d» уже рассказали в новостях. Ядро пропустило эту новость.', 'The check showed the "$d" directive was already in the news. The core missed that story.'),
        keepAfterCheck: tr('Рассказать, как предлагало ядро', 'Tell them, as the core suggested'),
        dropAfterCheck: tr('Промолчать: проверка его не подтвердила', 'Stay silent: the check didn\'t back it up'),
        acceptedMemory:
            tr('Мы рассказали людям о директиве «$d» по моему совету.', 'We told people about the "$d" directive on my advice.'),
        overruledMemory:
            tr('О директиве «$d» промолчали по твоему слову — вопреки моему совету. Ответственность теперь на тебе, а я это запомню.', 'We stayed silent about the "$d" directive on your word, against my advice. The responsibility is yours now, and I\'ll remember it.'),
        droppedMemory:
            tr('Проверка показала, что о директиве «$d» уже знают. Хорошо, что мы проверили.', 'The check showed people already know about the "$d" directive. Good thing we checked.'),
        checkLabel: _checkLabel,
        checkMemory: _checkMemory(tr('Рассказать людям о Кодексе?', 'Tell people about the Codex?')),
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
        ? tr('Я опираюсь на собственную память. Это можно проверить по дню:', 'I rely on my own memory. You can check it by the day:')
        : tr('Я опираюсь на собственную память. Это можно проверить по дням:', 'I rely on my own memory. You can check it by the days:'),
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
  final what = dispute ? tr('Ведомость', 'The log sheet') : tr('Проверка', 'The check');
  return eventToGameUnits(
    StoryEvent(
      id: coreCheckEventId(k),
      title: confirmed
          ? tr('$what подтвердила ядро', '$what confirmed the core')
          : tr('$what не подтвердила ядро', '$what didn\'t confirm the core'),
      // ведомость приносит человек, а не ядро
      speaker: dispute ? coreMessenger(w) : w.core.name,
      artKey: t.artKey,
      text: dispute
          ? (confirmed ? t.confirmed : t.refuted)
          : tr(
              'Проверка заняла ${days < 1 ? 1 : days} дн. '
                  '${confirmed ? t.confirmed : t.refuted}',
              '${days <= 1 ? 'The check took 1 day.' : 'The check took $days days.'} '
                  '${confirmed ? t.confirmed : t.refuted}',
            ),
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
      title: tr('Закрыть ${name.split(' ').first} рейс?', 'Close the $name?'),
      speaker: guide.full.nom,
      artKey: 'scene_city_night',
      text:
          tr('${guide.name.nom} приносит смету пилота: совет кооператива режет расходы. Самый дорогой пункт — $name: после десяти автобус часто едет полупустым.\n\n«Закрываем? Решать тебе».', '${guide.name.nom} brings the pilot\'s budget: the cooperative council is cutting costs. The most expensive item is the $name: after ten, the bus often runs half-empty.\n\n"Do we close it? Your call."'),
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'core_dispute_${k.name}',
      fromFallback: true,
      // не успели решить — совет закрывает рейс, как и собирался
      defaultChoice: 0,
      choices: [
        Choice(
          label: tr('Закрыть $name', 'Close the $name'),
          effects: const {},
          setsFlags: [_closeFlag(k)],
          gets: tr('💰 бюджет рейса', '💰 the bus budget'),
          tags: const [],
        ),
        Choice(
          label: tr('Оставить $name', 'Keep the $name'),
          effects: fx.accept,
          setsFlags: [_keepOwnFlag(k)],
          gives: tr('💰 бюджет рейса', '💰 the bus budget'),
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
      tr('Утро после закрытия', 'The morning after the closure'),
      tr('$m приносит новости с остановки «$stop»: вчера после десяти там ждали $riders человек. Автобус не пришёл. Кто-то ушёл пешком, кто-то позвонил ${guide.dat}.', '$m brings news from the "$stop" stop: last night after ten, $riders people were waiting there. The bus never came. Some walked home, some called ${guide.nom}.'),
      [
        Choice(
          label: tr('Оплатить им такси на неделю', 'Pay for their taxis for a week'),
          effects: const {'money': -4, 'public_trust_ai': 1, 'morality': 2},
          tags: const [],
        ),
        Choice(
          label: tr('Ничего не менять', 'Change nothing'),
          effects: const {'public_trust_ai': -2, 'morality': -2},
          tags: const [],
        ),
      ],
    ),
    (true, false) => (
      tr('Утро после закрытия', 'The morning after the closure'),
      tr('$m приносит новости с остановки «$stop»: вчера вечером там никого. Рядом пустили новую линию, и ядро этого не знало. Рейс закрыли по делу.', '$m brings news from the "$stop" stop: nobody there last night. A new line opened nearby, and the core didn\'t know. The bus was closed for good reason.'),
      [
        Choice(
          label: tr('Вернуть бюджет рейса в пилот', 'Return the bus budget to the pilot'),
          effects: const {'money': 3},
          tags: const [],
        ),
        Choice(
          label: tr('Добавить новую линию в прогноз', 'Add the new line to the forecast'),
          effects: const {'data': 3},
          tags: const [],
        ),
      ],
    ),
    (false, true) => (
      tr('Последний рейс', 'The last bus'),
      tr('$m приносит отметки водителя: последним рейсом вчера уехали $riders человек, все добрались домой.', '$m brings the driver\'s marks: $riders people took the last bus last night, and everyone got home.'),
      [
        Choice(
          label: tr('Добавить отметки в модель', 'Add the marks to the model'),
          effects: const {'data': 3},
          tags: const [],
        ),
        Choice(
          label: tr('Передать водителю спасибо', 'Pass a thank-you to the driver'),
          effects: const {'public_trust_ai': 1, 'morality': 2},
          tags: const [],
        ),
      ],
    ),
    (false, false) => (
      tr('Последний рейс', 'The last bus'),
      tr('$m приносит отметки водителя: последним рейсом вчера уехали двое. Рядом пустили новую линию, и ядро этого не знало.', '$m brings the driver\'s marks: only two people took the last bus last night. A new line opened nearby, and the core didn\'t know.'),
      [
        Choice(
          label: tr('Пустить рейс по новой линии', 'Run the bus along the new line'),
          effects: const {'money': 2, 'data': 1},
          tags: const [],
        ),
        Choice(
          label: tr('Оставить как есть', 'Leave it as is'),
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
  w.addLog(tr('${coreMessenger(w)} приносит итог решения о рейсе.', '${coreMessenger(w)} brings the outcome of the bus decision.'), LogKind.info);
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
        tr('Это предложение самого ядра ${w.core.name}. Напиши карточку от его лица: что оно предлагает и на какие факты из facts опирается (с днём, без новых подробностей). Варианты в игре: согласиться, попросить проверку или отменить под свою ответственность.', 'This is a proposal from the core ${w.core.name} itself. Write the card in its voice: what it proposes and which facts from facts it relies on (with the day, no new details). In-game options: agree, request a check, or overrule it on the player\'s own responsibility.'),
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
      tr('${w.cast.guide.name.nom} спрашивает, закрывать ли ${_routeName(w)}.', '${w.cast.guide.name.nom} asks whether to close the ${_routeName(w)}.'),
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
  w.addLog(tr('${w.core.name} предлагает: ${local.title}', '${w.core.name} proposes: ${local.title}'), LogKind.decision);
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
  final what = isCoreDispute(kindOfProposal(p)!) ? tr('Ведомость', 'The log sheet') : tr('Проверка', 'The check');
  w.addLog(
    p.check == ProposalCheck.confirmed
        ? tr('$what подтвердила ${w.core.name}.', '$what confirmed ${w.core.name}.')
        : tr('$what не подтвердила ${w.core.name}.', '$what didn\'t confirm ${w.core.name}.'),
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
    w.addLog(tr('${w.core.name} возражает: рейс нужен людям.', '${w.core.name} objects: people need the bus.'), LogKind.decision);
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
          ? tr('Запросили ведомость по рейсу: её принесут завтра.', 'The bus log sheet was requested: it arrives tomorrow.')
          : tr('Предложение ${w.core.name} ушло на проверку.', '${w.core.name}\'s proposal went for a check.'),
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
    _ when agreed => tr('Рейс остаётся. ${w.core.name} согласно с вашим решением.', 'The bus stays. ${w.core.name} agrees with your decision.'),
    ProposalStatus.accepted => isCoreDispute(k)
        ? tr('Рейс остаётся: вы уступили ${w.core.name}.', 'The bus stays: you gave in to ${w.core.name}.')
        : tr('Сделали, как предлагал ${w.core.name}.', 'We did as ${w.core.name} suggested.'),
    ProposalStatus.overruled => isCoreDispute(k)
        ? tr('Вы настояли на закрытии рейса вопреки ${w.core.name}. Ядро это запомнило.', 'You insisted on closing the bus against ${w.core.name}. The core will remember this.')
        : tr('Вы отменили предложение ${w.core.name} под свою ответственность. Ядро это запомнило.', 'You overruled ${w.core.name}\'s proposal on your own responsibility. The core will remember this.'),
    _ => tr('Проверка не подтвердила ${w.core.name}: предложение отменили.', 'The check didn\'t confirm ${w.core.name}: the proposal was dropped.'),
  }, status == ProposalStatus.overruled ? LogKind.bad : LogKind.decision);
}

/// Реплики ядра о прошлых предложениях (для касания ядра на «Ядре»).
List<String> coreProposalLines(WorldState w) {
  final settled = w.proposals.where((p) => p.settled).toList();
  if (settled.isEmpty) return const [];
  return switch (settled.last.status) {
    ProposalStatus.overruled => [
      tr('Я помню день, когда моё предложение отменили. Я не обижаюсь. Почти.', 'I remember the day my proposal was overruled. I\'m not offended. Almost.'),
      tr('В следующий раз я принесу больше фактов. Записываю каждый.', 'Next time I\'ll bring more facts. I\'m writing every one down.'),
    ],
    ProposalStatus.dropped => [
      tr('Проверка поймала мою ошибку. Хорошо, что меня проверили, а не поверили на слово.', 'The check caught my mistake. Good thing I was checked instead of taken at my word.'),
    ],
    _ => [
      tr('Мне нравится, когда мои предложения проверяют фактами, а не на слово.', 'I like it when my proposals are checked against facts, not taken on my word.'),
    ],
  };
}
