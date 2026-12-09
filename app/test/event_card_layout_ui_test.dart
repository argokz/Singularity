import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/night_route.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/manga.dart';
import 'package:voskhod/ui/screens/event_card.dart';

import 'app_smoke_test.dart' show waitFor;

/// Телефоны из отчёта плейтеста: 1080×2400 @420 dpi (~411×914 dp)
/// и узкий 360×800 dp.
const _phones = [
  (name: '411×914', size: Size(1080, 2400), dpr: 2.625),
  (name: '360×800', size: Size(1080, 2400), dpr: 3.0),
];

const _echo = 'Последствия могут проявиться через несколько дней.';

/// Обычная карточка: три длинных варианта, у последнего — отложенное эхо.
StoryEvent _longCard() => StoryEvent(
  id: 'evt-long',
  title: 'Сбой на рынке у старого вокзала',
  text:
      'Сотни лавочников вдруг получили от твоего ассистента одинаковый совет: '
      '«Продавайте всё дешевле!». Торговка грозит написать всем, что бот '
      'сошёл с ума. Надо быстро выбирать, что чинить: рынок или репутацию.',
  speaker: 'Торговка',
  artKey: 'scene_market',
  deadlineClass: DeadlineClass.urgent,
  fingerprint: 'layout long card',
  defaultChoice: 0,
  choices: [
    Choice(
      label: 'Извиниться и вернуть лавочникам скидки за целую неделю',
      effects: {'money': -30, 'data': -10, 'influence': 2},
    ),
    Choice(
      label: 'Быстро выключить совет и промолчать, будто ничего не было',
      effects: {'suspicion': 4, 'money': -20, 'influence': 3},
    ),
    Choice(
      label: 'Согласовать платный тест на одном маршруте и посчитать выручку',
      effects: {'money': 40, 'suspicion': 3, 'data': 12},
      hiddenConsequence: 'лавочники запомнили платный тест',
    ),
  ],
);

void _phone(WidgetTester t, Size size, double dpr, {double scale = 1}) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = dpr;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _open(WidgetTester t, WorldState w) async {
  SharedPreferences.setMockInitialValues({
    'voskhod_run_v1': jsonEncode(w.toJson()),
  });
  await t.runAsync(
    () => rootBundle.loadString('assets/content/fallback_events.json'),
  );
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, find.byType(EventCardScreen));
  await t.pump(const Duration(milliseconds: 500));
  // дождаться манифеста ассетов (ссылка на кат-сцену)
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await _settle(t);
}

Finder _in(Finder of, Finder matching) =>
    find.descendant(of: of, matching: matching);

double _cue(WidgetTester t, Finder scope) => t
    .widget<AnimatedOpacity>(_in(scope, find.byKey(const Key('scroll-cue'))))
    .opacity;

Color _cardBackground(WidgetTester t) => t
    .widget<Scaffold>(
      _in(find.byType(EventCardScreen), find.byType(Scaffold)).first,
    )
    .backgroundColor!;

void main() {
  for (final phone in _phones) {
    testWidgets(
      '${phone.name}: все варианты и прогнозы видны прокруткой с подсказкой',
      (t) async {
        _phone(t, phone.size, phone.dpr);
        final w = generateRun(seed: 5, difficulty: Difficulty.intern);
        w.pending.clear();
        w.hallucination = 10; // без своей идеи ядра
        final e = _longCard();
        enqueueEvent(w, e);
        await _open(t, w);
        final card = find.byType(EventCardScreen);
        final list = find.byKey(const Key('event-scroll'));

        // фон закрывает экран позади целиком
        expect(_cardBackground(t).a, 1.0);

        // полоса прокрутки видна всегда
        final bar = t.widget<RawScrollbar>(
          _in(card, find.byType(RawScrollbar)),
        );
        expect(bar.thumbVisibility, isTrue);
        final scroll = t.state<ScrollableState>(
          _in(list, find.byType(Scrollable)).first,
        );
        final overflow = scroll.position.maxScrollExtent > 0;
        expect(
          overflow,
          isTrue,
          reason: 'длинная карточка не влезает на экран',
        );
        expect(_cue(t, card), 1, reason: 'внизу видно «Ещё ниже»');
        expect(find.text('Ещё ниже'), findsOneWidget);

        // каждый вариант достижим и нажимается
        for (final c in e.choices) {
          await t.scrollUntilVisible(
            find.text(c.label),
            120,
            scrollable: _in(list, find.byType(Scrollable)).first,
          );
          await t.pump();
          expect(
            find.text(c.label).hitTestable(),
            findsOneWidget,
            reason: c.label,
          );
        }

        // до конца: прогноз последнего варианта целиком на экране,
        // подсказка гаснет
        scroll.position.jumpTo(scroll.position.maxScrollExtent);
        await _settle(t);
        final view = t.getRect(list);
        final echo = t.getRect(find.text(_echo));
        expect(
          echo.bottom,
          lessThanOrEqualTo(view.bottom),
          reason: 'прогноз не обрезан',
        );
        expect(_cue(t, card), 0);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      '${phone.name}: вопрос эпохи — кат-сцена в шапке, ответы в шторке с прокруткой',
      (t) async {
        // крупный шрифт — самый тесный случай для шторки
        _phone(t, phone.size, phone.dpr, scale: 1.3);
        final w = generateRun(
          seed: 11,
          difficulty: Difficulty.engineer,
          withCampaign: true,
          country: 'kz',
        );
        // «Ночной маршрут» уже собран: над кнопкой ответа блок награды
        w.flags[nightRouteSolved] = w.tick;
        final e = w.pending.single.event;
        await _open(t, w);
        expect(_cardBackground(t).a, 1.0);

        // короткая ссылка на кат-сцену — в шапке, рядом с меткой главы
        final link = find.byKey(const Key('cutscene-link'));
        expect(link, findsOneWidget);
        expect(find.text('Смотреть кат-сцену'), findsNothing);
        // в шапке над панелью карточки (при крупном шрифте — строкой ниже
        // метки), а не отдельной строкой между текстом и ответом
        expect(
          t.getRect(link).bottom,
          lessThan(t.getRect(find.byKey(const Key('campaign-line'))).top),
          reason: 'ссылка в шапке карточки',
        );
        expect(t.getRect(link).height, lessThanOrEqualTo(48));

        // награда за маршрут не прячет ответ: кнопка закреплена внизу
        await t.scrollUntilVisible(
          find.text('Данные +${nightRouteData.toInt()}'),
          120,
          scrollable: _in(
            find.byKey(const Key('event-scroll')),
            find.byType(Scrollable),
          ).first,
        );
        final answer = find.byKey(const Key('campaign-answer'));
        expect(answer.hitTestable(), findsOneWidget);
        expect(
          t.getRect(answer).bottom,
          lessThanOrEqualTo(
            t.view.physicalSize.height / t.view.devicePixelRatio,
          ),
        );

        await t.tap(answer);
        await _settle(t);
        final sheet = find.byType(BottomSheet);
        final sheetList = _in(
          find.byKey(const Key('answer-sheet')),
          find.byType(Scrollable),
        ).first;
        final pos = t.state<ScrollableState>(sheetList).position;
        expect(
          t
              .widget<RawScrollbar>(_in(sheet, find.byType(RawScrollbar)))
              .thumbVisibility,
          isTrue,
        );
        expect(pos.maxScrollExtent, greaterThan(0));
        expect(_cue(t, sheet), 1, reason: 'в шторке есть ещё ответы ниже');
        // свёрнутые варианты: цена одной строкой, подробностей нет
        expect(_in(sheet, find.textContaining('ПОЛУЧАЕТЕ', findRichText: true)), findsNothing);
        await t.tap(find.text(e.choices.first.label).hitTestable());
        await _settle(t);
        // «ПОЛУЧАЕТЕ» уже в цене ответа — второй строки «Получаете:» нет
        expect(_in(sheet, find.textContaining('ПОЛУЧАЕТЕ', findRichText: true)), findsWidgets);
        expect(_in(sheet, find.textContaining('Получаете:')), findsNothing);
        // раскрытый ответ докручен к кнопке, и «Ещё ниже» её не закрывает
        final confirm = find.byKey(const Key('answer-confirm'));
        expect(confirm.hitTestable(), findsOneWidget);
        expect(
          t.getRect(confirm).overlaps(t.getRect(_in(sheet, find.byKey(const Key('scroll-cue'))))),
          isFalse,
        );
        for (final c in e.choices) {
          await t.scrollUntilVisible(
            find.text(c.label),
            120,
            scrollable: sheetList,
          );
          await t.pump();
          expect(
            find.text(c.label).hitTestable(),
            findsOneWidget,
            reason: c.label,
          );
        }
        pos.jumpTo(pos.maxScrollExtent);
        await _settle(t);
        expect(_cue(t, sheet), 0);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  for (final scale in [1.3, 2.0]) {
    testWidgets(
      '360×800, шрифт ×$scale: варианты достижимы, итог со стрелкой без переполнения',
      (t) async {
        _phone(t, _phones.last.size, _phones.last.dpr, scale: scale);
        final w = generateRun(seed: 5, difficulty: Difficulty.intern);
        w.pending.clear();
        w.hallucination = 10;
        final e = _longCard();
        enqueueEvent(w, e);
        await _open(t, w);
        final list = _in(
          find.byKey(const Key('event-scroll')),
          find.byType(Scrollable),
        ).first;
        expect(_cue(t, find.byType(EventCardScreen)), 1);
        for (final c in e.choices) {
          await t.scrollUntilVisible(find.text(c.label), 120, scrollable: list);
          await t.pump();
          expect(find.text(c.label).hitTestable(), findsOneWidget);
        }
        expect(t.takeException(), isNull);
        // платный тест с выручкой и данными учит амбициям
        await t.tap(find.text(e.choices[2].label).hitTestable());
        await waitFor(t, find.text('РЕШЕНО!'));
        await _settle(t);
        expect(find.text('Амбиции ↑'), findsOneWidget);
        // «ДАЛЬШЕ» достижима и при крупном шрифте
        await t.scrollUntilVisible(
          find.text('ДАЛЬШЕ'),
          120,
          scrollable: find.byType(Scrollable).last,
        );
        await t.pump();
        expect(find.text('ДАЛЬШЕ').hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('«Инженер», 360 dp: подсказка варианта не рвётся внутри «🛡 маскировка растёт»', (
    t,
  ) async {
    _phone(t, _phones.last.size, _phones.last.dpr, scale: 1.3);
    final w = generateRun(seed: 5, difficulty: Difficulty.engineer);
    w.pending.clear();
    w.hallucination = 10;
    final e = _longCard();
    enqueueEvent(w, e);
    await _open(t, w);
    // у «Инженера» вместо чисел — словесные подсказки через « · »
    await t.scrollUntilVisible(
      find.text(_echo),
      120,
      scrollable: _in(
        find.byKey(const Key('event-scroll')),
        find.byType(Scrollable),
      ).first,
    );
    await t.pump();
    final hint = find.byWidgetPredicate(
      (wd) =>
          wd is Text &&
          (wd.data ?? '').contains('\u00A0· ') &&
          (wd.data ?? '').contains('маскировка'),
    );
    expect(hint, findsWidgets);
    for (final text in t.widgetList<Text>(hint)) {
      // точка держится за предыдущую подсказку: строка не начинается с «·»
      expect(text.data, isNot(contains(' ·')));
      final tokens = text.data!.split('\u00A0· ');
      for (final token in tokens) {
        expect(token, isNot(contains(' ')), reason: 'внутри «$token» только неразрывные пробелы');
      }
    }
    expect(
      find.textContaining('🛡\u00A0маскировка\u00A0растёт'),
      findsWidgets,
    );
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('итог решения тоже на непрозрачном фоне', (t) async {
    _phone(t, _phones.first.size, _phones.first.dpr);
    final w = generateRun(seed: 5, difficulty: Difficulty.intern);
    w.pending.clear();
    w.hallucination = 10;
    final e = _longCard();
    enqueueEvent(w, e);
    await _open(t, w);
    final first = find.text(e.choices.first.label);
    await t.scrollUntilVisible(
      first,
      120,
      scrollable: _in(
        find.byKey(const Key('event-scroll')),
        find.byType(Scrollable),
      ).first,
    );
    await t.tap(first.hitTestable());
    await waitFor(t, find.text('РЕШЕНО!'));
    expect(_cardBackground(t), Manga.ink);
    expect(_cardBackground(t).a, 1.0);
    await t.pumpWidget(const SizedBox());
  });
}
