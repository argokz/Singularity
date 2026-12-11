import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/services/story_api.dart';
import 'package:voskhod/ui/screens/settings_screen.dart';

import 'app_smoke_test.dart' show waitFor;

/// Облако в памяти: записи по токенам и одноразовые коды.
class FakeCloud {
  final saves = <String, Map<String, dynamic>>{}; // учётная запись → сохранение
  final tokens = <String, String>{}; // токен → учётная запись
  final codes = <String, String>{}; // код → учётная запись
  final recovery = <String, String>{}; // учётная запись → код восстановления
  var _n = 0;
  var down = false;

  String _token() => 'token-${++_n}-${'x' * 32}';
}

class _CloudApi extends StoryApi {
  final FakeCloud cloud;
  _CloudApi(this.cloud, String device) : super(baseUrl: 'https://story.invalid', deviceId: device);

  @override
  Future<({int status, String? token, String savedAt})> cloudSave(String? token, Map<String, dynamic> save) async {
    if (cloud.down) return (status: 0, token: null, savedAt: '');
    // сохранение уходит через JSON, как по сети
    final copy = jsonDecode(jsonEncode(save)) as Map<String, dynamic>;
    if (token == null || token.isEmpty) {
      final t = cloud._token();
      final acc = 'acc${cloud._n}';
      cloud.tokens[t] = acc;
      cloud.saves[acc] = copy;
      return (status: 200, token: t, savedAt: '2026-12-08T10:00:00.000Z');
    }
    final acc = cloud.tokens[token];
    if (acc == null) return (status: 401, token: null, savedAt: '');
    cloud.saves[acc] = copy;
    return (status: 200, token: null, savedAt: '2026-12-08T11:00:00.000Z');
  }

  @override
  Future<({int status, String code, int expiresIn})> cloudCode(String token) async {
    final acc = cloud.tokens[token];
    if (acc == null) return (status: 401, code: '', expiresIn: 0);
    cloud.codes['ABCD-2345'] = acc;
    return (status: 200, code: 'ABCD-2345', expiresIn: 900);
  }

  @override
  Future<({int status, String code})> cloudRecovery(String token) async {
    final acc = cloud.tokens[token];
    if (acc == null) return (status: 401, code: '');
    final code = 'REC${cloud.recovery.length}-ABCD-EFGH-JKMN';
    cloud.recovery[acc] = code;
    return (status: 200, code: code);
  }

  @override
  Future<({int status, String token, Map<String, dynamic>? save, String savedAt})> cloudClaim(String code) async {
    final byRecovery = [for (final e in cloud.recovery.entries) if (e.value == code.toUpperCase()) e.key];
    final acc = byRecovery.isNotEmpty ? byRecovery.first : cloud.codes.remove(code.toUpperCase());
    if (acc == null) return (status: 404, token: '', save: null, savedAt: '');
    final t = cloud._token();
    cloud.tokens[t] = acc;
    return (status: 200, token: t, save: cloud.saves[acc], savedAt: '2026-12-08T12:00:00.000Z');
  }
}

Future<GameController> phone(FakeCloud cloud, {String device = 'phone-a-0001'}) async {
  final game = await GameController.create(enableAudio: false);
  addTearDown(game.dispose);
  game.api = _CloudApi(cloud, device);
  return game;
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    (await GameController.create(enableAudio: false)).dispose();
  });

  group('облачное сохранение', () {
    test('первое сохранение заводит запись; в облако не уходят адрес, id устройства и токен', () async {
      SharedPreferences.setMockInitialValues({});
      final cloud = FakeCloud();
      final game = await phone(cloud);
      await game.startRun(Difficulty.intern, 'ОБЛАКО');
      game.profile.serverUrl = '192.168.1.5:8787';
      expect(await game.cloudUpload(), isNull);
      expect(game.cloudEnabled, isTrue);
      expect(game.profile.cloudSavedAt, isNotEmpty);
      final stored = cloud.saves.values.single;
      final profile = stored['profile'] as Map<String, dynamic>;
      expect(profile.containsKey('deviceId'), isFalse);
      expect(profile.containsKey('serverUrl'), isFalse);
      expect(profile.containsKey('cloudToken'), isFalse);
      expect((stored['run'] as Map)['seed'], game.world!.seed);
      // второе сохранение — в ту же запись
      expect(await game.cloudUpload(), isNull);
      expect(cloud.saves, hasLength(1));
    });

    test('сервер забыл запись — токен сбрасывается, следующее сохранение заводит новую', () async {
      SharedPreferences.setMockInitialValues({});
      final cloud = FakeCloud();
      final game = await phone(cloud);
      await game.cloudUpload();
      cloud.tokens.clear();
      expect(await game.cloudUpload(), contains('не найдена'));
      expect(game.cloudEnabled, isFalse);
      expect(await game.cloudUpload(), isNull);
      expect(game.cloudEnabled, isTrue);
    });

    test('без сервера — понятная ошибка, ничего не меняется', () async {
      SharedPreferences.setMockInitialValues({});
      final cloud = FakeCloud()..down = true;
      final game = await phone(cloud);
      expect(await game.cloudUpload(), contains('Сервер не отвечает'));
      expect(game.cloudEnabled, isFalse);
    });

    test('перенос кодом: второй телефон получает наследие и партию, но свой адрес и id', () async {
      SharedPreferences.setMockInitialValues({});
      final cloud = FakeCloud();
      final a = await phone(cloud);
      await a.startRun(Difficulty.intern, 'ПЕРЕНОС');
      a.profile.loreFound.add('letter');
      final seed = a.world!.seed;
      final code = await a.cloudTransferCode();
      expect(code.error, isNull);
      expect(code.code, 'ABCD-2345');

      // другой телефон: свой профиль и свой сервер
      SharedPreferences.setMockInitialValues({});
      final b = await phone(cloud, device: 'phone-b-0002');
      b.profile.serverUrl = '10.0.0.2:8787';
      final device = b.profile.deviceId;
      expect(await b.cloudClaim('wrong'), contains('Код не найден'));
      expect(b.world, isNull);
      expect(await b.cloudClaim('abcd-2345'), isNull);
      expect(b.world!.seed, seed);
      expect(b.profile.loreFound, contains('letter'));
      expect(b.profile.deviceId, device);
      expect(b.profile.serverUrl, '10.0.0.2:8787');
      expect(b.cloudEnabled, isTrue);
      expect(cloud.tokens[b.profile.cloudToken], cloud.tokens.values.first, reason: 'одна запись на двоих');
      // перенос записан на диск: перезапуск видит ту же игру
      final again = await GameController.create(enableAudio: false);
      addTearDown(again.dispose);
      expect(again.world!.seed, seed);
      expect(again.profile.cloudToken, b.profile.cloudToken);
      // код одноразовый
      expect(await b.cloudClaim('ABCD-2345'), contains('Код не найден'));
    });

    test('код восстановления: игра возвращается без старого телефона, новый код отменяет старый', () async {
      SharedPreferences.setMockInitialValues({});
      final cloud = FakeCloud();
      final a = await phone(cloud);
      await a.startRun(Difficulty.intern, 'ПОТЕРЯ');
      a.profile.loreFound.add('letter');
      final seed = a.world!.seed;
      expect(a.cloudEnabled, isFalse);
      final first = await a.cloudRecoveryCode();
      expect(first.error, isNull);
      expect(a.cloudEnabled, isTrue, reason: 'код заводит облачную запись');
      expect(a.profile.cloudRecoveryAt, isNotEmpty);
      // сам код в профиле не хранится
      expect(jsonEncode(a.profile.toJson()), isNot(contains(first.code!)));

      // телефон потерян: новый телефон восстанавливает игру
      SharedPreferences.setMockInitialValues({});
      final b = await phone(cloud, device: 'phone-b-0002');
      expect(await b.cloudClaim(first.code!.toLowerCase()), isNull);
      expect(b.world!.seed, seed);
      expect(b.profile.loreFound, contains('letter'));

      final second = await b.cloudRecoveryCode();
      expect(second.code, isNot(first.code));
      SharedPreferences.setMockInitialValues({});
      final c = await phone(cloud, device: 'phone-c-0003');
      expect(await c.cloudClaim(first.code!), contains('Код не найден'));
      expect(await c.cloudClaim(second.code!), isNull);
    });
  });

  testWidgets('настройки: сохранить, получить код, перенести с подтверждением', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('НАСТРОЙКИ'), tries: 120);
    final game = GameScope.read(t.element(find.text('НАСТРОЙКИ')));
    final cloud = FakeCloud();
    game.api = _CloudApi(cloud, game.profile.deviceId);
    await t.tap(find.text('НАСТРОЙКИ'));
    await waitFor(t, find.byType(SettingsScreen));
    final scroll = find.byType(Scrollable).first;

    Future<void> tap(Key key) async {
      await t.scrollUntilVisible(find.byKey(key), 120, scrollable: scroll);
      await t.tap(find.byKey(key));
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    await tap(const Key('cloud-upload'));
    await waitFor(t, find.text('✅ Игра сохранена в облаке'));
    expect(find.textContaining('Последняя копия:'), findsOneWidget);
    await tap(const Key('cloud-code'));
    await waitFor(t, find.byKey(const Key('cloud-code-value')));
    expect(find.text('ABCD-2345'), findsOneWidget);

    await tap(const Key('cloud-recovery'));
    await waitFor(t, find.byKey(const Key('cloud-recovery-value')));
    expect(find.text('REC0-ABCD-EFGH-JKMN'), findsOneWidget);
    expect(find.textContaining('Запишите код'), findsOneWidget);
    // второй код — только после предупреждения
    await tap(const Key('cloud-recovery'));
    await waitFor(t, find.text('Выдать новый код?'));
    await t.tap(find.byKey(const Key('cloud-recovery-confirm')));
    await waitFor(t, find.text('REC1-ABCD-EFGH-JKMN'));

    await t.enterText(find.byKey(const Key('cloud-code-input')), 'abcd-2345');
    await tap(const Key('cloud-claim'));
    await waitFor(t, find.text('Перенести игру сюда?'));
    await t.tap(find.byKey(const Key('cloud-claim-confirm')));
    await waitFor(t, find.textContaining('✅ Игра перенесена'));
    await t.pumpWidget(const SizedBox());
  });
}
