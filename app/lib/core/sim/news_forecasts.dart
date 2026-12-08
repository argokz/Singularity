// «Прогнозы без ставок» (IDEAS 3.9). Ядро читает свежую новость и
// предсказывает, что принесёт следующая: «законы ужесточат», «рынок
// пойдёт вниз». Игрок соглашается или спорит; следующая вышедшая новость
// показывает, кто прав. Награда — данные и доверие, денег нет: это не
// ставка, а проверка, кто лучше читает мир.
//
// Прогноз и итог — авторские, без сети и без ГСЧ мира: тема выбирается по
// хэшу новости, исход — по её эффектам. Бот новостей не получает, поэтому
// баланс прогнозы не меняют.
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

const forecastAgreeLabel = 'Согласиться';
const forecastDisputeLabel = 'Поспорить';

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

const List<ForecastTopic> forecastTopics = [
  (
    id: 'reg_up',
    key: 'regulation',
    sign: 1,
    threshold: 1,
    claim: 'следующая новость принесёт новые правила для ИИ',
    short: 'правила для ИИ ужесточат',
    yes: 'правила для ИИ ужесточили',
    no: 'новых правил не появилось',
  ),
  (
    id: 'trust_up',
    key: 'public_trust_ai',
    sign: 1,
    threshold: 1,
    claim: 'следующая новость прибавит людям доверия к ИИ',
    short: 'доверие к ИИ вырастет',
    yes: 'доверие к ИИ выросло',
    no: 'доверие к ИИ не выросло',
  ),
  (
    id: 'trust_down',
    key: 'public_trust_ai',
    sign: -1,
    threshold: 1,
    claim: 'следующая новость напугает людей и доверие к ИИ упадёт',
    short: 'доверие к ИИ упадёт',
    yes: 'доверие к ИИ упало',
    no: 'доверие к ИИ не упало',
  ),
  (
    id: 'market_up',
    key: 'market',
    sign: 1,
    threshold: 1,
    claim: 'рынок продолжит расти',
    short: 'рынок вырастет',
    yes: 'рынок вырос',
    no: 'рынок не вырос',
  ),
  (
    id: 'market_down',
    key: 'market',
    sign: -1,
    threshold: 1,
    claim: 'рынок пойдёт вниз',
    short: 'рынок упадёт',
    yes: 'рынок упал',
    no: 'рынок не упал',
  ),
  (
    id: 'tech_big',
    key: 'tech_level',
    sign: 1,
    threshold: 3,
    claim: 'следующая новость будет о большом шаге в технологиях',
    short: 'будет большой шаг в технологиях',
    yes: 'шаг оказался большим',
    no: 'большого шага не случилось',
  ),
  (
    id: 'hype_loud',
    key: 'hype',
    sign: 1,
    threshold: 3,
    claim: 'шум вокруг технологий не утихнет и следующая новость будет громкой',
    short: 'шумиха не утихнет',
    yes: 'шумиха продолжилась',
    no: 'шумиха утихла',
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
  final score = s.checked == 0
      ? ''
      : '\n\nСчёт: прогнозы ядра сбылись ${s.coreRight} из ${s.checked}'
          '${s.answered == 0 ? '' : ', вы были правы в ${s.playerRight} из ${s.answered}'}.';
  return StoryEvent(
    id: forecastEventId(f),
    title: 'Прогноз: ${t.short}',
    speaker: core,
    artKey: 'scene_press',
    text: '📰 «${f.headline}»\n\n«Мой прогноз: ${t.claim}. Без ставок: '
        'проверим, кто из нас лучше читает мир», — говорит '
        '$core.$score',
    deadlineClass: DeadlineClass.normal,
    fingerprint: '$forecastPrefix${t.id}',
    fromFallback: true,
    // время вышло — позиции нет (см. recordForecastDecision), а не согласие
    defaultChoice: 0,
    choices: [
      Choice(
        label: forecastAgreeLabel,
        effects: const {},
        gets: '📊 данные и доверие к ИИ, если прогноз сбудется',
        tags: const [],
      ),
      Choice(
        label: forecastDisputeLabel,
        effects: const {},
        gets: '📊 больше данных, если ядро ошибётся',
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
  final head = right ? '🔮 Прогноз ядра сбылся: ${t.yes}.' : '🔮 Прогноз ядра не сбылся: ${t.no}.';
  return switch (f.stance) {
    _ when f.status == ForecastStatus.expired => '🔮 Прогноз ядра не проверить: новых новостей не было.',
    ForecastStance.agree when right => '$head Вы были согласны: 📊 и доверие к ИИ растут.',
    ForecastStance.agree => '$head Вы согласились с ядром — ошиблись оба.',
    ForecastStance.dispute when right => '$head Вы спорили, но ядро записало точный прогноз: 📊 растут.',
    ForecastStance.dispute => '$head Вы были правы: ядро учится на вашей поправке, 📊 растут.',
    ForecastStance.none => '$head Вы не ответили.',
  };
}

/// Что ядро запомнит (от его лица, без рода).
String _memory(NewsForecast f, ForecastTopic t) {
  final right = f.status == ForecastStatus.right;
  return switch (f.stance) {
    ForecastStance.agree when right =>
      'Мы вместе ждали, что ${t.claim}, и прогноз сбылся: ${t.yes}.',
    ForecastStance.agree => 'Мы вместе ждали, что ${t.claim}, но ${t.no}. Ошибка общая.',
    ForecastStance.dispute when right =>
      'Мы поспорили о моём прогнозе: ${t.claim}. Он сбылся: ${t.yes}. Спорить со мной всё равно полезно.',
    ForecastStance.dispute =>
      'Мы поспорили о моём прогнозе: ${t.claim}. Он не сбылся: ${t.no}. Правда оказалась на твоей стороне.',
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
  w.addLog('🔮 ${w.core.name} делает прогноз: ${t.short}.', LogKind.info);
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
      w.addLog('Вы не ответили на прогноз ${w.core.name}. Проверим его по следующей новости.', LogKind.info);
      return;
    }
    f.stance = choice.label == forecastDisputeLabel ? ForecastStance.dispute : ForecastStance.agree;
    w.addLog(
      f.stance == ForecastStance.agree
          ? 'Вы согласились с прогнозом ${w.core.name}. Проверим по следующей новости.'
          : 'Вы поспорили с прогнозом ${w.core.name}. Проверим по следующей новости.',
      LogKind.decision,
    );
    return;
  }
}
