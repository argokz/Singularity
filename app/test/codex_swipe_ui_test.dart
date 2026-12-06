import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/event_card.dart';

import 'codex_locks_ui_test.dart'
    show codexLockedWorld, inCodexCard, openCodexCard, settleFrames;

void main() {
  testWidgets('свайп к закрытому варианту спрашивает о нарушении', (t) async {
    await openCodexCard(t, codexLockedWorld('evt-codex-swipe'));
    final game = GameScope.read(t.element(find.byType(EventCardScreen)));
    await t.drag(inCodexCard(find.text('Пресс-релиз')), const Offset(500, 0));
    await settleFrames(t);
    expect(find.text('Нарушить Кодекс?'), findsOneWidget);
    await t.tap(find.text('Не нарушать'));
    await settleFrames(t);
    expect(
      game.world!.pending.any((p) => p.event.id == 'evt-codex-swipe'),
      isTrue,
    );
    await t.pumpWidget(const SizedBox());
  });
}
