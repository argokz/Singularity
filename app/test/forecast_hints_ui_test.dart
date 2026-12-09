import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/event_card.dart';

import 'app_smoke_test.dart' show waitFor;

// Плейтест 8 декабря: отсрочка в карточке срока молча стоила 14–17% маскировки —
// подсказка «Инженера» читала только ключ influence.
void main() {
  testWidgets('«Инженер»: под кнопкой видно, что вы отдаёте, без повтора словами', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final w = generateRun(seed: 5, difficulty: Difficulty.engineer);
    w.pending.clear();
    enqueueEvent(
      w,
      StoryEvent(
        id: 'forecast_test',
        title: 'Срок близко',
        text: 'Отчёт через шесть дней.',
        speaker: 'Юко',
        artKey: 'scene_office',
        deadlineClass: DeadlineClass.normal,
        fingerprint: 'срок близко тест',
        choices: [
          Choice(
            label: 'Попросить отсрочку',
            effects: const {'mask': -14, 'public_trust_ai': -8, 'money': -100},
            gives: '🛡 маскировку, 🤝 доверие к ИИ и 💰 деньги',
            gets: 'срок +5 дней',
          ),
          Choice(label: 'Отправить черновик', effects: const {'data': -25}),
          Choice(label: 'Честно признаться', effects: const {'morality': 2}),
        ],
      ),
    );
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(EventCardScreen));
    await t.pump(const Duration(seconds: 2));
    // у варианта с написанной ценой словесный намёк её не дублирует
    expect(find.text('Отдаёте: 🛡 маскировку, 🤝 доверие к ИИ и 💰 деньги'), findsOneWidget);
    expect(find.textContaining('🛡 маскировка падает'), findsNothing);
    expect(find.textContaining('🤝 доверие к ИИ падает'), findsNothing);
    // у варианта без цены намёк остаётся
    expect(find.textContaining('📊 нужны данные'), findsOneWidget);
    expect(find.text('Получаете: срок +5 дней'), findsOneWidget);
  });
}
