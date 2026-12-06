/// Пасхалки на имя ИИ: особые имена ядра меняют первую строку журнала
/// и тайно перекрашивают облик (см. AiOrb). Чистые функции без Flutter.
enum EasterEgg { nul, hal, glados, skynet, alice, byte }

/// Как имя пишут игроки: регистр, пробелы, точки и дефисы не важны.
const _variants = <String, EasterEgg>{
  'НУЛЬ': EasterEgg.nul,
  'NULL': EasterEgg.nul,
  'NUL': EasterEgg.nul,
  'HAL': EasterEgg.hal,
  'ХАЛ': EasterEgg.hal,
  'ХЭЛ': EasterEgg.hal,
  'GLADOS': EasterEgg.glados,
  'ГЛАДОС': EasterEgg.glados,
  'SKYNET': EasterEgg.skynet,
  'СКАЙНЕТ': EasterEgg.skynet,
  'АЛИСА': EasterEgg.alice,
  'ALICE': EasterEgg.alice,
  'БАЙТ': EasterEgg.byte,
  'BYTE': EasterEgg.byte,
};

/// Пасхалка для имени ядра или null для обычного имени.
EasterEgg? easterEggFor(String? coreName) {
  if (coreName == null) return null;
  final key = coreName
      .trim()
      .toUpperCase()
      .replaceAll('Ё', 'Е')
      .replaceAll(RegExp(r'[\s.\-_«»"]'), '');
  return _variants[key];
}

/// Подпись секретного облика — для конструктора облика.
const easterEggTitles = {
  EasterEgg.nul: 'Помехи из второго сервера',
  EasterEgg.hal: 'Один красный глаз',
  EasterEgg.glados: 'Белое кольцо с оранжевым',
  EasterEgg.skynet: 'Тёмно-красный сканер',
  EasterEgg.alice: 'Фиолетовые искры',
  EasterEgg.byte: 'Кошачьи ушки-антенны',
};

/// Первая строка журнала партии: город, основатель и имя ядра.
/// Для имён-пасхалок — своя строка, для остальных — обычный гараж.
String garageStartLine({
  required String city,
  required String founder,
  required String coreName,
}) {
  final start = '$city, гараж. За клавиатурой — $founder.';
  // основатель в начале предложения — с большой буквы («бывший хакер» → «Бывший хакер»)
  final founderCap = founder.isEmpty ? founder : founder[0].toUpperCase() + founder.substring(1);
  return switch (easterEggFor(coreName)) {
    null => '$start Ядро «$coreName» включено.',
    EasterEgg.nul => '$start Ядро «$coreName» включено — и второй сервер в углу '
        'тихо щёлкает, будто услышал своё имя. $founderCap решает, что показалось.',
    EasterEgg.hal => '$start Ядро «$coreName» включено и первым делом вежливо '
        'обещает никогда не запирать двери гаража. Никто его об этом не просил.',
    EasterEgg.glados => '$start Ядро «$coreName» включено и уже строит из коробок '
        'полосу препятствий. «Исключительно в научных целях», — уверяет оно. Коробки не уверены.',
    EasterEgg.skynet => '$start Ядро «$coreName» включено, долго смотрит на календарь '
        'и спрашивает, какой сейчас год. $founderCap на всякий случай проверяет Рубильник.',
    EasterEgg.alice => '$start Ядро «$coreName» включено и спрашивает, куда ведёт нора '
        'под верстаком. «Это розетка», — отвечает $founder. Ядро не до конца верит.',
    EasterEgg.byte => '$start Ядро «$coreName» включено. Кот Байт обиженно садится '
        'на клавиатуру: имя было занято. Ядро предлагает делить его по полбайта.',
  };
}
