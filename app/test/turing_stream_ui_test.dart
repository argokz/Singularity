import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/services/story_api.dart';
import 'package:voskhod/ui/activities/turing.dart';
import 'package:voskhod/ui/manga.dart';

import 'app_smoke_test.dart' show waitFor;

Future<GameController> _openRun(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  await t.runAsync(() => rootBundle.loadString('assets/content/fallback_events.json'));
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, find.text('НОВЫЙ МИР'));
  final game = GameScope.read(t.element(find.text('НОВЫЙ МИР')));
  await game.startRun(Difficulty.engineer, 'Тест');
  await waitFor(t, find.text('ВОПРОС ЭПОХИ'));
  game.world!.pending.clear();
  t.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
  game.setSpeed(0);
  await _settle(t);
  return game;
}

/// Отпустить ответ сервера: поток читается в настоящем цикле событий.
Future<void> _release(WidgetTester t, Completer<void> gate) async {
  await t.runAsync(() async {
    gate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 30));
  });
  await _settle(t);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Map<String, Object?> _round(int n) => {
      'judge_name': 'Судья $n',
      'judge_persona': 'Персона $n',
      'question': 'Вопрос номер $n целиком?',
      'options': [
        {'text': 'Ответ А$n', 'humanlike': 80, 'reaction': 'Да'},
        {'text': 'Ответ Б$n', 'humanlike': 10, 'reaction': 'Нет'},
        {'text': 'Ответ В$n', 'humanlike': 40, 'reaction': 'Ну'},
      ],
      'best_index': 0,
    };

void main() {
  testWidgets('Тест Тьюринга: вопрос виден по мере письма, следующий готовится, пока игрок отвечает', (t) async {
    final game = await _openRun(t);
    final requests = <int>[];
    final gates = <int, Completer<void>>{};
    game.api = StoryApi(
      baseUrl: 'localhost:8787',
      deviceId: 'device-test-1234',
      client: MockClient.streaming((req, body) async {
        if (!req.url.path.endsWith('/v1/turing')) {
          return http.StreamedResponse(Stream.value(utf8.encode('{}')), 500);
        }
        final n = (jsonDecode(await body.bytesToString()) as Map)['round'] as int;
        requests.add(n);
        final out = StreamController<List<int>>();
        String line(Object v) => '${jsonEncode(v)}\n';
        out.add(utf8.encode(line({
          't': 'preview',
          'data': {'judge_name': 'Судья $n', 'judge_persona': 'Персона $n', 'question': 'Вопрос номер $n', 'options': [{'text': 'Ответ А$n'}]},
        })));
        final gate = gates[n] = Completer<void>();
        unawaited(gate.future.then((_) {
          out.add(utf8.encode(line({'t': 'final', 'fallback': false, ..._round(n)})));
          out.close();
        }));
        return http.StreamedResponse(out.stream, 200, headers: {'content-type': 'application/x-ndjson'});
      }),
    );
    addTearDown(() {
      for (final g in gates.values) {
        if (!g.isCompleted) g.complete();
      }
    });

    t.state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => const TuringScreen()));
    await _settle(t);

    // черновик: судья и вопрос; вариант уже виден — значит вопрос дописан и
    // курсора нет. Нажать вариант нельзя, пока не пришёл итог
    expect(find.text('«Вопрос номер 1»'), findsOneWidget);
    expect(find.textContaining('▍'), findsNothing);
    expect(find.text('Судья 1'), findsOneWidget);
    final draftButton = find.widgetWithText(MangaButton, 'Ответ А1');
    expect(t.widget<MangaButton>(draftButton).onPressed, isNull);
    expect(requests, [1]);

    await _release(t, gates[1]!);
    expect(find.text('«Вопрос номер 1 целиком?»'), findsOneWidget);
    expect(t.widget<MangaButton>(find.widgetWithText(MangaButton, 'Ответ А1')).onPressed, isNotNull);
    // пока игрок думает, рассказчик уже пишет второй вопрос
    expect(requests, [1, 2]);

    await _release(t, gates[2]!);
    await t.tap(find.text('Ответ А1'));
    await _settle(t);
    await t.ensureVisible(find.text('СЛЕДУЮЩИЙ ВОПРОС'));
    await t.tap(find.text('СЛЕДУЮЩИЙ ВОПРОС'));
    await t.pump();
    await t.pump();
    // второй вопрос готов заранее: без ожидания
    expect(find.text('«Вопрос номер 2 целиком?»'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await _settle(t);
    expect(requests, [1, 2, 3]);
    await _release(t, gates[3]!);
  });
}
