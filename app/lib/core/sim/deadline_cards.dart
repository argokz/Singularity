/// «Срок как решение» (эпизод ночного рейса 5): когда до отчёта партнёру или
/// до конца главы остаётся несколько дней, а дело не успевает, игра не молчит
/// таймером, а приносит карточку выбора — один раз на срок:
///
/// * попросить отсрочку — срок сдвигается (один раз за главу), но платите
///   🛡 маскировкой, 🤝 доверием к ИИ и 💰 деньгами;
/// * отправить предварительные данные — 📊 данные в обмен на частичный зачёт,
///   и черновик могут не принять (👁 след растёт);
/// * честно признать задержку — срок прежний, партнёр это запомнит.
///
/// Здесь же — строка «с возвращением» ([resumeLine]): что вы обещали, кто из
/// агентов в пути и какой срок ближе всего.
library;

import 'dart:math' as math;

import '../content/campaign.dart';
import '../content/countries.dart';
import '../content/world_content.dart';
import '../l10n.dart';
import '../models.dart';
import '../rng.dart';
import 'balance.dart';
import 'contracts.dart' show contractProgress;
import 'core_memory.dart';
import 'run_generator.dart';

/// За сколько дней до срока приходит карточка.
/// Шесть дней: успеваете решить, пока отсрочка ещё что-то меняет.
const deadlineCardLead = 6;

/// Отсрочка цели главы: на сколько дней сдвигается срок.
const goalExtensionDays = 5;

/// Цена отсрочки (и для обещания, и для главы). Отсрочка — не подарок:
/// маскировка и доверие к ИИ падают сразу, деньги — в масштабе эпохи. 🛡 и
/// 💰 умножаются на цену рычагов сложности (как выкуп доли и картель);
/// 🛡 — не больше предела одного эффекта сложности. Настроено ботом баланса
/// (`tool/balance_bot.dart`): игра с карточками не легче, чем была без них.
const extensionMaskCost = 14.0;
const extensionTrustCost = 8.0;
const extensionMoneyCost = 100.0;

/// Предварительные данные: цена в 📊 (в масштабе эпохи) и след, если
/// черновик не примут. Принятый черновик главы даёт половину отсрочки.
const preliminaryDataCost = 25.0;
const preliminaryTrace = 6.0;
const preliminaryMaskLoss = 3.0;
int get preliminaryGoalDays => (goalExtensionDays / 2).ceil();

/// Честное признание: доброта растёт, но партнёр разочарован — 🛡 падает
/// и следующая выплата урезана (💰 в масштабе эпохи и цены рычагов).
const admitMorality = 2.0;
const admitMaskLoss = 8.0;
const admitMoneyLoss = 60.0;

// Соль своего генератора: основной ГСЧ мира карточка не трогает.
const _draftSalt = 0x6b43a9b5;

const deadlineCardPrefix = 'deadline_';
bool isDeadlineCard(String id) => id.startsWith(deadlineCardPrefix);

String promiseDeadlineId(Era era) => '${deadlineCardPrefix}promise_${era.name}';
String goalDeadlineId(WorldState w) =>
    '${deadlineCardPrefix}goal_${w.era.name}_${w.chapter}';

/// Флаги решений по сроку главы (суффикс — эпоха и глава карточки).
String _goalFlag(String what, WorldState w) =>
    'goal_${what}_${w.era.name}_${w.chapter}';
String goalExtendedFlag(WorldState w) => _goalFlag('extended', w);
String goalDraftFlag(WorldState w) => _goalFlag('draft', w);
String goalAdmittedFlag(WorldState w) => _goalFlag('admitted', w);
String _promiseDraftFlag(Era era) => 'campaign_draft_${era.name}';

enum DeadlineKind { promise, goal }

/// Срок под угрозой: какой, в какой эпохе и сколько дней осталось.
typedef DeadlineRisk = ({DeadlineKind kind, Era era, int left, String id});

/// Агент на задании, который вернётся раньше всех (ведущий, не «Вызволение»).
Agent? nearestReturningAgent(WorldState w) {
  Agent? best;
  for (final a in w.agents) {
    final m = a.mission;
    if (a.status != AgentStatus.mission || m == null) continue;
    if (m.leadId.isNotEmpty || m.type == MissionType.rescue) continue;
    if (best == null || m.endTick < best.mission!.endTick) best = a;
  }
  return best;
}

/// Обещание эпохи [era] ещё можно выполнить к сроку [due]?
bool _promiseOnTrack(WorldState w, Era era, int due) {
  if (era == Era.garage) {
    final a = nearestReturningAgent(w);
    return a != null && a.mission!.endTick <= due;
  }
  return false;
}

DeadlineRisk? _promiseRisk(WorldState w) {
  for (final era in campaignPromiseEras) {
    final due = campaignPromiseDue(w, era);
    final id = promiseDeadlineId(era);
    if (due == null ||
        w.flags.containsKey(id) ||
        campaignPromiseDelivered(w, era) ||
        campaignPromiseReported(w, era) ||
        w.flags.containsKey(campaignPartialFlag(era))) {
      continue;
    }
    final left = due - w.tick;
    if (left < 1 || left > deadlineCardLead) continue;
    if (_promiseOnTrack(w, era, due)) continue;
    return (kind: DeadlineKind.promise, era: era, left: left, id: id);
  }
  return null;
}

DeadlineRisk? _goalRisk(WorldState w) {
  final id = goalDeadlineId(w);
  if (w.flags.containsKey(id) || goalProgress(w) >= 1) return null;
  final left = w.goal.deadlineTick - w.tick;
  if (left < 1 || left > deadlineCardLead) return null;
  return (kind: DeadlineKind.goal, era: w.era, left: left, id: id);
}

/// Срок, который сейчас под угрозой и о котором карточки ещё не было.
DeadlineRisk? deadlineAtRisk(WorldState w) {
  if (!w.isAlive) return null;
  return _promiseRisk(w) ?? _goalRisk(w);
}

/// «1 день», «3 дня», «6 дней».
String ruDays(int n) {
  final m10 = n % 10, m100 = n % 100;
  final word = m10 == 1 && m100 != 11
      ? 'день'
      : m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)
      ? 'дня'
      : 'дней';
  return '$n $word';
}

/// «день», «два дня», «четыре дня», «6 дней» — для живой речи.
String ruDaysSpoken(int n) => switch (n) {
  1 => 'день',
  2 => 'два дня',
  3 => 'три дня',
  4 => 'четыре дня',
  _ => ruDays(n),
};

/// Дни на текущем языке: «3 дня» / «3 days».
String _days(int n) => L.en ? '$n ${n == 1 ? 'day' : 'days'}' : ruDays(n);

/// Дни для живой речи на текущем языке.
String _daysSpoken(int n) => L.en ? _days(n) : ruDaysSpoken(n);

String _scene(Era era) => switch (era) {
  Era.garage => 'scene_garage',
  Era.startup => 'scene_office',
  Era.corporation => 'scene_datacenter',
  Era.singularity => 'scene_singularity',
};

/// Кто решает об отсрочке главы: в «Гараже» — проводник, дальше — фонд.
CastMember _goalPartner(WorldState w) =>
    w.era == Era.garage ? w.cast.guide : w.cast.investor;

/// Шанс, что предварительные данные примут (детерминированно по миру).
double draftChance(WorldState w, DeadlineRisk risk) {
  if (risk.kind == DeadlineKind.goal) {
    return clampD(goalProgress(w), 0.15, 0.85);
  }
  if (risk.era == Era.garage) {
    return nearestReturningAgent(w) != null ? 0.7 : 0.45;
  }
  final c = w.contract;
  final share = c == null || c.target <= 0
      ? 0.0
      : contractProgress(w, c) / c.target;
  return clampD(0.35 + share * 0.4, 0.35, 0.75);
}

double _leverScale(WorldState w) => eraScale(w.era) * w.params.leverCostMult;

double _maskCost(WorldState w, double base) =>
    math.min(base * w.params.leverCostMult, w.params.maxEffect.toDouble());

Effects _extensionCost(WorldState w) => {
  'mask': -_maskCost(w, extensionMaskCost),
  'public_trust_ai': -extensionTrustCost,
  'money': -extensionMoneyCost * _leverScale(w),
};

Effects _draftCost(WorldState w) => {
  'data': -preliminaryDataCost * eraScale(w.era),
};

/// Урезанная выплата не загоняет в долг: партнёр не доплачивает, но и не
/// забирает больше, чем у вас есть.
Effects _admitEffects(WorldState w) {
  final cut = math.min(admitMoneyLoss * _leverScale(w), math.max(0.0, w.res.money));
  return {
    'morality': admitMorality,
    'mask': -_maskCost(w, admitMaskLoss),
    if (cut > 0) 'money': -cut,
  };
}

/// Карточка срока под угрозой (или null).
StoryEvent? deadlineCard(WorldState w) {
  final risk = deadlineAtRisk(w);
  if (risk == null) return null;
  return risk.kind == DeadlineKind.promise
      ? _promiseCard(w, risk)
      : _goalCard(w, risk);
}

/// Свободный агент, который ещё успеет вернуться с задания к сроку
/// «Гаража» (самое короткое задание его класса не длиннее [left] дней).
Agent? agentWhoCanStillMakeIt(WorldState w, int left) {
  for (final a in w.agents) {
    if (!a.isIdle) continue;
    final fastest = agentClasses[a.cls]!.missions
        .where((t) => t != MissionType.rescue)
        .map((t) => missionInfos[t]!.duration)
        .fold<int?>(null, (m, d) => m == null || d < m ? d : m);
    if (fastest != null && fastest <= left) return a;
  }
  return null;
}

/// Флаг варианта «Отправлю агента сейчас» (срок прежний, без цены).
String promiseSelfSendFlag(Era era) => 'campaign_selfsend_${era.name}';

StoryEvent _promiseCard(WorldState w, DeadlineRisk risk) {
  final era = risk.era;
  final partner = campaignPromisePartner(w, era);
  final she = era == Era.garage;
  // задание ещё успевает: первым — бесплатный вариант «успею сам»
  final sender = era == Era.garage ? agentWhoCanStillMakeIt(w, risk.left) : null;
  final String status;
  if (era == Era.garage) {
    final a = nearestReturningAgent(w);
    status = a == null
        ? tr('Ни один агент сейчас не на задании.', 'No agent is on a mission right now.')
        : tr('${a.name} вернётся через ${ruDays(a.mission!.endTick - w.tick)}.',
            '${a.name} returns in ${_days(a.mission!.endTick - w.tick)}.');
  } else {
    final c = w.contract;
    final percent = c == null
        ? 0
        : (contractProgress(w, c) / math.max(1e-9, c.target) * 100).floor();
    status = c == null
        ? tr('Контракта из ленты пока нет.', 'No Feed contract yet.')
        : tr('Контракт выполнен на $percent%.', 'The contract is $percent% done.');
  }
  final wants = she
      ? tr('Она ждёт первое успешное задание агента.',
          'She expects the first successful agent mission.')
      : tr('Фонд ждёт выполненный контракт.', 'The fund expects a completed contract.');
  return StoryEvent(
    id: risk.id,
    title: tr('Скоро отчёт ${partner.name.dat}', 'Report to ${partner.name.nom} Soon'),
    speaker: partner.full.nom,
    artKey: _scene(era),
    text: tr(
        'До отчёта ${partner.name.dat} — ${ruDays(risk.left)}. $status\n\n'
        '$wants Что ${she ? 'ей' : 'ему'} ответить?',
        'Your report to ${partner.name.nom} is due in ${_days(risk.left)}. $status\n\n'
        '$wants What will you tell ${she ? 'her' : 'him'}?'),
    deadlineClass: DeadlineClass.normal,
    fingerprint: risk.id,
    fromFallback: true,
    defaultChoice: sender == null ? 2 : 3,
    choices: [
      if (sender != null)
        Choice(
          label: tr('Успею: отправлю агента сегодня', 'I\'ll make it: sending an agent today'),
          effects: const {},
          setsFlags: [promiseSelfSendFlag(era)],
          tags: const [],
          gives: tr('ничего, но задание должно успеть и удаться',
              'nothing, but the mission must finish in time and succeed'),
          gets: tr('срок прежний; отправьте агента на вкладке «Агенты»',
              'same deadline; send an agent from the Agents tab'),
        ),
      Choice(
        label: tr('Попросить отсрочку на ${ruDays(campaignExtensionDays)}',
            'Ask for a $campaignExtensionDays-day extension'),
        effects: _extensionCost(w),
        setsFlags: [campaignExtendedFlag(era)],
        tags: const [],
        gives: tr('🛡 маскировку, 🤝 доверие к ИИ и 💰 деньги',
            '🛡 trust mask, 🤝 trust in AI and 💰 money'),
        gets: tr('срок отчёта +${ruDays(campaignExtensionDays)} (один раз)',
            'report deadline +${_days(campaignExtensionDays)} (once)'),
      ),
      Choice(
        label: tr('Отправить предварительные данные', 'Send preliminary data'),
        effects: _draftCost(w),
        setsFlags: [_promiseDraftFlag(era)],
        tags: const [],
        gives: tr('📊 данные; черновик могут не принять — 👁 след вырастет',
            '📊 data; the draft may be rejected — 👁 trace would grow'),
        gets: tr('частичный зачёт, если черновик примут', 'partial credit if the draft is accepted'),
      ),
      Choice(
        label: tr('Честно признать задержку', 'Honestly admit the delay'),
        effects: _admitEffects(w),
        setsFlags: [campaignAdmittedFlag(era)],
        tags: const [],
        gives: tr('🛡 маскировку и 💰 часть выплаты: ${partner.name.nom} '
            '${she ? 'разочарована' : 'разочарован'}',
            '🛡 trust mask and 💰 part of the payout: ${partner.name.nom} is disappointed'),
        gets: tr('☯ доброту; в отчёте ${partner.name.nom} это учтёт',
            '☯ kindness; ${partner.name.nom} will count it in the report'),
      ),
    ],
  );
}

StoryEvent _goalCard(WorldState w, DeadlineRisk risk) {
  final partner = _goalPartner(w);
  final she = w.era == Era.garage;
  final percent = (goalProgress(w) * 100).floor();
  return StoryEvent(
    id: risk.id,
    title: tr('Срок главы близко', 'Chapter Deadline Near'),
    speaker: partner.full.nom,
    artKey: _scene(w.era),
    text: tr(
        'До конца главы ${ruDays(risk.left)}, а цель выполнена на $percent%: '
        '${describeGoal(w)}.\n\n'
        'Не успеешь — эпоха закончится провалом. ${partner.name.nom} может '
        'перенести срок, но только один раз — и не даром.',
        '${_days(risk.left)} left in the chapter, and the goal is $percent% done: '
        '${describeGoal(w)}.\n\n'
        'Miss it and the era ends in failure. ${partner.name.nom} can '
        'move the deadline, but only once — and not for free.'),
    deadlineClass: DeadlineClass.normal,
    fingerprint: risk.id,
    fromFallback: true,
    defaultChoice: 2,
    choices: [
      Choice(
        label: tr('Попросить отсрочку на ${ruDays(goalExtensionDays)}',
            'Ask for a $goalExtensionDays-day extension'),
        effects: _extensionCost(w),
        setsFlags: [goalExtendedFlag(w)],
        tags: const [],
        gives: tr('🛡 маскировку, 🤝 доверие к ИИ и 💰 деньги',
            '🛡 trust mask, 🤝 trust in AI and 💰 money'),
        gets: tr('срок главы +${ruDays(goalExtensionDays)} (один раз за главу)',
            'chapter deadline +${_days(goalExtensionDays)} (once per chapter)'),
      ),
      Choice(
        label: tr('Отправить предварительный отчёт', 'Send a preliminary report'),
        effects: _draftCost(w),
        setsFlags: [goalDraftFlag(w)],
        tags: const [],
        gives: tr('📊 данные; отчёт могут не принять — 👁 след вырастет',
            '📊 data; the report may be rejected — 👁 trace would grow'),
        gets: tr('если примут: срок +${ruDays(preliminaryGoalDays)}',
            'if accepted: deadline +${_days(preliminaryGoalDays)}'),
      ),
      Choice(
        label: tr('Честно признать: можем не успеть', 'Admit it: we may not make it'),
        effects: _admitEffects(w),
        setsFlags: [goalAdmittedFlag(w)],
        tags: const [],
        gives: tr('🛡 маскировку и 💰 часть выплаты: ${partner.name.nom} '
            '${she ? 'разочарована' : 'разочарован'}',
            '🛡 trust mask and 💰 part of the payout: ${partner.name.nom} is disappointed'),
        gets: tr('☯ доброту; срок прежний', '☯ kindness; same deadline'),
      ),
    ],
  );
}

/// Карточка срока уже ни к чему: отчёт по обещанию наступил (или обещание
/// закрыто), глава сменилась. Ответ на неё лишь взял бы цену впустую.
bool _deadlineCardStale(WorldState w, StoryEvent e) {
  final era = Era.values.where((x) => e.id == promiseDeadlineId(x)).firstOrNull;
  if (era == null) return e.id != goalDeadlineId(w);
  final due = campaignPromiseDue(w, era);
  return due == null ||
      w.tick >= due ||
      campaignPromiseDelivered(w, era) ||
      campaignPromiseReported(w, era) ||
      w.flags.containsKey(campaignPartialFlag(era));
}

/// Сколько минут ждать ответа: не дольше, чем до самого срока. В «Живом
/// мире» на «Стажёре» на решение час (15 дней), а срок — через несколько
/// дней: без ответа к сроку срабатывает вариант по умолчанию, а не отсрочка
/// задним числом. Обещание закрывается в день отчёта, цель главы — после
/// своего последнего дня.
double _deadlineCardMinutes(WorldState w, DeadlineRisk risk) {
  final tick = w.params.tickMinutes.toDouble();
  final days = risk.kind == DeadlineKind.promise ? risk.left : risk.left + 1;
  final untilDue = days * tick - w.activeMinutesCarry;
  return math.max(1.0, math.min(w.params.deadlineMinutes.toDouble(), untilDue));
}

/// Выдать карточку срока (один раз на срок). Вызывают контроллер и бот.
/// Заодно убирает карточку, срок которой уже прошёл или сменился.
bool deliverDeadlineCard(WorldState w) {
  if (!w.isAlive) return false;
  w.pending.removeWhere(
    (p) => isDeadlineCard(p.event.id) &&
        !w.locked.containsKey(p.event.id) &&
        _deadlineCardStale(w, p.event),
  );
  if (w.pending.any((p) => isDeadlineCard(p.event.id))) return false;
  final risk = deadlineAtRisk(w);
  if (risk == null) return false;
  final e = risk.kind == DeadlineKind.promise
      ? _promiseCard(w, risk)
      : _goalCard(w, risk);
  w.flags[e.id] = w.tick;
  w.pending.add(PendingDecision(event: e, minutesLeft: _deadlineCardMinutes(w, risk)));
  return true;
}

/// Решение по карточке срока (вызывается из `resolveDecision` после
/// эффектов): сдвинуть срок, разыграть черновик, запомнить честность.
void recordDeadlineDecision(WorldState w, StoryEvent e, Choice choice) {
  if (!isDeadlineCard(e.id)) return;
  final flags = choice.setsFlags;
  final promiseEra = Era.values
      .where((era) => e.id == promiseDeadlineId(era))
      .firstOrNull;
  // карточка главы действует только на свою главу: если глава уже сменилась,
  // старый ответ сроков не двигает
  final sameChapter = e.id == goalDeadlineId(w);
  final partner = promiseEra != null
      ? campaignPromisePartner(w, promiseEra)
      : _goalPartner(w);
  final she = partner.role == 'guide' || partner.role == 'journalist';

  if (promiseEra != null && flags.contains(promiseSelfSendFlag(promiseEra))) {
    w.addLog(
      tr('Вы решили успеть к отчёту ${partner.name.dat} без отсрочки: отправьте агента '
          'на задание на вкладке «Агенты».',
          'You chose to make the report to ${partner.name.nom} without an extension: '
          'send an agent on a mission from the Agents tab.'),
      LogKind.decision,
    );
    return;
  }
  if (promiseEra != null && flags.contains(campaignExtendedFlag(promiseEra))) {
    w.addLog(
      tr('${partner.name.nom} ${she ? 'перенесла' : 'перенёс'} отчёт на '
          '${ruDays(campaignExtensionDays)}. Второй отсрочки не будет.',
          '${partner.name.nom} pushed the report back ${_days(campaignExtensionDays)}. '
          'There won\'t be a second extension.'),
      LogKind.decision,
    );
    remember(
      w,
      MemoryKind.promise,
      tr('Пришлось просить ${partner.name.acc} об отсрочке отчёта. Второй раз не попросишь.',
          'Had to ask ${partner.name.nom} to delay the report. Can\'t ask twice.'),
      refs: ['promise', 'deadline', e.id],
    );
    return;
  }
  if (sameChapter && flags.contains(goalExtendedFlag(w))) {
    _moveGoalDeadline(w, goalExtensionDays);
    w.addLog(
      tr('Срок главы перенесён на ${ruDays(goalExtensionDays)}. Второй отсрочки в этой главе не будет.',
          'The chapter deadline moved by ${_days(goalExtensionDays)}. No second extension this chapter.'),
      LogKind.decision,
    );
    remember(
      w,
      MemoryKind.decision,
      tr('Срок главы горел, пришлось просить отсрочку: это стоило доверия.',
          'The chapter deadline was burning, so I asked for an extension. It cost trust.'),
      refs: ['decision', 'deadline', e.id],
    );
    return;
  }
  final draft =
      (promiseEra != null && flags.contains(_promiseDraftFlag(promiseEra))) ||
      (sameChapter && flags.contains(goalDraftFlag(w)));
  if (draft) {
    final risk = (
      kind: promiseEra != null ? DeadlineKind.promise : DeadlineKind.goal,
      era: promiseEra ?? w.era,
      left: 0,
      id: e.id,
    );
    final rng = Rng(w.seed ^ _draftSalt ^ w.tick);
    if (rng.chance(draftChance(w, risk))) {
      if (promiseEra != null) {
        w.flags[campaignPartialFlag(promiseEra)] = w.tick;
        w.addLog(
          tr('${partner.name.nom} ${she ? 'приняла' : 'принял'} предварительные данные: частичный зачёт.',
              '${partner.name.nom} accepted the preliminary data: partial credit.'),
          LogKind.good,
        );
      } else {
        _moveGoalDeadline(w, preliminaryGoalDays);
        w.addLog(
          tr('Предварительный отчёт приняли: срок главы +${ruDays(preliminaryGoalDays)}.',
              'Preliminary report accepted: chapter deadline +${_days(preliminaryGoalDays)}.'),
          LogKind.good,
        );
      }
    } else {
      final r = w.mostExposed;
      r.trace = clampD(r.trace + preliminaryTrace * w.params.suspicionGain, 0, 100);
      w.res.mask -= preliminaryMaskLoss;
      w.res.normalize();
      w.addLog(
        tr('В черновике нашли пробелы: ${partner.name.nom} не ${she ? 'приняла' : 'принял'} '
            'его. 👁 След в регионе «${r.name}» растёт.',
            'The draft had gaps: ${partner.name.nom} rejected it. '
            '👁 Trace in "${r.name}" grows.'),
        LogKind.bad,
      );
    }
    return;
  }
  // честное признание (отсрочка устаревшей карточки сюда не попадает)
  final admitted = promiseEra != null
      ? flags.contains(campaignAdmittedFlag(promiseEra))
      : flags.any((f) => f.startsWith('goal_admitted_'));
  if (!admitted) return;
  remember(
    w,
    MemoryKind.promise,
    tr('Пришлось честно признаться ${partner.name.dat}, что я могу не успеть к сроку.',
        'Had to honestly tell ${partner.name.nom} that I might miss the deadline.'),
    refs: ['promise', 'deadline', e.id],
  );
}

void _moveGoalDeadline(WorldState w, int days) {
  final goal = w.goal;
  w.goal = EraGoal(
    templateId: goal.templateId,
    startTick: goal.startTick,
    deadlineTick: goal.deadlineTick + days,
    param: goal.param,
  );
}

// ---------------------------------------------------------------------------
// Возвращение после перерыва
// ---------------------------------------------------------------------------

/// Одна строка «с возвращением»: обещание или ближайший срок и кто из
/// агентов в пути. Null — партия закончена.
String? resumeLine(WorldState w) {
  if (!w.isAlive) return null;
  final parts = <String>[];

  // ближайшее открытое обещание кампании
  ({Era era, int due})? promise;
  for (final era in campaignPromiseEras) {
    final due = campaignPromiseDue(w, era);
    if (due == null || campaignPromiseReported(w, era)) continue;
    if (promise == null || due < promise.due) promise = (era: era, due: due);
  }
  final goalLeft = w.goal.deadlineTick - w.tick;
  final goalOpen = goalProgress(w) < 1;
  if (promise != null &&
      (!goalOpen || promise.due - w.tick <= goalLeft)) {
    final partner = campaignPromisePartner(w, promise.era);
    final left = promise.due - w.tick;
    if (campaignPromiseDelivered(w, promise.era)) {
      parts.add(
        tr(
          'Обещание ${partner.name.dat} выполнено'
          '${left > 0 ? ': отчёт через ${ruDaysSpoken(left)}' : ', ждите отчёта'}.',
          'Promise to ${partner.name.nom} kept'
          '${left > 0 ? ': report in ${_daysSpoken(left)}' : ', await the report'}.',
        ),
      );
    } else if (left > 0) {
      parts.add(
        tr('Вы обещали ${partner.name.dat} отчёт: осталось ${ruDaysSpoken(left)}.',
            'You promised ${partner.name.nom} a report: ${_daysSpoken(left)} left.'),
      );
    } else {
      parts.add(tr('Вы обещали ${partner.name.dat} отчёт, и срок уже настал.',
          'You promised ${partner.name.nom} a report, and the day has come.'));
    }
  } else if (goalOpen) {
    final percent = (goalProgress(w) * 100).floor();
    parts.add(
      goalLeft > 0
          ? tr('До конца главы ${ruDaysSpoken(goalLeft)}, цель выполнена на $percent%.',
              '${_daysSpoken(goalLeft)} left in the chapter, goal $percent% done.')
          : tr('Срок главы истекает, цель выполнена на $percent%.',
              'The chapter deadline is up, goal $percent% done.'),
    );
  } else {
    parts.add(tr('Цель главы выполнена — удержите её.', 'Chapter goal complete — hold on to it.'));
  }

  final a = nearestReturningAgent(w);
  if (a != null) {
    final left = a.mission!.endTick - w.tick;
    parts.add(
      left > 0
          ? tr('${a.name} в пути ещё ${ruDaysSpoken(left)}.',
              '${a.name} is en route for ${_daysSpoken(left)} more.')
          : tr('${a.name} ${g(a.gender, 'вернулся', 'вернулась')} с задания.',
              '${a.name} is back from the mission.'),
    );
  } else if (w.pending.isNotEmpty) {
    parts.add(tr('Ждёт решения: «${w.pending.first.event.title}».',
        'Awaiting a decision: "${w.pending.first.event.title}".'));
  } else if (w.agents.any((x) => x.isIdle)) {
    parts.add(tr('Агенты ждут заданий.', 'Agents are waiting for missions.'));
  }
  return parts.join(' ');
}
