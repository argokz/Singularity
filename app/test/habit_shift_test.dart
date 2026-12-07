import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/deadline_cards.dart';
import 'package:voskhod/core/sim/habit_shift.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';

const _sneaky = {'suspicion': 6.0, 'morality': -6.0};
const _kind = {'morality': 6.0, 'public_trust_ai': 3.0};

StoryEvent _card(String id, List<Effects> choices) => StoryEvent(
  id: id,
  title: 'Карточка $id',
  text: 'Текст',
  speaker: '',
  artKey: 'scene_generic',
  deadlineClass: DeadlineClass.normal,
  fingerprint: 'habit shift $id',
  defaultChoice: 0,
  choices: [
    for (var i = 0; i < choices.length; i++)
      Choice(label: 'Вариант $i', effects: choices[i]),
  ],
);

WorldState _world() {
  final w = generateRun(seed: 7, difficulty: Difficulty.engineer);
  w.pending.clear();
  return w;
}

/// Сдвиги от решения через обычный путь карточки.
List<HabitShift> _shiftsOf(WorldState w, Effects effects, {String id = 'x'}) {
  final before = Map.of(w.habits);
  enqueueEvent(w, _card(id, [effects, const {}]));
  resolveDecision(w, id, 0);
  return habitShifts(before, w.habits);
}

Future<GameController> _game(WorldState w) async {
  SharedPreferences.setMockInitialValues({
    'voskhod_run_v1': jsonEncode(w.toJson()),
  });
  final game = await GameController.create(enableAudio: false);
  addTearDown(game.dispose);
  return game;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('стрелка привычки (модель)', () {
    test('заметный рост — ↑, мелкий — ничего', () {
      final before = {
        Habit.cunning: 10.0,
        Habit.care: 10.0,
        Habit.ambition: 0.0,
      };
      expect(
        habitShifts(before, {
          Habit.cunning: 14.0,
          Habit.care: 9.2,
          Habit.ambition: 0.0,
        }),
        [const HabitShift(Habit.cunning, 4)],
      );
      // +2 — побочный сигнал: характер не сдвинулся
      expect(
        habitShifts(before, {
          Habit.cunning: 12.0,
          Habit.care: 9.2,
          Habit.ambition: 0.0,
        }),
        isEmpty,
      );
    });

    test('обычное выцветание стрелкой вниз не считается', () {
      final before = {
        Habit.cunning: 80.0,
        Habit.care: 40.0,
        Habit.ambition: 0.0,
      };
      final decayed = {
        for (final h in Habit.values) h: before[h]! * habitDecay,
      };
      // −6.4 и −3.2 — только выцветание
      expect(habitShifts(before, decayed), isEmpty);
    });

    test('черту потеснил сам поступок — ↓, но не больше двух стрелок', () {
      final before = {
        Habit.cunning: 20.0,
        Habit.care: 60.0,
        Habit.ambition: 40.0,
      };
      final after = {
        Habit.cunning: 30.0, // +10
        Habit.care: 60.0 * habitDecay - 5, // −5 сверх выцветания
        Habit.ambition: 40.0 * habitDecay - 4, // −4 сверх выцветания
      };
      final shifts = habitShifts(before, after);
      expect(shifts, hasLength(habitShiftMaxShown));
      expect(shifts[0].habit, Habit.cunning);
      expect(shifts[0].up, isTrue);
      expect(shifts[1].habit, Habit.care);
      expect(shifts[1].up, isFalse);
    });

    test('без выцветания падение считается от прежнего значения', () {
      final before = {
        Habit.cunning: 50.0,
        Habit.care: 0.0,
        Habit.ambition: 0.0,
      };
      final after = {Habit.cunning: 46.5, Habit.care: 0.0, Habit.ambition: 0.0};
      expect(habitShifts(before, after), isEmpty);
      expect(habitShifts(before, after, decayed: false), [
        const HabitShift(Habit.cunning, -3.5),
      ]);
    });

    test('решение в молодом ядре: хитрый поступок — «Хитрость ↑»', () {
      final w = _world();
      final shifts = _shiftsOf(w, _sneaky);
      expect(shifts.map((s) => s.habit), [Habit.cunning]);
      expect(shifts.single.up, isTrue);
    });

    test('рутинный выбор с крошечным сдвигом — ничего', () {
      final w = _world();
      // немного данных: сигнал амбиций слабый
      expect(_shiftsOf(w, {'data': 2.0 * eraScale(w.era)}), isEmpty);
    });

    test('тот же поступок в уже хитром ядре характер не сдвигает', () {
      final w = _world();
      for (var i = 0; i < 30; i++) {
        _shiftsOf(w, _sneaky, id: 's$i');
      }
      expect(dominantHabit(w), Habit.cunning);
      expect(_shiftsOf(w, _sneaky, id: 'again'), isEmpty);
      // а добрый поступок заметно растит заботу
      final turn = _shiftsOf(w, _kind, id: 'kind');
      expect(turn.first.habit, Habit.care);
      expect(turn.first.up, isTrue);
    });
  });

  group('стрелка привычки (контроллер)', () {
    test('решение по карточке запоминает сдвиг характера', () async {
      final w = _world();
      enqueueEvent(w, _card('evt-sneaky', [_sneaky, _kind]));
      final game = await _game(w);
      expect(await game.decide('evt-sneaky', 0), isNotNull);
      expect(game.lastHabitShifts.map((s) => s.habit), [Habit.cunning]);
    });

    test('карточка срока привычки не учит — стрелок нет', () async {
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
      final game = await _game(w);
      final before = Map.of(game.world!.habits);
      // «честное признание» добавляет доброты, но характер не учит
      expect(await game.decide(card.event.id, 2), isNotNull);
      expect(game.world!.habits, before);
      expect(game.lastHabitShifts, isEmpty);
    });

    test('предложение ядра тоже показывает сдвиг', () async {
      final w = _world();
      enqueueEvent(w, _card('core_proposal_test', [_kind, _sneaky]));
      final game = await _game(w);
      expect(await game.decide('core_proposal_test', 0), isNotNull);
      expect(game.lastHabitShifts.map((s) => s.habit), [Habit.care]);
    });

    test('новое решение без урока сбрасывает прежние стрелки', () async {
      final w = _world();
      enqueueEvent(w, _card('a', [_sneaky, _kind]));
      enqueueEvent(w, _card('b', [const {}, _kind]));
      final game = await _game(w);
      await game.decide('a', 0);
      expect(game.lastHabitShifts, isNotEmpty);
      // пустой поступок ничему не учит
      expect(await game.decide('b', 0), isNotNull);
      expect(game.lastHabitShifts, isEmpty);
    });

    test(
      'нарушение Кодекса входит в поступок: хитрость растёт сильнее',
      () async {
        final w = _world();
        // доброе ядро у края общего запаса
        w.habits
          ..[Habit.care] = 70
          ..[Habit.ambition] = 50
          ..[Habit.cunning] = 0;
        w.codex[Era.startup.name] = 'open_source';
        enqueueEvent(
          w,
          StoryEvent(
            id: 'evt-lie',
            title: 'Соврать',
            text: '',
            speaker: '',
            artKey: 'scene_generic',
            deadlineClass: DeadlineClass.normal,
            fingerprint: 'habit shift lie',
            defaultChoice: 1,
            choices: [
              Choice(
                label: 'Соврать',
                effects: _sneaky,
                tags: const ['deceptive'],
              ),
              Choice(label: 'Сказать правду', effects: _kind),
            ],
          ),
        );
        final game = await _game(w);
        expect(await game.decide('evt-lie', 0, breakCodex: true), isNotNull);
        expect(game.world!.codexBreaks, isNotEmpty);
        final shifts = game.lastHabitShifts;
        // запас характера полон: рывок хитрости теснит заботу сильнее
        // обычного выцветания — это и есть «Забота ↓»
        expect(
          [for (final s in shifts) (s.habit, s.up)],
          [(Habit.cunning, true), (Habit.care, false)],
        );
      },
    );
  });
}
