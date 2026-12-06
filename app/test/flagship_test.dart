import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/products.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/flagship.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/story_plan.dart';
import 'package:voskhod/core/sim/world_tick.dart';

WorldState startup({int seed = 11, String country = 'ru'}) {
  final w = generateRun(seed: seed, difficulty: Difficulty.engineer, country: country)..era = Era.startup;
  w.pending.clear();
  w.res.money = 1000;
  return w;
}

void main() {
  test('у каждого продукта есть описание, эффект и отзывы', () {
    expect(products.map((p) => p.id).toSet(), {'translator', 'memes', 'alarm', 'horoscope'});
    for (final p in products) {
      expect(p.description, isNotEmpty);
      expect(p.effect, isNotEmpty);
      expect(p.goodReviews, isNotEmpty);
      expect(p.mixedReviews, isNotEmpty);
      expect(p.badReviews, isNotEmpty);
      expect(p.storyBias, isNotEmpty);
      // только свои имена: без героев кампании
      for (final t in [...p.goodReviews, ...p.mixedReviews, ...p.badReviews, p.description]) {
        expect(t, isNot(matches(RegExp('Ирин|Марк|Софи'))));
      }
    }
  });

  test('витрина открывается со «Стартапа», смена — за 💰 и не чаще раза в 10 дней', () {
    final w = generateRun(seed: 3, difficulty: Difficulty.engineer);
    expect(w.era, Era.garage);
    expect(launchProduct(w, 'memes').ok, isFalse);
    expect(activeProduct(w), isNull);

    w.era = Era.startup;
    w.res.money = 1000;
    final money = w.res.money;
    expect(productSwitchCost(w), 0);
    expect(launchProduct(w, 'memes').ok, isTrue);
    expect(w.res.money, money); // первый запуск бесплатный
    expect(activeProduct(w)!.id, 'memes');
    expect(w.productRating, startRating);

    // тот же продукт второй раз не запускается
    expect(launchProduct(w, 'memes').ok, isFalse);
    // пауза перед сменой
    w.tick += productCooldownDays - 1;
    expect(productCooldownLeft(w), 1);
    final early = launchProduct(w, 'alarm');
    expect(early.ok, isFalse);
    expect(early.message, contains('через 1 дн.'));
    expect(w.product, 'memes');

    w.tick += 1;
    expect(productCooldownLeft(w), 0);
    final cost = productSwitchCost(w);
    expect(cost, greaterThan(0));
    w.res.money = cost - 1;
    expect(launchProduct(w, 'alarm').ok, isFalse);
    w.res.money = cost + 5;
    expect(launchProduct(w, 'alarm').ok, isTrue);
    expect(w.res.money, closeTo(5, 1e-9));
    expect(w.product, 'alarm');
    expect(productCooldownLeft(w), productCooldownDays);
  });

  test('продукт меняет доход, а рейтинг его масштабирует', () {
    final w = startup();
    final base = dailyIncome(w);
    launchProduct(w, 'memes');
    final withMemes = dailyIncome(w);
    final inc = productIncome(w);
    expect(inc.money, greaterThan(0));
    expect(withMemes.money - base.money, closeTo(inc.money, 1e-6));
    expect(withMemes.data, closeTo(base.data, 1e-6));

    w.productRating = 5;
    final high = productIncome(w).money;
    w.productRating = 1;
    final low = productIncome(w).money;
    expect(high, greaterThan(low * 4));

    // переводчик приносит данные, будильник — ровные деньги
    w.tick += productCooldownDays;
    launchProduct(w, 'translator');
    expect(dailyIncome(w).data, greaterThan(base.data));
    w.tick += productCooldownDays;
    launchProduct(w, 'alarm');
    w.productRating = 5;
    final alarmHigh = productIncome(w).money;
    w.productRating = 1;
    final alarmLow = productIncome(w).money;
    expect(alarmLow, greaterThan(0));
    expect(alarmHigh / alarmLow, lessThan(2));
  });

  test('побочные эффекты: мемы — хайп и след, гороскоп — галлюцинации и 🛡', () {
    final memes = startup()..regions.first.control = 20;
    launchProduct(memes, 'memes');
    final hype = memes.globals.hype;
    final trace = memes.regions.first.trace;
    flagshipDay(memes, 1);
    expect(memes.globals.hype, greaterThan(hype));
    expect(memes.regions.first.trace, greaterThan(trace));

    final horo = startup();
    launchProduct(horo, 'horoscope');
    final h = horo.hallucination;
    final mask = horo.res.mask;
    flagshipDay(horo, 1);
    expect(horo.hallucination, greaterThan(h));
    expect(horo.res.mask, greaterThan(mask));
  });

  test('рейтинг дрейфует в пределах 1..5', () {
    final bad = startup();
    launchProduct(bad, 'translator');
    bad.hallucination = 100;
    for (final s in CoreStat.values) {
      bad.core.stats[s] = 0;
    }
    final good = startup();
    launchProduct(good, 'alarm');
    good.hallucination = 0;
    for (final s in CoreStat.values) {
      good.core.stats[s] = 100;
    }
    for (var i = 0; i < 300; i++) {
      bad.tick++;
      good.tick++;
      bad.hallucination = 100;
      good.hallucination = 0;
      flagshipDay(bad, 0.2);
      flagshipDay(good, 1);
      expect(bad.productRating, inInclusiveRange(minRating, maxRating));
      expect(good.productRating, inInclusiveRange(minRating, maxRating));
    }
    expect(bad.productRating, lessThan(1.3));
    expect(good.productRating, greaterThan(4.6));
    expect(ratingTarget(bad, activeProduct(bad)!, 0.2), minRating);
    expect(ratingTarget(good, activeProduct(good)!, 1), maxRating);
  });

  test('в живом мире рейтинг меняется каждый день, а пользователи пишут отзывы', () {
    final w = startup(seed: 17, country: 'kz');
    launchProduct(w, 'memes');
    w.productRating = 4.9;
    final ratings = <double>{};
    for (var i = 0; i < 120 && w.isAlive; i++) {
      advanceTick(w);
      ratings.add(w.productRating);
      expect(w.productRating, inInclusiveRange(minRating, maxRating));
    }
    expect(ratings.length, greaterThan(20));
    final reviews = w.log.where((e) => e.text.startsWith('Отзыв о «Генератор мемов»')).toList();
    expect(reviews, isNotEmpty);
    // отзывы — от жителей страны старта
    expect(reviews.every((e) => ['Алматы', 'Астана', 'Шымкент'].any(e.text.contains)), isTrue);
  });

  test('продукт тянет рассказчика к своим сюжетам', () {
    final w = startup(seed: 9);
    final news = [(id: 'n1', headline: 'Новость')];
    final before = storyWeights(w, unusedNews: news);
    launchProduct(w, 'memes');
    final after = storyWeights(w, unusedNews: news);
    expect(after['humor'], closeTo(before['humor']! * 1.7, 1e-9));
    expect(after['region'], before['region']);

    // и на деле карточек с юмором становится больше
    int humorCount(WorldState world) {
      var n = 0;
      for (var i = 0; i < 400; i++) {
        world.tick = i;
        world.storyMemory.clear();
        if (planStory(world, unusedNews: news).kind == 'humor') n++;
      }
      return n;
    }

    final plain = startup(seed: 9);
    expect(humorCount(w), greaterThan(humorCount(plain)));
  });

  test('продукт переживает сохранение, старые миры грузятся без него', () {
    final w = startup();
    launchProduct(w, 'horoscope');
    w.productRating = 4.25;
    w.productSince = 42;
    final back = WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);
    expect(back.product, 'horoscope');
    expect(back.productRating, 4.25);
    expect(back.productSince, 42);
    expect(activeProduct(back)!.title, 'Гороскоп');

    final old = w.toJson()
      ..remove('product')
      ..remove('productRating')
      ..remove('productSince');
    final legacy = WorldState.fromJson(jsonDecode(jsonEncode(old)) as Map<String, dynamic>);
    expect(legacy.product, '');
    expect(legacy.productRating, startRating);
    expect(activeProduct(legacy), isNull);
    expect(productCooldownLeft(legacy), 0);

    // неизвестный продукт и рейтинг вне границ не ломают загрузку
    final odd = w.toJson()
      ..['product'] = 'teleport'
      ..['productRating'] = 99;
    final weird = WorldState.fromJson(jsonDecode(jsonEncode(odd)) as Map<String, dynamic>);
    expect(activeProduct(weird), isNull);
    expect(weird.productRating, maxRating);
    expect(launchProduct(weird, 'alarm').ok, isTrue);
  });

  test('сводка эффекта: числа — по сложности, 📊 — с троттлингом', () {
    final w = startup();
    expect(productEffectNow(w), '');
    launchProduct(w, 'translator');
    expect(productEffectNow(w), contains('📊 +'));
    final hidden = productEffectNow(w, numbers: false);
    expect(hidden, isNot(matches(RegExp(r'\d'))));
    expect(hidden, contains('📊'));
  });

  test('продукт работает и в поздних эпохах', () {
    final w = startup();
    launchProduct(w, 'translator');
    w.era = Era.singularity;
    expect(activeProduct(w), isNotNull);
    expect(productIncome(w).data, greaterThan(0));
  });
}
