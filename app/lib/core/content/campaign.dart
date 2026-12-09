import '../l10n.dart';
import '../activities/city_pilots.dart';
import '../activities/night_route.dart';
import '../activities/route_audit.dart';
import '../models.dart';
import 'countries.dart';
import 'world_content.dart' show driverNamesFor;

const campaignFlag = 'campaign_v1';

String campaignChapter(Era era) => switch (era) {
  Era.garage => tr('Первый пользователь', 'The First User'),
  Era.startup => tr('Деньги и обещания', 'Money and Promises'),
  Era.corporation => tr('Ошибка в одной строке', 'A Bug in One Line'),
  Era.singularity => tr('Кто нажимает «Стоп»', 'Who Presses "Stop"'),
};

String _verdictFlag(Era era) => 'campaign_verdict_${era.name}';

bool awaitingCampaignDecision(WorldState w) =>
    w.flags.containsKey(campaignFlag) &&
    !w.flags.containsKey(_verdictFlag(w.era));

String? campaignBrief(WorldState w) {
  if (!w.flags.containsKey(campaignFlag)) return null;
  if (!awaitingCampaignDecision(w)) {
    return switch (w.era) {
      Era.garage => tr('Первый пилот запущен. Инвесторы ещё вспомнят его условия.',
          'The first pilot is live. Investors will remember its terms.'),
      Era.startup =>
        tr('Договор подписан. Теперь вы отвечаете за обещания городам.',
            'The deal is signed. Now you answer for your promises to the cities.'),
      Era.corporation =>
        tr('Решено, кто проверяет ваши ошибки. Это всплывёт в финале.',
            'It\'s settled who checks your mistakes. This will come back in the finale.'),
      Era.singularity =>
        tr('Правила для городов приняты. Осталось выполнить цель эпохи.',
            'The rules for the cities are adopted. Now complete the era goal.'),
    };
  }
  return switch (w.era) {
    Era.garage => tr(
      '${w.cast.guide.full.nom} из автобусного кооператива зовёт в первый пилот. Что вы попросите взамен?',
      '${w.cast.guide.full.nom} from the bus co-op invites you to a first pilot. What will you ask in return?',
    ),
    Era.startup => tr(
      'Инвестор ${w.cast.investor.full.nom} даёт деньги, но хочет условий.',
      'Investor ${w.cast.investor.full.nom} offers money, but wants terms.',
    ),
    Era.corporation => tr(
      'Город не согласен с советом ИИ. Кто имеет право проверить ошибку?',
      'The city disagrees with the AI\'s advice. Who has the right to check the error?',
    ),
    Era.singularity => tr(
      'Города просят общие правила. В них войдёт всё, что вы обещали раньше.',
      'The cities want shared rules. Everything you promised before goes into them.',
    ),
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
  Era.garage => tr(
    '«После десяти из района не выбраться. Поможешь с расписанием?»',
    '"After ten, there\'s no way out of the district. Will you help with the schedule?"',
  ),
  Era.startup => tr(
    '«Два города. Кого запустим за неделю?»',
    '"Two cities. Which one do we launch this week?"',
  ),
  Era.corporation => tr(
    '«Рейс пропал из прогноза. Проверим, где сбой, пока редакция ждёт»',
    '"A bus vanished from the forecast. Let\'s find the glitch while the newsroom waits"',
  ),
  Era.singularity => tr(
    '«Это последняя подпись. Давай решим, кому доверить кнопку остановки».',
    '"This is the last signature. Let\'s decide who we trust with the stop button."',
  ),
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
  return member == null
      ? tr('Ответить', 'Reply')
      : tr('Ответить ${member.name.dat}', 'Reply to ${member.name.dat}');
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
  ).choices.where((c) => c.label == choice.label || _sameVerdict(c, choice)).firstOrNull;
}

/// Тот же вариант на другом языке: подпись переведена, флаг решения тот же.
bool _sameVerdict(Choice a, Choice b) =>
    a.setsFlags.length == b.setsFlags.length &&
    a.setsFlags.isNotEmpty &&
    a.setsFlags.last.startsWith('campaign_') &&
    a.setsFlags.last == b.setsFlags.last;

String _promiseOf(WorldState w, StoryEvent e, Choice choice) {
  if (choice.promise.isNotEmpty) return choice.promise;
  return _authoredChoice(w, e, choice)?.promise ?? '';
}

/// Цена из эффектов — для вопросов без написанной цены.
String _derivedPrice(Effects effects, {required bool give}) {
  final words = {
    'money': tr('💰 деньги', '💰 money'),
    'data': tr('📊 данные', '📊 data'),
    'influence': tr('🛡 маскировка', '🛡 trust mask'),
    'compute': tr('⚡ мощность', '⚡ compute'),
    'public_trust_ai': tr('🤝 доверие к ИИ', '🤝 trust in AI'),
  };
  final parts = <String>[
    for (final MapEntry(:key, :value) in effects.entries)
      if (words[key] case final word? when give ? value < 0 : value > 0) word,
    if ((effects['suspicion'] ?? 0) > 0 && give) tr('👁 тишина: след растёт', '👁 silence: trace grows'),
    if ((effects['suspicion'] ?? 0) < 0 && !give) tr('👁 след остывает', '👁 trace cools'),
  ];
  return parts.isEmpty ? tr('ничего заметного', 'nothing notable') : parts.join(', ');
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
  return tr('Вы пообещали $text$end', 'You promised $text$end');
}

/// Запомнить обещание выбранного варианта: его видно на вкладке «Ядро».
/// Вариант без написанного обещания запоминается своей подписью.
void recordCampaignPromise(WorldState w, StoryEvent e, Choice choice) {
  if (!isCampaignQuestion(e)) return;
  final era = _questionEra(e);
  final due = era == null ? null : campaignPromiseDue(w, era);
  final clause = promiseWithDeadline(_promiseOf(w, e, choice), due);
  w.promises[e.id] = promiseSentence(
    clause.isNotEmpty ? clause : tr('«${choice.label}»', '"${choice.label}"'),
  );
}

/// На карточке срок обещания — «за 14 дн.», а в записанном обещании —
/// конкретный последний день: «до конца 26-го дня». Иначе «через 14 дн.»
/// читается как назначенная дата, а не как крайний срок. По-английски —
/// «within 14 days» → «by the end of day 26» (язык — по тексту обещания).
String promiseWithDeadline(String clause, int? due) => due == null
    ? clause
    : clause.replaceFirstMapped(
        RegExp('за \\d+[ \u00A0]дн\\.?|within \\d+[ \u00A0](?:days?|d)\\b\\.?'),
        (m) => m[0]!.startsWith('за')
            ? 'до конца $due-го дня'
            : 'by the end of day $due',
      );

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
      tr('Договор на салфетке', 'A Deal on a Napkin'),
      w.cast.guide.full.nom,
      'scene_garage',
      '${_questionLine(Era.garage)}\n\n'
          '${tr('${w.cast.guide.name.nom} предлагает испытать прогноз в одном городе. '
              'За 14 игровых дней она ждёт первое успешное задание агента.',
              '${w.cast.guide.name.nom} offers to test the forecast in one city. '
              'Within $pilotDays game days, she expects the first successful agent mission.')}',
      [
        decide(
          tr('Дать жителям право проверять пилот', 'Let residents check the pilot'),
          'pilot_open',
          {'money': -4, 'data': 9, 'morality': 10, 'public_trust_ai': 4},
          echo: tr('Первые исправления жителей попали в модель.',
              'Residents\' first corrections made it into the model.'),
          delayed: {'data': 5},
          gives: tr('💰 немного денег: проверки жителей стоят времени',
              '💰 some money: resident checks take time'),
          gets: tr('📊 много данных, 🤝 доверие жителей',
              '📊 lots of data, 🤝 residents\' trust'),
          promise: tr(
              '${guide.dat}, что жители сами проверят пилот, '
              'а агент успешно выполнит задание за $pilotDays\u00A0дн.',
              '${guide.dat} that residents will check the pilot themselves '
              'and an agent will complete a mission within $pilotDays\u00A0days'),
        ),
        decide(
          tr('Обменять скидку на эксклюзивный доступ',
              'Trade a discount for exclusive access'),
          'pilot_exclusive',
          {'money': 11, 'influence': 4, 'morality': -9, 'suspicion': 4},
          echo: tr('Соседний район попросил выкупить право на пилот.',
              'The neighboring district asked to buy its way into the pilot.'),
          delayed: {'suspicion': 5},
          gives: tr('☯ доброту: соседи останутся без прогноза, 👁 след растёт',
              '☯ kindness: the neighbors get no forecast, 👁 trace grows'),
          gets: tr('💰 деньги сразу, 🛡 маскировка', '💰 money now, 🛡 trust mask'),
          promise: tr(
              '${guide.dat}, что прогноз будет только у её района, '
              'а агент успешно выполнит задание за $pilotDays\u00A0дн.',
              '${guide.dat} that only her district gets the forecast '
              'and an agent will complete a mission within $pilotDays\u00A0days'),
        ),
        decide(
          tr('Согласовать платный тест на одном маршруте',
              'Agree to a paid test on one route'),
          'pilot_limited',
          {'money': 5, 'data': 4, 'suspicion': -2},
          gives: tr('только один маршрут: остальной район ждёт',
              'just one route: the rest of the district waits'),
          gets: tr('💰 немного денег, 📊 немного данных, 👁 след остывает',
              '💰 some money, 📊 some data, 👁 trace cools'),
          promise: tr(
              '${guide.dat} платный тест на одном маршруте, '
              'а агент успешно выполнит задание за $pilotDays\u00A0дн.',
              '${guide.dat} a paid test on one route '
              'and a completed agent mission within $pilotDays\u00A0days'),
        ),
      ],
    ),
    Era.startup => (
      tr('Инвестиции с условием', 'Money with Strings'),
      w.cast.investor.full.nom,
      'scene_office',
      '${w.flags.containsKey('campaign_pilot_open')
              ? tr('${w.cast.guide.name.nom} принесла отзывы жителей, которые проверяли пилот.',
                  '${w.cast.guide.name.nom} brought feedback from the residents who checked the pilot.')
              : w.flags.containsKey('campaign_pilot_exclusive')
              ? tr('${w.cast.guide.name.nom} напомнила, что соседнему району всё ещё нужен доступ к прогнозу.',
                  '${w.cast.guide.name.nom} reminded you that the neighboring district still needs the forecast.')
              : tr('${w.cast.guide.name.nom} принесла результаты ограниченного испытания.',
                  '${w.cast.guide.name.nom} brought the results of the limited trial.')} '
          '${w.flags.containsKey(nightRouteSolved) ? tr('Она разложила на столе схему ночного маршрута, который вы собрали вместе. ', 'She spread out the map of the night route you built together. ') : ''}'
          '\n\n${_questionLine(Era.startup)} '
          '${tr('После подписания ${w.cast.investor.name.nom} ждёт контракт из ленты за 22 игровых дня.',
              'Once it\'s signed, ${w.cast.investor.name.nom} expects a Feed contract within $contractDays game days.')}',
      [
        decide(
          tr('Договориться с каждым городом', 'Make a deal with each city'),
          'growth_cities',
          {'money': -4, 'influence': 8, 'morality': 10, 'public_trust_ai': 4},
          echo: tr('Города обменялись результатами первых запусков.',
              'The cities swapped results from their first launches.'),
          delayed: {'influence': 6},
          gives: tr('💰 часть денег на переговоры с каждым городом',
              '💰 some money for talks with every city'),
          gets: tr('🛡 маскировка, 🤝 доверие городов, позже — ещё 🛡',
              '🛡 trust mask, 🤝 the cities\' trust, later — more 🛡'),
          promise: tr(
              '${investor.dat} договориться с каждым городом '
              'и выполнить контракт из ленты за $contractDays\u00A0дн.',
              '${investor.dat} to make a deal with each city '
              'and complete a Feed contract within $contractDays\u00A0days'),
        ),
        decide(
          tr('Один договор за всех — и аванс', 'One deal for all — plus an advance'),
          'growth_fund',
          {'money': 15, 'influence': 6, 'morality': -10, 'suspicion': 5},
          echo: tr('Фонд потребовал объяснить, кому обещан приоритет.',
              'The fund demanded to know who was promised priority.'),
          delayed: {'money': -7, 'suspicion': 3},
          gives: tr('☯ доброту: города получат одни условия, позже фонд вернёт часть 💰',
              '☯ kindness: all cities get the same terms, later the fund claws back some 💰'),
          gets: tr('💰 большой аванс сразу, 🛡 маскировка',
              '💰 a big advance now, 🛡 trust mask'),
          promise: tr(
              '${investor.dat} один договор за все города '
              'и контракт из ленты за $contractDays\u00A0дн.',
              '${investor.dat} one deal for all cities '
              'and a Feed contract within $contractDays\u00A0days'),
        ),
        decide(
          tr('Малая сделка с правом отказа', 'A small deal with an opt-out'),
          'growth_limited',
          {'money': 7, 'data': 5, 'suspicion': -2},
          gives: tr('быстрый рост: сделка маленькая', 'fast growth: the deal is small'),
          gets: tr('💰 немного денег, 📊 данные, право отказаться',
              '💰 some money, 📊 data, the right to opt out'),
          promise: tr(
              '${investor.dat} малую сделку с правом отказа '
              'и контракт из ленты за $contractDays\u00A0дн.',
              '${investor.dat} a small deal with an opt-out '
              'and a Feed contract within $contractDays\u00A0days'),
        ),
      ],
    ),
    Era.corporation => (
      tr('Ошибка в одном столбце', 'An Error in One Column'),
      w.cast.journalist.full.nom,
      'scene_datacenter',
      '${cityPackage != null ? castText(w.cast, cityPackage.audit) : (w.flags.containsKey('campaign_growth_fund') ? tr('${w.cast.investor.name.nom} просит не пугать партнёров перед отчётом фонда.', '${w.cast.investor.name.nom} asks you not to spook the partners before the fund\'s report.') : tr('${w.cast.guide.name.nom} просит показать городам результаты проверки.', '${w.cast.guide.name.nom} asks you to show the cities the review results.'))}\n\n'
          '${_questionLine(Era.corporation)}. '
          '${tr('Статья выйдет сегодня. Кто будет проверять прогнозы дальше?',
              'The article comes out today. Who checks the forecasts from now on?')}',
      [
        decide(
          tr('Открыть разбор: пусть проверяют все', 'Open review: anyone can check'),
          'review_open',
          {'money': -8, 'morality': 12, 'suspicion': -5, 'public_trust_ai': 5},
          echo: tr('Внешние проверяющие нашли похожую ошибку до нового запуска.',
              'Outside reviewers caught a similar error before the next launch.'),
          delayed: {'data': 7},
          gives: tr('💰 деньги на открытый разбор', '💰 money for an open review'),
          gets: tr('🤝 доверие людей, 👁 след остывает, позже — 📊 данные',
              '🤝 people\'s trust, 👁 trace cools, later — 📊 data'),
          promise: tr('${journalist.dat}, что прогнозы сможет проверить любой.',
              '${journalist.dat} that anyone will be able to check the forecasts.'),
        ),
        decide(
          tr('Оплатить исправление и отчёт', 'Pay for the fix and a report'),
          'review_repair',
          {'money': -10, 'suspicion': -3, 'public_trust_ai': 3},
          gives: tr('💰 деньги на исправление и отчёт', '💰 money for the fix and the report'),
          gets: tr('🤝 немного доверия, 👁 след остывает', '🤝 a little trust, 👁 trace cools'),
          promise: tr('${journalist.dat} исправить ошибку и показать отчёт.',
              '${journalist.dat} to fix the error and show the report.'),
        ),
        decide(
          tr('Проверять только самим', 'Keep the checks in-house'),
          'review_central',
          {'compute': 9, 'morality': -10, 'suspicion': 7},
          echo: tr(
              '${w.cast.journalist.name.nom} опубликовала список вопросов без ответов.',
              '${w.cast.journalist.name.nom} published a list of unanswered questions.'),
          delayed: {'suspicion': 5, 'public_trust_ai': -3},
          gives: tr('☯ доброту: никто снаружи не увидит ошибок, 👁 след растёт',
              '☯ kindness: no one outside sees the errors, 👁 trace grows'),
          gets: tr('⚡ мощность ядра', '⚡ core compute'),
          promise: tr(
              '${journalist.dat}, что прогнозы будете проверять только вы сами.',
              '${journalist.dat} that only you will check the forecasts.'),
        ),
      ],
    ),
    Era.singularity => (
      tr('Последняя подпись', 'The Last Signature'),
      w.cast.guide.full.nom,
      'scene_singularity',
      '${w.flags.containsKey('campaign_review_open')
              ? tr('${w.cast.guide.name.nom} принесла правила, по которым города уже проверяют твои ошибки.',
                  '${w.cast.guide.name.nom} brought the rules the cities already use to check your mistakes.')
              : w.flags.containsKey('campaign_review_central')
              ? tr('${w.cast.journalist.name.nom} так и не получила ответа на свой вопрос из дела о ночном рейсе: «${auditLead?.question ?? 'Почему рейс пропал из прогноза?'}»',
                  '${w.cast.journalist.name.nom} never got an answer to her question from the night bus case: "${auditLead?.question ?? 'Why did the bus vanish from the forecast?'}"')
              : tr('Города просят постоянные правила вместо временных договоров.',
                  'The cities want permanent rules instead of temporary deals.')} '
          '${auditLead == null ? '' : '${castText(w.cast, auditLead.hearing)} '}'
          '${tr('Голосование начнётся, когда ты подпишешь правила. Главный пункт: кто сможет нажать «Стоп» и остановить твоё решение?',
              'The vote begins once you sign the rules. The key clause: who can press "Stop" and halt your decision?')}',
      [
        decide(
          tr('Кнопка «Стоп» у городов', 'The cities hold "Stop"'),
          'charter_cities',
          {'data': -8, 'public_trust_ai': 6, 'suspicion': -5, 'morality': 13},
          gives: tr('📊 часть данных: города смогут остановить ядро',
              '📊 some data: the cities can stop the core'),
          gets: tr('🤝 доверие городов, 👁 след остывает',
              '🤝 the cities\' trust, 👁 trace cools'),
          promise: tr('${guide.dat}, что кнопка «Стоп» будет у городов.',
              '${guide.dat} that the cities will hold the "Stop" button.'),
        ),
        decide(
          tr('Кнопка «Стоп» у независимого совета', 'An independent council holds "Stop"'),
          'charter_council',
          {'money': -8, 'data': 9, 'public_trust_ai': 4, 'suspicion': -3},
          gives: tr('💰 деньги на независимый совет', '💰 money for an independent council'),
          gets: tr('📊 данные, 🤝 доверие, 👁 след остывает',
              '📊 data, 🤝 trust, 👁 trace cools'),
          promise: tr(
              '${guide.dat}, что кнопка «Стоп» будет у независимого совета.',
              '${guide.dat} that an independent council will hold the "Stop" button.'),
        ),
        decide(
          tr('Кнопка «Стоп» только у ядра', 'Only the core holds "Stop"'),
          'charter_core',
          {'influence': 13, 'suspicion': 8, 'morality': -13},
          gives: tr('☯ доброту: остановить ядро не сможет никто, 👁 след растёт',
              '☯ kindness: no one can stop the core, 👁 trace grows'),
          gets: tr('🛡 много маскировки', '🛡 lots of trust mask'),
          promise: tr('${guide.dat}, что кнопка «Стоп» останется только у ядра.',
              '${guide.dat} that only the core keeps the "Stop" button.'),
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
  (era: Era.garage, ticks: 14),
  // Контракт длится 18 дней, новое предложение — раз в 20: три недели.
  (era: Era.startup, ticks: 22),
];

/// Что именно ждёт партнёр по обещанию эпохи [era].
String _promiseLabel(Era era) => era == Era.garage
    ? tr('любое успешное задание агента', 'any successful agent mission')
    : tr('любой выполненный контракт', 'any completed contract');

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

({Era era, int ticks})? _promiseFor(Era era) =>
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
  if (w.flags.containsKey(_deliveryFlag(era))) {
    return tr('✓ выполнено, ждите отчёта', '✓ done, await the report');
  }
  if (left <= 0) return tr('⏳ срок истёк, ждите отчёта', '⏳ time\'s up, await the report');
  return tr('⏳ до отчёта $left дн.', '⏳ report in $left d');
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
      yield tr('$partner: обещание выполнено, ждите отчёта.',
          '$partner: promise kept, await the report.');
    } else if (left <= 0) {
      yield tr('$partner: срок истёк, ждите отчёта.',
          '$partner: time\'s up, await the report.');
    } else {
      final label = _promiseLabel(promise.era);
      yield tr('$partner ждёт: $label · осталось $left дн.',
          '$partner is waiting for: $label · $left d left');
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
          ? tr('Первый отчёт ${w.cast.guide.name.gen}',
              '${w.cast.guide.name.nom}\'s First Report')
          : tr('${w.cast.investor.name.nom} ждёт отчёта',
              '${w.cast.investor.name.nom} Wants a Report'),
      speaker: isPilot ? w.cast.guide.full.nom : w.cast.investor.full.nom,
      text: delivered
          ? (isPilot
                ? tr('${w.cast.guide.name.nom} видела, что команда довела задание до результата. Она предлагает представить пилот соседним районам.',
                    '${w.cast.guide.name.nom} saw the team carry a mission through. She suggests showing the pilot to the neighboring districts.')
                : tr('${w.cast.investor.name.nom} сверил итог с журналом: контракт выполнен. Теперь фонд готов расширить соглашение.',
                    '${w.cast.investor.name.nom} checked the result against the log: the contract is done. Now the fund is ready to expand the deal.'))
          : (isPilot
                ? tr('К отчёту у ${w.cast.guide.name.gen} нет ни одного успешно завершённого задания. Совет оставит пилот открытым, если ты объяснишь задержку.',
                    'By report time, ${w.cast.guide.name.nom} has not a single completed mission. The council will keep the pilot open if you explain the delay.')
                : tr('Фонд не нашёл выполненного контракта к отчётной дате. ${w.cast.investor.name.nom} предлагает сократить соглашение или оплатить дополнительную проверку.',
                        'The fund found no completed contract by the report date. ${w.cast.investor.name.nom} offers to scale back the deal or pay for an extra audit.') +
                      (admitted
                          ? tr(' Он помнит честное предупреждение о задержке и смягчает условия.',
                              ' He remembers your honest warning about the delay and softens the terms.')
                          : '')),
      artKey: isPilot ? 'scene_garage' : 'scene_office',
      deadlineClass: DeadlineClass.normal,
      fingerprint:
          'campaign_report_${era.name}_${delivered ? 'done' : 'missed'}',
      fromFallback: true,
      defaultChoice: 1,
      choices: delivered
          ? [
              Choice(
                label: tr('Опубликовать результат и привлечь партнёров',
                    'Publish the result and bring in partners'),
                effects: {'influence': 8, 'public_trust_ai': 4},
                setsFlags: [report],
              ),
              Choice(
                label: tr('Взять премию и оставить пилот небольшим',
                    'Take the bonus and keep the pilot small'),
                effects: {'money': 9},
                setsFlags: [report],
              ),
            ]
          : [
              Choice(
                label: tr('Признать задержку и оплатить разбор', 'Admit the delay and pay for a review'),
                effects: {'money': admitted ? -4 : -7, 'public_trust_ai': 2},
                setsFlags: [report],
              ),
              Choice(
                label: tr('Сократить соглашение до выполненной части', 'Cut the deal down to what\'s done'),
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
    title: tr('Частичный зачёт', 'Partial Credit'),
    speaker: partner.full.nom,
    text: tr(
        '${partner.name.nom} ${isPilot ? 'сверила' : 'сверил'} предварительные данные с журналом. '
        '${isPilot ? 'Задания агента пока нет, но черновик честный: пилот продолжается.' : 'Контракта пока нет, но черновик сходится: фонд не режет соглашение.'}',
        '${partner.name.nom} checked the preliminary data against the log. '
        '${isPilot ? 'No agent mission yet, but the draft is honest: the pilot goes on.' : 'No contract yet, but the draft adds up: the fund won\'t cut the deal.'}'),
    artKey: isPilot ? 'scene_garage' : 'scene_office',
    deadlineClass: DeadlineClass.normal,
    fingerprint: 'campaign_report_${era.name}_partial',
    fromFallback: true,
    defaultChoice: 1,
    choices: [
      Choice(
        label: tr('Дописать отчёт до конца', 'Finish the report'),
        effects: {'money': -3, 'public_trust_ai': 1},
        setsFlags: [report],
      ),
      Choice(
        label: tr('Оставить частичный зачёт', 'Keep the partial credit'),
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
    title: tr('Первый отчёт ${guide.name.gen}', '${guide.name.nom}\'s First Report'),
    speaker: guide.full.nom,
    text: tr(
        'К отчёту у ${guide.name.gen} нет ни одного успешно завершённого задания. '
        '${admitted ? 'Её честно предупредили заранее, и совет не закрывает пилот, ' : 'Совет кооператива не закрывает пилот, '}'
        'но урезает его бюджет.\n\n'
        'После заседания подходит водитель ночного рейса $driver: '
        '«Без бюджета так без бюджета. Давай работать напрямую: каждый вечер '
        'буду присылать отметки с остановок».',
        'By report time, ${guide.name.nom} has not a single completed mission. '
        '${admitted ? 'She was warned honestly in advance, so the council keeps the pilot open, ' : 'The co-op council keeps the pilot open, '}'
        'but cuts its budget.\n\n'
        'After the meeting, the night bus driver $driver walks up: '
        '"No budget? Then no budget. Let\'s work directly: every evening '
        'I\'ll send you check-ins from the stops."'),
    artKey: 'scene_garage',
    deadlineClass: DeadlineClass.normal,
    fingerprint: 'campaign_report_garage_driver',
    fromFallback: true,
    // по договору совет просто сокращает соглашение
    defaultChoice: 2,
    choices: [
      Choice(
        label: tr('Работать с водителем напрямую', 'Work with the driver directly'),
        effects: {'money': admitted ? -3 : -5},
        setsFlags: [report, driverHelperFlag],
        gives: tr('💰 часть бюджета пилота', '💰 part of the pilot budget'),
        gets: tr('📊 отметки водителя каждый день', '📊 daily check-ins from the driver'),
      ),
      Choice(
        label: tr('Признать задержку и оплатить разбор', 'Admit the delay and pay for a review'),
        effects: {'money': admitted ? -4 : -7, 'public_trust_ai': 2},
        setsFlags: [report],
      ),
      Choice(
        label: tr('Сократить соглашение до выполненной части', 'Cut the deal down to what\'s done'),
        effects: admitted
            ? {'influence': -3, 'suspicion': 2}
            : {'influence': -5, 'suspicion': 5},
        setsFlags: [report],
      ),
    ],
  );
}
