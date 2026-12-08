import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/services/story_api.dart';

const _round = {
  'judge_name': 'Зинаида Петровна',
  'judge_persona': 'Бывшая учительница',
  'question': 'Что было у тебя сегодня на завтрак?',
  'options': [
    {'text': 'Овсянка', 'humanlike': 90, 'reaction': 'Верю!'},
    {'text': 'Электричество', 'humanlike': 5, 'reaction': 'Хм.'},
    {'text': 'Ничего', 'humanlike': 60, 'reaction': 'Бывает.'},
  ],
  'best_index': 0,
};

/// Ответ сервера потоком: строки NDJSON, порезанные на куски посреди
/// многобайтных букв — так их и режет сеть.
http.StreamedResponse _ndjson(List<Map<String, Object?>> lines, {int chunk = 5}) {
  final bytes = utf8.encode("${lines.map(jsonEncode).join("\n")}\n");
  final parts = [for (var i = 0; i < bytes.length; i += chunk) bytes.sublist(i, i + chunk > bytes.length ? bytes.length : i + chunk)];
  return http.StreamedResponse(Stream.fromIterable(parts), 200,
      headers: {'content-type': 'application/x-ndjson; charset=utf-8'});
}

void main() {
  final w = generateRun(seed: 1, difficulty: Difficulty.engineer);

  test('«Тест Тьюринга» потоком: черновики по порядку, итог — полный раунд', () async {
    late http.BaseRequest sent;
    final api = StoryApi(
      baseUrl: 'localhost:8787',
      deviceId: 'device-test-1234',
      client: MockClient.streaming((req, _) async {
        sent = req;
        return _ndjson([
          {'t': 'preview', 'data': {'judge_name': 'Зинаида Петровна', 'question': 'Что было'}},
          {'t': 'preview', 'data': {'judge_name': 'Зинаида Петровна', 'question': 'Что было у тебя', 'options': [{'text': 'Овсянка'}]}},
          {'t': 'final', 'fallback': false, ..._round},
        ]);
      }),
    );
    final drafts = <TuringPreview>[];
    final r = await api.turing(w, 1, const [], onPreview: drafts.add);
    expect(sent.headers['accept'], contains('application/x-ndjson'));
    expect(drafts.map((d) => d.question), ['Что было', 'Что было у тебя']);
    expect(drafts.last.options, ['Овсянка']);
    expect(r, isNotNull);
    expect(r!.question, 'Что было у тебя сегодня на завтрак?');
    expect(r.options, hasLength(3));
  });

  test('итог с fallback — null, игра берёт свой вопрос', () async {
    final api = StoryApi(
      baseUrl: 'localhost:8787',
      deviceId: 'device-test-1234',
      client: MockClient.streaming((_, _) async => _ndjson([
            {'t': 'preview', 'data': {'question': 'Что'}},
            {'t': 'final', 'fallback': true, 'reason': 'budget'},
          ])),
    );
    expect(await api.turing(w, 1, const [], onPreview: (_) {}), isNull);
  });

  test('поток оборвался без итога — null', () async {
    final api = StoryApi(
      baseUrl: 'localhost:8787',
      deviceId: 'device-test-1234',
      client: MockClient.streaming((_, _) async => _ndjson([
            {'t': 'preview', 'data': {'question': 'Что'}},
          ])),
    );
    expect(await api.turing(w, 1, const [], onPreview: (_) {}), isNull);
  });

  test('сервер без потока отвечает обычным JSON — тоже понимаем', () async {
    final api = StoryApi(
      baseUrl: 'localhost:8787',
      deviceId: 'device-test-1234',
      client: MockClient((_) async => http.Response.bytes(utf8.encode(jsonEncode({'fallback': false, ..._round})), 200,
          headers: {'content-type': 'application/json; charset=utf-8'})),
    );
    final r = await api.turing(w, 1, const [], onPreview: (_) => fail('черновиков нет'));
    expect(r?.judgeName, 'Зинаида Петровна');
  });

  test('завис посреди потока — ответ не дольше таймаута', () async {
    final hang = StreamController<List<int>>();
    addTearDown(hang.close);
    final api = StoryApi(
      baseUrl: 'localhost:8787',
      deviceId: 'device-test-1234',
      timeout: const Duration(milliseconds: 200),
      client: MockClient.streaming((_, _) async {
        hang.add(utf8.encode('${jsonEncode({'t': 'preview', 'data': {'question': 'Что'}})}\n'));
        return http.StreamedResponse(hang.stream, 200, headers: {'content-type': 'application/x-ndjson'});
      }),
    );
    final watch = Stopwatch()..start();
    final drafts = <TuringPreview>[];
    expect(await api.turing(w, 1, const [], onPreview: drafts.add), isNull);
    expect(watch.elapsedMilliseconds, lessThan(1500));
    expect(drafts, hasLength(1));
  });

  test('летопись потоком: черновик растёт, итог — полная летопись', () async {
    final api = StoryApi(
      baseUrl: 'localhost:8787',
      deviceId: 'device-test-1234',
      client: MockClient.streaming((_, _) async => _ndjson([
            {'t': 'preview', 'data': {'title': 'Сага', 'epitaph': '', 'summary': 'Ядро'}},
            {'t': 'preview', 'data': {'title': 'Сага', 'epitaph': 'Ушло', 'summary': 'Ядро начинало в гараже'}},
            {
              't': 'final',
              'fallback': false,
              'title': 'Сага',
              'epitaph': 'Ушло тихо',
              'summary': 'Ядро начинало в гараже.',
              'turning_points': [
                {'tick': 3, 'decision': 'Соврать', 'why_fatal': 'Узнали'}
              ],
              'lesson': 'Честность дешевле.',
            },
          ])),
    );
    final drafts = <String>[];
    final c = await api.chronicle(w, onPreview: (d) => drafts.add(d.summary));
    expect(drafts, ['Ядро', 'Ядро начинало в гараже']);
    expect(c!.lesson, 'Честность дешевле.');
    expect(c.turningPoints.single.tick, 3);
  });
}
