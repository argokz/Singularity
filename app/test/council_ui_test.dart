import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/sim/council.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/activities/council_screen.dart';
import 'package:voskhod/ui/screens/event_card.dart';

import 'app_smoke_test.dart' show waitFor;
import 'council_test.dart' show corp;

void main() {
  testWidgets('совет: карточка → подготовка → карты → голосование → итог', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = corp(base: 3);
    // директивы Кодекса уже приняты: экран выбора не заслоняет карточку
    w.codex.addAll({'startup': 'ghost', 'corporation': 'evolution'});
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('СОВЕТ РЕГИОНА'), tries: 120);
    await t.pump(const Duration(milliseconds: 500));

    Future<void> tapVisible(Finder target) async {
      await t.scrollUntilVisible(target, 100, scrollable: find.byType(Scrollable).last);
      await Scrollable.ensureVisible(t.element(target), alignment: 0.5);
      await t.pump(const Duration(milliseconds: 250));
      await t.tap(target.hitTestable());
      await t.pump(const Duration(milliseconds: 350));
    }

    await tapVisible(find.text('ПОДГОТОВИТЬСЯ К ГОЛОСОВАНИЮ'));
    await waitFor(t, find.byType(CouncilScreen));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('За вашу позицию 3 из 9 · нужно 5'), findsOneWidget);
    // утечка закрыта: соперника в регионе нет
    expect(find.text('В регионе нет соперника, о котором можно что-то слить'), findsOneWidget);
    await tapVisible(find.byKey(const Key('council-card-lobby')));
    expect(find.text('За вашу позицию 5 из 9 · нужно 5'), findsOneWidget);
    await tapVisible(find.byKey(const Key('council-vote')));
    await waitFor(t, find.text('СОВЕТ ЗА ВАС'));
    expect(find.textContaining('5 из 9 голосов за вашу позицию'), findsOneWidget);
    final game = GameScope.read(t.element(find.text('СОВЕТ ЗА ВАС')));
    expect(game.world!.council, isNull);
    expect(game.world!.councilCount, 1);
    await t.tap(find.text('ГОТОВО'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(CouncilScreen), findsNothing);
    expect(find.byType(EventCardScreen), findsNothing, reason: 'карточка заседания снята');
    expect(game.world!.pending.where((p) => isCouncilCard(p.event.id)), isEmpty);
    await t.pumpWidget(const SizedBox());
  });
}
