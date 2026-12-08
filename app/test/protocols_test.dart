import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/legacy.dart';
import 'package:voskhod/core/content/protocols.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/services/save_service.dart';
import 'package:voskhod/ui/screens/difficulty_screen.dart';

RunRecord record(Difficulty d, {bool won = true, int protocol = 0, bool daily = false}) => RunRecord(
      seed: 1,
      difficulty: d,
      status: won ? RunStatus.won : RunStatus.lost,
      reason: won ? LossReason.none : LossReason.eraFailed,
      era: Era.singularity,
      ticks: 200,
      ending: '',
      finishedAtMs: 0,
      protocol: protocol,
      daily: daily,
    );

ProtocolRun pr(Difficulty d, {bool won = true, int protocol = 0, bool daily = false}) =>
    (difficulty: d, won: won, protocol: protocol, daily: daily);

/// Тот же мир, но на другой ступени (правила читаются из w.protocol).
WorldState withProtocol(WorldState w, int protocol) =>
    WorldState.fromJson(w.toJson()..['protocol'] = protocol);

void main() {
  test('десять ступеней, у каждой правило и запись НУЛЯ', () {
    expect(protocolRules, hasLength(maxProtocol));
    for (var i = 0; i < maxProtocol; i++) {
      final r = protocolRules[i];
      expect(r.level, i + 1);
      expect(r.title, isNotEmpty);
      expect(r.text, isNotEmpty);
      expect(r.record, startsWith('НУЛЬ:'));
    }
    expect(protocolRulesUpTo(0), isEmpty);
    expect(protocolRulesUpTo(4).map((r) => r.level), [1, 2, 3, 4]);
  });

  test('ступени открываются по одной: сначала победа на «Сингулярности»', () {
    expect(protocolUnlocked(const []), 0);
    expect(protocolUnlocked([pr(Difficulty.architect)]), 0);
    expect(protocolUnlocked([pr(Difficulty.singularity, won: false)]), 0);
    expect(protocolUnlocked([pr(Difficulty.singularity, daily: true)]), 0, reason: '«Мир дня» не считается');
    expect(protocolUnlocked([pr(Difficulty.singularity)]), 1);
    expect(protocolUnlocked([pr(Difficulty.singularity), pr(Difficulty.singularity, protocol: 1)]), 2);
    expect(protocolUnlocked([pr(Difficulty.singularity), pr(Difficulty.singularity, protocol: 3, won: false)]), 1);
    expect(protocolUnlocked([pr(Difficulty.singularity), pr(Difficulty.singularity, protocol: 10)]), maxProtocol);
    expect(protocolsWon([pr(Difficulty.singularity, protocol: 2), pr(Difficulty.singularity, protocol: 5)]), 5);
  });

  test('ступень сохраняется в мире и в летописи', () {
    final w = generateRun(seed: 7, difficulty: Difficulty.singularity, protocol: 6);
    expect(WorldState.fromJson(w.toJson()).protocol, 6);
    expect(WorldState.fromJson(generateRun(seed: 7, difficulty: Difficulty.engineer).toJson()).protocol, 0);
    final r = RunRecord.fromJson(record(Difficulty.singularity, protocol: 4).toJson());
    expect(r.protocol, 4);
    expect(RunRecord.fromJson(record(Difficulty.engineer).toJson()).protocol, 0);
    expect(runLevelTitle(Difficulty.singularity, 3), 'Сингулярность · Протокол 3');
    expect(runLevelTitle(Difficulty.engineer, 0), 'Инженер');
  });

  test('старт мира: лишний соперник, меньше маскировки, шумнее модель', () {
    final base = generateRun(seed: 11, difficulty: Difficulty.singularity);
    final p3 = generateRun(seed: 11, difficulty: Difficulty.singularity, protocol: 3);
    final p10 = generateRun(seed: 11, difficulty: Difficulty.singularity, protocol: 10);
    expect(p3.rivals, hasLength(base.rivals.length));
    expect(p10.rivals, hasLength(base.rivals.length + 1));
    // черновик НУЛЯ приходит позже остальных
    expect(p10.rivals.last.activeFrom, greaterThan(p10.rivals[p10.rivals.length - 2].activeFrom));
    expect(p10.hallucination, 35);
    expect(base.hallucination, 30);
    // маскировка ниже на 10 при том же основателе
    final p4 = generateRun(seed: 11, difficulty: Difficulty.singularity, protocol: 4);
    final p5 = generateRun(seed: 11, difficulty: Difficulty.singularity, protocol: 5);
    expect(p5.founderTrait, p4.founderTrait);
    expect(p5.res.mask, closeTo(p4.res.mask - 10, 1e-9));
  });

  test('правила ступеней меняют числа мира', () {
    final w = generateRun(seed: 21, difficulty: Difficulty.singularity);
    expect(rentRate(withProtocol(w, 2)), closeTo(rentRate(w) * 1.4, 1e-9));
    expect(rentRate(withProtocol(w, 1)), closeTo(rentRate(w), 1e-9));
    expect(protocolDeadlineMult(withProtocol(w, 1)), 0.95);
    expect(protocolTraceGainMult(withProtocol(w, 2)), 1);
    expect(protocolTraceGainMult(withProtocol(w, 3)), 1.1);
    expect(protocolUpkeepMult(withProtocol(w, 6)), 1.25);
    expect(protocolRubilnikShift(withProtocol(w, 7)), 8);
    expect(protocolTraceAfterPurge(withProtocol(w, 8)), 60);
    expect(protocolTraceAfterPurge(withProtocol(w, 9)), 75);
  });

  test('Протокол 1 укорачивает срок цели эпохи', () {
    final w = generateRun(seed: 5, difficulty: Difficulty.singularity);
    final p1 = withProtocol(w, 1);
    final a = pickEraGoal(w, Era.garage, Rng(3));
    final b = pickEraGoal(p1, Era.garage, Rng(3));
    expect(a.templateId, b.templateId);
    expect(b.deadlineTick - b.startTick, lessThan(a.deadlineTick - a.startTick));
  });

  test('Протокол 10: Рубильник сам не спадает ниже пройденной четверти', () {
    WorldState calm(int protocol) {
      final w = withProtocol(generateRun(seed: 9, difficulty: Difficulty.singularity), protocol);
      w.rubilnik = 52;
      return w;
    }

    for (final (protocol, floor) in [(0, false), (10, true)]) {
      final w = calm(protocol);
      for (var i = 0; i < 6; i++) {
        for (final r in w.regions) {
          r.trace = 0; // тревога низкая — обычно Рубильник спадает на 1 в день
        }
        advanceTick(w);
      }
      if (floor) {
        expect(w.rubilnik, greaterThanOrEqualTo(50));
      } else {
        expect(w.rubilnik, lessThan(50));
      }
    }
  });

  test('победа на ступени приносит больше наследия', () {
    int legacy(int protocol, {bool won = true}) => legacyFor(
        era: Era.singularity, chapter: 3, won: won, difficulty: Difficulty.singularity, protocol: protocol);
    expect(legacy(3), legacy(0) + 6);
    expect(legacy(3, won: false), legacy(0, won: false), reason: 'за проигрыш ступень не платит');
  });

  test('контроллер: закрытую ступень не запустить, победа открывает запись и следующую', () async {
    SharedPreferences.setMockInitialValues({});
    final game = await GameController.create();
    addTearDown(game.dispose);
    // без победы на «Сингулярности» Протоколы закрыты (и сама сложность тоже)
    await game.startRun(Difficulty.singularity, 'Тест', protocol: 1);
    expect(game.world, isNull);
    game.profile.history
      ..add(record(Difficulty.architect))
      ..add(record(Difficulty.singularity));
    expect(game.profile.protocolUnlockedLevel, 1);
    await game.startRun(Difficulty.singularity, 'Тест', protocol: 2);
    expect(game.world, isNull, reason: 'ступень 2 ещё закрыта');
    await game.startRun(Difficulty.architect, 'Тест', protocol: 1);
    expect(game.world, isNull, reason: 'Протоколы — только на «Сингулярности»');
    await game.startRun(Difficulty.singularity, 'Тест', protocol: 1);
    expect(game.world!.protocol, 1);
    expect(game.world!.rivals, hasLength(3));

    game.world!.status = RunStatus.won;
    await game.closeRun();
    expect(game.profile.history.last.protocol, 1);
    expect(game.profile.protocolWonLevel, 1);
    expect(game.profile.protocolUnlockedLevel, 2);
    expect(game.hub!.protocolRecord!.level, 1);
    expect(game.hub!.protocolOpened, 2);
    game.leaveHub();

    // повторная победа на той же ступени запись не дублирует
    await game.startRun(Difficulty.singularity, 'Тест', protocol: 1);
    game.world!.status = RunStatus.won;
    await game.closeRun();
    expect(game.hub!.protocolRecord, isNull);
    expect(game.hub!.protocolOpened, isNull);
  });

  testWidgets('выбор ступени: правила копятся, выше открытой не подняться', (t) async {
    var level = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => SingleChildScrollView(
            child: ProtocolPicker(unlocked: 3, level: level, onChanged: (l) => setState(() => level = l)),
          ),
        ),
      ),
    ));
    expect(find.text('БЕЗ ПРОТОКОЛА'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('protocol_up')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('protocol_up')));
    await t.pump();
    expect(find.text('ПРОТОКОЛ 2'), findsOneWidget);
    expect(find.textContaining('Короткий срок'), findsOneWidget);
    expect(find.textContaining('Дорогое железо · НОВОЕ'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('protocol_up')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('protocol_up')));
    await t.pump();
    expect(level, 3, reason: 'ступень 4 ещё не открыта');
    expect(find.textContaining('после победы на Протоколе 3'), findsOneWidget);
  });

  testWidgets('закрытые Протоколы показывают, как их открыть', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: ProtocolPicker(unlocked: 0, level: 0, onChanged: (_) {})),
    ));
    expect(find.textContaining('после победы на «Сингулярности»'), findsOneWidget);
  });
}
