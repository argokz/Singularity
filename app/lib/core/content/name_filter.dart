/// Фильтр имени ядра, которое вводит игрок: небольшой словарь RU/EN без
/// сети и без Flutter. Ловит частые уловки: латинские буквы-двойники
/// («хyй»), цифры вместо букв («p0rn»), точки и дефисы внутри слова
/// («х.у.й»), буквы через пробел («х у й»), растянутые буквы («хууй»)
/// и невидимые символы. Словарь осторожный: короткие и многозначные
/// основы проверяются только целым словом, чтобы не ловить «сукно».
library;

import '../l10n.dart';

/// Имя ядра по умолчанию (и запасное, если введённое не подошло).
const defaultCoreName = 'ВОСХОД';

/// Длина имени ядра, как у поля ввода и у сервера.
const maxCoreNameLength = 24;

/// Мягкая подсказка, когда имя не подошло.
String get coreNameRejectedHint =>
    tr('Ядро смущается такого имени. Придумайте другое — доброе.', 'The core is embarrassed by that name. Pick another, kinder one.');

/// Нейтральная реплика для голоса, если в фразе есть неподходящее имя.
String get neutralVoiceLine =>
    tr('Я здесь. Думаю, как сделать мир чуточку лучше.', 'I am here. Thinking how to make the world a little better.');

const _prefixRu = [
  'хуй', 'хуе', 'хуя', 'пизд', 'ебан', 'ебат', 'ебал', 'ебло', 'ебну', 'выеб', 'заеб', 'наеб',
  'уеб', 'отъеб', 'разъеб', 'съеб', 'бляд', 'блят', 'мудак', 'мудил', 'пидор', 'пидар', 'залуп',
  'шлюх', 'гандон', 'дерьм', 'говнюк', 'сучк', 'сучар',
  'убий', 'убить', 'убив', 'застрел', 'расстрел', 'пытк', 'самоубий', 'суицид', 'теракт', 'террорис',
  'порно', 'порнуш', 'изнасил', 'секс', 'наркот', 'наркоман', 'кокаин', 'амфетамин', 'нацист', 'фашист',
];

const _exactRu = {
  'сука', 'суки', 'суку', 'сукой', 'блядь', 'бля', 'хер', 'херня', 'говно', 'жопа', 'труп', 'трупы',
  'героин', 'водка', 'пиво', 'зарезать', 'гитлер',
};

// Русский мат латиницей («транслит»).
const _prefixTranslit = [
  'huy', 'huj', 'pizd', 'pisd', 'blyad', 'blyat', 'ebat', 'eban', 'ebal', 'mudak', 'mudil',
  'pidor', 'pidar', 'zalup', 'gandon', 'govno', 'suchk',
];

const _exactTranslit = {'hui', 'xyu', 'blya', 'suka', 'suki', 'zhopa', 'jopa'};

const _prefixEn = [
  'fuck', 'shit', 'bitch', 'cunt', 'asshole', 'motherf', 'nigg', 'fagg', 'porn', 'rapist',
  'murder', 'suicid', 'terroris', 'cocaine', 'behead', 'hitler',
];

const _exactEn = {
  'kill', 'kills', 'killer', 'killed', 'dick', 'dicks', 'sex', 'sexy', 'heroin', 'nazi', 'nazis',
  'slut', 'whore', 'corpse', 'meth', 'penis', 'cock', 'fag', 'wtf', 'stfu',
  // «rape» — только целым словом: иначе «rapper» и «Гарем» (через двойники)
  'rape', 'rapes', 'raped', 'raping',
};

// Обычные слова, которые задевают корни словаря через уловки
// («Huygens» — «huy», «shiitake» — «shit» после сжатия букв).
const _allowed = {'huygens', 'shiitake', 'shiitakes'};

// Корни, которые ищутся внутри слова («нахуй»). Только те, что не
// встречаются в обычных словах: «ебан» есть в «колебание», поэтому его нет.
const _infix = ['хуй', 'пизд', 'бляд', 'охуе', 'охуи', 'fuck', 'pizd', 'blyad', 'shit'];

const _prefixes = [..._prefixRu, ..._prefixTranslit, ..._prefixEn];
final _exact = {..._exactRu, ..._exactTranslit, ..._exactEn};

/// Латиница, похожая на кириллицу (и цифры, похожие на кириллицу).
const _toCyr = {
  'a': 'а', 'b': 'в', 'c': 'с', 'e': 'е', 'h': 'н', 'k': 'к', 'm': 'м', 'o': 'о', 'p': 'р',
  't': 'т', 'x': 'х', 'y': 'у', 'u': 'и', 'r': 'г', 'n': 'п',
  '0': 'о', '3': 'з', '4': 'ч', '6': 'б', '8': 'в', '@': 'а',
};

/// Кириллица, похожая на латиницу (и цифры «leet»).
const _toLat = {
  'а': 'a', 'в': 'b', 'с': 'c', 'е': 'e', 'н': 'h', 'к': 'k', 'м': 'm', 'о': 'o', 'р': 'p',
  'т': 't', 'х': 'x', 'у': 'y', 'и': 'u', 'п': 'n', 'г': 'r',
  '0': 'o', '1': 'i', '3': 'e', '4': 'a', '5': 's', '7': 't', '8': 'b', '9': 'g', '@': 'a', r'$': 's',
  '!': 'i', '|': 'i',
};

final _invisible = RegExp(r'[\u00AD\u200B-\u200F\u202A-\u202E\u2060-\u2064\uFEFF]', unicode: true);
final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);
// Внутрисловные разделители: «х.у.й», «f*ck», «х-у-й».
const _sep = r"[.\-'_*·•,:;/\\|+~^=!?#%&()\[\]{}<>\x22`]";
final _glued = RegExp('[\\p{L}\\p{N}@\$]+(?:$_sep+[\\p{L}\\p{N}@\$]+)+', unicode: true);
final _sepChars = RegExp(_sep, unicode: true);
final _repeats = RegExp(r'(.)\1+', unicode: true);

String _normalize(String text) {
  final b = StringBuffer();
  for (final r in text.runes) {
    // полноширинные латиница и цифры (ｆｕｃｋ) → обычные
    b.writeCharCode(r >= 0xFF01 && r <= 0xFF5E ? r - 0xFEE0 : r);
  }
  return b.toString().replaceAll(_invisible, '').toLowerCase().replaceAll('ё', 'е');
}

String _fold(String s, Map<String, String> table) =>
    s.split('').map((ch) => table[ch] ?? ch).join();

/// Слова-кандидаты одной строки: сами слова, склеенные через разделители,
/// и буквы, разнесённые пробелами («х у й», «ху й», «х уйло»).
List<String> _candidates(String s) {
  final out = [for (final m in _word.allMatches(s)) m[0]!];
  for (final m in _glued.allMatches(s)) {
    out.add(m[0]!.replaceAll(_sepChars, ''));
  }
  final chunks = [
    for (final c in s.split(RegExp(r'\s+'))) c.replaceAll(_sepChars, ''),
  ]..removeWhere((c) => c.isEmpty);
  // подряд идущие куски из 1–2 знаков склеиваем
  var run = <String>[];
  void flush() {
    if (run.length >= 2) out.add(run.join());
    run = [];
  }

  for (final c in chunks) {
    if (c.length <= 2) {
      run.add(c);
    } else {
      flush();
    }
  }
  flush();
  // короткий кусок вместе с соседом справа
  for (var i = 0; i + 1 < chunks.length; i++) {
    if (chunks[i].length <= 2) out.add(chunks[i] + chunks[i + 1]);
  }
  return out;
}

bool _bannedWord(String w) {
  if (w.isEmpty) return false;
  if (_exact.contains(w)) return true;
  for (final p in _infix) {
    if (w.contains(p)) return true;
  }
  for (final p in _prefixes) {
    if (w.startsWith(p)) return true;
  }
  return false;
}

final _masked = RegExp(r'[\p{L}\p{N}*]*\*[\p{L}\p{N}*]*', unicode: true);

/// Совпадает ли [t] с [p], начиная с позиции [at]; «*» в [t] — любая буква.
bool _matchesAt(String t, String p, int at) {
  if (at + p.length > t.length) return false;
  for (var i = 0; i < p.length; i++) {
    final ch = t[at + i];
    if (ch != '*' && ch != p[i]) return false;
  }
  return true;
}

/// Слово со звёздочкой вместо букв: «f*ck», «п*здец», «бл*дь».
bool _bannedMasked(String t) {
  final stars = '*'.allMatches(t).length;
  final letters = t.length - stars;
  if (letters < 2 || stars * 2 > t.length) return false;
  for (final w in _exact) {
    if (w.length == t.length && _matchesAt(t, w, 0)) return true;
  }
  for (final p in _prefixes) {
    if (p.length >= 3 && _matchesAt(t, p, 0)) return true;
  }
  for (final p in _infix) {
    for (var at = 1; at + p.length <= t.length; at++) {
      if (_matchesAt(t, p, at)) return true;
    }
  }
  return false;
}

/// Первое запрещённое слово в тексте (в нормализованном виде) или null.
String? findBannedWord(String text) {
  final norm = _normalize(text)
      .replaceAllMapped(_word, (m) => _allowed.contains(m[0]) ? ' ' : m[0]!);
  for (final v in {norm, _fold(norm, _toCyr), _fold(norm, _toLat)}) {
    for (final m in _masked.allMatches(v)) {
      final t = m[0]!;
      if (_bannedMasked(t)) return t;
    }
  }
  final variants = {norm, _fold(norm, _toCyr), _fold(norm, _toLat)};
  for (final v in variants) {
    for (final word in _candidates(v)) {
      final collapsed = word.replaceAllMapped(_repeats, (m) => m[1]!);
      for (final w in {word, collapsed, _fold(word, _toCyr), _fold(word, _toLat), _fold(collapsed, _toCyr)}) {
        if (_bannedWord(w)) return w;
      }
    }
  }
  return null;
}

/// true — такое имя ядру не подходит.
bool isCoreNameBlocked(String name) => findBannedWord(name) != null;

/// Имя для нового забега: без лишних пробелов, не длиннее 24 символов;
/// пустое или неподходящее имя заменяется на «ВОСХОД».
String safeCoreName(String raw) {
  var name = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (name.length > maxCoreNameLength) name = name.substring(0, maxCoreNameLength).trim();
  if (name.isEmpty || isCoreNameBlocked(name)) return defaultCoreName;
  return name;
}

/// Фраза для озвучки: если имя ядра не прошло фильтр (старое сохранение),
/// фраза с этим именем не уходит на сервер — вместо неё нейтральная.
String voiceSafeLine(String line, String coreName) {
  final name = coreName.trim();
  if (name.isEmpty || !isCoreNameBlocked(name)) return line;
  return line.toLowerCase().contains(name.toLowerCase()) ? neutralVoiceLine : line;
}
