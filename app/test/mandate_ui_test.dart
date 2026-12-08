import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/run_screen.dart';

import 'app_smoke_test.dart' show waitFor;
import 'mandate_test.dart' show sing;

void main() {
  testWidgets('«Карта» в «Сингулярности»: шкала того, что люди доверили ИИ', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = sing()..pending.clear();
    w.codex.addAll({'startup': 'ghost', 'corporation': 'evolution', 'singularity': 'open_source'});
    w.mandates.addAll({'energy': 'full', 'medicine': 'help', 'payments': 'covert', 'food': 'none'});
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(RunScreen), tries: 120);
    await t.tap(find.text('Карта'));
    await waitFor(t, find.byKey(const Key('mandate-panel')), tries: 60);
    expect(find.text('ЧТО ЛЮДИ ДОВЕРИЛИ ИИ'), findsOneWidget);
    expect(find.text('2 из 6 сфер · ещё 1 взято тайно'), findsOneWidget);
    expect(find.text('⚡ Энергосети: целиком'), findsOneWidget);
    expect(find.text('🏥 Медицина: советом'), findsOneWidget);
    expect(find.text('🏦 Платежи: тайно'), findsOneWidget);
    expect(find.text('🌾 Продовольствие: людям'), findsOneWidget);
    expect(find.text('🎓 Школы: ждёт'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
