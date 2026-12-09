import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/event_card.dart';
import 'package:voskhod/ui/screens/run_screen.dart';

import 'app_smoke_test.dart' show waitFor;

WorldState world() {
  final w = generateRun(seed: 5, difficulty: Difficulty.engineer);
  w.pending.clear();
  w.mode = GameMode.session;
  w.tick = 3;
  return w;
}

Future<void> open(WidgetTester t, WorldState w, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, find.byType(RunScreen));
  await t.pump(const Duration(milliseconds: 500));
}

void main() {
  // запасные события грузятся один раз вне виджет-теста: иначе второй
  // запуск приложения в этом файле ждёт кэш ассета из первого
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    (await GameController.create(enableAudio: false)).dispose();
  });

  testWidgets('широкий экран: вкладки колонкой слева, нижней панели нет', (t) async {
    await open(t, world(), const Size(1280, 800));
    expect(find.byKey(const Key('side-rail')), findsOneWidget);
    // нижняя панель тоже подписана «Карта» — на широком экране подпись одна
    expect(find.descendant(of: find.byKey(const Key('side-rail')), matching: find.text('Карта')), findsOneWidget);
    expect(find.text('Карта'), findsOneWidget);
    await t.tap(find.text('Карта'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('ВАШ МИР'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('телефон: прежняя нижняя панель', (t) async {
    await open(t, world(), const Size(400, 860));
    expect(find.byKey(const Key('side-rail')), findsNothing);
    expect(find.text('Карта'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('клавиши: пробел — пауза, 2 — скорость, стрелки — вкладки', (t) async {
    await open(t, world(), const Size(1280, 800));
    final game = GameScope.read(t.element(find.byType(RunScreen)));
    expect(game.paused, isTrue, reason: 'партия открыта на паузе');
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(game.paused, isFalse);
    await t.sendKeyEvent(LogicalKeyboardKey.digit2);
    await t.pump();
    expect(game.speed, 2);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(game.paused, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('ВАШ МИР'), findsOneWidget, reason: '«Ядро» → «Агенты» → «Карта»');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('ВАШ МИР'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Esc закрывает карточку, Enter открывает, цифра выбирает вариант', (t) async {
    final w = world();
    enqueueEvent(
      w,
      StoryEvent(
        id: 'kbd',
        title: 'Пицца в серверной',
        text: 'Стажёр принёс пиццу прямо к стойкам.',
        speaker: 'Стажёр',
        artKey: 'scene_office',
        deadlineClass: DeadlineClass.normal,
        fingerprint: 'пицца у стоек',
        choices: [
          Choice(label: 'Продать рецепт', effects: const {'money': 20}),
          Choice(label: 'Записать в журнал', effects: const {'data': 15}),
        ],
      ),
    );
    await open(t, w, const Size(1280, 800));
    await waitFor(t, find.byType(EventCardScreen));
    await t.pump(const Duration(milliseconds: 500));
    final game = GameScope.read(t.element(find.byType(EventCardScreen)));
    // Esc закрывает карточку, решение ждёт; Enter открывает его снова
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(EventCardScreen), findsNothing);
    expect(game.world!.pending, hasLength(1));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await waitFor(t, find.byType(EventCardScreen));
    await t.pump(const Duration(milliseconds: 500));
    final data = game.world!.res.data;
    await t.sendKeyEvent(LogicalKeyboardKey.digit2);
    await waitFor(t, find.text('РЕШЕНО!'));
    expect(find.text('Записать в журнал'), findsOneWidget);
    expect(game.world!.res.data, greaterThan(data));
    await t.pumpWidget(const SizedBox());
  });
}
