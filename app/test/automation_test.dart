import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/activities/activities.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/automation.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/run_screen.dart';

import 'app_smoke_test.dart' show waitFor;

WorldState corpWorld({double data = 3000}) {
  final w = generateRun(seed: 17, difficulty: Difficulty.engineer)
    ..era = Era.corporation
    ..tick = 70;
  w.pending.clear();
  w.res.data = data;
  return w;
}

void main() {
  group('автоматика рутины', () {
    test('до «Корпорации» её нет', () {
      final w = generateRun(seed: 17, difficulty: Difficulty.engineer)
        ..era = Era.startup
        ..autoTrain = true
        ..autoSort = true;
      w.res.data = 3000;
      final core = {for (final s in CoreStat.values) s: w.core[s]};
      runAutomation(w);
      expect({for (final s in CoreStat.values) s: w.core[s]}, core);
      expect(w.flags.containsKey('automation_open'), isFalse);
    });

    test('в «Корпорации» ядро один раз сообщает об автоматике; по умолчанию она выключена', () {
      final w = corpWorld();
      final data = w.res.data;
      runAutomation(w);
      runAutomation(w);
      expect(w.log.where((l) => l.text.startsWith('🤖 Ядро научилось рутине')), hasLength(1));
      expect(w.res.data, data, reason: 'выключенная автоматика ничего не тратит');
    });

    test('автотренировка: слабейшая характеристика раз в два дня', () {
      final w = corpWorld()..autoTrain = true;
      final weak = weakestStat(w);
      final before = w.core[weak];
      runAutomation(w);
      expect(w.core[weak], greaterThan(before));
      expect(w.log.any((l) => l.text.startsWith('🤖 Автотренировка:')), isTrue);
      final after = w.core[weak];
      runAutomation(w);
      expect(w.core[weak], after, reason: 'в тот же день второй раз не тренирует');
      double total() => CoreStat.values.fold(0.0, (a, s) => a + w.core[s]);
      final sum = total();
      w.tick += autoTrainEvery;
      runAutomation(w);
      expect(total(), greaterThan(sum), reason: 'через два дня — следующая тренировка');
    });

    test('вполсилы: ручная хорошая тренировка даёт больше', () {
      final a = corpWorld();
      final b = corpWorld();
      final stat = weakestStat(a);
      final base = a.core[stat];
      trainCore(a, stat, autoTrainQuality);
      trainCore(b, stat, 1.0);
      expect(a.core[stat] - base, lessThan(b.core[stat] - base));
    });

    test('последние 📊 не трогает', () {
      final probe = corpWorld();
      final w = corpWorld(data: autoReserve(probe) + 1)
        ..autoTrain = true
        ..autoSort = true;
      final data = w.res.data;
      runAutomation(w);
      expect(w.res.data, data);
    });

    test('автосортировка: когда мини-игра готова — средний результат и перезарядка', () {
      final w = corpWorld()..autoSort = true;
      final data = w.res.data;
      runAutomation(w);
      expect(cooldownLeft(w, Activity.dataSort), greaterThan(0));
      expect(w.res.data, greaterThan(data), reason: 'средний улов окупает стоимость');
      expect(w.log.any((l) => l.text.startsWith('🤖 Автосортировка:')), isTrue);
      final after = w.res.data;
      runAutomation(w);
      expect(w.res.data, after, reason: 'на перезарядке не играет');
    });

    test('не трогает ГСЧ мира и переживает сохранение', () {
      final w = corpWorld()
        ..autoTrain = true
        ..autoSort = true;
      final rng = w.rngState;
      runAutomation(w);
      expect(w.rngState, rng);
      final copy = WorldState.fromJson(w.toJson());
      expect((copy.autoTrain, copy.autoSort, copy.lastAutoTrain), (true, true, w.tick));
    });
  });

  testWidgets('панель «Автоматика» на вкладке «Ядро» включает автотренировку', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = corpWorld();
    w.codex.addAll({'startup': 'ghost', 'corporation': 'evolution'});
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(RunScreen), tries: 120);
    final toggle = find.byKey(const Key('auto-train'));
    await t.scrollUntilVisible(toggle, 100, scrollable: find.byType(Scrollable).first);
    await t.tap(toggle);
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final game = GameScope.read(t.element(toggle));
    expect(game.world!.autoTrain, isTrue);
    expect(game.world!.autoSort, isFalse);
    await t.pumpWidget(const SizedBox());
  });
}
