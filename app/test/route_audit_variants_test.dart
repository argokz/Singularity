import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/route_audit.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';

WorldState worldWith(AuditCause cause) =>
    generateRun(seed: 7, difficulty: Difficulty.engineer, withCampaign: true)..auditCause = cause.name;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('варианты дела о ночном рейсе', () {
    test('в каждой партии верна ровно одна версия — своя', () {
      for (final cause in AuditCause.values) {
        final w = worldWith(cause);
        for (final theory in AuditTheory.values) {
          expect(auditError(w, theory), theory == cause.theory ? isNull : theory.rebuttal,
              reason: '${cause.name}/${theory.name}');
        }
      }
    });

    test('улики не противоречат опровержениям чужих версий', () {
      for (final cause in AuditCause.values) {
        final evidence = '${cause.witness} ${cause.map} ${cause.log}';
        // улица открыта всегда — ремонт опровергнут
        expect(cause.map, contains('Улица открыта'));
        // «только дневные» опровергает журнал «за все часы»
        if (cause != AuditCause.dayOnly) expect(cause.log, contains('за все часы'));
        if (cause == AuditCause.dayOnly) expect(cause.log, contains('до 20:00'));
        // «одна метка» — только там, где остановку не переименовывали
        expect(evidence.contains('Медгородок'), cause == AuditCause.renamedStop);
        // «оплаты картой есть» — только там, где считают не по картам
        expect(evidence.contains('оплатам картой'), cause == AuditCause.cardOnly);
        // пассажиры есть всегда — «нет спроса» опровергнут
        expect(cause.witness, contains('нас было восемь'));
      }
    });

    test('новая партия даёт ещё не разгаданную причину', () {
      expect(pickAuditCause(const [], 1), AuditCause.dayOnly);
      expect(pickAuditCause(const ['dayOnly'], 1), AuditCause.renamedStop);
      expect(pickAuditCause(const ['dayOnly', 'renamedStop'], 1), AuditCause.cardOnly);
      final all = AuditCause.values.map((c) => c.name);
      for (var seed = 0; seed < 20; seed++) {
        expect(pickAuditCause(all, seed, last: 'cardOnly'), isNot(AuditCause.cardOnly));
      }
    });

    test('старое сохранение без причины — исходное дело', () {
      final w = worldWith(AuditCause.renamedStop)..auditCause = '';
      final copy = WorldState.fromJson(w.toJson());
      expect(AuditCause.of(copy), AuditCause.dayOnly);
      final renamed = WorldState.fromJson(worldWith(AuditCause.renamedStop).toJson());
      expect(AuditCause.of(renamed), AuditCause.renamedStop);
    });

    test('разгаданная причина запоминается, следующая партия — с другой', () async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create(enableAudio: false);
      addTearDown(game.dispose);
      await game.startRun(Difficulty.intern, 'Тест');
      expect(game.world!.auditCause, 'dayOnly');
      final w = game.world!..era = Era.corporation;
      w.pending.clear();
      enqueueEvent(w, campaignEvent(w)!);
      expect((await game.submitRouteAudit(AuditTheory.renamedStop, AuditLead.rider)).message,
          AuditTheory.renamedStop.rebuttal);
      expect(game.profile.solvedAuditCauses, isEmpty);
      expect((await game.submitRouteAudit(AuditTheory.dayOnly, AuditLead.rider)).ok, isTrue);
      expect(game.profile.solvedAuditCauses, {'dayOnly'});

      game.world!.status = RunStatus.lost;
      await game.closeRun();
      game.hub = null;
      await game.startRun(Difficulty.intern, 'Тест');
      expect(game.world!.auditCause, 'renamedStop');
      // профиль пережил перезапуск
      final again = await GameController.create(enableAudio: false);
      addTearDown(again.dispose);
      expect(again.profile.solvedAuditCauses, {'dayOnly'});
      expect(again.profile.lastAuditCause, 'renamedStop');
    });
  });
}
