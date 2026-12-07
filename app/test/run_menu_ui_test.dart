import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/codex_screen.dart';
import 'package:voskhod/ui/screens/menu_screen.dart';
import 'package:voskhod/ui/screens/run_screen.dart';
import 'package:voskhod/ui/tabs/core_tab.dart';
import 'package:voskhod/ui/tabs/flagship_panel.dart';

import 'app_smoke_test.dart' show waitFor;

/// Забег в гараже без карточек на экране (они бы закрыли меню).
WorldState garageRun({int seed = 9}) =>
    generateRun(seed: seed, difficulty: Difficulty.engineer, coreName: 'ТЕСТ')..pending.clear();

Future<void> openRun(WidgetTester t, WorldState w, {double height = 2340}) async {
  t.view.physicalSize = Size(1080, height);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, find.byType(RunScreen));
}

Future<void> pickMenu(WidgetTester t, String item) async {
  await t.tap(find.byIcon(Icons.more_vert));
  await waitFor(t, find.text(item));
  // меню выезжает с анимацией: пока она идёт, пункты не нажимаются
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.tap(find.text(item));
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  // запасные события грузятся один раз вне виджет-теста: иначе второй
  // запуск приложения в этом файле ждёт кэш ассета из первого
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    (await GameController.create(enableAudio: false)).dispose();
  });

  testWidgets('⋮ → «В главное меню» → «Продолжить» возвращает тот же забег', (t) async {
    await openRun(t, garageRun()..tick = 6);
    await pickMenu(t, 'В главное меню');
    await waitFor(t, find.byKey(const Key('menu-continue')));
    expect(find.byType(MenuScreen), findsOneWidget);
    expect(find.textContaining('ТЕСТ · Инженер · эпоха «Гараж» · день 6'), findsOneWidget);
    expect(find.text('МИР ДНЯ'), findsOneWidget, reason: '«Мир дня» доступен из меню');
    expect(find.text('БЫСТРЫЙ СТАРТ'), findsNothing);

    await t.tap(find.byKey(const Key('menu-continue')));
    await waitFor(t, find.byType(RunScreen));
    final game = GameScope.read(t.element(find.byType(RunScreen)));
    expect(game.world!.tick, 6);
    expect(game.paused, isTrue, reason: 'часы пойдут по ▶');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('⋮ → «Бросить забег»: понятное предупреждение, отмена и подтверждение', (t) async {
    await openRun(t, garageRun());
    await pickMenu(t, 'Бросить забег');
    await waitFor(t, find.text('Бросить забег?'));
    expect(find.textContaining('останется проигрышем'), findsOneWidget);

    // «Играть дальше» ничего не ломает
    await t.tap(find.byKey(const Key('abandon-cancel')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(RunScreen), findsOneWidget);

    await pickMenu(t, 'Бросить забег');
    await waitFor(t, find.byKey(const Key('abandon-confirm')));
    await t.tap(find.byKey(const Key('abandon-confirm')));
    await waitFor(t, find.byType(MenuScreen));
    // в летописи — проигрыш «Забег брошен», продолжать нечего
    await waitFor(t, find.textContaining('Забег брошен'));
    expect(find.byKey(const Key('menu-continue')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('«Новый мир» при отложенном забеге сначала спрашивает, бросить ли его', (t) async {
    await openRun(t, garageRun());
    await pickMenu(t, 'В главное меню');
    await waitFor(t, find.byKey(const Key('menu-new-world')));
    await t.tap(find.byKey(const Key('menu-new-world')));
    await waitFor(t, find.text('Начать новый мир?'));
    await t.tap(find.byKey(const Key('abandon-cancel')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('menu-continue')), findsOneWidget, reason: 'забег на месте');
    await t.pumpWidget(const SizedBox());
  });

  group('вкладка «Ядро» в гараже', () {
    test('закрытые панели будущих эпох — одна строка', () {
      final w = garageRun();
      expect(lockedLaterLine(w), 'Откроются позже, в эпоху «Стартап»: Кодекс ИИ и флагманский продукт.');
      expect(codexLockedForNow(w), isTrue);
      final startup = garageRun()..era = Era.startup;
      startup.codex['startup'] = 'ghost';
      expect(lockedLaterLine(startup), isNull);
      expect(codexLockedForNow(startup), isFalse);
    });

    testWidgets('рабочие панели сверху, будущие — строкой внизу', (t) async {
      // высокий экран: строится вся вкладка, видно порядок панелей
      await openRun(t, garageRun(), height: 30000);
      await waitFor(t, find.byKey(const ValueKey('core-locked-later')));
      expect(find.byType(CodexPanel), findsNothing);
      expect(find.byType(FlagshipPanel), findsNothing);
      expect(find.text('Откроются позже, в эпоху «Стартап»: Кодекс ИИ и флагманский продукт.'), findsOneWidget);
      double top(Finder f) => t.getTopLeft(f).dy;
      final training = top(find.byKey(const ValueKey('core-training')));
      final compute = top(find.text('МОЩНОСТЬ'));
      final habits = top(find.text('ХАРАКТЕР ЯДРА'));
      final later = top(find.byKey(const ValueKey('core-locked-later')));
      expect(training, lessThan(compute));
      expect(compute, lessThan(habits));
      expect(habits, lessThan(later));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('в «Стартапе» Кодекс и продукт снова панелями, строки нет', (t) async {
      final w = garageRun()..era = Era.startup;
      w.codex['startup'] = 'ghost';
      await openRun(t, w, height: 30000);
      await waitFor(t, find.byType(FlagshipPanel));
      expect(find.byType(CodexPanel), findsOneWidget);
      expect(find.byKey(const ValueKey('core-locked-later')), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  });
}
