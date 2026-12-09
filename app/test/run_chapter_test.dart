import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/route_audit.dart';
import 'package:voskhod/core/content/campaign.dart' show campaignFlag;
import 'package:voskhod/core/content/run_chapter.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/l10n.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/finale_screen.dart';
import 'package:voskhod/ui/screens/run_chapter_screen.dart';

import 'app_smoke_test.dart' show waitFor;

/// Пройденная кампания: договор, спор о рейсе, разбор, совет, сферы, соперник.
WorldState fullRun({ProposalStatus route = ProposalStatus.accepted, bool audit = true}) {
  final w = generateRun(seed: 77, difficulty: Difficulty.engineer, withCampaign: true)
    ..era = Era.singularity
    ..tick = 190
    ..status = RunStatus.won;
  w.pending.clear();
  w.flags[campaignFlag] = 0;
  w.flags['campaign_pilot_open'] = 3;
  w.flags['campaign_charter_cities'] = 180;
  if (audit) w.flags[AuditLead.rider.flag] = 120;
  w.promises['campaign_episode_garage'] = 'Вы пообещали Динаре, что жители сами проверят пилот.';
  w.proposals.add(CoreProposal(kind: 'nightRoute', tick: 15, facts: const [], status: route, resolvedTick: 16));
  w.mandates.addAll({'energy': 'help', 'payments': 'covert'});
  w.addLog('🏛 Закон «Налог на вычисления» провален: 6 из 9 голосов за вашу позицию.', LogKind.good);
  w.rivals.first.defeated = true;
  return w;
}

void main() {
  tearDown(() => L.lang = Lang.ru);

  group('глава о партии', () {
    test('ключевые моменты по порядку: гараж → договор → рейс → … → пассажир → концовка', () {
      final panels = buildRunChapter(fullRun(),
          turning: [(tick: 90, decision: 'Ядро выбрало открытый разбор.')],
          endingTitle: 'Хранитель',
          endingLine: 'Мир стал добрее.',
          endingArt: 'scene_family');
      expect(panels.length, inInclusiveRange(8, chapterMaxPanels));
      expect(panels.first.artKey, 'scene_garage');
      expect(panels.first.caption, startsWith('ДЕНЬ 1 ·'));
      final captions = panels.map((p) => p.caption).toList();
      expect(captions, containsAllInOrder([
        'ДОГОВОР НА САЛФЕТКЕ',
        'РЕЙС 22:10',
        'РАЗБОР',
        'ДЕНЬ 90',
        'СОВЕТ РЕГИОНА',
        'ЧТО ЛЮДИ ДОВЕРИЛИ ИИ',
        'СОПЕРНИК',
        'ОСТАНОВКА · 22:10',
        'ХРАНИТЕЛЬ',
      ]));
      expect(panels.last.artKey, 'scene_family');
      expect(panels.last.line, 'Мир стал добрее.');
      expect(panels.firstWhere((p) => p.caption == 'СОВЕТ РЕГИОНА').line, startsWith('Закон «Налог'));
    });

    test('пассажир 22:10 помнит первый договор, судьбу рейса и кнопку «Стоп»', () {
      final kept = passengerEpilogue(fullRun())!;
      expect(kept, contains('Я до сих пор езжу в 22:10'));
      expect(kept, contains('сами проверяли прогноз'));
      expect(kept, contains('кнопка «Стоп» теперь есть и у нашего города'));
      expect(passengerEpilogue(fullRun(route: ProposalStatus.overruled)), contains('Потом его вернули'));
      expect(passengerEpilogue(fullRun(route: ProposalStatus.overruled, audit: false)), contains('Рейса в 22:10 больше нет'));
    });

    test('не кампания — без пассажира и сюжета кампании; глава всё равно есть', () {
      final w = generateRun(seed: 5, difficulty: Difficulty.engineer)..status = RunStatus.lost;
      expect(passengerEpilogue(w), isNull);
      final panels = buildRunChapter(w);
      expect(panels.first.caption, startsWith('ДЕНЬ 1'));
      expect(panels.last.caption, 'КОНЕЦ');
      expect(panels.any((p) => p.caption.contains('22:10')), isFalse);
    });

    test('по-английски — английская глава', () {
      L.lang = Lang.en;
      final panels = buildRunChapter(fullRun());
      expect(panels.first.caption, startsWith('DAY 1 ·'));
      expect(passengerEpilogue(fullRun()), contains('I still ride at 22:10'));
    });
  });

  testWidgets('финал → «Глава манги»: реплика печатается, нажатие дописывает и листает', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = fullRun();
    w.codex.addAll({'startup': 'ghost', 'corporation': 'evolution', 'singularity': 'open_source'});
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(FinaleScreen), tries: 120);
    final open = find.byKey(const Key('run-chapter'));
    await t.scrollUntilVisible(open, 200, scrollable: find.byType(Scrollable).first);
    await t.tap(open);
    await waitFor(t, find.byType(RunChapterScreen));
    await t.pump(const Duration(milliseconds: 100));
    final total = int.parse(t.widget<Text>(find.byKey(const Key('chapter-page'))).data!.split(' / ').last);
    expect(total, greaterThanOrEqualTo(8));
    expect(find.text('ВЖЖЖ…'), findsOneWidget);
    // реплика печатается: сначала не целиком
    final line = t.widget<Text>(find.byKey(const Key('chapter-line'))).data!;
    expect(line.length, lessThan('Гараж, один сервер и целый мир впереди.'.length));
    // первое нажатие дописывает, второе листает
    await t.tap(find.byKey(const Key('chapter-tap')));
    await t.pump();
    expect(t.widget<Text>(find.byKey(const Key('chapter-line'))).data, 'Гараж, один сервер и целый мир впереди.');
    await t.tap(find.byKey(const Key('chapter-tap')));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('2 / $total'), findsOneWidget);
    // до конца главы
    for (var i = 0; i < total * 2 && find.byKey(const Key('chapter-close')).evaluate().isEmpty; i++) {
      await t.tap(find.byKey(const Key('chapter-tap')));
      for (var k = 0; k < 6; k++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }
    expect(find.text('$total / $total'), findsOneWidget);
    expect(find.textContaining('Я до сих пор езжу в 22:10'), findsNothing, reason: 'пассажир — предпоследний кадр');
    await t.tap(find.byKey(const Key('chapter-close')));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(RunChapterScreen), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
