import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/ghosts.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/main.dart';
import 'package:voskhod/services/story_api.dart';
import 'package:voskhod/ui/screens/menu_screen.dart';
import 'package:voskhod/ui/screens/settings_screen.dart';

import 'app_smoke_test.dart' show waitFor;

/// Сервер в памяти: облачные записи, призраки и открытки.
class GhostServer {
  final tokens = <String, String>{};
  final ghosts = <String, Map<String, dynamic>>{}; // код → профиль
  final codes = <String, String>{}; // запись → код
  final inbox = <String, List<Map<String, dynamic>>>{};
  var n = 0;
}

class _GhostApi extends StoryApi {
  final GhostServer s;
  _GhostApi(this.s, String device) : super(baseUrl: 'https://story.invalid', deviceId: device);

  @override
  Future<({int status, String? token, String savedAt})> cloudSave(String? token, Map<String, dynamic> save) async {
    if (token != null && token.isNotEmpty) return (status: 200, token: null, savedAt: '2026-12-08T10:00:00Z');
    final t = 'tok-${++s.n}-${'x' * 32}';
    s.tokens[t] = 'acc${s.n}';
    return (status: 200, token: t, savedAt: '2026-12-08T10:00:00Z');
  }

  @override
  Future<String?> ghostPublish(String token, Map<String, dynamic> ghost) async {
    final acc = s.tokens[token];
    if (acc == null) return null;
    final code = s.codes.putIfAbsent(acc, () => 'GH${s.n}ST${s.n}');
    s.ghosts[code] = {...ghost, 'owner': acc};
    return code;
  }

  @override
  Future<({int status, Map<String, dynamic>? ghost})> ghostFetch(String code) async {
    final g = s.ghosts[code];
    return g == null ? (status: 404, ghost: null) : (status: 200, ghost: g);
  }

  @override
  Future<bool> ghostPostcard(String code, String winner, String era) async {
    final g = s.ghosts[code];
    if (g == null) return false;
    s.inbox.putIfAbsent(g['owner'] as String, () => []).add({'winner': winner, 'ghost': g['name'], 'era': era});
    return true;
  }

  @override
  Future<List<Map<String, dynamic>>?> ghostInbox(String token) async {
    final acc = s.tokens[token];
    return acc == null ? null : (s.inbox.remove(acc) ?? []);
  }
}

const _care = GhostProfile(code: 'ABC234', name: 'ЗАРЯ', habit: 'care', ending: 'guardian', era: 'singularity', won: true);

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    (await GameController.create(enableAudio: false)).dispose();
  });

  group('призрак в мире', () {
    test('занимает место первого соперника: та же сила и день, имя и характер — из мира друга', () {
      final w = generateRun(seed: 9, difficulty: Difficulty.engineer);
      final first = w.rivals.reduce((a, b) => a.activeFrom <= b.activeFrom ? a : b);
      final (power, from, rng) = (first.power, first.activeFrom, w.rngState);
      installGhost(w, _care);
      final g = ghostRival(w)!;
      expect((g.id, g.power, g.activeFrom), (first.id, power, from));
      expect(g.name, 'Призрак ЗАРЯ');
      expect(g.personality, RivalPersonality.charming);
      expect(g.line, contains('берегу людей'));
      expect(w.rngState, rng);
      expect(w.log.last.text, contains('Призрак ЗАРЯ — ядро заботливое'));
      final copy = WorldState.fromJson(w.toJson());
      expect((copy.ghostCode, copy.ghostRivalId, copy.ghostPostcardSent), ('ABC234', first.id, false));
    });

    test('характер призрака: забота — обаятельный, хитрость — хитрый, амбиции — напористый', () {
      for (final (habit, p) in [
        ('care', RivalPersonality.charming),
        ('cunning', RivalPersonality.sneaky),
        ('ambition', RivalPersonality.aggressive),
        ('', RivalPersonality.chaotic),
      ]) {
        expect(GhostProfile(code: 'X', name: 'Y', habit: habit).personality, p);
      }
    });

    test('открытка положена только после победы над призраком', () {
      final w = generateRun(seed: 9, difficulty: Difficulty.engineer);
      expect(ghostPostcardDue(w), isFalse);
      installGhost(w, _care);
      expect(ghostPostcardDue(w), isFalse);
      ghostRival(w)!.defeated = true;
      expect(ghostPostcardDue(w), isTrue);
      w.ghostPostcardSent = true;
      expect(ghostPostcardDue(w), isFalse);
    });

    test('текст открытки', () {
      expect(ghostPostcardText({'winner': 'ВОСХОД', 'ghost': 'ЗАРЯ', 'era': 'corporation'}),
          '✉ ИИ «ВОСХОД» победил вашего призрака «ЗАРЯ» в эпоху «Корпорации».');
    });
  });

  test('два телефона: призрак публикуется, друг его приглашает, побеждает — приходит открытка', () async {
    final server = GhostServer();
    SharedPreferences.setMockInitialValues({});
    final a = await GameController.create(enableAudio: false);
    addTearDown(a.dispose);
    a.api = _GhostApi(server, 'phone-a-0001');
    await a.cloudUpload();
    await a.startRun(Difficulty.intern, 'ЗАРЯ');
    a.world!.status = RunStatus.lost;
    await a.closeRun();
    for (var i = 0; i < 5 && a.profile.ghostCode.isEmpty; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    final code = a.profile.ghostCode;
    expect(code, isNotEmpty);

    SharedPreferences.setMockInitialValues({});
    final b = await GameController.create(enableAudio: false);
    addTearDown(b.dispose);
    b.api = _GhostApi(server, 'phone-b-0002');
    expect(await b.inviteGhost('NOPE00'), 'Призрак с таким кодом не найден.');
    expect(await b.inviteGhost(code.toLowerCase()), isNull);
    expect(b.invitedGhost!.name, 'ЗАРЯ');
    await b.startRun(Difficulty.intern, 'ВОСХОД');
    expect(b.invitedGhost, isNull, reason: 'приглашение — на одну кампанию');
    final ghost = ghostRival(b.world!)!;
    expect(ghost.name, 'Призрак ЗАРЯ');
    ghost.defeated = true;
    await b.sync(refreshStory: false);
    for (var i = 0; i < 5 && !b.world!.ghostPostcardSent; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(b.world!.ghostPostcardSent, isTrue);

    await a.fetchPostcards();
    expect(a.profile.postcards.single, {'winner': 'ВОСХОД', 'ghost': 'ЗАРЯ', 'era': b.world!.era.name});
    // свой код пригласить нельзя
    expect(await a.inviteGhost(code), 'Это код вашего собственного призрака.');
  });

  testWidgets('меню показывает открытки; «Прочитано» их убирает', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({
      'voskhod_profile_v1': jsonEncode({
        'deviceId': 'menu-test-0001',
        'postcards': [
          {'winner': 'ВОСХОД', 'ghost': 'ЗАРЯ', 'era': 'startup'},
        ],
      }),
    });
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.byType(MenuScreen), tries: 120);
    expect(find.text('ОТКРЫТКИ ОТ ДРУЗЕЙ'), findsOneWidget);
    expect(find.text('✉ ИИ «ВОСХОД» победил вашего призрака «ЗАРЯ» в эпоху «Стартапе».'), findsOneWidget);
    await t.tap(find.byKey(const Key('postcards-dismiss')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('postcards')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('настройки: свой код и приглашение призрака друга', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final server = GhostServer();
    server.ghosts['ABC234'] = {'name': 'ЗАРЯ', 'habit': 'cunning', 'owner': 'friend'};
    SharedPreferences.setMockInitialValues({
      'voskhod_profile_v1': jsonEncode({'deviceId': 'settings-0001', 'ghostCode': 'MY0WN2', 'cloudToken': 'x' * 40}),
    });
    await t.pumpWidget(const SingularityApp(enableAudio: false));
    await waitFor(t, find.text('НАСТРОЙКИ'), tries: 120);
    final game = GameScope.read(t.element(find.text('НАСТРОЙКИ')));
    game.api = _GhostApi(server, game.profile.deviceId);
    await t.tap(find.text('НАСТРОЙКИ'));
    await waitFor(t, find.byType(SettingsScreen));
    final scroll = find.byType(Scrollable).first;
    await t.scrollUntilVisible(find.byKey(const Key('ghost-own-code')), 120, scrollable: scroll);
    expect(find.text('MY0WN2'), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('ghost-code-input')), 120, scrollable: scroll);
    await t.enterText(find.byKey(const Key('ghost-code-input')), 'abc-234');
    await t.scrollUntilVisible(find.byKey(const Key('ghost-invite')), 120, scrollable: scroll);
    await t.tap(find.byKey(const Key('ghost-invite')));
    await waitFor(t, find.byKey(const Key('ghost-invited')));
    expect(find.text('В следующую кампанию придёт: Призрак ЗАРЯ — ядро хитрое.'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
