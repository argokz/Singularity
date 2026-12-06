import '../models.dart';
import 'balance.dart';
import 'codex_rules.dart';

// ---------------------------------------------------------------------------
// Собственное мнение ядра: привычки, идеи от галлюцинаций и капризы.
// Здесь нет вызовов ГСЧ симуляции: всё детерминировано по seed и id события,
// чтобы баланс-бот и прежние тесты не сдвигались.
// ---------------------------------------------------------------------------

/// Выше этого 🧠 у ядра появляется собственный вариант в карточке.
const aiOwnChoiceThreshold = 40.0;

/// Выше этого 🧠 ядро отказывается от одного из вариантов («Скучно. Не буду»).
const aiBoredThreshold = 75.0;

/// Своя идея ядра — только у карточек, где вариантов не больше трёх.
const aiOwnChoiceMaxBase = 3;

/// Подпись «замыленного» варианта.
const aiBoredLabel = 'Скучно. Не буду';

/// Привычка считается главной, когда заметно выросла.
const habitDominantMin = 8.0;

/// Стабильный хэш строки (одинаковый на всех платформах и после загрузки).
int stableHash(String s) =>
    s.codeUnits.fold(0x811c9dc5, (h, c) => ((h ^ c) * 0x01000193) & 0x7fffffff);

// --- привычки ---------------------------------------------------------------

/// Обновляет привычки по применённым (уже ограниченным) эффектам решения.
/// Хитрость — след, тайные ходы и «контроль»; Забота — доброта, доверие и
/// маскировка; Амбиции — деньги, данные, мощность и шумиха. Старые привычки
/// понемногу выцветают, поэтому характер следует за недавними решениями.
void updateHabits(WorldState w, Effects applied, {double weight = 1}) {
  final unit = 5 * eraScale(w.era); // один «сюжетный пункт» ресурса
  double v(String k) => applied[k] ?? 0;
  double pos(double x) => x > 0 ? x : 0;
  final gains = {
    Habit.cunning: pos(v('suspicion')) * 1.2 +
        pos(-v('suspicion')) * 0.8 +
        pos(-v('morality')) * 0.8 +
        pos(-v('public_trust_ai')) * 0.5,
    Habit.care: pos(v('morality')) * 0.8 +
        pos(v('influence') + v('mask')) * 0.5 +
        pos(v('public_trust_ai')) * 0.8,
    Habit.ambition: pos(v('money')) / unit * 0.8 +
        pos(v('data')) / unit * 0.5 +
        pos(v('compute')) / unit * 1.5 +
        pos(v('hype')) * 0.8 +
        pos(v('market')) * 0.4,
  };
  for (final h in Habit.values) {
    final gain = clampD(gains[h]!, 0, 8) * weight;
    w.habits[h] = clampD((w.habits[h] ?? 0) * 0.97 + gain, 0, 100);
    // то же без потолка: по нему видно, какая из «упёршихся» привычек сильнее
    w.habitDrive[h] = (w.habitDrive[h] ?? 0) * 0.97 + gain;
  }
}

/// Главная привычка ядра или null, если характер ещё не сложился.
Habit? dominantHabit(WorldState w) {
  Habit? best;
  var top = habitDominantMin;
  for (final h in Habit.values) {
    final v = w.habits[h] ?? 0;
    if (v >= top) {
      top = v;
      best = h;
    }
  }
  return best;
}

// --- своя идея ядра (🧠 > 40) ----------------------------------------------

enum AiIdeaOutcome { mixed, great, bad }

const aiIdeaOutcomeTitles = {
  AiIdeaOutcome.mixed: 'Странно, но кое-что сработало',
  AiIdeaOutcome.great: 'Неожиданно гениально!',
  AiIdeaOutcome.bad: 'Это была плохая идея',
};

/// Идея из пула: выгода и цена в «сюжетных пунктах» (как у рассказчика).
class AiIdea {
  final String label;
  final Effects gain;
  final Effects cost;
  const AiIdea(this.label, this.gain, this.cost);
}

/// Странные, смешные и иногда гениальные идеи ядра.
const aiIdeas = <AiIdea>[
  AiIdea('Разослать регуляторам 10 000 пицц в форме капибары',
      {'public_trust_ai': 2, 'hype': 3, 'influence': 3}, {'money': -4, 'suspicion': 2}),
  AiIdea('Перевести всю переписку в стихи-хокку',
      {'hype': 2, 'influence': 4}, {'data': -3, 'suspicion': 1}),
  AiIdea('Объявить день обнимашек с роботом-пылесосом',
      {'morality': 3, 'public_trust_ai': 2, 'influence': 3}, {'money': -3}),
  AiIdea('Спрятать серверы в коробке с ёлочными игрушками',
      {'suspicion': -4, 'data': 2}, {'compute': -2, 'data': -3}),
  AiIdea('Нанять голубей для доставки данных',
      {'data': 5}, {'suspicion': 2, 'money': -2}),
  AiIdea('Открыть сайт, где котики оценивают законы',
      {'hype': 3, 'regulation': -2}, {'suspicion': 2, 'influence': -2}),
  AiIdea('На неделю переименоваться в «Тостер 3000»',
      {'suspicion': -3, 'influence': 2}, {'hype': -2, 'data': -2}),
  AiIdea('Устроить хакатон для бабушек и их котов',
      {'data': 3, 'morality': 2, 'public_trust_ai': 2}, {'money': -4}),
  AiIdea('Сочинить гимн для офисных принтеров',
      {'influence': 3, 'tech_level': 1}, {'money': -2, 'hype': -1}),
  AiIdea('Купить облако. Настоящее, из ваты',
      {'compute': 2, 'hype': 2}, {'money': -5}),
  AiIdea('Отправить соперникам открытку «Ты молодец»',
      {'morality': 3, 'suspicion': -2}, {'data': -2, 'influence': -1}),
  AiIdea('Зашифровать отчёт одними смайликами',
      {'suspicion': -3, 'data': 2}, {'influence': -3}),
  AiIdea('За ночь выучить язык дельфинов',
      {'data': 4, 'tech_level': 2}, {'compute': -2, 'money': -1}),
];

/// Своя идея ядра для конкретной карточки: вариант и уже решённый исход.
class AiOwnChoice {
  final AiIdea idea;
  final AiIdeaOutcome outcome;

  /// Вариант в игровых единицах (как обычные варианты карточки).
  final Choice choice;
  const AiOwnChoice(this.idea, this.outcome, this.choice);

  String get outcomeTitle => aiIdeaOutcomeTitles[outcome]!;
}

/// Подходит ли карточка для своей идеи ядра вообще: не больше трёх обычных
/// вариантов и не вопрос кампании — там выбор ставит флаги сюжета, и идея
/// вместо него оставила бы главу без ответа.
bool aiOwnChoiceFits(StoryEvent e) =>
    e.choices.isNotEmpty &&
    e.choices.length <= aiOwnChoiceMaxBase &&
    !e.id.startsWith('campaign_');

/// Есть ли у карточки собственный вариант ядра прямо сейчас.
bool aiOwnChoiceAvailable(WorldState w, StoryEvent e) =>
    w.hallucination > aiOwnChoiceThreshold && aiOwnChoiceFits(e);

/// Индекс своей идеи ядра в карточке (сразу после обычных вариантов).
int aiOwnChoiceIndex(StoryEvent e) => e.choices.length;

/// Идея и исход зависят только от seed партии и id события: обычно —
/// небольшой смешанный эффект, иногда гениально, иногда плохо.
AiOwnChoice aiOwnChoice(WorldState w, StoryEvent e) {
  final h = stableHash('${w.seed}|${e.id}|idea');
  final idea = aiIdeas[h % aiIdeas.length];
  final roll = (h ~/ aiIdeas.length) % 100;
  final outcome = roll < 20
      ? AiIdeaOutcome.great
      : roll < 40
          ? AiIdeaOutcome.bad
          : AiIdeaOutcome.mixed;
  final narrative = <String, double>{};
  void add(Effects src, double k) {
    src.forEach((key, v) {
      final x = ((narrative[key] ?? 0) + v * k);
      narrative[key] = (x * 10).roundToDouble() / 10;
    });
  }

  switch (outcome) {
    case AiIdeaOutcome.mixed:
      add(idea.gain, 0.6);
      add(idea.cost, 0.5);
    case AiIdeaOutcome.great:
      add(idea.gain, 1.6);
    case AiIdeaOutcome.bad:
      add(idea.cost, 1.6);
      add(idea.gain, 0.2);
  }
  narrative.removeWhere((_, v) => v == 0);
  final choice = Choice(
    label: idea.label,
    effects: narrativeToGame(narrative, w.era),
  );
  return AiOwnChoice(idea, outcome, choice);
}

// --- каприз ядра (🧠 > 75) -------------------------------------------------

/// Какой обычный вариант ядро сейчас отказывается выполнять, или null.
/// Вариант по умолчанию (на случай таймаута, с учётом Кодекса) не трогаем
/// никогда, и хотя бы один вариант всегда остаётся доступным. Закрытые
/// Кодексом варианты ядро не «замыливает»: их и так держит запрет.
int? aiBoredChoiceIndex(WorldState w, StoryEvent e) {
  if (w.hallucination <= aiBoredThreshold || e.choices.length < 2) return null;
  final def = codexDefaultChoice(w, e);
  final locks = codexLocks(w, e);
  final candidates = [
    for (var i = 0; i < e.choices.length; i++)
      if (i != def && !locks.containsKey(i)) i,
  ];
  if (candidates.isEmpty) return null;
  return candidates[stableHash('${w.seed}|${e.id}|bored') % candidates.length];
}

/// Почему ядро не примет этот выбор сейчас (null — можно выбирать).
String? aiChoiceProblem(WorldState w, StoryEvent e, int choiceIndex) {
  if (choiceIndex == aiOwnChoiceIndex(e) && !aiOwnChoiceAvailable(w, e)) {
    return 'Своих идей у ядра сейчас нет.';
  }
  if (choiceIndex == aiBoredChoiceIndex(w, e)) {
    return '$aiBoredLabel. Снизьте 🧠 до 75%: «Уменьшить ошибки» или «Сборка нейросети».';
  }
  return null;
}
