import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/core_memory.dart';
import 'package:voskhod/core/sim/core_proposals.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/event_card.dart';

import 'app_smoke_test.dart' show waitFor;
import 'core_memory_test.dart' show foundWorld;

void main() {
  // Одно приложение на файл: предложение ядра, «Почему?» и финал подряд.
  testWidgets('предложение ядра: «Почему?» с фактами, выбор и финал с памятью', (
    t,
  ) async {
    t.view.physicalSize = const Size(1080, 2220);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

    // предложение созрело, но карточку выдаст сам контроллер (без сети —
    // авторскую) при запуске
    final w = foundWorld();
    for (var i = 0; i < 10 && coreProposalDue(w) == null; i++) {
      w.tick++;
    }
    expect(coreProposalDue(w), CoreProposalKind.nightRoute);
    expect(w.pending, isEmpty);
    final facts = proposalFacts(w, CoreProposalKind.nightRoute);
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(w.toJson()),
    });
    await t.runAsync(
      () => rootBundle.loadString('assets/content/fallback_events.json'),
    );
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(EventCardScreen), tries: 120);
    await t.pump(const Duration(milliseconds: 500));
    // сначала решает игрок: героиня спрашивает, закрывать ли рейс
    expect(find.text('ВАШЕ РЕШЕНИЕ'), findsOneWidget);
    expect(
      find.text('Закрыть вечерний рейс?'),
      findsWidgets,
      reason: 'карточку выдал контроллер',
    );
    final close = find.text('Закрыть вечерний рейс');
    await t.scrollUntilVisible(
      close,
      120,
      scrollable: find
          .descendant(
            of: find.byType(EventCardScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await Scrollable.ensureVisible(t.element(close), alignment: 0.5);
    await t.pump();
    await t.tap(close.hitTestable());
    // ядро возражает: карточка открывается сама, без «РЕШЕНО!» — решение
    // ещё не принято
    await waitFor(t, find.text('ЯДРО ВОЗРАЖАЕТ'), tries: 120);
    await t.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Ты хочешь закрыть вечерний рейс'), findsOneWidget);
    expect(find.text('РЕШЕНО!'), findsNothing);

    final scrollable = find
        .descendant(
          of: find.byType(EventCardScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    final why = find.byKey(const Key('core-why'));
    await t.scrollUntilVisible(why, 120, scrollable: scrollable);
    await Scrollable.ensureVisible(t.element(why), alignment: 0.5);
    await t.pump();
    await t.tap(why.hitTestable());
    await t.pump();
    expect(find.byKey(const Key('core-why-panel')), findsOneWidget);
    // ядро цитирует сохранённые факты с днём
    for (final f in facts) {
      expect(find.text(f.text), findsOneWidget);
      expect(find.text('ДЕНЬ ${f.tick}'), findsWidgets);
    }
    expect(find.textContaining('рейс нужен'), findsOneWidget);

    // настоять на своём — под свою ответственность
    final cancel = find.text('Настоять на закрытии');
    await t.scrollUntilVisible(cancel, 120, scrollable: scrollable);
    final game = GameScope.read(t.element(cancel));
    await Scrollable.ensureVisible(t.element(cancel), alignment: 0.5);
    await t.pump();
    await t.tap(cancel.hitTestable());
    await waitFor(t, find.text('ДАЛЬШЕ'), tries: 120);
    final p = coreProposalOf(game.world!, CoreProposalKind.nightRoute)!;
    expect(p.status, ProposalStatus.overruled);
    expect(game.world!.routes, isEmpty);
    await t.tap(find.text('ДАЛЬШЕ'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }

    // финал: «Чему твой ИИ научился у тебя?» — факты из памяти ядра
    game.world!.status = RunStatus.won;
    await t.runAsync(() => game.sync(refreshStory: false));
    await waitFor(t, find.byKey(const ValueKey('ending_title')), tries: 120);
    final lessons = find.byKey(const ValueKey('core_lessons'));
    await t.scrollUntilVisible(
      lessons,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('ЧЕМУ ВАШ ИИ НАУЧИЛСЯ У ВАС?'), findsOneWidget);
    final shaped = shapingMemories(game.world!);
    expect(shaped.length, inInclusiveRange(2, 3));
    for (final m in shaped) {
      expect(
        find.descendant(of: lessons, matching: find.text(m.text)),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(
        of: lessons,
        matching: find.textContaining('Ответственность теперь на тебе'),
      ),
      findsOneWidget,
    );
    await t.pumpWidget(const SizedBox());
  });
}
