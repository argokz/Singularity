import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/activities/load_shift.dart';
import 'package:voskhod/core/activities/witness_case.dart';
import 'package:voskhod/core/l10n.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/actions.dart';
import 'package:voskhod/core/sim/ai_mind.dart';
import 'package:voskhod/core/sim/load_shift.dart';
import 'package:voskhod/core/sim/route_signature.dart';
import 'package:voskhod/core/sim/witness_hearing.dart';

import 'load_shift_test.dart' show startShift;
import 'route_signature_test.dart' show restore;

WorldState finishedShift({
  bool depotMiss = false,
  bool linkMiss = false,
  bool trained = false,
  bool supervised = true,
}) {
  final world = startShift(RouteSignatureVerdict.pilot, spare: supervised);
  final puzzle = LoadShiftContract.of(world)!.puzzle;
  for (var i = 0; i < loadShiftTurns; i++) {
    final needs = puzzle.need(i);
    final peak = puzzle.isSurge(i);
    final error = submitLoadShiftOrder(
      world,
      i,
      LoadShiftOrder(
        depot: needs.depot - (peak && depotMiss ? 1 : 0),
        link: needs.link - (peak && linkMiss ? 1 : 0),
        training: peak && trained ? 3 : 0,
        pauseExport: peak && trained,
      ),
    );
    if (error != null) throw StateError(error);
  }
  return world;
}

void main() {
  tearDown(() => L.lang = Lang.ru);

  test(
    'приглашение приходит на следующий день, отказ оставляет папку на карте',
    () {
      final w = finishedShift();
      deliverWitnessCase(w);
      expect(w.witnessCase, isNull);
      w.tick++;
      deliverWitnessCase(w);
      final event = w.pending
          .singleWhere((p) => p.event.id == witnessEventId)
          .event;
      expect(aiOwnChoiceFits(event), isFalse);
      final habits = Map.of(w.habits);
      resolveDecision(w, witnessEventId, 0, timedOut: true);
      deliverWitnessCase(w);
      expect(w.pending.where((p) => p.event.id == witnessEventId), isEmpty);
      expect(w.habits, habits);
      expect(
        questionWitness(w, WitnessRole.driver, WitnessQuestion.record),
        isNull,
      );
      expect(w.witnessCase!.interviews, hasLength(1));
      expect(
        decideWitnessHearing(w, WitnessArgument.publishDepartures),
        isNotNull,
      );
      expect(w.witnessCase!.verdict, isNull);
    },
  );

  for (final depotMiss in [false, true]) {
    for (final linkMiss in [false, true]) {
      for (final trained in [false, true]) {
        test(
          'все пары вопросов и аргументов · депо $depotMiss, связь $linkMiss, обучение $trained',
          () {
            final base = finishedShift(
              depotMiss: depotMiss,
              linkMiss: linkMiss,
              trained: trained,
            );
            base.agents.add(
              Agent(id: 'a', name: 'Дана Ким', cls: AgentClass.values.first),
            );
            base.tick++;
            deliverWitnessCase(base);
            var checked = 0;
            for (final first in WitnessRole.values) {
              for (final second in WitnessRole.values.where(
                (r) => r != first,
              )) {
                for (final q1 in WitnessQuestion.values) {
                  for (final q2 in WitnessQuestion.values) {
                    final w = restore(base);
                    expect(questionWitness(w, first, q1), isNull);
                    expect(questionWitness(w, first, q2), isNotNull);
                    expect(questionWitness(w, second, q2), isNull);
                    expect(w.witnessCase!.ready, isTrue);
                    final third = WitnessRole.values.singleWhere(
                      (r) => r != first && r != second,
                    );
                    expect(questionWitness(w, third, q2), isNotNull);
                    final interviews = w.witnessCase!.interviews;
                    expect(interviews.map((i) => i.role), [first, second]);
                    final unavailable = WitnessArgument.forInterview(third, q1);
                    expect(decideWitnessHearing(w, unavailable), isNotNull);

                    for (final interview in interviews) {
                      final copy = restore(w);
                      final argument = interview.argument;
                      final motion = witnessMotion(copy, argument);
                      final money = copy.res.money;
                      final data = copy.res.data;
                      final loyalty = copy.agent('a')!.loyalty;
                      final stance = copy.regions.first.stance;
                      final statement = witnessStatement(copy, interview);
                      expect(statement, isNotEmpty);
                      expect(decideWitnessHearing(copy, argument), isNull);
                      expect(
                        copy.res.money,
                        closeTo(money + (motion.effects['money'] ?? 0), 0.001),
                      );
                      expect(
                        copy.res.data,
                        closeTo(data + (motion.effects['data'] ?? 0), 0.001),
                      );
                      expect(
                        copy.regions.first.stance,
                        clampD(stance + motion.stance, -100, 100),
                      );
                      expect(
                        copy.agent('a')!.loyalty,
                        loyalty + (interview.role == WitnessRole.agent ? 5 : 0),
                      );
                      final saved = restore(copy);
                      expect(saved.witnessCase!.verdict, argument);
                      expect(
                        saved.pending.where(
                          (p) => p.event.id == witnessEventId,
                        ),
                        isEmpty,
                      );
                      expect(decideWitnessHearing(saved, argument), isNotNull);
                      expect(saved.res.money, copy.res.money);
                      checked++;
                    }
                  }
                }
              }
            }
            expect(checked, 48);
          },
        );
      }
    }
  }

  test(
    'показания различают задержку, ручное переключение, расходы и обучение',
    () {
      final clean = finishedShift(trained: true);
      final failed = finishedShift(depotMiss: true, linkMiss: true);
      final manual = finishedShift(linkMiss: true, supervised: false);
      String heard(WorldState w, WitnessRole role, WitnessQuestion q) =>
          witnessStatement(w, WitnessInterview(role, q, WitnessSource.person));
      expect(
        heard(clean, WitnessRole.driver, WitnessQuestion.observation),
        contains('Все отмеченные рейсы ушли'),
      );
      expect(
        heard(failed, WitnessRole.driver, WitnessQuestion.observation),
        contains('задерживали на 1'),
      );
      expect(
        heard(failed, WitnessRole.dispatcher, WitnessQuestion.observation),
        contains('перевести на ручное управление'),
      );
      expect(
        heard(manual, WitnessRole.dispatcher, WitnessQuestion.record),
        contains('Пилот уже был остановлен'),
      );
      expect(
        heard(clean, WitnessRole.agent, WitnessQuestion.observation),
        contains('закончило расчёт'),
      );
      expect(
        heard(failed, WitnessRole.agent, WitnessQuestion.observation),
        contains('Расчёт отложили'),
      );
      expect(
        heard(failed, WitnessRole.agent, WitnessQuestion.record),
        contains('14 кр.'),
      );
      expect(
        witnessMotion(failed, WitnessArgument.publishCosts).effects['money'],
        7,
      );
      L.lang = Lang.en;
      expect(
        heard(failed, WitnessRole.agent, WitnessQuestion.record),
        contains('14 credits'),
      );
    },
  );

  test('источник сохраняется: перебежчик, затем архив, а прежний протокол не переписывается', () {
    final w = finishedShift(depotMiss: true);
    w.agents.add(
      Agent(
        id: 'a',
        name: 'Дана Ким',
        cls: AgentClass.values.first,
        status: AgentStatus.defected,
      ),
    );
    w.tick++;
    deliverWitnessCase(w);
    expect(
      questionWitness(w, WitnessRole.agent, WitnessQuestion.record),
      isNull,
    );
    final saved = restore(w);
    saved.agent('a')!.status = AgentStatus.captured;
    final interview = saved.witnessCase!.interviews.single;
    expect(interview.source, WitnessSource.defector);
    expect(
      witnessStatement(saved, interview),
      contains('Я больше у вас не работаю'),
    );
    expect(witnessSource(saved, WitnessRole.agent), WitnessSource.archive);
    expect(
      questionWitness(saved, WitnessRole.driver, WitnessQuestion.record),
      isNull,
    );
    expect(decideWitnessHearing(saved, WitnessArgument.publishCosts), isNull);
    expect(saved.agent('a')!.loyalty, w.agent('a')!.loyalty);

    final noAgent = finishedShift(trained: false);
    noAgent.tick++;
    deliverWitnessCase(noAgent);
    expect(
      questionWitness(noAgent, WitnessRole.agent, WitnessQuestion.observation),
      isNull,
    );
    final archive = noAgent.witnessCase!.interviews.single;
    expect(archive.source, WitnessSource.archive);
    expect(witnessStatement(noAgent, archive), startsWith('Заверенная копия'));
  });
}
