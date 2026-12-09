import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/models.dart';
import '../core/sim/habit_shift.dart';
import 'manga.dart';

/// Цвета черт характера ядра — одни и те же на вкладке «Ядро» и на итоге
/// решения.
const habitColors = {
  Habit.cunning: Color(0xFF9B6BFF),
  Habit.care: Color(0xFFFF9F43),
  Habit.ambition: Manga.pulse,
};

/// Подпись стрелки: «Хитрость ↑», «Забота ↓».
String habitShiftLabel(HabitShift s) =>
    '${habitTitles[s.habit]!} ${s.up ? '↑' : '↓'}';

/// Фраза для экранного диктора: «Характер ядра: хитрость выросла,
/// амбиции ослабли.» («Амбиции» — множественное число.)
String habitShiftSpeech(List<HabitShift> shifts) {
  String part(HabitShift s) {
    final plural = s.habit == Habit.ambition;
    final verb = s.up
        ? (plural ? tr('выросли', 'rose') : tr('выросла', 'rose'))
        : (plural ? tr('ослабли', 'weakened') : tr('ослабла', 'weakened'));
    return '${habitTitles[s.habit]!.toLowerCase()} $verb';
  }

  final parts = shifts.map(part).join(', ');
  return tr('Характер ядра: $parts.', 'Core character: $parts.');
}

/// Импульс привычки на итоге решения: «ХАРАКТЕР ЯДРА · Хитрость ↑».
/// Цвет черты — как на вкладке «Ядро», но смысл несут слово и стрелка.
class HabitShiftRow extends StatelessWidget {
  final List<HabitShift> shifts;
  const HabitShiftRow(this.shifts, {super.key});

  @override
  Widget build(BuildContext context) {
    if (shifts.isEmpty) return const SizedBox.shrink();
    return Semantics(
      key: const Key('habit-shift'),
      container: true,
      label: habitShiftSpeech(shifts),
      child: ExcludeSemantics(
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(tr('ХАРАКТЕР ЯДРА', 'CORE CHARACTER'), style: Manga.title(13, color: Manga.paper)),
            for (final s in shifts) _HabitShiftChip(s),
          ],
        ),
      ),
    );
  }
}

class _HabitShiftChip extends StatelessWidget {
  final HabitShift shift;
  const _HabitShiftChip(this.shift);

  @override
  Widget build(BuildContext context) {
    final color = habitColors[shift.habit]!;
    return Container(
      key: Key('habit-shift-${shift.habit.name}'),
      padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
      decoration: BoxDecoration(
        color: Manga.ink,
        border: Border.all(color: color, width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // цветная метка черты — та же, что полоса на вкладке «Ядро»
          Container(width: 10, height: 10, color: color),
          const SizedBox(width: 6),
          // крупный шрифт на узком телефоне: подпись переносится, а не
          // вылезает за рамку
          Flexible(
            child: Text(
              habitShiftLabel(shift),
              style: Manga.title(16, color: Manga.paper),
            ),
          ),
        ],
      ),
    );
  }
}
