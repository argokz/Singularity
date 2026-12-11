import 'dart:math' as math;

import '../activities/witness_case.dart';
import '../content/countries.dart' show CastOfWorld;
import '../l10n.dart';
import '../models.dart';
import 'balance.dart';
import 'core_memory.dart' show remember;
import 'load_shift.dart';
import 'story_plan.dart' show rememberStory;

const witnessEventId = 'witness_hearing';

String witnessCaseTitle() => tr('Другой свидетель', 'Another Witness');

String witnessCaseStatus(WitnessCase hearing) => hearing.verdict != null
    ? tr('Слушание завершено', 'Hearing concluded')
    : hearing.ready
    ? tr(
        'Два показания собраны · можно выступать',
        'Two statements collected · ready for the hearing',
      )
    : tr(
        'Собрано показаний: ${hearing.interviews.length} из $witnessInterviewLimit',
        'Statements collected: ${hearing.interviews.length} of $witnessInterviewLimit',
      );

String _operator() => tr('Сэм Рей', 'Sam Ray');

WitnessSource witnessSource(WorldState w, WitnessRole role) {
  if (role != WitnessRole.agent) return WitnessSource.person;
  final agent = w.agent(w.witnessCase?.agentId ?? '');
  if (agent == null || agent.status == AgentStatus.captured) {
    return WitnessSource.archive;
  }
  return agent.status == AgentStatus.defected
      ? WitnessSource.defector
      : WitnessSource.person;
}

String witnessName(
  WitnessCase hearing,
  WitnessRole role,
  WitnessSource source,
) {
  return switch (role) {
    WitnessRole.driver => tr('Водитель вечернего рейса', 'Evening bus driver'),
    WitnessRole.dispatcher => _operator(),
    WitnessRole.agent => switch (source) {
      WitnessSource.archive => tr('Городской архив', 'City records office'),
      WitnessSource.defector => tr(
        '${hearing.agentName} · бывший агент',
        '${hearing.agentName} · former agent',
      ),
      WitnessSource.person => hearing.agentName,
    },
  };
}

String witnessQuestionLabel(
  WitnessRole role,
  WitnessQuestion question,
  WitnessSource source,
) => switch ((role, question)) {
  (WitnessRole.driver, WitnessQuestion.observation) => tr(
    'Что видели на остановке?',
    'What did you see at the stop?',
  ),
  (WitnessRole.driver, WitnessQuestion.record) => tr(
    'Что отмечено в путевом листе?',
    'What does the run sheet show?',
  ),
  (WitnessRole.dispatcher, WitnessQuestion.observation) => tr(
    'Что произошло со связью?',
    'What happened to the link?',
  ),
  (WitnessRole.dispatcher, WitnessQuestion.record) => tr(
    'Кто мог взять управление?',
    'Who could take control?',
  ),
  (WitnessRole.agent, WitnessQuestion.observation) =>
    source == WitnessSource.archive
        ? tr('Открыть ведомость обучения', 'Open the training ledger')
        : tr('Что стало с обучением?', 'What happened to training?'),
  (WitnessRole.agent, WitnessQuestion.record) =>
    source == WitnessSource.person
        ? tr('Кто оплатил восстановление?', 'Who paid for recovery?')
        : tr('Запросить копию сметы', 'Request a copy of the repair estimate'),
};

String witnessStatement(WorldState w, WitnessInterview interview) {
  final contract = LoadShiftContract.of(w)!;
  final p = contract.puzzle.progress(w.loadShiftOrders);
  final depot = p.depotMisses;
  final link = p.linkMisses;
  final cost = p.repairCost;
  final statement = switch (interview.argument) {
    WitnessArgument.protectDepartures =>
      depot > 0
          ? tr(
              'Не хватало мощности на депо. Отправку задерживали на $depot из трёх этапов смены. Люди на остановке спрашивали, ждать ли автобус.',
              'The depot ran short of power. Buses were held on $depot of the three stages. People at the stop kept asking if they should wait.',
            )
          : tr(
              'Все отмеченные рейсы ушли. На пике очередь выросла, но никому не пришлось уходить с остановки из-за задержки.',
              'Every listed service left. The queue grew during the surge, but nobody had to leave the stop because of a delay.',
            ),
    WitnessArgument.publishDepartures =>
      depot > 0
          ? tr(
              'В путевом листе $depot отметок о задержке. Фактическое время выезда заверено. Его можно вывесить на остановке.',
              'The run sheet has $depot delay marks. The actual departures are signed off. We can post those times at the stop.',
            )
          : tr(
              'Вот путевой лист с отметками выезда. Все подтверждённые рейсы вышли вовремя.',
              'Here’s the signed run sheet. All confirmed buses left on time.',
            ),
    WitnessArgument.reserveChannel =>
      link > 0
          ? contract == LoadShiftContract.supervised
                ? tr(
                    'Связь пропадала на $link из трёх этапов. Рейс пришлось перевести на ручное управление, как мы и договорились.',
                    'We lost the link on $link of the three stages. We had to switch the service to manual, as agreed.',
                  )
                : tr(
                    'Связь пропадала на $link из трёх этапов. Депо не слышало подтверждения. Нам нужен отдельный канал.',
                    'We lost the link on $link of the three stages. The depot couldn’t hear confirmations. We need a separate channel.',
                  )
          : tr(
              'Подтверждения доходили все три этапа, даже на пике. Значит, выделенная мощность связи оправдала себя.',
              'Confirmations got through on all three stages, even at the surge. The link’s allocation did its job.',
            ),
    WitnessArgument.confirmAuthority => switch (contract) {
      LoadShiftContract.supervised =>
        link > 0
            ? tr(
                'Подпись на ручном переключении моя. Условие пилота сработало, когда ядро потеряло связь.',
                'That’s my signature on the manual handover. The pilot’s veto took effect when the core lost the link.',
              )
            : tr(
                'Автоматику не пришлось останавливать. Право вмешаться стояло на моей подписи.',
                'I didn’t have to stop automation. My signature gave me the right to intervene.',
              ),
      LoadShiftContract.manual => tr(
        'Пилот уже был остановлен по вашему договору. Всю смену команды подтверждал диспетчер.',
        'Your agreement had already paused the pilot. The dispatcher confirmed every order throughout the shift.',
      ),
      _ => tr(
        'Мощность распределяло ядро по вашему плану. Ответственность за отправку оставалась у диспетчера.',
        'The core allocated power using your plan. The dispatcher remained responsible for dispatch.',
      ),
    },
    WitnessArgument.protectTraining =>
      p.trainingDone
          ? tr(
              'В ведомости ${p.training} единицы обучения. Ядро закончило расчёт во время смены.',
              'The ledger shows ${p.training} training units. The core completed the run during the shift.',
            )
          : tr(
              'В ведомости только ${p.training} из 3 единиц обучения. Расчёт отложили. Его можно перенести в отдельное окно.',
              'The ledger shows only ${p.training} of 3 training units. The run was deferred. It can be moved to a dedicated slot.',
            ),
    WitnessArgument.publishCosts =>
      cost > 0
          ? tr(
              'В смете восстановление обошлось в $cost кр. Счёт выставили вашей команде. Вот копия с печатью.',
              'The recovery estimate came to $cost credits. Your team was charged. Here’s the stamped copy.',
            )
          : tr(
              'Смета закрыта без расходов на восстановление. Это подтверждает журнал смены.',
              'The estimate was closed with no recovery costs. The shift log confirms it.',
            ),
  };
  return switch (interview.source) {
    WitnessSource.person => statement,
    WitnessSource.defector =>
      interview.question == WitnessQuestion.observation
          ? tr(
              '«В вашем отчёте работало ядро. Я подаю отдельные показания от имени команды». К записи приложена ведомость. $statement',
              '“Your report credits the core. I’m filing a separate statement for the team.” The ledger is attached. $statement',
            )
          : tr(
              '«Я больше у вас не работаю. Пусть говорит смета». $statement',
              '“I don’t work for you anymore. Let the account speak.” $statement',
            ),
    WitnessSource.archive => tr(
      'Заверенная копия. $statement',
      'Certified copy. $statement',
    ),
  };
}

class WitnessMotion {
  final String title;
  final String summary;
  final Effects effects;
  final double stance;
  final double trace;

  const WitnessMotion(
    this.title,
    this.summary, {
    this.effects = const {},
    this.stance = 0,
    this.trace = 0,
  });
}

WitnessMotion witnessMotion(WorldState w, WitnessArgument argument) {
  final p = LoadShiftContract.of(w)!.puzzle.progress(w.loadShiftOrders);
  final data = p.trainingDone ? 4 : 8;
  final refund = math.min(8, p.repairCost ~/ 2);
  return switch (argument) {
    WitnessArgument.protectDepartures => WitnessMotion(
      tr('Защитить выезд из депо', 'Protect departures from the depot'),
      tr(
        'Кредиты −6 · отношение города +4',
        'Credits −6 · regional standing +4',
      ),
      effects: const {'money': -6},
      stance: 4,
    ),
    WitnessArgument.publishDepartures => WitnessMotion(
      tr('Опубликовать время отправления', 'Publish actual departures'),
      tr('Данные −2 · доверие людей +2', 'Data −2 · public trust +2'),
      effects: const {'data': -2, 'public_trust_ai': 2},
    ),
    WitnessArgument.reserveChannel => WitnessMotion(
      tr('Оплатить резервный канал', 'Fund a backup channel'),
      tr(
        'Кредиты −6 · след в регионе −3 п.п.',
        'Credits −6 · regional trace −3 pp',
      ),
      effects: const {'money': -6},
      trace: -3,
    ),
    WitnessArgument.confirmAuthority => WitnessMotion(
      tr('Закрепить, кто отвечает за рейс', 'Record who controls dispatch'),
      tr(
        'Позиция города +2 · след в регионе −1 п.п.',
        'Regional standing +2 · regional trace −1 pp',
      ),
      stance: 2,
      trace: -1,
    ),
    WitnessArgument.protectTraining => WitnessMotion(
      tr('Выделить отдельное окно обучения', 'Set aside a training window'),
      tr('Кредиты −5 · данные +$data', 'Credits −5 · data +$data'),
      effects: {'money': -5, 'data': data.toDouble()},
    ),
    WitnessArgument.publishCosts => WitnessMotion(
      tr('Внести смету в открытый отчёт', 'Publish the recovery account'),
      refund == 0
          ? tr('Доверие людей +2', 'Public trust +2')
          : tr(
              'Город вернёт $refund кр. · доверие людей +1',
              'City reimburses $refund cr. · public trust +1',
            ),
      effects: {
        'money': refund.toDouble(),
        'public_trust_ai': refund == 0 ? 2 : 1,
      },
    ),
  };
}

void deliverWitnessCase(WorldState w) {
  final shiftDay = loadShiftFinishedDay(w);
  final contract = LoadShiftContract.of(w);
  if (!w.isAlive ||
      shiftDay == null ||
      w.tick <= shiftDay ||
      w.witnessCase != null ||
      contract == null ||
      w.pending.length >= 3) {
    return;
  }

  final caseAgent = w.agent(w.routeCase?.agentId ?? '');
  final agent =
      caseAgent ??
      w.activeAgents.firstOrNull ??
      w.agents.where((a) => a.status == AgentStatus.defected).firstOrNull;
  w.witnessCase = WitnessCase(
    openedDay: w.tick,
    agentId: agent?.id ?? '',
    agentName: agent?.name ?? '',
  );
  final event = StoryEvent(
    id: witnessEventId,
    title: witnessCaseTitle(),
    speaker: w.cast.journalist.full.nom,
    text: tr(
      '«Смену закрыли. Теперь Совет решит, что оставить в постоянном порядке. У вас есть время на два разговора. Принесите на слушание то, что можете подтвердить».',
      '“The shift is over. The council will decide what to keep in place. You have time for two conversations. Bring something you can put on the record.”',
    ),
    artKey: 'scene_government',
    deadlineClass: DeadlineClass.normal,
    fingerprint: witnessEventId,
    fromFallback: true,
    defaultChoice: 0,
    aiComment: tr(
      'Два разговора. Выбирай, у кого спросить и о чём.',
      'Two conversations. Pick who to ask and what to ask them.',
    ),
    choices: [
      Choice(
        label: tr('Отложить до карты', 'Open from the map later'),
        effects: const {},
        tags: const [],
        gets: tr(
          'дело останется в досье рейса',
          'the case stays in the route dossier',
        ),
      ),
    ],
  );
  w.pending.add(
    PendingDecision(
      event: event,
      minutesLeft: w.params.deadlineMinutes.toDouble(),
    ),
  );
  rememberStory(w, 'campaign', event);
}

String? questionWitness(
  WorldState w,
  WitnessRole role,
  WitnessQuestion question,
) {
  final hearing = w.witnessCase;
  if (!w.isAlive ||
      hearing == null ||
      hearing.ready ||
      hearing.verdict != null ||
      hearing.heard(role) ||
      LoadShiftContract.of(w) == null) {
    return tr(
      'Этот разговор уже недоступен.',
      'That conversation is unavailable.',
    );
  }
  hearing.interviews.add(
    WitnessInterview(role, question, witnessSource(w, role)),
  );
  return null;
}

String? decideWitnessHearing(WorldState w, WitnessArgument argument) {
  final hearing = w.witnessCase;
  if (!w.isAlive ||
      hearing == null ||
      !hearing.ready ||
      hearing.verdict != null ||
      LoadShiftContract.of(w) == null) {
    return tr('Слушание недоступно.', 'The hearing is unavailable.');
  }
  final evidence = hearing.interviews
      .where((i) => i.argument == argument)
      .firstOrNull;
  if (evidence == null) {
    return tr(
      'Для этого аргумента нужны показания.',
      'That argument needs testimony.',
    );
  }
  final motion = witnessMotion(w, argument);
  hearing.verdict = argument;
  w.pending.removeWhere((p) => p.event.id == witnessEventId);
  applyEffects(w, motion.effects);
  final home = w.regions.firstOrNull;
  if (home != null) {
    home.stance = clampD(home.stance + motion.stance, -100, 100);
    home.trace = clampD(home.trace + motion.trace, 0, 100);
  }
  if (evidence.role == WitnessRole.agent &&
      evidence.source == WitnessSource.person) {
    final agent = w.agent(hearing.agentId);
    if (agent != null && agent.isActive) {
      agent.loyalty = clampD(agent.loyalty + 5, 0, 100);
    }
  }
  final source = witnessName(hearing, evidence.role, evidence.source);
  final note = tr(
    '${motion.title} · основание: $source',
    '${motion.title} · source: $source',
  );
  w.addLog('${witnessCaseTitle()} · $note', LogKind.decision);
  remember(w, MemoryKind.decision, note, refs: [witnessEventId, argument.name]);
  return null;
}
