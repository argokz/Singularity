import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/news_forecasts.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/event_card.dart';
import 'package:voskhod/ui/tabs/feed_tab.dart';

import 'app_smoke_test.dart' show waitFor;
import 'core_memory_test.dart' show foundWorld;
import 'news_forecasts_test.dart' show item;

void main() {
  testWidgets('прогноз ядра: карточка, ответ и итог в баннере и ленте', (t) async {
    t.view.physicalSize = const Size(1080, 2220);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    final w = foundWorld();
    w.tick = 12;
    w.pending.clear();
    applyNews(w, item('a', const {'regulation': 5}));
    expect(openForecast(w), isNotNull);
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
    await t.runAsync(() => rootBundle.loadString('assets/content/fallback_events.json'));
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('ПРОГНОЗ ЯДРА'), tries: 120);
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Прогноз: правила для ИИ ужесточат'), findsWidgets);

    // обычная карточка: ответ — сразу по нажатию
    final scrollable = find
        .descendant(of: find.byType(EventCardScreen), matching: find.byType(Scrollable))
        .first;
    final dispute = find.text(forecastDisputeLabel);
    await t.scrollUntilVisible(dispute, 120, scrollable: scrollable);
    final game = GameScope.read(t.element(dispute));
    await Scrollable.ensureVisible(t.element(dispute), alignment: 0.5);
    await t.pump();
    await t.tap(dispute.hitTestable());
    await waitFor(t, find.text('ДАЛЬШЕ'), tries: 120);
    expect(openForecast(game.world!)!.stance, ForecastStance.dispute);
    await t.tap(find.text('ДАЛЬШЕ'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }

    // следующая новость: законов нет — прав игрок
    final world = game.world!;
    world.tick += 6;
    applyNews(world, item('b', const {'hype': 3}));
    world.pending.clear();
    await t.runAsync(() => game.sync(refreshStory: false));
    await waitFor(t, find.byKey(const Key('forecast-verdict')), tries: 120);
    expect(find.textContaining('Вы были правы'), findsOneWidget);

    // лента: счёт прогнозов и итог под новостью
    await t.tap(find.byKey(const Key('forecast-verdict')));
    await waitFor(t, find.byType(FeedTab), tries: 120);
    await t.scrollUntilVisible(find.byKey(const Key('forecast-panel')), 200,
        scrollable: find.descendant(of: find.byType(FeedTab), matching: find.byType(Scrollable)).first);
    expect(find.text('Сбылись 0 из 1 · вы были правы в 1 из 1'), findsOneWidget);
    expect(find.textContaining('Вы были правы: ядро учится'), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });
}
