import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/night_route.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/event_card.dart';

import 'app_smoke_test.dart' show waitFor;
import 'minigame_access_ui_test.dart' show expectTapTargets;

void main() {
  testWidgets('быстрый старт → маршрут Ирины → награда в карточке', (t) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});

    await t.pumpWidget(const SingularityApp(enableAudio: false));
    final start = find.text('БЫСТРЫЙ СТАРТ');
    await waitFor(t, start);
    await t.tap(start);
    final puzzle = find.text('СОБРАТЬ НОЧНОЙ МАРШРУТ');
    // над карточкой — строка ресурсов: кнопка задания может быть ниже экрана
    await waitFor(t, find.byType(EventCardScreen));
    await t.pump(const Duration(milliseconds: 500));
    await t.scrollUntilVisible(
      puzzle,
      120,
      scrollable: find
          .descendant(of: find.byType(EventCardScreen), matching: find.byType(Scrollable))
          .first,
    );
    await t.pump();
    final game = GameScope.read(t.element(puzzle));
    expect(game.world!.difficulty, Difficulty.intern);
    final route = NightRoute.forSeed(game.world!.seed);
    final first = route.first.singleWhere(
      (a) => route.second.any(
        (b) =>
            a.hub == b.hub &&
            b.departure - a.arrival >= NightRoute.transferMinutes &&
            b.arrival <= NightRoute.deadline,
      ),
    );
    final other = route.second.firstWhere((b) => b.hub != first.hub);
    await t.tap(puzzle.hitTestable());
    final check = find.text('ПРОВЕРИТЬ МАРШРУТ');
    await waitFor(t, check);
    await t.pump(const Duration(milliseconds: 500));
    await expectTapTargets(t, 'ночной маршрут');

    Future<void> tapLeg(String label) async {
      final leg = find.text(label);
      await t.scrollUntilVisible(
        leg,
        90,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(leg.hitTestable());
      await t.pump();
    }

    await tapLeg('Район → ${first.hub}');
    await tapLeg('${other.hub} → Депо');
    await t.tap(check);
    await t.pump();
    expect(find.textContaining('второй уходит с остановки'), findsOneWidget);
    await tapLeg('${first.hub} → Депо');
    await t.tap(check);
    await waitFor(t, find.text('Данные +8'));
    expect(game.world!.flags, contains(nightRouteSolved));
    expect(
      game.world!.pending.any((p) => p.event.id == nightRouteEventId),
      isTrue,
    );
    await t.pumpWidget(const SizedBox());
  });
}
