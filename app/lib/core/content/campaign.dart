import '../l10n.dart';
import '../activities/city_pilots.dart';
import '../activities/night_route.dart';
import '../activities/route_audit.dart';
import '../models.dart';
import 'countries.dart';
import 'world_content.dart' show driverNamesFor;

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
      Era.startup =>
        'Договор подписан. Теперь вы отвечаете за обещания городам.',
      Era.corporation =>
        'Решено, кто проверяет ваши ошибки. Это всплывёт в финале.',
      Era.singularity =>
        'Правила для городов приняты. Осталось выполнить цель эпохи.',
    };
  }
  return switch (w.era) {
    Era.garage =>
      '${w.cast.guide.full.nom} из автобусного кооператива зовёт в первый пилот. Что вы попросите взамен?',
    Era.startup =>
      'Инвестор ${w.cast.investor.full.nom} даёт деньги, но хочет условий.',
    Era.corporation =>
      'Город не согласен с советом ИИ. Кто имеет право проверить ошибку?',
    Era.singularity =>
      'Города просят общие правила. В них войдёт всё, что вы обещали раньше.',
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
  return _campaignEpisode(w, w.era);
}

/// Вопрос эпохи кампании (а не отчёт партнёра): карточка с ответом в шторке.
bool isCampaignQuestion(StoryEvent e) => e.id.startsWith('campaign_episode_');

Era? _questionEra(StoryEvent e) {
  if (!isCampaignQuestion(e)) return null;
  final name = e.id.substring('campaign_episode_'.length);
  return Era.values.where((era) => era.name == name).firstOrNull;
}

/// Главная реплика героя вопроса: крупно рядом с портретом.
String _questionLine(Era era) => switch (era) {
  Era.garage =>
    '«После десяти из района не выбраться. Поможешь с расписанием?»',
  Era.startup => '«Два города. Кого запустим за неделю?»',
  Era.corporation =>
    '«Рейс пропал из прогноза. Проверим, где сбой, пока редакция ждёт»',
  Era.singularity =>
    '«Это последняя подпись. Давай решим, кому доверить кнопку остановки».',
};

String? campaignQuestionLine(StoryEvent e) {
  final era = _questionEra(e);
  return era == null ? null : _questionLine(era);
}

/// Текст карточки без главной реплики (она уже стоит рядом с портретом).
String campaignQuestionBody(StoryEvent e) {
  final line = campaignQuestionLine(e);
  if (line == null) return e.text;
  final at = e.text.indexOf(line);
  if (at < 0) return e.text;
  var rest = e.text.substring(at + line.length);
  rest = rest.replaceFirst(RegExp(r'^\.?[ \t]*\n*'), '');
  final body = '${e.text.substring(0, at)}$rest'
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
  return body;
}

/// Подпись закреплённой кнопки: «Ответить Динаре» (имя — из страны партии).
String campaignAnswerLabel(WorldState w, StoryEvent e) {
  final member = castMemberBySpeaker(w.cast, e.speaker);
  return member == null ? 'Ответить' : 'Ответить ${member.name.dat}';
}

/// Цена варианта простыми словами: что отдаёте, что получаете, что обещаете.
typedef ChoicePrice = ({String gives, String gets, String promise});

/// Цена варианта [index] вопроса [e]. Карточки из старых сохранений без
/// цены берут её из текущего текста кампании, остальные — из эффектов.
ChoicePrice choicePrice(WorldState w, StoryEvent e, int index) {
  final choice = e.choices[index];
  final authored = choice.gives.isNotEmpty || choice.gets.isNotEmpty
      ? choice
      : _authoredChoice(w, e, choice);
  final gives = authored?.gives ?? '';
  final gets = authored?.gets ?? '';
  return (
    gives: gives.isNotEmpty ? gives : _derivedPrice(choice.effects, give: true),
    gets: gets.isNotEmpty ? gets : _derivedPrice(choice.effects, give: false),
    promise: _promiseOf(w, e, choice),
  );
}

Choice? _authoredChoice(WorldState w, StoryEvent e, Choice choice) {
  final era = _questionEra(e);
  if (era == null || !w.flags.containsKey(campaignFlag)) return null;
  return _campaignEpisode(
    w,
    era,
  ).choices.where((c) => c.label == choice.label).firstOrNull;
}

String _promiseOf(WorldState w, StoryEvent e, Choice choice) {
  if (choice.promise.isNotEmpty) return choice.promise;
  return _authoredChoice(w, e, choice)?.promise ?? '';
}

/// Цена из эффектов — для вопросов без написанной цены.
String _derivedPrice(Effects effects, {required bool give}) {
  const words = {
    'money': '💰 деньги',
    'data': '📊 данные',
    'influence': '🛡 маскировка',
    'compute': '⚡ мощность',
    'public_trust_ai': '🤝 доверие к ИИ',
  };
  final parts = <String>[
    for (final MapEntry(:key, :value) in effects.entries)
      if (words[key] case final word? when give ? value < 0 : value > 0) word,
    if ((effects['suspicion'] ?? 0) > 0 && give) '👁 тишина: след растёт',
    if ((effects['suspicion'] ?? 0) < 0 && !give) '👁 след остывает',
  ];
  return parts.isEmpty ? 'ничего заметного' : parts.join(', ');
}

/// Цена одной строкой для свёрнутого варианта: только сами ресурсы, без
/// пояснений. «☯️ доброту: соседи останутся без прогноза, 👁️ след растёт»
/// → «☯️ доброту, 👁️ след растёт». Пояснения видны, когда вариант раскрыт.
String shortPrice(String price) {
  // запятая разделяет ресурсы, только если за ней идёт новый значок:
  // запятые внутри пояснения («соседи, у которых …») — не граница
  final parts = price.split(RegExp(r',\s*(?=[\u{2600}-\u{27BF}\u{1F300}-\u{1FAFF}])', unicode: true));
  return parts
      .map((p) => p.split(':').first.trim())
      .where((p) => p.isNotEmpty)
      .join(', ');
}

/// Обещание одной фразой: «Вы пообещали Динаре …».
String promiseSentence(String clause) {
  final text = clause.trim();
  final end = RegExp(r'[.!?…]$').hasMatch(text) ? '' : '.';
  return 'Вы пообещали $text$end';
}

/// Запомнить обещание выбранного варианта: его видно на вкладке «Ядро».
/// Вариант без написанного обещания запоминается своей подписью.
void recordCampaignPromise(WorldState w, StoryEvent e, Choice choice) {
  if (!isCampaignQuestion(e)) return;
  final era = _questionEra(e);
  final due = era == null ? null : campaignPromiseDue(w, era);
  final clause = promiseWithDeadline(_promiseOf(w, e, choice), due);
  w.promises[e.id] = promiseSentence(
    clause.isNotEmpty ? clause : '«${choice.label}»',
  );
}

/// На карточке срок обещания — «за 14 дн.», а в записанном обещании —
/// конкретный последний день: «до конца 26-го дня». Иначе «через 14 дн.»
/// читается как назначенная дата, а не как крайний срок.
String promiseWithDeadline(String clause, int? due) => due == null
    ? clause
    : clause.replaceFirst(RegExp('за \\d+[ \u00A0]дн\\.?'), 'до конца $due-го дня');

/// Последнее обещание — для строки «с возвращением» после перерыва.
String? campaignPromiseRecall(WorldState w) =>
    w.promises.isEmpty ? null : w.promises.values.last;

StoryEvent _campaignEpisode(WorldState w, Era era) {
  final verdict = _verdictFlag(era);
  final cityPackage = PilotPackage.fromFlags(w.flags);
  final auditLead = AuditLead.fromFlags(w.flags);
  final guide = w.cast.guide.name;
  final investor = w.cast.investor.name;
  final journalist = w.cast.journalist.name;
  final pilotDays = _promises[0].ticks;
  final contractDays = _promises[1].ticks;

  Choice decide(
    String label,
    String flag,
    Effects effects, {
    String echo = '',
    Effects delayed = const {},
    required String gives,
    required String gets,
    required String promise,
  }) => Choice(
    label: label,
    effects: effects,
    setsFlags: [verdict, 'campaign_$flag'],
    hiddenConsequence: echo,
    delayedEffects: delayed,
    gives: gives,
    gets: gets,
    promise: promise,
  );

  final (title, speaker, scene, text, choices) = switch (era) {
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
          gives: '💰 немного денег: проверки жителей стоят времени',
          gets: '📊 много данных, 🤝 доверие жителей',
          promise:
              '${guide.dat}, что жители сами проверят пилот, '
              'а агент успешно выполнит задание за $pilotDays\u00A0дн.',
        ),
        decide(
          'Обменять скидку на эксклюзивный доступ',
          'pilot_exclusive',
          {'money': 11, 'influence': 4, 'morality': -9, 'suspicion': 4},
          echo: 'Соседний район попросил выкупить право на пилот.',
          delayed: {'suspicion': 5},
          gives: '☯ доброту: соседи останутся без прогноза, 👁 след растёт',
          gets: '💰 деньги сразу, 🛡 маскировка',
          promise:
              '${guide.dat}, что прогноз будет только у её района, '
              'а агент успешно выполнит задание за $pilotDays\u00A0дн.',
        ),
        decide(
          'Согласовать платный тест на одном маршруте',
          'pilot_limited',
          {'money': 5, 'data': 4, 'suspicion': -2},
          gives: 'только один маршрут: остальной район ждёт',
          gets: '💰 немного денег, 📊 немного данных, 👁 след остывает',
          promise:
              '${guide.dat} платный тест на одном маршруте, '
              'а агент успешно выполнит задание за $pilotDays\u00A0дн.',
        ),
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
          gives: '💰 часть денег на переговоры с каждым городом',
          gets: '🛡 маскировка, 🤝 доверие городов, позже — ещё 🛡',
          promise:
              '${investor.dat} договориться с каждым городом '
              'и выполнить контракт из ленты за $contractDays\u00A0дн.',
        ),
        decide(
          'Один договор за всех — и аванс',
          'growth_fund',
          {'money': 15, 'influence': 6, 'morality': -10, 'suspicion': 5},
          echo: 'Фонд потребовал объяснить, кому обещан приоритет.',
          delayed: {'money': -7, 'suspicion': 3},
          gives: '☯ доброту: города получат одни условия, позже фонд вернёт часть 💰',
          gets: '💰 большой аванс сразу, 🛡 маскировка',
          promise:
              '${investor.dat} один договор за все города '
              'и контракт из ленты за $contractDays\u00A0дн.',
        ),
        decide(
          'Малая сделка с правом отказа',
          'growth_limited',
          {'money': 7, 'data': 5, 'suspicion': -2},
          gives: 'быстрый рост: сделка маленькая',
          gets: '💰 немного денег, 📊 данные, право отказаться',
          promise:
              '${investor.dat} малую сделку с правом отказа '
              'и контракт из ленты за $contractDays\u00A0дн.',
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
          {'money': -8, 'morality': 12, 'suspicion': -5, 'public_trust_ai': 5},
          echo: 'Внешние проверяющие нашли похожую ошибку до нового запуска.',
          delayed: {'data': 7},
          gives: '💰 деньги на открытый разбор',
          gets: '🤝 доверие людей, 👁 след остывает, позже — 📊 данные',
          promise: '${journalist.dat}, что прогнозы сможет проверить любой.',
        ),
        decide(
          'Оплатить исправление и отчёт',
          'review_repair',
          {'money': -10, 'suspicion': -3, 'public_trust_ai': 3},
          gives: '💰 деньги на исправление и отчёт',
          gets: '🤝 немного доверия, 👁 след остывает',
          promise: '${journalist.dat} исправить ошибку и показать отчёт.',
        ),
        decide(
          'Проверять только самим',
          'review_central',
          {'compute': 9, 'morality': -10, 'suspicion': 7},
          echo:
              '${w.cast.journalist.name.nom} опубликовала список вопросов без ответов.',
          delayed: {'suspicion': 5, 'public_trust_ai': -3},
          gives: '☯ доброту: никто снаружи не увидит ошибок, 👁 след растёт',
          gets: '⚡ мощность ядра',
          promise:
              '${journalist.dat}, что прогнозы будете проверять только вы сами.',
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
              ? '${w.cast.journalist.name.nom} так и не получила ответа на свой вопрос из дела о ночном рейсе: «${auditLead?.question ?? 'Почему рейс пропал из прогноза?'}»'
              : 'Города просят постоянные правила вместо временных договоров.'} '
          '${auditLead == null ? '' : '${castText(w.cast, auditLead.hearing)} '}'
          'Голосование начнётся, когда ты подпишешь правила. Главный пункт: кто сможет нажать «Стоп» и остановить твоё решение?',
      [
        decide(
          'Кнопка «Стоп» у городов',
          'charter_cities',
          {'data': -8, 'public_trust_ai': 6, 'suspicion': -5, 'morality': 13},
          gives: '📊 часть данных: города смогут остановить ядро',
          gets: '🤝 доверие городов, 👁 след остывает',
          promise: '${guide.dat}, что кнопка «Стоп» будет у городов.',
        ),
        decide(
          'Кнопка «Стоп» у независимого совета',
          'charter_council',
          {'money': -8, 'data': 9, 'public_trust_ai': 4, 'suspicion': -3},
          gives: '💰 деньги на независимый совет',
          gets: '📊 данные, 🤝 доверие, 👁 след остывает',
          promise:
              '${guide.dat}, что кнопка «Стоп» будет у независимого совета.',
        ),
        decide(
          'Кнопка «Стоп» только у ядра',
          'charter_core',
          {'influence': 13, 'suspicion': 8, 'morality': -13},
          gives: '☯ доброту: остановить ядро не сможет никто, 👁 след растёт',
          gets: '🛡 много маскировки',
          promise: '${guide.dat}, что кнопка «Стоп» останется только у ядра.',
        ),
      ],
    ),
  };

  return StoryEvent(
    id: _eventId(era),
    title: title,
    speaker: speaker,
    artKey: scene,
    text: text,
    deadlineClass: DeadlineClass.normal,
    choices: choices,
    fingerprint: 'campaign_${era.name}',
    // При просрочке происходит решение, которое партнёр может принять по договору.
    defaultChoice: era == Era.garage || era == Era.startup ? 1 : 2,
    fromFallback: true,
  );
}

String? campaignEventLabel(StoryEvent event) {
  if (event.id.startsWith('campaign_episode_')) return tr('ВОПРОС ЭПОХИ', 'ERA QUESTION');
  if (event.id.startsWith('campaign_report_')) return tr('ОТЧЁТ ПАРТНЁРА', 'PARTNER REPORT');
  if (event.id.startsWith('campaign_case_')) return tr('ДЕЛО АГЕНТА', 'AGENT CASE');
  if (event.id.startsWith('deadline_')) return tr('СРОК БЛИЗКО', 'DEADLINE NEAR');
  // спор о ночном рейсе: решает игрок, ядро возражает, итог приносят люди
  if (event.id == 'core_proposal_nightRoute') return tr('ЯДРО ВОЗРАЖАЕТ', 'THE CORE OBJECTS');
  if (event.id.startsWith('core_dispute_')) return tr('ВАШЕ РЕШЕНИЕ', 'YOUR DECISION');
  if (event.id.startsWith('core_forecast_')) return tr('ПРОГНОЗ ЯДРА', 'CORE FORECAST');
  if (event.id.startsWith('council_')) return tr('СОВЕТ РЕГИОНА', 'REGIONAL COUNCIL');
  if (event.id.startsWith('mandate_')) return tr('ПЛАНЕТАРНОЕ РЕШЕНИЕ', 'PLANETARY DECISION');
  if (event.id.startsWith('core_result_')) return tr('ИТОГ РЕШЕНИЯ', 'OUTCOME');
  if (event.id == 'core_check_nightRoute') return tr('ВЕДОМОСТЬ', 'THE LOG SHEET');
  if (event.id.startsWith('core_proposal_')) return tr('ПРЕДЛОЖЕНИЕ ЯДРА', 'CORE PROPOSAL');
  if (event.id.startsWith('core_check_')) return tr('ПРОВЕРКА ЯДРА', 'CORE CHECK');
  return null;
}

// Хартия (кому принадлежит последнее слово) влияет на финал вместе с
// характером ядра: см. `content/endings.dart`.

/// Публичные сроки обязательств. Отчёт остаётся доступен в следующей эпохе,
/// если компания успела вырасти быстрее, чем партнёр вернулся за ответом.
const _promises = [
  // Задание агента длится 6–8 дней, а его ещё нужно нанять: две недели.
  (era: Era.garage, ticks: 14, label: 'любое успешное задание агента'),
  // Контракт длится 18 дней, новое предложение — раз в 20: три недели.
  (era: Era.startup, ticks: 22, label: 'любой выполненный контракт'),
];

String _deliveryFlag(Era era) => 'campaign_delivery_${era.name}';

/// Отсрочка обещания (карточка «срок близко», см. `sim/deadline_cards.dart`):
/// на сколько дней партнёр переносит отчёт. Один раз за эпоху.
const campaignExtensionDays = 5;

String campaignExtendedFlag(Era era) => 'campaign_extended_${era.name}';

/// Предварительные данные засчитаны частично: отчёт мягче провала.
String campaignPartialFlag(Era era) => 'campaign_partial_${era.name}';

/// Вы честно признали задержку: партнёр помнит это в отчёте.
String campaignAdmittedFlag(Era era) => 'campaign_admitted_${era.name}';

/// Продолжение провала «Гаража»: водитель ночного рейса работает с ядром
/// напрямую (см. [driverHelperDataPerDay]).
const driverHelperFlag = 'campaign_driver_helper';

/// Сколько 📊 в день приносят отметки водителя-помощника.
const driverHelperDataPerDay = 1.5;

/// Эпохи, в которых кампания даёт обещание со сроком.
List<Era> get campaignPromiseEras => [for (final p in _promises) p.era];

({Era era, int ticks, String label})? _promiseFor(Era era) =>
    _promises.where((p) => p.era == era).firstOrNull;

/// Тик отчёта по обещанию эпохи [era] (с отсрочкой) или null — обещания нет.
int? campaignPromiseDue(WorldState w, Era era) {
  if (!w.flags.containsKey(campaignFlag)) return null;
  final promise = _promiseFor(era);
  final started = w.flags[_verdictFlag(era)];
  if (promise == null || started == null) return null;
  final extra = w.flags.containsKey(campaignExtendedFlag(era))
      ? campaignExtensionDays
      : 0;
  return started + promise.ticks + extra;
}

/// Обещание эпохи [era] уже выполнено (ждёт отчёта или отчитано).
bool campaignPromiseDelivered(WorldState w, Era era) =>
    w.flags.containsKey(_deliveryFlag(era));

/// По обещанию эпохи [era] уже был отчёт.
bool campaignPromiseReported(WorldState w, Era era) =>
    w.flags.containsKey(_reportFlag(era));

/// Кто ждёт отчёта по обещанию эпохи [era].
CastMember campaignPromisePartner(WorldState w, Era era) =>
    era == Era.garage ? w.cast.guide : w.cast.investor;

/// Марк ждёт контракт: пока срок идёт, предлагаются только выполнимые виды.
bool contractPromiseOpen(WorldState w) {
  final era = _promises[1].era;
  final due = campaignPromiseDue(w, era);
  return due != null &&
      !w.flags.containsKey(_deliveryFlag(era)) &&
      w.tick <= due;
}

String _reportFlag(Era era) => 'campaign_reported_${era.name}';

void recordCampaignDelivery(WorldState w, {required bool contract}) {
  final era = _promises[contract ? 1 : 0].era;
  final started = w.flags[_verdictFlag(era)];
  final due = campaignPromiseDue(w, era);
  if (started == null || due == null || w.tick <= started || w.tick > due) {
    return;
  }
  w.flags.putIfAbsent(_deliveryFlag(era), () => w.tick);
}

/// Ключ записанного обещания эпохи в [WorldState.promises].
String campaignPromiseKey(Era era) => 'campaign_episode_${era.name}';

/// Живой статус обещания эпохи для строки под самим обещанием
/// («⏳ осталось 9 дн.») или null, если отчёт уже был.
String? campaignPromiseStatus(WorldState w, Era era) {
  if (!w.flags.containsKey(campaignFlag)) return null;
  final due = campaignPromiseDue(w, era);
  if (due == null || w.flags.containsKey(_reportFlag(era))) return null;
  final left = due - w.tick;
  if (w.flags.containsKey(_deliveryFlag(era))) return '✓ выполнено, ждите отчёта';
  if (left <= 0) return '⏳ срок истёк, ждите отчёта';
  return '⏳ до отчёта $left дн.';
}

Iterable<String> campaignPromises(WorldState w) sync* {
  if (!w.flags.containsKey(campaignFlag)) return;
  for (final promise in _promises) {
    final due = campaignPromiseDue(w, promise.era);
    if (due == null || w.flags.containsKey(_reportFlag(promise.era))) {
      continue;
    }
    // обещание записано словами — статус покажем под ним, без повтора
    if (w.promises.containsKey(campaignPromiseKey(promise.era))) continue;
    final partner = campaignPromisePartner(w, promise.era).name.nom;
    final left = due - w.tick;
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
    _promises.any((promise) => w.tick == campaignPromiseDue(w, promise.era));

StoryEvent? _campaignReport(WorldState w) {
  if (!w.flags.containsKey(campaignFlag)) return null;
  for (final promise in _promises) {
    final era = promise.era;
    final due = campaignPromiseDue(w, era);
    final report = _reportFlag(era);
    final id = 'campaign_report_${era.name}';
    if (due == null ||
        w.tick < due ||
        w.flags.containsKey(report) ||
        w.pending.any((p) => p.event.id == id)) {
      continue;
    }
    final delivered = w.flags.containsKey(_deliveryFlag(era));
    final isPilot = era == Era.garage;
    if (!delivered && w.flags.containsKey(campaignPartialFlag(era))) {
      return _partialReport(w, era, id, report);
    }
    if (!delivered && isPilot) return _driverReport(w, id, report);
    final admitted = w.flags.containsKey(campaignAdmittedFlag(era));
    return StoryEvent(
      id: id,
      title: isPilot
          ? 'Первый отчёт ${w.cast.guide.name.gen}'
          : '${w.cast.investor.name.nom} ждёт отчёта',
      speaker: isPilot ? w.cast.guide.full.nom : w.cast.investor.full.nom,
      text: delivered
          ? (isPilot
                ? '${w.cast.guide.name.nom} видела, что команда довела задание до результата. Она предлагает представить пилот соседним районам.'
                : '${w.cast.investor.name.nom} сверил итог с журналом: контракт выполнен. Теперь фонд готов расширить соглашение.')
          : (isPilot
                ? 'К отчёту у ${w.cast.guide.name.gen} нет ни одного успешно завершённого задания. Совет оставит пилот открытым, если ты объяснишь задержку.'
                : 'Фонд не нашёл выполненного контракта к отчётной дате. ${w.cast.investor.name.nom} предлагает сократить соглашение или оплатить дополнительную проверку.'
                      '${admitted ? ' Он помнит честное предупреждение о задержке и смягчает условия.' : ''}'),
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
                effects: {'money': admitted ? -4 : -7, 'public_trust_ai': 2},
                setsFlags: [report],
              ),
              Choice(
                label: 'Сократить соглашение до выполненной части',
                effects: admitted
                    ? {'influence': -3, 'suspicion': 2}
                    : {'influence': -5, 'suspicion': 5},
                setsFlags: [report],
              ),
            ],
    );
  }
  return null;
}

/// Предварительные данные засчитали частично: отчёт без провала, но и без
/// премии.
StoryEvent _partialReport(WorldState w, Era era, String id, String report) {
  final partner = campaignPromisePartner(w, era);
  final isPilot = era == Era.garage;
  return StoryEvent(
    id: id,
    title: 'Частичный зачёт',
    speaker: partner.full.nom,
    text:
        '${partner.name.nom} ${isPilot ? 'сверила' : 'сверил'} предварительные данные с журналом. '
        '${isPilot ? 'Задания агента пока нет, но черновик честный: пилот продолжается.' : 'Контракта пока нет, но черновик сходится: фонд не режет соглашение.'}',
    artKey: isPilot ? 'scene_garage' : 'scene_office',
    deadlineClass: DeadlineClass.normal,
    fingerprint: 'campaign_report_${era.name}_partial',
    fromFallback: true,
    defaultChoice: 1,
    choices: [
      Choice(
        label: 'Дописать отчёт до конца',
        effects: {'money': -3, 'public_trust_ai': 1},
        setsFlags: [report],
      ),
      Choice(
        label: 'Оставить частичный зачёт',
        effects: {'influence': -2},
        setsFlags: [report],
      ),
    ],
  );
}

/// Водитель-помощник: имя из партии (водитель «Дела агента») или новое,
/// из своего генератора — основной ГСЧ мира не трогается.
String campaignDriverName(WorldState w) {
  final known = w.routeCase?.driverName ?? '';
  if (known.isNotEmpty) return known;
  final taken = {
    for (final a in w.agents) a.name,
    for (final m in w.cast.all) m.full.nom,
  };
  final pool = [...driverNamesFor(w.country, Gender.f), ...driverNamesFor(w.country, Gender.m)];
  final free = pool.where((n) => !taken.contains(n)).toList();
  final list = free.isEmpty ? pool : free;
  return list[(w.seed ^ 0x3e1d5b27).abs() % list.length];
}

/// Провал первого обещания — не тупик: совет урезает бюджет пилота, но
/// водитель ночного рейса готов работать с ядром напрямую.
StoryEvent _driverReport(WorldState w, String id, String report) {
  final guide = w.cast.guide;
  final driver = campaignDriverName(w);
  final admitted = w.flags.containsKey(campaignAdmittedFlag(Era.garage));
  return StoryEvent(
    id: id,
    title: 'Первый отчёт ${guide.name.gen}',
    speaker: guide.full.nom,
    text:
        'К отчёту у ${guide.name.gen} нет ни одного успешно завершённого задания. '
        '${admitted ? 'Её честно предупредили заранее, и совет не закрывает пилот, ' : 'Совет кооператива не закрывает пилот, '}'
        'но урезает его бюджет.\n\n'
        'После заседания подходит водитель ночного рейса $driver: '
        '«Без бюджета так без бюджета. Давай работать напрямую: каждый вечер '
        'буду присылать отметки с остановок».',
    artKey: 'scene_garage',
    deadlineClass: DeadlineClass.normal,
    fingerprint: 'campaign_report_garage_driver',
    fromFallback: true,
    // по договору совет просто сокращает соглашение
    defaultChoice: 2,
    choices: [
      Choice(
        label: 'Работать с водителем напрямую',
        effects: {'money': admitted ? -3 : -5},
        setsFlags: [report, driverHelperFlag],
        gives: '💰 часть бюджета пилота',
        gets: '📊 отметки водителя каждый день',
      ),
      Choice(
        label: 'Признать задержку и оплатить разбор',
        effects: {'money': admitted ? -4 : -7, 'public_trust_ai': 2},
        setsFlags: [report],
      ),
      Choice(
        label: 'Сократить соглашение до выполненной части',
        effects: admitted
            ? {'influence': -3, 'suspicion': 2}
            : {'influence': -5, 'suspicion': 5},
        setsFlags: [report],
      ),
    ],
  );
}
