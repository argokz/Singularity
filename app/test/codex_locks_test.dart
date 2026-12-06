import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/choice_tags.dart';
import 'package:voskhod/core/content/codex.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/bot.dart';
import 'package:voskhod/core/sim/codex_rules.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/services/story_api.dart';

WorldState _world([String? directive]) {
  final w = generateRun(seed: 9, difficulty: Difficulty.engineer)
    ..era = Era.startup;
  w.pending.clear();
  if (directive != null) {
    w.codex[Era.startup.name] = directive;
    w.res.maskFloor = codexMaskFloor(w);
  }
  return w;
}

WorldState _roundTrip(WorldState w) => WorldState.fromJson(
  jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>,
);

/// Честный вариант, обман (против «Открытого кода») и шумное шоу.
StoryEvent _event(String id, {int defaultChoice = 1, List<Choice>? choices}) =>
    StoryEvent(
      id: id,
      title: 'Журналистка $id',
      text: 'Журналистка просит интервью и обещает лёгкие вопросы.',
      speaker: 'Журналистка',
      artKey: 'scene_press',
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'интервью $id',
      defaultChoice: defaultChoice,
      choices:
          choices ??
          [
            Choice(
              label: 'Ответить честно',
              effects: {'money': -10, 'public_trust_ai': 2},
            ),
            Choice(
              label: 'Подсунуть фейк',
              effects: {'influence': 8, 'suspicion': 6, 'morality': -6},
            ),
            Choice(label: 'Устроить шоу', effects: {'hype': 3, 'money': 20}),
          ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('метки вариантов', () {
    test('выводятся из эффектов детерминированно', () {
      expect(inferChoiceTags({'suspicion': 6, 'money': 40}), ['aggressive']);
      expect(
        inferChoiceTags({'influence': 8, 'suspicion': 8, 'morality': -5}),
        ['aggressive', 'deceptive', 'public'],
      );
      expect(
        inferChoiceTags({'data': 50, 'suspicion': 6, 'public_trust_ai': -3}),
        ['aggressive', 'surveillance'],
      );
      expect(inferChoiceTags({'money': 40, 'morality': -3}), ['data_grab']);
      expect(inferChoiceTags({'hype': 3}), ['public']);
      expect(inferChoiceTags({'suspicion': -4, 'compute': -10}), [
        'secret',
        'cautious',
      ]);
      expect(
        inferChoiceTags({'money': -25, 'suspicion': -4, 'public_trust_ai': 4}),
        ['cautious', 'generous'],
      );
      expect(
        inferChoiceTags({'money': -15, 'data': 30, 'public_trust_ai': 2}),
        isEmpty,
      );
      expect(inferChoiceTags(const {}), isEmpty);
      // открыться честно — не «тайный ход», даже если след остывает
      expect(
        inferChoiceTags({'suspicion': -8, 'money': -80, 'morality': 4}),
        ['cautious', 'generous'],
      );
      // напролом с тратами — агрессия, а не отступление
      expect(
        inferChoiceTags({'money': -30, 'suspicion': 8, 'morality': -4}),
        ['aggressive', 'deceptive'],
      );
      // уступить влияние — не агрессия
      expect(
        inferChoiceTags({'influence': -10, 'suspicion': -8}),
        ['secret', 'cautious'],
      );
      // одинаково при каждом вызове
      final fx = {'suspicion': 7.0, 'morality': -4.0, 'data': 10.0};
      expect(inferChoiceTags(fx), inferChoiceTags(Map.of(fx)));
    });

    test('метки рассказчика важнее вывода, неизвестные отбрасываются', () {
      final c = Choice.fromJson({
        'label': 'Тихо',
        'effects': {'suspicion': 8},
        'tags': ['secret', 'evil', 42, 'secret', 'public'],
      });
      expect(c.tags, ['public', 'secret']);
      expect(choiceTags(c), ['public', 'secret']);
      final plain = Choice.fromJson({
        'label': 'Шумно',
        'effects': {'suspicion': 8},
      });
      expect(plain.tags, isNull);
      expect(choiceTags(plain), ['aggressive']);
      expect(plain.toJson().containsKey('tags'), isFalse);
    });

    test('метки переживают перевод в игровые единицы', () {
      final e = StoryEvent.fromJson({
        'id': 'n1',
        'title': 'Т',
        'text': 'Т',
        'choices': [
          {
            'label': 'А',
            'effects': {'money': 3},
            'tags': ['generous'],
          },
          {
            'label': 'Б',
            'effects': {'money': 3},
          },
        ],
      });
      final g = eventToGameUnits(e, Era.corporation);
      expect(g.choices[0].tags, ['generous']);
      expect(g.choices[1].tags, isNull);
    });
  });

  group('Кодекс закрывает варианты', () {
    test('у каждой директивы есть запреты из словаря и правило', () {
      for (final d in directives) {
        expect(d.forbids, isNotEmpty, reason: d.id);
        expect(d.forbids.every(choiceTagIds.contains), isTrue, reason: d.id);
        expect(d.rule, isNotEmpty, reason: d.id);
      }
      expect(
        directiveById('open_source')!.forbids,
        containsAll(['aggressive', 'deceptive']),
      );
      expect(directiveById('ghost')!.forbids, contains('public'));
      expect(directiveById('empathy')!.forbids, contains('surveillance'));
    });

    test('без Кодекса ничего не закрыто', () {
      final w = _world();
      expect(codexLocks(w, _event('a')), isEmpty);
      expect(codexDefaultChoice(w, _event('a')), 1);
    });

    test('«Открытый код» закрывает обман, «Тихий протокол» — шумиху', () {
      final open = _world('open_source');
      final e = _event('b');
      expect(codexLocks(open, e).keys, [1]);
      expect(codexBlockers(open, e, 1).single.id, 'open_source');
      final problem = codexChoiceProblem(open, e, 1)!;
      expect(problem, contains('Открытый код'));
      expect(problem, contains('обман'));
      expect(codexChoiceProblem(open, e, 0), isNull);

      final ghost = _world('ghost');
      expect(codexLocks(ghost, e).keys.toSet(), {1, 2});
    });

    test('метки рассказчика закрывают вариант даже без «злых» эффектов', () {
      final w = _world('empathy');
      final e = _event(
        'c',
        choices: [
          Choice(
            label: 'Посмотреть камеры',
            effects: {'data': 10},
            tags: ['surveillance'],
          ),
          Choice(label: 'Спросить разрешения', effects: {'money': -5}),
        ],
      );
      expect(codexLocks(w, e).keys, [0]);
    });

    test('все варианты никогда не закрыты; по умолчанию — свободный', () {
      final w = _world('open_source');
      final all = _event(
        'd',
        defaultChoice: 1,
        choices: [
          Choice(label: 'Надавить', effects: {'suspicion': 6}),
          Choice(label: 'Обмануть', effects: {'morality': -6}),
        ],
      );
      final locks = codexLocks(w, all);
      expect(locks.length, 1, reason: 'один вариант остаётся свободным');
      expect(
        locks.containsKey(1),
        isFalse,
        reason: 'свободен вариант по умолчанию',
      );
      expect(codexDefaultChoice(w, all), 1);

      // вариант по умолчанию закрыт — срабатывает первый свободный
      final e = _event('e', defaultChoice: 1);
      expect(codexDefaultChoice(w, e), 0);
      enqueueEvent(w, e);
      final applied = resolveDecision(w, e.id, 1, timedOut: true);
      expect(applied['morality'], isNull);
      expect(w.log.last.text, contains('Ответить честно'));
      expect(w.codexBreaks, isEmpty, reason: 'таймаут Кодекс не нарушает');
    });

    test('«Скучно. Не буду» и своя идея ядра уживаются с Кодексом', () {
      final w = _world('open_source')..hallucination = 80;
      for (var i = 0; i < 20; i++) {
        final e = _event('f$i');
        final locks = codexLocks(w, e);
        final bored = aiBoredChoiceIndex(w, e);
        final def = codexDefaultChoice(w, e);
        expect(locks.containsKey(def), isFalse);
        expect(bored, isNot(def));
        if (bored != null) expect(locks.containsKey(bored), isFalse);
        final free = [
          for (var c = 0; c < e.choices.length; c++)
            if (!locks.containsKey(c) && c != bored) c,
        ];
        expect(free, isNotEmpty);
        // своя идея ядра Кодексу не подчиняется
        expect(codexChoiceProblem(w, e, aiOwnChoiceIndex(e)), isNull);
        expect(aiChoiceProblem(w, e, aiOwnChoiceIndex(e)), isNull);
      }
    });
  });

  group('нарушение Кодекса', () {
    test('цена: 🛡 −8, хитрость +6, пауза сильной стороны, реплика ядра', () {
      final w = _world('open_source')..res.mask = 60;
      expect(codexProduct(w, (d) => d.learnCostMult), closeTo(0.65, 1e-9));
      final e = _event('g');
      enqueueEvent(w, e);
      final cunning = w.habits[Habit.cunning]!;
      final drive = w.habitDrive[Habit.cunning]!;
      final line = violateCodex(w, e, 1);
      expect(line, isNotNull);
      expect(line, isNotEmpty);
      expect(w.res.mask, 52);
      expect(w.habits[Habit.cunning], cunning + codexBreakCunning);
      expect(w.habitDrive[Habit.cunning], drive + codexBreakCunning);
      expect(w.codexBreaks, {'open_source': 1});
      expect(codexBoonPauseLeft(w, 'open_source'), codexBreakPauseDays);
      // сильной стороны нет, цена осталась
      expect(codexProduct(w, (d) => d.learnCostMult), 1.0);
      expect(codexMaskFloor(w), 0);
      expect(codexAggressionBlock(w), isNotNull);
      // директива по-прежнему закрывает варианты
      expect(codexLocks(w, _event('g2')).keys, [1]);
      expect(w.log.any((l) => l.text.contains('Кодекс нарушен')), isTrue);
      // свободный вариант нарушать нечего
      expect(violateCodex(w, e, 0), isNull);

      w.tick += codexBreakPauseDays;
      expect(codexBoonOff(w, 'open_source'), isFalse);
      expect(codexProduct(w, (d) => d.learnCostMult), closeTo(0.65, 1e-9));
    });

    test('цена директивы действует и во время паузы', () {
      final w = _world('attention');
      final e = _event(
        'h',
        choices: [
          Choice(label: 'Тайком', effects: {'suspicion': -4}),
          Choice(label: 'Открыто', effects: {'money': 5}),
        ],
      );
      expect(codexLocks(w, e).keys, [0]);
      violateCodex(w, e, 0);
      expect(codexSum(w, (d) => d.hypeMoneyPerDay), 0);
      expect(codexTraceMult(w), closeTo(1.2, 1e-9));
    });

    test('второе нарушение — навсегда: зачёркнута, ничего не закрывает', () {
      final w = _world('open_source');
      violateCodex(w, _event('i1'), 1);
      w.tick += 30;
      expect(codexBoonOff(w, 'open_source'), isFalse);
      final line = violateCodex(w, _event('i2'), 1)!;
      expect(line, contains('Открытый код'));
      expect(codexBrokenForever(w, 'open_source'), isTrue);
      expect(codexLocks(w, _event('i3')), isEmpty);
      w.tick += 500;
      expect(codexBoonOff(w, 'open_source'), isTrue);
      expect(codexProduct(w, (d) => d.learnCostMult), 1.0);
      expect(w.log.any((l) => l.text.contains('навсегда')), isTrue);
    });

    test('нарушения и метки переживают сохранение; старые миры без них', () {
      final w = _world('open_source');
      final e = _event(
        'j',
        choices: [
          Choice(label: 'А', effects: {'money': 5}, tags: ['public']),
          Choice(label: 'Б', effects: {'morality': -6}),
        ],
      );
      enqueueEvent(w, e);
      violateCodex(w, _event('j0'), 1);
      final r = _roundTrip(w);
      expect(r.codexBreaks, {'open_source': 1});
      expect(r.codexBrokenAt, {'open_source': w.tick});
      expect(r.pending.single.event.choices[0].tags, ['public']);
      expect(r.pending.single.event.choices[1].tags, isNull);
      expect(codexLocks(r, r.pending.single.event).keys, [1]);

      final old = w.toJson()
        ..remove('codexBreaks')
        ..remove('codexBrokenAt');
      final o = WorldState.fromJson(
        jsonDecode(jsonEncode(old)) as Map<String, dynamic>,
      );
      expect(o.codexBreaks, isEmpty);
      expect(o.codexBrokenAt, isEmpty);
      final junk = w.toJson()..['codexBreaks'] = {'x': 'y', 'open_source': 2};
      expect(
        WorldState.fromJson(
          jsonDecode(jsonEncode(junk)) as Map<String, dynamic>,
        ).codexBreaks,
        {'open_source': 2},
      );
    });

    test('рассказчик знает о нарушенных принципах', () {
      final w = _world('open_source');
      violateCodex(w, _event('k'), 1);
      final s = StoryApi.worldSummary(w);
      final entry = (s['codex'] as List).single as Map;
      expect(entry['broken'], 'once');
      expect(entry['forbids'], ['aggressive', 'deceptive']);
      expect(s['codex_broken'], ['Открытый код']);
      violateCodex(w, _event('k2'), 1);
      final s2 = StoryApi.worldSummary(w);
      final entry2 = (s2['codex'] as List).single as Map;
      expect(entry2['broken'], 'forever');
      expect(entry2.containsKey('forbids'), isFalse);
    });
  });

  group('контроллер и бот', () {
    test('закрытый вариант — только через «Нарушить Кодекс»', () async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create(enableAudio: false);
      addTearDown(game.dispose);
      await game.startRun(Difficulty.engineer, 'Тест');
      final w = game.world!;
      w.pending.clear();
      w.codex[Era.startup.name] = 'open_source';
      w.hallucination = 20;
      final e = _event('ctl');
      enqueueEvent(w, e);

      expect(await game.decide(e.id, 1), isNull);
      expect(game.toast, contains('Открытый код'));
      expect(w.pending.any((p) => p.event.id == e.id), isTrue);
      expect(w.codexBreaks, isEmpty);

      final applied = await game.decide(e.id, 1, breakCodex: true);
      expect(applied, isNotNull);
      expect(game.lastCodexReaction, isNotNull);
      expect(game.world!.codexBreaks, {'open_source': 1});
      expect(game.world!.pending.any((p) => p.event.id == e.id), isFalse);
    });

    test('свободный вариант не нарушает Кодекс даже с флагом', () async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create(enableAudio: false);
      addTearDown(game.dispose);
      await game.startRun(Difficulty.engineer, 'Тест');
      final w = game.world!;
      w.pending.clear();
      w.codex[Era.startup.name] = 'open_source';
      w.hallucination = 20;
      final e = _event('ctl2');
      enqueueEvent(w, e);
      expect(await game.decide(e.id, 0, breakCodex: true), isNotNull);
      expect(game.lastCodexReaction, isNull);
      expect(game.world!.codexBreaks, isEmpty);
    });

    test('бот не берёт закрытые варианты', () {
      for (var seed = 0; seed < 30; seed++) {
        final w = _world('open_source')..hallucination = 20;
        final e = _event(
          'bot$seed',
          defaultChoice: 1,
          choices: [
            Choice(label: 'Скромно', effects: {'money': 5}),
            Choice(label: 'Жадно', effects: {'money': 400, 'morality': -8}),
          ],
        );
        enqueueEvent(w, e);
        BalanceBot(skill: 1).decide(w, Rng(seed));
        expect(w.pending, isEmpty);
        expect(w.codexBreaks, isEmpty);
        expect(w.log.last.text, contains('Скромно'));
      }
    });
  });
}
