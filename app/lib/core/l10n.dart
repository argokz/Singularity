// Язык интерфейса. Строки переводятся по месту: `tr('русский', 'English')`.
// Язык выбирает игрок в настройках (профиль), контроллер выставляет его
// здесь при запуске и при смене; по умолчанию — русский, поэтому тесты и
// ещё не переведённые места работают как раньше.
enum Lang { ru, en }

abstract final class L {
  static Lang lang = Lang.ru;
  static bool get en => lang == Lang.en;
}

/// Строка на текущем языке.
String tr(String ru, String en) => L.en ? en : ru;

Lang langFromName(String? name) => name == 'en' ? Lang.en : Lang.ru;
