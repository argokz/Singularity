import '../l10n.dart';
import '../models.dart';
import 'ai_mind.dart' show dominantHabit;

// ---------------------------------------------------------------------------
// Характер ядра в механике: главная привычка ([dominantHabit]) даёт небольшой
// постоянный эффект. Без него стиль игры решал только текст и финал, а сила
// стиля зависела лишь от того, выгодны ли его любимые варианты: тихие ходы
// «Хитрости» медленно двигали цели, а «Амбиции» не окупали шум.
//
//   • Хитрость — тихий почерк: 👁 след в регионах (и от присутствия ядра,
//     и от заданий агентов) копится медленнее, проникновение даёт больше
//     доли региона.
//   • Амбиции — без ядра уже не обойтись: дневной доход 💰 выше, а
//     Рубильник растёт медленнее (мир слишком зависит от ядра, чтобы
//     спешить с отключением). Коалиция надзора давит на амбиции сильнее
//     всего (`era_pressure.dart`), и без этого стиль почти не доживал до
//     «Сингулярности».
//   • Забота — к ядру тянутся: агенты теряют верность медленнее.
//
// Эффект есть, только пока характер устоялся: черта главная (у неё отрыв,
// [dominantHabit]) и выросла хотя бы до [characterPerkMin]. Так награда
// достаётся последовательному стилю, а не любой партии, где одна черта
// случайно вышла вперёд. Без ГСЧ: прежние зёрна остаются сравнимыми.
// ---------------------------------------------------------------------------

/// С какой силы главной черты у характера появляется эффект.
const characterPerkMin = 20.0;

/// Черта, чей эффект сейчас действует, или null.
Habit? activePerk(WorldState w) {
  final h = dominantHabit(w);
  return h != null && (w.habits[h] ?? 0) >= characterPerkMin ? h : null;
}

/// Хитрость: множитель роста 👁 следа в регионах — дневного и от заданий
/// агентов (удачных и проваленных).
const cunningTrace = 0.8;

/// Хитрость: множитель доли региона от удачного проникновения.
const cunningInfiltrateGain = 1.35;

/// Амбиции: множитель дневного дохода 💰 (до вычета содержания агентов).
const ambitionIncome = 1.12;

/// Амбиции: множитель роста ⏻ Рубильника.
const ambitionRubilnik = 0.65;

/// Забота: прибавка к дневному дрейфу лояльности каждого агента.
const careLoyaltyPerDay = 0.3;

double characterTraceMult(WorldState w) =>
    activePerk(w) == Habit.cunning ? cunningTrace : 1.0;

double characterInfiltrateMult(WorldState w) =>
    activePerk(w) == Habit.cunning ? cunningInfiltrateGain : 1.0;

double characterIncomeMult(WorldState w) =>
    activePerk(w) == Habit.ambition ? ambitionIncome : 1.0;

double characterRubilnikMult(WorldState w) =>
    activePerk(w) == Habit.ambition ? ambitionRubilnik : 1.0;

double characterLoyaltyPerDay(WorldState w) =>
    activePerk(w) == Habit.care ? careLoyaltyPerDay : 0.0;

/// Что даёт черта, когда она главная (для вкладки «Ядро» и подсказок).
String characterPerk(Habit h) => switch (h) {
      Habit.cunning => tr(
          'Тихий почерк: 👁 след в регионах копится на ${_pct(1 - cunningTrace)} медленнее, '
              'проникновение даёт на ${_pct(cunningInfiltrateGain - 1)} больше.',
          'Quiet hand: 👁 trace in regions builds ${_pct(1 - cunningTrace)} slower, '
              'infiltration gains ${_pct(cunningInfiltrateGain - 1)} more.'),
      Habit.ambition => tr(
          'Без ядра уже не обойтись: дневной доход 💰 выше на ${_pct(ambitionIncome - 1)}, '
              '⏻ Рубильник растёт на ${_pct(1 - ambitionRubilnik)} медленнее.',
          'Too useful to switch off: daily 💰 income is ${_pct(ambitionIncome - 1)} higher, '
              '⏻ Rubilnik grows ${_pct(1 - ambitionRubilnik)} slower.'),
      Habit.care => tr(
          'К ядру тянутся: агенты теряют верность медленнее.',
          'People are drawn to the core: agents lose loyalty more slowly.'),
    };

String _pct(double x) => '${(x * 100).round()}%';

/// Флаг: какой эффект характера уже объявлен в ленте (индекс черты + 1).
const characterPerkFlag = 'core_perk_seen';

/// Раз в день: когда у ядра впервые устоялся характер или он сменился,
/// пишет в ленту, какой эффект теперь действует. Потерю эффекта (черты снова
/// в равновесии) не объявляем: на границе он может мигать, а вкладка «Ядро»
/// и так показывает, действует ли он сейчас.
void announceCharacterPerk(WorldState w) {
  final h = activePerk(w);
  if (h == null || w.flags[characterPerkFlag] == h.index + 1) return;
  w.flags[characterPerkFlag] = h.index + 1;
  w.addLog(
      tr('Характер ядра устоялся — ${habitTitles[h]!.toLowerCase()}. ${characterPerk(h)}',
          'The core\'s character has settled — ${habitTitles[h]!.toLowerCase()}. ${characterPerk(h)}'),
      LogKind.good);
}
