import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

NewsItem item(int i, {String category = 'tech', Effects effects = const {'hype': 3}}) =>
    NewsItem(id: 'n$i', headline: 'Новость $i', date: '2026-12-0$i', category: category, effects: effects);

void main() {
  test('новости выходят по одной раз в 5–8 дней, а не разом', () {
    final w = generateRun(seed: 41, difficulty: Difficulty.engineer);
    queueNews(w, [for (var i = 1; i <= 6; i++) item(i)]);
    expect(w.appliedNews, isEmpty);
    final releaseDays = <int>[];
    for (var d = 0; d < 45 && w.isAlive; d++) {
      final before = w.appliedNews.length;
      advanceTick(w);
      w.pending.clear();
      if (w.appliedNews.length > before) releaseDays.add(w.tick);
    }
    expect(releaseDays.length, greaterThanOrEqualTo(5));
    for (var i = 1; i < releaseDays.length; i++) {
      expect(releaseDays[i] - releaseDays[i - 1], inInclusiveRange(5, 8));
    }
  });

  test('повторная загрузка той же ленты не ставит новости второй раз', () {
    final w = generateRun(seed: 42, difficulty: Difficulty.engineer);
    queueNews(w, [item(1), item(2)]);
    queueNews(w, [item(1), item(2), item(3)]);
    expect(w.newsQueue.map((n) => n.id), ['n1', 'n2', 'n3']);
  });

  test('новость о законах ужесточает регион и пишет, что изменилось', () {
    final w = generateRun(seed: 43, difficulty: Difficulty.engineer);
    final before = {for (final r in w.regions) r.id: r.regulation};
    applyNews(w, item(1, category: 'tech', effects: const {'regulation': 5}));
    expect(w.regions.any((r) => r.regulation > before[r.id]!), isTrue);
    expect(w.newsNotes['n1'], contains('ужесточили законы'));
    expect(w.newsFeed.single.id, 'n1');
  });

  test('новость об ИИ усиливает соперника, если он уже в игре', () {
    final w = generateRun(seed: 44, difficulty: Difficulty.engineer);
    for (final r in w.rivals) {
      expect(r.activeFrom, isNonNegative);
    }
    w.tick = 1000;
    final strongest = w.rivals.reduce((a, b) => a.power >= b.power ? a : b);
    final power = strongest.power;
    applyNews(w, item(2, category: 'ai', effects: const {'hype': 4, 'tech_level': 2}));
    expect(strongest.power, greaterThan(power));
    expect(w.newsNotes['n2'], contains(strongest.name));
  });

  test('очередь новостей сохраняется', () {
    final w = generateRun(seed: 45, difficulty: Difficulty.engineer);
    queueNews(w, [item(1), item(2)]);
    final copy = WorldState.fromJson(w.toJson());
    expect(copy.newsQueue.map((n) => n.id), ['n1', 'n2']);
    expect(copy.nextNewsTick, w.nextNewsTick);
  });
}
