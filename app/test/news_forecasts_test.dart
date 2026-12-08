import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/news_forecasts.dart';
import 'package:voskhod/core/sim/run_generator.dart';

NewsItem item(String id, Effects effects, {String category = 'tech'}) =>
    NewsItem(id: id, headline: 'Заголовок $id', date: '2026-12-08', category: category, effects: effects);

/// Мир на второй неделе, без карточек в очереди.
WorldState world([int seed = 501]) {
  final w = generateRun(seed: seed, difficulty: Difficulty.engineer);
  w.tick = 10;
  w.pending.clear();
  return w;
}

PendingDecision card(WorldState w) => w.pending.firstWhere((p) => isForecastCard(p.event.id));

/// Ответить на карточку прогноза: 0 — согласиться, 1 — поспорить.
void answer(WorldState w, int i) {
  resolveDecision(w, card(w).event.id, i);
}

void main() {
  group('прогноз ядра по новости', () {
    test('новость о законах наводит ядро на прогноз о новых правилах', () {
      final w = world();
      applyNews(w, item('a', const {'regulation': 5, 'tech_level': 1}));
      final f = openForecast(w)!;
      expect(f.topic, 'reg_up');
      expect(f.newsId, 'a');
      final e = card(w).event;
      expect(e.title, 'Прогноз: правила для ИИ ужесточат');
      expect(e.speaker, w.core.name);
      expect(e.text, contains('Заголовок a'));
      expect(e.text, contains('Мой прогноз: следующая новость принесёт новые правила для ИИ'));
      expect(e.choices.map((c) => c.label), [forecastAgreeLabel, forecastDisputeLabel]);
      // без ставок: ответ ничего не стоит
      expect(e.choices.every((c) => c.effects.isEmpty && c.gives.isEmpty), isTrue);
      expect(campaignEventLabel(e), 'ПРОГНОЗ ЯДРА');
    });

    test('без заметного тренда ядро ждёт роста рынка', () {
      final w = world();
      applyNews(w, item('a', const {'hype': 1}));
      expect(openForecast(w)!.topic, 'market_up');
    });

    test('в первую неделю прогнозов нет', () {
      final w = world()..tick = 3;
      applyNews(w, item('a', const {'regulation': 5}));
      expect(w.forecasts, isEmpty);
    });

    test('при полной очереди карточек прогноз пропускается', () {
      final w = world();
      applyNews(w, item('a', const {'regulation': 5}));
      final first = card(w);
      w.pending
        ..clear()
        ..addAll([first, first]);
      w.forecasts.clear();
      applyNews(w, item('b', const {'regulation': 5}));
      expect(w.forecasts, isEmpty);
    });
  });

  group('итог по следующей новости', () {
    for (final c in [
      (stance: 0, next: const {'regulation': 2.0}, right: true, data: true, verdict: 'Вы были согласны'),
      (stance: 0, next: const {'hype': 3.0}, right: false, data: false, verdict: 'ошиблись оба'),
      (stance: 1, next: const {'hype': 3.0}, right: false, data: true, verdict: 'Вы были правы'),
      (stance: 1, next: const {'regulation': 2.0}, right: true, data: true, verdict: 'Вы спорили'),
    ]) {
      test('${c.stance == 0 ? 'согласие' : 'спор'}, прогноз ${c.right ? 'сбылся' : 'не сбылся'}', () {
        final w = world();
        applyNews(w, item('a', const {'regulation': 5}));
        answer(w, c.stance);
        final f = w.forecasts.single;
        expect(f.stance, c.stance == 0 ? ForecastStance.agree : ForecastStance.dispute);
        final data = w.res.data;
        w.tick += 6;
        applyNews(w, item('b', c.next));
        expect(f.status, c.right ? ForecastStatus.right : ForecastStatus.wrong);
        expect(f.resolvedNewsId, 'b');
        expect(forecastResolvedBy(w, 'b'), same(f));
        expect(w.res.data > data, c.data);
        expect(forecastVerdict(f), contains(c.verdict));
        expect(w.log.any((l) => l.text.startsWith('🔮 Прогноз ядра')), isTrue);
        // ядро помнит спор
        expect(w.memories.any((m) => m.refs.contains('forecast:reg_up')), isTrue);
        // новый прогноз — не на той же новости, что проверила старый
        expect(openForecast(w), isNull);
      });
    }

    test('ни одной монеты: награда только данными и доверием', () {
      for (final stance in ForecastStance.values) {
        for (final status in [ForecastStatus.right, ForecastStatus.wrong]) {
          final f = NewsForecast(topic: 'reg_up', tick: 1, newsId: 'a', headline: '')
            ..stance = stance
            ..status = status;
          expect(forecastReward(f).keys.toSet().difference({'data', 'public_trust_ai'}), isEmpty);
        }
      }
    });

    test('не ответили — карточка уходит, наград нет, счёт ведётся', () {
      final w = world();
      applyNews(w, item('a', const {'regulation': 5}));
      final data = w.res.data;
      w.tick += 6;
      applyNews(w, item('b', const {'regulation': 3}));
      expect(w.pending.where((p) => isForecastCard(p.event.id)), isEmpty);
      final f = w.forecasts.single;
      expect(f.status, ForecastStatus.right);
      expect(w.res.data, data);
      expect(forecastVerdict(f), contains('Вы не ответили'));
      final s = forecastScore(w);
      expect((s.checked, s.coreRight, s.answered), (1, 1, 0));
    });

    test('время вышло — это не согласие: ни награды, ни очка игроку', () {
      final w = world();
      applyNews(w, item('a', const {'regulation': 5}));
      resolveDecision(w, card(w).event.id, 0, timedOut: true);
      final f = w.forecasts.single;
      expect(f.stance, ForecastStance.none);
      final data = w.res.data;
      w.tick += 6;
      applyNews(w, item('b', const {'regulation': 3}));
      expect(f.status, ForecastStatus.right);
      expect(w.res.data, data);
      expect(forecastVerdict(f), contains('Вы не ответили'));
      expect(w.memories.any((m) => m.refs.contains('forecast')), isFalse);
      final s = forecastScore(w);
      expect((s.checked, s.coreRight, s.answered, s.playerRight), (1, 1, 0, 0));
    });

    test('следующий прогноз — через новость, со счётом в карточке', () {
      final w = world();
      applyNews(w, item('a', const {'regulation': 5}));
      answer(w, 1);
      w.tick += 6;
      applyNews(w, item('b', const {'market': -3}));
      expect(openForecast(w), isNull);
      w.tick += 6;
      applyNews(w, item('c', const {'market': -3, 'regulation': 4}));
      final f = openForecast(w)!;
      expect(f.newsId, 'c');
      // прошлую тему ядро не повторяет, пока есть другая
      expect(f.topic, 'market_down');
      expect(card(w).event.text, contains('Счёт: прогнозы ядра сбылись 0 из 1, вы были правы в 1 из 1.'));
    });

    test('новостей нет месяц — прогноз снимается без итога', () {
      final w = world();
      applyNews(w, item('a', const {'regulation': 5}));
      w.tick += forecastExpireDays + 1;
      releaseDueNews(w);
      final f = w.forecasts.single;
      expect(f.status, ForecastStatus.expired);
      expect(w.pending.where((p) => isForecastCard(p.event.id)), isEmpty);
      expect(forecastScore(w).checked, 0);
    });
  });

  test('прогнозы не трогают ГСЧ мира и переживают сохранение', () {
    final w = world();
    final rng = w.rngState;
    applyNews(w, item('a', const {'regulation': 5}));
    answer(w, 1);
    expect(w.rngState, rng);
    final copy = WorldState.fromJson(w.toJson());
    final f = copy.forecasts.single;
    expect((f.topic, f.stance, f.status, f.newsId, f.headline),
        ('reg_up', ForecastStance.dispute, ForecastStatus.open, 'a', 'Заголовок a'));
  });
}
