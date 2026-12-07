import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/deadline_cards.dart';
import 'package:voskhod/core/sim/habit_shift.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/habit_shift_view.dart';
import 'package:voskhod/ui/screens/event_card.dart';
import 'package:voskhod/ui/swipe_choice.dart';

import 'app_smoke_test.dart' show answerCampaign, waitFor;

const _sneaky = {'suspicion': 6.0, 'morality': -6.0};
const _kind = {'morality': 6.0, 'public_trust_ai': 3.0};

StoryEvent _card(String id, List<Effects> effects) => StoryEvent(
  id: id,
  title: 'Ночной склад',
  text: 'Сторож ушёл, а дверь склада осталась открытой.',
  speaker: 'Стажёр',
  artKey: 'scene_office',
  deadlineClass: DeadlineClass.normal,
  fingerprint: 'habit ui $id',
  defaultChoice: 0,
  choices: [
    for (var i = 0; i < effects.length; i++)
      Choice(label: 'Вариант номер ${i + 1}', effects: effects[i]),
  ],
);

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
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
}

Future<void> _tapChoice(WidgetTester t, String label) async {
  final choice = find.text(label);
  await t.scrollUntilVisible(
    choice,
    120,
    scrollable: find
        .descendant(
          of: find.byKey(const Key('event-scroll')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await t.pump(const Duration(milliseconds: 100));
  await t.tap(choice.hitTestable());
  await waitFor(t, find.text('РЕШЕНО!'));
}

/// «ДАЛЬШЕ»: карточка закрывается, и только потом приложение убирается.
Future<void> _close(WidgetTester t) async {
  await t.tap(find.text('ДАЛЬШЕ'));
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
  await t.pumpWidget(const SizedBox());
}

WorldState _world() {
  final w = generateRun(seed: 5, difficulty: Difficulty.intern);
  w.pending.clear();
  // своя идея ядра не нужна: варианты считаем по порядку
  w.hallucination = 10;
  return w;
}

void main() {
  group('стрелка привычки на итоге решения', () {
    testWidgets(
      'обычная карточка: «Хитрость ↑» словом, стрелкой и для диктора',
      (t) async {
        _phone(t);
        final semantics = t.ensureSemantics();
        final w = _world();
        enqueueEvent(w, _card('evt-three', [_kind, _sneaky, const {}]));
        await _open(t, w);
        await _tapChoice(t, 'Вариант номер 2');
        expect(find.text('Хитрость ↑'), findsOneWidget);
        expect(find.text('ХАРАКТЕР ЯДРА'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Характер ядра: хитрость выросла.'),
          findsOneWidget,
        );
        // цвет — тот же, что у полосы черты на вкладке «Ядро»
        final chip = t.widget<Container>(
          find.byKey(const Key('habit-shift-cunning')),
        );
        final border = (chip.decoration! as BoxDecoration).border! as Border;
        expect(border.top.color, habitColors[Habit.cunning]);
        semantics.dispose();
        await _close(t);
      },
    );

    testWidgets('поступок без урока — итог без стрелок', (t) async {
      _phone(t);
      final w = _world();
      enqueueEvent(w, _card('evt-plain', [_kind, _sneaky, const {}]));
      await _open(t, w);
      await _tapChoice(t, 'Вариант номер 3');
      expect(find.byKey(const Key('habit-shift')), findsNothing);
      expect(find.text('ХАРАКТЕР ЯДРА'), findsNothing);
      await _close(t);
    });

    testWidgets('свайп карточки тоже показывает стрелку', (t) async {
      _phone(t);
      final w = _world();
      enqueueEvent(w, _card('evt-swipe-habit', [_sneaky, _kind]));
      await _open(t, w);
      final card = find.byType(SwipeChoice);
      final g = await t.startGesture(t.getCenter(card));
      await g.moveBy(const Offset(40, 0));
      await g.moveBy(const Offset(160, 0));
      await t.pump();
      await g.up();
      await waitFor(t, find.text('РЕШЕНО!'));
      expect(find.text('Забота ↑'), findsOneWidget);
      await _close(t);
    });

    testWidgets('вопрос эпохи из шторки: стрелка как у контроллера', (t) async {
      _phone(t);
      final w = generateRun(
        seed: 11,
        difficulty: Difficulty.engineer,
        withCampaign: true,
        country: 'kz',
      );
      final question = w.pending.single.event;
      await _open(t, w);
      await answerCampaign(t, question.choices.first.label);
      await waitFor(t, find.text('РЕШЕНО!'));
      final game = GameScope.read(t.element(find.text('РЕШЕНО!')));
      final shifts = game.lastHabitShifts;
      expect(shifts, isNotEmpty, reason: 'первый ответ учит молодое ядро');
      for (final s in shifts) {
        expect(find.text(habitShiftLabel(s)), findsOneWidget);
      }
      // обещание и стрелка помещаются на одном итоге
      expect(find.byKey(const Key('result-promise')), findsOneWidget);
      await _close(t);
    });

    testWidgets('карточка срока: решение без стрелок привычек', (t) async {
      _phone(t);
      final w = _world()
        ..tick = 20
        ..res.money = 400
        ..res.mask = 60;
      w.goal = EraGoal(
        templateId: 'garage_money',
        startTick: 0,
        deadlineTick: w.tick + 3,
      );
      expect(deliverDeadlineCard(w), isTrue);
      final card = w.pending.singleWhere((p) => isDeadlineCard(p.event.id));
      await _open(t, w);
      await _tapChoice(t, card.event.choices[2].label);
      expect(find.byKey(const Key('habit-shift')), findsNothing);
      await _close(t);
    });
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('360 dp, шрифт ×$scale: две стрелки без переполнения', (
      t,
    ) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 3.0; // 360 dp
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Padding(
              // поля итога решения
              padding: const EdgeInsets.all(24),
              child: HabitShiftRow(const [
                HabitShift(Habit.cunning, 6),
                HabitShift(Habit.ambition, -4),
              ]),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);
      expect(find.text('Хитрость ↑'), findsOneWidget);
      expect(find.text('Амбиции ↓'), findsOneWidget);
    });
  }

  test('фраза для диктора склоняется по роду и числу', () {
    expect(
      habitShiftSpeech(const [
        HabitShift(Habit.ambition, 5),
        HabitShift(Habit.care, -4),
      ]),
      'Характер ядра: амбиции выросли, забота ослабла.',
    );
    expect(
      habitShiftSpeech(const [HabitShift(Habit.ambition, -4)]),
      'Характер ядра: амбиции ослабли.',
    );
    expect(habitShiftLabel(const HabitShift(Habit.care, -4)), 'Забота ↓');
  });
}
