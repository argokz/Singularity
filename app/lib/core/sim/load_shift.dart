import '../activities/load_shift.dart';
import '../l10n.dart';
import '../models.dart';
import 'balance.dart';
import 'core_memory.dart' show rememberPuzzle;
import 'last_bus.dart' show lastBusSecondFlag;
import 'route_signature.dart';
import 'story_plan.dart' show rememberStory;

const loadShiftEventId = 'load_shift';
const _issued = 'load_shift_issued';
const _finished = 'load_shift_finished';

String loadShiftTitle() => tr('Смена под нагрузкой', 'Shift Under Load');

/// Минимумы заданы договором. Даже спасённый заранее второй автобус
/// увеличивает расход депо: два обещанных рейса требуют двух выходов.
enum LoadShiftContract {
  oneRoute(
    LoadShiftPuzzle(regular: (depot: 3, link: 3), surge: (depot: 5, link: 4)),
  ),
  twoRoutes(
    LoadShiftPuzzle(regular: (depot: 4, link: 3), surge: (depot: 6, link: 4)),
  ),
  cityReserve(
    LoadShiftPuzzle(
      regular: (depot: 5, link: 2),
      surge: (depot: 7, link: 3),
      cityReserve: 2,
    ),
  ),
  supervised(
    LoadShiftPuzzle(regular: (depot: 4, link: 3), surge: (depot: 5, link: 5)),
  ),
  manual(
    LoadShiftPuzzle(regular: (depot: 3, link: 4), surge: (depot: 4, link: 6)),
  );

  const LoadShiftContract(this.puzzle);
  final LoadShiftPuzzle puzzle;

  static LoadShiftContract? of(WorldState w) {
    if (!routeSignatureSettled(w)) return null;
    final hasSpare = w.flags.containsKey(lastBusSecondFlag);
    return switch (RouteSignatureVerdict.of(w)) {
      RouteSignatureVerdict.correction => hasSpare ? twoRoutes : oneRoute,
      RouteSignatureVerdict.audit => cityReserve,
      RouteSignatureVerdict.pilot => hasSpare ? supervised : manual,
      null => null,
    };
  }

  String get brief => switch (this) {
    oneRoute => tr(
      'После слушания подтверждён один рейс. У депо меньше обязательств.',
      'One service was confirmed at the hearing. The depot has less to cover.',
    ),
    twoRoutes => tr(
      'После слушания подтверждены оба рейса. Депо нужно больше мощности.',
      'Both services were confirmed at the hearing. The depot needs more power.',
    ),
    cityReserve => tr(
      'Город выделил 2 единицы резерва. Взамен депо обязано вывести обе машины.',
      'The city supplied 2 reserve units. In return, the depot must run both buses.',
    ),
    supervised => tr(
      'Ядро ведёт оба рейса. Сэм требует непрерывной связи на пике.',
      'The core runs both services. Sam requires an uninterrupted link at surge.',
    ),
    manual => tr(
      'Пилот остановлен на слушании. Диспетчеру нужна дополнительная связь для ручной работы.',
      'The hearing halted the pilot. The dispatcher needs more link capacity to work by hand.',
    ),
  };
}

bool loadShiftOffered(WorldState w) => w.flags.containsKey(_issued);
bool loadShiftFinished(WorldState w) => w.flags.containsKey(_finished);
int? loadShiftFinishedDay(WorldState w) => w.flags[_finished];

/// Сообщение о смене можно отложить. Досье на карте остаётся точкой входа,
/// а ход заканчивается только после подтверждения раскладки.
void deliverLoadShift(WorldState w) {
  if (!w.isAlive ||
      loadShiftOffered(w) ||
      !routeSignatureReportClosed(w) ||
      w.pending.length >= 3) {
    return;
  }
  final contract = LoadShiftContract.of(w);
  final review = routeSignatureReviewDay(w);
  if (contract == null || review == null || w.tick <= review) return;
  w.flags[_issued] = w.tick;
  final event = StoryEvent(
    id: loadShiftEventId,
    title: loadShiftTitle(),
    speaker: tr('Сэм Рей', 'Sam Ray'),
    text: tr(
      '«Через два хода придёт пик. У депо и связи один источник питания, а ядру нужна мощность для обучения. Соберёшь план смены?»\n\n${contract.brief}',
      '“The surge hits in two turns. The depot and the link share a power supply, and the core needs power to train. Will you make a shift plan?”\n\n${contract.brief}',
    ),
    artKey: 'scene_city_night',
    deadlineClass: DeadlineClass.normal,
    fingerprint: loadShiftEventId,
    aiComment: tr(
      'Я покажу, сколько нужно каждой службе.',
      'I’ll show how much each service needs.',
    ),
    fromFallback: true,
    defaultChoice: 0,
    choices: [
      Choice(
        label: tr('Отложить до карты', 'Open from the map later'),
        gets: tr(
          'задание останется в досье рейса',
          'the task stays in the route dossier',
        ),
        effects: const {},
        tags: const [],
      ),
    ],
  );
  w.pending.add(
    PendingDecision(
      event: event,
      minutesLeft: w.params.deadlineMinutes.toDouble(),
    ),
  );
  rememberStory(w, 'campaign', event);
}

int? loadShiftRecoveryUntil(WorldState w, LoadShiftProgress progress) {
  final finished = w.flags[_finished];
  if (finished == null || progress.servicesHeld) return null;
  final until = finished + progress.repairDays;
  return w.tick < until ? until : null;
}

/// Иконка и досье на карте показывают и итог, и срок восстановления.
String loadShiftMapStatus(WorldState w) {
  final contract = LoadShiftContract.of(w);
  if (contract == null) return '';
  final p = contract.puzzle.progress(w.loadShiftOrders);
  if (!p.finished) {
    final done = p.turn;
    return done == 0
        ? tr('План смены ждёт вас', 'The shift plan is waiting')
        : tr(
            'Смена · подтверждено $done/$loadShiftTurns',
            'Shift · $done/$loadShiftTurns turns confirmed',
          );
  }
  if (p.servicesHeld) {
    return tr(
      'Депо и связь выдержали пик',
      'Depot and link held through the surge',
    );
  }
  final until = loadShiftRecoveryUntil(w, p);
  if (until == null) {
    return tr(
      'После смены службы восстановлены',
      'Services have recovered after the shift',
    );
  }
  return tr('Восстановление до дня $until', 'Recovery until day $until');
}

List<String> loadShiftResultLines(
  LoadShiftContract contract,
  LoadShiftProgress p,
) => [
  if (p.depotMisses > 0)
    tr(
      'Депо задержало отправку · ходов: ${p.depotMisses}',
      'Depot departures delayed · turns: ${p.depotMisses}',
    ),
  if (p.linkMisses > 0)
    contract == LoadShiftContract.supervised
        ? tr(
            'Сэм переводил рейс в ручной режим · ходов: ${p.linkMisses}',
            'Sam switched the service to manual · turns: ${p.linkMisses}',
          )
        : tr(
            'Связь прерывалась · ходов: ${p.linkMisses}',
            'Link interruptions · turns: ${p.linkMisses}',
          ),
  if (p.repairCost > 0)
    tr(
      'Восстановление · ${p.repairCost} кр.',
      'Recovery · ${p.repairCost} cr.',
    ),
  if (p.trainingDone)
    tr(
      'Обучение завершено · данные +$loadShiftTrainingReward',
      'Training complete · data +$loadShiftTrainingReward',
    )
  else
    tr('Обучение отложено', 'Training deferred'),
  if (p.exportPaused)
    tr(
      'Экспорт отчётов отложен · данные −$loadShiftModuleCost',
      'Report export paused · data −$loadShiftModuleCost',
    ),
];

/// Применяет только подтверждённый ход. После последнего сохраняет
/// состояние служб и начисляет итог один раз.
String? submitLoadShiftOrder(WorldState w, int turn, LoadShiftOrder order) {
  final contract = LoadShiftContract.of(w);
  if (!w.isAlive ||
      contract == null ||
      !loadShiftOffered(w) ||
      loadShiftFinished(w)) {
    return tr('Смена недоступна.', 'The shift is unavailable.');
  }
  final puzzle = contract.puzzle;
  final before = puzzle.progress(w.loadShiftOrders);
  if (before.turn != turn || !puzzle.accepts(before, order)) {
    return tr(
      'Проверьте ход и доступную мощность.',
      'Check the turn and available power.',
    );
  }
  if (order.pauseExport && w.res.data < loadShiftModuleCost) {
    return tr(
      'Для паузы экспорта нужно $loadShiftModuleCost данных.',
      'Pausing export requires $loadShiftModuleCost data.',
    );
  }

  w.loadShiftOrders.add(order);
  final after = puzzle.progress(w.loadShiftOrders);
  if (!after.finished) return null;

  w.flags[_finished] = w.tick;
  w.pending.removeWhere((p) => p.event.id == loadShiftEventId);
  applyEffects(w, {
    'money': -after.repairCost.toDouble(),
    'data': after.dataDelta.toDouble(),
    'public_trust_ai': after.servicesHeld ? 2 : -after.linkMisses.toDouble(),
  });
  final region = w.regions.firstOrNull;
  if (after.depotMisses > 0 && region != null) {
    region.stance = clampD(region.stance - 2 * after.depotMisses, -100, 100);
  }
  final status = loadShiftMapStatus(w);
  w.addLog(
    '${loadShiftTitle()} · $status',
    after.servicesHeld ? LogKind.good : LogKind.bad,
  );
  rememberPuzzle(
    w,
    '$status. ${loadShiftResultLines(contract, after).join('. ')}.',
    loadShiftEventId,
  );
  return null;
}
