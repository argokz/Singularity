// ignore_for_file: avoid_print
// Проверка связи с сервером: dart run tool/smoke_server.dart http://127.0.0.1:8787
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/services/story_api.dart';

Future<void> main(List<String> args) async {
  final api = StoryApi(
      baseUrl: args.isEmpty ? 'http://127.0.0.1:8787' : args.first,
      deviceId: 'smoke-test-device');
  print('health: ${await api.health()}');
  final w = generateRun(seed: 42, difficulty: Difficulty.engineer);
  final e = await api.fetchEvent(w, fingerprints: const []);
  print(e == null
      ? 'event: fallback (запасное событие)'
      : 'event: ${e.title} — ${e.choices.map((c) => c.label).join(' | ')}');
  final news = await api.fetchNews();
  print('news: ${news.length} шт.');
  for (final n in news.take(5)) {
    print('  📰 ${n.headline} (${n.date})');
  }
}
