import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/council.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/game/game_controller.dart';

/// «Корпорация» с заседанием в регионе [home], где у ядра больше всего доли.
/// Регион настроен так, что без карт за ядро [base] голосов.
WorldState corp({int seed = 31, int base = 3}) {
  final w = generateRun(seed: seed, difficulty: Difficulty.engineer)
    ..era = Era.corporation
    ..tick = 60;
  w.pending.clear();
  for (final r in w.regions) {
    r.control = 0;
    r.rivalControl.clear();
  }
  final home = w.regions.first
    ..control = 40
    ..stance = 0
    ..regulation = 30
    ..trace = 10;
  // 2 + 0 + 40/40 − 30/30 − 0 = 2 → подгоняем властями до нужной базы
  home.stance = (base - 2) * 40.0;
  w.res.money = 2000;
  w.res.data = 2000;
  w.councilNext = w.tick;
  deliverCouncil(w);
  return w;
}

Region home(WorldState w) => councilRegion(w)!;

void main() {
  councilClockTests();
  group('заседание совета', () {
    test('только в «Корпорации»: первое — через несколько дней после начала эпохи', () {
      final w = generateRun(seed: 5, difficulty: Difficulty.engineer)..tick = 30;
      w.pending.clear();
      deliverCouncil(w);
      expect(w.council, isNull);
      expect(w.councilNext, 0);
      w.era = Era.corporation;
      deliverCouncil(w);
      expect(w.councilNext, 30 + councilFirstDays);
      expect(w.council, isNull);
    });

    test('совет собирается там, где у ядра больше всего доли; карточка в очереди', () {
      final w = corp();
      final s = w.council!;
      expect(s.regionId, w.regions.first.id);
      final e = w.pending.single.event;
      expect(e.id, councilEventId(s));
      expect(campaignEventLabel(e), 'СОВЕТ РЕГИОНА');
      expect(e.text, contains('Сейчас за вашу позицию 3 из 9 голосов, для победы нужно 5'));
      expect(e.choices.single.label, 'Голосовать без подготовки');
    });

    test('законы чередуются по партии', () {
      final w = corp();
      final bills = <String>[w.council!.bill];
      for (var i = 0; i < 3; i++) {
        voteCouncil(w, const {});
        w.tick = w.councilNext;
        deliverCouncil(w);
        bills.add(w.council!.bill);
      }
      expect(bills.toSet().length, CouncilBill.values.length);
    });
  });

  group('голоса и карты', () {
    test('база зависит от властей, доли, законов и соперников', () {
      final w = corp(base: 3);
      final r = home(w);
      expect(councilBaseVotes(w, r), 3);
      r.control += 40;
      expect(councilBaseVotes(w, r), 4);
      r.regulation += 60;
      expect(councilBaseVotes(w, r), 2);
      r.rivalControl['x'] = 40;
      expect(councilBaseVotes(w, r), 1, reason: 'не меньше одного голоса');
    });

    test('карты добавляют голоса; слушания не помогают злому ядру', () {
      final w = corp(base: 3);
      final r = home(w);
      expect(councilVotes(w, r, {CouncilCard.lobby}), 5);
      expect(councilVotes(w, r, {CouncilCard.coalition, CouncilCard.hearings}), 5);
      w.morality = -10;
      expect(councilVotes(w, r, {CouncilCard.coalition, CouncilCard.hearings}), 4);
    });

    test('утечка — только если в регионе есть соперник; дорогие карты — по карману', () {
      final w = corp();
      final r = home(w);
      expect(councilCardBlocker(w, r, CouncilCard.leak), isNotNull);
      r.rivalControl[w.rivals.first.id] = 10;
      expect(councilCardBlocker(w, r, CouncilCard.leak), isNull);
      w.res.money = 1;
      expect(councilCardBlocker(w, r, CouncilCard.lobby), 'Не хватает 💰');
      expect(voteCouncil(w, {CouncilCard.lobby}).ok, isFalse);
      expect(w.council, isNotNull, reason: 'ошибка не тратит заседание');
    });

    test('две карты считаются вместе: в долг через совет не уйти', () {
      final w = corp();
      final r = home(w);
      final both = {CouncilCard.lobby, CouncilCard.hearings};
      final total = councilCost(w, both).money;
      expect(total, greaterThan(CouncilCard.lobby.moneyCost(w)), reason: 'у обеих карт есть цена');
      // хватает на лобби, но не на лобби вместе со слушаниями
      w.res.money = CouncilCard.lobby.moneyCost(w);
      expect(councilCardBlocker(w, r, CouncilCard.lobby), isNull);
      expect(councilCardBlocker(w, r, CouncilCard.hearings, chosen: {CouncilCard.lobby}), contains('вместе'));
      expect(voteCouncil(w, both).ok, isFalse);
      expect(w.res.money, CouncilCard.lobby.moneyCost(w), reason: 'ничего не списано');
      expect(w.council, isNotNull);
      // хватает на обе — голосование проходит и не уводит в минус
      w.res.money = total;
      expect(voteCouncil(w, both).ok, isTrue);
      expect(w.res.money, greaterThanOrEqualTo(0));
    });

    test('не больше двух карт', () {
      final w = corp();
      final r = voteCouncil(w, {CouncilCard.lobby, CouncilCard.coalition, CouncilCard.hearings});
      expect(r.ok, isFalse);
      expect(w.council, isNotNull);
    });
  });

  group('голосование', () {
    test('карты оплачены, характер сдвинут, карточка снята, следующее через две недели', () {
      final w = corp(base: 3);
      final r = home(w);
      final money = w.res.money;
      final trace = r.trace;
      final ambition = w.habits[Habit.ambition]!;
      final id = w.pending.single.event.id;
      final v = voteCouncil(w, {CouncilCard.lobby});
      expect(v.ok, isTrue);
      expect(v.won, isTrue);
      expect(w.res.money, lessThan(money));
      expect(money - w.res.money, closeTo(CouncilCard.lobby.money * 5 * eraScale(w.era), 1e-6));
      expect(r.trace, greaterThan(trace));
      expect(w.habits[Habit.ambition]!, greaterThan(ambition));
      expect(w.pending.where((p) => p.event.id == id), isEmpty);
      expect(w.council, isNull);
      expect(w.councilCount, 1);
      expect(w.councilNext, w.tick + councilInterval);
      expect(w.memories.any((m) => m.refs.contains('council')), isTrue);
      expect(w.log.last.text, startsWith('🏛 Закон «'));
    });

    for (final bill in CouncilBill.values) {
      test('${bill.title}: победа и поражение меняют мир по-разному', () {
        final a = corp(base: 5)..council = CouncilSession(number: 1, bill: bill.name, regionId: corp().regions.first.id, tick: 60);
        final b = corp(base: 3)..council = CouncilSession(number: 1, bill: bill.name, regionId: corp().regions.first.id, tick: 60);
        final won = voteCouncil(a, const {});
        final lost = voteCouncil(b, const {});
        expect(won.won, isTrue);
        expect(lost.won, isFalse);
        expect(won.message, contains(bill.wantPass ? 'принят' : 'провален'));
        expect(lost.message, contains(bill.wantPass ? 'провален' : 'принят'));
        String snap(WorldState w) {
          final r = w.regions.first;
          return '${r.regulation.round()} ${r.trace.round()} ${r.stance.round()} ${r.control.round()} '
              '${w.res.money.round()} ${w.res.data.round()}';
        }

        expect(snap(a), isNot(snap(b)));
      });
    }

    test('«Голосовать без подготовки» на карточке — голосование без карт', () {
      final w = corp(base: 5);
      final money = w.res.money;
      resolveDecision(w, w.pending.single.event.id, 0);
      expect(w.council, isNull);
      expect(w.councilCount, 1);
      expect(w.res.money, greaterThanOrEqualTo(money - 1e-6 - 25 * eraScale(w.era)));
    });

    test('совет не трогает ГСЧ мира и переживает сохранение', () {
      final w = corp();
      final rng = w.rngState;
      final copy = WorldState.fromJson(w.toJson());
      expect(copy.council!.bill, w.council!.bill);
      expect(copy.council!.regionId, w.council!.regionId);
      expect(copy.councilNext, w.councilNext);
      voteCouncil(w, {CouncilCard.lobby});
      expect(w.rngState, rng);
      final after = WorldState.fromJson(w.toJson());
      expect((after.council, after.councilCount), (null, 1));
    });
  });

  group('бот', () {
    test('перевес уже есть — карты не тратит', () {
      final w = corp(base: 5);
      expect(bestCouncilPlay(w), isEmpty);
    });

    test('берёт самый дешёвый выигрышный набор и свою черту охотнее', () {
      final w = corp(base: 3);
      final r = home(w);
      r.rivalControl[w.rivals.first.id] = 10;
      final plain = bestCouncilPlay(w);
      expect(councilVotes(w, r, plain), greaterThanOrEqualTo(councilMajority));
      expect(bestCouncilPlay(w, prefer: Habit.cunning), {CouncilCard.leak});
      expect(bestCouncilPlay(w, prefer: Habit.ambition), {CouncilCard.lobby});
    });

    test('выиграть не по карману — без карт', () {
      final w = corp(base: 1);
      w.res.money = 10;
      w.res.data = 10;
      expect(bestCouncilPlay(w), isEmpty);
    });
  });
}

/// Контроллер: заседание было последним решением — часы снова идут.
void councilClockTests() {
  test('после голосования часы сессии идут дальше, а не «ждут решения»', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final w = corp()..mode = GameMode.session;
    // директивы Кодекса уже взяты: экран Кодекса не перехватывает паузу
    w.codex.addAll({'startup': 'ghost', 'corporation': 'evolution'});
    SharedPreferences.setMockInitialValues({'voskhod_run_v1': jsonEncode(w.toJson())});
    final game = await GameController.create(enableAudio: false);
    addTearDown(game.dispose);
    game.setSpeed(1);
    // кадр сессии видит ждущее заседание и ставит паузу решения
    for (var i = 0; i < 20 && game.pauseReason != 'event'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(game.pauseReason, 'event');
    final r = await game.castCouncilVote(const {});
    expect(r.ok, isTrue);
    expect(game.world!.pending, isEmpty);
    // решений не осталось: пауза уже не «ждёт решения» (мир может встать
    // на конец цикла — это его собственная пауза)
    expect(game.pauseReason, isNot('event'));
  });
}
