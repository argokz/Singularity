/// «Дело агента» (эпизод ночного рейса 2): первый нанятый агент возвращается
/// с первого удачного задания и приносит две несовпадающие ведомости.
/// «Сшивка журнала» (та же [StripPuzzle], лёгкая) восстанавливает порядок
/// остановок — и становится видно, какую остановку потеряли в отчёте.
///
/// Нашли остановку — в родном городе появляется вечерний рейс (на карте),
/// город доверяет чуть больше. Приняли отчёт как есть — город экономит,
/// но через несколько дней на слушания приходит водитель.
library;

import '../content/campaign.dart' show campaignFlag;
import '../content/world_content.dart' show driverNamesFor;
import '../content/countries.dart';
import '../l10n.dart';
import '../models.dart';
import '../rng.dart';
import '../sim/ai_mind.dart' show fixAiIdea;
import '../sim/balance.dart';
import '../sim/core_memory.dart';
import '../sim/story_plan.dart' show rememberStory;
import 'training_puzzles.dart';

const routeCaseEventId = 'campaign_case_sheets';
const routeHearingEventId = 'campaign_case_hearing';

/// Флаги итога (с префиксом `campaign_`: рассказчик видит их в сводке).
const routeCaseFoundFlag = 'campaign_route_case_found';
const routeCaseAcceptedFlag = 'campaign_route_case_accepted';
const routeHearingRestoredFlag = 'campaign_route_case_restored';
const routeHearingKeptFlag = 'campaign_route_case_kept';

/// Первый нанятый агент уже возвращался с удачного задания.
const routeFirstWinFlag = 'route_case_first_win';

/// Награда за найденную остановку: 🛡 маскировка, 🤝 доверие к ИИ и
/// отношение властей родного региона.
const routeCaseMask = 3.0;
const routeCaseTrust = 2.0;
const routeCaseStance = 6.0;

/// Через сколько дней после принятого отчёта приходит водитель.
const routeHearingMinDays = 3;
const routeHearingMaxDays = 5;

// Соли отдельных генераторов: основной ГСЧ мира дело не трогает.
const _logSalt = 0x51a7e3d9;
const _puzzleSalt = 0x2c1b3c6d;
const _driverSalt = 0x7d2f9a41;

List<String> get _stopPool => [
  tr('Парк', 'Park'),
  tr('Рынок', 'Market'),
  tr('Вокзал', 'Station'),
  tr('Школа', 'School'),
  tr('Библиотека', 'Library'),
  tr('Больница', 'Hospital'),
  tr('Стадион', 'Stadium'),
  tr('Почта', 'Post Office'),
  tr('Мост', 'Bridge'),
  tr('Цирк', 'Circus'),
];
String get _lastStop => tr('Депо', 'Depot');

/// Журнал вечернего рейса: остановки по времени. Одной из них
/// ([missing]) нет в отчёте диспетчера.
class RouteCaseLog {
  final List<String> stops;

  /// Минуты от полуночи для каждой остановки (по возрастанию).
  final List<int> minutes;
  final int missing;

  RouteCaseLog._(this.stops, this.minutes, this.missing);

  int get count => stops.length;
  String get missingStop => stops[missing];

  factory RouteCaseLog.forSeed(int seed, int hardness) {
    final count = StripPuzzle.stripsFor(hardness.clamp(0, 1));
    final rng = Rng(seed ^ _logSalt);
    final stops = [...rng.shuffled(_stopPool).take(count - 1), _lastStop];
    var at = 21 * 60 + rng.range(25, 35);
    final minutes = <int>[];
    for (var i = 0; i < count; i++) {
      minutes.add(at);
      at += rng.range(4, 8);
    }
    // пропала остановка из середины: первую и депо помнят все
    final missing = rng.range(1, count - 2);
    return RouteCaseLog._(stops, minutes, missing);
  }

  factory RouteCaseLog.of(WorldState w, RouteCase c) =>
      RouteCaseLog.forSeed(w.seed, c.hardness);

  String time(int index) {
    final m = minutes[index];
    return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';
  }

  /// Что записал диспетчер: все остановки, кроме потерянной.
  List<String> get report => [
    for (var i = 0; i < count; i++)
      if (i != missing) stops[i],
  ];

  bool accepts(List<int> order, int picked) =>
      order.length == count &&
      [for (var i = 0; i < count; i++) order[i] == i].every((x) => x) &&
      picked == missing;
}

/// Перемешанный журнал для «Сшивки» (у каждой партии свой).
StripPuzzle routeCasePuzzle(WorldState w, RouteCase c) =>
    StripPuzzle.generate(Rng(w.seed ^ _puzzleSalt), c.hardness);

/// Родной регион и город (штаб партии).
Region? _home(WorldState w) => w.regions.isEmpty ? null : w.regions.first;
String _city(WorldState w) =>
    w.startCity.isNotEmpty ? w.startCity : (_home(w)?.name ?? tr('Родной город', 'Home city'));

/// «в городе Алматы» (без города из старого сохранения — «в родном городе»).
String _inCity(WorldState w) =>
    w.startCity.isNotEmpty ? tr('в городе ${w.startCity}', 'in ${w.startCity}') : tr('в родном городе', 'in your home city');

String _cap(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// Первый нанятый агент вернулся с первого удачного задания: открыть дело.
/// Вызывается до начисления опыта за это задание. Срабатывает один раз
/// за партию и только в начале кампании (гараж и стартап).
bool maybeOpenRouteCase(WorldState w, Agent a) {
  if (w.agents.isEmpty ||
      w.agents.first.id != a.id ||
      w.flags.containsKey(routeFirstWinFlag)) {
    return false;
  }
  // Первая удача первого агента — отмечаем её, даже если дело не откроется
  // (не кампания, поздняя эпоха): вторая удача дела уже не приносит.
  // Уровень с обучения или вызволения удачей не считается; опыт растёт
  // только за удачные задания, поэтому `xp != 0` ловит старые сохранения.
  w.flags[routeFirstWinFlag] = w.tick;
  if (w.routeCase != null ||
      !w.isAlive ||
      !w.flags.containsKey(campaignFlag) ||
      w.era.index > Era.startup.index ||
      a.xp != 0) {
    return false;
  }
  final hardness = w.era.index.clamp(0, 1);
  final log = RouteCaseLog.forSeed(w.seed, hardness);
  final c = RouteCase(
    agentId: a.id,
    agentName: a.name,
    agentGender: a.gender,
    openedTick: w.tick,
    hardness: hardness,
    missingStop: log.missingStop,
  );
  w.routeCase = c;
  final card = routeCaseCard(w, c);
  if (!w.pending.any((p) => p.event.id == card.id)) {
    // не «созревшее» событие мира: счётчик eventsDue не трогаем
    w.pending.add(
      PendingDecision(
        event: card,
        minutesLeft: w.params.deadlineMinutes.toDouble(),
      ),
    );
    fixAiIdea(w, card);
  }
  w.addLog(
    tr('${a.name} ${g(a.gender, 'принёс', 'принесла')} с задания две '
      'несовпадающие ведомости ночного рейса.',
      '${a.name} came back from the mission with two night bus log sheets that don\'t match.',
    ),
    LogKind.decision,
  );
  return true;
}

/// Карточка дела: «Сшивка журнала» открывается кнопкой на карточке,
/// а единственный вариант — принять отчёт как есть.
StoryEvent routeCaseCard(WorldState w, RouteCase c) {
  final name = c.agentName;
  final gender = c.agentGender;
  return eventToGameUnits(
    StoryEvent(
      id: routeCaseEventId,
      title: tr('Две несовпадающие ведомости', 'Two log sheets that don\'t match'),
      speaker: name,
      artKey: 'scene_city_night',
      text:
          tr('$name ${g(gender, 'вернулся', 'вернулась')} с первого удачного задания и '
            '${g(gender, 'принёс', 'принесла')} две ведомости вечернего рейса. '
            'У водителя остановок больше, чем в отчёте диспетчера, а журнал '
            'рейса порвался на полоски.\n\n'
            '«Сошьём журнал по времени — и сразу увидим, какую остановку '
            'потеряли», — говорит $name. Город готов принять отчёт как есть: '
            'так дешевле.',
            '$name came back from the first successful mission with two log sheets '
            'for the evening bus. The driver lists more stops than the dispatcher\'s report, '
            'and the bus log is torn into strips.\n\n'
            '"Let\'s stitch the log back together by time, and we\'ll see which stop got '
            'lost," says $name. The city is ready to accept the report as is: '
            'it\'s cheaper.',
          ),
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'campaign_route_case',
      fromFallback: true,
      defaultChoice: 0,
      choices: [
        Choice(
          label: tr('Принять отчёт как есть', 'Accept the report as is'),
          effects: {'money': 6},
          setsFlags: [routeCaseAcceptedFlag],
        ),
      ],
    ),
    w.era,
  );
}

/// Дело ждёт решения: журнал ещё можно сшить.
bool routeCaseOpen(WorldState w) =>
    w.routeCase?.status == RouteCaseStatus.open &&
    w.pending.any((p) => p.event.id == routeCaseEventId);

/// «Сшивка» решена: [order] — порядок полос, [picked] — позиция остановки,
/// которой нет в отчёте. Возвращает причину отказа или null.
String? solveRouteCase(WorldState w, List<int> order, int picked) {
  final c = w.routeCase;
  if (!w.isAlive || c == null || !routeCaseOpen(w)) {
    return tr('Дело о ведомостях уже закрыто.', 'The log sheet case is already closed.');
  }
  if (w.locked.containsKey(routeCaseEventId)) {
    return tr('Решение по ведомостям уже принято.', 'The log sheet decision has already been made.');
  }
  final log = RouteCaseLog.of(w, c);
  if (order.length != log.count ||
      ![for (var i = 0; i < log.count; i++) order[i] == i].every((x) => x)) {
    return tr('Сначала разложите журнал по времени.', 'First put the log in order by time.');
  }
  if (picked != log.missing) {
    return tr('Эта остановка в отчёте есть. Найдите ту, которой там нет.', 'This stop is in the report. Find the one that isn\'t.');
  }
  w.pending.removeWhere((p) => p.event.id == routeCaseEventId);
  c.status = RouteCaseStatus.found;
  c.resolvedTick = w.tick;
  w.flags[routeCaseFoundFlag] = w.tick;
  w.res.mask += routeCaseMask;
  w.globals.add('public_trust_ai', routeCaseTrust);
  final home = _home(w);
  if (home != null) {
    home.stance = clampD(home.stance + routeCaseStance, -100, 100);
    _addEveningRoute(w, home);
  }
  w.res.normalize();
  remember(
    w,
    MemoryKind.agent,
    tr('${c.agentName} ${g(c.agentGender, 'сшил', 'сшила')} журнал вечернего '
      'рейса: на остановке «${log.missingStop}» люди садились каждый вечер. '
      'Этих посадок не было в моих данных.',
      '${c.agentName} stitched the evening bus log: people boarded at the '
      '"${log.missingStop}" stop every evening. Those boardings were not in my data.',
    ),
    refs: _caseRefs(c),
    pinned: true,
  );
  w.addLog(
    tr('${c.agentName}: журнал сшит, нашлась остановка «${log.missingStop}». ${_cap(_inCity(w))} пустили вечерний рейс — он теперь на карте. 🛡 +${routeCaseMask.round()}, доверие города растёт.', '${c.agentName}: the log is stitched, and the missing stop is "${log.missingStop}". An evening bus now runs ${_inCity(w)}, and it\'s on the map. 🛡 +${routeCaseMask.round()}, the city trusts you more.'),
    LogKind.good,
  );
  return null;
}

/// Метки фактов дела для памяти ядра.
List<String> _caseRefs(RouteCase c) => [
  'agent',
  'route',
  'route_case',
  'agent:${c.agentId}',
  if (c.missingStop.isNotEmpty) 'stop:${c.missingStop}',
];

void _addEveningRoute(WorldState w, Region home) {
  if (w.routes.any((r) => r.regionId == home.id)) return;
  w.routes.add(
    CityRoute(
      regionId: home.id,
      title: eveningRouteTitle(w),
      sinceTick: w.tick,
    ),
  );
}

/// Подпись маршрута на карте.
String eveningRouteTitle(WorldState w) => tr('Вечерний рейс · ${_city(w)}', 'Evening bus · ${_city(w)}');

/// Решение по карточкам дела (вызывается из `resolveDecision`).
void recordRouteCaseDecision(WorldState w, StoryEvent e, Choice choice) {
  final c = w.routeCase;
  if (c == null) return;
  if (e.id == routeCaseEventId &&
      choice.setsFlags.contains(routeCaseAcceptedFlag) &&
      c.status == RouteCaseStatus.open) {
    c.status = RouteCaseStatus.accepted;
    c.resolvedTick = w.tick;
    // свой генератор: основной ГСЧ мира не сдвигается
    final rng = Rng(w.seed ^ _driverSalt ^ w.tick);
    c.driverGender = rng.chance(0.5) ? Gender.f : Gender.m;
    final taken = {
      for (final a in w.agents) a.name,
      for (final m in w.cast.all) m.full.nom,
    };
    final pool = driverNamesFor(w.country, c.driverGender);
    final free = pool.where((n) => !taken.contains(n)).toList();
    c.driverName = rng.pick(free.isEmpty ? pool : free);
    c.hearingTick =
        w.tick + rng.range(routeHearingMinDays, routeHearingMaxDays);
    w.addLog(
      tr('Город сэкономил на вечернем рейсе: ведомость ушла в архив как есть.', 'The city saved money on the evening bus: the log sheet went to the archive as is.'),
      LogKind.info,
    );
    remember(
      w,
      MemoryKind.agent,
      tr('Город принял отчёт о вечернем рейсе как есть. Проверки не было — чего в нём не хватает, неизвестно.', 'The city accepted the evening bus report as is. Nobody checked it, so what\'s missing from it is unknown.'),
      refs: ['agent', 'route_case', 'agent:${c.agentId}'],
    );
    return;
  }
  if (e.id == routeHearingEventId) {
    final saw = tr('Водитель ${c.driverName} ${g(c.driverGender, 'показал', 'показала')} '
      'вечерние посадки на остановке «${c.missingStop}». Их не было в моих '
      'данных',
      'Driver ${c.driverName} showed the evening boardings at the '
      '"${c.missingStop}" stop. They were not in my data',
    );
    if (choice.setsFlags.contains(routeHearingRestoredFlag)) {
      remember(
        w,
        MemoryKind.agent,
        tr('$saw — остановку вернули.', '$saw. The stop was brought back.'),
        refs: _caseRefs(c),
        pinned: true,
      );
      c.hearing = RouteHearing.restored;
      final home = _home(w);
      if (home != null) _addEveningRoute(w, home);
      w.addLog(
        tr('Остановку «${c.missingStop}» вернули в расписание. Вечерний рейс появился на карте.', 'The "${c.missingStop}" stop is back on the schedule. The evening bus has appeared on the map.'),
        LogKind.good,
      );
    } else if (choice.setsFlags.contains(routeHearingKeptFlag)) {
      c.hearing = RouteHearing.kept;
      // остановку не вернули: о маршруте ядру предложить нечего
      remember(
        w,
        MemoryKind.agent,
        tr('$saw, но остановку так и не вернули.', '$saw, but the stop was never brought back.'),
        refs: [
          for (final r in _caseRefs(c))
            if (r != 'route') r,
        ],
        pinned: true,
      );
    }
  }
}

/// Пора звать водителя на слушания (карточку выдаёт контроллер или бот).
bool routeHearingDue(WorldState w) {
  final c = w.routeCase;
  return w.isAlive &&
      c != null &&
      c.status == RouteCaseStatus.accepted &&
      c.hearingTick > 0 &&
      !c.hearingDelivered &&
      w.tick >= c.hearingTick;
}

/// Как зовут водителя на карточке.
String routeDriverSpeaker(RouteCase c) => tr('Водитель ${c.driverName}', 'Driver ${c.driverName}');

/// Запасная (авторская) карточка слушаний — работает без сети.
StoryEvent localRouteHearing(WorldState w) {
  final c = w.routeCase!;
  final d = c.driverGender;
  return eventToGameUnits(
    StoryEvent(
      id: routeHearingEventId,
      title: tr('На слушания приходит водитель', 'A driver comes to the hearing'),
      speaker: routeDriverSpeaker(c),
      artKey: 'scene_government',
      text:
          tr('На городские слушания ${g(d, 'пришёл', 'пришла')} водитель '
            'вечернего рейса ${c.driverName}. «В вашем отчёте нет остановки '
            '«${c.missingStop}». А люди там ждали автобус каждый вечер!»\n\n'
            '${c.agentName} узнаёт ведомость: ту самую, которую город принял '
            'как есть. Что ответишь?',
            '${c.driverName}, the evening bus driver, came to the city hearing. '
            '"Your report is missing the ${c.missingStop} stop. '
            'And people waited for the bus there every evening!"\n\n'
            '${c.agentName} recognizes the log sheet: the very one the city accepted '
            'as is. What will you say?',
          ),
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'campaign_route_hearing',
      fromFallback: true,
      defaultChoice: 1,
      choices: [
        Choice(
          label: tr('Вернуть остановку и извиниться', 'Bring the stop back and apologize'),
          effects: {
            'money': -5,
            'public_trust_ai': 3,
            'influence': 3,
            'morality': 6,
          },
          setsFlags: [routeHearingRestoredFlag],
        ),
        Choice(
          label: tr('Оставить отчёт: экономия важнее', 'Keep the report: savings matter more'),
          effects: {'influence': -4, 'suspicion': 4, 'morality': -6},
          setsFlags: [routeHearingKeptFlag],
          hiddenConsequence:
              tr('${c.driverName} ${g(d, 'рассказал', 'рассказала')} '
                'о пропавшей остановке в городской газете.',
                '${c.driverName} told the city newspaper about the missing stop.',
              ),
          delayedEffects: {'public_trust_ai': -2},
        ),
      ],
    ),
    w.era,
  );
}

/// Что рассказать рассказчику о слушаниях (focus карточки).
Map<String, Object?> routeHearingFocus(WorldState w) {
  final c = w.routeCase!;
  return {
    'region': _home(w)?.name ?? '',
    'city': _city(w),
    'hero': routeDriverSpeaker(c),
    'hero_gender': c.driverGender.name,
    'agent': c.agentName,
    'agent_gender': c.agentGender.name,
    'missing_stop': c.missingStop,
    'situation':
        tr('Город принял отчёт о вечернем рейсе как есть, и остановка «${c.missingStop}» пропала из расписания. Водитель рейса пришёл на городские слушания: люди ждали там автобус. Выбор: вернуть остановку и извиниться или оставить отчёт ради экономии.', 'The city accepted the evening bus report as is, and the "${c.missingStop}" stop vanished from the schedule. The bus driver came to the city hearing: people used to wait for the bus there. The choice: bring the stop back and apologize, or keep the report to save money.'),
  };
}

/// Выдать карточку слушаний: [narrated] — текст от рассказчика (или null —
/// авторский). Герой, варианты и последствия всегда свои. Один раз.
void deliverRouteHearing(WorldState w, {StoryEvent? narrated}) {
  if (!routeHearingDue(w)) return;
  w.routeCase!.hearingDelivered = true;
  final local = localRouteHearing(w);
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
          aiComment: narrated?.aiComment ?? '',
        );
  if (w.pending.any((p) => p.event.id == e.id)) return;
  w.pending.add(
    PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()),
  );
  fixAiIdea(w, e);
  rememberStory(w, 'region', e);
}

/// Одна фраза о деле для памяти ядра (null — дела ещё не было).
String? routeCaseMemory(WorldState w) {
  final c = w.routeCase;
  if (c == null) return null;
  final brought = tr('${c.agentName} ${g(c.agentGender, 'принёс', 'принесла')} '
    'две ведомости вечернего рейса',
    '${c.agentName} brought two evening bus log sheets',
  );
  final driver = c.driverName;
  final d = c.driverGender;
  return switch (c.status) {
    RouteCaseStatus.open => tr('$brought. Журнал ещё не сшит.', '$brought. The log isn\'t stitched yet.'),
    RouteCaseStatus.found =>
      tr('$brought. Журнал сшили и нашли остановку «${c.missingStop}» — ${_inCity(w)} пустили вечерний рейс.', '$brought. The log was stitched and the "${c.missingStop}" stop was found: an evening bus now runs ${_inCity(w)}.'),
    RouteCaseStatus.accepted => switch (c.hearing) {
      RouteHearing.restored =>
        tr('$brought, но отчёт приняли как есть. Водитель $driver '
              '${g(d, 'пришёл', 'пришла')} на слушания, и остановку '
              '«${c.missingStop}» вернули.',
          '$brought, but the report was accepted as is. Driver $driver '
              'came to the hearing, and the "${c.missingStop}" stop was brought back.',
        ),
      RouteHearing.kept =>
        tr('$brought, но отчёт приняли как есть. Водитель $driver '
              '${g(d, 'пришёл', 'пришла')} на слушания, а остановку '
              '«${c.missingStop}» так и не вернули.',
          '$brought, but the report was accepted as is. Driver $driver '
              'came to the hearing, but the "${c.missingStop}" stop was never brought back.',
        ),
      RouteHearing.none =>
        tr('$brought, но отчёт приняли как есть: остановка «${c.missingStop}» пропала из расписания.', '$brought, but the report was accepted as is: the "${c.missingStop}" stop vanished from the schedule.'),
    },
  };
}
