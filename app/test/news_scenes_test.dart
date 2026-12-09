import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/l10n.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/news_forecasts.dart';
import 'package:voskhod/core/sim/news_scenes.dart';
import 'package:voskhod/core/sim/run_generator.dart';

NewsItem news(String id, Effects effects, {String category = 'tech'}) =>
    NewsItem(
      id: id,
      headline: 'Заголовок $id',
      date: '2026-12-09',
      category: category,
      effects: effects,
    );

WorldState world([int seed = 70]) =>
    generateRun(seed: seed, difficulty: Difficulty.engineer)..pending.clear();

PendingDecision? scene(WorldState w) =>
    w.pending.where((p) => isNewsScene(p.event.id)).firstOrNull;

void main() {
  tearDown(() => L.lang = Lang.ru);

  group('поворот новости', () {
    test('по самому сильному сдвигу', () {
      expect(newsAngle(news('a', {'regulation': 5})), NewsAngle.strictLaws);
      expect(newsAngle(news('b', {'regulation': -4})), NewsAngle.softLaws);
      expect(newsAngle(news('c', {'public_trust_ai': -3})), NewsAngle.trustDown);
      expect(newsAngle(news('d', {'public_trust_ai': 6})), NewsAngle.trustUp);
      expect(newsAngle(news('e', {'market': 3})), NewsAngle.marketUp);
      expect(newsAngle(news('f', {'market': -7})), NewsAngle.marketDown);
      expect(
        newsAngle(news('g', {'hype': 2, 'tech_level': 2}, category: 'ai')),
        NewsAngle.aiHype,
      );
      expect(
        newsAngle(news('h', {'tech_level': 4}, category: 'space')),
        NewsAngle.breakthrough,
      );
      expect(
        newsAngle(news('i', {'regulation': 3, 'market': -6})),
        NewsAngle.marketDown,
      );
    });

    test('мелкая новость — без сцены', () {
      expect(newsAngle(news('a', {'regulation': 2, 'hype': 2})), isNull);
      expect(newsAngle(news('b', {'tech_level': 5})), isNull,
          reason: 'прорыв — только наука и космос');
      expect(newsAngle(news('c', const {})), isNull);
    });
  });

  group('сцена по новости', () {
    test('крупная новость даёт карточку героя кампании с тремя ответами', () {
      final w = world();
      expect(applyNews(w, news('law', {'regulation': 5})), isTrue);
      final p = scene(w)!;
      final e = p.event;
      expect(e.id, 'news_scene_law');
      expect(e.text, contains('«Заголовок law»'));
      expect(e.speaker, w.cast.journalist.full.nom);
      expect(castMemberBySpeaker(w.cast, e.speaker)?.role, 'journalist');
      expect(e.choices, hasLength(3));
      expect(e.defaultChoice, newsSceneWaitChoice);
      expect(w.newsInEvents, contains('law'),
          reason: 'рассказчик не напишет вторую карточку о той же новости');
    });

    test('мелкая новость — только строка в журнале', () {
      final w = world();
      applyNews(w, news('small', {'hype': 1}));
      expect(scene(w), isNull);
      expect(w.newsFeed.single.id, 'small');
    });

    test('не чаще раза в $newsSceneCooldown дней', () {
      final w = world();
      applyNews(w, news('one', {'market': 5}));
      w.pending.clear();
      w.tick += newsSceneCooldown - 1;
      applyNews(w, news('two', {'market': 5}));
      expect(scene(w), isNull);
      w.tick += 1;
      applyNews(w, news('three', {'market': 5}));
      expect(scene(w)?.event.id, 'news_scene_three');
    });

    test('не рядом с прогнозом ядра и не поверх трёх решений', () {
      final w = world();
      final forecast = scene(w..pending.clear());
      expect(forecast, isNull);
      applyNews(w, news('a', {'market': 5}));
      final card = scene(w)!;
      w.pending
        ..clear()
        ..add(PendingDecision(
          event: StoryEvent(
            id: '${forecastPrefix}x',
            title: 't',
            text: 't',
            speaker: '',
            artKey: 'scene_generic',
            deadlineClass: DeadlineClass.normal,
            choices: card.event.choices,
            fingerprint: 'x',
          ),
          minutesLeft: 10,
        ));
      w.tick += newsSceneCooldown;
      expect(deliverNewsScene(w, news('b', {'market': 5})), isFalse);
      w.pending
        ..clear()
        ..addAll([card, card, card]);
      expect(deliverNewsScene(w, news('c', {'market': 5})), isFalse);
    });

    test('выбор меняет мир, а ресурсы растут с эпохой', () {
      final w = world();
      applyNews(w, news('lab', {'tech_level': 5}, category: 'science'));
      final e = scene(w)!.event;
      final data = w.res.data;
      resolveDecision(w, e.id, 0);
      expect(scene(w), isNull);
      expect(w.res.data, greaterThan(data));

      final late = world(71)..era = Era.corporation;
      applyNews(late, news('lab2', {'tech_level': 5}, category: 'science'));
      final lateData = scene(late)!.event.choices.first.effects['data']!;
      expect(lateData, greaterThan(e.choices.first.effects['data']!));
    });

    test('каждый поворот озвучен по-русски и по-английски', () {
      for (final lang in Lang.values) {
        L.lang = lang;
        for (final angle in NewsAngle.values) {
          final w = world();
          final e = newsSceneEvent(w, news('x', const {}), angle);
          expect(e.title.trim(), isNotEmpty);
          expect(e.choices, hasLength(3));
          final all = [e.title, e.text, for (final c in e.choices) c.label];
          final cyr = RegExp('[А-Яа-яЁё]');
          for (final t in all) {
            if (lang == Lang.en) {
              expect(cyr.hasMatch(t.replaceAll('Заголовок', '')), isFalse,
                  reason: '$angle: $t');
            }
          }
        }
      }
    });
  });
}
