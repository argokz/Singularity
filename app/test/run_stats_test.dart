import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/run_stats.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';

StoryEvent card(String id) => StoryEvent(
      id: id,
      title: 'Карточка',
      text: 'Текст',
      speaker: 'guide',
      artKey: '',
      deadlineClass: DeadlineClass.normal,
      choices: [Choice(label: 'А', effects: const {}), Choice(label: 'Б', effects: const {})],
      fingerprint: id,
    );

void main() {
  test('вид карточки по id', () {
    expect(cardKind('evt_42'), 'story');
    expect(cardKind('campaign_episode_3'), 'campaign');
    expect(cardKind('campaign_case_hearing'), 'campaign');
    expect(cardKind('deadline_goal'), 'deadline');
    expect(cardKind('council_vote_1'), 'council');
    expect(cardKind('mandate_health'), 'mandate');
    expect(cardKind('core_proposal_1'), 'core');
    expect(cardKind('core_forecast_2'), 'core');
    expect(cardKind('last_bus'), 'core');
    expect(cardKind('news_scene_x'), 'news');
    expect(cardKind('arc_ira_2'), 'contact');
    expect(cardKind('defector_a1'), 'contact');
    expect(cardKind('megaproject_grid'), 'project');
    for (final id in ['evt_1', 'campaign_x', 'last_bus', 'megaproject_y']) {
      expect(cardKinds, contains(cardKind(id)));
    }
  });

  test('решение считается: вовремя и по таймауту, и переживает сохранение', () {
    final w = generateRun(seed: 5, difficulty: Difficulty.engineer);
    w.pending.clear();
    enqueueEvent(w, card('evt_a'));
    enqueueEvent(w, card('evt_b'));
    resolveDecision(w, 'evt_a', 0);
    resolveDecision(w, 'evt_b', 0, timedOut: true);
    expect(w.cardsDecided, {'story': 1});
    expect(w.cardsMissed, {'story': 1});
    final back = WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);
    expect(back.cardsDecided, {'story': 1});
    expect(back.cardsMissed, {'story': 1});
  });

  test('сводка: только поля схемы сервера и никаких личных данных', () {
    final w = generateRun(seed: 918273, difficulty: Difficulty.architect, withCampaign: true);
    w.cardsDecided['story'] = 12;
    w.cardsMissed['council'] = 2;
    w.status = RunStatus.lost;
    w.lossReason = LossReason.eraFailed;
    final p = runStatsPayload(w);
    // ровно те поля, что принимает `server/src/stats.ts` (схема строгая)
    expect(p.keys.toSet(), {
      'v', 'app', 'lang', 'difficulty', 'protocol', 'campaign', 'daily', 'status', 'reason', 'era',
      'chapter', 'goal', 'goal_progress', 'days', 'habit', 'ending', 'decided', 'missed',
    });
    expect(p['difficulty'], 'architect');
    expect(p['status'], 'lost');
    expect(p['reason'], 'eraFailed');
    expect(p['campaign'], isTrue);
    expect(p['decided'], {'story': 12});
    expect(p['missed'], {'council': 2});
    final raw = jsonEncode(p);
    expect(raw, isNot(contains(w.core.name)));
    expect(raw, isNot(contains('${w.seed}')));
    // страны в сводке нет: её поле не входит в набор ключей выше
  });

  test('версия в сводке совпадает с pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec)!.group(1), appVersion);
  });
}
