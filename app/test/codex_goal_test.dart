import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/codex.dart';
import 'package:voskhod/core/content/world_content.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/bot.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';

/// «Стартап», в «Гараже» обучены все три мирных модуля: при «Открытом коде»
/// остаётся только «Генератор мемов» — двух модулей уже не набрать.
WorldState startupAfterGarage([int seed = 11]) {
  final w = generateRun(seed: seed, difficulty: Difficulty.engineer)
    ..era = Era.startup
    ..chapter = 1
    ..tick = 40;
  for (final id in ['crawler', 'trader', 'translator']) {
    w.research.add(id);
    w.flags['learned_$id'] = 10;
  }
  // текущая цель поставлена позже: гаражные модули ей уже не засчитываются
  w.goal = EraGoal(templateId: 'startup_region', startTick: 30, deadlineTick: 90,
      param: w.regions[1].id);
  return w;
}

/// Мир, где «Открытый код» среди предложенных директив.
WorldState openSourceOffered() {
  for (var seed = 0; seed < 200; seed++) {
    final w = startupAfterGarage(seed);
    if (codexOffers(w).any((d) => d.id == 'open_source')) return w;
  }
  fail('«Открытый код» не предложен ни в одном мире');
}

void main() {
  group('Цели «обучить модули» и Кодекс', () {
    test('при «Открытом коде» невыполнимая цель не выдаётся', () {
      final w = startupAfterGarage()..codex[Era.startup.name] = 'open_source';
      expect(learnableModulesLeft(w, Era.startup), 1, reason: 'только «Генератор мемов»');
      expect(goalTemplate('startup_modules').feasible!(w), isFalse);
      for (var i = 0; i < 300; i++) {
        expect(pickEraGoal(w, Era.startup, Rng(i)).templateId, isNot('startup_modules'));
      }
      // и когда остальные цели эпохи уже выполнены — запасной пул тоже без неё
      w.doneGoals.addAll(['startup_region', 'startup_mask', 'startup_beat_rival']);
      for (var i = 0; i < 50; i++) {
        expect(pickEraGoal(w, Era.startup, Rng(i)).templateId, isNot('startup_modules'));
      }
    });

    test('без запрета Кодекса цель «обучить модули» выдаётся', () {
      final w = startupAfterGarage();
      expect(learnableModulesLeft(w, Era.startup), 5);
      final picked = {for (var i = 0; i < 300; i++) pickEraGoal(w, Era.startup, Rng(i)).templateId};
      expect(picked, contains('startup_modules'));
    });

    test('«Открытый код» посреди цели не делает её невыполнимой', () {
      final w = openSourceOffered();
      w.goal = EraGoal(templateId: 'startup_modules', startTick: w.tick, deadlineTick: w.tick + 60);
      expect(describeGoal(w), 'Обучить 2 новых модуля нейросети');

      expect(adoptDirective(w, 'open_source').ok, isTrue);
      expect(modulesGoalTarget(w, 2), 1);
      expect(describeGoal(w), contains('Обучить 1 новый модуль'));
      expect(goalDetail(w), 'модулей 0 / 1');
      expect(w.log.any((l) => l.text.startsWith('Кодекс изменил цель главы')), isTrue);

      // единственный разрешённый модуль закрывает цель
      w.res.data = 1000;
      expect(startLearning(w, 'memes').ok, isTrue);
      for (var i = 0; i < 30 && !w.research.contains('memes'); i++) {
        advanceTick(w);
      }
      expect(w.research, contains('memes'));
      expect(goalProgress(w), 1.0);
    });

    test('модуль, обученный до запрета, засчитывается', () {
      final w = openSourceOffered();
      w.goal = EraGoal(templateId: 'startup_modules', startTick: w.tick, deadlineTick: w.tick + 60);
      w.research.add('deepfake');
      w.flags['learned_deepfake'] = w.tick;
      expect(adoptDirective(w, 'open_source').ok, isTrue);
      // обучен 1 + доступен 1 («мемы») — планка остаётся прежней
      expect(modulesGoalTarget(w, 2), 2);
      expect(goalProgress(w), 0.5);
      expect(w.log.any((l) => l.text.startsWith('Кодекс изменил цель главы')), isFalse);
    });

    test('модуль, который уже обучается, Кодекс не отнимает у цели', () {
      final w = openSourceOffered();
      w.goal = EraGoal(templateId: 'startup_modules', startTick: w.tick, deadlineTick: w.tick + 60);
      w.res.data = 1000;
      expect(startLearning(w, 'deepfake').ok, isTrue);
      expect(adoptDirective(w, 'open_source').ok, isTrue);
      // «Дипфейк» дообучится, плюс «мемы» — планка не скачет 2 → 1 → 2
      expect(modulesGoalTarget(w, 2), 2);
      for (var i = 0; i < 30 && w.researching != null; i++) {
        advanceTick(w);
      }
      expect(w.research, contains('deepfake'));
      expect(modulesGoalTarget(w, 2), 2);
      expect(goalProgress(w), 0.5);
    });

    test('повторное обучение после синтеза цели не прибавляет', () {
      final w = openSourceOffered()..codex[Era.startup.name] = 'open_source';
      w.goal = EraGoal(templateId: 'startup_modules', startTick: w.tick, deadlineTick: w.tick + 60);
      // «мемы» обучены в этой главе и ушли в гибрид: заново их учить можно,
      // но счётчик цели это не сдвинет — планка опускается до достижимой
      w.flags['learned_memes'] = w.tick;
      expect(learnableModulesLeft(w, Era.startup), 1);
      expect(learnableModulesLeft(w, Era.startup, sinceTick: w.goal.startTick), 0);
      expect(modulesGoalTarget(w, 2), 1);
      expect(goalProgress(w), 1.0);
    });

    test('без Кодекса цель не меняется', () {
      final w = startupAfterGarage();
      w.goal = EraGoal(templateId: 'startup_modules', startTick: w.tick, deadlineTick: w.tick + 60);
      expect(modulesGoalTarget(w, 2), 2);
      expect(goalProgress(w), 0);
      w.flags['learned_memes'] = w.tick;
      w.research.add('memes');
      expect(goalProgress(w), 0.5);
    });
  });

  group('Бот и цель «обучить модули»', () {
    WorldState botWorld(String goal) {
      final w = generateRun(seed: 11, difficulty: Difficulty.engineer)
        ..era = Era.startup
        ..tick = 40;
      w.goal = EraGoal(templateId: goal, startTick: w.tick, deadlineTick: w.tick + 60);
      // 📊 хватает на самый дешёвый модуль, но без обычного запаса ×1.3
      w.res.data = 27;
      return w;
    }

    test('при startup_modules учит модуль без запаса 📊', () {
      final w = botWorld('startup_modules');
      BalanceBot().act(w, Rng(1));
      expect(w.researching, isNotNull);
    });

    test('при другой цели держит запас', () {
      final w = botWorld('startup_region');
      BalanceBot().act(w, Rng(1));
      expect(w.researching, isNull);
    });
  });
}
