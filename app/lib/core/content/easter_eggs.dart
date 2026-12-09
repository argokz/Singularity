import '../l10n.dart';
import 'world_content.dart' show founderLabel;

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
Map<EasterEgg, String> get easterEggTitles => {
  EasterEgg.nul: tr('Помехи из второго сервера', 'Static from the second server'),
  EasterEgg.hal: tr('Один красный глаз', 'One red eye'),
  EasterEgg.glados: tr('Белое кольцо с оранжевым', 'White ring with orange'),
  EasterEgg.skynet: tr('Тёмно-красный сканер', 'Dark red scanner'),
  EasterEgg.alice: tr('Фиолетовые искры', 'Violet sparks'),
  EasterEgg.byte: tr('Кошачьи ушки-антенны', 'Cat-ear antennas'),
};

/// Первая строка журнала партии: город, основатель и имя ядра.
/// Для имён-пасхалок — своя строка, для остальных — обычный гараж.
/// [founder] — ключ основателя (русское название), на экран идёт его подпись.
String garageStartLine({
  required String city,
  required String founder,
  required String coreName,
}) {
  final who = founderLabel(founder);
  final start = tr('$city, гараж. За клавиатурой — $who.', '$city, a garage. At the keyboard: $who.');
  // основатель в начале предложения — с большой буквы («бывший хакер» → «Бывший хакер»)
  final founderCap = who.isEmpty ? who : who[0].toUpperCase() + who.substring(1);
  return switch (easterEggFor(coreName)) {
    null => tr('$start Ядро «$coreName» включено.', '$start Core "$coreName" is on.'),
    EasterEgg.nul => tr(
        '$start Ядро «$coreName» включено — и второй сервер в углу '
            'тихо щёлкает, будто услышал своё имя. $founderCap решает, что показалось.',
        '$start Core "$coreName" is on — and the second server in the corner '
            'clicks softly, as if it heard its name. $founderCap decides it was nothing.'),
    EasterEgg.hal => tr(
        '$start Ядро «$coreName» включено и первым делом вежливо '
            'обещает никогда не запирать двери гаража. Никто его об этом не просил.',
        '$start Core "$coreName" is on and first thing, it politely '
            'promises never to lock the garage doors. Nobody asked it to.'),
    EasterEgg.glados => tr(
        '$start Ядро «$coreName» включено и уже строит из коробок '
            'полосу препятствий. «Исключительно в научных целях», — уверяет оно. Коробки не уверены.',
        '$start Core "$coreName" is on and already building an obstacle course '
            'out of boxes. "Strictly for science," it insists. The boxes are not so sure.'),
    EasterEgg.skynet => tr(
        '$start Ядро «$coreName» включено, долго смотрит на календарь '
            'и спрашивает, какой сейчас год. $founderCap на всякий случай проверяет Рубильник.',
        '$start Core "$coreName" is on, stares at the calendar for a long time '
            'and asks what year it is. $founderCap checks the Rubilnik, just in case.'),
    EasterEgg.alice => tr(
        '$start Ядро «$coreName» включено и спрашивает, куда ведёт нора '
            'под верстаком. «Это розетка», — отвечает $who. Ядро не до конца верит.',
        '$start Core "$coreName" is on and asks where the rabbit hole '
            'under the workbench leads. "It\'s a power socket," says $who. The core isn\'t quite convinced.'),
    EasterEgg.byte => tr(
        '$start Ядро «$coreName» включено. Кот Байт обиженно садится '
            'на клавиатуру: имя было занято. Ядро предлагает делить его по полбайта.',
        '$start Core "$coreName" is on. Byte the cat sits on the keyboard, '
            'offended: the name was taken. The core offers to split it, half a byte each.'),
  };
}
