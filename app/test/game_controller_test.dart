import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/schedule.dart';
import 'package:voskhod/game/game_controller.dart';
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
    'буфер из трёх событий сохраняется и исключает повторы в запросах',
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
        attempt < 10 && game.world!.preparedEvents.length < 3;
        attempt++
      ) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(api.seen, [
        [],
        ['тема 1'],
        ['тема 1', 'тема 2'],
      ]);
      final saved = game.saves.loadRun()!;
      expect(saved.preparedEventsEra, Era.garage);
      expect(saved.preparedEvents.map((e) => e.fingerprint), [
        'тема 1',
        'тема 2',
        'тема 3',
      ]);
      await game.sync();
      expect(api.seen.length, 3);
    },
  );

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
      await game.startRun(Difficulty.engineer, 'Тест');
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

  @override
  Future<List<NewsItem>> fetchNews() async => const [];

  @override
  Future<StoryEvent?> fetchEvent(
    WorldState w, {
    required List<String> fingerprints,
    List<NewsItem> activeNews = const [],
  }) async {
    seen.add([...fingerprints]);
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
