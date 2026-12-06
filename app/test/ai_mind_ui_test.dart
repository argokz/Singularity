import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/ai_lines.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  testWidgets('карточка: реплика ядра, его идея и замыленный вариант', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = generateRun(seed: 5, difficulty: Difficulty.intern);
    w.pending.clear();
    w.era = Era.startup;
    w.codex['startup'] = 'ghost';
    w.hallucination = 80;
    final e = StoryEvent(
      id: 'evt-ui-mind',
      title: 'Голуби у окна',
      text: 'Голуби стучат в окно офиса и требуют пароль от вайфая.',
      speaker: 'Голубь Пётр',
      artKey: 'scene_office',
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'голуби просят вайфай',
      defaultChoice: 0,
      choices: [
        Choice(label: 'Сказать пароль', effects: {'morality': 2}),
        Choice(label: 'Поставить пугало', effects: {'suspicion': 1}),
        Choice(label: 'Продать им тариф', effects: {'money': 10}),
      ],
    );
    enqueueEvent(w, e);
    final bored = aiBoredChoiceIndex(w, e)!;
    final idea = aiOwnChoice(w, e).choice.label;
    final comment = aiCommentFor(w, e)!;
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(w.toJson()),
    });

    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text(comment));
    await t.pump(const Duration(milliseconds: 500));

    expect(find.text(comment), findsOneWidget);
    final list = find.byType(Scrollable).last;
    final boredTile = find.text(aiBoredLabel);
    await t.scrollUntilVisible(boredTile, 150, scrollable: list);
    await t.pump();
    expect(boredTile, findsOneWidget);
    expect(find.text(e.choices[bored].label), findsOneWidget);
    final game = GameScope.read(t.element(boredTile));

    // замыленный вариант не уходит в решение
    await t.tap(boredTile.hitTestable());
    await t.pump();
    expect(game.world!.pending.any((p) => p.event.id == e.id), isTrue);

    final ideaButton = find.text(idea);
    await t.scrollUntilVisible(ideaButton, 150, scrollable: list);
    await t.pump();
    expect(find.text('ИДЕЯ ЯДРА ${w.core.name}'), findsOneWidget);
    await t.tap(ideaButton.hitTestable());
    await waitFor(t, find.text('РЕШЕНО!'));
    expect(game.world!.pending.any((p) => p.event.id == e.id), isFalse);
    await t.pumpWidget(const SizedBox());
  });
}
