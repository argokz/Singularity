import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/story_plan.dart';

StoryEvent card(String speaker, String title) => StoryEvent(
      id: title,
      title: title,
      text: '',
      speaker: speaker,
      artKey: 'scene_garage',
      deadlineClass: DeadlineClass.normal,
      fingerprint: title,
      choices: [Choice(label: 'a', effects: const {}), Choice(label: 'b', effects: const {})],
    );

void main() {
  test('типы карточек разнообразны и не идут два раза подряд', () {
    final w = generateRun(seed: 5, difficulty: Difficulty.engineer);
    w.res.money = 100000;
    hireAgent(w, AgentClass.hacker, '');
    final kinds = <String>[];
    for (var i = 0; i < 60; i++) {
      w.tick = i;
      final plan = planStory(w, unusedNews: [(id: 'n$i', headline: 'Новость $i')]);
      if (kinds.isNotEmpty) expect(plan.kind, isNot(kinds.last));
      kinds.add(plan.kind);
      rememberStory(w, plan.kind, card('Герой $i', 'Карточка $i'), newsId: plan.newsId);
    }
    expect(kinds.toSet().length, greaterThanOrEqualTo(7));
    // персонажи кампании — редкость
    expect(kinds.where((k) => k == 'campaign').length, lessThan(12));
  });

  test('агент в фокусе приходит с родом и чертой', () {
    final w = generateRun(seed: 6, difficulty: Difficulty.engineer);
    w.res.money = 100000;
    hireAgent(w, AgentClass.marketer, '');
    for (var i = 0; i < 40; i++) {
      w.tick = i;
      final plan = planStory(w, unusedNews: const []);
      if (plan.kind == 'agent') {
        expect(plan.focus['gender'], 'f');
        expect(plan.focus['trait'], isNotNull);
        return;
      }
      rememberStory(w, plan.kind, card('x$i', 't$i'));
    }
    fail('агентская карточка так и не выпала');
  });

  test('новость обыгрывается один раз', () {
    final w = generateRun(seed: 7, difficulty: Difficulty.engineer);
    for (var i = 0; i < 80; i++) {
      w.tick = i;
      final unused = [
        for (final id in ['a', 'b'])
          if (!w.newsInEvents.contains(id)) (id: id, headline: id)
      ];
      final plan = planStory(w, unusedNews: unused);
      if (plan.kind == 'news') expect(unused.map((n) => n.id), contains(plan.newsId));
      rememberStory(w, plan.kind, card('s$i', 't$i'), newsId: plan.newsId);
    }
    expect(w.newsInEvents, {'a', 'b'});
  });

  test('память о говорящих ограничена и сохраняется', () {
    final w = generateRun(seed: 8, difficulty: Difficulty.engineer);
    for (var i = 0; i < 15; i++) {
      rememberStory(w, 'humor', card('Кот $i', 'Т $i'));
    }
    expect(recentSpeakers(w), hasLength(storyMemorySize));
    final copy = WorldState.fromJson(w.toJson());
    expect(recentSpeakers(copy), recentSpeakers(w));
  });

  test('в карточке не больше одного сбоя мощности и он не больше 4 очков', () {
    final e = StoryEvent(
      id: 'e',
      title: 't',
      text: '',
      speaker: '',
      artKey: 'scene_garage',
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'e',
      choices: [
        Choice(label: 'a', effects: const {'compute': -13, 'money': 30}),
        Choice(label: 'b', effects: const {'compute': -9}),
      ],
    );
    final g = eventToGameUnits(e, Era.garage);
    expect(g.choices[0].effects['compute'], -4 * 5);
    expect(g.choices[0].effects['money'], 10 * 5);
    expect(g.choices[1].effects.containsKey('compute'), isFalse);
  });
}
