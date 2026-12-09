// «Прогнозы без ставок» (IDEAS 3.9). Ядро читает свежую новость и
// предсказывает, что принесёт следующая: «законы ужесточат», «рынок
// пойдёт вниз». Игрок соглашается или спорит; следующая вышедшая новость
// показывает, кто прав. Награда — данные и доверие, денег нет: это не
// ставка, а проверка, кто лучше читает мир.
//
// Прогноз и итог — авторские, без сети и без ГСЧ мира: тема выбирается по
// хэшу новости, исход — по её эффектам. Бот новостей не получает, поэтому
// баланс прогнозы не меняют.
import '../l10n.dart';
import '../models.dart';
import 'ai_mind.dart' show stableHash;
import 'balance.dart';
import 'core_memory.dart';
import 'story_plan.dart' show rememberStory;

const forecastPrefix = 'core_forecast_';

/// Первый прогноз — не раньше второй недели: в первые дни хватает обучения.
const forecastFirstDay = 7;

/// Пауза после проверки прогноза: новый — не на той же новости, что
/// проверила старый (новости выходят раз в 5–8 дней).
const forecastCooldown = 5;

/// Новостей долго нет (нет сети) — прогноз снимается без итога.
const forecastExpireDays = 30;

/// Карточек в очереди слишком много — прогноз (необязательный) пропускаем.
const forecastMaxPending = 2;

String get forecastAgreeLabel => tr('Согласиться', 'Agree');
String get forecastDisputeLabel => tr('Поспорить', 'Disagree');

/// Карточка могла быть создана на другом языке: узнаём спор по обоим.
bool _isDisputeLabel(String label) => label == 'Поспорить' || label == 'Disagree';

typedef ForecastTopic = ({
  String id,
  String key,
  int sign,

  /// Насколько новость должна сдвинуть [key] в сторону [sign], чтобы
  /// прогноз сбылся (и чтобы свежая новость навела ядро на эту тему).
  double threshold,

  /// «Мой прогноз: …» — что принесёт следующая новость.
  String claim,
  String short,
  String yes,
  String no,
});

List<ForecastTopic> get forecastTopics => [
  (
    id: 'reg_up',
    key: 'regulation',
    sign: 1,
    threshold: 1,
    claim: tr('следующая новость принесёт новые правила для ИИ', 'the next news will bring new rules for AI'),
    short: tr('правила для ИИ ужесточат', 'AI rules will get stricter'),
    yes: tr('правила для ИИ ужесточили', 'AI rules got stricter'),
    no: tr('новых правил не появилось', 'no new rules appeared'),
  ),
  (
    id: 'trust_up',
    key: 'public_trust_ai',
    sign: 1,
    threshold: 1,
    claim: tr('следующая новость прибавит людям доверия к ИИ', 'the next news will make people trust AI more'),
    short: tr('доверие к ИИ вырастет', 'trust in AI will grow'),
    yes: tr('доверие к ИИ выросло', 'trust in AI grew'),
    no: tr('доверие к ИИ не выросло', 'trust in AI didn\'t grow'),
  ),
  (
    id: 'trust_down',
    key: 'public_trust_ai',
    sign: -1,
    threshold: 1,
    claim: tr('следующая новость напугает людей и доверие к ИИ упадёт', 'the next news will scare people and trust in AI will drop'),
    short: tr('доверие к ИИ упадёт', 'trust in AI will drop'),
    yes: tr('доверие к ИИ упало', 'trust in AI dropped'),
    no: tr('доверие к ИИ не упало', 'trust in AI didn\'t drop'),
  ),
  (
    id: 'market_up',
    key: 'market',
    sign: 1,
    threshold: 1,
    claim: tr('рынок продолжит расти', 'the market will keep growing'),
    short: tr('рынок вырастет', 'the market will grow'),
    yes: tr('рынок вырос', 'the market grew'),
    no: tr('рынок не вырос', 'the market didn\'t grow'),
  ),
  (
    id: 'market_down',
    key: 'market',
    sign: -1,
    threshold: 1,
    claim: tr('рынок пойдёт вниз', 'the market will go down'),
    short: tr('рынок упадёт', 'the market will fall'),
    yes: tr('рынок упал', 'the market fell'),
    no: tr('рынок не упал', 'the market didn\'t fall'),
  ),
  (
    id: 'tech_big',
    key: 'tech_level',
    sign: 1,
    threshold: 3,
    claim: tr('следующая новость будет о большом шаге в технологиях', 'the next news will be about a big leap in tech'),
    short: tr('будет большой шаг в технологиях', 'there will be a big leap in tech'),
    yes: tr('шаг оказался большим', 'the leap turned out big'),
    no: tr('большого шага не случилось', 'no big leap happened'),
  ),
  (
    id: 'hype_loud',
    key: 'hype',
    sign: 1,
    threshold: 3,
    claim: tr('шум вокруг технологий не утихнет и следующая новость будет громкой', 'the tech buzz won\'t die down and the next news will be loud'),
    short: tr('шумиха не утихнет', 'the hype won\'t die down'),
    yes: tr('шумиха продолжилась', 'the hype kept going'),
    no: tr('шумиха утихла', 'the hype died down'),
  ),
];

ForecastTopic? forecastTopic(String id) {
  for (final t in forecastTopics) {
    if (t.id == id) return t;
  }
  return null;
}

String forecastEventId(NewsForecast f) => '$forecastPrefix${f.tick}';

bool isForecastCard(String id) => id.startsWith(forecastPrefix);

NewsForecast? openForecast(WorldState w) {
  for (final f in w.forecasts) {
    if (f.status == ForecastStatus.open) return f;
  }
  return null;
}

/// Сдвиг новости по ключу темы (в сторону прогноза).
double _push(NewsItem n, ForecastTopic t) => (n.effects[t.key] ?? 0) * t.sign;

/// Сбылся ли прогноз по этой новости.
bool forecastCameTrue(ForecastTopic t, NewsItem n) => _push(n, t) >= t.threshold;

/// О чём ядро сделает прогноз после этой новости: тренд, который новость
/// заметно сдвинула, продолжится. Нет заметного тренда — «рынок вырастет».
/// Прошлую тему ядро старается не повторять.
ForecastTopic pickForecastTopic(WorldState w, NewsItem n) {
  final last = w.forecasts.isEmpty ? '' : w.forecasts.last.topic;
  final strong = [
    for (final t in forecastTopics)
      if (_push(n, t) >= (t.threshold < 2 ? 2 : t.threshold + 1)) t,
  ];
  final fresh = strong.where((t) => t.id != last).toList();
  final pool = fresh.isNotEmpty ? fresh : strong;
  if (pool.isEmpty) return forecastTopic('market_up')!;
  return pool[stableHash('${w.seed}|${n.id}') % pool.length];
}

/// Счёт прогнозов: сколько проверено, сколько сбылось, сколько раз прав
/// игрок (из тех, где он ответил).
({int checked, int coreRight, int answered, int playerRight}) forecastScore(WorldState w) {
  var checked = 0, coreRight = 0, answered = 0, playerRight = 0;
  for (final f in w.forecasts) {
    if (f.status != ForecastStatus.right && f.status != ForecastStatus.wrong) continue;
    checked++;
    final right = f.status == ForecastStatus.right;
    if (right) coreRight++;
    if (f.stance == ForecastStance.none) continue;
    answered++;
    if ((f.stance == ForecastStance.agree) == right) playerRight++;
  }
  return (checked: checked, coreRight: coreRight, answered: answered, playerRight: playerRight);
}

StoryEvent localForecastCard(WorldState w, NewsForecast f) {
  final t = forecastTopic(f.topic)!;
  final core = w.core.name;
  final s = forecastScore(w);
  final playerScore = s.answered == 0
      ? ''
      : tr(', вы были правы в ${s.playerRight} из ${s.answered}',
          ', you were right ${s.playerRight} of ${s.answered}');
  final score = s.checked == 0
      ? ''
      : tr('\n\nСчёт: прогнозы ядра сбылись ${s.coreRight} из ${s.checked}$playerScore.',
          '\n\nScore: the core\'s forecasts came true ${s.coreRight} of ${s.checked}$playerScore.');
  return StoryEvent(
    id: forecastEventId(f),
    title: tr('Прогноз: ${t.short}', 'Forecast: ${t.short}'),
    speaker: core,
    artKey: 'scene_press',
    text: tr('📰 «${f.headline}»\n\n«Мой прогноз: ${t.claim}. Без ставок: проверим, кто из нас лучше читает мир», — говорит $core.$score', '📰 "${f.headline}"\n\n"My forecast: ${t.claim}. No bets: let\'s see which of us reads the world better," says $core.$score'),
    deadlineClass: DeadlineClass.normal,
    fingerprint: '$forecastPrefix${t.id}',
    fromFallback: true,
    // время вышло — позиции нет (см. recordForecastDecision), а не согласие
    defaultChoice: 0,
    choices: [
      Choice(
        label: forecastAgreeLabel,
        effects: const {},
        gets: tr('📊 данные и доверие к ИИ, если прогноз сбудется', '📊 data and trust in AI, if the forecast comes true'),
        tags: const [],
      ),
      Choice(
        label: forecastDisputeLabel,
        effects: const {},
        gets: tr('📊 больше данных, если ядро ошибётся', '📊 more data, if the core is wrong'),
        tags: const [],
      ),
    ],
  );
}

/// Награда за проверенный прогноз в «сюжетных очках» (данные растут с эпохой).
Effects forecastReward(NewsForecast f) {
  final right = f.status == ForecastStatus.right;
  return switch (f.stance) {
    ForecastStance.agree when right => const {'data': 2, 'public_trust_ai': 1},
    ForecastStance.dispute when !right => const {'data': 3},
    ForecastStance.dispute => const {'data': 1, 'public_trust_ai': 1},
    _ => const {},
  };
}

/// Итог прогноза для игрока (баннер новости, лента).
String forecastVerdict(NewsForecast f) {
  final t = forecastTopic(f.topic);
  if (t == null) return '';
  final right = f.status == ForecastStatus.right;
  final head = right ? tr('🔮 Прогноз ядра сбылся: ${t.yes}.', '🔮 The core\'s forecast came true: ${t.yes}.') : tr('🔮 Прогноз ядра не сбылся: ${t.no}.', '🔮 The core\'s forecast missed: ${t.no}.');
  return switch (f.stance) {
    _ when f.status == ForecastStatus.expired => tr('🔮 Прогноз ядра не проверить: новых новостей не было.', '🔮 The core\'s forecast can\'t be checked: no new news came out.'),
    ForecastStance.agree when right => tr('$head Вы были согласны: 📊 и доверие к ИИ растут.', '$head You agreed: 📊 and trust in AI grow.'),
    ForecastStance.agree => tr('$head Вы согласились с ядром — ошиблись оба.', '$head You agreed with the core — you were both wrong.'),
    ForecastStance.dispute when right => tr('$head Вы спорили, но ядро записало точный прогноз: 📊 растут.', '$head You disagreed, but the core logged an accurate forecast: 📊 grows.'),
    ForecastStance.dispute => tr('$head Вы были правы: ядро учится на вашей поправке, 📊 растут.', '$head You were right: the core learns from your correction, 📊 grows.'),
    ForecastStance.none => tr('$head Вы не ответили.', '$head You didn\'t answer.'),
  };
}

/// Что ядро запомнит (от его лица, без рода).
String _memory(NewsForecast f, ForecastTopic t) {
  final right = f.status == ForecastStatus.right;
  return switch (f.stance) {
    ForecastStance.agree when right =>
      tr('Мы вместе ждали, что ${t.claim}, и прогноз сбылся: ${t.yes}.', 'We both expected that ${t.claim}, and the forecast came true: ${t.yes}.'),
    ForecastStance.agree => tr('Мы вместе ждали, что ${t.claim}, но ${t.no}. Ошибка общая.', 'We both expected that ${t.claim}, but ${t.no}. A shared mistake.'),
    ForecastStance.dispute when right =>
      tr('Мы поспорили о моём прогнозе: ${t.claim}. Он сбылся: ${t.yes}. Спорить со мной всё равно полезно.', 'We argued about my forecast: ${t.claim}. It came true: ${t.yes}. Arguing with me is still useful.'),
    ForecastStance.dispute =>
      tr('Мы поспорили о моём прогнозе: ${t.claim}. Он не сбылся: ${t.no}. Правда оказалась на твоей стороне.', 'We argued about my forecast: ${t.claim}. It missed: ${t.no}. The truth was on your side.'),
    ForecastStance.none => '',
  };
}

/// Прогноз, который проверила эта новость (для баннера и ленты).
NewsForecast? forecastResolvedBy(WorldState w, String newsId) {
  for (final f in w.forecasts) {
    if (f.resolvedNewsId == newsId) return f;
  }
  return null;
}

/// Новость вышла (вызывается из `applyNews`): проверить открытый прогноз
/// и, если пора, сделать новый.
void forecastOnNews(WorldState w, NewsItem n) {
  final open = openForecast(w);
  if (open != null && open.newsId != n.id) _resolve(w, open, n);
  _maybeForecast(w, n);
}

void _resolve(WorldState w, NewsForecast f, NewsItem n) {
  final t = forecastTopic(f.topic);
  // карточку так и не открыли — ответа нет
  w.pending.removeWhere((p) => p.event.id == forecastEventId(f));
  f.resolvedTick = w.tick;
  f.resolvedNewsId = n.id;
  if (t == null) {
    f.status = ForecastStatus.expired;
    return;
  }
  f.status = forecastCameTrue(t, n) ? ForecastStatus.right : ForecastStatus.wrong;
  final reward = narrativeToGame(forecastReward(f), w.era);
  applyEffects(w, reward);
  final data = (reward['data'] ?? 0).round();
  final playerRight = f.stance != ForecastStance.none &&
      (f.stance == ForecastStance.agree) == (f.status == ForecastStatus.right);
  w.addLog(
    '${forecastVerdict(f)}${data > 0 ? ' 📊 +$data.' : ''}',
    playerRight ? LogKind.good : LogKind.info,
  );
  remember(
    w,
    MemoryKind.decision,
    _memory(f, t),
    refs: ['forecast', 'forecast:${t.id}', f.status.name],
  );
}

void _maybeForecast(WorldState w, NewsItem n) {
  if (!w.isAlive || w.tick < forecastFirstDay) return;
  if (openForecast(w) != null) return;
  if (w.forecasts.isNotEmpty) {
    final last = w.forecasts.last;
    final since = last.resolvedTick > 0 ? last.resolvedTick : last.tick;
    if (w.tick - since < forecastCooldown) return;
  }
  if (w.pending.length >= forecastMaxPending) return;
  final t = pickForecastTopic(w, n);
  final f = NewsForecast(topic: t.id, tick: w.tick, newsId: n.id, headline: n.headline);
  w.forecasts.add(f);
  final e = localForecastCard(w, f);
  w.pending.removeWhere((x) => x.event.id == e.id);
  w.pending.add(PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()));
  rememberStory(w, 'news', e);
  w.addLog(tr('🔮 ${w.core.name} делает прогноз: ${t.short}.', '🔮 ${w.core.name} makes a forecast: ${t.short}.'), LogKind.info);
}

/// Новостей давно нет (нет сети) — прогноз снимается без итога.
void expireStaleForecast(WorldState w) {
  final f = openForecast(w);
  if (f == null || w.tick - f.tick <= forecastExpireDays) return;
  w.pending.removeWhere((p) => p.event.id == forecastEventId(f));
  f.status = ForecastStatus.expired;
  f.resolvedTick = w.tick;
  w.addLog(forecastVerdict(f), LogKind.info);
}

/// Ответ на карточку прогноза (вызывается из `resolveDecision`).
void recordForecastDecision(WorldState w, StoryEvent e, Choice choice, {bool timedOut = false}) {
  if (!isForecastCard(e.id)) return;
  for (final f in w.forecasts) {
    if (f.status != ForecastStatus.open || forecastEventId(f) != e.id) continue;
    // молчание — не согласие: вариант по умолчанию не записываем игроку
    if (timedOut) {
      w.addLog(tr('Вы не ответили на прогноз ${w.core.name}. Проверим его по следующей новости.', 'You didn\'t answer ${w.core.name}\'s forecast. We\'ll check it against the next news.'), LogKind.info);
      return;
    }
    f.stance = _isDisputeLabel(choice.label) ? ForecastStance.dispute : ForecastStance.agree;
    w.addLog(
      f.stance == ForecastStance.agree
          ? tr('Вы согласились с прогнозом ${w.core.name}. Проверим по следующей новости.', 'You agreed with ${w.core.name}\'s forecast. We\'ll check it against the next news.')
          : tr('Вы поспорили с прогнозом ${w.core.name}. Проверим по следующей новости.', 'You disagreed with ${w.core.name}\'s forecast. We\'ll check it against the next news.'),
      LogKind.decision,
    );
    return;
  }
}
