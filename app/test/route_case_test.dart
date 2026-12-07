import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/route_case.dart';
import 'package:voskhod/core/activities/training_puzzles.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/bot.dart';
import 'package:voskhod/core/sim/missions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/game/world_map.dart';

WorldState campaignWorld({int seed = 42, bool campaign = true}) {
  final w = generateRun(
    seed: seed,
    difficulty: Difficulty.intern,
    withCampaign: campaign,
  );
  for (final p in [...w.pending]) {
    resolveDecision(w, p.event.id, 0);
  }
  w.hallucination = 0; // без «сбоя модели»: задание точно удаётся
  return w;
}

Agent addAgent(WorldState w, String name, {Gender gender = Gender.f}) {
  final a = Agent(
    id: w.newId('a'),
    name: name,
    cls: AgentClass.marketer,
    gender: gender,
  );
  w.agents.add(a);
  return a;
}

/// Удачное задание агента [a] (шанс успеха 100%).
void succeed(WorldState w, Agent a) {
  a.mission = Mission(
    type: MissionType.campaign,
    regionId: w.regions.first.id,
    startTick: w.tick,
    endTick: w.tick,
    successChance: 1,
  );
  a.status = AgentStatus.mission;
  resolveMission(w, a, Rng(7));
}

int casesPending(WorldState w) =>
    w.pending.where((p) => p.event.id == routeCaseEventId).length;

List<int> sorted(RouteCaseLog log) => List.generate(log.count, (i) => i);

void main() {
  group('дело агента: две ведомости', () {
    test('открывается один раз — для первого нанятого агента', () {
      final w = campaignWorld();
      final first = addAgent(w, 'Ника');
      final second = addAgent(w, 'Тимур', gender: Gender.m);

      succeed(w, second);
      expect(w.routeCase, isNull, reason: 'второй агент дела не приносит');

      succeed(w, first);
      final c = w.routeCase!;
      expect(c.agentId, first.id);
      expect(c.agentName, 'Ника');
      expect(c.status, RouteCaseStatus.open);
      expect(casesPending(w), 1);
      final card = w.pending
          .singleWhere((p) => p.event.id == routeCaseEventId)
          .event;
      expect(card.speaker, 'Ника');
      expect(card.text, contains('Ника вернулась'));
      expect(card.text, contains('две ведомости'));
      expect(campaignEventLabel(card), 'ДЕЛО АГЕНТА');
      expect(w.log.last.text, contains('Ника принесла'));

      // повторные удачи — то же дело, новая карточка не появляется
      succeed(w, first);
      succeed(w, second);
      expect(identical(w.routeCase, c), isTrue);
      expect(casesPending(w), 1);
    });

    test('не открывается без кампании и после первой удачи агента', () {
      final free = campaignWorld(campaign: false);
      succeed(free, addAgent(free, 'Ника'));
      expect(free.routeCase, isNull);

      final w = campaignWorld();
      final a = addAgent(w, 'Ника');
      a.xp = 1; // уже приносил удачу раньше (старое сохранение)
      succeed(w, a);
      expect(w.routeCase, isNull);

      // первая удача пришлась на «Корпорацию» — дело не откроется и позже
      final late = campaignWorld();
      final b = addAgent(late, 'Ника');
      late.era = Era.corporation;
      succeed(late, b);
      expect(late.routeCase, isNull);
      late.era = Era.startup;
      succeed(late, b..xp = 0);
      expect(late.routeCase, isNull);
    });

    test('обучение до первого задания не отменяет дело', () {
      final w = campaignWorld();
      final a = addAgent(w, 'Ника');
      a.level = 2; // уровень с обучения, а не за удачу
      succeed(w, a);
      expect(w.routeCase?.agentId, a.id);
      expect(casesPending(w), 1);
    });

    test('журнал: полоски по времени, пропала остановка из середины', () {
      for (var seed = 0; seed < 40; seed++) {
        for (final hardness in [0, 1]) {
          final log = RouteCaseLog.forSeed(seed, hardness);
          expect(log.count, StripPuzzle.stripsFor(hardness));
          expect(log.stops.toSet(), hasLength(log.count));
          expect(log.stops.last, 'Депо');
          for (var i = 1; i < log.count; i++) {
            expect(log.minutes[i], greaterThan(log.minutes[i - 1]));
          }
          expect(log.missing, inInclusiveRange(1, log.count - 2));
          expect(log.report, isNot(contains(log.missingStop)));
          expect(log.report, hasLength(log.count - 1));
          expect(log.accepts(sorted(log), log.missing), isTrue);
          expect(log.accepts(sorted(log), 0), isFalse);
        }
      }
      // в «Стартапе» полос больше
      final w = campaignWorld();
      w.era = Era.startup;
      succeed(w, addAgent(w, 'Ника'));
      expect(w.routeCase!.hardness, 1);
      final puzzle = routeCasePuzzle(w, w.routeCase!);
      expect(puzzle.count, 5);
      expect(puzzle.solved, isFalse);
    });

    test('сшили журнал → вечерний рейс на карте, доверие и маскировка', () {
      final w = campaignWorld();
      succeed(w, addAgent(w, 'Ника'));
      final c = w.routeCase!;
      final log = RouteCaseLog.of(w, c);
      final home = w.regions.first;
      final mask = w.res.mask;
      final trust = w.globals.publicTrustAi;
      final stance = home.stance;
      final money = w.res.money;

      final shuffled = routeCasePuzzle(w, c).order;
      expect(solveRouteCase(w, shuffled, log.missing), isNotNull);
      expect(solveRouteCase(w, sorted(log), 0), contains('в отчёте есть'));
      expect(c.status, RouteCaseStatus.open);

      expect(solveRouteCase(w, sorted(log), log.missing), isNull);
      expect(c.status, RouteCaseStatus.found);
      expect(c.missingStop, log.missingStop);
      expect(casesPending(w), 0);
      expect(w.flags, contains(routeCaseFoundFlag));
      expect(w.res.mask, closeTo(mask + routeCaseMask, 0.001));
      expect(w.globals.publicTrustAi, greaterThan(trust));
      expect(home.stance, greaterThan(stance));
      expect(w.res.money, money);
      expect(w.routes.single.regionId, home.id);
      expect(w.routes.single.title, contains(w.startCity));
      expect(w.log.last.text, contains('вечерний рейс'));
      expect(routeHearingDue(w), isFalse);
      expect(routeCaseMemory(w), contains(log.missingStop));

      // дело закрыто: повторно не решается
      expect(solveRouteCase(w, sorted(log), log.missing), isNotNull);
      expect(w.routes, hasLength(1));
    });

    test('отчёт как есть → экономия, затем слушания с водителем', () {
      final w = campaignWorld();
      succeed(w, addAgent(w, 'Ника'));
      final c = w.routeCase!;
      final money = w.res.money;

      resolveDecision(w, routeCaseEventId, 0);
      expect(c.status, RouteCaseStatus.accepted);
      expect(w.flags, contains(routeCaseAcceptedFlag));
      expect(w.res.money, greaterThan(money));
      expect(w.routes, isEmpty);
      expect(c.driverName, isNotEmpty);
      expect(c.driverName, isNot('Ника'));
      expect(
        c.hearingTick - w.tick,
        inInclusiveRange(routeHearingMinDays, routeHearingMaxDays),
      );
      // журнал уже не сшить
      final log = RouteCaseLog.of(w, c);
      expect(solveRouteCase(w, sorted(log), log.missing), isNotNull);

      expect(routeHearingDue(w), isFalse);
      deliverRouteHearing(w);
      expect(w.pending.any((p) => p.event.id == routeHearingEventId), isFalse);

      w.tick = c.hearingTick;
      expect(routeHearingDue(w), isTrue);
      deliverRouteHearing(w);
      deliverRouteHearing(w);
      final hearing = w.pending
          .where((p) => p.event.id == routeHearingEventId)
          .single
          .event;
      expect(hearing.speaker, 'Водитель ${c.driverName}');
      expect(hearing.title, 'На слушания приходит водитель');
      expect(hearing.text, contains(c.missingStop));
      expect(hearing.text, contains('Ника'));
      expect(routeHearingDue(w), isFalse);
      expect(routeCaseMemory(w), contains('пропала из расписания'));

      resolveDecision(w, routeHearingEventId, 0);
      expect(c.hearing, RouteHearing.restored);
      expect(w.routes.single.regionId, w.regions.first.id);
      expect(routeCaseMemory(w), contains('вернули'));
    });

    test('слушания по истечении срока: отчёт остаётся', () {
      final w = campaignWorld();
      succeed(w, addAgent(w, 'Ника'));
      resolveDecision(w, routeCaseEventId, 0, timedOut: true);
      final c = w.routeCase!;
      expect(c.status, RouteCaseStatus.accepted);
      w.tick = c.hearingTick;
      deliverRouteHearing(w);
      resolveDecision(w, routeHearingEventId, 0, timedOut: true);
      expect(c.hearing, RouteHearing.kept);
      expect(w.flags, contains(routeHearingKeptFlag));
      expect(w.routes, isEmpty);
      expect(w.echoes.any((e) => e.summary.contains(c.driverName)), isTrue);
    });

    test('рассказчик даёт текст слушаний, герой и варианты — свои', () {
      final w = campaignWorld();
      succeed(w, addAgent(w, 'Ника'));
      resolveDecision(w, routeCaseEventId, 0);
      final c = w.routeCase!;
      w.tick = c.hearingTick;
      final focus = routeHearingFocus(w);
      expect(focus['hero'], 'Водитель ${c.driverName}');
      expect(focus['missing_stop'], c.missingStop);
      expect(focus['agent'], 'Ника');

      deliverRouteHearing(
        w,
        narrated: StoryEvent(
          id: 'server_1',
          title: 'Водитель с ведомостью',
          text: 'В зал вошёл человек с термосом и старым расписанием.',
          speaker: 'Кто-то другой',
          artKey: 'scene_generic',
          deadlineClass: DeadlineClass.urgent,
          choices: [
            Choice(label: 'А', effects: {'money': 50}),
            Choice(label: 'Б', effects: {}),
          ],
          fingerprint: 'x',
        ),
      );
      final e = w.pending
          .singleWhere((p) => p.event.id == routeHearingEventId)
          .event;
      expect(e.title, 'Водитель с ведомостью');
      expect(e.text, contains('термосом'));
      expect(e.speaker, 'Водитель ${c.driverName}');
      expect(e.choices.map((c) => c.label), [
        'Вернуть остановку и извиниться',
        'Оставить отчёт: экономия важнее',
      ]);
    });

    test('дело и маршрут переживают сохранение, старые сейвы грузятся', () {
      final w = campaignWorld();
      succeed(w, addAgent(w, 'Ника'));
      final log = RouteCaseLog.of(w, w.routeCase!);
      solveRouteCase(w, sorted(log), log.missing);

      final loaded = WorldState.fromJson(
        jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>,
      );
      final c = loaded.routeCase!;
      expect(c.status, RouteCaseStatus.found);
      expect(c.agentName, 'Ника');
      expect(c.agentGender, Gender.f);
      expect(c.missingStop, log.missingStop);
      expect(loaded.routes.single.regionId, w.regions.first.id);
      expect(loaded.routes.single.title, w.routes.single.title);

      // слушания тоже сохраняются
      final other = campaignWorld(seed: 7);
      succeed(other, addAgent(other, 'Лев', gender: Gender.m));
      resolveDecision(other, routeCaseEventId, 0);
      final copy = WorldState.fromJson(
        jsonDecode(jsonEncode(other.toJson())) as Map<String, dynamic>,
      ).routeCase!;
      expect(copy.status, RouteCaseStatus.accepted);
      expect(copy.driverName, other.routeCase!.driverName);
      expect(copy.driverGender, other.routeCase!.driverGender);
      expect(copy.hearingTick, other.routeCase!.hearingTick);
      expect(copy.hearingDelivered, isFalse);

      final old = w.toJson()
        ..remove('routeCase')
        ..remove('routes');
      final legacy = WorldState.fromJson(
        jsonDecode(jsonEncode(old)) as Map<String, dynamic>,
      );
      expect(legacy.routeCase, isNull);
      expect(legacy.routes, isEmpty);
    });

    test('карта рисует вечерний рейс у родного региона', () {
      final w = campaignWorld();
      succeed(w, addAgent(w, 'Ника'));
      final log = RouteCaseLog.of(w, w.routeCase!);
      solveRouteCase(w, sorted(log), log.missing);
      expect(mapPins, contains(w.routes.single.regionId));
      for (final progress in [0.5, null]) {
        final recorder = PictureRecorder();
        paintWorldMap(Canvas(recorder), mapSize, w, progress: progress);
        recorder.endRecording().dispose();
      }
    });

    test('контроллер: «Сшивка» сохраняет маршрут', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create(enableAudio: false);
      addTearDown(game.dispose);
      await game.startRun(Difficulty.intern, 'ВОСХОД');
      final w = game.world!;
      for (final p in [...w.pending]) {
        resolveDecision(w, p.event.id, 0);
      }
      w.hallucination = 0;
      succeed(w, addAgent(w, 'Ника'));
      final log = RouteCaseLog.of(w, w.routeCase!);

      expect((await game.submitRouteCase(sorted(log), 0)).ok, isFalse);
      final results = await Future.wait([
        game.submitRouteCase(sorted(log), log.missing),
        game.submitRouteCase(sorted(log), log.missing),
      ]);
      expect(results.where((r) => r.ok), hasLength(1));
      final saved = game.saves.loadRun()!;
      expect(saved.routeCase!.status, RouteCaseStatus.found);
      expect(saved.routes.single.regionId, saved.regions.first.id);
      expect(saved.pending.any((p) => p.event.id == routeCaseEventId), isFalse);
    });

    test('контроллер без сети: слушания — авторской карточкой', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create(enableAudio: false);
      addTearDown(game.dispose);
      await game.startRun(Difficulty.intern, 'ВОСХОД');
      expect(game.api.configured, isFalse);
      final w = game.world!;
      for (final p in [...w.pending]) {
        resolveDecision(w, p.event.id, 0);
      }
      w.hallucination = 0;
      succeed(w, addAgent(w, 'Ника'));
      resolveDecision(w, routeCaseEventId, 0);
      final c = w.routeCase!;
      w.tick = c.hearingTick;
      await game.sync(refreshStory: false);
      final e = w.pending
          .singleWhere((p) => p.event.id == routeHearingEventId)
          .event;
      expect(e.title, 'На слушания приходит водитель');
      expect(e.speaker, routeDriverSpeaker(c));
      expect(c.hearingDelivered, isTrue);
    });

    test('бот проходит дело в кампании и не ломает забег', () {
      var opened = 0;
      var found = 0;
      var hearings = 0;
      for (var i = 0; i < 12; i++) {
        final r = simulateRun(
          1000 + i * 7919,
          runFactory(Difficulty.intern, withCampaign: true),
          maxTicks: 120,
        );
        final c = r.world.routeCase;
        if (c == null) continue;
        opened++;
        if (c.status == RouteCaseStatus.found) found++;
        if (c.hearingDelivered) hearings++;
      }
      expect(opened, greaterThan(0));
      expect(found + hearings, greaterThan(0));
    });
  });
}
