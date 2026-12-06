import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/codex.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/codex_screen.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  testWidgets('Кодекс на узком телефоне 360dp: без переполнений, все карточки и кнопка', (t) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3; // 360 × 640 dp
    addTearDown(t.view.reset);
    // мир, где предлагается самая длинная директива («Эмпатический интерфейс»)
    late WorldState w;
    for (var seed = 1;; seed++) {
      w = generateRun(seed: seed, difficulty: Difficulty.engineer)..era = Era.corporation;
      w.codex['startup'] = 'swarm';
      if (codexOffers(w).any((d) => d.id == 'empathy')) break;
    }
    w.pending.clear();
    final offers = codexOffers(w);
    SharedPreferences.setMockInitialValues({
      'voskhod_run_v1': jsonEncode(w.toJson()),
    });

    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(CodexScreen));
    await t.pump(const Duration(milliseconds: 400));
    expect(t.takeException(), isNull);
    for (final d in offers) {
      final card = find.text(d.title.toUpperCase());
      await t.scrollUntilVisible(card, 120, scrollable: find.byType(Scrollable).first);
      await t.ensureVisible(card);
      await t.pump();
      await t.tap(card);
      await t.pump();
      expect(find.text('ПРИНЯТЬ «${d.title.toUpperCase()}»'), findsOneWidget);
      expect(t.takeException(), isNull);
    }
    // уже принятая директива видна под предложениями
    expect(find.text('🐝 Автономный рой', skipOffstage: false), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
