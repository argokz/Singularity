import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/schedule.dart';
import 'package:voskhod/core/sim/story_plan.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/game/notification_forecast.dart';
import 'package:voskhod/services/save_service.dart';
import 'package:voskhod/services/story_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('поздняя биография не восстанавливает закрытый забег', () async {
    SharedPreferences.setMockInitialValues({});
    final game = await GameController.create();
    addTearDown(game.dispose);
    await game.startRun(Difficulty.engineer, 'Тест');
    final api = _DelayedBiography();
    game.api = api;
    expect((await game.hire(AgentClass.hacker, 'Лупа')).ok, isTrue);
    await api.requested.future;

    game.world!.status = RunStatus.lost;
    await game.closeRun();
    api.reply.complete((name: 'Лупа', bio: 'Запоздалый ответ', trait: ''));
    await Future<void>.delayed(Duration.zero);

    expect(game.saves.loadRun(), isNull);
    expect(game.saves.loadProfile().history, hasLength(1));
  });

  test(
    'буфер из двух событий сохраняется, исключает повторы и помнит говорящих',
    () async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create();
      addTearDown(game.dispose);
      await game.startRun(Difficulty.engineer, 'Тест');
      game.world!.flags.remove(campaignFlag); // проверяем автономный буфер обычной истории
      final api = _PreparedStoryApi();
      game.api = api;
      await game.sync();
      for (
        var attempt = 0;
        attempt < 10 && game.world!.preparedEvents.length < 2;
        attempt++
      ) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(api.seen, [
        [],
        ['тема 1'],
      ]);
      // каждой заготовке игра выбрала тип карточки и запомнила её
      expect(api.plans, everyElement(isNotNull));
      expect(game.world!.storyMemory.map((m) => m.title), ['Карточка 1', 'Карточка 2']);
      final saved = game.saves.loadRun()!;
      expect(saved.preparedEventsEra, Era.garage);
      expect(saved.preparedEvents.map((e) => e.fingerprint), [
        'тема 1',
        'тема 2',
      ]);
      await game.sync();
      expect(api.seen.length, 2);
    },
  );

  test('в «Живом мире» запас карточек больше: уведомления идут по ним', () async {
    SharedPreferences.setMockInitialValues({});
    final game = await GameController.create();
    addTearDown(game.dispose);
    unlockLive(game);
    await game.startRun(Difficulty.engineer, 'Тест', mode: GameMode.live);
    game.world!.flags.remove(campaignFlag);
    final api = _PreparedStoryApi();
    game.api = api;
    await game.sync();
    final target = preparedEventsTarget(GameMode.live);
    for (var attempt = 0; attempt < 40 && game.world!.preparedEvents.length < target; attempt++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(game.world!.preparedEvents, hasLength(target));
    expect(target, greaterThan(preparedEventsTarget(GameMode.session)));
  });

  test(
    'просроченный тап применяет автоматический выбор и возвращает отказ',
    () async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create();
      addTearDown(game.dispose);
      await game.setSchedule(
        const PlaySchedule([
          PlayWindow(
            weekdays: {1, 2, 3, 4, 5, 6, 7},
            startMinute: 0,
            endMinute: 24 * 60,
          ),
        ]),
      );
      // дедлайны в реальном времени есть только в «Живом мире»
      unlockLive(game);
      await game.startRun(Difficulty.engineer, 'Тест', mode: GameMode.live);
      final w = game.world!;
      w.pending.clear();
      final event = game.fallback.pick(w, game.profile.usedFallbacks);
      enqueueEvent(w, event);
      w.pending.single.minutesLeft = 0.01;
      w.lastSyncMs = DateTime.now()
          .subtract(const Duration(seconds: 5))
          .millisecondsSinceEpoch;

      expect(await game.decide(event.id, 0), isNull);
      expect(w.pending, isEmpty);
      expect(w.locked, isEmpty);
      expect(w.log.any((entry) => entry.text.contains('Вы не успели')), isTrue);
    },
  );
}

class _DelayedBiography extends StoryApi {
  _DelayedBiography() : super(baseUrl: '', deviceId: 'test-device');

  final requested = Completer<void>();
  final reply = Completer<({String name, String bio, String trait})?>();

  @override
  Future<({String name, String bio, String trait})?> agentBio(
    WorldState w,
    Agent a,
  ) {
    requested.complete();
    return reply.future;
  }
}

class _PreparedStoryApi extends StoryApi {
  _PreparedStoryApi()
    : super(baseUrl: 'https://story.invalid', deviceId: 'test-device');

  final seen = <List<String>>[];
  final plans = <StoryPlan?>[];

  @override
  Future<List<NewsItem>> fetchNews() async => const [];

  @override
  Future<StoryEvent?> fetchEvent(
    WorldState w, {
    required List<String> fingerprints,
    StoryPlan? plan,
    List<NewsItem> activeNews = const [],
  }) async {
    seen.add([...fingerprints]);
    plans.add(plan);
    final number = seen.length;
    return StoryEvent(
      id: 'mock-$number',
      title: 'Карточка $number',
      text: 'Выберите действие.',
      speaker: '',
      artKey: 'scene_garage',
      deadlineClass: DeadlineClass.normal,
      choices: [
        Choice(label: 'Да', effects: const {}),
        Choice(label: 'Нет', effects: const {}),
      ],
      fingerprint: 'тема $number',
    );
  }
}

/// «Живой мир» открывается после первой победы — даём её профилю.
void unlockLive(GameController game) => game.profile.history.add(const RunRecord(
      seed: 0,
      difficulty: Difficulty.engineer,
      status: RunStatus.won,
      reason: LossReason.none,
      era: Era.singularity,
      ticks: 300,
      ending: 'technocrat',
      finishedAtMs: 0,
    ));

