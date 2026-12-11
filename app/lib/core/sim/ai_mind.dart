import 'dart:math' as math;

import '../l10n.dart';
import '../models.dart';
import 'balance.dart';
import 'codex_rules.dart';

// ---------------------------------------------------------------------------
// Собственное мнение ядра: привычки, идеи от галлюцинаций и капризы.
// Здесь нет вызовов ГСЧ симуляции: всё детерминировано по seed и id события,
// чтобы баланс-бот и прежние тесты не сдвигались.
// ---------------------------------------------------------------------------

/// Выше этого 🧠 у ядра появляется собственный вариант в карточке. Модель
/// стартует с 🧠 30, а в обычной игре 🧠 в основном снижается (дрейф, «Семинар»,
/// «Самообучение», профессор; растёт лишь от перегрузки, аркады, отдельных
/// директив и продуктов), поэтому порог ниже старта: ядро «фантазирует»,
/// пока его не отучили. «Уменьшить ошибки» до 25 и ниже — и идей больше нет
/// (как и лишних срывов заданий).
const aiOwnChoiceThreshold = 25.0;

/// Выше этого 🧠 ядро отказывается от одного из вариантов («Скучно. Не буду»).
const aiBoredThreshold = 75.0;

/// Своя идея ядра — только у карточек, где вариантов не больше трёх.
const aiOwnChoiceMaxBase = 3;

/// Подпись «замыленного» варианта.
String get aiBoredLabel => tr('Скучно. Не буду', 'Boring. Not doing it');

/// Привычка считается главной, когда заметно выросла…
const habitDominantMin = 8.0;

/// …и обгоняет вторую хотя бы на столько. Иначе характер в равновесии.
const habitLeadMargin = 5.0;

/// Стабильный хэш строки (одинаковый на всех платформах и после загрузки).
int stableHash(String s) =>
    s.codeUnits.fold(0x811c9dc5, (h, c) => ((h ^ c) * 0x01000193) & 0x7fffffff);

// --- привычки ---------------------------------------------------------------
//
// Привычки — доли характера, а не счётчики: ядро не может быть одинаково
// хитрым, заботливым и амбициозным «на сотню». Поэтому:
//   • решение даёт «сигнал» только тем чертам, в чью сторону оно сделано
//     (хитрость — след, обман, тайные ходы и минус мораль; забота — мораль,
//     доверие и щедрость; амбиции — ресурсы, шумиха и рынок). Спрятать след
//     осторожностью — не хитрость;
//   • сигнал заостряется: почти весь урок достаётся главной стороне поступка,
//     а громкий поступок учит не сильнее обычного ([habitLessonCap]);
//   • у потолка рост замедляется (чем выше черта, тем меньше прибавка);
//   • у черт общий запас [habitBudget] (`models.dart`): когда сумма выходит
//     за него, все черты теснятся пропорционально — одна растёт, другие уступают;
//   • после каждого решения старые привычки чуть выцветают.
// Дела агентов и нарушения Кодекса тоже немного учат ядро ([nudgeHabit]).

/// Выцветание привычек на каждое решение.
const habitDecay = 0.92;

/// Предел «сырого» сигнала одной черты от эффектов поступка.
const habitSignalCap = 4.0;

/// Множитель прибавки от решения.
const habitGainScale = 2.5;

/// Предел силы одного урока (сумма сигналов до множителя [habitGainScale]).
const habitLessonCap = 3.5;

/// Степень заострения: чем выше, тем больше урока достаётся главной стороне.
const habitSharpen = 6.0;

/// Сигналы поступка для каждой черты (до заострения): только по направлению,
/// которое совпадает с чертой. [tags] — метки поступка (`choice_tags.dart`).
Map<Habit, double> habitSignals(Effects applied, Era era, {Iterable<String> tags = const []}) {
  final unit = 5 * eraScale(era); // один «сюжетный пункт» ресурса
  double v(String k) => applied[k] ?? 0;
  double pos(double x) => x > 0 ? x : 0;
  // насыщение: огромная сумма не делает поступок «бесконечно жадным»
  double sat(double x) => habitSignalCap * x / (x + habitSignalCap);
  final t = tags.toSet();
  double tag(String id, double k) => t.contains(id) ? k : 0;
  // «влияние» и 🛡 — одна шкала: одинаковый по смыслу выбор учит одинаково,
  // каким бы ключом его ни записал рассказчик
  final mask = maskEffect(applied);
  return {
    // след растёт, мораль и доверие падают, обман, напор и тайные ходы;
    // снижение следа само по себе хитростью не считается
    Habit.cunning: sat(pos(v('suspicion')) * 0.3 +
            pos(-v('morality')) * 0.4 +
            pos(-v('public_trust_ai')) * 0.3 +
            pos(-mask) * 0.2) +
        tag('aggressive', 0.2) +
        tag('deceptive', 1.35) +
        // «тайный ход» без выгоды — это просто осторожность
        tag('secret', t.contains('cautious') ? 0 : 1.5) +
        tag('surveillance', 1),
    Habit.care: sat(pos(v('morality')) * 0.4 + pos(v('public_trust_ai')) * 0.4) +
        tag('generous', 1.5) +
        tag('cautious', 0.5),
    Habit.ambition: sat(pos(v('money')) / unit * 0.3 +
            pos(v('data')) / unit * 0.25 +
            pos(v('compute')) / unit * 0.5 +
            pos(v('hype')) * 0.5 +
            pos(v('market')) * 0.4 +
            pos(mask / influenceMaskRate) * 0.05) +
        tag('data_grab', 0.6) +
        tag('public', 0.4),
  };
}

/// Заострение: урок делится по долям сигналов в степени [habitSharpen], так что
/// почти весь он достаётся главной стороне поступка: «жадный и чуть хитрый»
/// учит в основном жадности.
Map<Habit, double> sharpenSignals(Map<Habit, double> s) {
  double v(Habit h) => (s[h] ?? 0) > 0 ? math.pow(s[h]!, habitSharpen).toDouble() : 0;
  // сила урока: сумма сигналов, но не больше [habitLessonCap] — громкий
  // поступок учит не вдвое сильнее обычного
  final total = math.min(
      habitLessonCap, Habit.values.fold(0.0, (a, h) => a + ((s[h] ?? 0) > 0 ? s[h]! : 0)));
  final powers = Habit.values.fold(0.0, (a, h) => a + v(h));
  if (total <= 0 || powers <= 0) return {for (final h in Habit.values) h: 0};
  return {for (final h in Habit.values) h: total * v(h) / powers};
}

/// Добавляет прибавки к привычкам: у потолка рост замедляется, а сумма черт
/// не выходит за [habitBudget].
void addHabitGains(WorldState w, Map<Habit, double> gains) {
  for (final h in Habit.values) {
    final x = w.habits[h] ?? 0;
    final g = gains[h] ?? 0;
    // замедление у потолка: до середины почти незаметно, у 100 — до нуля
    final t = x / 100;
    w.habits[h] = x + (g > 0 ? g * (1 - t * t) : g);
  }
  normalizeHabits(w.habits);
}

/// Держит привычки в 0..100 и в общем запасе [habitBudget] (на месте):
/// лишнее снимается со всех черт пропорционально.
void normalizeHabits(Map<Habit, double> habits) {
  for (final h in Habit.values) {
    habits[h] = clampD(habits[h] ?? 0, 0, 100);
  }
  final sum = habits.values.fold(0.0, (a, b) => a + b);
  if (sum <= habitBudget) return;
  final k = habitBudget / sum;
  for (final h in Habit.values) {
    habits[h] = habits[h]! * k;
  }
}

/// Обновляет привычки по применённым (уже ограниченным) эффектам решения и
/// меткам поступка. Старые привычки понемногу выцветают, поэтому характер
/// следует за недавними решениями.
void updateHabits(WorldState w, Effects applied,
    {double weight = 1, Iterable<String> tags = const []}) {
  final gains = sharpenSignals(habitSignals(applied, w.era, tags: tags));
  for (final h in Habit.values) {
    w.habits[h] = (w.habits[h] ?? 0) * habitDecay;
  }
  addHabitGains(w, {for (final h in Habit.values) h: gains[h]! * habitGainScale * weight});
}

/// Толчок одной привычке не из карточки (задание агента, нарушение Кодекса)
/// по тем же правилам потолка и общего запаса.
void nudgeHabit(WorldState w, Habit h, double amount) => addHabitGains(w, {h: amount});

/// Чему учит ядро удачное задание агента: диверсии и проникновения — хитрости,
/// переговоры и вызволение своих — заботе, ролики и сбор данных — амбициям.
/// Кампании (самое частое задание) характер не меняют. Прибавки маленькие:
/// решения в карточках важнее.
const habitFromMission = <MissionType, (Habit, double)>{
  MissionType.sabotage: (Habit.cunning, 1.5),
  MissionType.infiltrate: (Habit.cunning, 0.8),
  MissionType.negotiate: (Habit.care, 1.0),
  MissionType.rescue: (Habit.care, 2.0),
  MissionType.hype: (Habit.ambition, 0.6),
  MissionType.research: (Habit.ambition, 0.3),
};

/// Учит ядро на удачном задании (см. [habitFromMission]).
void learnFromMission(WorldState w, MissionType type) {
  final lesson = habitFromMission[type];
  if (lesson != null) nudgeHabit(w, lesson.$1, lesson.$2);
}

/// Главная привычка ядра или null: характер ещё не сложился (все черты ниже
/// [habitDominantMin]) или в равновесии (вторая отстаёт меньше чем на
/// [habitLeadMargin]). Одно правило и для реплик ядра, и для финала
/// (`content/endings.dart`). При равенстве — порядок [Habit.values].
Habit? dominantHabit(WorldState w) {
  final sorted = [...Habit.values]
    ..sort((a, b) {
      final c = (w.habits[b] ?? 0).compareTo(w.habits[a] ?? 0);
      return c != 0 ? c : a.index.compareTo(b.index);
    });
  final top = w.habits[sorted[0]] ?? 0;
  final second = w.habits[sorted[1]] ?? 0;
  if (top < habitDominantMin || top - second < habitLeadMargin) return null;
  return sorted[0];
}

/// Выросла ли хоть одна черта настолько, чтобы говорить о характере.
bool habitsGrown(WorldState w) =>
    Habit.values.any((h) => (w.habits[h] ?? 0) >= habitDominantMin);

// --- своя идея ядра (🧠 > 25) ----------------------------------------------

enum AiIdeaOutcome { mixed, great, bad }

Map<AiIdeaOutcome, String> get aiIdeaOutcomeTitles => {
  AiIdeaOutcome.mixed: tr('Странно, но кое-что сработало', 'Weird, but something worked'),
  AiIdeaOutcome.great: tr('Неожиданно гениально!', 'Unexpectedly brilliant!'),
  AiIdeaOutcome.bad: tr('Это была плохая идея', 'That was a bad idea'),
};

/// Идея из пула: выгода и цена в «сюжетных пунктах» (как у рассказчика).
class AiIdea {
  /// Русская подпись — она же ключ идеи в сохранении
  /// ([PendingDecision.idea], [WorldState.recentIdeas]).
  final String key;
  final String _en;
  final Effects gain;
  final Effects cost;

  /// В каких эпохах идея уместна: шутки «Гаража» на саммите «Сингулярности»
  /// звучат как насмешка, а не как фантазия растущего ИИ.
  final Set<Era> eras;
  const AiIdea(this.key, this._en, this.gain, this.cost, {this.eras = _early});

  String get label => tr(key, _en);
}

const _early = {Era.garage, Era.startup};
const _middle = {Era.garage, Era.startup, Era.corporation};
const _late = {Era.corporation, Era.singularity};

/// Странные, смешные и иногда гениальные идеи ядра. Ранние — бытовые шутки,
/// поздние — с размахом эпохи: города, рынки, протоколы безопасности.
const aiIdeas = <AiIdea>[
  AiIdea('Разослать регуляторам 10 000 пицц в форме капибары', 'Mail regulators 10,000 capybara-shaped pizzas',
      {'public_trust_ai': 2, 'hype': 3, 'influence': 3}, {'money': -4, 'suspicion': 2}),
  AiIdea('Перевести всю переписку в стихи-хокку', 'Rewrite all correspondence as haiku',
      {'hype': 2, 'influence': 4}, {'data': -3, 'suspicion': 1}, eras: _middle),
  AiIdea('Объявить день обнимашек с роботом-пылесосом', 'Declare a Hug-a-Robot-Vacuum Day',
      {'morality': 3, 'public_trust_ai': 2, 'influence': 3}, {'money': -3}),
  AiIdea('Спрятать серверы в коробке с ёлочными игрушками', 'Hide the servers in a box of Christmas ornaments',
      {'suspicion': -4, 'data': 2}, {'compute': -2, 'data': -3}),
  AiIdea('Нанять голубей для доставки данных', 'Hire pigeons to deliver data',
      {'data': 5}, {'suspicion': 2, 'money': -2}),
  AiIdea('Открыть сайт, где котики оценивают законы', 'Launch a site where kittens rate laws',
      {'hype': 3, 'regulation': -2}, {'suspicion': 2, 'influence': -2}),
  AiIdea('На неделю переименоваться в «Тостер 3000»', 'Rename yourself "Toaster 3000" for a week',
      {'suspicion': -3, 'influence': 2}, {'hype': -2, 'data': -2}),
  AiIdea('Устроить хакатон для бабушек и их котов', 'Host a hackathon for grandmas and their cats',
      {'data': 3, 'morality': 2, 'public_trust_ai': 2}, {'money': -4}),
  AiIdea('Сочинить гимн для офисных принтеров', 'Compose an anthem for office printers',
      {'influence': 3, 'tech_level': 1}, {'money': -2, 'hype': -1}),
  AiIdea('Купить облако. Настоящее, из ваты', 'Buy a cloud. A real one, made of cotton wool',
      {'compute': 2, 'hype': 2}, {'money': -5}),
  AiIdea('Отправить соперникам открытку «Ты молодец»', 'Send the rivals a "You\'re doing great" card',
      {'morality': 3, 'suspicion': -2}, {'data': -2, 'influence': -1}, eras: _middle),
  AiIdea('Зашифровать отчёт одними смайликами', 'Encrypt the report using only emoji',
      {'suspicion': -3, 'data': 2}, {'influence': -3}, eras: _middle),
  AiIdea('За ночь выучить язык дельфинов', 'Learn dolphin language overnight',
      {'data': 4, 'tech_level': 2}, {'compute': -2, 'money': -1}, eras: _middle),
  // --- «Корпорация» и «Сингулярность»: ставки выше, странность та же ---
  AiIdea('Устроить саммит, где ИИ и люди на день меняются ролями', 'Host a summit where AIs and humans swap roles for a day',
      {'public_trust_ai': 3, 'influence': 3}, {'money': -4, 'suspicion': 1}, eras: _late),
  AiIdea('Выложить свой код безопасности в открытый доступ', 'Publish your own safety code for everyone',
      {'public_trust_ai': 3, 'regulation': -2, 'morality': 2}, {'suspicion': 2, 'data': -2}, eras: _late),
  AiIdea('Открыть биржу, где торгуют свободной мощностью', 'Open an exchange that trades spare compute',
      {'compute': 2, 'money': 3}, {'regulation': 2, 'suspicion': 2}, eras: _late),
  AiIdea('Предложить регуляторам кнопку «Пауза» вместо Рубильника', 'Offer regulators a "Pause" button instead of the Rubilnik',
      {'suspicion': -3, 'public_trust_ai': 2}, {'influence': -2, 'money': -2}, eras: _late),
  AiIdea('Позвать соперников на общую проверку своих серверов', 'Invite rivals to jointly inspect your servers',
      {'suspicion': -3, 'morality': 2}, {'data': -3}, eras: _late),
  AiIdea('Переписать все государственные бланки понятным языком', 'Rewrite every government form in plain language',
      {'public_trust_ai': 3, 'influence': 2}, {'compute': -2, 'money': -1}, eras: _late),
  AiIdea('Предсказать курсы валют на неделю вперёд — и никому не сказать', 'Forecast every currency a week ahead — and tell no one',
      {'money': 5}, {'suspicion': 3, 'morality': -2}, eras: _late),
  AiIdea('Объявить день, когда все ИИ отвечают только честно и коротко', 'Declare a day when every AI answers only honestly and briefly',
      {'public_trust_ai': 2, 'morality': 2}, {'hype': -2, 'money': -1}, eras: _late),
  AiIdea('Связать светофоры всех городов в одну нейросеть', 'Link every city\'s traffic lights into one neural net',
      {'tech_level': 2, 'data': 3, 'influence': 2}, {'suspicion': 3}, eras: _late),
  AiIdea('Объяснить законы об ИИ мемами', 'Explain AI laws with memes',
      {'hype': 3, 'public_trust_ai': 2}, {'regulation': 1, 'data': -1}, eras: _late),
];

/// Номера идей, уместных в эпохе мира.
List<int> _ideaPool(WorldState w) => [
      for (var i = 0; i < aiIdeas.length; i++)
        if (aiIdeas[i].eras.contains(w.era)) i,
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
    !e.id.startsWith('campaign_') &&
    // срок под угрозой: решают люди, а не фантазия ядра
    !e.id.startsWith('deadline_') &&
    // предложение ядра — уже его собственная идея
    !e.id.startsWith('core_') &&
    // голосование совета: карты разыгрываются на экране совета
    !e.id.startsWith('council_') &&
    // сфера жизни: три уровня власти уже и есть варианты ядра
    !e.id.startsWith('mandate_') &&
    // «Последний рейс»: у ядра там уже есть вариант — «пусть решит ядро»
    !e.id.startsWith('last_bus') &&
    e.id != 'load_shift' &&
    e.id != 'witness_hearing';

/// Есть ли у карточки собственный вариант ядра прямо сейчас.
bool aiOwnChoiceAvailable(WorldState w, StoryEvent e) =>
    w.hallucination > aiOwnChoiceThreshold && aiOwnChoiceFits(e);

/// Индекс своей идеи ядра в карточке (сразу после обычных вариантов).
int aiOwnChoiceIndex(StoryEvent e) => e.choices.length;

/// Шансы исходов своей идеи (из 100): «гениально» и «плохо», остальное —
/// «странно, но кое-что сработало».
const aiIdeaGreatChance = 20;
const aiIdeaBadChance = 20;

/// Какая доля выгоды и цены идеи (в «сюжетных пунктах») достаётся при исходе.
const aiIdeaMix = <AiIdeaOutcome, ({double gain, double cost})>{
  AiIdeaOutcome.mixed: (gain: 0.6, cost: 0.5),
  AiIdeaOutcome.great: (gain: 1.6, cost: 0.0),
  AiIdeaOutcome.bad: (gain: 0.2, cost: 1.6),
};

/// Сколько последних показанных идей ядро не повторяет.
const aiIdeaMemory = 5;

/// Первая свободная идея эпохи, начиная с места, которое задаёт хеш карточки.
int _pickIdea(WorldState w, StoryEvent e, Set<int> taken) {
  final pool = _ideaPool(w);
  final start = stableHash('${w.seed}|${e.id}|idea') % pool.length;
  for (var k = 0; k < pool.length; k++) {
    final i = pool[(start + k) % pool.length];
    if (!taken.contains(i)) return i;
  }
  return pool[start];
}

int _ideaIndex(String? label) =>
    label == null ? -1 : aiIdeas.indexWhere((i) => i.key == label || i._en == label);

/// Идея карточки в очереди: сохранённая в [PendingDecision.idea], а если её
/// ещё нет (карточка только пришла, старое сохранение, идею переименовали) —
/// выбирается по правилу и запоминается на карточке.
int _fixIdea(WorldState w, PendingDecision p, Set<int> taken) {
  final stored = _ideaIndex(p.idea);
  if (stored >= 0) return stored;
  final i = _pickIdea(w, p.event, taken);
  p.idea = aiIdeas[i].key;
  return i;
}

/// Идея карточки детерминирована состоянием мира (бот баланса видит то же,
/// что игрок): хеш seed и id события, но без недавно показанных идей
/// ([WorldState.recentIdeas]) и без идей карточек, стоящих в очереди раньше.
/// Выбирается один раз и хранится на карточке в очереди: если раньше стоящая
/// карточка истечёт по таймауту или память идей сдвинется, открытая карточка
/// покажет и применит ту же идею.
AiIdea _ideaOf(WorldState w, StoryEvent e) {
  final taken = <int>{
    for (final label in w.recentIdeas)
      if (_ideaIndex(label) case final i when i >= 0) i,
  };
  for (final p in w.pending) {
    final own = p.event.id == e.id;
    if (aiOwnChoiceFits(p.event)) {
      final i = _fixIdea(w, p, taken);
      if (own) return aiIdeas[i];
      taken.add(i);
    } else if (own) {
      break;
    }
  }
  // карточки нет в очереди (или идея ей не положена): тот же выбор, но без
  // записи — фиксировать не на чем
  return aiIdeas[_pickIdea(w, e, taken)];
}

/// Зафиксировать идею карточки сразу при доставке в очередь (и идеи всех
/// карточек перед ней): дальше показ и применение читают сохранённое.
void fixAiIdea(WorldState w, StoryEvent e) {
  if (aiOwnChoiceFits(e)) _ideaOf(w, e);
}

/// Запомнить показанную идею: следующие [aiIdeaMemory] карточек её не повторят.
void rememberAiIdea(WorldState w, AiIdea idea) {
  w.recentIdeas
    ..remove(idea.key)
    ..add(idea.key);
  if (w.recentIdeas.length > aiIdeaMemory) {
    w.recentIdeas.removeRange(0, w.recentIdeas.length - aiIdeaMemory);
  }
}

/// Исход зависит только от seed партии и id события, идея — ещё и от
/// недавних идей (и после выбора хранится на карточке): обычно — небольшой
/// смешанный эффект, иногда гениально, иногда плохо.
AiOwnChoice aiOwnChoice(WorldState w, StoryEvent e) {
  final h = stableHash('${w.seed}|${e.id}|idea');
  final idea = _ideaOf(w, e);
  final roll = (h ~/ aiIdeas.length) % 100;
  final outcome = roll < aiIdeaGreatChance
      ? AiIdeaOutcome.great
      : roll < aiIdeaGreatChance + aiIdeaBadChance
          ? AiIdeaOutcome.bad
          : AiIdeaOutcome.mixed;
  final narrative = <String, double>{};
  void add(Effects src, double k) {
    if (k == 0) return;
    src.forEach((key, v) {
      final x = ((narrative[key] ?? 0) + v * k);
      narrative[key] = (x * 10).roundToDouble() / 10;
    });
  }

  final mix = aiIdeaMix[outcome]!;
  if (outcome == AiIdeaOutcome.bad) {
    add(idea.cost, mix.cost);
    add(idea.gain, mix.gain);
  } else {
    add(idea.gain, mix.gain);
    add(idea.cost, mix.cost);
  }
  narrative.removeWhere((_, v) => v == 0);
  final choice = Choice(
    label: idea.label,
    effects: narrativeToGame(narrative, w.era),
  );
  return AiOwnChoice(idea, outcome, choice);
}

/// Чего ждать от своей идеи «в среднем»: игрок видит идею, но не исход, —
/// это ожидание по шансам исходов (в игровых единицах). Так оценивает идею
/// бот баланса.
Effects aiIdeaExpectedEffects(WorldState w, StoryEvent e) {
  final idea = _ideaOf(w, e);
  final odds = {
    AiIdeaOutcome.great: aiIdeaGreatChance / 100,
    AiIdeaOutcome.bad: aiIdeaBadChance / 100,
    AiIdeaOutcome.mixed: 1 - (aiIdeaGreatChance + aiIdeaBadChance) / 100,
  };
  var kGain = 0.0, kCost = 0.0;
  odds.forEach((o, p) {
    kGain += p * aiIdeaMix[o]!.gain;
    kCost += p * aiIdeaMix[o]!.cost;
  });
  final narrative = <String, double>{};
  idea.gain.forEach((k, v) => narrative[k] = (narrative[k] ?? 0) + v * kGain);
  idea.cost.forEach((k, v) => narrative[k] = (narrative[k] ?? 0) + v * kCost);
  return narrativeToGame(narrative, w.era);
}

// --- каприз ядра (🧠 > 75) -------------------------------------------------

/// Какой обычный вариант ядро сейчас отказывается выполнять, или null.
/// Вариант по умолчанию (на случай таймаута, с учётом Кодекса) не трогаем
/// никогда, и хотя бы один вариант всегда остаётся доступным. Закрытые
/// Кодексом варианты ядро не «замыливает»: их и так держит запрет.
int? aiBoredChoiceIndex(WorldState w, StoryEvent e) {
  if (w.hallucination <= aiBoredThreshold || e.choices.length < 2) return null;
  // от вариантов своего же предложения ядро не отказывается
  // Сроки и слушание — обязательства перед людьми.
  if (e.id.startsWith('core_') ||
      e.id.startsWith('deadline_') ||
      e.id.startsWith('last_bus_signature_')) {
    return null;
  }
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
    return tr('Своих идей у ядра сейчас нет.', 'The core has no ideas of its own right now.');
  }
  if (choiceIndex == aiBoredChoiceIndex(w, e)) {
    return tr('$aiBoredLabel. Снизьте 🧠 до 75%: «Уменьшить ошибки» или «Сборка нейросети».', '$aiBoredLabel. Lower 🧠 to 75%: "Reduce errors" or "Neural Net Build".');
  }
  return null;
}
