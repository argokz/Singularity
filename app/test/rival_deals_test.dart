import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/rival_diplomacy.dart';
import 'package:voskhod/core/content/world_content.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/rival_deals.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/core/sim/world_tick.dart';
import 'package:voskhod/game/game_controller.dart';
import 'package:voskhod/services/story_api.dart';

/// Мир эпохи «Корпорация» с одним проснувшимся соперником и долей у него
/// в регионе [regionIndex].
({WorldState w, Rival r, Region region}) corpWorld({
  RivalPersonality personality = RivalPersonality.sneaky,
  double power = 40,
  double share = 30,
  int regionIndex = 1,
}) {
  final w = generateRun(seed: 7, difficulty: Difficulty.engineer);
  w.era = Era.corporation;
  w.tick = 200;
  w.res.money = 5000;
  w.res.data = 5000;
  w.res.mask = 60;
  for (final region in w.regions) {
    region.rivalControl.clear();
    region.trace = 10;
  }
  w.rivals
    ..clear()
    ..add(Rival(id: 'r1', name: 'Нейрон', personality: personality, power: power))
    ..add(Rival(id: 'r2', name: 'Глитч', personality: RivalPersonality.chaotic, power: 30));
  final region = w.regions[regionIndex];
  region.control = 10;
  region.rivalControl['r1'] = share;
  w.regions[2].rivalControl['r2'] = 12;
  return (w: w, r: w.rivals.first, region: region);
}

void main() {
  group('блокировки', () {
    test('до «Корпорации» сделок нет, дремлющий и поверженный — тоже', () {
      final (:w, :r, :region) = corpWorld();
      w.era = Era.startup;
      expect(dealsBlocker(w, r), contains('Корпорация'));
      expect(buyoutStake(w, r, region).ok, isFalse);
      expect(signCartel(w, r).ok, isFalse);
      expect(r.cartelUntil, 0);

      w.era = Era.corporation;
      expect(dealsBlocker(w, r), isNull);
      final sleeper = Rival(id: 'r3', name: 'Сонный', personality: RivalPersonality.charming, activeFrom: 500);
      w.rivals.add(sleeper);
      expect(dealsBlocker(w, sleeper), contains('дремлет'));
      sleeper.defeated = true;
      expect(dealsBlocker(w, sleeper), contains('повержен'));
    });

    test('выкуп: нет доли или денег — отказ без изменений', () {
      final (:w, :r, :region) = corpWorld();
      final empty = w.regions[3];
      expect(buyoutBlocker(w, r, empty), contains('нет доли'));
      expect(buyoutRegions(w, r), [region]);
      w.res.money = buyoutCost(w, r, region) - 1;
      final res = buyoutStake(w, r, region);
      expect(res.ok, isFalse);
      expect(res.message, 'Не хватает 💰');
      expect(region.rivalControl['r1'], 30);
    });

    test('поглощение: только при силе ≤ 25 и с 💰 и 📊', () {
      final (:w, :r, region: _) = corpWorld(power: 40);
      expect(absorbBlocker(w, r), contains('силён'));
      r.power = absorbPowerLimit;
      expect(absorbBlocker(w, r), isNull);
      w.res.data = absorbCost(w).data - 1;
      expect(absorbBlocker(w, r), 'Не хватает 📊');
      w.res.data = 5000;
      w.res.money = absorbCost(w).money - 1;
      expect(absorbBlocker(w, r), 'Не хватает 💰');
      expect(absorbRival(w, r).ok, isFalse);
      expect(r.absorbed, isFalse);
    });
  });

  test('выкуп доли: контроль растёт, соперник слабеет, след растёт', () {
    final (:w, :r, :region) = corpWorld(power: 40);
    final cost = buyoutCost(w, r, region);
    final traceBefore = region.trace;
    final res = performRivalDeal(w, r.id, RivalDeal.buyout, regionId: region.id);
    expect(res.ok, isTrue);
    expect(w.res.money, closeTo(5000 - cost, 1e-9));
    expect(region.rivalControl['r1'], closeTo(30 - buyoutChunk, 1e-9));
    expect(region.control, closeTo(10 + buyoutChunk, 1e-9));
    expect(r.power, closeTo(40 - buyoutChunk * 0.5, 1e-9));
    expect(region.trace, greaterThan(traceBefore));
    expect(region.trace - traceBefore, lessThan(10));
    // последний остаток продаётся целиком
    region.rivalControl['r1'] = 4;
    expect(buyoutShare(r, region), 4);
    expect(performRivalDeal(w, r.id, RivalDeal.buyout).message, 'Выберите регион');
  });

  group('картель', () {
    test('один на всех, запрещает выкуп у партнёра и снижает рост следа', () {
      final (:w, :r, :region) = corpWorld();
      expect(rivalTraceGainMult(w), 1);
      expect(signCartel(w, r).ok, isTrue);
      expect(r.cartelUntil, w.tick + cartelDays);
      expect(inCartel(w, r), isTrue);
      expect(activeCartel(w), r);
      expect(rivalTraceGainMult(w), cartelTraceMult);
      expect(cartelBlocker(w, w.rivals[1]), contains('Нейрон'));
      expect(cartelBlocker(w, r), 'Картель уже действует');
      expect(buyoutBlocker(w, r, region), contains('картель'));
    });

    test('партнёр крепнет быстрее и не отнимает доли; законы смягчаются', () {
      final base = corpWorld();
      final twin = WorldState.fromJson(
        jsonDecode(jsonEncode(base.w.toJson())) as Map<String, dynamic>,
      );
      signCartel(twin, twin.rival('r1')!);
      final powerBase = base.r.power;
      final powerTwin = twin.rival('r1')!.power;
      advanceTick(base.w);
      advanceTick(twin);
      final grewBase = base.r.power - powerBase;
      final grewTwin = twin.rival('r1')!.power - powerTwin;
      expect(grewTwin - grewBase, closeTo(cartelPowerPerDay, 1e-6));
      expect(twin.globals.regulation, lessThan(base.w.globals.regulation));
    });

    test('картель и «Тихие каналы» реально замедляют след за день', () {
      // долю соперника выкупать не нужно: смотрим только на след ядра
      final base = corpWorld(power: 10);
      for (final region in base.w.regions) {
        region.control = 30;
      }
      WorldState twin() => WorldState.fromJson(
            jsonDecode(jsonEncode(base.w.toJson())) as Map<String, dynamic>,
          );
      final cartel = twin();
      signCartel(cartel, cartel.rival('r1')!);
      final perk = twin();
      perk.rivals.removeAt(1);
      expect(absorbRival(perk, perk.rival('r1')!).ok, isTrue);
      expect(hasRivalPerk(perk, RivalPersonality.sneaky), isTrue);
      final plain = twin();
      plain.rivals.removeAt(1);
      plain.rival('r1')!
        ..defeated = true
        ..power = 0;
      for (final region in plain.regions) {
        final share = region.rivalControl.remove('r1') ?? 0;
        region.control += share * 0.5;
      }
      plain.res
        ..money = perk.res.money
        ..data = perk.res.data;
      double trace(WorldState w) => w.regions.fold(0.0, (s, r) => s + r.trace);
      advanceTick(base.w);
      advanceTick(cartel);
      advanceTick(plain);
      advanceTick(perk);
      expect(trace(cartel), lessThan(trace(base.w)));
      expect(trace(perk), lessThan(trace(plain)));
    });

    test('истекает сам через $cartelDays дн.', () {
      final (:w, :r, region: _) = corpWorld();
      signCartel(w, r);
      for (var i = 0; i < cartelDays - 1; i++) {
        advanceTick(w);
      }
      expect(w.isAlive, isTrue);
      expect(inCartel(w, r), isTrue);
      advanceTick(w);
      expect(inCartel(w, r), isFalse);
      expect(r.cartelUntil, 0);
      expect(w.log.any((l) => l.text.contains('Картель с Нейрон истёк')), isTrue);
      // регуляторы настороже: новый картель — только после паузы
      expect(cartelCooldownLeft(w), cartelCooldownDays);
      expect(cartelBlocker(w, r), contains('настороже'));
      expect(signCartel(w, r).ok, isFalse);
      for (var i = 0; i < cartelCooldownDays; i++) {
        advanceTick(w);
      }
      expect(cartelCooldownLeft(w), 0);
      expect(signCartel(w, r).ok, isTrue, reason: 'после паузы можно заключить снова');
    });

    test('досрочный разрыв стоит 🛡', () {
      final (:w, :r, region: _) = corpWorld();
      expect(breakCartel(w, r).ok, isFalse);
      signCartel(w, r);
      final mask = w.res.mask;
      expect(performRivalDeal(w, r.id, RivalDeal.cartelBreak).ok, isTrue);
      expect(w.res.mask, closeTo(mask - cartelBreakMask, 1e-9));
      expect(cartelCooldownLeft(w), cartelCooldownDays);
      expect(inCartel(w, r), isFalse);
      expect(rivalTraceGainMult(w), 1);
    });
  });

  group('поглощение и перки', () {
    test('соперник выбывает, половина долей — ядру', () {
      final (:w, :r, :region) = corpWorld(power: 20, share: 30);
      final before = w.worldControl;
      expect(absorbRival(w, r).ok, isTrue);
      expect(r.absorbed, isTrue);
      expect(r.defeated, isTrue);
      expect(region.rivalControl.containsKey('r1'), isFalse);
      expect(region.control, closeTo(10 + 15, 1e-9));
      expect(w.worldControl, greaterThan(before));
      expect(w.res.money, closeTo(5000 - absorbCost(w).money, 1e-9));
      expect(w.res.data, closeTo(5000 - absorbCost(w).data, 1e-9));
      expect(dealsBlocker(w, r), contains('поглощён'));
      // повторно не поглотить и не обогнать в мировом контроле
      expect(absorbRival(w, r).ok, isFalse);
      checkLossConditions(w);
      expect(w.isAlive, isTrue);
    });

    test('у каждого характера свой перк, и он работает навсегда', () {
      for (final p in RivalPersonality.values) {
        final (:w, :r, region: _) = corpWorld(personality: p, power: 10);
        w.rivals.removeAt(1); // второй соперник хаотичный — не мешаем
        final slots = agentLimit(w);
        final trace = rivalTraceGainMult(w);
        final mask = rivalMaskPerDay(w);
        final train = trainCost(w);
        final tune = fineTuneCost(w);
        expect(absorbRival(w, r).ok, isTrue);
        expect(hasRivalPerk(w, p), isTrue);
        expect(agentLimit(w), slots + (p == RivalPersonality.aggressive ? 2 : 0), reason: '$p');
        expect(rivalTraceGainMult(w), p == RivalPersonality.sneaky ? trace * 0.85 : trace, reason: '$p');
        expect(rivalMaskPerDay(w), mask + (p == RivalPersonality.charming ? 0.2 : 0), reason: '$p');
        final cheaper = p == RivalPersonality.chaotic ? 0.75 : 1.0;
        expect(trainCost(w), closeTo(train * cheaper, 1e-9), reason: '$p');
        expect(fineTuneCost(w), closeTo(tune * cheaper, 1e-9), reason: '$p');
        // перк переживает сохранение
        final loaded = WorldState.fromJson(
          jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>,
        );
        expect(hasRivalPerk(loaded, p), isTrue);
      }
      expect(rivalPerks.keys.toSet(), RivalPersonality.values.toSet());
      expect(rivalPerks.values.map((p) => p.title).toSet(), hasLength(4));
    });

    test('«Отдел обаяния» поднимает 🛡 каждый день', () {
      final a = corpWorld(personality: RivalPersonality.charming, power: 10);
      final b = WorldState.fromJson(jsonDecode(jsonEncode(a.w.toJson())) as Map<String, dynamic>);
      // в обоих мирах соперник выбывает; перк — только у поглотившего
      absorbRival(a.w, a.r);
      final rb = b.rival('r1')!;
      for (final region in b.regions) {
        final share = region.rivalControl.remove('r1') ?? 0;
        region.control += share * 0.5;
      }
      rb
        ..defeated = true
        ..power = 0;
      b.res
        ..money = a.w.res.money
        ..data = a.w.res.data;
      advanceTick(a.w);
      advanceTick(b);
      expect(a.w.res.mask - b.res.mask, closeTo(0.2, 0.05));
    });
  });

  group('сохранение', () {
    test('поля сделок переживают сохранение, старые сохранения грузятся', () {
      final (:w, :r, region: _) = corpWorld();
      signCartel(w, r);
      r.line = 'Привет, партнёр!';
      w.rivals[1].absorbed = true;
      w.rivals[1].defeated = true;
      final loaded = WorldState.fromJson(
        jsonDecode(jsonEncode(w.toJson())) as Map<String, dynamic>,
      );
      expect(loaded.rival('r1')!.cartelUntil, r.cartelUntil);
      expect(loaded.rival('r1')!.line, 'Привет, партнёр!');
      expect(loaded.rival('r2')!.absorbed, isTrue);

      final old = Rival.fromJson({
        'id': 'x',
        'name': 'Старый',
        'personality': 'aggressive',
        'power': 12,
        'defeated': false,
        'activeFrom': 3,
      });
      expect(old.absorbed, isFalse);
      expect(old.cartelUntil, 0);
      expect(old.line, '');
      expect(old.toJson().containsKey('cartelUntil'), isFalse);
    });
  });

  test('запасные реплики есть для всех характеров и сделок', () {
    for (final p in RivalPersonality.values) {
      final r = Rival(id: 'x', name: 'Икс', personality: p);
      for (final d in RivalDeal.values) {
        final line = localRivalLine(r, d, region: 'Европа');
        expect(line, isNotEmpty);
        expect(line, isNot(contains('{')));
        if (d == RivalDeal.buyout) expect(line, contains('Европа'));
      }
    }
  });

  test('rivalMove со сделкой шлёт deal и свои ходы', () async {
    final (:w, :r, :region) = corpWorld();
    late Map<String, dynamic> sent;
    final api = StoryApi(
      baseUrl: 'http://story.test',
      deviceId: 'device-test-1234',
      client: MockClient((req) async {
        expect(req.url.path, '/v1/rival-move');
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'fallback': false,
            'move': 'accept_deal',
            'intensity': 1,
            'headline': 'Нейрон продал долю',
            'line': 'Бери, пока дают.',
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final move = await api.rivalMove(w, r, deal: RivalDeal.buyout, region: region.name);
    expect(move!.line, 'Бери, пока дают.');
    expect(sent['deal'], {'kind': 'buyout', 'region': region.name});
    expect(sent['allowed_moves'], StoryApi.dealMoves);
    expect(sent['rival'], containsPair('personality', 'sneaky'));

    // без сделки — прежний запрос
    await api.rivalMove(w, r);
    expect(sent.containsKey('deal'), isFalse);
    expect(sent['allowed_moves'], StoryApi.rivalMoves);
  });

  group('контроллер', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    Future<GameController> corpGame() async {
      SharedPreferences.setMockInitialValues({});
      final game = await GameController.create();
      await game.startRun(Difficulty.engineer, 'Тест');
      final w = game.world!;
      w.era = Era.corporation;
      w.res.money = 5000;
      w.res.data = 5000;
      w.rivals
        ..clear()
        ..add(Rival(id: 'r1', name: 'Нейрон', personality: RivalPersonality.charming, power: 20));
      w.regions[1].rivalControl
        ..clear()
        ..['r1'] = 20;
      return game;
    }

    test('без сервера — запасная реплика, сделка сохранена', () async {
      final game = await corpGame();
      addTearDown(game.dispose);
      final region = game.world!.regions[1];
      final res = await game.rivalDeal('r1', RivalDeal.buyout, regionId: region.id);
      expect(res.ok, isTrue);
      final r = game.world!.rival('r1')!;
      expect(r.line, localRivalLine(r, RivalDeal.buyout, region: region.name));
      await Future<void>.delayed(Duration.zero);
      final saved = game.saves.loadRun()!;
      expect(saved.rival('r1')!.line, r.line);
      expect(saved.regions[1].rivalControl['r1'], closeTo(10, 1e-9));
    });

    test('отказ не трогает реплику и показывает причину', () async {
      final game = await corpGame();
      addTearDown(game.dispose);
      game.world!.era = Era.startup;
      final res = await game.rivalDeal('r1', RivalDeal.cartel);
      expect(res.ok, isFalse);
      expect(game.toast, contains('Корпорация'));
      expect(game.world!.rival('r1')!.line, isEmpty);
    });

    test('реплика рассказчика заменяет запасную', () async {
      final game = await corpGame();
      addTearDown(game.dispose);
      final api = _RivalApi();
      game.api = api;
      final res = await game.rivalDeal('r1', RivalDeal.absorb);
      expect(res.ok, isTrue);
      expect(api.deals, [RivalDeal.absorb]);
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      final r = game.world!.rival('r1')!;
      expect(r.absorbed, isTrue);
      expect(r.line, 'Я стану твоим лучшим модулем!');
      expect(game.saves.loadRun()!.rival('r1')!.line, r.line);
    });
  });
}

class _RivalApi extends StoryApi {
  _RivalApi() : super(baseUrl: 'https://story.invalid', deviceId: 'test-device');

  final deals = <RivalDeal?>[];

  @override
  Future<RivalMove?> rivalMove(WorldState w, Rival r, {RivalDeal? deal, String region = ''}) async {
    deals.add(deal);
    // кавычки рассказчика снимаются: шторка ставит свои
    return const RivalMove('accept_deal', 1, 'Сделка', '«Я стану твоим лучшим модулем!»');
  }
}
