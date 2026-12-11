import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/news_scenes.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/services/story_api.dart';

final _law = NewsItem(
  id: 'law1',
  headline: 'Совет городов обязал ИИ-сервисы раскрывать источники данных',
  date: '2026-12-09',
  category: 'tech',
  effects: const {'regulation': 6},
);

WorldState _world() => generateRun(seed: 70, difficulty: Difficulty.engineer)..pending.clear();

/// Рассказчик, который считает вызовы; [reply] — его ответ (null — сбой).
class _NarratorApi extends StoryApi {
  ({String title, String text})? reply;
  final briefs = <NewsSceneBrief>[];
  _NarratorApi(this.reply) : super(baseUrl: 'https://story.invalid', deviceId: 'phone-a-0001');

  @override
  Future<({String title, String text})?> newsScene(WorldState w, NewsSceneBrief brief) async {
    briefs.add(brief);
    return reply;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('сцена для рассказчика', () {
    test('бриф: заголовок новости, поворот, герой и подписи вариантов', () {
      final w = _world();
      expect(deliverNewsScene(w, _law), isTrue);
      final p = newsSceneForNarrator(w)!;
      final b = newsSceneBrief(w, p.event)!;
      expect(b.headline, _law.headline);
      expect(b.angle, NewsAngle.strictLaws);
      expect(b.hero.name.nom, w.cast.journalist.name.nom);
      expect(b.choices, [for (final c in p.event.choices) c.label]);
      expect(b.baseText, isNot(contains('📰')));
      expect(b.baseTitle, p.event.title);
    });

    test('текст рассказчика меняет только заголовок и реплику; одна попытка на сцену', () {
      final w = _world();
      deliverNewsScene(w, _law);
      final before = w.pending.single;
      before.minutesLeft = 7;
      markNewsSceneTold(w);
      expect(newsSceneForNarrator(w), isNull, reason: 'повторно не просим');
      expect(applyNewsSceneText(w, before.event.id, 'Источники — на стол', 'Ника листает постановление: «Что покажешь?»'), isTrue);
      final after = w.pending.single;
      expect(after.event.title, 'Источники — на стол');
      expect(after.event.text, startsWith('📰 «${_law.headline}»\n\n'));
      expect(after.event.text, endsWith('Что покажешь?»'));
      expect(after.minutesLeft, 7);
      expect(jsonEncode([for (final c in after.event.choices) c.toJson()]), jsonEncode([for (final c in before.event.choices) c.toJson()]));
      expect(after.event.defaultChoice, before.event.defaultChoice);
      // решённую сцену не трогаем
      resolveDecision(w, after.event.id, 0);
      expect(applyNewsSceneText(w, after.event.id, 'x', 'y'), isFalse);
    });

    test('следующая сцена снова просит рассказчика', () {
      final w = _world();
      deliverNewsScene(w, _law);
      markNewsSceneTold(w);
      resolveDecision(w, w.pending.single.event.id, 1);
      w.tick += newsSceneCooldown;
      expect(deliverNewsScene(w, NewsItem(id: 'law2', headline: 'Ещё закон', date: '2026-12-10', category: 'tech', effects: const {'regulation': 5})), isTrue);
      expect(newsSceneForNarrator(w), isNotNull);
    });
  });

  group('контроллер', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      (await GameController.create(enableAudio: false)).dispose();
    });

    Future<(GameController, _NarratorApi)> started(({String title, String text})? reply) async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create(enableAudio: false);
      addTearDown(game.dispose);
      final api = _NarratorApi(reply);
      game.api = api;
      await game.startRun(Difficulty.intern, 'ВЕСТИ');
      game.world!.pending.clear();
      return (game, api);
    }

    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    test('рассказчик переписывает сцену один раз; текст переживает сохранение', () async {
      final (game, api) = await started((title: 'Источники — на стол', text: 'Герой листает постановление: «Что покажешь?»'));
      final w = game.world!;
      deliverNewsScene(w, _law);
      await game.sync();
      await settle();
      expect(api.briefs, hasLength(1));
      final scene = w.pending.firstWhere((p) => isNewsScene(p.event.id));
      expect(scene.event.title, 'Источники — на стол');
      await game.sync();
      await settle();
      expect(api.briefs, hasLength(1), reason: 'одна попытка на сцену');
      final again = await GameController.create(enableAudio: false);
      addTearDown(again.dispose);
      expect(again.world!.pending.firstWhere((p) => isNewsScene(p.event.id)).event.title, 'Источники — на стол');
    });

    test('сбой рассказчика — авторский текст и без повторов', () async {
      final (game, api) = await started(null);
      final w = game.world!;
      deliverNewsScene(w, _law);
      final authored = w.pending.firstWhere((p) => isNewsScene(p.event.id)).event.text;
      await game.sync();
      await settle();
      await game.sync();
      await settle();
      expect(api.briefs, hasLength(1));
      expect(w.pending.firstWhere((p) => isNewsScene(p.event.id)).event.text, authored);
    });
  });
}
