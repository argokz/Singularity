import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/main.dart';

Future<void> waitFor(WidgetTester t, Finder f, {int tries = 40}) async {
  for (var i = 0; i < tries; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump(const Duration(milliseconds: 50));
    if (f.evaluate().isNotEmpty) return;
  }
  fail('Не дождались: $f');
}

void main() {
  testWidgets('меню → сложность → забег: экраны видят контроллер', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});

    await t.pumpWidget(const SingularityApp());
    await waitFor(t, find.text('НОВЫЙ МИР'));

    await t.tap(find.text('НОВЫЙ МИР'));
    await waitFor(t, find.text('НАСКОЛЬКО ВЫ ХРАБРЫ?'));
    expect(find.text('ИНЖЕНЕР'), findsOneWidget);

    final start = find.text('ВКЛЮЧИТЬ ЯДРО');
    await t.scrollUntilVisible(start, 300, scrollable: find.byType(Scrollable).last);
    await t.ensureVisible(start);
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(start);
    await waitFor(t, find.textContaining('ЭПОХА: ГАРАЖ'));
    expect(find.text('ВОСХОД'), findsWidgets);

    // ждём, пока экран сложности уедет
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('АРХИТЕКТОР'), findsNothing);

    // вкладка агентов и найм
    await t.tap(find.text('Агенты'));
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.textContaining('СОЗДАТЬ АГЕНТА'));
    await waitFor(t, find.text('НОВЫЙ АГЕНТ'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100)); // шторка доезжает
    }
    await t.tap(find.text('Хакер'));
    await waitFor(t, find.text('Хакер-1'));

    // демонтируем приложение, чтобы остановить таймеры контроллера
    await t.pumpWidget(const SizedBox());
  });
}
