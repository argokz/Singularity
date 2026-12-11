import '../content/countries.dart' show CastOfWorld;
import '../l10n.dart';
import '../models.dart';
import 'balance.dart';
import 'core_memory.dart' show remember;
import 'last_bus.dart';
import 'story_plan.dart' show rememberStory;

const routeSignatureHearingId = 'last_bus_signature_hearing';
const routeSignatureReportId = 'last_bus_signature_report';

const _opened = 'last_bus_signature_opened';
const _auditChecked = 'last_bus_signature_audit_checked';
const _settled = 'last_bus_signature_settled';
const _reportIssued = 'last_bus_signature_report_issued';
const routeSignatureDays = 3;

enum RouteSignatureVerdict {
  correction('last_bus_signature_correction'),
  audit('last_bus_signature_audit'),
  pilot('last_bus_signature_pilot');

  const RouteSignatureVerdict(this.flag);
  final String flag;

  static RouteSignatureVerdict? of(WorldState w) =>
      values.where((v) => w.flags.containsKey(v.flag)).firstOrNull;
}

/// Идентификатор документа не зависит от его текста и языка.
enum RouteEvidenceId { depotLog, decisionRecord, publicNotice }

typedef RouteEvidence = ({
  RouteEvidenceId id,
  int day,
  String title,
  String source,
  String text,
});

int? _dispatchDay(WorldState w) =>
    w.flags[lastBusShiftFlag] ?? w.flags[lastBusStationFlag];

bool _shiftFirst(WorldState w) => w.flags.containsKey(lastBusShiftFlag);
bool _hadReserve(WorldState w) => w.flags.containsKey(lastBusSecondFlag);

bool routeSignatureOpen(WorldState w) => w.flags.containsKey(_opened);
bool routeSignatureSettled(WorldState w) => w.flags.containsKey(_settled);
bool routeSignatureReportClosed(WorldState w) =>
    w.flags.containsKey(_reportIssued) &&
    !w.pending.any((p) => p.event.id == routeSignatureReportId);
int? routeSignatureReviewDay(WorldState w) {
  final verdict = RouteSignatureVerdict.of(w);
  return verdict == null ? null : w.flags[verdict.flag]! + routeSignatureDays;
}

String routeSignatureTitle() =>
    tr('Подпись под рейсом', 'Signed for the Night Bus');

String _operator() => tr('Сэм Рей', 'Sam Ray');

String lastBusDestination(WorldState w) => _shiftFirst(w)
    ? tr('ночная смена', 'night shift')
    : tr('пересадка на вокзале', 'station transfer');

List<RouteEvidence> routeSignatureEvidence(WorldState w) {
  final day = _dispatchDay(w);
  if (day == null) return const [];
  final shift = lastBusShiftRiders(w);
  final station = lastBusStationRiders(w);
  final byCore = w.flags.containsKey(lastBusCoreFlag);
  final reason = recordedLastBusRule(w);
  final destination = lastBusDestination(w);
  return [
    (
      id: RouteEvidenceId.depotLog,
      day: day,
      title: tr('Журнал депо', 'Depot log'),
      source: tr('Водитель вечернего рейса', 'Evening bus driver'),
      text: _shiftFirst(w)
          ? tr(
              '22:08. Со смены забрали $shift человек. На вокзале $station пассажиров пропустили последнюю электричку.',
              '22:08. Picked up $shift people from the night shift. At the station, $station passengers missed the last train.',
            )
          : tr(
              '22:08. На вокзале $station пассажиров успели на последнюю электричку. Со смены $shift человек пошли домой пешком.',
              '22:08. At the station, $station passengers made the last train. The $shift night-shift workers walked home.',
            ),
    ),
    (
      id: RouteEvidenceId.decisionRecord,
      day: day,
      title: tr('Протокол отправки', 'Dispatch record'),
      source: byCore ? w.core.name : tr('Ваша подпись', 'Your signature'),
      text: !byCore
          ? tr(
              'Вы лично распределили машину. Направление — $destination.',
              'You assigned the bus yourself. Destination: $destination.',
            )
          : reason == null
          ? tr(
              'Машину распределило ядро. Направление — $destination. Запись с исходной причиной отсутствует.',
              'The core assigned the bus. Destination: $destination. The original reason is unavailable.',
            )
          : tr(
              'Направление — $destination. Ядро сослалось на правило: «${lastBusRuleText(reason).rule}».',
              'Destination: $destination. The core cited this rule: “${lastBusRuleText(reason).rule}.”',
            ),
    ),
    (
      id: RouteEvidenceId.publicNotice,
      day: w.flags[lastBusFlag] ?? day,
      title: tr('Городское объявление', 'City notice'),
      source: tr(
        'Городская служба транспорта · ваша подпись',
        'City transit office · your signature',
      ),
      text: tr(
        'Опубликовано до поломки: «Сегодня обслуживаем ночную смену и держим пересадку». После 22:08 объявление не обновили.',
        'Posted before the breakdown: “Tonight we serve the night shift and hold the station transfer.” The notice stayed up after 22:08.',
      ),
    ),
  ];
}

StoryEvent _hearing(WorldState w) {
  final journalist = w.cast.journalist;
  final operator = _operator();
  return eventToGameUnits(
    StoryEvent(
      id: routeSignatureHearingId,
      title: routeSignatureTitle(),
      speaker: journalist.full.nom,
      text: tr(
        '${journalist.name.nom} кладёт на стол объявление с вашей подписью. «Вы пообещали оба направления. Водитель говорит, что машина была одна». '
            '$operator, дежурный по линии, спрашивает: «Что мне делать, если это случится снова?»',
        '${journalist.name.nom} sets the notice with your signature on the table. “You promised both routes. The driver says there was one bus.” '
            '$operator, the duty operator, asks: “What do I do if this happens again?”',
      ),
      artKey: 'scene_government',
      deadlineClass: DeadlineClass.normal,
      fingerprint: routeSignatureHearingId,
      aiComment: tr(
        'В журнале — один рейс. В объявлении — два. Проверим подписи?',
        'The log shows one service. The notice promises two. Shall we check the signatures?',
      ),
      fromFallback: true,
      defaultChoice: 0,
      choices: [
        Choice(
          label: tr('Исправить объявление', 'Correct the notice'),
          gives: tr(
            'часть доверия за сорванное обещание',
            'some public trust over the broken promise',
          ),
          gets: tr(
            'город публикует рейсы, которые подтверждает диспетчер',
            'the city publishes the services the dispatcher can confirm',
          ),
          effects: const {'public_trust_ai': -2},
          setsFlags: [RouteSignatureVerdict.correction.flag],
          tags: const [],
        ),
        Choice(
          label: tr(
            'Приложить журнал и запросить сутки',
            'Submit the log and ask for a day',
          ),
          gives: _hadReserve(w)
              ? tr(
                  'ресурсы на сверку журнала и оформление резерва',
                  'resources to review the log and register the reserve',
                )
              : tr(
                  'ресурсы на проверку и вторую машину',
                  'resources for the review and a second bus',
                ),
          gets: tr(
            'город отвечает за резерв: обе линии входят в расписание',
            'the city backs the reserve: both services go on the timetable',
          ),
          effects: _hadReserve(w)
              ? const {'data': -2}
              : const {'money': -4, 'data': -2},
          setsFlags: [RouteSignatureVerdict.audit.flag],
          tags: const [],
        ),
        Choice(
          label: tr(
            'Подписать пилот с правом отмены',
            'Sign a pilot with a human veto',
          ),
          gives: tr(
            'оператору право остановить автоматику, если нет двух машин',
            'the operator gets the right to stop automation if there are fewer than two buses',
          ),
          gets: _hadReserve(w)
              ? tr(
                  'ядро ведёт обе линии под контролем оператора',
                  'the core runs both services under the operator’s supervision',
                )
              : tr(
                  'без резерва действующую линию возьмёт диспетчер',
                  'without a reserve, the dispatcher takes over the running service',
                ),
          effects: const {'influence': -1},
          setsFlags: [RouteSignatureVerdict.pilot.flag],
          tags: const [],
        ),
      ],
    ),
    w.era,
  );
}

String routeSignatureStatus(WorldState w) {
  final verdict = RouteSignatureVerdict.of(w);
  if (!routeSignatureSettled(w)) {
    final day = routeSignatureReviewDay(w);
    if (day != null && w.flags.containsKey(_auditChecked)) {
      return tr(
        'Журнал сверен · резерв вступит в силу в день $day',
        'Log verified · reserve goes into effect on day $day',
      );
    }
    return day == null
        ? tr('Слушание · три документа', 'Hearing · three documents')
        : tr(
            'Решение подписано · проверка в день $day',
            'Decision signed · review on day $day',
          );
  }
  return switch (verdict) {
    RouteSignatureVerdict.correction =>
      _hadReserve(w)
          ? tr(
              'Два рейса подтверждены диспетчером',
              'Dispatcher confirms both services',
            )
          : tr(
              'Подтверждён один рейс · ${lastBusDestination(w)}',
              'One confirmed service · ${lastBusDestination(w)}',
            ),
    RouteSignatureVerdict.audit => tr(
      'Два рейса · резерв под гарантией города',
      'Two services · city-backed reserve',
    ),
    RouteSignatureVerdict.pilot =>
      _hadReserve(w)
          ? tr(
              'Два рейса · оператор может остановить ядро',
              'Two services · operator can stop the core',
            )
          : tr(
              'Пилот остановлен · рейс ведёт диспетчер',
              'Pilot paused · dispatcher runs the service',
            ),
    null => '',
  };
}

String _passengerReply(WorldState w, RouteSignatureVerdict verdict) {
  final both = _hadReserve(w) || verdict == RouteSignatureVerdict.audit;
  final passenger = both
      ? tr(
          '«Сегодня вышли обе машины. Никого не пришлось просить подождать».',
          '“Both buses ran today. Nobody was asked to wait.”',
        )
      : _shiftFirst(w)
      ? tr(
          '«Со смены нас забрали. На вокзале теперь заранее предупреждают, что пересадки нет».',
          '“The bus picked us up from work. At the station, people now get advance notice that there’s no transfer.”',
        )
      : tr(
          '«На электричку успели. У проходной расписание уже сняли — там теперь знают, что автобуса ждать не надо».',
          '“We made the train. The timetable came down at the factory gate, so people there know not to wait.”',
        );
  if (verdict != RouteSignatureVerdict.pilot) return passenger;
  final operator = _operator();
  return _hadReserve(w)
      ? tr(
          '$passenger\n\n$operator сверил две машины и разрешил ядру вести обе линии. Право отмены осталось за ним.',
          '$passenger\n\n$operator confirmed both buses and let the core run both services. He retains the veto.',
        )
      : tr(
          '$passenger\n\n$operator обнаружил, что резервной машины нет, и остановил пилот. Действующий рейс остался у диспетчера.',
          '$passenger\n\n$operator found there was no spare bus and called off the pilot. The dispatcher kept the existing service running.',
        );
}

void _queue(WorldState w, StoryEvent event) {
  w.pending.add(
    PendingDecision(
      event: event,
      minutesLeft: w.params.deadlineMinutes.toDouble(),
    ),
  );
  rememberStory(w, 'campaign', event);
}

/// После ответа пассажирам — слушание. После подписания — проверка в свой
/// день, даже если очередь занята. Карточка с откликом дождётся места.
void progressRouteSignature(WorldState w) {
  if (!w.isAlive || _dispatchDay(w) == null) return;

  if (!routeSignatureOpen(w) &&
      w.flags.containsKey(lastBusReplyFlag) &&
      w.pending.length < 3 &&
      !w.pending.any((p) => p.event.id == lastBusReplyId)) {
    w.flags[_opened] = w.tick;
    _queue(w, _hearing(w));
  }

  final verdict = RouteSignatureVerdict.of(w);
  final reviewDay = routeSignatureReviewDay(w);
  if (verdict == null || reviewDay == null) return;
  if (verdict == RouteSignatureVerdict.audit &&
      !w.flags.containsKey(_auditChecked) &&
      w.tick > w.flags[verdict.flag]!) {
    w.flags[_auditChecked] = w.tick;
    w.addLog(
      tr(
        'Город сверил журнал депо и оформил резерв.',
        'The city verified the depot log and registered the reserve.',
      ),
      LogKind.good,
    );
  }
  if (w.tick < reviewDay) return;

  if (!routeSignatureSettled(w)) {
    w.flags[_settled] = reviewDay;
    final region = w.regions.firstOrNull;
    switch (verdict) {
      case RouteSignatureVerdict.correction:
        w.globals.add('public_trust_ai', 1);
      case RouteSignatureVerdict.audit:
        ensureLastBusRoute(w, toShift: true);
        ensureLastBusRoute(w, toShift: false);
        if (region != null) {
          region.stance = clampD(region.stance + 4, -100, 100);
        }
      case RouteSignatureVerdict.pilot:
        if (region != null) region.trace = clampD(region.trace - 3, 0, 100);
    }
    final outcome = routeSignatureStatus(w);
    w.addLog('${routeSignatureTitle()} · $outcome', LogKind.echo);
    remember(
      w,
      MemoryKind.decision,
      outcome,
      refs: const [routeSignatureReportId],
    );
  }

  if (w.flags.containsKey(_reportIssued) || w.pending.length >= 3) return;
  w.flags[_reportIssued] = w.tick;
  _queue(
    w,
    StoryEvent(
      id: routeSignatureReportId,
      title: routeSignatureStatus(w),
      text: _passengerReply(w, verdict),
      speaker: tr('Пассажиры вечерней линии', 'Evening-route passengers'),
      artKey: 'scene_city_night',
      deadlineClass: DeadlineClass.normal,
      choices: [
        Choice(
          label: tr('Закрыть дело', 'Close the case'),
          effects: const {},
          tags: const [],
        ),
      ],
      fingerprint: routeSignatureReportId,
      aiComment: tr(
        'Записал, кто теперь отвечает за расписание.',
        'I recorded who is responsible for the timetable now.',
      ),
      defaultChoice: 0,
      fromFallback: true,
    ),
  );
}
