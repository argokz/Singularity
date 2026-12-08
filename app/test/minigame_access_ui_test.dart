import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/activities.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/activities/arcade_games.dart';
import 'package:voskhod/ui/activities/data_sort.dart';
import 'package:voskhod/ui/activities/hack.dart';
import 'package:voskhod/ui/activities/neuro_rhythm.dart';
import 'package:voskhod/ui/activities/turing.dart';

import 'app_smoke_test.dart' show waitFor;

/// Телефон 360 × 780 dp, звук выключен (`enableAudio: false`).
Future<GameController> _openRun(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  // большой ассет грузится через изолят: со второго теста кэш пуст,
  // и без настоящего async загрузка в фейковом времени не завершается
  await t.runAsync(() => rootBundle.loadString('assets/content/fallback_events.json'));
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, find.text('НОВЫЙ МИР'));
  final game = GameScope.read(t.element(find.text('НОВЫЙ МИР')));
  await game.startRun(Difficulty.engineer, 'Тест');
  await waitFor(t, find.text('ВОПРОС ЭПОХИ'));
  game.world!.pending.clear();
  t.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
  game.setSpeed(0);
  // «Старт» списывает попытку: данных хватит на все игры подряд
  game.world!.res.data = 1e6;
  // «Протокол отмены» открыт только при запущенном Рубильнике
  game.world!.rubilnik = 40;
  await _settle(t);
  return game;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _push(WidgetTester t, Widget screen) async {
  t.state<NavigatorState>(find.byType(Navigator).first)
      .push(MaterialPageRoute<void>(builder: (_) => screen));
  await _settle(t);
}

void _close(WidgetTester t) =>
    t.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);

/// Кнопки с семантикой проверяет штатное правило Android (48 dp), а голые
/// касания по `onTapDown` (клетки, порты, стойки) правило не видит — их
/// меряем сами.
///
/// Включает семантику сама — её зовут и другие тесты мини-игр.
Future<void> expectTapTargets(WidgetTester t, String where) async {
  final sem = t.ensureSemantics();
  await t.pump();
  await expectLater(t, meetsGuideline(androidTapTargetGuideline), reason: where);
  final taps = find.byWidgetPredicate(
    (w) => w is GestureDetector && (w.onTap != null || w.onTapDown != null),
  );
  for (final e in taps.evaluate()) {
    // внутри InkWell (кнопки Material) — визуальный размер, касание дополняет
    // до 48 dp сам Material; это уже проверило правило выше
    if (e.findAncestorWidgetOfExactType<InkWell>() != null ||
        e.findAncestorWidgetOfExactType<InkResponse>() != null) {
      continue;
    }
    final size = (e.renderObject! as RenderBox).size;
    expect(size.shortestSide, greaterThanOrEqualTo(48), reason: '$where: $size ${e.widget.key}');
  }
  sem.dispose();
}

Finder _cell(int i) => find.byKey(ValueKey('rhythm-cell-$i'));

String _label(WidgetTester t, int i) => t.getSemantics(_cell(i)).label;

void main() {
  testWidgets('«Нейро-ритм» играется без звука: кольцо, вспышка, ✔ и ✘ на экране', (t) async {
    final sem = t.ensureSemantics();
    await _openRun(t);
    await _push(t, const NeuroRhythmScreen(statTitle: 'Логика'));
    expect(find.textContaining('Звук не обязателен'), findsOneWidget);
    await t.tap(find.text('СТАРТ'));
    await t.pump();

    // до первого удара один нейрон уже обведён «загорится следующим»
    await t.pump(const Duration(milliseconds: 300));
    final promised = [
      for (var i = 0; i < 9; i++)
        if (_label(t, i).contains('загорится следующим')) i,
    ];
    expect(promised, hasLength(1));
    expect(find.byIcon(Icons.bolt), findsNothing);

    // удар: обещанный нейрон горит и помечен молнией, не только цветом
    await t.pump(const Duration(milliseconds: 260));
    expect(_label(t, promised.single), contains('горит'));
    expect(find.byIcon(Icons.bolt), findsOneWidget);

    await t.tap(_cell(promised.single));
    await t.pump();
    expect(find.text('✔ ТОЧНО!'), findsOneWidget);
    expect(find.text('✔ 1'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);

    final idle = [for (var i = 0; i < 9; i++) if (_label(t, i).contains('ждёт')) i].first;
    await t.tap(_cell(idle));
    await t.pump();
    expect(find.text('✘ МИМО'), findsOneWidget);
    expect(find.text('✘ 1'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);

    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('✘ МИМО'), findsNothing, reason: 'вспышка гаснет');

    // поспешили: ткнули в обведённый нейрон за миг до удара — промах, но когда
    // он загорится, молния видна сразу, вспышка «мимо» её не прячет
    final early = [
      for (var i = 0; i < 9; i++)
        if (_label(t, i).contains('загорится следующим')) i,
    ].single;
    await t.tap(_cell(early));
    await t.pump(const Duration(milliseconds: 100));
    expect(_label(t, early), contains('горит'));
    expect(find.descendant(of: _cell(early), matching: find.byIcon(Icons.bolt)), findsOneWidget);
    expect(find.text('✘ 2'), findsOneWidget);

    for (var i = 0; i < 90; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('ЗАБРАТЬ РЕЗУЛЬТАТ'), findsOneWidget);
    _close(t);
    await _settle(t);
    sem.dispose();
  });

  // поздняя эпоха — самые густые поля: 7 полос «Сшивки», 7×7 нейросети, взлом 5×5
  for (final (scale, era) in [(1.0, Era.garage), (2.0, Era.garage), (1.3, Era.singularity)]) {
    testWidgets('мини-игры при шрифте ×$scale, эпоха ${era.name}: касания ≥ 48 dp, ничего не вылезает', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final game = await _openRun(t);
      game.world!.era = era;
      final screens = <String, Widget Function()>{
        'ритм': () => const NeuroRhythmScreen(statTitle: 'Логика'),
        'сортировка': () => const DataSortScreen(),
        'взлом': () => const HackScreen(),
        'тьюринг': () => const TuringScreen(),
        for (final a in arcadeActivities) a.name: () => arcadeScreenFor(a),
      };
      for (final MapEntry(key: name, value: build) in screens.entries) {
        await _push(t, build());
        expect(t.takeException(), isNull, reason: '$name: правила');
        await expectTapTargets(t, '$name: правила');
        final start = find.text('СТАРТ');
        if (start.evaluate().isNotEmpty) {
          // при крупном шрифте кнопка может оказаться ниже — правила прокручиваются
          await t.ensureVisible(start);
          await t.pump();
          // центр надписи попадает в соседний слой той же кнопки (тест
          // ругается зря); что игра началась, проверяет ожидание ниже
          await t.tap(start, warnIfMissed: false);
          await t.pump();
          await t.pump(const Duration(milliseconds: 600));
          expect(t.takeException(), isNull, reason: '$name: игра');
          expect(find.text('СТАРТ'), findsNothing, reason: '$name: игра началась');
          await expectTapTargets(t, '$name: игра');
        }
        _close(t);
        await _settle(t);
      }
    });
  }
}
