import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/main.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  testWidgets('финал сохраняется один раз, а не каждые 5 секунд', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('НОВЫЙ МИР'));
    final game = GameScope.read(t.element(find.text('НОВЫЙ МИР')));
    await game.startRun(Difficulty.engineer, 'Тест');
    final w = game.world!;
    w.status = RunStatus.lost;
    w.lossReason = LossReason.bankrupt;
    await t.runAsync(() => game.sync(refreshStory: false));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('voskhod_run_v1'), contains('"lost"'));
    await prefs.setString('voskhod_run_v1', 'метка');
    await t.runAsync(() => game.sync(refreshStory: false));
    expect(prefs.getString('voskhod_run_v1'), 'метка', reason: 'мёртвый мир повторно не пишется');
    await t.pumpWidget(const SizedBox());
  });
}
