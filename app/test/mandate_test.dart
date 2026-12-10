import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/campaign.dart';
import 'package:voskhod/core/content/endings.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/balance.dart';
import 'package:voskhod/core/sim/mandate.dart';
import 'package:voskhod/core/sim/run_generator.dart';

/// «Сингулярность» с первым предложением сферы в очереди.
WorldState sing({int seed = 23, double trust = 70}) {
  final w = generateRun(seed: seed, difficulty: Difficulty.engineer)
    ..era = Era.singularity
    ..tick = 150;
  w.pending.clear();
  w.globals.publicTrustAi = trust;
  for (final r in w.regions) {
    r.control = 30;
    r.rivalControl.clear();
    r.trace = 10;
  }
  w.mandateNext = w.tick;
  deliverMandate(w);
  return w;
}

PendingDecision card(WorldState w) => w.pending.firstWhere((p) => isMandateCard(p.event.id));

void main() {
  group('предложения сфер', () {
    test('только в «Сингулярности»: первое — через несколько дней после начала эпохи', () {
      final w = generateRun(seed: 5, difficulty: Difficulty.engineer)..tick = 100;
      w.pending.clear();
      deliverMandate(w);
      expect(w.mandateNext, 0);
      w.era = Era.singularity;
      deliverMandate(w);
      expect(w.mandateNext, 100 + mandateFirstDays);
      expect(w.pending, isEmpty);
    });

    test('рост «во всех регионах» честно исключает закрытые цензурой', () {
      final w = sing();
      final closed = w.regions[2]..trace = 60;
      final e = localMandateCard(w, PlanetDomain.values.first);
      for (final c in e.choices) {
        expect(c.gets, contains(closed.name), reason: c.label);
        expect(c.gets, contains('кроме закрытых'), reason: c.label);
      }
      closed.trace = 10;
      final open = localMandateCard(w, PlanetDomain.values.first);
      expect(open.choices.first.gets, isNot(contains('кроме')));
    });

    test('карточка: сфера по порядку партии, три уровня власти, метка', () {
      final w = sing();
      final first = mandateOrder(w).first;
      final e = card(w).event;
      expect(e.id, mandateEventId(first));
      expect(campaignEventLabel(e), 'ПЛАНЕТАРНОЕ РЕШЕНИЕ');
      expect(e.title, '${first.emoji} ${first.title}: кому решать?');
      expect(e.choices.map((c) => c.label), [
        'Взять ${first.acc} целиком',
        'Советовать, а решают люди',
        'Взять тайно, через подрядчиков',
      ]);
      expect(e.defaultChoice, 1, reason: 'не решили — последнее слово за людьми');
      expect(e.text, contains('Люди уже доверили ядру 0 из 6 сфер'));
    });

    test('пока карточка ждёт — новой нет; потом раз в 8 дней, пока сферы не кончатся', () {
      final w = sing();
      w.tick = w.mandateNext;
      deliverMandate(w);
      expect(w.pending.where((p) => isMandateCard(p.event.id)), hasLength(1));
      for (var i = 0; i < PlanetDomain.values.length; i++) {
        resolveDecision(w, card(w).event.id, i % 3);
        w.tick = w.mandateNext;
        deliverMandate(w);
      }
      expect(w.mandates.length, PlanetDomain.values.length);
      expect(w.pending.where((p) => isMandateCard(p.event.id)), isEmpty);
      expect(mandateOrder(w).toSet(), PlanetDomain.values.toSet());
    });
  });

  group('решение', () {
    for (final (i, level) in MandateLevel.values.indexed) {
      test('${level.name}: проникновение во всех открытых регионах, запись и память', () {
        final w = sing();
        final d = mandateDomainOf(card(w).event.id)!;
        final before = {for (final r in w.regions) r.id: r.control};
        resolveDecision(w, card(w).event.id, i);
        expect(mandateOf(w, d), level);
        for (final r in w.regions) {
          expect(r.control, closeTo(before[r.id]! + mandateControlGain(level), 1e-6));
        }
        expect(w.memories.any((m) => m.refs.contains('mandate:${d.name}')), isTrue);
        expect(w.log.any((l) => l.text.startsWith('🌐 Ядро')), isTrue);
      });
    }

    test('полный контроль при низком доверии людей — протесты', () {
      final calm = sing(trust: 70);
      resolveDecision(calm, card(calm).event.id, 0);
      expect(calm.regions.first.trace, 10);
      final angry = sing(trust: 40);
      expect(card(angry).event.choices.first.gives, contains('будут протесты'));
      final morality = angry.morality;
      resolveDecision(angry, card(angry).event.id, 0);
      for (final r in angry.regions) {
        expect(r.trace, greaterThanOrEqualTo(15));
      }
      expect(angry.morality, lessThan(morality));
      expect(angry.log.any((l) => l.text.startsWith('📢 Люди вышли на улицы')), isTrue);
    });

    test('по таймауту ядро только советует', () {
      final w = sing();
      final d = mandateDomainOf(card(w).event.id)!;
      resolveDecision(w, card(w).event.id, 0, timedOut: true);
      expect(mandateOf(w, d), MandateLevel.help);
    });

    test('уровни учат своим чертам: целиком — амбиции, советом — заботе, тайно — хитрости', () {
      final w = sing();
      final e = card(w).event;
      Habit top(Choice c) {
        final s = habitSignals(clampEffects(c.effects, w.params, w.era), w.era, tags: c.tags ?? const []);
        return s.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
      }

      expect(e.choices.map(top), [Habit.ambition, Habit.care, Habit.cunning]);
    });
  });

  group('шкала и финал', () {
    test('счёт: доверенные сферы и взятые тайно — отдельно', () {
      final w = sing();
      w.mandates.addAll({'energy': 'full', 'medicine': 'help', 'payments': 'covert'});
      final s = mandateScore(w);
      expect((s.trusted, s.covert, s.decided), (2, 1, 3));
    });

    test('эпилог помнит, что люди доверили, а что ядро взяло тайно', () {
      final w = sing();
      expect(mandateEpilogue(w), isNull);
      w.mandates.addAll({'energy': 'full', 'medicine': 'help', 'payments': 'covert'});
      expect(mandateEpilogue(w),
          'Люди доверили ядру ⚡ энергосети, 🏥 медицину. Тайно ядро управляет 🏦 платежами.');
      w.status = RunStatus.won;
      expect(resolveEnding(w)!.epilogue, contains(mandateEpilogue(w)));
    });

    test('шкала переживает сохранение и не трогает ГСЧ мира', () {
      final w = sing();
      final rng = w.rngState;
      resolveDecision(w, card(w).event.id, 2);
      expect(w.rngState, rng);
      final copy = WorldState.fromJson(w.toJson());
      expect(copy.mandates, w.mandates);
      expect(copy.mandateNext, w.mandateNext);
    });
  });
}
