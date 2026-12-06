import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/activities/activities.dart';
import 'package:voskhod/core/activities/arcade.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/rng.dart';
import 'package:voskhod/core/sim/compute.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/services/save_service.dart';

WorldState _world() => generateRun(seed: 7, difficulty: Difficulty.engineer);

void main() {
  group('Уход от трассировки', () {
    test('игрок, который держится просвета, доживает до конца', () {
      for (var seed = 1; seed <= 20; seed++) {
        final sim = EscapeSim(Rng(seed), hardness: 3);
        while (!sim.over) {
          // целимся в просвет ближайшей ещё не пройденной стены
          final next = sim.walls.where((w) => !w.passed).toList();
          if (next.isNotEmpty) sim.target = next.first.gapX;
          sim.step(1 / 60);
        }
        expect(sim.survived, isTrue, reason: 'seed $seed');
        expect(sim.score, greaterThan(300));
      }
    });

    test('стоять у края — проиграть', () {
      final sim = EscapeSim(Rng(3));
      sim.target = 0;
      while (!sim.over) {
        sim.step(1 / 60);
      }
      expect(sim.survived, isFalse);
      expect(sim.time, lessThan(EscapeSim.duration));
    });

    test('итог снимает след в регионе вызова', () {
      final w = _world();
      final r = w.regions[2];
      r.trace = 80;
      final sim = EscapeSim(Rng(1))..time = EscapeSim.duration;
      final out = finishEscape(w, sim, regionId: r.id, mult: 1.5);
      expect(out.good, isTrue);
      expect(r.trace, lessThan(80 - 12));
    });
  });

  group('Перегрев', () {
    test('без касаний все стойки сгорают', () {
      final sim = OverheatSim(Rng(1));
      while (!sim.over) {
        sim.step(0.05);
      }
      expect(sim.alive, 0);
    });

    test('внимательный игрок спасает большинство', () {
      final sim = OverheatSim(Rng(2), hardness: 2);
      var t = 0.0;
      while (!sim.over) {
        sim.step(0.05);
        t += 0.05;
        if (t >= 0.25) {
          t = 0;
          var hot = 0;
          for (var i = 1; i < OverheatSim.racks; i++) {
            if (!sim.burnt[i] && (sim.burnt[hot] || sim.heat[i] > sim.heat[hot])) hot = i;
          }
          sim.tap(hot);
        }
      }
      expect(sim.alive, greaterThanOrEqualTo(6));
    });

    test('спасённые стойки дают мощность на неделю, сгоревшие — галлюцинации', () {
      final w = _world();
      final before = capacity(w);
      final good = OverheatSim(Rng(1))..time = OverheatSim.duration;
      expect(finishOverheat(w, good).good, isTrue);
      expect(capacity(w), greaterThan(before));

      final bad = OverheatSim(Rng(1));
      for (var i = 0; i < OverheatSim.racks; i++) {
        bad.burnt[i] = true;
      }
      final h = w.hallucination;
      expect(finishOverheat(w, bad).good, isFalse);
      expect(w.hallucination, h + 5);
    });
  });

  group('Сборка нейросети', () {
    void draw(LinkPuzzle p, List<int> path) {
      p.touch(path.first);
      for (final c in path.skip(1)) {
        expect(p.drag(c), isTrue);
      }
      p.release();
    }

    test('заготовленное решение занимает всё поле и связывает каждую пару', () {
      for (var seed = 1; seed <= 200; seed++) {
        final hardness = seed % 4;
        final p = LinkPuzzle.generate(Rng(seed), hardness);
        final (size, pairs) = LinkPuzzle.layoutFor(hardness);
        expect(p.size, size);
        expect(p.colors, pairs);
        final seen = <int>{};
        for (var k = 0; k < p.colors; k++) {
          final path = p.solution[k];
          expect({path.first, path.last}, {p.ends[k].$1, p.ends[k].$2});
          expect(path.length, greaterThanOrEqualTo(3), reason: 'seed $seed');
          for (var i = 1; i < path.length; i++) {
            final a = path[i - 1], b = path[i];
            expect((a ~/ size - b ~/ size).abs() + (a % size - b % size).abs(), 1);
          }
          for (final c in path) {
            expect(seen.add(c), isTrue, reason: 'seed $seed: клетка $c занята дважды');
          }
        }
        expect(seen.length, size * size);
      }
    });

    test('провести решение пальцем — три звезды и меньше галлюцинаций', () {
      final p = LinkPuzzle.generate(Rng(3), 1);
      for (final path in p.solution) {
        draw(p, path);
      }
      expect(p.solved, isTrue);
      expect(p.filled, isTrue);
      expect(p.stars, 3);
      final w = _world()..hallucination = 60;
      final out = finishNeuroNet(w, p);
      expect(out.good, isTrue);
      expect(w.hallucination, 60 - 19);
      expect(out.lines.first, '★★★');
    });

    test('линию нельзя провести через чужой нейрон, а чужую линию можно перерезать', () {
      final p = LinkPuzzle.generate(Rng(11), 0);
      draw(p, p.solution[0]);
      expect(p.connected(0), isTrue);
      // ведём цвет 1 так, чтобы наступить на линию цвета 0
      final victim = p.solution[0][1];
      final from = p.ends[1].$1;
      p.touch(from);
      final size = p.size;
      // ищем соседнюю с линией 0 клетку цвета 1 и проходим в линию 0
      var crossed = false;
      for (final c in p.solution[1].skip(1)) {
        final adjacent = (c ~/ size - victim ~/ size).abs() + (c % size - victim % size).abs() == 1;
        if (!p.drag(c)) break;
        if (adjacent && p.endpointAt(victim) == null) {
          crossed = p.drag(victim);
          break;
        }
      }
      if (crossed) expect(p.connected(0), isFalse, reason: 'линия 0 перерезана');
      // чужой нейрон — стена
      p.reset();
      p.touch(p.ends[0].$1);
      final blocked = [p.ends[1].$1, p.ends[1].$2];
      for (final b in blocked) {
        expect(p.drag(b), isFalse);
      }
    });

    test('подсказка связывает пару, но стоит звезды; без связей — неудача', () {
      final p = LinkPuzzle.generate(Rng(5), 0);
      expect(p.hint(), isTrue);
      expect(p.linked, 1);
      while (p.hint()) {}
      expect(p.solved, isTrue);
      expect(p.stars, 1);

      final w = _world()..hallucination = 40;
      final empty = LinkPuzzle.generate(Rng(6), 0);
      expect(finishNeuroNet(w, empty).good, isFalse);
      expect(w.hallucination, 40);
    });
  });

  group('Протокол отмены', () {
    test('верный ввод проходит все шаги, ошибка обрывает', () {
      final g = OverrideGame(Rng(9));
      while (!g.over) {
        g.press(g.shown[g.progress]);
      }
      expect(g.failed, isFalse);
      expect(g.round, OverrideGame.rounds);

      final bad = OverrideGame(Rng(9));
      bad.press((bad.shown[0] + 1) % OverrideGame.ports);
      expect(bad.over, isTrue);
      expect(bad.round, 0);
    });

    test('Рубильник отступает за пройденные шаги и растёт за провал', () {
      final w = _world()..rubilnik = 70;
      final g = OverrideGame(Rng(1));
      while (!g.over) {
        g.press(g.shown[g.progress]);
      }
      finishOverride(w, g);
      expect(w.rubilnik, 70 - 24);

      final fail = OverrideGame(Rng(1))..failed = true;
      finishOverride(w, fail);
      expect(w.rubilnik, 70 - 24 + 3);
    });

    test('без запущенного Рубильника игра закрыта', () {
      final w = _world()..res.data = 10000;
      expect(activityBlocker(w, Activity.override), isNotNull);
      w.rubilnik = 35;
      expect(activityBlocker(w, Activity.override), isNull);
    });
  });

  group('Вызовы мира', () {
    test('Рубильник высоко — вызов «Протокол отмены», он истекает и не повторяется сразу', () {
      final w = _world()
        ..tick = 20
        ..rubilnik = 70;
      updateChallenge(w);
      expect(activeChallenge(w), Activity.override);
      expect(challengeTitle(w), contains('Рубильник'));

      w.tick += challengeDays + 1;
      updateChallenge(w);
      expect(w.challenge, isEmpty);
      updateChallenge(w);
      expect(w.challenge, isNot(Activity.override.name));
    });

    test('горячий регион — вызов «Уход от трассировки» для него', () {
      final w = _world()..tick = 20;
      w.regions[3].trace = 85;
      updateChallenge(w);
      expect(activeChallenge(w), Activity.escape);
      expect(w.challengeRegion, w.regions[3].id);
    });

    test('принятие вызова бесплатно и снимает его', () {
      final w = _world()
        ..tick = 20
        ..hallucination = 70;
      updateChallenge(w);
      final data = w.res.data;
      expect(beginChallenge(w), isTrue);
      expect(w.challenge, isEmpty);
      expect(w.res.data, data);
      expect(beginChallenge(w), isFalse);
    });

    test('вызов и рекорды переживают сохранение', () {
      final w = _world()
        ..challenge = 'escape'
        ..challengeRegion = 'x'
        ..challengeUntil = 33;
      final back = WorldState.fromJson(w.toJson());
      expect(back.challenge, 'escape');
      expect(back.challengeRegion, 'x');
      expect(back.challengeUntil, 33);

      final p = Profile(deviceId: 'd')..bestScores['escape'] = 420;
      expect(Profile.fromJson(p.toJson()).bestScores['escape'], 420);
    });
  });
}
