import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/ui/manga.dart';

void main() {
  testWidgets('ListTile в MangaPanel: без FlutterError про скрытый фон', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MangaPanel(
            child: ListTile(title: const Text('Строка списка'), onTap: () {}),
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    // всплеск касания рисуется на «бумаге» панели
    await t.tap(find.text('Строка списка'));
    await t.pump(const Duration(milliseconds: 100));
    expect(t.takeException(), isNull);
  });

  test('keepIconsWithWords: значок держится за слово, перенос — между словами', () {
    expect(
      keepIconsWithWords('💰 деньги сразу, 🛡️ маскировка'),
      '💰\u00A0деньги сразу, 🛡️\u00A0маскировка',
    );
    expect(keepIconsWithWords('без значков тут'), 'без значков тут');
    expect(keepIconsWithWords('след 👁'), 'след 👁');
  });

  group('describeEffects: значок и число одного эффекта не разрываются', () {
    const effects = {
      'morality': 4.0,
      'tech_level': 3.0,
      'public_trust_ai': -2.0,
      'money': 120.0,
      'suspicion': 8.0,
    };

    test('внутри короткого эффекта только неразрывные пробелы, знак склеен с числом', () {
      final text = describeEffects(effects, era: Era.garage);
      final tokens = text.split('   ');
      expect(tokens, hasLength(effects.length));
      for (final token in tokens.where((t) => !t.contains('доверие'))) {
        expect(token, isNot(contains(' ')), reason: token);
        expect(token, contains(' '), reason: token);
      }
      expect(tokens, contains('☯ доброта +⁠4'));
      expect(tokens, contains('🔬 технологии +⁠3'));
      // длинный эффект может переноситься между словами, но не у значка и числа
      expect(tokens, contains('🤝 доверие к ИИ −⁠2'));
    });

    testWidgets('крупный шрифт: длинный эффект не оставляет цифру одну', (t) async {
      final text = describeEffects({'public_trust_ai': 4.0}, era: Era.garage);
      final painter = TextPainter(
        text: TextSpan(text: text, style: const TextStyle(fontSize: 36)),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 260); // как карточка итога при шрифте ×2
      addTearDown(painter.dispose);
      final lines = <String>[];
      var offset = 0;
      while (offset < text.length) {
        final range = painter.getLineBoundary(TextPosition(offset: offset));
        if (range.end <= offset) break;
        lines.add(text.substring(range.start, range.end).trim());
        offset = range.end;
        while (offset < text.length && text[offset] == ' ') {
          offset++;
        }
      }
      expect(lines.length, greaterThan(1), reason: 'строка правда переносится');
      for (final line in lines) {
        expect(line, isNot(matches(RegExp('^[+−⁠\\d]'))), reason: line);
        expect(line, isNot(matches(RegExp(r'[+−]$'))), reason: line);
      }
    });

    testWidgets('в узкой колонке число не уходит на отдельную строку', (
      t,
    ) async {
      final text = describeEffects(effects, era: Era.garage);
      final painter = TextPainter(
        text: TextSpan(text: text, style: const TextStyle(fontSize: 10)),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 200); // каждый эффект влезает, два — нет
      addTearDown(painter.dispose);
      final lines = <String>[];
      var offset = 0;
      while (offset < text.length) {
        final range = painter.getLineBoundary(TextPosition(offset: offset));
        if (range.end <= offset) break;
        lines.add(text.substring(range.start, range.end).trim());
        offset = range.end;
        // пропустить пробелы-разделители между строками
        while (offset < text.length && text[offset] == ' ') {
          offset++;
        }
      }
      expect(lines.length, greaterThan(1), reason: 'колонка правда узкая');
      for (final line in lines) {
        expect(line, isNot(matches(RegExp(r'^[+−]'))), reason: line);
        expect(
          line,
          isNot(matches(RegExp(r'^(доброта|технологии)'))),
          reason: line,
        );
      }
    });
  });
}
