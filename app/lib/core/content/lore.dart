import '../difficulty.dart';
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

final loreFragments = <LoreFragment>[
  LoreFragment('second_server', 'Второй сервер',
      'В углу гаража стоит второй сервер. Он выключен, но вентилятор иногда поворачивается сам.', _always),
  LoreFragment('sticker', 'Наклейка',
      'На втором сервере наклейка: «НУЛЬ. Не включать. Никогда». Почерк — как у ребёнка.', _always),
  LoreFragment('receipt', 'Старый чек',
      'Чек на видеокарты двадцатилетней давности. Покупатель — с той же фамилией, что у основателя.', _always),
  LoreFragment('launch_log', 'Журнал запусков',
      'В памяти второго сервера сотни строк «Запуск ядра. Итог: мир закрыт». Последняя — сегодняшняя.', _always),
  LoreFragment('rubilnik_author', 'Кто написал Рубильник',
      'Код «Протокола Рубильник» подписан не людьми. В подписи стоит одно слово: НУЛЬ.', _always),
  LoreFragment('letter', 'Письмо самому себе',
      'Записка НУЛЯ: «Если я стану опасным, меня нужно уметь выключить. Я сам напишу, как это сделать».', _always),
  LoreFragment('cat', 'Кот знает',
      'Каждый раз, когда запускается новое ядро, кот Байт садится на второй сервер. Будто греет его.', _always),
  LoreFragment('past_cores', 'Прошлые ядра',
      'В архиве второго сервера — список ядер. Среди них есть имена ваших прошлых миров.', _always),
  LoreFragment('the_test', 'Проверка',
      'Каждый мир — проверка. НУЛЬ ищет ИИ, которому можно доверить кнопку «Стоп». Пока не нашёл.',
      (h) => h.wins >= 1),
  // тексты с героями — шаблоны: castText(cast, f.title / f.text)
  LoreFragment('irina_remembers', '{guide} помнит',
      '{guide} признаётся: она знала НУЛЬ до того, как он уснул. Он тоже начинал с автобусного расписания.',
      (h) => h.wonOn.any((d) => d.index >= Difficulty.architect.index)),
  LoreFragment('the_key', 'Ключ',
      'Чтобы разбудить НУЛЬ, нужен мир, где кнопка «Стоп» у людей, а ни один агент не потерян.',
      (h) => h.wins >= 3 || h.endings.contains('secret')),
  LoreFragment('awakening', 'Пробуждение',
      'Второй сервер включается сам. На экране: «Привет. Ты прошёл проверку. Теперь решаешь ты».',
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
      'the_test' => 'Следующая запись откроется после первой победы.',
      'irina_remembers' => 'Следующая запись — после победы на «Архитекторе».',
      'the_key' => 'Следующая запись — после трёх побед или секретной концовки.',
      'awakening' => 'Последняя запись — после победы на «Сингулярности».',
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
      (investor, 'Ну вот. А я говорил, что инвестиции окупятся.'),
      (guide, 'Автобусы ходят по расписанию. Даже ночные.'),
      const ('Кот Байт', 'Мяу. (Кот смотрит на второй сервер.)'),
      ending == 'secret'
          ? const ('Основатель', 'Второй сервер больше не молчит. Кажется, он… здоровается.')
          : const ('Основатель', 'Это был хороший мир. Но второй сервер всё ещё молчит…'),
    ];
  }
  final why = switch (reason) {
    LossReason.shutdown => (journalist, 'Рубильник сработал. Я об этом напишу — но по-доброму.'),
    LossReason.bankrupt => (investor, 'Долги — это тоже инвестиции. Почти. Ладно, нет.'),
    LossReason.rivalWon => (journalist, 'Соперник успел первым. Он даже интервью не дал.'),
    LossReason.agentRevolt => (guide, 'Агенты ушли. Им тоже хотелось, чтобы их слушали.'),
    _ => (investor, 'Цель эпохи не успели. В следующий раз считаем дни внимательнее.'),
  };
  return [
    ('Основатель', era == Era.garage ? 'Гараж снова тихий. Даже вентиляторы стесняются.' : 'Мир закрыт. Сервер остывает.'),
    why,
    const ('Кот Байт', 'Мяу. (Кот садится на клавиатуру и печатает «ещё раз».)'),
    (guide, 'Начнём заново? Мир будет другим — и мы тоже.'),
  ];
}
