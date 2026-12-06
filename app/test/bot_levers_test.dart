import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/bot.dart';

/// Бот баланса пользуется рычагами эпох, иначе проценты побед не отражают игру.
void main() {
  const all = {'codex', 'product', 'deals', 'projects', 'rescue'};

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
    }
  });
}
