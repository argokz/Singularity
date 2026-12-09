import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/deadline_cards.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';

import 'app_smoke_test.dart' show waitFor;

/// Сохранённая «Сессия»: агент в пути ещё два дня.
WorldState _saved() {
  final w = generateRun(seed: 61, difficulty: Difficulty.engineer);
  w.pending.clear();
  w.tick = 5;
  w.agents.add(
    Agent(
      id: 'a_test',
      name: 'Мирон',
      cls: AgentClass.hacker,
      status: AgentStatus.mission,
      mission: Mission(
        type: MissionType.campaign,
        regionId: w.regions.first.id,
        startTick: 4,
        endTick: 7,
        successChance: 0.5,
      ),
    ),
  );
  return w;
}

Future<void> _frames(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('партия из сохранения открывается на паузе и с одной строкой «где вы»', () async {
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(_saved().toJson())});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    final w = game.world!;
    expect(game.paused, isTrue);
    expect(game.pauseReason, 'resume');
    expect(game.resumeNote, resumeLine(w));
    expect(game.resumeNote, contains('Мирон в пути ещё два дня.'));
    expect(game.resumeNote, startsWith('До конца главы'));
    // часы сессии не идут сами
    await _frames(700);
    expect(w.tick, 5);
    expect(game.paused, isTrue);
    // игрок нажал ▶ — строка больше не нужна, время пошло
    game.setSpeed(1);
    expect(game.resumeNote, isNull);
    expect(game.paused, isFalse);
  });

  test('после фона «Сессия» стоит на паузе; строка — только после долгого перерыва', () async {
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(_saved().toJson())});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    var now = DateTime(2026, 12, 7, 12);
    game.clock = () => now;
    game.setSpeed(2);
    expect(game.resumeNote, isNull);

    // короткий взгляд на уведомление: пауза есть, напоминания нет
    await game.onPaused();
    expect(game.paused, isTrue);
    expect(game.pauseReason, 'resume');
    now = now.add(const Duration(seconds: 30));
    await game.onResumed();
    expect(game.paused, isTrue);
    expect(game.resumeNote, isNull);
    final tick = game.world!.tick;
    await _frames(600);
    expect(game.world!.tick, tick, reason: 'часы не идут после возвращения');

    // ▶ — та же скорость, что была до фона
    game.togglePause();
    expect(game.speed, 2);

    // долгий перерыв: снова пауза и строка о том, где вы остановились
    await game.onPaused();
    now = now.add(GameController.resumeNoteAfter);
    await game.onResumed();
    expect(game.paused, isTrue);
    expect(game.resumeNote, resumeLine(game.world!));
    game.dismissResumeNote();
    expect(game.resumeNote, isNull);
    expect(game.paused, isTrue, reason: 'закрыть строку — не значит запустить часы');
  });

  test('решение после возвращения не запускает часы само: ждём ▶', () async {
    final saved = _saved()..res.money = 400;
    saved.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: saved.tick + 3);
    expect(deliverDeadlineCard(saved), isTrue);
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(saved.toJson())});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    // кадр сессии отдаёт паузу ждущему решению
    await _frames(600);
    expect(game.pauseReason, 'event');
    final w = game.world!;
    await game.decide(w.pending.single.event.id, 2);
    expect(w.pending, isEmpty);
    expect(game.resumeNote, resumeLine(w), reason: 'строка пересчитана после решения');
    expect(game.paused, isTrue);
    expect(game.pauseReason, 'resume');
    await _frames(600);
    expect(w.tick, 5, reason: 'часы стоят до ▶');
    game.togglePause();
    expect(game.paused, isFalse);
  });

  test('после решения строка «с возвращением» не зовёт к решённой карточке', () async {
    final saved = generateRun(seed: 61, difficulty: Difficulty.engineer)
      ..pending.clear()
      ..tick = 5
      ..res.money = 400;
    saved.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: saved.tick + 3);
    expect(deliverDeadlineCard(saved), isTrue);
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(saved.toJson())});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    final w = game.world!;
    final title = w.pending.single.event.title;
    expect(game.resumeNote, contains('Ждёт решения: «$title»'));
    await game.decide(w.pending.single.event.id, 2);
    expect(w.pending, isEmpty);
    expect(game.resumeNote, isNotNull);
    expect(game.resumeNote, isNot(contains('Ждёт решения')));
  });

  test('строка «с возвращением» следует за миром, а не за моментом возвращения', () async {
    final saved = generateRun(seed: 61, difficulty: Difficulty.engineer)
      ..pending.clear()
      ..tick = 5
      ..res.money = 400;
    saved.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: saved.tick + 3);
    expect(deliverDeadlineCard(saved), isTrue);
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(saved.toJson())});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    final w = game.world!;
    expect(game.resumeNote, contains('Ждёт решения'));
    // карточка ушла не через решение (истекла, разыграна на другом экране)
    w.pending.clear();
    expect(game.resumeNote, isNotNull);
    expect(game.resumeNote, isNot(contains('Ждёт решения')));
    game.dismissResumeNote();
    expect(game.resumeNote, isNull);
  });

  test('ручная пауза переживает фон без подмены', () async {
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(_saved().toJson())});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    game.setSpeed(1);
    game.setSpeed(0);
    await game.onPaused();
    await game.onResumed();
    expect(game.pauseReason, 'user');
  });

  test('контроллер превращает срок главы в карточку решения, а не в тихий таймер', () async {
    final saved = _saved();
    saved.goal = EraGoal(
      templateId: saved.goal.templateId,
      startTick: 0,
      deadlineTick: saved.tick + deadlineCardLead,
      param: saved.goal.param,
    );
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(saved.toJson())});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    await game.sync();
    final w = game.world!;
    final card = w.pending.singleWhere((p) => isDeadlineCard(p.event.id)).event;
    expect(card.id, goalDeadlineId(w));
    final deadline = w.goal.deadlineTick;
    await game.decide(card.id, 0);
    expect(w.goal.deadlineTick, deadline + goalExtensionDays);
    expect(w.pending.where((p) => isDeadlineCard(p.event.id)), isEmpty);
    await game.sync();
    expect(w.pending.where((p) => isDeadlineCard(p.event.id)), isEmpty, reason: 'один раз');
    expect(game.saves.loadRun()!.goal.deadlineTick, deadline + goalExtensionDays);
  });

  testWidgets('экран партии показывает строку и прячет её по ▶', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(_saved().toJson())});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    final banner = find.byKey(const Key('resume-note'));
    await waitFor(t, banner);
    expect(find.descendant(of: banner, matching: find.textContaining('Мирон в пути ещё два дня.')),
        findsOneWidget);
    expect(find.text('пауза · нажмите ▶'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Пауза'));
    await t.pump();
    expect(banner, findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('карточка срока на экране: цена, что получаете, решение', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final saved = _saved()..res.money = 400;
    saved.goal = EraGoal(
      templateId: 'garage_money',
      startTick: 0,
      deadlineTick: saved.tick + 3,
    );
    expect(deliverDeadlineCard(saved), isTrue);
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(saved.toJson())});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('СРОК БЛИЗКО'));
    final game = GameScope.read(t.element(find.text('СРОК БЛИЗКО')));
    expect(game.pauseReason, isIn(['resume', 'event']));
    expect(find.textContaining('До конца главы 3 дня'), findsOneWidget);
    final gets = find.text('Получаете: срок главы +5 дней (один раз за главу)');
    await t.scrollUntilVisible(gets, 120, scrollable: find.byType(Scrollable).first);
    expect(gets, findsOneWidget);
    final extend = find.text('Попросить отсрочку на 5 дней');
    await t.scrollUntilVisible(extend, -60, scrollable: find.byType(Scrollable).first);
    final deadline = game.world!.goal.deadlineTick;
    await t.tap(extend.hitTestable());
    await waitFor(t, find.text('РЕШЕНО!'));
    expect(game.world!.goal.deadlineTick, deadline + 5);
    expect(game.paused, isTrue, reason: 'партия открыта заново: часы ждут ▶');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('360dp и крупный шрифт: строка и карточка срока без переполнения', (t) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final saved = _saved()..res.money = 400;
    saved.goal = EraGoal(templateId: 'garage_money', startTick: 0, deadlineTick: saved.tick + 3);
    expect(deliverDeadlineCard(saved), isTrue);
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(saved.toJson())});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('СРОК БЛИЗКО'));
    final game = GameScope.read(t.element(find.text('СРОК БЛИЗКО')));
    final admit = find.text('Честно признать: можем не успеть');
    await t.scrollUntilVisible(admit, 120, scrollable: find.byType(Scrollable).first);
    expect(admit, findsOneWidget);
    await Scrollable.ensureVisible(t.element(admit), alignment: 0.5);
    await t.pump();
    await t.tap(admit.hitTestable());
    await waitFor(t, find.text('РЕШЕНО!'));
    expect(t.takeException(), isNull);
    expect(game.paused, isTrue);
    await t.pumpWidget(const SizedBox());
  });
}
