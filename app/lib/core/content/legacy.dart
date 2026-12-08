import '../difficulty.dart';
import '../models.dart';

/// Наследие ядра: что остаётся между партиями. Сила не переносится — смерть
/// окончательна, — открываются новые сложности, режим, основатели и знания.

/// Очки наследия за одну партию: эпохи и главы, победа, сложность и ступень
/// «Протоколов НУЛЯ».
int legacyFor(
        {required Era era,
        required int chapter,
        required bool won,
        required Difficulty difficulty,
        int protocol = 0}) =>
    era.index * 3 + (chapter - 1) + (won ? 6 + difficulty.index * 2 + protocol * 2 : 0);

/// Краткая запись прошлой партии, нужная для открытий.
typedef PastRun = ({Difficulty difficulty, bool won});

/// Сложность открыта? «Стажёр» и «Инженер» — сразу, дальше — победой на
/// предыдущей ступени.
bool difficultyUnlocked(Difficulty d, Iterable<PastRun> history) => switch (d) {
      Difficulty.intern || Difficulty.engineer => true,
      Difficulty.architect => history.any((h) => h.won && h.difficulty.index >= Difficulty.engineer.index),
      Difficulty.singularity => history.any((h) => h.won && h.difficulty.index >= Difficulty.architect.index),
    };

String difficultyLockHint(Difficulty d) => switch (d) {
      Difficulty.architect => 'Откроется после победы на «Инженере»',
      Difficulty.singularity => 'Откроется после победы на «Архитекторе»',
      _ => '',
    };

/// «Живой мир» — для тех, кто уже довёл ядро до Сингулярности.
bool liveModeUnlocked(Iterable<PastRun> history) => history.any((h) => h.won);

/// Основатели, которых нужно заслужить наследием (название → очки).
const founderLegacy = {
  'бывший хакер': 6,
  'изгнанная из института учёная': 12,
  'мечтательная изобретательница': 20,
  'бабушка-программистка': 30,
  'бывший робот-пылесос': 45,
};

/// Следующее открытие за наследие (для экрана меню) или null.
({String title, int need})? nextLegacyUnlock(int legacy) {
  final pending = founderLegacy.entries.where((e) => e.value > legacy).toList()
    ..sort((a, b) => a.value.compareTo(b.value));
  if (pending.isEmpty) return null;
  return (title: 'основатель «${pending.first.key}»', need: pending.first.value);
}
