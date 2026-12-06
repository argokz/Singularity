import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/activities/city_pilots.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/game/game_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ровно два пакета укладываются во все лимиты', () {
    final cities = CityPilot.values;
    final viable = [
      for (var i = 0; i < cities.length; i++)
        for (var j = i + 1; j < cities.length; j++)
          ?PilotPlan([cities[i], cities[j]]).package,
    ];
    expect(viable, unorderedEquals(PilotPackage.values));
    expect(PilotPlan([]).package, isNull);
    expect(PilotPlan(cities).package, isNull);
    expect(
      PilotPlan([CityPilot.lipovsk, CityPilot.kedrovsk]).days,
      greaterThan(PilotPlan.dayLimit),
    );
    expect(
      PilotPlan([CityPilot.lipovsk, CityPilot.mayachny]).budget,
      greaterThan(PilotPlan.budgetLimit),
    );
    expect(
      PilotPlan([CityPilot.ozersk, CityPilot.mayachny]).load,
      greaterThan(PilotPlan.loadLimit),
    );
  });

  for (final package in PilotPackage.values) {
    test(
      'пакет ${package.name} сохраняет единственную выплату и меняет разбор',
      () async {
        SharedPreferences.setMockInitialValues({});
        final game = await GameController.create(enableAudio: false);
        addTearDown(game.dispose);
        await game.startRun(Difficulty.intern, 'Тест');
        final w = game.world!;
        final picked = package.cities.toSet();
        expect((await game.submitCityPilots(picked)).ok, isFalse);

        w.pending.clear();
        w.era = Era.startup;
        enqueueEvent(w, campaignEvent(w)!);
        final initial = w.res.copy();
        expect(
          (await game.submitCityPilots({CityPilot.lipovsk, CityPilot.kedrovsk}))
              .ok,
          isFalse,
        );
        expect(PilotPackage.fromFlags(w.flags), isNull);
        final other = PilotPackage.values.singleWhere(
          (option) => option != package,
        );
        final results = await Future.wait([
          game.submitCityPilots(picked),
          game.submitCityPilots(other.cities.toSet()),
        ]);
        expect(results.map((result) => result.ok), [true, false]);

        final restored = game.saves.loadRun()!;
        expect(restored.res.money, initial.money + package.money);
        expect(restored.res.data, initial.data + package.data);
        expect(PilotPackage.fromFlags(restored.flags), package);
        expect(restored.pending.single.event.id, cityPilotsEventId);
        restored.era = Era.corporation;
        final review = campaignEvent(restored)!;
        expect(review.text, contains(castText(restored.cast, package.audit)));
        expect(review.text, isNot(contains(castText(restored.cast, other.audit))));
      },
    );
  }
}
