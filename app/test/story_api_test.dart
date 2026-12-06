import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/content/codex.dart';
import 'package:voskhod/core/content/endings.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/flagship.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/services/story_api.dart';

http.Response jsonResponse(Object body, [int code = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(body)), code,
    headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  final w = generateRun(seed: 1, difficulty: Difficulty.engineer);

  test('успешное событие переводится в игровые единицы', () async {
    late Map<String, dynamic> sent;
    final api = StoryApi(
      baseUrl: '192.168.1.5:8787',
      deviceId: 'device-test-1234',
      client: MockClient((req) async {
        expect(req.url.toString(), 'http://192.168.1.5:8787/v1/event');
        expect(req.headers['x-device-id'], 'device-test-1234');
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return jsonResponse({
          'fallback': false,
          'id': 'evt-1',
          'title': 'Журналистка у двери гаража',
          'text': 'Лена хочет интервью.',
          'speaker': 'Лена',
          'art_key': 'scene_garage',
          'deadline_class': 'urgent',
          'choices': [
            {'label': 'Честно', 'effects': {'influence': 5, 'morality': 6}},
            {'label': 'Соврать', 'effects': {'money': 10, 'suspicion': 12}, 'delayed_effects': {'money': -4}},
          ],
          'default_choice': 1,
          'fingerprint': 'журналистка просит интервью',
          'twist': false,
        });
      }),
    );
    final e = await api.fetchEvent(w, fingerprints: ['старое']);
    expect(e, isNotNull);
    expect(e!.deadlineClass, DeadlineClass.urgent);
    // influence больше не ресурс: приходит как есть и превращается в 🛡
    expect(e.choices[0].effects['influence'], 5);
    expect(e.choices[0].effects['morality'], 6); // не ресурс — без масштаба
    expect(e.choices[1].delayedEffects['money'], -20);
    expect(e.defaultChoice, 1);
    expect(sent['era'], 'garage');
    expect(sent['fingerprints'], ['старое']);
    expect((sent['art_keys'] as List), contains('scene_garage'));
    expect(jsonEncode(sent['world']).length, lessThan(8000));
  });

  test('fallback и сетевые ошибки дают null', () async {
    var api = StoryApi(
        baseUrl: 'http://x',
        deviceId: 'device-test-1234',
        client: MockClient((_) async => jsonResponse({'fallback': true, 'reason': 'refusal'})));
    expect(await api.fetchEvent(w, fingerprints: []), isNull);

    api = StoryApi(
        baseUrl: 'http://x',
        deviceId: 'device-test-1234',
        client: MockClient((_) async =>
            jsonResponse({'fallback': true, 'reason': 'rate_limited'}, 429)));
    expect(await api.fetchEvent(w, fingerprints: []), isNull);

    api = StoryApi(
        baseUrl: 'http://x',
        deviceId: 'device-test-1234',
        client: MockClient((_) async => throw http.ClientException('нет сети')));
    expect(await api.fetchEvent(w, fingerprints: []), isNull);
    expect(await api.fetchNews(), isEmpty);
  });

  test('без адреса сервера запросов нет', () async {
    final api = StoryApi(
        baseUrl: '',
        deviceId: 'device-test-1234',
        client: MockClient((_) async => fail('не должно быть запроса')));
    expect(await api.fetchEvent(w, fingerprints: []), isNull);
  });

  test('новости разбираются', () async {
    final api = StoryApi(
        baseUrl: 'http://x',
        deviceId: 'device-test-1234',
        client: MockClient((_) async => jsonResponse({
              'updated_at': '2026-12-03T06:00:12Z',
              'items': [
                {
                  'id': 'news-1',
                  'headline': 'Ракета Элона Маскера вывела спутник с котиками',
                  'date': '2026-12-02',
                  'category': 'space',
                  'effects': {'tech_level': 3, 'hype': 6}
                }
              ]
            })));
    final news = await api.fetchNews();
    expect(news.single.effects['hype'], 6);
  });

  test('концовка ядра без характера зависит от морали', () {
    final g = generateRun(seed: 2, difficulty: Difficulty.engineer)..status = RunStatus.won;
    g.morality = 50;
    expect(resolveEnding(g)!.id, 'guardian');
    g.morality = -50;
    expect(resolveEnding(g)!.id, 'emperor');
  });

  test('«Мир дня»: место и таблица приходят и от сервера без поля fallback', () async {
    for (final body in [
      {'date': '2026-12-06', 'me': {'rank': 2, 'score': 120}, 'top': [{'name': 'БИТ', 'score': 200, 'era': 'startup', 'days': 60}]},
      {'fallback': false, 'date': '2026-12-06', 'me': {'rank': 2, 'score': 120}, 'top': [{'name': 'БИТ', 'score': 200, 'era': 'startup', 'days': 60}]},
    ]) {
      final api = StoryApi(
        baseUrl: '192.168.1.5:8787',
        deviceId: 'device-test-1234',
        client: MockClient((req) async {
          expect(req.url.path, '/v1/daily/score');
          return jsonResponse(body);
        }),
      );
      final board = await api.dailyScore(date: '2026-12-06', name: 'ВОСХОД', score: 120, era: Era.startup, days: 60);
      expect(board, isNotNull);
      expect(board!.me?.rank, 2);
      expect(board.top.single.name, 'БИТ');
    }
    final broken = StoryApi(
      baseUrl: '192.168.1.5:8787',
      deviceId: 'device-test-1234',
      client: MockClient((_) async => jsonResponse({'fallback': true, 'reason': 'bad_request'}, 400)),
    );
    expect(await broken.dailyScore(date: 'x', name: 'n', score: 1, era: Era.garage, days: 1), isNull);
  });

  test('рассказчик знает Кодекс и флагманский продукт', () {
    final w = generateRun(seed: 5, difficulty: Difficulty.engineer);
    expect(StoryApi.worldSummary(w).containsKey('codex'), isFalse);
    expect(StoryApi.worldSummary(w).containsKey('product'), isFalse);
    w.era = Era.startup;
    final d = codexOffers(w).first;
    expect(adoptDirective(w, d.id).ok, isTrue);
    expect(launchProduct(w, 'alarm').ok, isTrue);
    final summary = StoryApi.worldSummary(w);
    final codex = summary['codex'] as List;
    expect(codex.single, {'title': d.title, 'boon': d.boon, 'price': d.price, 'forbids': d.forbids});
    expect(summary.containsKey('codex_broken'), isFalse);
    final product = summary['product'] as Map;
    expect(product['title'], activeProduct(w)!.title);
    expect(product['stars'], 3);
    expect(jsonEncode(summary).length, lessThan(8000));
  });
}
