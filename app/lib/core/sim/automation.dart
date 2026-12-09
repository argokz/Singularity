// Автоматика старых систем (IDEAS 3.3, как в Paperclips): с «Корпорации»
// рутина «Гаража» уходит в фон. Ядро само тренирует самую слабую
// характеристику и само сортирует данные — но вполсилы: ручная игра
// по-прежнему выгоднее, автоматика экономит внимание для глагола эпохи.
// По умолчанию выключено: игрок включает её на вкладке «Ядро».
// ГСЧ мира не трогается.
import '../activities/activities.dart';
import '../l10n.dart';
import '../models.dart';
import 'actions.dart' show trainCore, trainCost;

/// С какой эпохи открыта автоматика.
const automationEra = Era.corporation;

/// Автотренировка — раз в столько дней.
const autoTrainEvery = 2;

/// Качество автотренировки (ручная мини-игра даёт 0..1.2).
const autoTrainQuality = 0.5;

/// Запас 📊: автоматика не тратит данные, если их меньше стольких тренировок.
const autoReserveTrainings = 3;

/// Результат автосортировки: средняя смена без отличного улова.
const autoSortCorrect = 10;
const autoSortWrong = 1;

bool automationOpen(WorldState w) => w.era.index >= automationEra.index;

/// Сколько 📊 автоматика оставляет нетронутыми.
double autoReserve(WorldState w) => trainCost(w) * autoReserveTrainings;

/// Слабейшая характеристика ядра (её подтягивает автотренировка).
CoreStat weakestStat(WorldState w) =>
    ([...CoreStat.values]..sort((a, b) => w.core[a].compareTo(w.core[b]))).first;

/// Эпоха открыла автоматику — сказать игроку один раз.
void announceAutomation(WorldState w) {
  if (!automationOpen(w) || w.flags.containsKey(_announced)) return;
  w.flags[_announced] = w.tick;
  w.addLog(tr('🤖 Ядро научилось рутине: автотренировку и автосортировку можно включить на вкладке «Ядро».',
          '🤖 The core has learned routine: auto-training and auto-sort can be turned on in the Core tab.'),
      LogKind.good);
}

const _announced = 'automation_open';

/// Раз в день (из `advanceTick`): выполнить включённую рутину.
void runAutomation(WorldState w) {
  if (!w.isAlive || !automationOpen(w)) return;
  announceAutomation(w);
  if (w.autoTrain && w.tick - w.lastAutoTrain >= autoTrainEvery) {
    final cost = trainCost(w);
    if (w.res.data - cost >= autoReserve(w)) {
      final stat = weakestStat(w);
      if (trainCore(w, stat, autoTrainQuality, label: tr('🤖 Автотренировка', '🤖 Auto-training')).ok) {
        w.lastAutoTrain = w.tick;
      }
    }
  }
  if (w.autoSort && activityBlocker(w, Activity.dataSort) == null) {
    if (w.res.data - activityCost(w, Activity.dataSort) >= autoReserve(w)) {
      beginActivity(w, Activity.dataSort);
      finishDataSort(w, correct: autoSortCorrect, wrong: autoSortWrong, label: tr('🤖 Автосортировка', '🤖 Auto-sort'));
    }
  }
}
