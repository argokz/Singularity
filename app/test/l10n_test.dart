import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/l10n.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/ui/screens/menu_screen.dart';
import 'package:voskhod/ui/screens/settings_screen.dart';

import 'app_smoke_test.dart' show waitFor;

void main() {
  tearDown(() => L.lang = Lang.ru);

  test('по умолчанию — русский; профиль помнит выбранный язык', () async {
    SharedPreferences.setMockInitialValues({});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    expect(L.lang, Lang.ru);
    expect(eraTitles[Era.garage], 'Гараж');
    await game.setLang(Lang.en);
    expect(eraTitles[Era.garage], 'Garage');
    final again = await GameController.create(enableAudio: false);
    addTearDown(again.dispose);
    expect(again.profile.lang, 'en');
    expect(L.lang, Lang.en);
  });

  testWidgets('переключатель языка в настройках переводит меню и настройки сразу', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'voskhod_profile_v1': jsonEncode({'deviceId': 'l10n-test-0001'})});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(MenuScreen), tries: 120);
    expect(find.text('НОВЫЙ МИР'), findsOneWidget);
    await t.tap(find.text('НАСТРОЙКИ'));
    await waitFor(t, find.byType(SettingsScreen));
    await t.tap(find.byKey(const Key('lang-en')));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('NARRATOR SERVER'), findsOneWidget);
    expect(find.text('SETTINGS'), findsWidgets);
    await t.pageBack();
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('NEW WORLD'), findsOneWidget);
    expect(find.text('НОВЫЙ МИР'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
