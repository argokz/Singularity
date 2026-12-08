import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/choice_tags.dart';
import 'package:voskhod/core/content/codex.dart';
import 'package:voskhod/core/content/endings.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/bot.dart';
import 'package:voskhod/core/sim/codex_rules.dart';
import 'package:voskhod/core/sim/run_generator.dart';

WorldState _world() {
  final w = generateRun(seed: 7, difficulty: Difficulty.engineer);
  w.pending.clear();
  return w;
}

/// Решение с этими эффектами — через обычный путь карточки (`resolveDecision`).
void _decide(WorldState w, String id, Effects effects) {
  enqueueEvent(
    w,
    StoryEvent(
      id: id,
      title: 'Карточка $id',
      text: '',
      speaker: '',
      artKey: 'scene_generic',
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'habits $id',
      defaultChoice: 0,
      choices: [Choice(label: 'Вариант', effects: effects), Choice(label: 'Другой', effects: const {})],
    ),
  );
  resolveDecision(w, id, 0);
}

const _kind = {'morality': 6.0, 'public_trust_ai': 3.0, 'money': -20.0};
const _sneaky = {'suspicion': -4.0, 'morality': -5.0, 'data': 20.0};
const _greedy = {'money': 60.0, 'data': 30.0, 'hype': 2.0};

double _sum(WorldState w) => w.habits.values.fold(0.0, (a, b) => a + b);

void main() {
  group('рост привычек', () {
    test('спрятать след осторожностью — не хитрость', () {
      final w = _world();
      final careful = {'suspicion': -6.0, 'money': -20.0};
      expect(inferChoiceTags(careful), contains('cautious'));
      updateHabits(w, careful, tags: inferChoiceTags(careful));
      expect(w.habits[Habit.cunning], 0);
      // а вот поднять след или обмануть — хитрость
      final loud = {'suspicion': 6.0};
      updateHabits(w, loud, tags: inferChoiceTags(loud));
      expect(w.habits[Habit.cunning], greaterThan(0));
    });

    test('тайный ход и обман растят хитрость, щедрость — заботу, добыча — амбиции', () {
      for (final (effects, habit) in [(_sneaky, Habit.cunning), (_kind, Habit.care), (_greedy, Habit.ambition)]) {
        final w = _world();
        _decide(w, 'x', effects);
        _decide(w, 'y', effects);
        expect(dominantHabit(w), habit, reason: '$effects');
        for (final h in Habit.values.where((h) => h != habit)) {
          expect(w.habits[h], lessThan(w.habits[habit]! / 4), reason: 'урок достаётся главной стороне');
        }
      }
    });

    test('у потолка рост замедляется', () {
      final low = _world();
      nudgeHabit(low, Habit.care, 10);
      expect(low.habits[Habit.care], closeTo(10, 0.5));
      final high = _world()..habits[Habit.care] = 80;
      nudgeHabit(high, Habit.care, 10);
      final gain = high.habits[Habit.care]! - 80;
      expect(gain, lessThan(5));
      expect(gain, greaterThan(0));
      final top = _world()..habits[Habit.care] = 100;
      nudgeHabit(top, Habit.care, 10);
      expect(top.habits[Habit.care], lessThanOrEqualTo(100));
    });

    test('общий запас: когда одна черта растёт, остальные уступают', () {
      final w = _world()
        ..habits[Habit.cunning] = 60
        ..habits[Habit.care] = 50
        ..habits[Habit.ambition] = 10;
      expect(_sum(w), habitBudget);
      nudgeHabit(w, Habit.ambition, 20);
      expect(_sum(w), closeTo(habitBudget, 1e-9));
      expect(w.habits[Habit.ambition], greaterThan(10));
      expect(w.habits[Habit.cunning], lessThan(60));
      expect(w.habits[Habit.care], lessThan(50));
    });

    test('после сотни разных решений привычки не упираются в 100 все вместе', () {
      final w = _world();
      for (var i = 0; i < 120; i++) {
        _decide(w, 'm$i', [_kind, _sneaky, _greedy][i % 3]);
        for (final v in w.habits.values) {
          expect(v, inInclusiveRange(0, 100));
        }
        expect(_sum(w), lessThanOrEqualTo(habitBudget + 1e-9));
      }
      expect(w.habits.values.where((v) => v > 90), isEmpty);
    });

    test('характер следует за недавними решениями', () {
      final w = _world();
      for (var i = 0; i < 20; i++) {
        _decide(w, 'k$i', _kind);
      }
      expect(dominantHabit(w), Habit.care);
      for (var i = 0; i < 20; i++) {
        _decide(w, 'g$i', _greedy);
      }
      expect(dominantHabit(w), Habit.ambition);
    });

    test('ядро учится на делах агентов', () {
      final w = _world();
      learnFromMission(w, MissionType.sabotage);
      expect(w.habits[Habit.cunning], habitFromMission[MissionType.sabotage]!.$2);
      learnFromMission(w, MissionType.rescue);
      expect(w.habits[Habit.care], greaterThan(0));
      final before = Map.of(w.habits);
      learnFromMission(w, MissionType.campaign);
      expect(w.habits, before, reason: 'кампании характер не меняют');
    });
  });

  group('главная черта', () {
    test('нужны рост и перевес; равенство — равновесие', () {
      final w = _world();
      expect(dominantHabit(w), isNull);
      expect(habitsGrown(w), isFalse);
      w.habits[Habit.care] = habitDominantMin - 1;
      expect(dominantHabit(w), isNull, reason: 'характер ещё не вырос');
      w.habits[Habit.care] = 30;
      expect(dominantHabit(w), Habit.care);
      w.habits[Habit.ambition] = 30;
      expect(dominantHabit(w), isNull, reason: 'ничья — равновесие');
      expect(habitsGrown(w), isTrue);
      w.habits[Habit.ambition] = 30 + habitLeadMargin;
      expect(dominantHabit(w), Habit.ambition);
      expect(coreCharacter(w), dominantHabit(w));
    });

    test('финал отличает «в равновесии» от «не сложился»', () {
      final w = _world()..status = RunStatus.won;
      expect(resolveEnding(w)!.habitsFormed, isFalse);
      for (final h in Habit.values) {
        w.habits[h] = 30;
      }
      final balanced = resolveEnding(w)!;
      expect(balanced.habit, isNull);
      expect(balanced.habitsFormed, isTrue);
      expect(balanced.id, endingTechnocrat);
    });
  });

  group('старые сохранения', () {
    Map<String, dynamic> json(WorldState w) => jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>;

    test('привычки у потолка с ростом без потолка: главная черта сохраняется', () {
      final j = json(_world())
        ..['habits'] = {'cunning': 100, 'care': 80, 'ambition': 100}
        ..['habitDrive'] = {'cunning': 104, 'care': 80, 'ambition': 131};
      final w = WorldState.fromJson(j);
      expect(_sum(w), closeTo(habitBudget, 1e-9));
      expect(w.habits[Habit.ambition], greaterThan(w.habits[Habit.cunning]!));
      expect(dominantHabit(w), Habit.ambition);
    });

    test('все сотни без «двигателя» — равновесие; без привычек — нули', () {
      final j = json(_world())..['habits'] = {'cunning': 100, 'care': 100, 'ambition': 100};
      final w = WorldState.fromJson(j..remove('habitDrive'));
      expect(w.habits[Habit.care], closeTo(habitBudget / 3, 1e-9));
      expect(dominantHabit(w), isNull);
      final bare = WorldState.fromJson(json(_world())..remove('habits'));
      expect(bare.habits.values, everyElement(0));
      final junk = WorldState.fromJson(json(_world())..['habits'] = {'care': 'много', 'cunning': -5});
      expect(junk.habits.values, everyElement(0));
    });
  });

  group('концовки', () {
    test('несовпадение «Двойное дно»: добрые решения, но нарушения Кодекса и диверсии', () {
      final w = generateRun(seed: 11, difficulty: Difficulty.engineer)..era = Era.startup;
      w.pending.clear();
      w.flags['campaign_charter_cities'] = 1;
      w.codex[Era.startup.name] = 'open_source';
      for (var i = 0; i < 6; i++) {
        _decide(w, 'k$i', _kind);
      }
      expect(dominantHabit(w), Habit.care);
      // одно нарушение Кодекса и агенты-диверсанты учат ядро хитрости
      final e = StoryEvent(
        id: 'lie',
        title: 'Фейк',
        text: '',
        speaker: '',
        artKey: 'scene_generic',
        deadlineClass: DeadlineClass.normal,
        fingerprint: 'lie',
        defaultChoice: 0,
        choices: [
          Choice(label: 'Честно', effects: const {'morality': 2}),
          Choice(label: 'Фейк', effects: const {'suspicion': 3, 'morality': -5}),
        ],
      );
      enqueueEvent(w, e);
      expect(codexLocks(w, e).containsKey(1), isTrue);
      violateCodex(w, e, 1);
      resolveDecision(w, 'lie', 1);
      for (var i = 0; i < 25; i++) {
        learnFromMission(w, MissionType.sabotage);
      }
      w.status = RunStatus.won;
      expect(playerStance(w), PlayerStance.kind);
      expect(dominantHabit(w), Habit.cunning);
      final ending = resolveEnding(w)!;
      expect(ending.id, endingDoubleBottom);
      expect(ending.mismatch, isTrue);
    });

    test('секретная концовка достижима: решения трёх стилей поровну', () {
      final w = generateRun(seed: 31, difficulty: Difficulty.engineer);
      w.pending.clear();
      for (var i = 0; i < 30; i++) {
        _decide(w, 'b$i', [_kind, _sneaky, _greedy][i % 3]);
      }
      w.status = RunStatus.won;
      w.flags['campaign_charter_council'] = 1;
      w.codex[Era.startup.name] = 'open_source';
      w.agents
        ..clear()
        ..addAll([for (var i = 0; i < 3; i++) Agent(id: 'a$i', name: 'Агент $i', cls: AgentClass.values[i])]);
      expect(secretEndingMissing(w, loreFound: {secretLoreFragment}), isEmpty);
      expect(resolveEnding(w, loreFound: {secretLoreFragment})!.id, endingSecret);
    });

    test('секретная концовка у бота: редкий, но настоящий забег', () {
      // tool/balance_bot.dart 300 --endings --persona=all --lore: ≈1% побед
      // мир подобран заново после шкалы доверия в «Сингулярности» (сдвинулся ход партии)
      final r = simulateRun(3435949, runFactory(Difficulty.intern, withCampaign: true), persona: BotPersona.kind);
      expect(r.status, RunStatus.won);
      expect(resolveEnding(r.world)!.id, isNot(endingSecret), reason: 'без «Письма» секрета нет');
      expect(resolveEnding(r.world, loreFound: {secretLoreFragment})!.id, endingSecret);
    });
  });

  group('стили бота', () {
    test('обычный бот не меняется: у mixed нет сдвига оценок и директива — первая', () {
      final w = _world()..era = Era.startup;
      for (final c in [Choice(label: 'a', effects: _kind), Choice(label: 'b', effects: _greedy)]) {
        expect(personaBias(BotPersona.mixed, c, w), 0);
      }
      final offers = codexOffers(w);
      expect(personaDirective(BotPersona.mixed, offers), offers.first);
    });

    test('у каждого стиля своя самая частая концовка', () {
      const expected = {
        BotPersona.kind: endingGuardian,
        BotPersona.sneaky: endingShadow,
        BotPersona.greedy: endingEmperor,
      };
      for (final MapEntry(key: persona, value: ending) in expected.entries) {
        final counts = <String, int>{};
        for (var i = 0; i < 16; i++) {
          final r = simulateRun(1000 + i * 7919, runFactory(Difficulty.intern, withCampaign: true), persona: persona);
          if (r.status != RunStatus.won) continue;
          final id = resolveEnding(r.world)!.id;
          counts[id] = (counts[id] ?? 0) + 1;
        }
        expect(counts, isNotEmpty, reason: '${persona.name}: нет побед');
        final top = counts.keys.reduce((a, b) => counts[a]! >= counts[b]! ? a : b);
        expect(top, ending, reason: '${persona.name}: $counts');
      }
    });
  });
}
