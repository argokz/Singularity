import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/world_content.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/ru_plural.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/activities/turing.dart';
import 'package:voskhod/ui/manga.dart';
import 'package:voskhod/ui/screens/new_world_parts.dart';

import 'app_smoke_test.dart' show waitFor;

/// Телефон 360 × 780 dp, звук выключен, забег на паузе без карточек.
Future<GameController> _openRun(WidgetTester t, {double textScale = 1.0}) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  SharedPreferences.setMockInitialValues({});
  await t.runAsync(() => rootBundle.loadString('assets/content/fallback_events.json'));
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, find.text('НОВЫЙ МИР'));
  final game = GameScope.read(t.element(find.text('НОВЫЙ МИР')));
  await game.startRun(Difficulty.engineer, 'Тест');
  await waitFor(t, find.text('ВОПРОС ЭПОХИ'));
  game.world!.pending.clear();
  t.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
  game.setSpeed(0);
  await _settle(t);
  return game;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Заливка кнопки — цвет её AnimatedContainer.
Color _fill(WidgetTester t, Finder button) {
  final box = t.widget<AnimatedContainer>(find.descendant(of: button, matching: find.byType(AnimatedContainer)));
  return (box.decoration! as BoxDecoration).color!;
}

List<BoxShadow> _shadow(WidgetTester t, Finder button) {
  final box = t.widget<AnimatedContainer>(find.descendant(of: button, matching: find.byType(AnimatedContainer)));
  return (box.decoration! as BoxDecoration).boxShadow ?? const [];
}

Color _labelColor(WidgetTester t, Finder button, String label) =>
    t.widget<Text>(find.descendant(of: button, matching: find.text(label))).style!.color!;

void main() {
  group('ruPlural', () {
    String w(int n) => ruPlural(n, 'основатель', 'основателя', 'основателей');

    test('1, 21, 101 — один; 2–4, 22–24 — несколько; 5–20, 11–14 — много', () {
      expect([for (final n in [1, 21, 31, 101]) w(n)], everyElement('основатель'));
      expect([for (final n in [2, 3, 4, 22, 23, 24, 102]) w(n)], everyElement('основателя'));
      expect([for (final n in [0, 5, 9, 10, 11, 12, 13, 14, 15, 20, 25, 111, 112]) w(n)], everyElement('основателей'));
    });

    test('подпись о закрытых основателях склоняется и глагол согласован', () {
      expect(lockedFoundersText(1), 'Ещё 1 основатель откроется наследием ядра.');
      expect(lockedFoundersText(3), 'Ещё 3 основателя откроются наследием ядра.');
      expect(lockedFoundersText(5), 'Ещё 5 основателей откроются наследием ядра.');
      expect(lockedFoundersText(11), 'Ещё 11 основателей откроются наследием ядра.');
      expect(lockedFoundersText(21), 'Ещё 21 основатель откроется наследием ядра.');
      expect(lockedFoundersText(22), 'Ещё 22 основателя откроются наследием ядра.');
    });
  });

  group('turingReactionLine', () {
    test('плейтест: без второго имени и вложенных «ёлочек»', () {
      final line = turingReactionLine(
        'Зинаида Петровна',
        'Зинаида смеётся: «Вот! Сначала стесняется, потом просит добавки. Настоящий человек!»',
      );
      expect(line, 'Зинаида смеётся: «Вот! Сначала стесняется, потом просит добавки. Настоящий человек!»');
      expect('Зинаида'.allMatches(line), hasLength(1));
      expect(line, isNot(contains('»»')));
    });

    test('чистая речь подписывается именем', () {
      expect(turingReactionLine('Капитан Гриша', 'Хм. Ну допустим.'), 'Капитан Гриша: «Хм. Ну допустим.»');
    });

    test('речь в кавычках не оборачивается второй раз', () {
      expect(turingReactionLine('Доцент Кнопкин', '«Слишком гладко.»'), 'Доцент Кнопкин: «Слишком гладко.»');
      expect(turingReactionLine('Доцент Кнопкин', '"Слишком гладко."'), 'Доцент Кнопкин: «Слишком гладко.»');
    });

    test('цитата внутри реплики — в „лапках“', () {
      expect(
        turingReactionLine('Лиза, 12 лет', 'Мой брат тоже говорит «ну такое».'),
        'Лиза, 12 лет: «Мой брат тоже говорит „ну такое“.»',
      );
      expect(
        turingReactionLine('Лиза, 12 лет', '«Да» и «нет» — вот и весь ответ?'),
        'Лиза, 12 лет: «„Да“ и „нет“ — вот и весь ответ?»',
      );
    });

    test('пустая реакция не превращается в «Имя: «»»', () {
      expect(turingReactionLine('Капитан Гриша', ''), '');
      expect(turingReactionLine('Капитан Гриша', '  \n '), '');
    });

    test('слово, которое только начинается с имени, — не подпись', () {
      expect(turingReactionLine('Лиза, 12 лет', 'Лизавета бы поверила.'), 'Лиза, 12 лет: «Лизавета бы поверила.»');
    });
  });

  group('MangaButton: неактивная кнопка читается, но не похожа на активную', () {
    const cases = [
      (Manga.paper, Manga.ink),
      (Manga.acid, Manga.ink),
      (Manga.teal, Manga.ink),
      (Manga.danger, Manga.ink),
      (Manga.pulse, Manga.paper),
      (Manga.graphite, Manga.paper),
      (Manga.ink, Manga.acid),
    ];

    for (final (color, text) in cases) {
      testWidgets('цвет $color', (t) async {
        await t.pumpWidget(MaterialApp(
          home: Scaffold(
            backgroundColor: Manga.ink,
            body: Column(children: [
              MangaButton('АКТИВНА', key: const Key('on'), color: color, textColor: text, onPressed: () {}),
              MangaButton('НЕАКТИВНА', key: const Key('off'), color: color, textColor: text),
            ]),
          ),
        ));
        final on = find.byKey(const Key('on')), off = find.byKey(const Key('off'));
        // без полупрозрачности: на тёмном фоне она топила чёрный текст
        expect(find.descendant(of: off, matching: find.byType(Opacity)), findsNothing);
        final fill = _fill(t, off);
        expect(fill, isNot(color), reason: 'заливка приглушена');
        expect(_shadow(t, off), isEmpty, reason: 'плоская, без тени');
        expect(_shadow(t, on), isNotEmpty);
        expect(_fill(t, on), color);
        expect(
          MangaButton.contrastRatio(fill, _labelColor(t, off, 'НЕАКТИВНА')),
          greaterThanOrEqualTo(4.5),
        );
      });
    }

    testWidgets('disabledColor оставляет выбранный вариант ярким', (t) async {
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: MangaButton('ВЫБРАН', key: Key('b'), color: Manga.paper, disabledColor: Manga.teal)),
      ));
      expect(_fill(t, find.byKey(const Key('b'))), Manga.teal);
      expect(_shadow(t, find.byKey(const Key('b'))), isEmpty);
    });
  });

  testWidgets('Тест Тьюринга: плашка судьи не наезжает, ответы читаются, реакция без двойного имени', (t) async {
    await _openRun(t);
    t.state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => const TuringScreen()));
    await waitFor(t, find.byType(Tag));
    await _settle(t);

    final tag = find.byType(Tag);
    expect(find.ancestor(of: tag, matching: find.byType(Align)), findsWidgets);
    final tagRect = t.getRect(tag);
    final screen = t.getSize(find.byType(Scaffold).last);
    expect(tagRect.width, lessThan(screen.width - 40), reason: 'плашка по ширине имени');
    // поворот −0.05 рад опускает левый нижний угол на w/2·sin(0.05)
    final tagBottom = tagRect.bottom + tagRect.width / 2 * math.sin(0.05);
    final persona = find.byWidgetPredicate(
      (w) => w is Text && w.style?.fontSize == 13 && w.style?.color == Manga.paper && w.style?.fontStyle == FontStyle.italic,
    );
    expect(tagBottom, lessThanOrEqualTo(t.getRect(persona).top));

    final buttons = find.byWidgetPredicate((w) => w is MangaButton && w.expand && w.fontSize == 15);
    expect(buttons, findsNWidgets(3));
    final labels = [for (final e in buttons.evaluate()) (e.widget as MangaButton).label];
    await t.ensureVisible(buttons.first);
    await t.tap(find.text(labels.first), warnIfMissed: false);
    await _settle(t);

    for (var i = 0; i < 3; i++) {
      final b = buttons.at(i);
      expect(t.widget<MangaButton>(b).onPressed, isNull);
      expect(find.descendant(of: b, matching: find.byType(Opacity)), findsNothing);
      final fill = _fill(t, b);
      expect(MangaButton.contrastRatio(fill, _labelColor(t, b, labels[i])), greaterThanOrEqualTo(4.5), reason: labels[i]);
      if (i == 0) {
        expect(fill, anyOf(Manga.teal, Manga.danger), reason: 'выбранный горит цветом оценки');
        expect(find.descendant(of: b, matching: find.byIcon(Icons.check)), findsOneWidget);
      } else {
        expect(fill, MangaButton.mutedFill(Manga.paper), reason: 'невыбранные приглушены');
        // и всё ещё видны на чёрном фоне экрана
        expect(MangaButton.contrastRatio(fill, Manga.ink), greaterThanOrEqualTo(4.5));
      }
    }

    final judge = t.widget<Tag>(tag).text;
    final reaction = find.byWidgetPredicate(
      (w) => w is Text && (w.data ?? '').startsWith(judge.split(RegExp(r'[ ,]')).first) && w.data!.contains('«'),
    );
    expect(reaction, findsOneWidget);
    final text = t.widget<Text>(reaction).data!;
    expect(text, isNot(contains('»»')));
    expect(text, isNot(contains('««')));
    expect(t.takeException(), isNull);
  });

  testWidgets('Агенты: кнопка без двойного плюса, на лимите приглушена и объясняет', (t) async {
    final game = await _openRun(t);
    final w = game.world!;
    await t.tap(find.text('Агенты'));
    await _settle(t);
    final hire = find.widgetWithText(MangaButton, 'СОЗДАТЬ АГЕНТА  (0/${agentLimit(w)})');
    expect(hire, findsOneWidget);
    expect(t.widget<MangaButton>(hire).onPressed, isNotNull);
    expect(find.textContaining('+ СОЗДАТЬ'), findsNothing);

    w.res.money = 1e6;
    while (w.activeAgents.length < agentLimit(w)) {
      final r = await t.runAsync(() => game.hire(AgentClass.hacker, ''));
      expect(r!.ok, isTrue, reason: r.message);
    }
    await _settle(t);

    final limit = agentLimit(w);
    final full = find.widgetWithText(MangaButton, 'КОМАНДА ПОЛНАЯ  ($limit/$limit)');
    expect(full, findsOneWidget);
    expect(t.widget<MangaButton>(full).onPressed, isNull);
    expect(_fill(t, full), isNot(Manga.acid), reason: 'не кислотная');
    expect(find.text('Новые места появятся в следующей эпохе.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets('Тест Тьюринга и вкладка агентов без переполнений при шрифте ×$scale на 360 dp', (t) async {
      final game = await _openRun(t, textScale: scale);
      final w = game.world!;

      await t.tap(find.text('Агенты'));
      await _settle(t);
      expect(t.takeException(), isNull);
      w.res.money = 1e6;
      while (w.activeAgents.length < agentLimit(w)) {
        final r = await t.runAsync(() => game.hire(AgentClass.hacker, ''));
        expect(r!.ok, isTrue, reason: r.message);
      }
      await _settle(t);
      expect(find.textContaining('КОМАНДА ПОЛНАЯ'), findsOneWidget);
      // карточки агентов (лояльность, кнопки) тоже влезают
      await t.scrollUntilVisible(find.textContaining('лояльность').last, 200, scrollable: find.byType(Scrollable).last);
      await _settle(t);
      expect(t.takeException(), isNull);

      t.state<NavigatorState>(find.byType(Navigator).first)
          .push(MaterialPageRoute<void>(builder: (_) => const TuringScreen()));
      await waitFor(t, find.byType(Tag));
      await _settle(t);
      final tag = find.byType(Tag);
      final tagRect = t.getRect(tag);
      final persona = find.byWidgetPredicate(
        (w) => w is Text && w.style?.fontSize == 13 && w.style?.color == Manga.paper && w.style?.fontStyle == FontStyle.italic,
      );
      expect(tagRect.bottom + tagRect.width / 2 * math.sin(0.05), lessThanOrEqualTo(t.getRect(persona).top));
      expect(tagRect.right, lessThanOrEqualTo(360));

      final buttons = find.byWidgetPredicate((w) => w is MangaButton && w.expand && w.fontSize == 15);
      await t.ensureVisible(buttons.first);
      await t.tap(buttons.first, warnIfMissed: false);
      await _settle(t);
      expect(t.widget<MangaButton>(buttons.first).onPressed, isNull);
      await t.scrollUntilVisible(find.textContaining('Человечность'), 200, scrollable: find.byType(Scrollable).last);
      await _settle(t);
      expect(t.takeException(), isNull);
    });
  }
}
