import '../models.dart';
import 'ai_mind.dart';

// ---------------------------------------------------------------------------
// «Стрелка привычки» на итоге решения: как поступок сдвинул характер ядра.
//
// Привычки — доли одного характера (общий запас [habitBudget]), и после
// каждого решения все черты выцветают ([habitDecay]). Поэтому показываем не
// любые колебания, а только заметный сдвиг, который игрок увидит и на
// вкладке «Ядро»:
//   • ↑ — черта выросла на шкале хотя бы на [habitShiftShown] пунктов.
//     Если черта уже высокая, повторный такой же поступок лишь держит её
//     (выцветание съедает прибавку) — стрелки нет: характер не сдвинулся;
//   • ↓ — черта упала заметнее обычного выцветания: её потеснил сам поступок
//     (общий запас переполнен, например нарушением Кодекса). Обычное
//     выцветание после любого решения стрелкой не показываем: иначе почти
//     каждый выбор «ронял» бы две черты и стрелки стали бы шумом.
// ---------------------------------------------------------------------------

/// Порог заметного сдвига черты, в пунктах шкалы 0..100. Почти любой
/// поступок чему-то учит (до ~9 пунктов), а прибавки в 1–2 пункта — это
/// мелкие побочные сигналы, которые не меняют характер.
const habitShiftShown = 3.0;

/// Больше двух стрелок на итоге не показываем.
const habitShiftMaxShown = 2;

/// Заметный сдвиг одной черты из-за решения.
class HabitShift {
  final Habit habit;

  /// Насколько поступок сдвинул черту (в пунктах; > 0 — выросла).
  final double delta;
  const HabitShift(this.habit, this.delta);

  bool get up => delta > 0;

  @override
  bool operator ==(Object other) =>
      other is HabitShift && other.habit == habit && other.delta == delta;

  @override
  int get hashCode => Object.hash(habit, delta);

  @override
  String toString() => 'HabitShift(${habit.name}, ${delta.toStringAsFixed(2)})';
}

/// Заметные сдвиги характера между [before] и [after] одного решения:
/// не больше [habitShiftMaxShown], самые сильные первыми.
/// [decayed] — прошло ли выцветание ([habitDecay]) в этом решении: оно идёт
/// с каждым уроком из карточки (см. `updateHabits`), а карточка срока
/// привычки не трогает вовсе.
List<HabitShift> habitShifts(
  Map<Habit, double> before,
  Map<Habit, double> after, {
  bool decayed = true,
}) {
  final out = <HabitShift>[];
  for (final h in Habit.values) {
    final was = before[h] ?? 0;
    final now = after[h] ?? 0;
    // ↑ — черта выросла на шкале
    final grew = now - was;
    if (grew >= habitShiftShown) {
      out.add(HabitShift(h, grew));
      continue;
    }
    // ↓ — упала сильнее, чем при одном выцветании
    final pushed = now - was * (decayed ? habitDecay : 1);
    if (pushed <= -habitShiftShown) out.add(HabitShift(h, pushed));
  }
  out.sort((a, b) {
    final c = b.delta.abs().compareTo(a.delta.abs());
    return c != 0 ? c : a.habit.index.compareTo(b.habit.index);
  });
  return out.take(habitShiftMaxShown).toList();
}
