// Ядро игрока — без рода: имя у него любое, поэтому ни оно само, ни те,
// кто к нему обращается, не говорят о нём «я проверил», «ты разорвал»,
// «я сам», «я готов». Игрок тоже без рода: к нему — «вы» (множественное
// число рода не имеет). Тест читает исходники офлайн-текстов (lib/ и
// assets/content) и ищет такие формы рядом с «я»/«ты».
//
// Персонажи с известным родом (герои кампании, НУЛЬ) говорят о себе в своём
// роде — такие строки перечислены в [_allowlist] с причиной.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Строки, где «я»/«ты» в роде — законно. Ключ — файл (от корня app/),
/// значение — подстроки найденных строк. Каждая запись обязана находиться:
/// устаревшая запись роняет тест, чтобы список не разрастался молча.
const _allowlist = <String, List<String>>{
  'lib/core/content/lore.dart': [
    // реплика инвестора в эпилоге победы: инвесторы всех стран в
    // countries.dart — мужчины (Ерлан, Марк, Джейк, Хироси…)
    'А я говорил, что инвестиции окупятся',
    // записка НУЛЯ: НУЛЬ — отдельный персонаж мужского рода (в лоре —
    // «он уснул», «Он проснулся»), а не ядро игрока
    'Я сам напишу, как это сделать',
  ],
  'lib/core/content/endings.dart': [
    // секретная концовка: говорит НУЛЬ о себе (см. выше), ядро игрока
    // в этой же строке отвечает без рода
    'Я НУЛЬ. Я ждал ядро',
  ],
};

// --- поиск форм рода --------------------------------------------------------

const _c = 'а-яё';

/// Слова, которые могут стоять между «я/ты» и сказуемым: «я уже решил»,
/// «ты ведь не сказал».
const _fillers = 'уже|же|ведь|не|ни|тоже|просто|бы|всё|ещё|так|сегодня|теперь|'
    'пока|честно|вчера|давно|только|тогда|сейчас|снова|опять|вот|лишь|точно|'
    'правда|всегда|никогда|сразу|впервые|наконец';

/// Прошедшее время ед. ч.: решил/решила/вернулся/вернулась/пришёл/пришла/
/// испёк/смог/рос.
const _past = '[$_c]*(?:л|ла|лся|лась|ёл|шла|ёк|екла|мог|могла)|рос|росла';

/// Краткие прилагательные и «сам», которые выдают род.
const _short = 'готов|готова|рад|рада|уверен|уверена|должен|должна|согласен|'
    'согласна|способен|способна|счастлив|счастлива|прав|права|один|одна|'
    'нужен|нужна|занят|занята|виноват|виновата|благодарен|благодарна|'
    'обязан|обязана|горд|горда|свободен|свободна|спокоен|спокойна|жив|жива|'
    'добр|добра|нежен|нежна|умён|умна|сам|сама';

/// Полные прилагательные-сказуемые: «я маленький», «ты такая умная».
/// На «-ой» — только списком, иначе ловятся повелительные «открой».
const _full = '[$_c]+(?:ый|ий|ая|яя)|большой|другой|злой|живой|простой|'
    'молодой|крутой|плохой|смешной|родной|чужой|какой|такой';

/// Не прилагательные-сказуемые, хотя похожи: «я каждый день…».
const _notPredicate = {
  'каждый', 'каждая', 'который', 'которая', 'всякий', 'всякая', 'гений', //
};

final _direct = RegExp(
  '(?<![$_c])(?:я|ты)(?:\\s+(?:$_fillers)){0,2}\\s+($_past|$_short|$_full)(?![$_c])',
);
final _inverted = RegExp(
  '(?<![$_c])($_past|сам|сама|какой|какая|такой|такая)\\s+(?:ли\\s+|же\\s+)?(?:я|ты)(?![$_c])',
);

/// Формы рода о «я»/«ты» в строке [text] (пусто — всё чисто).
List<String> genderedSlips(String text) {
  final s = text.toLowerCase();
  return [
    for (final m in _direct.allMatches(s))
      if (!_notPredicate.contains(m.group(1))) m.group(0)!,
    for (final m in _inverted.allMatches(s)) m.group(0)!,
  ];
}

// --- строки из исходников Dart ------------------------------------------------

/// Все строковые литералы файла: соседние литералы склеены (как в Dart),
/// интерполяции заменены на « X », строки внутри интерполяций — отдельно.
List<String> dartStrings(String src) {
  final out = <String>[];
  var i = 0;

  bool isQuote(int j) => j < src.length && (src[j] == "'" || src[j] == '"');
  bool isIdent(int j) => j >= 0 && RegExp(r'[A-Za-z0-9_$]').hasMatch(src[j]);
  bool startsLiteral(int j) =>
      isQuote(j) || (j < src.length && src[j] == 'r' && isQuote(j + 1) && !isIdent(j - 1));

  int skipBlank(int j) {
    while (j < src.length) {
      if (src.startsWith('//', j)) {
        final e = src.indexOf('\n', j);
        j = e < 0 ? src.length : e + 1;
      } else if (src.startsWith('/*', j)) {
        final e = src.indexOf('*/', j + 2);
        j = e < 0 ? src.length : e + 2;
      } else if (src[j].trim().isEmpty) {
        j++;
      } else {
        break;
      }
    }
    return j;
  }

  late int Function(int, StringBuffer) readLiteral;

  /// Цепочка соседних литералов с позиции [j]; возвращает конец.
  int readChain(int j) {
    final buf = StringBuffer();
    var k = readLiteral(j, buf);
    while (true) {
      final next = skipBlank(k);
      if (!startsLiteral(next)) break;
      k = readLiteral(next, buf);
    }
    out.add(buf.toString());
    return k;
  }

  readLiteral = (int j, StringBuffer buf) {
    final raw = src[j] == 'r';
    if (raw) j++;
    final q = src[j];
    final delim = src.startsWith(q * 3, j) ? q * 3 : q;
    var k = j + delim.length;
    while (k < src.length && !src.startsWith(delim, k)) {
      final ch = src[k];
      if (!raw && ch == r'\') {
        buf.write(k + 1 < src.length ? src[k + 1] : '');
        k += 2;
      } else if (!raw && ch == r'$' && k + 1 < src.length && src[k + 1] == '{') {
        k += 2;
        var depth = 1;
        while (k < src.length && depth > 0) {
          if (startsLiteral(k)) {
            k = readChain(k);
            continue;
          }
          if (src[k] == '{') depth++;
          if (src[k] == '}') depth--;
          k++;
        }
        buf.write(' X ');
      } else if (!raw && ch == r'$') {
        k++;
        while (k < src.length && RegExp(r'[A-Za-z0-9_]').hasMatch(src[k])) {
          k++;
        }
        buf.write(' X ');
      } else {
        buf.write(ch);
        k++;
      }
    }
    return k + delim.length;
  };

  while (i < src.length) {
    if (src.startsWith('//', i) || src.startsWith('/*', i)) {
      i = skipBlank(i);
    } else if (startsLiteral(i)) {
      i = readChain(i);
    } else {
      i++;
    }
  }
  return out;
}

/// Все строки JSON-документа.
Iterable<String> jsonStrings(Object? node) sync* {
  if (node is String) {
    yield node;
  } else if (node is List) {
    for (final v in node) {
      yield* jsonStrings(v);
    }
  } else if (node is Map) {
    for (final v in node.values) {
      yield* jsonStrings(v);
    }
  }
}

/// Офлайн-тексты: (файл, строка).
List<(String, String)> offlineTexts() {
  final texts = <(String, String)>[];
  final dart = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in dart) {
    final path = f.path.replaceAll(r'\', '/');
    for (final s in dartStrings(f.readAsStringSync())) {
      texts.add((path, s));
    }
  }
  final json = Directory('assets/content')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'));
  for (final f in json) {
    final path = f.path.replaceAll(r'\', '/');
    for (final s in jsonStrings(jsonDecode(f.readAsStringSync()))) {
      texts.add((path, s));
    }
  }
  return texts;
}

void main() {
  group('детектор рода', () {
    test('ловит род ядра и игрока', () {
      for (final bad in [
        'Я проверил: у всей команды сегодня был обед.',
        'Ты разорвал картель, а я разорвал салфетку.',
        'Теперь я уже перепроверила память.',
        'Это я сам придумал. Почти.',
        'Я пока маленький, но уже знаю тысячу анекдотов.',
        'Главное — не забыть, зачем я рос.',
        'Я пока не знаю, какой я.',
        'Разорвал ли ты договор?',
        'Ты готов? Я уверена.',
        'Ты справился!',
        'Я уже испёк торт.',
      ]) {
        expect(genderedSlips(bad), isNotEmpty, reason: bad);
      }
    });

    test('не трогает формы без рода', () {
      for (final ok in [
        'Я проверяю: у всей команды сегодня был обед.',
        'Ты рвёшь картель, а я рву салфетку. Мы квиты!',
        'Вы не успели решить. Решение принято без вас.',
        'Ты — хорошая история.',
        'Я каждый день смотрю на карту.',
        'Давай спросим, как у них дела. Ты открой карту.',
        'Мы оставили рейс по моему совету. Я это запомню.',
      ]) {
        expect(genderedSlips(ok), isEmpty, reason: ok);
      }
    });

    test('склеивает соседние литералы и вырезает интерполяции', () {
      const src = '''
final a = 'Я ' // разрыв строки
    "проверил \${f('внутри', "ещё")} всё";
// 'Я решил' в комментарии не считается
final b = r'Сырой \$x';
''';
      expect(dartStrings(src), containsAll(['Я проверил  X  всё', 'внутри', 'ещё', 'Сырой \$x']));
      expect(dartStrings(src).any((s) => s.contains('решил')), isFalse);
    });
  });

  test('офлайн-тексты не дают ядру и игроку рода', () {
    final texts = offlineTexts();
    expect(texts.length, greaterThan(1000), reason: 'исходники не прочитались');
    final used = <String>{};
    final slips = <String>[];
    for (final (path, s) in texts) {
      final found = genderedSlips(s);
      if (found.isEmpty) continue;
      // запись прощает только находки внутри своей подстроки: новая форма
      // рода в другом месте той же длинной строки всё равно ловится
      final allowed = [
        for (final a in _allowlist[path] ?? const <String>[])
          if (s.contains(a)) a.toLowerCase(),
      ];
      bool covered(String f) => allowed.any((a) => a.contains(f));
      for (final a in _allowlist[path] ?? const <String>[]) {
        if (s.contains(a) && found.any(a.toLowerCase().contains)) used.add('$path: $a');
      }
      final open = found.where((f) => !covered(f)).toList();
      if (open.isEmpty) continue;
      slips.add('$path: ${open.join(' / ')}\n    «$s»');
    }
    expect(slips, isEmpty, reason: 'Род у ядра/игрока:\n${slips.join('\n')}');
    final stale = [
      for (final e in _allowlist.entries)
        for (final a in e.value)
          if (!used.contains('${e.key}: $a')) '${e.key}: $a',
    ];
    expect(stale, isEmpty, reason: 'Устаревшие записи в _allowlist');
  });
}
