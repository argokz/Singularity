import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/l10n.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/last_bus.dart';
import 'package:voskhod/core/sim/route_signature.dart';
import 'package:voskhod/core/sim/world_tick.dart';

import 'last_bus_test.dart' show startup;

WorldState nightBus({required bool toShift, required bool byCore}) {
  final w = startup()..habits[toShift ? Habit.care : Habit.cunning] = 25;
  deliverLastBusStory(w);
  resolveDecision(w, lastBusEventId, byCore ? 2 : (toShift ? 0 : 1));
  w.tick++;
  deliverLastBusStory(w);
  return w;
}

WorldState restore(WorldState w) => WorldState.fromJson(
  jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>,
);

void main() {
  tearDown(() => L.lang = Lang.ru);

  test('дело открывается один раз после ответа, три источника стабильны после загрузки', () {
    final w = nightBus(toShift: false, byCore: true);
    progressRouteSignature(w);
    expect(routeSignatureOpen(w), isFalse);

    resolveDecision(w, lastBusReplyId, 0);
    progressRouteSignature(w);
    final e = w.pending.single.event;
    expect(e.id, routeSignatureHearingId);
    w.hallucination = 90;
    expect(aiBoredChoiceIndex(w, e), isNull);
    expect(aiOwnChoiceFits(e), isFalse);

    final back = restore(w);
    back.habits[Habit.care] = 70;
    final records = routeSignatureEvidence(back);
    expect(records.map((r) => r.id), RouteEvidenceId.values);
    expect(records[0].text, contains('вокзал'));
    expect(records[1].text, contains('меньше шума'));
    expect(records[2].text, contains('не обновили'));
    L.lang = Lang.en;
    expect(
      routeSignatureEvidence(back).map((r) => r.id),
      RouteEvidenceId.values,
    );
    expect(routeSignatureEvidence(back)[1].text, contains('less noise'));
  });

  for (final reserve in [false, true]) {
    for (final toShift in [false, true]) {
      for (final byCore in [false, true]) {
        for (final verdict in RouteSignatureVerdict.values) {
          test(
            '${verdict.name} · запас $reserve · смена $toShift · выбор ядра $byCore',
            () {
              var w = nightBus(toShift: toShift, byCore: byCore);
              resolveDecision(w, lastBusReplyId, reserve ? 1 : 0);
              expect(w.routes, hasLength(reserve ? 2 : 1));
              expect(
                routeSignatureEvidence(w)[1].source,
                byCore ? w.core.name : 'Ваша подпись',
              );

              lockDecision(w, routeSignatureHearingId, verdict.index);
              w = restore(w);
              applyLockedDecisions(w);
              applyLockedDecisions(w);
              final due = w.tick + 3;
              expect(routeSignatureReviewDay(w), due);

              advanceTick(w);
              advanceTick(w);
              expect(routeSignatureSettled(w), isFalse);
              w = restore(w);
              advanceTick(w);
              expect(routeSignatureSettled(w), isTrue);
              expect(w.tick, due);
              final status = routeSignatureStatus(w);
              final report = w.pending.singleWhere(
                (p) => p.event.id == routeSignatureReportId,
              );
              expect(report.event.title, status);
              final both = reserve || verdict == RouteSignatureVerdict.audit;
              expect(w.routes, hasLength(both ? 2 : 1));
              if (verdict == RouteSignatureVerdict.pilot) {
                expect(
                  status,
                  contains(reserve ? 'оператор' : 'Пилот остановлен'),
                );
                expect(report.event.text, contains('Сэм Рей'));
              }
              final routes = w.routes.map((r) => r.toJson()).toList();
              resolveDecision(w, routeSignatureReportId, 0);
              w = restore(w);
              progressRouteSignature(w);
              expect(
                w.pending.where((p) => p.event.id == routeSignatureReportId),
                isEmpty,
              );
              expect(w.routes.map((r) => r.toJson()), routes);
            },
          );
        }
      }
    }
  }

  test('в старой партии без записи причина неизвестна, таймаут исправляет объявление', () {
    final w = nightBus(toShift: true, byCore: true)
      ..flags.remove(lastBusRuleFlag)
      ..memories.clear();
    resolveDecision(w, lastBusReplyId, 0);
    expect(routeSignatureEvidence(w)[1].text, contains('отсутствует'));
    resolveDecision(w, routeSignatureHearingId, 2, timedOut: true);
    expect(RouteSignatureVerdict.of(w), RouteSignatureVerdict.correction);
  });

  test('переполненная очередь задерживает только уведомление', () {
    final w = nightBus(toShift: false, byCore: false);
    resolveDecision(w, lastBusReplyId, 0);
    final event = w.pending.single.event;
    resolveDecision(
      w,
      routeSignatureHearingId,
      RouteSignatureVerdict.audit.index,
    );
    w.pending.addAll(
      List.generate(3, (_) => PendingDecision(event: event, minutesLeft: 9)),
    );
    w.tick = routeSignatureReviewDay(w)!;
    progressRouteSignature(w);
    expect(w.routes, hasLength(2));
    expect(w.pending, hasLength(3));
    expect(routeSignatureSettled(w), isTrue);
    w.pending.clear();
    progressRouteSignature(w);
    expect(w.pending.single.event.id, routeSignatureReportId);
  });
}
