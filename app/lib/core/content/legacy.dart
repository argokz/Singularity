import '../difficulty.dart';
import '../l10n.dart';
import '../models.dart';
import 'world_content.dart' show founderLabel;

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
      Difficulty.architect => tr('Откроется после победы на «Инженере»', 'Unlocks after a win on Engineer'),
      Difficulty.singularity => tr('Откроется после победы на «Архитекторе»', 'Unlocks after a win on Architect'),
      _ => '',
    };

/// «Живой мир» — для тех, кто уже довёл ядро до Сингулярности.
bool liveModeUnlocked(Iterable<PastRun> history) => history.any((h) => h.won);

/// Основатели, которых нужно заслужить наследием (ключ-название → очки).
/// Ключи — русские названия из founderTraits, не переводятся.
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
  return (
      title: tr('основатель «${pending.first.key}»', 'founder: ${founderLabel(pending.first.key)}'),
      need: pending.first.value);
}
