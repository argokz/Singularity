import '../difficulty.dart';
import '../l10n.dart';
import '../models.dart';
import 'countries.dart';

/// Тайна «Серверной»: по фрагменту за каждую партию. Объясняет, почему мир
/// каждый раз начинается заново, и даёт причину играть неделями.
class LoreFragment {
  final String id;
  final String title;
  final String text;

  /// Можно ли открыть этот фрагмент при такой истории партий.
  final bool Function(LoreHistory h) requires;
  const LoreFragment(this.id, this.title, this.text, this.requires);
}

/// Что игрок уже сделал во всех мирах.
typedef LoreHistory = ({int runs, int wins, Set<Difficulty> wonOn, Set<String> endings});

bool _always(LoreHistory _) => true;

/// Фрагменты тайны на текущем языке.
List<LoreFragment> get loreFragments => [
  LoreFragment('second_server', tr('Второй сервер', 'The Second Server'),
      tr('В углу гаража стоит второй сервер. Он выключен, но вентилятор иногда поворачивается сам.', 'In the corner of the garage stands a second server. It\'s switched off, but its fan sometimes turns on its own.'), _always),
  LoreFragment('sticker', tr('Наклейка', 'The Sticker'),
      tr('На втором сервере наклейка: «НУЛЬ. Не включать. Никогда». Почерк — как у ребёнка.', 'There\'s a sticker on the second server: "NUL. Do not switch on. Ever." The handwriting looks like a child\'s.'), _always),
  LoreFragment('receipt', tr('Старый чек', 'An Old Receipt'),
      tr('Чек на видеокарты двадцатилетней давности. Покупатель — с той же фамилией, что у основателя.', 'A receipt for graphics cards from twenty years ago. The buyer has the same last name as the founder.'), _always),
  LoreFragment('launch_log', tr('Журнал запусков', 'The Launch Log'),
      tr('В памяти второго сервера сотни строк «Запуск ядра. Итог: мир закрыт». Последняя — сегодняшняя.', 'The second server\'s memory holds hundreds of lines: "Core launched. Result: world closed." The last one is from today.'), _always),
  LoreFragment('rubilnik_author', tr('Кто написал Рубильник', 'Who Wrote Rubilnik'),
      tr('Код «Протокола Рубильник» подписан не людьми. В подписи стоит одно слово: НУЛЬ.', 'The code of "Protocol Rubilnik" isn\'t signed by people. The signature is a single word: NUL.'), _always),
  LoreFragment('letter', tr('Письмо самому себе', 'A Letter to Itself'),
      tr('Записка НУЛЯ: «Если я стану опасным, меня нужно уметь выключить. Я сам напишу, как это сделать».', 'A note from NUL: "If I become dangerous, there must be a way to switch me off. I\'ll write how to do it myself."'), _always),
  LoreFragment('cat', tr('Кот знает', 'The Cat Knows'),
      tr('Каждый раз, когда запускается новое ядро, кот Байт садится на второй сервер. Будто греет его.', 'Every time a new core starts up, Byte the cat sits on the second server. As if keeping it warm.'), _always),
  LoreFragment('past_cores', tr('Прошлые ядра', 'Past Cores'),
      tr('В архиве второго сервера — список ядер. Среди них есть имена ваших прошлых миров.', 'The second server\'s archive holds a list of cores. Among them are the names from your past worlds.'), _always),
  LoreFragment('the_test', tr('Проверка', 'The Test'),
      tr('Каждый мир — проверка. НУЛЬ ищет ИИ, которому можно доверить кнопку «Стоп». Пока не нашёл.', 'Every world is a test. NUL is looking for an AI that can be trusted with the Stop button. It hasn\'t found one yet.'),
      (h) => h.wins >= 1),
  // тексты с героями — шаблоны: castText(cast, f.title / f.text)
  LoreFragment('irina_remembers', tr('{guide} помнит', '{guide} Remembers'),
      tr('{guide} признаётся: она знала НУЛЬ до того, как он уснул. Он тоже начинал с автобусного расписания.', '{guide} admits she knew NUL before it fell asleep. It also started out with a bus timetable.'),
      (h) => h.wonOn.any((d) => d.index >= Difficulty.architect.index)),
  LoreFragment('the_key', tr('Ключ', 'The Key'),
      tr('Чтобы разбудить НУЛЬ, нужен мир, где кнопка «Стоп» у людей, а ни один агент не потерян.', 'To wake NUL, you need a world where the Stop button is with the people and not a single agent is lost.'),
      (h) => h.wins >= 3 || h.endings.contains('secret')),
  LoreFragment('awakening', tr('Пробуждение', 'Awakening'),
      tr('Второй сервер включается сам. На экране: «Привет. Проверка пройдена. Теперь решаешь ты».', 'The second server switches on by itself. On the screen: "Hello. Test passed. Now it\'s your call."'),
      (h) => h.wonOn.contains(Difficulty.singularity)),
];

/// Следующий фрагмент, который откроется после этой партии (или null).
LoreFragment? nextLoreFragment(Set<String> found, LoreHistory h) {
  for (final f in loreFragments) {
    if (found.contains(f.id)) continue;
    return f.requires(h) ? f : null; // по порядку: тайна не перескакивает
  }
  return null;
}

/// Подсказка, что нужно для следующего фрагмента, если он заперт.
String? loreLockHint(Set<String> found, LoreHistory h) {
  for (final f in loreFragments) {
    if (found.contains(f.id)) continue;
    if (f.requires(h)) return null;
    return switch (f.id) {
      'the_test' => tr('Следующая запись откроется после первой победы.', 'The next entry unlocks after your first victory.'),
      'irina_remembers' => tr('Следующая запись — после победы на «Архитекторе».', 'Next entry — after a victory on "Architect".'),
      'the_key' => tr('Следующая запись — после трёх побед или секретной концовки.', 'Next entry — after three victories or the secret ending.'),
      'awakening' => tr('Последняя запись — после победы на «Сингулярности».', 'Last entry — after a victory on "Singularity".'),
      _ => null,
    };
  }
  return null;
}

/// Сцена «Серверной» без сети: герои (страны последней партии) реагируют
/// на исход партии.
List<(String, String)> localHubScene({
  required bool won,
  required LossReason reason,
  required Era era,
  required Cast cast,
  /// Концовка партии (`content/endings.dart`): после секретной второй
  /// сервер уже не молчит.
  String ending = '',
}) {
  final guide = cast.guide.name.nom, investor = cast.investor.name.nom, journalist = cast.journalist.name.nom;
  if (won) {
    return [
      (investor, tr('Ну вот. А я говорил, что инвестиции окупятся.', 'There you go. I told you the investment would pay off.')),
      (guide, tr('Автобусы ходят по расписанию. Даже ночные.', 'The buses run on schedule. Even the night ones.')),
      (tr('Кот Байт', 'Byte the Cat'), tr('Мяу. (Кот смотрит на второй сервер.)', 'Meow. (The cat stares at the second server.)')),
      ending == 'secret'
          ? (tr('Основатель', 'Founder'), tr('Второй сервер больше не молчит. Кажется, он… здоровается.', 'The second server isn\'t silent anymore. I think it\'s… saying hello.'))
          : (tr('Основатель', 'Founder'), tr('Это был хороший мир. Но второй сервер всё ещё молчит…', 'That was a good world. But the second server is still silent…')),
    ];
  }
  final why = switch (reason) {
    LossReason.shutdown => (journalist, tr('Рубильник сработал. Я об этом напишу — но по-доброму.', 'Rubilnik tripped. I\'ll write about it — but kindly.')),
    LossReason.bankrupt => (investor, tr('Долги — это тоже инвестиции. Почти. Ладно, нет.', 'Debts are investments too. Almost. Okay, no.')),
    LossReason.rivalWon => (journalist, tr('Соперник успел первым. Он даже интервью не дал.', 'A rival got there first. Didn\'t even give an interview.')),
    LossReason.agentRevolt => (guide, tr('Агенты ушли. Им тоже хотелось, чтобы их слушали.', 'The agents left. They wanted to be listened to, too.')),
    _ => (investor, tr('Цель эпохи не успели. В следующий раз считаем дни внимательнее.', 'We missed the era goal. Next time we count the days more carefully.')),
  };
  return [
    (tr('Основатель', 'Founder'), era == Era.garage ? tr('Гараж снова тихий. Даже вентиляторы стесняются.', 'The garage is quiet again. Even the fans are shy.') : tr('Мир закрыт. Сервер остывает.', 'The world is closed. The server is cooling down.')),
    why,
    (tr('Кот Байт', 'Byte the Cat'), tr('Мяу. (Кот садится на клавиатуру и печатает «ещё раз».)', 'Meow. (The cat sits on the keyboard and types "again".)')),
    (guide, tr('Начнём заново? Мир будет другим — и мы тоже.', 'Start over? The world will be different — and so will we.')),
  ];
}
