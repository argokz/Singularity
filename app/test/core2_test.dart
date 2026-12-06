import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/modules.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/compute.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

WorldState fresh([Difficulty d = Difficulty.engineer]) => generateRun(seed: 7, difficulty: d);

void main() {
  group('Мощность', () {
    test('узлы дают FLOPS: смартфон 1, сервер 15, дата-центр 120', () {
      final w = fresh();
      for (final r in w.regions) {
        r.control = 0;
      }
      final base = capacity(w);
      final r = w.regions.first;
      r.datacenters = 2;
      expect(capacity(w), closeTo(base + 240, 1e-9));
      r.control = 50;
      expect(regionFlops(r),
          phonesOf(r) * phoneFlops + serversOf(r) * serverFlops + 2 * datacenterFlops);
    });

    test('перегрузка включает троттлинг', () {
      final w = fresh();
      for (final r in w.regions) {
        r.control = 0;
      }
      expect(isThrottling(w), isFalse);
      // вручную «обучаем» тяжёлый модуль и включаем
      w.research.add('quantum');
      w.activeModules.add('quantum');
      expect(load(w), greaterThan(capacity(w)));
      expect(throttle(w), lessThan(1));
      expect(throttle(w), greaterThanOrEqualTo(0.2));
    });

    test('троттлинг режет поток данных', () {
      final w = fresh();
      final normal = dailyIncome(w).data;
      w.research.add('quantum');
      w.activeModules.add('quantum');
      expect(dailyIncome(w).data, lessThan(normal));
    });

    test('аренда добавляет мощность на 7 дней', () {
      final w = fresh();
      w.res.money = 1000;
      final before = capacity(w);
      expect(rentCapacity(w, 10).ok, isTrue);
      expect(capacity(w), closeTo(before + 10, 1e-9));
      for (var i = 0; i < rentDays; i++) {
        advanceTick(w);
      }
      expect(rentFlops(w), 10, reason: 'седьмой день аренды ещё оплачен');
      advanceTick(w);
      expect(rentFlops(w), 0);
    });
  });

  group('Модули', () {
    test('обучение тратит данные, готовый модуль надо включить', () {
      final w = fresh();
      w.res.data = 500;
      final m = moduleById('crawler')!;
      expect(startLearning(w, 'crawler').ok, isTrue);
      expect(w.res.data, 500 - m.dataCost);
      expect(startLearning(w, 'trader').ok, isFalse); // одно обучение за раз
      for (var i = 0; i < m.days; i++) {
        advanceTick(w);
      }
      expect(w.research.contains('crawler'), isTrue);
      expect(w.activeModules.contains('crawler'), isFalse);
      expect(toggleModule(w, 'crawler').ok, isTrue);
      expect(w.activeModules.contains('crawler'), isTrue);
      expect(toggleModule(w, 'crawler').message, 'off');
    });

    test('агрессивный модуль сжигает маскировку', () {
      final w = fresh();
      w.research.add('deepfake');
      final mask = w.res.mask;
      toggleModule(w, 'deepfake');
      expect(w.res.mask, lessThan(mask));
    });

    test('модули следующей эпохи закрыты', () {
      final w = fresh();
      w.res.data = 10000;
      expect(learnBlocker(w, moduleById('oracle')!), contains('эпоху'));
    });

    test('дообучение снижает галлюцинации', () {
      final w = fresh();
      w.res.data = 500;
      w.hallucination = 40;
      expect(fineTune(w).ok, isTrue);
      expect(w.hallucination, 30);
    });
  });

  group('След и Рубильник', () {
    test('след 50 закрывает границы, 100 — зачистка', () {
      final w = fresh();
      final r = w.regions.first;
      r.control = 40;
      r.datacenters = 1;
      r.trace = 55;
      expect(r.closed, isTrue);
      r.trace = 100;
      advanceTick(w);
      expect(r.datacenters, 0);
      expect(r.control, lessThan(40));
      expect(r.trace, lessThan(100));
      expect(w.log.any((l) => l.text.startsWith('ЗАЧИСТКА')), isTrue);
    });

    test('высокая тревога запускает Рубильник, на 100 — отключение', () {
      final w = fresh();
      for (final r in w.regions) {
        r.trace = 95;
      }
      expect(w.alarm, greaterThanOrEqualTo(90));
      advanceTick(w);
      expect(w.rubilnik, greaterThan(0));
      w.rubilnik = 100;
      checkLossConditions(w);
      expect(w.lossReason, LossReason.shutdown);
    });

    test('спокойный мир откатывает Рубильник', () {
      final w = fresh();
      w.rubilnik = 10;
      for (final r in w.regions) {
        r.trace = 0;
      }
      advanceTick(w);
      expect(w.rubilnik, lessThan(10));
    });
  });

  group('Перевод эффектов рассказчика', () {
    test('compute → аренда, influence → 🛡, suspicion → след', () {
      final w = fresh();
      final mask = w.res.mask;
      final hot = w.mostExposed;
      final trace = hot.trace;
      applyEffects(w, {'compute': 40, 'influence': 10, 'suspicion': 6});
      expect(w.rent, isNotEmpty);
      expect(w.res.mask, closeTo(mask + 3.5, 1e-9));
      expect(hot.trace, closeTo(trace + 6, 1e-9));
    });
  });

  group('Сохранения', () {
    test('новый мир переживает сохранение', () {
      final w = fresh();
      w.rent.add(const Rent(5, 99));
      w.regions.first.trace = 33;
      final copy = WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);
      expect(jsonEncode(copy.toJson()), jsonEncode(w.toJson()));
    });

    test('мир старой версии не загружается', () {
      final json = fresh().toJson()..['v'] = 1;
      expect(() => WorldState.fromJson(json), throwsFormatException);
    });
  });
}
