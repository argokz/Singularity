import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/endings.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/l10n.dart';
import 'package:voskhod/core/sim/bot.dart';

/// Бот играет партии на английском: в сохранении и концовке не должно
/// остаться русского текста. Исключения — ключи сохранений (черты агентов
/// и основателя, идеи ядра), имя ядра по умолчанию и события самого бота.
void main() {
  tearDown(() => L.lang = Lang.ru);

  test('английская партия без русского текста', () {
    L.lang = Lang.en;
    final cyr = RegExp('[А-Яа-яЁё]');
    const keyPaths = {'w.core.name', 'w.agents[].trait', 'w.recentIdeas[]', 'w.founderTrait'};
    final botNoise = RegExp('ВОСХОД|Синтетика|риск аукнулся|Жадно|Осторожно|Рискнуть');
    final found = <String>{};
    void scan(Object? v, String path) {
      if (v is String) {
        if (cyr.hasMatch(v) && !keyPaths.contains(path) && !botNoise.hasMatch(v)) found.add('$path :: $v');
      } else if (v is Map) {
        v.forEach((k, x) => scan(x, '$path.${RegExp(r'^\d+$').hasMatch('$k') ? '#' : k}'));
      } else if (v is List) {
        for (final x in v) {
          scan(x, '$path[]');
        }
      }
    }

    for (final d in Difficulty.values) {
      for (final p in BotPersona.values) {
        final r = simulateRun(5000 + d.index * 7919 + p.index * 31, runFactory(d, withCampaign: true), persona: p);
        scan(r.world.toJson(), 'w');
        final e = resolveEnding(r.world);
        if (e != null) scan([e.def.title, e.text, ...e.epilogue], 'ending');
      }
    }
    expect(found, isEmpty, reason: found.take(20).join('\n'));
  });

  test('английские запасные события повторяют русские по устройству', () {
    final ru = jsonDecode(File('assets/content/fallback_events.json').readAsStringSync()) as List;
    final en = jsonDecode(File('assets/content/fallback_events_en.json').readAsStringSync()) as List;
    expect(en.length, ru.length);
    for (var i = 0; i < ru.length; i++) {
      final a = ru[i] as Map, b = en[i] as Map;
      expect(b['id'], a['id']);
      expect(b['era'], a['era']);
      expect([for (final c in b['choices'] as List) (c as Map)['effects']],
          [for (final c in a['choices'] as List) (c as Map)['effects']]);
      expect(RegExp('[А-Яа-яЁё]').hasMatch(jsonEncode(b)), isFalse, reason: '${b['id']}');
    }
  });
}
