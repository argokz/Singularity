import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/schedule.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/services/save_service.dart' show RunRecord;

StoryEvent _event(String id) => StoryEvent(
      id: id,
      title: 'Карточка $id',
      text: 'Соседский кот принёс флешку.',
      speaker: 'Кот',
      artKey: 'scene_generic',
      deadlineClass: DeadlineClass.normal,
      fingerprint: 'кот $id',
      defaultChoice: 0,
      choices: [
        Choice(label: 'Помочь', effects: {'morality': 2}),
        Choice(label: 'Скопировать', effects: {'suspicion': 2}),
      ],
    );

WorldState _world(int seed) {
  final w = generateRun(seed: seed, difficulty: Difficulty.engineer);
  w.pending.clear();
  w.hallucination = 60; // у ядра есть свои идеи
  return w;
}

WorldState _roundTrip(WorldState w) =>
    WorldState.fromJson(jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>);

/// Карточки идут одна за другой: идея показана, игрок выбирает [pick].
List<String> _play(WorldState w, int n, {int Function(int i)? pick}) {
  final shown = <String>[];
  for (var i = 0; i < n; i++) {
    final e = _event('card$i');
    enqueueEvent(w, e);
    shown.add(aiOwnChoice(w, e).choice.label);
    resolveDecision(w, e.id, pick?.call(i) ?? 0);
  }
  return shown;
}

/// Старое сохранение: у карточек в очереди нет сохранённой идеи.
WorldState _withoutStoredIdeas(WorldState w) {
  final json = jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>;
  for (final p in json['pending'] as List) {
    (p as Map).remove('idea');
  }
  return WorldState.fromJson(json);
}

/// Очередь «A, затем B», где правило выбора идеи для B зависит от A и от
/// памяти идей: память полна, и самая старая её идея — та, с которой хеш
/// начинает поиск для B. Когда A уйдёт по таймауту, память сдвинется и
/// правило отдало бы B именно эту идею.
({StoryEvent a, StoryEvent b, String natural}) _fragileQueue(WorldState w) {
  final a = _event('early'), b = _event('open');
  // B вне очереди и с пустой памятью: идея, с которой начинается поиск
  w.recentIdeas.clear();
  final natural = aiOwnChoice(w, b).idea.label;
  w.recentIdeas
    ..add(natural)
    ..addAll(aiIdeas.map((i) => i.label).where((l) => l != natural).take(aiIdeaMemory - 1));
  enqueueEvent(w, a);
  enqueueEvent(w, b);
  return (a: a, b: b, natural: natural);
}

void main() {
  _ideasByEra();

  TestWidgetsFlutterBinding.ensureInitialized();

  test('идея ядра не повторяется на ближайших карточках', () {
    for (final seed in [1, 7, 11, 42, 2024]) {
      final shown = _play(_world(seed), 60, pick: (i) => i.isEven ? 0 : 2);
      for (var i = 0; i < shown.length; i++) {
        final window = shown.sublist((i - aiIdeaMemory).clamp(0, i), i);
        expect(window, isNot(contains(shown[i])), reason: 'seed $seed, карточка $i');
      }
    }
  });

  test('показанная и выбранная идея — одна и та же', () {
    final w = _world(3);
    _play(w, 4);
    final e = _event('own');
    enqueueEvent(w, e);
    final shown = aiOwnChoice(w, e);
    resolveDecision(w, e.id, aiOwnChoiceIndex(e));
    expect(w.log.last.text, contains(shown.choice.label));
    expect(w.recentIdeas.last, shown.idea.label);
  });

  test('две карточки в очереди получают разные идеи', () {
    final w = _world(5);
    for (var i = 0; i < 40; i++) {
      final a = _event('a$i'), b = _event('b$i');
      enqueueEvent(w, a);
      enqueueEvent(w, b);
      expect(aiOwnChoice(w, a).idea.label, isNot(aiOwnChoice(w, b).idea.label));
      resolveDecision(w, a.id, 0);
      resolveDecision(w, b.id, 1);
    }
  });

  test('без идей у ядра память не заполняется', () {
    final w = _world(9)..hallucination = 10;
    _play(w, 5);
    expect(w.recentIdeas, isEmpty);
  });

  test('детерминизм для бота: одинаковые партии дают одинаковые идеи', () {
    expect(_play(_world(13), 30), _play(_world(13), 30));
    final w = _world(17);
    _play(w, 7);
    expect(w.recentIdeas.length, aiIdeaMemory);
    // сохранение переносит память идей; ожидание бота совпадает с показом
    final back = _roundTrip(w);
    expect(back.recentIdeas, w.recentIdeas);
    final e = _event('next');
    expect(aiOwnChoice(back, e).choice.label, aiOwnChoice(w, e).choice.label);
    expect(aiIdeaExpectedEffects(back, e), aiIdeaExpectedEffects(w, e));
  });

  test('старое сохранение без памяти идей загружается с пустой памятью', () {
    final json = _world(19).toJson()..remove('recentIdeas');
    final w = WorldState.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
    expect(w.recentIdeas, isEmpty);
    // неизвестные подписи (идею переименовали) просто не мешают выбору
    w.recentIdeas.add('Идея, которой больше нет');
    expect(aiIdeas.map((i) => i.label), contains(aiOwnChoice(w, _event('x')).choice.label));
  });

  group('идея зафиксирована на карточке', () {
    test('ранняя карточка истекла по таймауту — показанная идея и применённая совпадают', () {
      final w = _world(23);
      final q = _fragileQueue(w);
      final shown = aiOwnChoice(w, q.b);
      expect(shown.idea.label, isNot(q.natural));

      // как в syncWorld: ранняя карточка истекает до того, как выбор применён
      resolveDecision(w, q.a.id, 0, timedOut: true);
      expect(w.recentIdeas, isNot(contains(q.natural)));
      // по правилу «с нуля» идея у B уже была бы другой...
      expect(aiOwnChoice(_withoutStoredIdeas(w), q.b).idea.label, q.natural);
      // ...но карточка помнит свою
      expect(aiOwnChoice(w, q.b).idea.label, shown.idea.label);
      expect(aiIdeaExpectedEffects(w, q.b), isNotEmpty);

      resolveDecision(w, q.b.id, aiOwnChoiceIndex(q.b));
      expect(w.log.last.text, contains(shown.choice.label));
      expect(w.recentIdeas.last, shown.idea.label);
    });

    test('контроллер: таймаут внутри decide не подменяет выбранную идею', () async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create(enableAudio: false);
      addTearDown(game.dispose);
      await game.setSchedule(const PlaySchedule([
        PlayWindow(weekdays: {1, 2, 3, 4, 5, 6, 7}, startMinute: 0, endMinute: 24 * 60),
      ]));
      // «Живой мир» открыт после первой победы
      game.profile.history.add(const RunRecord(
        seed: 0,
        difficulty: Difficulty.engineer,
        status: RunStatus.won,
        reason: LossReason.none,
        era: Era.singularity,
        ticks: 300,
        ending: 'technocrat',
        finishedAtMs: 0,
      ));
      await game.startRun(Difficulty.engineer, 'Тест', mode: GameMode.live);
      final w = game.world!
        ..pending.clear()
        ..hallucination = 60;
      final q = _fragileQueue(w);
      final shown = aiOwnChoice(w, q.b);
      expect(shown.idea.label, isNot(q.natural));
      // A истечёт в _advance() прямо перед фиксацией выбора по B
      w.pending.first.minutesLeft = 0.01;
      w.lastSyncMs = DateTime.now().subtract(const Duration(seconds: 5)).millisecondsSinceEpoch;

      expect(await game.decide(q.b.id, aiOwnChoiceIndex(q.b)), isNotNull);
      expect(w.pending, isEmpty);
      expect(w.log.any((l) => l.text.contains('Вы не успели решить «${q.a.title}»')), isTrue);
      expect(w.log.last.text, contains(shown.choice.label));
      expect(w.recentIdeas.last, shown.idea.label);
    });

    test('идея карточки переживает сохранение и загрузку', () {
      final w = _world(29);
      final q = _fragileQueue(w);
      final shown = aiOwnChoice(w, q.b).idea.label;
      final json = jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>;
      expect((json['pending'] as List).map((p) => (p as Map)['idea']),
          [aiOwnChoice(w, q.a).idea.label, shown]);

      final back = _roundTrip(w);
      expect(back.pending.map((p) => p.idea), w.pending.map((p) => p.idea));
      // после загрузки память идей сдвинулась — карточка всё равно своя
      resolveDecision(back, q.a.id, 0, timedOut: true);
      expect(aiOwnChoice(back, q.b).idea.label, shown);
      resolveDecision(back, q.b.id, aiOwnChoiceIndex(q.b));
      expect(back.log.last.text, contains(shown));
    });

    test('старое сохранение без идеи: выбирается по правилу один раз и сохраняется', () {
      final w = _world(31);
      final q = _fragileQueue(w);
      final expected = w.pending.map((p) => p.idea).toList();
      final old = _withoutStoredIdeas(w);
      expect(old.pending.map((p) => p.idea), everyElement(isNull));

      // первый показ считает идею по текущему правилу — ту же, что и раньше
      final shown = aiOwnChoice(old, q.b).idea.label;
      expect(shown, expected[1]);
      expect(old.pending.map((p) => p.idea), expected);
      // дальше идея хранится и в следующем сохранении
      expect(_roundTrip(old).pending.map((p) => p.idea), expected);
      resolveDecision(old, q.a.id, 0, timedOut: true);
      expect(aiOwnChoice(old, q.b).idea.label, shown);

      // подпись из сохранения больше не существует — выбирается заново и запоминается
      final renamed = _withoutStoredIdeas(w)..pending.last.idea = 'Идея, которой больше нет';
      final fresh = aiOwnChoice(renamed, q.b).idea.label;
      expect(aiIdeas.map((i) => i.label), contains(fresh));
      expect(renamed.pending.last.idea, fresh);
    });
  });
}

void _ideasByEra() {
  group('идеи ядра по эпохам', () {
    test('в каждой эпохе есть из чего выбрать больше, чем помнит ядро', () {
      for (final era in Era.values) {
        final pool = aiIdeas.where((i) => i.eras.contains(era)).length;
        expect(pool, greaterThan(aiIdeaMemory), reason: era.name);
      }
    });

    test('«Сингулярность» не предлагает шуток «Гаража», «Гараж» — саммитов', () {
      final garageOnly = aiIdeas.where((i) => !i.eras.contains(Era.singularity)).map((i) => i.label).toSet();
      final lateOnly = aiIdeas.where((i) => !i.eras.contains(Era.garage)).map((i) => i.label).toSet();
      for (var n = 0; n < 40; n++) {
        final late = _world(100 + n)..era = Era.singularity;
        expect(garageOnly, isNot(contains(aiOwnChoice(late, _event('s$n')).choice.label)));
        final early = _world(100 + n);
        expect(lateOnly, isNot(contains(aiOwnChoice(early, _event('g$n')).choice.label)));
      }
    });
  });
}
