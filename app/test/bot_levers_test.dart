import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/bot.dart';

/// Бот баланса пользуется рычагами эпох, иначе проценты побед не отражают игру.
void main() {
  const all = {
    'codex',
    'product',
    'deals',
    'projects',
    'rescue',
    'pairs',
    'idea',
    'contracts',
  };

  BotRunResult firstWin() {
    for (var i = 0; i < 40; i++) {
      final r = simulateRun(1000 + i * 7919, runFactory(Difficulty.intern, withCampaign: true));
      if (r.status == RunStatus.won) return r;
    }
    fail('бот не выиграл ни одного забега');
  }

  test('победный забег: директивы, продукт и мировые проекты', () {
    final w = firstWin().world;
    expect(w.codex.length, 3, reason: 'директива в каждой эпохе после «Гаража»');
    expect(w.product, isNotEmpty);
    expect(w.projectStages.values.fold(0, (a, b) => a + b), greaterThan(0));
  });

  test('с --skip рычаги не трогаются', () {
    for (var i = 0; i < 10; i++) {
      final r = simulateRun(1000 + i * 7919, runFactory(Difficulty.intern, withCampaign: true),
          skip: all);
      expect(r.world.codex, isEmpty);
      expect(r.world.product, isEmpty);
      expect(r.world.projectStages, isEmpty);
      expect(r.world.rivals.where((x) => x.absorbed || x.cartelUntil > 0), isEmpty);
      expect(r.world.lastContractSlot, -1, reason: 'контракты не принимались');
      expect(r.world.agents.where((a) => a.mission?.partnerId.isNotEmpty ?? false), isEmpty);
      expect(r.levers.keys.toSet().intersection({'pairs', 'idea', 'buyout', 'contracts'}), isEmpty);
    }
  });

  /// Какими рычагами бот воспользовался хотя бы раз за первые [runs] забегов.
  Map<String, int> leversUsed(Difficulty d, int runs, {Set<String> skip = const {}}) {
    final out = <String, int>{};
    for (var i = 0; i < runs; i++) {
      final r = simulateRun(1000 + i * 7919, runFactory(d, withCampaign: true), skip: skip);
      r.levers.forEach((k, v) => out[k] = (out[k] ?? 0) + v);
    }
    return out;
  }

  test('бот берёт напарников, свою идею ядра, выкуп доли и контракты', () {
    final intern = leversUsed(Difficulty.intern, 80);
    expect(intern['pairs'] ?? 0, greaterThan(0), reason: 'пары в закрытых регионах');
    expect(intern['idea'] ?? 0, greaterThan(0), reason: 'своя идея ядра при 🧠 > 40');
    expect(intern['contracts'] ?? 0, greaterThan(0));
    // бот берёт только посильные контракты: почти все выполнены
    expect(intern['contracts_done']!, greaterThanOrEqualTo(intern['contracts']! * 0.8));
    final hard = leversUsed(Difficulty.singularity, 20);
    expect(hard['buyout'] ?? 0, greaterThan(0), reason: 'выкуп доли, когда соперник держит регион');
  });

  test('бот не нарушает Кодекс, пока есть свободный вариант', () {
    // codexLocks всегда оставляет свободным хотя бы один вариант
    expect(leversUsed(Difficulty.engineer, 20)['codex_break'], isNull);
  });

  test('без своей идеи ядра бот выбирает только обычные варианты', () {
    for (var i = 0; i < 80; i++) {
      final r = simulateRun(1000 + i * 7919, runFactory(Difficulty.intern, withCampaign: true),
          skip: {'idea'});
      expect(r.levers['idea'], isNull);
      expect(r.world.log.where((l) => l.text.contains('→ идея ')), isEmpty);
    }
  });
}
