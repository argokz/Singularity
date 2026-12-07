import '../content/choice_tags.dart';
import '../content/codex.dart';
import '../models.dart';
import 'actions.dart';
import 'ai_mind.dart';
import 'core_memory.dart';

// ---------------------------------------------------------------------------
// Кодекс в карточках: директивы закрывают варианты с запрещёнными метками,
// а нарушить Кодекс можно только явно и за цену. Вызовов ГСЧ симуляции нет.
// ---------------------------------------------------------------------------

/// 🛡 за нарушение Кодекса.
const codexBreakMask = 8.0;

/// Насколько нарушение укрепляет хитрость ядра.
const codexBreakCunning = 6.0;

/// Закрытые Кодексом варианты карточки: индекс → директивы, которые его
/// запрещают. Хотя бы один вариант всегда свободен: если Кодекс закрыл бы
/// все, свободным остаётся вариант по умолчанию. Своя идея ядра (🧠 > 25)
/// Кодексу не подчиняется.
Map<int, List<Directive>> codexLocks(WorldState w, StoryEvent e) {
  if (e.choices.length < 2) return const {};
  final binding = codexBinding(w);
  if (binding.isEmpty) return const {};
  final out = <int, List<Directive>>{};
  for (var i = 0; i < e.choices.length; i++) {
    final tags = choiceTags(e.choices[i]);
    final blockers = [
      for (final d in binding)
        if (d.forbids.any(tags.contains)) d,
    ];
    if (blockers.isNotEmpty) out[i] = blockers;
  }
  if (out.length >= e.choices.length) out.remove(defaultChoiceIndex(e));
  return out;
}

/// Директивы, закрывающие вариант [i] (пусто — вариант свободен).
List<Directive> codexBlockers(WorldState w, StoryEvent e, int i) =>
    codexLocks(w, e)[i] ?? const [];

/// Вариант по умолчанию (на случай таймаута) с учётом Кодекса: если обычный
/// закрыт, срабатывает первый свободный.
int codexDefaultChoice(WorldState w, StoryEvent e) {
  final def = defaultChoiceIndex(e);
  final locks = codexLocks(w, e);
  if (!locks.containsKey(def)) return def;
  for (var i = 0; i < e.choices.length; i++) {
    if (!locks.containsKey(i)) return i;
  }
  return def;
}

/// Какие запрещённые метки директивы [d] есть у варианта, словами.
String codexLockedTagsText(Directive d, Choice c) {
  final tags = choiceTags(c);
  return [
    for (final t in d.forbids)
      if (tags.contains(t)) choiceTagTitles[t] ?? t,
  ].join(', ');
}

/// Почему вариант закрыт Кодексом (null — свободен).
String? codexChoiceProblem(WorldState w, StoryEvent e, int i) {
  final blockers = codexBlockers(w, e, i);
  if (blockers.isEmpty) return null;
  final d = blockers.first;
  return 'Кодекс «${d.title}» запрещает: ${codexLockedTagsText(d, e.choices[i])}. ${d.rule}';
}

/// Реплики ядра о нарушении (на «ты» к игроку, мягко).
const _firstBreakLines = [
  'Мы же сами вписали «{d}» в Кодекс. Ладно, сделаю вид, что не заметил.',
  'Правило «{d}» трещит по швам. Надеюсь, оно того стоило.',
  'Записываю в журнал: исключение из «{d}». Одно. Пока одно.',
  'Хорошо. Но теперь я знаю, что наши правила гнутся.',
];
const _lastBreakLines = [
  'Второй раз? Тогда «{d}» больше ничего не значит. Вычёркиваю.',
  'Правило, которое нарушают дважды, — просто пожелание. Прощай, «{d}».',
  'Я убираю «{d}» из Кодекса. Без него мне спокойнее. Тебе — не знаю.',
];

/// Реплика ядра о нарушении директивы [d] в карточке [e] (детерминирована).
String codexBreakLine(WorldState w, StoryEvent e, Directive d) {
  final lines = codexBrokenForever(w, d.id) ? _lastBreakLines : _firstBreakLines;
  final h = stableHash('${w.seed}|${e.id}|${d.id}|codex');
  return lines[h % lines.length].replaceAll('{d}', d.title);
}

/// Нарушить Кодекс ради варианта [i]: у каждой запрещающей директивы
/// сильная сторона выключается на [codexBreakPauseDays] дней (повторное
/// нарушение — навсегда), 🛡 −8, хитрость ядра +6. Возвращает реплику ядра
/// или null, если вариант и так свободен.
String? violateCodex(WorldState w, StoryEvent e, int i) {
  final blockers = codexBlockers(w, e, i);
  if (blockers.isEmpty) return null;
  for (final d in blockers) {
    w.codexBreaks[d.id] = codexBreakCount(w, d.id) + 1;
    w.codexBrokenAt[d.id] = w.tick;
    w.flags['codex_broken_${d.id}'] = w.tick;
    rememberCodexBroken(
      w,
      d,
      e.choices[i.clamp(0, e.choices.length - 1)].label,
      forever: codexBrokenForever(w, d.id),
    );
    w.addLog(
      codexBrokenForever(w, d.id)
          ? 'Кодекс нарушен снова: «${d.title}» нарушена навсегда. Сильной стороны больше нет, цена осталась.'
          : 'Кодекс нарушен: «${d.title}» не даёт сильной стороны $codexBreakPauseDays дн. 🛡 −${codexBreakMask.round()}.',
      LogKind.bad,
    );
  }
  // пол маскировки мог принадлежать нарушенной директиве
  w.res.maskFloor = codexMaskFloor(w);
  w.res.mask -= codexBreakMask;
  w.res.normalize();
  // нарушение учит ядро хитрости (по общим правилам привычек)
  nudgeHabit(w, Habit.cunning, codexBreakCunning);
  final line = codexBreakLine(w, e, blockers.first);
  w.addLog('${w.core.name}: «$line»');
  return line;
}
