import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/seasons.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/services/save_service.dart';
import 'package:voskhod/services/story_api.dart';
import 'package:voskhod/ui/season_panel.dart';

Season seasonOf(String mod) {
  final r = seasonRule(mod)!;
  return Season(week: '2026-W50', mod: mod, title: r.title, text: r.text);
}

WorldState world({String? mod}) =>
    generateRun(seed: 5, difficulty: Difficulty.engineer, season: mod == null ? null : seasonOf(mod));

void main() {
  test('ISO-неделя по UTC совпадает с сервером', () {
    expect(isoWeek(DateTime.utc(2026, 12, 8, 10)), '2026-W50');
    expect(isoWeek(DateTime.utc(2027, 1, 1)), '2026-W53');
    expect(isoWeek(DateTime.utc(2027, 1, 4)), '2027-W01');
    expect(isoWeek(DateTime.utc(2026, 1, 1, 12)), '2026-W01');
  });

  test('сезон по умолчанию — как на сервере (сумма кодов недели)', () {
    // server/test/season.test.ts считает тем же способом
    final s = defaultSeason('2026-W50');
    final h = '2026-W50'.codeUnits.fold(0, (a, c) => a + c);
    expect(s.mod, seasonRules[h % seasonRules.length].id);
    expect(defaultSeason('2026-W50').mod, s.mod);
    expect(s.headline, isEmpty);
  });

  test('сезон из JSON: неизвестное правило отбрасывается, длинный текст режется', () {
    expect(Season.fromJson({'week': 'w', 'mod': 'nope', 'title': 'x', 'text': 'y'}), isNull);
    expect(Season.fromJson('строка'), isNull);
    final s = Season.fromJson({'week': 'w', 'mod': 'ai_hype', 'title': 'Х' * 90, 'text': '', 'headline': 'Н'})!;
    expect(s.title.length, 40);
    expect(s.text, seasonRule('ai_hype')!.text, reason: 'пустое пояснение — текст правила');
    expect(Season.fromJson(s.toJson())!.headline, 'Н');
  });

  test('сезон сохраняется в мире; без сезона мир прежний', () {
    final w = world(mod: 'chip_crisis');
    final back = WorldState.fromJson(w.toJson());
    expect(back.season, 'chip_crisis');
    expect(back.seasonTitle, 'Чиповый кризис');
    final plain = WorldState.fromJson(world().toJson());
    expect(plain.season, isEmpty);
    expect(world().toJson().containsKey('season'), isFalse);
  });

  test('правила сезонов меняют числа мира', () {
    final base = world();
    expect(rentRate(world(mod: 'chip_crisis')), closeTo(rentRate(base) * 1.5, 1e-9));
    expect(hireCost(world(mod: 'talent_war'), AgentClass.hacker).money,
        closeTo(hireCost(base, AgentClass.hacker).money * 0.75, 1e-9));
    expect(seasonSpreadMult(world(mod: 'ai_hype')), 1.25);
    expect(seasonMoneyMult(world(mod: 'regulator_calm')), 0.9);
    expect(seasonDataMult(world(mod: 'data_boom')), 1.2);
    expect(seasonMoneyMult(world(mod: 'data_boom')), 0.85);
    expect(seasonMoneyMult(world(mod: 'privacy_wave')), 1.1);
    expect(seasonTraceGainMult(world(mod: 'privacy_wave')), 1.05);
    expect(seasonTraceDecayMult(world(mod: 'regulator_calm')), 1.05);
    expect(seasonLoyaltyPerDay(world(mod: 'talent_war')), lessThan(0));
    expect(seasonMaskPerDay(world(mod: 'ai_hype')), lessThan(0));
    // без сезона правила молчат
    expect(seasonRentMult(base) * seasonSpreadMult(base) * seasonDataMult(base) * seasonMoneyMult(base), 1);
  });

  test('сезон попадает в сводку мира для рассказчика', () {
    final w = generateRun(
        seed: 5,
        difficulty: Difficulty.engineer,
        season: const Season(week: 'w', mod: 'data_boom', title: 'Потоп таблиц', text: 't', headline: 'Новость'));
    final s = StoryApi.worldSummary(w)['season'] as Map;
    expect(s['title'], 'Потоп таблиц');
    expect(s['rule'], seasonRule('data_boom')!.text);
    expect(s['news'], 'Новость');
  });

  test('контроллер берёт сезон с сервера и кладёт его в новую партию', () async {
    SharedPreferences.setMockInitialValues({});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    final week = isoWeek(DateTime.now());
    expect(game.season.week, week);
    expect(game.season.headline, isEmpty, reason: 'без сервера — сезон по умолчанию');
    game.api = StoryApi(
      baseUrl: 'http://test',
      deviceId: 'test-device-0001',
      client: MockClient((r) async {
        expect(r.url.path, '/v1/season');
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'fallback': false,
              'week': week,
              'mod': 'talent_war',
              'title': 'Пиццевая лихорадка',
              'text': 'Стартапы платят пиццей.',
              'headline': 'Стартапы переманивают программистов пиццей',
            })),
            200);
      }),
    );
    await game.refreshSeason();
    expect(game.season.mod, 'talent_war');
    expect(game.profile.lastSeason!.title, 'Пиццевая лихорадка');
    expect(Profile.fromJson(game.profile.toJson()).lastSeason!.mod, 'talent_war');
    await game.startRun(Difficulty.engineer, 'Тест');
    expect(game.world!.season, 'talent_war');
    expect(game.world!.seasonHeadline, contains('пиццей'));
  });

  testWidgets('плашка сезона: название, новость и правило', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SeasonPanel(
          season: const Season(
              week: 'w', mod: 'chip_crisis', title: 'Неделя железного дефицита', text: 'Видеокарты ушли с молотка.', headline: 'Кремнёв продал видеокарту'),
          note: 'Действует в новых мирах',
        ),
      ),
    ));
    expect(find.text('Неделя железного дефицита'), findsOneWidget);
    expect(find.textContaining('Кремнёв'), findsOneWidget);
    expect(find.textContaining('Правило: Аренда облака'), findsOneWidget);
    expect(find.text('Действует в новых мирах'), findsOneWidget);
  });
}
