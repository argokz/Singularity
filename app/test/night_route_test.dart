import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/night_route.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/game/game_controller.dart';

List<(int, int)> solutions(NightRoute route) => [
  for (var i = 0; i < route.first.length; i++)
    for (var j = 0; j < route.second.length; j++)
      if (route.accepts(i, j)) (i, j),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'в каждом расписании ровно один маршрут, подсказки различают ошибки',
    () {
      final winningStops = <String>{};
      for (var seed = 0; seed < 64; seed++) {
        final route = NightRoute.forSeed(seed);
        final (first, second) = solutions(route).single;
        winningStops.add(route.first[first].hub);
        expect(solutions(NightRoute.forSeed(seed)), [(first, second)]);
        final matchedStops = [
          for (var i = 0; i < route.first.length; i++)
            route.check(
              i,
              route.second.indexWhere((ride) => ride.hub == route.first[i].hub),
            ),
        ];
        expect(
          matchedStops,
          unorderedEquals([
            RouteCheck.missedTransfer,
            RouteCheck.tooLate,
            RouteCheck.success,
          ]),
        );
        expect(
          route.check(first, (second + 1) % route.second.length),
          RouteCheck.differentStops,
        );
        expect(route.accepts(-1, second), isFalse);
        expect(route.accepts(first, route.second.length), isFalse);
      }
      expect(winningStops, hasLength(3));
    },
  );

  test('награда сохраняется один раз и меняет сцену стартапа', () async {
    SharedPreferences.setMockInitialValues({});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    await game.startRun(Difficulty.intern, 'ВОСХОД');
    final w = game.world!;
    final (first, second) = solutions(NightRoute.forSeed(w.seed)).single;
    final initialData = w.res.data;

    expect((await game.submitNightRoute(-1, second)).ok, isFalse);
    expect(w.res.data, initialData);
    final results = await Future.wait([
      game.submitNightRoute(first, second),
      game.submitNightRoute(first, second),
    ]);
    expect(results.where((result) => result.ok), hasLength(1));

    final saved = game.saves.loadRun()!;
    expect(saved.res.data, initialData + nightRouteData);
    expect(saved.flags, contains(nightRouteSolved));
    expect(
      saved.pending.any((item) => item.event.id == nightRouteEventId),
      isTrue,
    );
    saved.era = Era.startup;
    expect(campaignEvent(saved)!.text, contains('схему ночного маршрута'));
    saved.flags.remove(nightRouteSolved);
    expect(
      campaignEvent(saved)!.text,
      isNot(contains('схему ночного маршрута')),
    );
  });
}
