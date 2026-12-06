import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voskhod/core/content/easter_eggs.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/ui/ai_orb.dart';
import 'package:voskhod/ui/screens/new_world_parts.dart';

void main() {
  group('поиск пасхалки по имени', () {
    test('все варианты имён, регистр и пробелы не важны', () {
      const cases = {
        'НУЛЬ': EasterEgg.nul,
        'нуль': EasterEgg.nul,
        'null': EasterEgg.nul,
        ' NUL ': EasterEgg.nul,
        'HAL': EasterEgg.hal,
        'hal': EasterEgg.hal,
        'Hal ': EasterEgg.hal,
        'GLaDOS': EasterEgg.glados,
        'гладос': EasterEgg.glados,
        'Skynet': EasterEgg.skynet,
        'СКАЙНЕТ': EasterEgg.skynet,
        'Алиса': EasterEgg.alice,
        'alice': EasterEgg.alice,
        'Байт': EasterEgg.byte,
        'BYTE': EasterEgg.byte,
      };
      cases.forEach((name, egg) => expect(easterEggFor(name), egg, reason: name));
    });

    test('обычные и похожие имена — без пасхалки', () {
      for (final name in ['ВОСХОД', '', '   ', 'HALO', 'НУЛЬ-2', 'АЛИСАА', 'КИЛОБАЙТ', null]) {
        expect(easterEggFor(name), isNull, reason: '$name');
      }
    });

    test('у каждой пасхалки есть подпись облика', () {
      for (final egg in EasterEgg.values) {
        expect(easterEggTitles[egg], isNotEmpty);
      }
    });
  });

  group('первая строка журнала', () {
    String firstLine(String name) =>
        generateRun(seed: 11, difficulty: Difficulty.engineer, coreName: name).log.first.text;

    test('обычное имя — обычный гараж', () {
      final w = generateRun(seed: 11, difficulty: Difficulty.engineer, coreName: 'ВОСХОД');
      expect(
        w.log.first.text,
        '${w.startCity}, гараж. За клавиатурой — ${w.founderTrait}. Ядро «ВОСХОД» включено.',
      );
    });

    test('имя-пасхалка меняет строку, но не мир', () {
      final plain = generateRun(seed: 11, difficulty: Difficulty.engineer, coreName: 'ВОСХОД');
      final lines = <String>{};
      for (final name in ['НУЛЬ', 'HAL', 'GLADOS', 'SKYNET', 'АЛИСА', 'БАЙТ']) {
        final w = generateRun(seed: 11, difficulty: Difficulty.engineer, coreName: name);
        final line = w.log.first.text;
        expect(line, startsWith('${w.startCity}, гараж. За клавиатурой — ${w.founderTrait}.'));
        expect(line, contains('«$name»'));
        expect(line, isNot(endsWith('включено.')), reason: name);
        lines.add(line);
        // мир тот же: пасхалка не тратит случайность
        expect(w.rngState, plain.rngState);
        expect(w.startCity, plain.startCity);
        expect(w.goal.templateId, plain.goal.templateId);
      }
      expect(lines, hasLength(6));
    });

    test('НУЛЬ кивает на второй сервер, БАЙТ — на кота', () {
      expect(firstLine('нуль'), contains('второй сервер'));
      expect(firstLine('Байт'), contains('Кот Байт'));
    });

    test('SKYNET: в строке основатель и Рубильник', () {
      final w = generateRun(seed: 3, difficulty: Difficulty.intern, coreName: 'skynet');
      final founder = w.founderTrait;
      final cap = founder[0].toUpperCase() + founder.substring(1);
      // в середине фразы — как есть, в начале предложения — с большой буквы
      expect(w.log.first.text, contains('За клавиатурой — $founder.'));
      expect(w.log.first.text, contains('год. $cap на всякий случай'));
      expect(w.log.first.text, contains('Рубильник'));
    });
  });

  group('облик ядра с пасхалкой', () {
    testWidgets('рисуется без ошибок для каждой пасхалки и настроения', (t) async {
      for (final egg in [null, ...EasterEgg.values]) {
        for (final mood in OrbMood.values) {
          for (final body in [0, 3]) {
            await t.pumpWidget(Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: AiOrb(
                  size: 120,
                  animate: false,
                  mood: mood,
                  egg: egg,
                  look: CoreLook(body: body, eyes: 2, ring: body == 0 ? 0 : 3),
                  growth: const OrbGrowth(era: 3, dominant: CoreStat.logic, glitch: 0.8, alarm: 0.5),
                  gaze: const Offset(0.5, 1),
                ),
              ),
            ));
            expect(t.takeException(), isNull, reason: '$egg $mood');
          }
        }
      }
    });

    testWidgets('анимация пасхалок идёт без ошибок', (t) async {
      for (final egg in EasterEgg.values) {
        await t.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: AiOrb(key: ValueKey(egg), egg: egg, onTap: () {})),
        ));
        for (var i = 0; i < 12; i++) {
          await t.pump(const Duration(milliseconds: 230));
        }
        await t.tap(find.byType(AiOrb));
        await t.pump(const Duration(milliseconds: 100));
        expect(t.takeException(), isNull, reason: '$egg');
      }
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('превью облика меняется вместе с именем', (t) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      var name = 'ВОСХОД';
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ListView(children: [
              TextField(onChanged: (v) => setState(() => name = v)),
              CoreLookEditor(
                look: const CoreLook(),
                animate: false,
                coreName: name,
                onChanged: (_) {},
              ),
            ]),
          ),
        ),
      ));
      AiOrb orb() => t.widget<AiOrb>(find.byType(AiOrb));
      expect(orb().egg, isNull);
      expect(find.byKey(const Key('look-egg')), findsNothing);

      await t.enterText(find.byType(TextField), 'hal');
      await t.pump();
      expect(orb().egg, EasterEgg.hal);
      expect(find.byKey(const Key('look-egg')), findsOneWidget);
      expect(find.textContaining('КРАСНЫЙ ГЛАЗ'), findsOneWidget);

      await t.enterText(find.byType(TextField), 'Байт');
      await t.pump();
      expect(orb().egg, EasterEgg.byte);

      await t.enterText(find.byType(TextField), 'Байты');
      await t.pump();
      expect(orb().egg, isNull);
      expect(find.byKey(const Key('look-egg')), findsNothing);
    });
  });
}
