import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/ai_lines.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/ui/ai_orb.dart';

StoryEvent _event(String id, {int choices = 3, int defaultChoice = 2, String aiComment = ''}) =>
    StoryEvent(
      id: id,
      title: 'Тестовая карточка $id',
      text: 'Соседский кот принёс флешку.',
      speaker: 'Кот',
      artKey: 'scene_generic',
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'кот приносит флешку $id',
      defaultChoice: defaultChoice,
      aiComment: aiComment,
      choices: [
        Choice(label: 'Помочь соседям', effects: {'morality': 6, 'influence': 5}),
        Choice(label: 'Тихо скопировать', effects: {'suspicion': 4, 'morality': -4}),
        Choice(label: 'Продать находку', effects: {'money': 40, 'data': 20}),
        Choice(label: 'Ещё вариант', effects: {'data': 5}),
      ].take(choices).toList(),
    );

WorldState _world() {
  final w = generateRun(seed: 7, difficulty: Difficulty.engineer);
  w.pending.clear();
  return w;
}

WorldState _roundTrip(WorldState w) =>
    WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('привычки ядра', () {
    test('растут из решений игрока', () {
      final w = _world();
      expect(w.habits.values, everyElement(0));
      expect(dominantHabit(w), isNull);

      for (var i = 0; i < 3; i++) {
        enqueueEvent(w, _event('care$i'));
        resolveDecision(w, 'care$i', 0);
      }
      expect(w.habits[Habit.care], greaterThan(habitDominantMin));
      expect(dominantHabit(w), Habit.care);

      for (var i = 0; i < 6; i++) {
        enqueueEvent(w, _event('cun$i'));
        resolveDecision(w, 'cun$i', 1);
      }
      expect(dominantHabit(w), Habit.cunning);

      for (var i = 0; i < 12; i++) {
        enqueueEvent(w, _event('amb$i'));
        resolveDecision(w, 'amb$i', 2);
      }
      expect(dominantHabit(w), Habit.ambition);
      for (final v in w.habits.values) {
        expect(v, inInclusiveRange(0, 100));
      }
    });

    test('характер виден в настроении ядра и в его репликах', () {
      final w = _world();
      w.habits[Habit.care] = 40;
      expect(moodFor(suspicion: 40, morality: 0, habit: dominantHabit(w)), OrbMood.kind);
      expect(moodFor(suspicion: 40, morality: 0), OrbMood.calm);
      // мораль и тревога важнее привычки
      expect(moodFor(suspicion: 80, morality: 0, habit: Habit.care), OrbMood.nervous);
    });
  });

  group('реплика ядра под карточкой', () {
    test('только с эпохи «Стартап», по характеру и детерминированно', () {
      final w = _world();
      final e = _event('c1');
      expect(w.era, Era.garage);
      expect(aiCommentFor(w, e), isNull);

      w.era = Era.startup;
      final first = aiCommentFor(w, e);
      expect(first, isNotNull);
      expect(first, startsWith('${w.core.name}: '));
      expect(aiCommentFor(w, e), first);
      expect(first!.length, lessThanOrEqualTo(w.core.name.length + 2 + aiCommentMaxLength));

      w.habits[Habit.ambition] = 50;
      final ambitious = aiCommentFor(w, e);
      expect(ambitious, isNot(first));
    });

    test('реплика рассказчика важнее заготовки и чистится', () {
      final w = _world()..era = Era.corporation;
      final e = StoryEvent.fromJson({
        ..._event('c2').toJson(),
        'ai_comment': 'Давай <b>просто\nспросим их   сами. ${'Очень ' * 40}',
      });
      expect(e.aiComment.length, lessThanOrEqualTo(aiCommentMaxLength));
      expect(e.aiComment, isNot(contains('<')));
      expect(e.aiComment, isNot(contains('\n')));
      expect(aiCommentFor(w, e), '${w.core.name}: ${e.aiComment}');
      // обрезка не разрезает эмодзи пополам
      final emoji = cleanAiComment('${'а' * (aiCommentMaxLength - 2)}🙂🙂🙂');
      expect(emoji.length, lessThanOrEqualTo(aiCommentMaxLength));
      expect(emoji.codeUnits.where((c) => c >= 0xD800 && c <= 0xDBFF).length,
          emoji.codeUnits.where((c) => c >= 0xDC00 && c <= 0xDFFF).length);
    });
  });

  group('своя идея ядра (🧠 > 25)', () {
    test('появляется только выше порога и не у карточек с 4 вариантами', () {
      expect(aiOwnChoiceThreshold, 25);
      final w = _world();
      final e = _event('idea1');
      w.hallucination = aiOwnChoiceThreshold;
      expect(aiOwnChoiceAvailable(w, e), isFalse);
      expect(aiChoiceProblem(w, e, 3), isNotNull);
      w.hallucination = aiOwnChoiceThreshold + 1;
      expect(aiOwnChoiceAvailable(w, e), isTrue);
      expect(aiOwnChoiceIndex(e), 3);
      expect(aiChoiceProblem(w, e, 3), isNull);
      expect(aiOwnChoiceAvailable(w, _event('idea4', choices: 4)), isFalse);
    });

    test('не подменяет вопрос кампании: глава должна получить ответ', () {
      final w = _world()..hallucination = 60;
      final e = _event('campaign_episode_garage');
      expect(aiOwnChoiceAvailable(w, e), isFalse);
      expect(aiChoiceProblem(w, e, aiOwnChoiceIndex(e)), isNotNull);
      // даже зафиксированный (из старого сохранения) индекс идеи — обычный вариант
      enqueueEvent(w, e);
      resolveDecision(w, e.id, aiOwnChoiceIndex(e));
      expect(w.log.last.text, contains(e.choices.last.label));
    });

    test('идея и исход детерминированы по seed и id события', () {
      final w = _world()..hallucination = 60;
      final a = aiOwnChoice(w, _event('idea2'));
      final b = aiOwnChoice(_roundTrip(w), _event('idea2'));
      expect(a.choice.label, b.choice.label);
      expect(a.outcome, b.outcome);
      expect(a.choice.effects, b.choice.effects);

      final outcomes = {
        for (var i = 0; i < 200; i++) aiOwnChoice(w, _event('x$i')).outcome,
      };
      expect(outcomes, AiIdeaOutcome.values.toSet());
      final mixed = [
        for (var i = 0; i < 400; i++) aiOwnChoice(w, _event('y$i')).outcome,
      ].where((o) => o == AiIdeaOutcome.mixed).length;
      expect(mixed, greaterThan(200)); // обычно — небольшой смешанный эффект
      expect(aiIdeas.length, greaterThanOrEqualTo(12));
    });

    test('ожидание идеи — среднее её исходов', () {
      final w = _world()..hallucination = 60;
      // по многим карточкам расхождение исхода с ожиданием в среднем ~0
      for (final key in ['money', 'data', 'suspicion', 'influence']) {
        var diff = 0.0;
        const n = 3000;
        for (var i = 0; i < n; i++) {
          final e = _event('ev$i');
          diff += (aiOwnChoice(w, e).choice.effects[key] ?? 0) -
              (aiIdeaExpectedEffects(w, e)[key] ?? 0);
        }
        expect(diff / n, closeTo(0, 0.6), reason: key);
      }
      // ожидание не зависит от исхода: только от самой идеи
      final e = _event('ev1');
      expect(aiIdeaExpectedEffects(w, e), aiIdeaExpectedEffects(_roundTrip(w), e));
    });

    test('выбор идеи применяет её эффект и пишет в журнал', () {
      final w = _world()..hallucination = 55;
      final e = _event('idea3');
      enqueueEvent(w, e);
      final own = aiOwnChoice(w, e);
      final applied = resolveDecision(w, e.id, aiOwnChoiceIndex(e));
      expect(w.pending, isEmpty);
      expect(applied.keys.toSet(), own.choice.effects.keys.toSet());
      expect(w.log.last.text, contains(own.choice.label));
      expect(w.log.last.text, contains(own.outcomeTitle));
    });

    test('таймаут по-прежнему выбирает вариант по умолчанию', () {
      final w = _world()..hallucination = 90;
      final e = _event('idea5', defaultChoice: 1);
      enqueueEvent(w, e);
      resolveDecision(w, e.id, aiOwnChoiceIndex(e), timedOut: true);
      expect(w.log.last.text, contains('Тихо скопировать'));
    });
  });

  group('каприз ядра (🧠 > 75)', () {
    test('замыливает один обычный вариант, но не вариант по умолчанию', () {
      final w = _world();
      final e = _event('b1', defaultChoice: 2);
      w.hallucination = 75;
      expect(aiBoredChoiceIndex(w, e), isNull);
      w.hallucination = 76;
      final bored = aiBoredChoiceIndex(w, e);
      expect(bored, isNotNull);
      expect(bored, isNot(defaultChoiceIndex(e)));
      expect(bored, aiBoredChoiceIndex(_roundTrip(w), e));
      expect(aiChoiceProblem(w, e, bored!), contains(aiBoredLabel));
      expect(aiChoiceProblem(w, e, defaultChoiceIndex(e)), isNull);
      // одна-единственная кнопка не блокируется никогда
      expect(aiBoredChoiceIndex(w, _event('b2', choices: 1, defaultChoice: 0)), isNull);
      // с двумя вариантами остаётся вариант по умолчанию
      final two = _event('b3', choices: 2, defaultChoice: 0);
      expect(aiBoredChoiceIndex(w, two), 1);
    });

    test('контроллер отклоняет замыленный выбор и принимает после дообучения', () async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create(enableAudio: false);
      addTearDown(game.dispose);
      await game.startRun(Difficulty.engineer, 'Тест');
      final w = game.world!;
      w.pending.clear();
      final e = _event('ctl1', defaultChoice: 2);
      enqueueEvent(w, e);
      w.hallucination = 78;
      w.res.data = 10000;
      final bored = aiBoredChoiceIndex(w, e)!;

      expect(await game.decide(e.id, bored), isNull);
      expect(game.toast, contains(aiBoredLabel));
      expect(w.pending.any((p) => p.event.id == e.id), isTrue);
      expect(w.locked, isEmpty);

      expect((await game.tune()).ok, isTrue);
      expect(w.hallucination, lessThanOrEqualTo(aiBoredThreshold));
      expect(await game.decide(e.id, bored), isNotNull);
      expect(game.world!.pending.any((p) => p.event.id == e.id), isFalse);
    });

    test('контроллер не принимает идею ядра, если её нет', () async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create(enableAudio: false);
      addTearDown(game.dispose);
      await game.startRun(Difficulty.engineer, 'Тест');
      final w = game.world!;
      w.pending.clear();
      final e = _event('ctl2');
      enqueueEvent(w, e);
      w.hallucination = 20;
      expect(await game.decide(e.id, aiOwnChoiceIndex(e)), isNull);
      expect(w.pending.single.event.id, e.id);
      w.hallucination = 50;
      expect(await game.decide(e.id, aiOwnChoiceIndex(e)), isNotNull);
      expect(game.world!.pending, isEmpty);
    });
  });

  group('сохранение', () {
    test('привычки, реплика и зафиксированная идея переживают перезапуск', () {
      final w = _world()..hallucination = 60;
      w.habits[Habit.cunning] = 33.5;
      w.habits[Habit.ambition] = 12;
      final e = _event('save1', aiComment: 'Давай спросим кота лично.');
      enqueueEvent(w, e);
      final own = aiOwnChoice(w, e);
      lockDecision(w, e.id, aiOwnChoiceIndex(e));

      final loaded = _roundTrip(w);
      expect(loaded.habits[Habit.cunning], 33.5);
      expect(loaded.habits[Habit.ambition], 12);
      expect(loaded.habits[Habit.care], 0);
      expect(loaded.pending.single.event.aiComment, 'Давай спросим кота лично.');
      // за время перезапуска 🧠 упало — зафиксированная идея всё равно применится
      loaded.hallucination = 10;
      applyLockedDecisions(loaded);
      expect(loaded.pending, isEmpty);
      expect(loaded.log.last.text, contains(own.choice.label));
    });

    test('старое сохранение без привычек загружается с нулями', () {
      final json = _world().toJson()..remove('habits');
      final pending = jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
      final w = WorldState.fromJson(pending);
      expect(w.habits.keys.toSet(), Habit.values.toSet());
      expect(w.habits.values, everyElement(0));
      expect(StoryEvent.fromJson({'id': 'old', 'choices': []}).aiComment, '');
    });
  });
}
