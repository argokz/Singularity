import '../l10n.dart';
import '../models.dart';
import 'ai_mind.dart' show dominantHabit;

/// Давление мира с эпохи «Корпорация»: государства объединились в коалицию
/// надзора за ИИ. Без ГСЧ — старые зёрна и бот остаются сравнимы.
///
/// * В регионах, где у ядра заметная доля, проверки чаще — след копится
///   быстрее.
/// * Рубильник растёт быстрее, а когда 🛡 маскировка проседает, коалиция
///   запускает его раньше.
/// * Хитрое ядро (главная привычка — Хитрость) коалиция видит хуже: оно
///   сливается с фоном, и давление вдвое слабее. Так путь «Тени» остаётся
///   рискованным, но живым.
bool coalitionActive(WorldState w) => w.era == Era.corporation;

/// Сила надзора за этим ядром 0..1: 0 — коалиции ещё нет.
double coalitionFocus(WorldState w) {
  if (!coalitionActive(w)) return 0;
  final h = dominantHabit(w);
  return h == Habit.cunning || h == Habit.care ? coalitionCunningFocus : 1;
}

/// Насколько хитрое ядро заметно коалиции.
const coalitionCunningFocus = 0.5;

/// С какой доли региона коалиция следит за ним пристальнее.
const coalitionWatchFrom = 25.0;

/// Во сколько раз быстрее копится след в таких регионах.
const coalitionTraceGain = 1.5;

/// Во сколько раз быстрее растёт Рубильник, когда тревога уже высока.
const coalitionRubilnikSpeed = 2.5;

/// Ниже этой 🛡 маскировки Рубильник стартует раньше...
const coalitionMaskLine = 45.0;

/// ...на столько пунктов тревоги.
const coalitionRubilnikShift = 15.0;

double coalitionTraceMult(WorldState w, Region r) =>
    r.control >= coalitionWatchFrom ? 1 + (coalitionTraceGain - 1) * coalitionFocus(w) : 1.0;

double coalitionRubilnikMult(WorldState w) => 1 + (coalitionRubilnikSpeed - 1) * coalitionFocus(w);

double coalitionRubilnikEarlier(WorldState w) =>
    w.res.mask < coalitionMaskLine ? coalitionRubilnikShift * coalitionFocus(w) : 0.0;

/// Запись в ленту, когда коалиция появляется.
String get coalitionLog => tr(
    'Государства объединились в коалицию надзора за ИИ: в регионах, где у вас '
    'от ${coalitionWatchFrom ~/ 1}%, след копится быстрее, Рубильник растёт быстрее, а при 🛡 ниже '
    '${coalitionMaskLine ~/ 1}% включается раньше. Хитрое ядро '
    'коалиция видит хуже.',
    'States have formed an AI oversight coalition: in regions where you hold '
    '${coalitionWatchFrom ~/ 1}% or more, trace builds faster, Rubilnik grows faster, and with 🛡 below '
    '${coalitionMaskLine ~/ 1}% it kicks in sooner. A cunning core is harder for the coalition to see.');
