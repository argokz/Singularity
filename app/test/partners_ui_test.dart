import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';

import 'rescue_ui_test.dart' show openAgents, settle;

// Отдельный файл: приложение в тестах запускается один раз на файл.
void main() {
  testWidgets('шторка задания: напарник в закрытом регионе', (t) async {
    final w = generateRun(seed: 32, difficulty: Difficulty.engineer)..era = Era.corporation;
    w.pending.clear();
    // директивы Кодекса уже приняты — иначе откроется их выбор
    w.codex['startup'] = 'ghost';
    w.codex['corporation'] = 'swarm';
    w.tick = 150;
    w.nextEventTick = 10000;
    for (final r in w.regions) {
      r.trace = 10;
    }
    final closed = w.regions[2]..trace = 70;
    w.agents.addAll([
      Agent(id: 'a90', name: 'Хекс', cls: AgentClass.hacker, loyalty: 90),
      Agent(id: 'a91', name: 'Лев', cls: AgentClass.diplomat, loyalty: 90),
    ]);

    await openAgents(t, w);
    await t.tap(find.text('НА ЗАДАНИЕ').first);
    await settle(t);
    expect(find.text('Хекс: ЗАДАНИЕ'), findsOneWidget);
    expect(find.text('НАПАРНИК'), findsOneWidget);
    await t.tap(find.text('Лев · Дипломат'));
    await settle(t);
    expect(find.textContaining('«Тихий вход»'), findsOneWidget);
    // открытые регионы с напарником недоступны
    expect(find.text('Напарник нужен только в закрытом регионе (👁 50%+)'), findsWidgets);
    final sheet = find.byType(Scrollable).last;
    final target = find.descendant(of: sheet, matching: find.text(closed.name));
    await t.scrollUntilVisible(target, 150, scrollable: sheet);
    await settle(t);
    await t.tap(target);
    await settle(t);

    final game = GameScope.read(t.element(find.text('Агенты')));
    final lead = game.world!.agent('a90')!;
    final partner = game.world!.agent('a91')!;
    expect(lead.mission?.partnerId, 'a91');
    expect(partner.mission?.leadId, 'a90');
    expect(find.textContaining('в паре с Лев'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
