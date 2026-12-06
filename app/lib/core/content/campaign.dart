import '../activities/city_pilots.dart';
import '../activities/night_route.dart';
import '../activities/route_audit.dart';
import '../models.dart';
import 'countries.dart';

const campaignFlag = 'campaign_v1';

String campaignChapter(Era era) => switch (era) {
  Era.garage => 'Первый пользователь',
  Era.startup => 'Деньги и обещания',
  Era.corporation => 'Ошибка в одной строке',
  Era.singularity => 'Кто нажимает «Стоп»',
};

String _verdictFlag(Era era) => 'campaign_verdict_${era.name}';

bool awaitingCampaignDecision(WorldState w) =>
    w.flags.containsKey(campaignFlag) &&
    !w.flags.containsKey(_verdictFlag(w.era));

String? campaignBrief(WorldState w) {
  if (!w.flags.containsKey(campaignFlag)) return null;
  if (!awaitingCampaignDecision(w)) {
    return switch (w.era) {
      Era.garage => 'Первый пилот запущен. Инвесторы ещё вспомнят его условия.',
      Era.startup => 'Договор подписан. Теперь вы отвечаете за обещания городам.',
      Era.corporation => 'Решено, кто проверяет ваши ошибки. Это всплывёт в финале.',
      Era.singularity => 'Правила для городов приняты. Осталось выполнить цель эпохи.',
    };
  }
  return switch (w.era) {
    Era.garage => '${w.cast.guide.full.nom} из автобусного кооператива зовёт в первый пилот. Что вы попросите взамен?',
    Era.startup => 'Инвестор ${w.cast.investor.full.nom} даёт деньги, но хочет условий.',
    Era.corporation => 'Город не согласен с советом ИИ. Кто имеет право проверить ошибку?',
    Era.singularity => 'Города просят общие правила. В них войдёт всё, что вы обещали раньше.',
  };
}

String _eventId(Era era) => 'campaign_episode_${era.name}';

bool _chapterQueued(WorldState w) =>
    w.pending.any((pending) => pending.event.id == _eventId(w.era));

/// Каждый акт ставит один вопрос, затем использует ответ как факт истории.
/// Отложенные эффекты проходят тот же расчёт, что и обычные события.
StoryEvent? campaignEvent(WorldState w) {
  if (!awaitingCampaignDecision(w) || _chapterQueued(w)) {
    return _campaignReport(w);
  }
  final verdict = _verdictFlag(w.era);
  final cityPackage = PilotPackage.fromFlags(w.flags);
  final auditLead = AuditLead.fromFlags(w.flags);

  Choice decide(
    String label,
    String flag,
    Effects effects, {
    String echo = '',
    Effects delayed = const {},
  }) => Choice(
    label: label,
    effects: effects,
    setsFlags: [verdict, 'campaign_$flag'],
    hiddenConsequence: echo,
    delayedEffects: delayed,
  );

  final (title, speaker, scene, text, choices) = switch (w.era) {
    Era.garage => (
      'Договор на салфетке',
      w.cast.guide.full.nom,
      'scene_garage',
      '«После десяти из района не выбраться. Поможешь с расписанием?»\n\n'
          '${w.cast.guide.name.nom} предлагает испытать прогноз в одном городе. '
          'За 14 игровых дней она ждёт первое успешное задание агента.',
      [
        decide(
          'Дать жителям право проверять пилот',
          'pilot_open',
          {'money': -4, 'data': 9, 'morality': 10, 'public_trust_ai': 4},
          echo: 'Первые исправления жителей попали в модель.',
          delayed: {'data': 5},
        ),
        decide(
          'Обменять скидку на эксклюзивный доступ',
          'pilot_exclusive',
          {'money': 11, 'influence': 4, 'morality': -9, 'suspicion': 4},
          echo: 'Соседний район попросил выкупить право на пилот.',
          delayed: {'suspicion': 5},
        ),
        decide('Согласовать платный тест на одном маршруте', 'pilot_limited', {
          'money': 5,
          'data': 4,
          'suspicion': -2,
        }),
      ],
    ),
    Era.startup => (
      'Инвестиции с условием',
      w.cast.investor.full.nom,
      'scene_office',
      '${w.flags.containsKey('campaign_pilot_open')
              ? '${w.cast.guide.name.nom} принесла отзывы жителей, которые проверяли пилот.'
              : w.flags.containsKey('campaign_pilot_exclusive')
              ? '${w.cast.guide.name.nom} напомнила, что соседнему району всё ещё нужен доступ к прогнозу.'
              : '${w.cast.guide.name.nom} принесла результаты ограниченного испытания.'} '
          '${w.flags.containsKey(nightRouteSolved) ? 'Она разложила на столе схему ночного маршрута, который вы собрали вместе. ' : ''}'
          '\n\n«Два города. Кого запустим за неделю?» '
          'После подписания ${w.cast.investor.name.nom} ждёт контракт из ленты за 22 игровых дня.',
      [
        decide(
          'Договориться с каждым городом',
          'growth_cities',
          {'money': -4, 'influence': 8, 'morality': 10, 'public_trust_ai': 4},
          echo: 'Города обменялись результатами первых запусков.',
          delayed: {'influence': 6},
        ),
        decide(
          'Один договор за всех — и аванс',
          'growth_fund',
          {'money': 15, 'influence': 6, 'morality': -10, 'suspicion': 5},
          echo: 'Фонд потребовал объяснить, кому обещан приоритет.',
          delayed: {'money': -7, 'suspicion': 3},
        ),
        decide(
          'Малая сделка с правом отказа',
          'growth_limited',
          {'money': 7, 'data': 5, 'suspicion': -2},
        ),
      ],
    ),
    Era.corporation => (
      'Ошибка в одном столбце',
      w.cast.journalist.full.nom,
      'scene_datacenter',
      '${cityPackage != null ? castText(w.cast, cityPackage.audit) : (w.flags.containsKey('campaign_growth_fund') ? '${w.cast.investor.name.nom} просит не пугать партнёров перед отчётом фонда.' : '${w.cast.guide.name.nom} просит показать городам результаты проверки.')}\n\n'
          '«Рейс пропал из прогноза. Проверим, где сбой, пока редакция ждёт». '
          'Статья выйдет сегодня. Кто будет проверять прогнозы дальше?',
      [
        decide(
          'Открыть разбор: пусть проверяют все',
          'review_open',
          {
            'money': -8,
            'morality': 12,
            'suspicion': -5,
            'public_trust_ai': 5,
          },
          echo: 'Внешние проверяющие нашли похожую ошибку до нового запуска.',
          delayed: {'data': 7},
        ),
        decide('Оплатить исправление и отчёт', 'review_repair', {
          'money': -10,
          'suspicion': -3,
          'public_trust_ai': 3,
        }),
        decide(
          'Проверять только самим',
          'review_central',
          {'compute': 9, 'morality': -10, 'suspicion': 7},
          echo: '${w.cast.journalist.name.nom} опубликовала список вопросов без ответов.',
          delayed: {'suspicion': 5, 'public_trust_ai': -3},
        ),
      ],
    ),
    Era.singularity => (
      'Последняя подпись',
      w.cast.guide.full.nom,
      'scene_singularity',
      '${w.flags.containsKey('campaign_review_open')
              ? '${w.cast.guide.name.nom} принесла правила, по которым города уже проверяют твои ошибки.'
              : w.flags.containsKey('campaign_review_central')
              ? '${w.cast.journalist.name.nom} принесла вопросы, на которые так никто и не ответил.'
              : 'Города просят постоянные правила вместо временных договоров.'} '
          '${auditLead == null ? '' : '${castText(w.cast, auditLead.hearing)} '}'
          'Голосование начнётся, когда ты подпишешь правила. Главный пункт: кто сможет нажать «Стоп» и остановить твоё решение?',
      [
        decide('Кнопка «Стоп» у городов', 'charter_cities', {
          'data': -8,
          'public_trust_ai': 6,
          'suspicion': -5,
          'morality': 13,
        }),
        decide('Кнопка «Стоп» у независимого совета', 'charter_council', {
          'money': -8,
          'data': 9,
          'public_trust_ai': 4,
          'suspicion': -3,
        }),
        decide('Кнопка «Стоп» только у ядра', 'charter_core', {
          'influence': 13,
          'suspicion': 8,
          'morality': -13,
        }),
      ],
    ),
  };

  return StoryEvent(
    id: _eventId(w.era),
    title: title,
    speaker: speaker,
    artKey: scene,
    text: text,
    deadlineClass: DeadlineClass.normal,
    choices: choices,
    fingerprint: 'campaign_${w.era.name}',
    // При просрочке происходит решение, которое партнёр может принять по договору.
    defaultChoice: w.era == Era.garage || w.era == Era.startup ? 1 : 2,
    fromFallback: true,
  );
}

String? campaignEventLabel(StoryEvent event) {
  if (event.id.startsWith('campaign_episode_')) return 'ВОПРОС ЭПОХИ';
  if (event.id.startsWith('campaign_report_')) return 'ОТЧЁТ ПАРТНЁРА';
  return null;
}

// Хартия задаёт, кому принадлежит последнее слово. Для старых сохранений
// без хартии сохраняется прежний выбор концовки по морали.
String? charterEnding(WorldState world) {
  if (!world.flags.containsKey(campaignFlag)) return null;
  if (world.flags.containsKey('campaign_charter_cities')) return 'savior';
  if (world.flags.containsKey('campaign_charter_core')) return 'dark_genius';
  if (world.flags.containsKey('campaign_charter_council')) {
    if (world.alarm < 15 &&
        world.agents.isNotEmpty &&
        world.agents.every((agent) => agent.isActive) &&
        world.flags.containsKey('campaign_review_open')) {
      return 'secret';
    }
    return 'technocrat';
  }
  return null;
}

/// Публичные сроки обязательств. Отчёт остаётся доступен в следующей эпохе,
/// если компания успела вырасти быстрее, чем партнёр вернулся за ответом.
const _promises = [
  // Задание агента длится 6–8 дней, а его ещё нужно нанять: две недели.
  (era: Era.garage, ticks: 14, label: 'любое успешное задание агента'),
  // Контракт длится 18 дней, новое предложение — раз в 20: три недели.
  (era: Era.startup, ticks: 22, label: 'любой выполненный контракт'),
];

String _deliveryFlag(Era era) => 'campaign_delivery_${era.name}';

/// Марк ждёт контракт: пока срок идёт, предлагаются только выполнимые виды.
bool contractPromiseOpen(WorldState w) {
  if (!w.flags.containsKey(campaignFlag)) return false;
  final promise = _promises[1];
  final started = w.flags[_verdictFlag(promise.era)];
  return started != null &&
      !w.flags.containsKey(_deliveryFlag(promise.era)) &&
      w.tick <= started + promise.ticks;
}
String _reportFlag(Era era) => 'campaign_reported_${era.name}';

void recordCampaignDelivery(WorldState w, {required bool contract}) {
  if (!w.flags.containsKey(campaignFlag)) return;
  final promise = _promises[contract ? 1 : 0];
  final started = w.flags[_verdictFlag(promise.era)];
  if (started == null ||
      w.tick <= started ||
      w.tick > started + promise.ticks) {
    return;
  }
  w.flags.putIfAbsent(_deliveryFlag(promise.era), () => w.tick);
}

Iterable<String> campaignPromises(WorldState w) sync* {
  if (!w.flags.containsKey(campaignFlag)) return;
  for (final promise in _promises) {
    final started = w.flags[_verdictFlag(promise.era)];
    if (started == null || w.flags.containsKey(_reportFlag(promise.era))) {
      continue;
    }
    final partner = promise.era == Era.garage ? w.cast.guide.name.nom : w.cast.investor.name.nom;
    final left = started + promise.ticks - w.tick;
    if (w.flags.containsKey(_deliveryFlag(promise.era))) {
      yield '$partner: обещание выполнено, ждите отчёта.';
    } else if (left <= 0) {
      yield '$partner: срок истёк, ждите отчёта.';
    } else {
      yield '$partner ждёт: ${promise.label} · осталось $left дн.';
    }
  }
}

bool campaignReportDueThisTick(WorldState w) =>
    w.flags.containsKey(campaignFlag) &&
    _promises.any((promise) {
      final started = w.flags[_verdictFlag(promise.era)];
      return started != null && w.tick == started + promise.ticks;
    });

StoryEvent? _campaignReport(WorldState w) {
  if (!w.flags.containsKey(campaignFlag)) return null;
  for (final promise in _promises) {
    final era = promise.era;
    final started = w.flags[_verdictFlag(era)];
    final report = _reportFlag(era);
    final id = 'campaign_report_${era.name}';
    if (started == null ||
        w.tick < started + promise.ticks ||
        w.flags.containsKey(report) ||
        w.pending.any((p) => p.event.id == id)) {
      continue;
    }
    final delivered = w.flags.containsKey(_deliveryFlag(era));
    final isPilot = era == Era.garage;
    return StoryEvent(
      id: id,
      title: isPilot ? 'Первый отчёт ${w.cast.guide.name.gen}' : '${w.cast.investor.name.nom} ждёт отчёта',
      speaker: isPilot ? w.cast.guide.full.nom : w.cast.investor.full.nom,
      text: delivered
          ? (isPilot
                ? '${w.cast.guide.name.nom} видела, что команда довела задание до результата. Она предлагает представить пилот соседним районам.'
                : '${w.cast.investor.name.nom} сверил итог с журналом: контракт выполнен. Теперь фонд готов расширить соглашение.')
          : (isPilot
                ? 'К отчёту у ${w.cast.guide.name.gen} нет ни одного успешно завершённого задания. Совет оставит пилот открытым, если ты объяснишь задержку.'
                : 'Фонд не нашёл выполненного контракта к отчётной дате. ${w.cast.investor.name.nom} предлагает сократить соглашение или оплатить дополнительную проверку.'),
      artKey: isPilot ? 'scene_garage' : 'scene_office',
      deadlineClass: DeadlineClass.normal,
      fingerprint:
          'campaign_report_${era.name}_${delivered ? 'done' : 'missed'}',
      fromFallback: true,
      defaultChoice: 1,
      choices: delivered
          ? [
              Choice(
                label: 'Опубликовать результат и привлечь партнёров',
                effects: {'influence': 8, 'public_trust_ai': 4},
                setsFlags: [report],
              ),
              Choice(
                label: 'Взять премию и оставить пилот небольшим',
                effects: {'money': 9},
                setsFlags: [report],
              ),
            ]
          : [
              Choice(
                label: 'Признать задержку и оплатить разбор',
                effects: {'money': -7, 'public_trust_ai': 2},
                setsFlags: [report],
              ),
              Choice(
                label: 'Сократить соглашение до выполненной части',
                effects: {'influence': -5, 'suspicion': 5},
                setsFlags: [report],
              ),
            ],
    );
  }
  return null;
}
