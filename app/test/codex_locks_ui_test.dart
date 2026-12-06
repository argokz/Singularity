import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/codex_rules.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/codex_screen.dart';
import 'package:voskhod/ui/screens/event_card.dart';

import 'app_smoke_test.dart' show waitFor;

StoryEvent _event([String id = 'evt-codex']) => StoryEvent(
  id: id,
  title: 'Пресс-релиз',
  text: 'Журналистка просит комментарий к утечке.',
  speaker: 'Журналистка',
  artKey: 'scene_press',
  deadlineClass: DeadlineClass.normal,
  fingerprint: 'пресс-релиз утечка',
  defaultChoice: 1,
  choices: [
    Choice(label: 'Рассказать как есть', effects: {'money': -5}),
    Choice(label: 'Подсунуть фейк', effects: {'influence': 6, 'morality': -6}),
  ],
);

Future<void> openCodexCard(WidgetTester t, WorldState w) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({
    'voskhod_run_v1': jsonEncode(w.toJson()),
  });
  await t.pumpWidget(const SingularityApp(enableAudio: false));
  await waitFor(t, find.byType(EventCardScreen));
  await t.pump(const Duration(seconds: 1));
}

/// Анимации ядра идут всегда — ждём кадрами, а не pumpAndSettle.
Future<void> settleFrames(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Finder inCodexCard(Finder f) =>
    find.descendant(of: find.byType(EventCardScreen), matching: f);

Future<void> _scrollTo(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(
    f,
    150,
    scrollable: inCodexCard(find.byType(Scrollable)).first,
  );
  await t.pump();
}

WorldState codexLockedWorld([String id = 'evt-codex']) {
  final w = generateRun(seed: 5, difficulty: Difficulty.intern);
  w.pending.clear();
  w.codex[Era.startup.name] = 'open_source';
  w.hallucination = 20;
  enqueueEvent(w, _event(id));
  return w;
}

void main() {
  testWidgets(
    'закрытый вариант: значок Кодекса, отказ и нарушение с репликой ядра',
    (t) async {
      final w = codexLockedWorld();
      await openCodexCard(t, w);
      final game = GameScope.read(t.element(find.byType(EventCardScreen)));

      expect(find.byKey(const Key('codex-locked-1')), findsOneWidget);
      expect(find.byKey(const Key('codex-locked-0')), findsNothing);
      expect(find.textContaining('КОДЕКС: 🔓 ОТКРЫТЫЙ КОД'), findsOneWidget);
      expect(find.textContaining('Запрещено Кодексом: обман'), findsOneWidget);
      // по таймауту сработает свободный вариант
      expect(
        find.textContaining('Если срок истечёт: Рассказать как есть'),
        findsNothing,
        reason: 'в «Сессии» строки о сроке нет',
      );
      expect(codexDefaultChoice(game.world!, _event()), 0);

      final breakBtn = find.text('Нарушить Кодекс');
      await _scrollTo(t, breakBtn);
      await t.tap(breakBtn.hitTestable());
      await settleFrames(t);
      expect(find.text('Нарушить Кодекс?'), findsOneWidget);
      expect(find.textContaining('🛡 −8'), findsOneWidget);
      // передумали — ничего не изменилось
      await t.tap(find.text('Не нарушать'));
      await settleFrames(t);
      expect(game.world!.codexBreaks, isEmpty);
      expect(game.world!.pending.any((p) => p.event.id == 'evt-codex'), isTrue);

      await t.tap(breakBtn.hitTestable());
      await settleFrames(t);
      await t.tap(find.byKey(const Key('codex-break-confirm')));
      await waitFor(t, find.text('РЕШЕНО!'));
      expect(find.text('КОДЕКС НАРУШЕН'), findsOneWidget);
      expect(find.text(game.lastCodexReaction!), findsOneWidget);
      expect(game.world!.codexBreaks, {'open_source': 1});
      expect(
        game.world!.pending.any((p) => p.event.id == 'evt-codex'),
        isFalse,
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('панель Кодекса: пауза и зачёркнутая директива', (t) async {
    final w = generateRun(seed: 5, difficulty: Difficulty.engineer)
      ..era = Era.corporation;
    w.codex[Era.startup.name] = 'open_source';
    w.codex[Era.corporation.name] = 'ghost';
    w.codexBreaks['open_source'] = 1;
    w.codexBrokenAt['open_source'] = w.tick - 5;
    w.codexBreaks['ghost'] = 2;
    w.codexBrokenAt['ghost'] = w.tick;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: CodexPanel(w: w)),
        ),
      ),
    );
    expect(
      find.text('Нарушена: сильная сторона вернётся через 15 дн.'),
      findsOneWidget,
    );
    final ghost = find.byKey(const Key('codex-status-ghost'));
    expect(t.widget<Text>(ghost).data, contains('навсегда'));
    final title = t.widget<Text>(find.text('Тихий протокол'));
    expect(title.style!.decoration, TextDecoration.lineThrough);
    expect(
      t.widget<Text>(find.text('Открытый код')).style!.decoration,
      isNot(TextDecoration.lineThrough),
    );
    expect(t.takeException(), isNull);
  });
}
