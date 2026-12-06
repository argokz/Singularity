import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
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

  test('концовка зависит от морали', () {
    final g = generateRun(seed: 2, difficulty: Difficulty.engineer);
    g.morality = 50;
    expect(StoryApi.endingFor(g), 'savior');
    g.morality = -50;
    expect(StoryApi.endingFor(g), 'dark_genius');
  });
}
