import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/main.dart';

Future<void> waitFor(WidgetTester t, Finder f, {int tries = 40}) async {
  for (var i = 0; i < tries; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pump(const Duration(milliseconds: 50));
    if (f.evaluate().isNotEmpty) return;
  }
  fail('Не дождались: $f');
}

/// Вопрос эпохи: закреплённая кнопка «Ответить …» → вариант в шторке →
/// «Выбрать этот ответ».
Future<void> answerCampaign(WidgetTester t, String label) async {
  await t.tap(find.byKey(const Key('campaign-answer')));
  final choice = find.text(label);
  await waitFor(t, choice);
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 60)); // шторка доезжает
  }
  await t.scrollUntilVisible(
    choice,
    120,
    scrollable: find
        .descendant(
          of: find.byKey(const Key('answer-sheet')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await t.pump(const Duration(milliseconds: 100));
  // нажатие раскрывает цену, решение — кнопкой подтверждения
  await t.tap(choice.hitTestable());
  final confirm = find.byKey(const Key('answer-confirm'));
  await waitFor(t, confirm);
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 60)); // прокрутка к кнопке
  }
  await t.tap(confirm.hitTestable());
}

void main() {
  testWidgets('меню → сложность → забег: экраны видят контроллер', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});

    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('НОВЫЙ МИР'));

    await t.tap(find.text('НОВЫЙ МИР'));
    await waitFor(t, find.text('НАСКОЛЬКО ВЫ ХРАБРЫ?'));
    // сложность — ниже облика, родины и основателя
    await t.scrollUntilVisible(
      find.text('ИНЖЕНЕР'),
      300,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('ИНЖЕНЕР'), findsOneWidget);
    expect(find.text('ОБЛИК ЯДРА'), findsNothing, reason: 'прокручено вниз');

    final start = find.text('ВКЛЮЧИТЬ ЯДРО');
    // кнопка запуска закреплена внизу экрана — прокручивать не нужно
    await t.ensureVisible(start);
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(start);
    await waitFor(t, find.textContaining('ЭПОХА: ГАРАЖ'));
    final started = GameScope.read(t.element(find.textContaining('ЭПОХА: ГАРАЖ')));
    expect(started.world!.core.name, 'ВОСХОД');

    // ждём, пока экран сложности уедет
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('АРХИТЕКТОР'), findsNothing);

    await waitFor(t, find.text('ВОПРОС ЭПОХИ'));
    expect(find.text('Договор на салфетке'), findsWidgets);
    // в «Сессии» время стоит: строки про истекающий срок нет, она бы путала
    expect(find.textContaining('Если срок истечёт'), findsNothing);
    expect(find.textContaining('Время стоит'), findsOneWidget);
    // ответ закреплён под пальцем: прокручивать карточку не нужно
    await answerCampaign(t, 'Дать жителям право проверять пилот');
    await waitFor(t, find.text('РЕШЕНО!'));
    expect(find.byKey(const Key('result-promise')), findsOneWidget);
    await t.tap(find.text('ДАЛЬШЕ'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }

    // вкладка агентов и найм
    await t.tap(find.text('Агенты'));
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.textContaining('СОЗДАТЬ АГЕНТА'));
    await waitFor(t, find.text('НОВЫЙ АГЕНТ'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100)); // шторка доезжает
    }
    await t.tap(find.text('Хакер'));
    final game = GameScope.read(t.element(find.text('Агенты')));
    for (var i = 0; i < 20 && game.world!.agents.isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    // имя выбирается из пула по роду
    final hacker = game.world!.agents.single;
    expect(hacker.name, isNot(contains('Хакер')));
    await waitFor(t, find.text(hacker.name));

    await t.tap(find.text('Карта'));
    await t.pump(const Duration(milliseconds: 100));
    final region = game.world!.regions.first;
    final pin = find.byTooltip('${region.name}: ${region.control.round()}%');
    await t.tap(pin);
    await waitFor(t, find.text('ОТПРАВИТЬ АГЕНТА'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Штаб: ${game.world!.startCity}'), findsOneWidget);
    await t.tap(find.text('ОТПРАВИТЬ АГЕНТА'));
    await waitFor(t, find.text('КОГО ОТПРАВИТЬ?'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.text(hacker.name));
    await waitFor(t, find.text('${hacker.name}: ЗАДАНИЕ'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.text(region.name).hitTestable().last);
    await waitFor(t, find.text('Заданий в пути: 1'));

    await t.tap(find.text('Лента'));
    await waitFor(t, find.text('КОНТРАКТЫ'));
    await t.tap(find.text('ПРИНЯТЬ'));
    await waitFor(t, find.text('АКТИВНЫЙ КОНТРАКТ'));
    expect(game.world!.contract, isNotNull);

    // демонтируем приложение, чтобы остановить таймеры контроллера
    await t.pumpWidget(const SizedBox());
  });
}
