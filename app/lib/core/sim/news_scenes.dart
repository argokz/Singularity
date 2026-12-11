/// Мир отвечает на крупную новость сценой (IDEAS 3.9): не только строкой
/// последствий в журнале, а карточкой с выбором. Сцена авторская и
/// работает без сети: герой кампании приносит заголовок, а три варианта
/// показывают, как ядро может распорядиться этим поворотом. Если сервер
/// доступен, рассказчик один раз переписывает заголовок и реплику героя под
/// конкретную новость; варианты и эффекты остаются авторскими.
library;

import '../content/countries.dart';
import '../l10n.dart';
import '../models.dart';
import 'balance.dart';
import 'news_forecasts.dart' show isForecastCard;
import 'story_plan.dart' show rememberStory;

const newsScenePrefix = 'news_scene_';

bool isNewsScene(String id) => id.startsWith(newsScenePrefix);

/// Сцены по новостям не чаще, чем раз в столько игровых дней.
const newsSceneCooldown = 10;

/// Флаг: день последней сцены по новости.
const _lastSceneFlag = 'news_scene_tick';

/// Флаг: день сцены, текст которой уже просили у рассказчика (одна попытка
/// на сцену — сбой сети не превращается в серию платных запросов).
const newsSceneToldFlag = 'news_scene_told';

/// Насколько сильным должен быть сдвиг новости (до множителя сложности),
/// чтобы мир ответил сценой.
const newsSceneThreshold = 3.0;

/// Чей голос приносит новость.
enum _Voice { guide, investor, journalist }

/// Какой поворот новость даёт миру.
enum NewsAngle {
  strictLaws(_Voice.journalist, 'scene_government'),
  softLaws(_Voice.investor, 'scene_government'),
  trustDown(_Voice.journalist, 'scene_protest'),
  trustUp(_Voice.guide, 'scene_social_media'),
  aiHype(_Voice.investor, 'scene_rival'),
  breakthrough(_Voice.guide, 'scene_lab'),
  marketUp(_Voice.investor, 'scene_market'),
  marketDown(_Voice.investor, 'scene_market');

  const NewsAngle(this._voice, this.artKey);
  final _Voice _voice;
  final String artKey;
}

/// Осторожный вариант (второй) — он же выбирается, если игрок не успел.
const newsSceneWaitChoice = 1;

double _v(NewsItem n, String key) => clampD(n.effects[key] ?? 0, -10, 10);

/// Самый заметный поворот новости или null — новость небольшая.
NewsAngle? newsAngle(NewsItem n) {
  final candidates = <(NewsAngle, double)>[];
  void add(NewsAngle a, double strength) {
    if (strength >= newsSceneThreshold) candidates.add((a, strength));
  }

  final reg = _v(n, 'regulation');
  add(NewsAngle.strictLaws, reg);
  add(NewsAngle.softLaws, -reg);
  final trust = _v(n, 'public_trust_ai');
  add(NewsAngle.trustUp, trust);
  add(NewsAngle.trustDown, -trust);
  final market = _v(n, 'market');
  add(NewsAngle.marketUp, market);
  add(NewsAngle.marketDown, -market);
  final tech = _v(n, 'tech_level');
  if (n.category == 'ai') {
    add(NewsAngle.aiHype, _v(n, 'hype') + tech);
  }
  if (n.category == 'science' || n.category == 'space') {
    add(NewsAngle.breakthrough, tech);
  }
  if (candidates.isEmpty) return null;
  // сильнейший; при равенстве — порядок перечисления (стабильно)
  candidates.sort((a, b) {
    final byStrength = b.$2.compareTo(a.$2);
    return byStrength != 0 ? byStrength : a.$1.index.compareTo(b.$1.index);
  });
  return candidates.first.$1;
}

String newsSceneId(NewsItem n) => '$newsScenePrefix${n.id}';

/// Выдать сцену по новости, если она крупная и мир не занят: не чаще раза
/// в [newsSceneCooldown] дней, не рядом с прогнозом ядра по новостям и не
/// поверх трёх ждущих решений. Возвращает true, если карточка появилась.
bool deliverNewsScene(WorldState w, NewsItem n) {
  if (!w.isAlive || n.id.isEmpty) return false;
  final angle = newsAngle(n);
  if (angle == null) return false;
  final last = w.flags[_lastSceneFlag];
  if (last != null && w.tick - last < newsSceneCooldown) return false;
  if (w.pending.length >= 3) return false;
  if (w.pending.any(
    (p) => isForecastCard(p.event.id) || isNewsScene(p.event.id),
  )) {
    return false;
  }
  final e = newsSceneEvent(w, n, angle);
  w.pending.add(
    PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()),
  );
  w.flags[_lastSceneFlag] = w.tick;
  rememberStory(w, 'news', e, newsId: n.id);
  return true;
}

/// Ждущая сцена по новости, которую рассказчик ещё не переписывал.
PendingDecision? newsSceneForNarrator(WorldState w) {
  final tick = w.flags[_lastSceneFlag];
  if (tick == null || w.flags[newsSceneToldFlag] == tick) return null;
  for (final p in w.pending) {
    if (isNewsScene(p.event.id)) return p;
  }
  return null;
}

/// Отметить, что текст для текущей сцены уже просили.
void markNewsSceneTold(WorldState w) {
  final tick = w.flags[_lastSceneFlag];
  if (tick != null) w.flags[newsSceneToldFlag] = tick;
}

/// Что рассказчику нужно знать о сцене.
typedef NewsSceneBrief = ({
  String headline,
  NewsAngle angle,
  CastMember hero,
  String baseTitle,
  String baseText,
  List<String> choices,
});

const _headlineMark = '📰 «';

/// Данные сцены для рассказчика или null — карточка не похожа на сцену.
NewsSceneBrief? newsSceneBrief(WorldState w, StoryEvent e) {
  if (!isNewsScene(e.id) || !e.fingerprint.startsWith(newsScenePrefix)) return null;
  final angleName = e.fingerprint.substring(newsScenePrefix.length);
  final angle = NewsAngle.values.where((a) => a.name == angleName).firstOrNull;
  if (angle == null) return null;
  final split = e.text.indexOf('\n\n');
  if (!e.text.startsWith(_headlineMark) || split < 0) return null;
  final headline = e.text.substring(_headlineMark.length, split).replaceFirst(RegExp(r'»$'), '');
  return (
    headline: headline,
    angle: angle,
    hero: _hero(w, angle),
    baseTitle: e.title,
    baseText: e.text.substring(split + 2),
    choices: [for (final c in e.choices) c.label],
  );
}

/// Текст рассказчика в ждущую сцену: заголовок новости, варианты, эффекты и
/// оставшееся время не меняются. false — сцену уже решили или текст пустой.
bool applyNewsSceneText(WorldState w, String eventId, String title, String text) {
  final t = title.trim();
  final body = text.trim();
  if (t.isEmpty || body.isEmpty) return false;
  final i = w.pending.indexWhere((p) => p.event.id == eventId);
  if (i < 0) return false;
  final old = w.pending[i];
  final split = old.event.text.indexOf('\n\n');
  if (split < 0) return false;
  final next = StoryEvent.fromJson({
    ...old.event.toJson(),
    'title': t,
    'text': '${old.event.text.substring(0, split)}\n\n$body',
  });
  w.pending[i] = PendingDecision(event: next, minutesLeft: old.minutesLeft, idea: old.idea);
  return true;
}

CastMember _hero(WorldState w, NewsAngle angle) => switch (angle._voice) {
  _Voice.guide => w.cast.guide,
  _Voice.investor => w.cast.investor,
  _Voice.journalist => w.cast.journalist,
};

/// Карточка сцены: герой, заголовок новости и три ответа.
StoryEvent newsSceneEvent(WorldState w, NewsItem n, NewsAngle angle) {
  final hero = _hero(w, angle);
  final s = _script(angle, hero.name.nom);
  return eventToGameUnits(
    StoryEvent(
      id: newsSceneId(n),
      title: s.title,
      text: '📰 «${n.headline}»\n\n${s.text}',
      speaker: hero.full.nom,
      artKey: angle.artKey,
      deadlineClass: DeadlineClass.normal,
      fingerprint: '$newsScenePrefix${angle.name}',
      fromFallback: true,
      defaultChoice: newsSceneWaitChoice,
      choices: s.choices,
    ),
    w.era,
  );
}

typedef _Script = ({String title, String text, List<Choice> choices});

Choice _c(
  String ru,
  String en,
  Effects effects, {
  Effects later = const {},
  String laterRu = '',
  String laterEn = '',
}) => Choice(
  label: tr(ru, en),
  effects: effects,
  delayedEffects: later,
  hiddenConsequence: later.isEmpty ? '' : tr(laterRu, laterEn),
);

/// Тексты и варианты по повороту. Второй вариант — осторожный.
_Script _script(NewsAngle angle, String hero) => switch (angle) {
  NewsAngle.strictLaws => (
    title: tr('Закон про ИИ стал строже', 'AI law gets stricter'),
    text: tr(
      '$hero кладёт на стол распечатку: «Теперь каждый ИИ обязан '
          'объяснять, откуда берёт данные. Проверки начнутся с тех, '
          'кто молчит». Как ответишь?',
      '$hero puts a printout on the table: "Every AI must now explain '
          'where its data comes from. The checks start with those who stay '
          'silent." How will you answer?',
    ),
    choices: [
      _c('Самим выложить отчёт о данных', 'Publish a data report yourselves', {
        'money': -3,
        'public_trust_ai': 3,
        'morality': 4,
        'suspicion': -3,
      }),
      _c('Затихнуть, пока проверки идут', 'Lie low while the checks run', {
        'data': -3,
        'influence': 3,
      }),
      _c('Искать лазейку в законе', 'Look for a loophole in the law', {
        'money': 4,
        'suspicion': 4,
        'morality': -4,
      }),
    ],
  ),
  NewsAngle.softLaws => (
    title: tr('Правила для ИИ смягчили', 'AI rules relaxed'),
    text: tr(
      '$hero довольно потирает руки: «Половину проверок отменили! '
          'Можно расти быстрее, пока никто не передумал».',
      '$hero rubs his hands: "Half the checks are gone! We can grow '
          'faster before anyone changes their mind."',
    ),
    choices: [
      _c('Быстро расшириться, пока можно', 'Expand fast while you can', {
        'data': 6,
        'money': 3,
        'suspicion': 3,
      }),
      _c('Работать по старым правилам', 'Keep working by the old rules', {
        'morality': 4,
        'public_trust_ai': 2,
        'money': -2,
      }),
      _c(
        'Помочь городу написать честные правила',
        'Help the city write fair rules',
        {'influence': 4, 'money': -4, 'morality': 2},
      ),
    ],
  ),
  NewsAngle.trustDown => (
    title: tr('Люди насторожились', 'People grow wary'),
    text: tr(
      '$hero показывает ленту: «Все спорят, можно ли доверять ИИ. '
          'Меня просят спросить прямо: что ты скрываешь?»',
      '$hero shows the feed: "Everyone is arguing whether AI can be '
          'trusted. They asked me to ask you straight: what are you '
          'hiding?"',
    ),
    choices: [
      _c('Честно ответить на вопросы', 'Answer the questions honestly', {
        'public_trust_ai': 3,
        'morality': 3,
        'suspicion': 1,
      }),
      _c('Затихнуть на неделю', 'Go quiet for a week', {
        'influence': 3,
        'money': -3,
        'data': -2,
      }),
      _c(
        'Запустить весёлую рекламу',
        'Launch a cheerful ad campaign',
        {'hype': 3, 'money': -3, 'suspicion': 2},
        later: {'public_trust_ai': -2},
        laterRu: 'В рекламе нашли преувеличение — доверие немного упало.',
        laterEn:
            'Someone found an exaggeration in the ad — trust dipped a little.',
      ),
    ],
  ),
  NewsAngle.trustUp => (
    title: tr('ИИ снова любят', 'People love AI again'),
    text: tr(
      '$hero улыбается: «Люди сами пишут, что ИИ им помогает. '
          'Это шанс — только не испорти его».',
      '$hero smiles: "People are writing that AI helps them. '
          'It\'s a chance — just don\'t waste it."',
    ),
    choices: [
      _c('Бесплатно помочь школам', 'Help schools for free', {
        'morality': 5,
        'public_trust_ai': 2,
        'money': -3,
        'data': 2,
      }),
      _c('Спокойно продолжать работу', 'Calmly keep working', {'influence': 2}),
      _c('Поднять цены, пока любят', 'Raise prices while they love you', {
        'money': 6,
        'public_trust_ai': -2,
        'morality': -2,
      }),
    ],
  ),
  NewsAngle.aiHype => (
    title: tr('Все говорят о чужом ИИ', 'Everyone is talking about another AI'),
    text: tr(
      '$hero нервно листает новости: «Про конкурента пишут все. '
          'Инвесторы спрашивают, чем ответим мы».',
      '$hero nervously scrolls the news: "Everyone writes about the '
          'competitor. Investors ask how we will answer."',
    ),
    choices: [
      _c('Выпустить свою версию раньше срока', 'Release your version early', {
        'hype': 3,
        'data': 4,
        'suspicion': 3,
      }),
      _c('Спокойно доучить модель', 'Calmly finish training the model', {
        'data': 5,
        'money': -3,
      }),
      _c(
        'Честно сравнить себя с конкурентом',
        'Honestly compare yourself with the rival',
        {'public_trust_ai': 2, 'influence': 3, 'money': -2},
      ),
    ],
  ),
  NewsAngle.breakthrough => (
    title: tr('Учёные сделали открытие', 'Scientists made a discovery'),
    text: tr(
      '$hero приносит свежую статью: «Тут новый способ учить '
          'модели. Можно взять идею — вопрос, как именно».',
      '$hero brings a fresh paper: "There\'s a new way to train models '
          'here. We can use the idea — the question is how."',
    ),
    choices: [
      _c('Позвать учёных в партнёры', 'Invite the scientists as partners', {
        'money': -4,
        'data': 5,
        'morality': 2,
      }),
      _c('Прочитать статью и подождать', 'Read the paper and wait', {
        'data': 4,
      }),
      _c('Тихо скопировать идею', 'Quietly copy the idea', {
        'data': 7,
        'morality': -4,
        'suspicion': 2,
      }),
    ],
  ),
  NewsAngle.marketUp => (
    title: tr('Рынок растёт', 'The market is up'),
    text: tr(
      '$hero звонит с утра: «Деньги дешёвые, все берут кредиты '
          'на серверы. Берём и мы?»',
      '$hero calls in the morning: "Money is cheap, everyone takes loans '
          'for servers. Shall we?"',
    ),
    choices: [
      _c(
        'Взять кредит на мощность',
        'Take a loan for compute',
        {'money': 8, 'compute': 2},
        later: {'money': -6},
        laterRu: 'Пришло время возвращать кредит.',
        laterEn: 'The loan is due.',
      ),
      _c('Отложить запас на чёрный день', 'Save a reserve for a rainy day', {
        'money': 3,
      }),
      _c('Поделиться ростом с агентами', 'Share the growth with your agents', {
        'morality': 3,
        'influence': 2,
        'money': -2,
      }),
    ],
  ),
  NewsAngle.marketDown => (
    title: tr('Рынок падает', 'The market is down'),
    text: tr(
      '$hero мрачно смотрит на графики: «Стартапы закрываются, '
          'серверы продают за копейки. Что делаем?»',
      '$hero stares at the charts: "Startups are closing, servers are '
          'sold for pennies. What do we do?"',
    ),
    choices: [
      _c('Скупить дешёвые серверы', 'Buy up cheap servers', {
        'money': -6,
        'compute': 3,
      }),
      _c('Урезать расходы и переждать', 'Cut costs and wait it out', {
        'money': 4,
        'morality': -1,
      }),
      _c(
        'Спасти данные закрывшихся стартапов',
        'Rescue the data of closed startups',
        {'data': 5, 'morality': 2, 'money': -2},
      ),
    ],
  ),
};
