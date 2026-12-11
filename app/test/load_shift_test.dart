import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/activities/load_shift.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/last_bus.dart';
import 'package:voskhod/core/sim/load_shift.dart';
import 'package:voskhod/core/sim/route_signature.dart';
import 'package:voskhod/core/sim/world_tick.dart';

import 'route_signature_test.dart' show nightBus, restore;

WorldState afterHearing(RouteSignatureVerdict verdict, {required bool spare}) {
  final w = nightBus(toShift: false, byCore: true);
  resolveDecision(w, lastBusReplyId, spare ? 1 : 0);
  resolveDecision(w, routeSignatureHearingId, verdict.index);
  for (var day = 0; day < routeSignatureDays; day++) {
    advanceTick(w);
  }
  return w;
}

WorldState startShift(RouteSignatureVerdict verdict, {required bool spare}) {
  final w = afterHearing(verdict, spare: spare);
  resolveDecision(w, routeSignatureReportId, 0);
  advanceTick(w);
  deliverLoadShift(w);
  return w;
}

void main() {
  test('смена ждёт ответа пассажиров и следующего дня, закрытие карточки не закрывает досье', () {
    final w = afterHearing(RouteSignatureVerdict.audit, spare: false);
    advanceTick(w);
    deliverLoadShift(w);
    expect(loadShiftOffered(w), isFalse);
    resolveDecision(w, routeSignatureReportId, 0);
    advanceTick(w);
    deliverLoadShift(w);
    final announcement = w.pending.singleWhere(
      (p) => p.event.id == loadShiftEventId,
    );
    expect(aiOwnChoiceFits(announcement.event), isFalse);
    expect(loadShiftOffered(w), isTrue);
    resolveDecision(w, loadShiftEventId, 0, timedOut: true);
    deliverLoadShift(w);
    expect(w.pending.where((p) => p.event.id == loadShiftEventId), isEmpty);
    expect(
      submitLoadShiftOrder(w, 0, const LoadShiftOrder(depot: 5, link: 2)),
      isNull,
    );
  });

  for (final (verdict, spare, expected) in [
    (RouteSignatureVerdict.correction, false, LoadShiftContract.oneRoute),
    (RouteSignatureVerdict.correction, true, LoadShiftContract.twoRoutes),
    (RouteSignatureVerdict.audit, false, LoadShiftContract.cityReserve),
    (RouteSignatureVerdict.audit, true, LoadShiftContract.cityReserve),
    (RouteSignatureVerdict.pilot, false, LoadShiftContract.manual),
    (RouteSignatureVerdict.pilot, true, LoadShiftContract.supervised),
  ]) {
    group('${verdict.name}, резервный автобус: $spare', () {
      test(
        'точный минимум и награда за смену без перебоев переживают сохранение',
        () {
          var w = startShift(verdict, spare: spare);
          expect(LoadShiftContract.of(w), expected);
          final puzzle = expected.puzzle;
          final freeTraining = expected == LoadShiftContract.oneRoute;
          for (var turn = 0; turn < 2; turn++) {
            final need = puzzle.need(turn);
            expect(
              submitLoadShiftOrder(
                w,
                turn,
                LoadShiftOrder(
                  depot: need.depot,
                  link: need.link,
                  training: freeTraining ? turn + 1 : 0,
                ),
              ),
              isNull,
            );
            w = restore(w);
          }
          final peak = puzzle.surge;
          final money = w.res.money;
          final data = w.res.data;
          final finalOrder = LoadShiftOrder(
            depot: peak.depot,
            link: peak.link,
            training: freeTraining ? 0 : 3,
            pauseExport: !freeTraining,
          );
          expect(submitLoadShiftOrder(w, 2, finalOrder), isNull);
          w = restore(w);
          expect(loadShiftFinished(w), isTrue);
          expect(
            w.pending.where((p) => p.event.id == loadShiftEventId),
            isEmpty,
          );
          expect(puzzle.progress(w.loadShiftOrders).servicesHeld, isTrue);
          expect(w.res.money, money);
          expect(
            w.res.data,
            closeTo(
              data +
                  loadShiftTrainingReward -
                  (freeTraining ? 0 : loadShiftModuleCost),
              1e-9,
            ),
          );
          expect(submitLoadShiftOrder(w, 2, finalOrder), isNotNull);
        },
      );

      test('службы защищены без экспорта, а недостаток обучения виден', () {
        final w = startShift(verdict, spare: spare);
        final puzzle = expected.puzzle;
        for (var turn = 0; turn < loadShiftTurns; turn++) {
          final need = puzzle.need(turn);
          expect(
            submitLoadShiftOrder(
              w,
              turn,
              LoadShiftOrder(depot: need.depot, link: need.link),
            ),
            isNull,
          );
        }
        final p = puzzle.progress(w.loadShiftOrders);
        expect(p.servicesHeld, isTrue);
        expect(p.trainingDone, isFalse);
        expect(
          loadShiftResultLines(expected, p),
          contains('Обучение отложено'),
        );
      });

      test(
        'приоритет депо без связи даёт перебой, ремонт и реакцию оператора',
        () {
          final w = startShift(verdict, spare: spare);
          final puzzle = expected.puzzle;
          for (var turn = 0; turn < 2; turn++) {
            final need = puzzle.need(turn);
            expect(
              submitLoadShiftOrder(
                w,
                turn,
                LoadShiftOrder(depot: need.depot, link: need.link),
              ),
              isNull,
            );
          }
          final money = w.res.money;
          final p0 = puzzle.progress(w.loadShiftOrders);
          expect(
            submitLoadShiftOrder(
              w,
              2,
              LoadShiftOrder(
                depot: puzzle.surge.depot,
                link: puzzle.surge.link - 1,
              ),
            ),
            isNull,
          );
          final p = puzzle.progress(w.loadShiftOrders);
          expect(p0.reserve, 2);
          expect(p.linkMisses, 1);
          expect(w.res.money, money - 6);
          expect(loadShiftMapStatus(w), contains('Восстановление до дня'));
          expect(
            loadShiftResultLines(expected, p).first,
            contains(
              spare && verdict == RouteSignatureVerdict.pilot ? 'Сэм' : 'Связь',
            ),
          );
          w.tick++;
          expect(loadShiftMapStatus(w), 'После смены службы восстановлены');
        },
      );

      test('дефицит депо отражается в расписании и в отношениях города', () {
        final w = startShift(verdict, spare: spare);
        final puzzle = expected.puzzle;
        for (var turn = 0; turn < 2; turn++) {
          final need = puzzle.need(turn);
          expect(
            submitLoadShiftOrder(
              w,
              turn,
              LoadShiftOrder(depot: need.depot, link: need.link),
            ),
            isNull,
          );
        }
        final money = w.res.money;
        final stance = w.regions.first.stance;
        expect(
          submitLoadShiftOrder(
            w,
            2,
            LoadShiftOrder(
              depot: puzzle.surge.depot - 1,
              link: puzzle.surge.link,
            ),
          ),
          isNull,
        );
        final p = puzzle.progress(w.loadShiftOrders);
        expect(p.depotMisses, 1);
        expect(w.res.money, money - 8);
        expect(w.regions.first.stance, closeTo(stance - 2, 0.001));
        expect(
          loadShiftResultLines(expected, p).first,
          contains('Депо задержало отправку'),
        );
      });
    });
  }

  test(
    'порядок ходов, бюджет и цена экспорта проверяются до изменения состояния',
    () {
      final w = startShift(RouteSignatureVerdict.correction, spare: false);
      final puzzle = LoadShiftContract.of(w)!.puzzle;
      expect(
        submitLoadShiftOrder(w, 1, const LoadShiftOrder(depot: 3, link: 3)),
        isNotNull,
      );
      expect(
        submitLoadShiftOrder(w, 0, const LoadShiftOrder(depot: 7, link: 7)),
        isNotNull,
      );
      expect(
        submitLoadShiftOrder(w, 0, const LoadShiftOrder(depot: -1, link: 2)),
        isNotNull,
      );
      expect(
        submitLoadShiftOrder(
          w,
          0,
          const LoadShiftOrder(depot: 3, link: 3, pauseExport: true),
        ),
        isNotNull,
      );
      expect(w.loadShiftOrders, isEmpty);
      for (var turn = 0; turn < 2; turn++) {
        expect(
          submitLoadShiftOrder(
            w,
            turn,
            puzzle.suggested(puzzle.progress(w.loadShiftOrders)),
          ),
          isNull,
        );
      }
      w.res.data = loadShiftModuleCost - 1;
      expect(
        submitLoadShiftOrder(
          w,
          2,
          const LoadShiftOrder(depot: 5, link: 4, pauseExport: true),
        ),
        isNotNull,
      );
      expect(w.loadShiftOrders, hasLength(2));
      expect(loadShiftFinished(w), isFalse);
    },
  );
}
