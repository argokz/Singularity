import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/content/art_keys.dart';
import 'package:voskhod/core/content/endings.dart';

/// Ширина и высота WebP (VP8 / VP8L / VP8X) по заголовку файла.
(int, int)? _webpSize(Uint8List b) {
  if (b.length < 30 || String.fromCharCodes(b.sublist(0, 4)) != 'RIFF') return null;
  if (String.fromCharCodes(b.sublist(8, 12)) != 'WEBP') return null;
  final d = ByteData.sublistView(b);
  switch (String.fromCharCodes(b.sublist(12, 16))) {
    case 'VP8 ':
      return (d.getUint16(26, Endian.little) & 0x3FFF, d.getUint16(28, Endian.little) & 0x3FFF);
    case 'VP8L':
      final v = d.getUint32(21, Endian.little);
      return ((v & 0x3FFF) + 1, ((v >> 14) & 0x3FFF) + 1);
    case 'VP8X':
      int u24(int o) => b[o] | b[o + 1] << 8 | b[o + 2] << 16;
      return (u24(24) + 1, u24(27) + 1);
  }
  return null;
}

/// Все ключи сцен, которые встречаются в коде и контенте игры (и в сервере
/// рассказчика, если он рядом): строки вида 'scene_…' / "scene_…".
Set<String> _usedSceneKeys() {
  final quoted = RegExp('''['"](scene_[a-z_]+)['"]''');
  final keys = <String>{};
  for (final dir in ['lib', 'assets/content', '../server/src']) {
    final root = Directory(dir);
    if (!root.existsSync()) continue;
    for (final f in root.listSync(recursive: true).whereType<File>()) {
      if (!RegExp(r'\.(dart|json|ts)$').hasMatch(f.path)) continue;
      keys.addAll(quoted.allMatches(f.readAsStringSync()).map((m) => m.group(1)!));
    }
  }
  return keys;
}

void main() {
  test('у каждой сцены из списка рассказчика есть картинка 960×320 или 960×480', () {
    for (final key in sceneArtKeys) {
      final file = File('assets/art/scenes/$key.webp');
      expect(file.existsSync(), isTrue, reason: 'нет картинки $key — будет значок-заглушка');
      final bytes = file.readAsBytesSync();
      expect(bytes.length, lessThan(220 * 1024), reason: '$key слишком тяжёлая');
      final size = _webpSize(bytes);
      expect(size, isNotNull, reason: '$key — не WebP');
      expect(size!.$1, 960, reason: key);
      expect([320, 480], contains(size.$2), reason: key);
    }
  });

  test('комикс цикла получает все сцены с картинками', () {
    expect(scenesWithArt.toSet(), sceneArtKeys.toSet());
    for (final key in scenesWithArt) {
      expect(File('assets/art/scenes/$key.webp').existsSync(), isTrue, reason: key);
    }
  });

  test('каждая сцена из кода, концовок и контента входит в список и нарисована', () {
    final used = _usedSceneKeys();
    expect(used, containsAll(['scene_market', 'scene_city_night', 'scene_space']),
        reason: 'поиск ключей в исходниках сломался');
    for (final key in used) {
      expect(sceneArtKeys, contains(key), reason: '$key не в sceneArtKeys');
      expect(File('assets/art/scenes/$key.webp').existsSync(), isTrue, reason: 'нет картинки $key');
    }
    for (final e in endingDefs) {
      expect(sceneArtKeys, contains(e.artKey), reason: 'концовка ${e.title}');
    }
  });

  test('pubspec подключает папку сцен', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains(RegExp(r'^\s+- assets/art/scenes/\s*$', multiLine: true)));
  });
}
