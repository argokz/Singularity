import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/activities/route_audit.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/game/game_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'причину проверяют до награды, выбранный вопрос доходит до хартии',
    () async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create(enableAudio: false);
      addTearDown(game.dispose);
      await game.startRun(Difficulty.intern, 'Тест');
      final w = game.world!..era = Era.corporation;
      w.pending.clear();
      enqueueEvent(w, campaignEvent(w)!);
      final data = w.res.data;

      final failed = await game.submitRouteAudit(
        AuditTheory.roadworks,
        AuditLead.test,
      );
      expect(failed.ok, isFalse);
      expect(failed.message, AuditTheory.roadworks.rebuttal);
      expect(w.res.data, data);
      expect(AuditLead.fromFlags(w.flags), isNull);

      final results = await Future.wait([
        game.submitRouteAudit(AuditTheory.dayOnly, AuditLead.rider),
        game.submitRouteAudit(AuditTheory.dayOnly, AuditLead.test),
      ]);
      expect(results.map((result) => result.ok), [true, false]);
      final restored = game.saves.loadRun()!;
      expect(restored.res.data, data + routeAuditData);
      expect(AuditLead.fromFlags(restored.flags), AuditLead.rider);
      expect(restored.pending.single.event.id, routeAuditEventId);
      restored.era = Era.singularity;
      expect(campaignEvent(restored)!.text, contains(castText(restored.cast, AuditLead.rider.hearing)));
      restored.flags
        ..remove(AuditLead.rider.flag)
        ..[AuditLead.test.flag] = restored.tick;
      expect(campaignEvent(restored)!.text, contains(castText(restored.cast, AuditLead.test.hearing)));
    },
  );
}
