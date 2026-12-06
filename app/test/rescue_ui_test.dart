import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/rescue.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';

import 'app_smoke_test.dart' show waitFor;

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> openAgents(WidgetTester t, WorldState w) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, find.text('Агенты'));
  GameScope.read(t.element(find.text('Агенты'))).setSpeed(0);
  await t.tap(find.text('Агенты'));
  await settle(t);
}

void main() {
  testWidgets('вкладка «Агенты»: операция «Вызволение»', (t) async {
    final w = generateRun(seed: 31, difficulty: Difficulty.engineer);
    w.pending.clear();
    final captured = Agent(id: 'a90', name: 'Мила', cls: AgentClass.marketer, gender: Gender.f)
      ..status = AgentStatus.captured;
    final marketer = Agent(id: 'a91', name: 'Ника', cls: AgentClass.marketer, gender: Gender.f);
    final hacker = Agent(id: 'a92', name: 'Хекс', cls: AgentClass.hacker);
    w.agents.addAll([captured, marketer, hacker]);
    openRescue(w, captured, w.regions[1]);

    await openAgents(t, w);
    expect(find.text('ОПЕРАЦИЯ «ВЫЗВОЛЕНИЕ»'), findsOneWidget);
    expect(find.textContaining('Окно открыто ещё $rescueWindow дн.'), findsOneWidget);
    await t.tap(find.text('ВЫЗВОЛИТЬ'));
    await settle(t);
    expect(find.text('ВЫЗВОЛИТЬ: Мила'), findsOneWidget);
    // маркетолог в списке, но идти не может
    expect(find.text('Вызволять умеют только хакер или дипломат'), findsOneWidget);
    await t.tap(find.text('Хекс').last);
    await settle(t);

    final game = GameScope.read(t.element(find.text('Агенты')));
    final rescuer = game.world!.agent('a92')!;
    expect(rescuer.status, AgentStatus.mission);
    expect(rescuer.mission!.rescueId, 'a90');
    expect(find.textContaining('Идёт Хекс'), findsOneWidget);

    // на карте операция видна в шторке региона
    await t.tap(find.text('Карта'));
    await settle(t);
    final region = game.world!.regions[1];
    await t.tap(find.byTooltip('${region.name}: ${region.control.round()}%'));
    await settle(t);
    expect(find.text('«ВЫЗВОЛЕНИЕ»: Мила'), findsOneWidget);
    expect(find.textContaining('Идёт Хекс'), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });
}
