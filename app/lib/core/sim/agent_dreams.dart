import '../models.dart';
import 'ai_mind.dart';
import 'balance.dart';
import 'core_memory.dart';

/// Агенты — не расходник, а люди со своими целями (как в Crusader Kings):
/// у каждого мечта, у некоторых — друг по команде, а ушедший к сопернику
/// однажды напомнит о себе карточкой «Старый знакомый».
///
/// Здесь нет вызовов ГСЧ симуляции: мечта и исход «Старого знакомого»
/// выводятся из seed, чтобы прежние партии и бот баланса не сдвигались.

class AgentDream {
  final String id;
  final String title;
  const AgentDream(this.id, this.title);
}

const agentDreams = <AgentDream>[
  AgentDream('veteran', 'Стать ветераном'),
  AgentDream('home', 'Помочь родному региону'),
  AgentDream('streak', 'Серия удач'),
  AgentDream('mentor', 'Учиться у лучших'),
  AgentDream('duo', 'Найти напарника'),
];

/// Мечта «Серия удач»: столько удачных заданий подряд.
const dreamStreak = 3;

/// Мечта «Стать ветераном»: такой уровень.
const dreamVeteranLevel = 3;

/// Прибавка лояльности, когда мечта сбылась.
const dreamLoyaltyBonus = 20.0;

/// Друг поймал / вернулся / ушёл: сдвиг лояльности.
const bondCapturedLoyalty = -10.0;
const bondRescuedLoyalty = 10.0;
const bondDefectedLoyalty = -15.0;

/// Через сколько дней ушедший агент напомнит о себе.
const defectorReturnDelay = 8;

AgentDream? dreamById(String id) {
  for (final d in agentDreams) {
    if (d.id == id) return d;
  }
  return null;
}

/// Мечта при найме: по seed мира и id агента. «Напарник» — только когда
/// пары уже бывают (с «Корпорации»).
void assignDream(WorldState w, Agent a) {
  if (a.dream.isNotEmpty) return;
  final pool = [
    for (final d in agentDreams)
      if (d.id != 'duo' || w.era.index >= Era.corporation.index) d,
  ];
  final h = stableHash('${w.seed}|${a.id}|dream');
  final d = pool[h % pool.length];
  a.dream = d.id;
  if (d.id == 'home' && w.regions.isNotEmpty) {
    a.dreamParam = w.regions[(h ~/ 7) % w.regions.length].id;
  }
}

/// Мечта словами (интерфейс: «вы»).
String dreamText(WorldState w, Agent a) {
  final d = dreamById(a.dream);
  if (d == null) return '';
  final what = switch (a.dream) {
    'veteran' => 'дорасти до $dreamVeteranLevel-го уровня',
    'home' => 'удачное задание в регионе «${w.region(a.dreamParam)?.name ?? a.dreamParam}»',
    'streak' => '$dreamStreak удачных задания подряд (сейчас ${a.dreamProgress})',
    'mentor' => 'пройти обучение',
    'duo' => 'удачное задание в паре',
    _ => '',
  };
  return a.dreamDone ? '${d.title} — сбылась ✓' : '${d.title}: $what';
}

void _fulfil(WorldState w, Agent a) {
  if (a.dreamDone || a.dream.isEmpty) return;
  a.dreamDone = true;
  a.loyalty = clampD(a.loyalty + dreamLoyaltyBonus, 0, 100);
  final title = dreamById(a.dream)?.title ?? a.dream;
  w.addLog('${a.name}: мечта сбылась — «$title». ❤ +${dreamLoyaltyBonus.round()}, '
      'теперь ${g(a.gender, 'он', 'она')} теряет веру вдвое медленнее.', LogKind.good);
  remember(w, MemoryKind.agent, '${a.name} ${g(a.gender, 'исполнил', 'исполнила')} мечту: «$title»',
      refs: [a.name]);
}

/// Удачное задание: серия, родной регион, напарник, дружба.
void dreamsOnMissionSuccess(WorldState w, Agent a, Region region, Agent? partner) {
  for (final x in [a, ?partner]) {
    assignDream(w, x);
    x.dreamProgress = x.dream == 'streak' ? x.dreamProgress + 1 : x.dreamProgress;
    if (x.dream == 'streak' && x.dreamProgress >= dreamStreak) _fulfil(w, x);
    if (x.dream == 'home' && x.dreamParam == region.id) _fulfil(w, x);
    if (x.dream == 'duo' && partner != null) _fulfil(w, x);
  }
  if (partner != null && a.bondId.isEmpty && partner.bondId.isEmpty) {
    a.bondId = partner.id;
    partner.bondId = a.id;
    w.addLog('${a.name} и ${partner.name} подружились на задании: теперь переживают друг за друга.',
        LogKind.good);
  }
}

/// Провал обрывает серию удач.
void dreamsOnMissionFail(Agent a) {
  if (a.dream == 'streak') a.dreamProgress = 0;
}

/// Новый уровень (задание или обучение).
void dreamsOnLevel(WorldState w, Agent a, {bool training = false}) {
  assignDream(w, a);
  if (a.dream == 'veteran' && a.level >= dreamVeteranLevel) _fulfil(w, a);
  if (training && a.dream == 'mentor') _fulfil(w, a);
}

/// Друг по команде (активный) или null.
Agent? bondOf(WorldState w, Agent a) {
  if (a.bondId.isEmpty) return null;
  for (final o in w.agents) {
    if (o.id == a.bondId && o.isActive) return o;
  }
  return null;
}

/// С исполненной мечтой лояльность падает вдвое медленнее.
double dreamLoyaltyDrift(Agent a, double drift) => a.dreamDone && drift < 0 ? drift * 0.5 : drift;

/// Агента поймали: друг переживает.
void bondOnCaptured(WorldState w, Agent a) {
  final f = bondOf(w, a);
  if (f == null) return;
  f.loyalty = clampD(f.loyalty + bondCapturedLoyalty, 0, 100);
  w.addLog('${f.name} места себе не находит: ${a.name} в плену. ❤ ${bondCapturedLoyalty.round()}.', LogKind.bad);
}

/// Агента вызволили: друг рад.
void bondOnRescued(WorldState w, Agent a) {
  final f = bondOf(w, a);
  if (f == null) return;
  f.loyalty = clampD(f.loyalty + bondRescuedLoyalty, 0, 100);
  w.addLog('${f.name} встречает ${a.name} у дверей гаража. ❤ +${bondRescuedLoyalty.round()}.', LogKind.good);
}

/// Агент ушёл к сопернику [rivalId] (пусто — просто ушёл).
void agentDefected(WorldState w, Agent a, String rivalId) {
  a.defectedTo = rivalId;
  a.defectedTick = w.tick;
  final f = bondOf(w, a);
  if (f != null) {
    f.loyalty = clampD(f.loyalty + bondDefectedLoyalty, 0, 100);
    w.addLog(
        '${f.name} ${g(f.gender, 'остался', 'осталась')} без друга: ${a.name} ${g(a.gender, 'ушёл', 'ушла')} '
        'к сопернику. ❤ ${bondDefectedLoyalty.round()}.',
        LogKind.bad);
  }
}

// ---------------------------------------------------------------------------
// «Старый знакомый»: ушедший агент напоминает о себе
// ---------------------------------------------------------------------------

const _defectorPrefix = 'defector_';

bool isDefectorCard(String eventId) => eventId.startsWith(_defectorPrefix);

/// Ушедший агент, которому пора напомнить о себе (или null).
Agent? defectorReturnDue(WorldState w) {
  if (!w.isAlive || w.pending.any((p) => isDefectorCard(p.event.id))) return null;
  for (final a in w.agents) {
    if (a.status != AgentStatus.defected || a.defectedTo.isEmpty || a.returnOffered) continue;
    if (w.tick < a.defectedTick + defectorReturnDelay) continue;
    final r = w.rival(a.defectedTo);
    if (r == null || r.defeated) continue;
    return a;
  }
  return null;
}

/// Вернётся ли агент, если позвать: с другом в команде — да, иначе как
/// повезёт (по seed).
bool defectorWouldReturn(WorldState w, Agent a) =>
    bondOf(w, a) != null || stableHash('${w.seed}|${a.id}|return') % 2 == 0;

StoryEvent localDefectorCard(WorldState w, Agent a) {
  final r = w.rival(a.defectedTo)!;
  final f = bondOf(w, a);
  final text = '${a.name} теперь работает на ${r.name} и пишет в старый общий чат: '
      '«Скучаю по нашему гаражу. Но тут хотя бы слушают».'
      '${f == null ? '' : ' ${f.name} отвечает первым и просит вас что-нибудь придумать.'}';
  return eventToGameUnits(
      StoryEvent(
        id: '$_defectorPrefix${a.id}',
        title: 'Старый знакомый',
        text: text,
        speaker: a.name,
        artKey: 'scene_rival',
        deadlineClass: DeadlineClass.normal,
        choices: [
          Choice(label: 'Позвать обратно', effects: const {'money': -6}),
          Choice(label: 'Выведать планы соперника', effects: const {'suspicion': 2}),
          Choice(label: 'Отпустить с миром', effects: const {'morality': 2}),
        ],
        fingerprint: 'defector_${a.cls.name}',
        fromFallback: true,
      ),
      w.era);
}

void deliverDefectorCard(WorldState w) {
  final a = defectorReturnDue(w);
  if (a == null) return;
  a.returnOffered = true;
  final e = localDefectorCard(w, a);
  w.pending.add(PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()));
  fixAiIdea(w, e);
}

/// Решение по «Старому знакомому».
void recordDefectorDecision(WorldState w, StoryEvent event, Choice choice) {
  if (!isDefectorCard(event.id)) return;
  final id = event.id.substring(_defectorPrefix.length);
  Agent? a;
  for (final x in w.agents) {
    if (x.id == id) a = x;
  }
  if (a == null || a.status != AgentStatus.defected) return;
  final r = w.rival(a.defectedTo);
  switch (event.choices.indexOf(choice)) {
    case 0:
      if (defectorWouldReturn(w, a)) {
        a.status = AgentStatus.idle;
        a.loyalty = 45;
        a.busyUntil = w.tick;
        a.defectedTo = '';
        if (r != null) r.power = clampD(r.power - 5, 0, 100);
        w.addLog('${a.name} ${g(a.gender, 'вернулся', 'вернулась')} в команду. ${r?.name ?? 'Соперник'} теряет силу.',
            LogKind.good);
        remember(w, MemoryKind.agent, '${a.name} ${g(a.gender, 'вернулся', 'вернулась')} от соперника',
            refs: [a.name]);
      } else {
        w.addLog('${a.name} ${g(a.gender, 'ответил', 'ответила')}: «Поздно. Удачи вам».', LogKind.bad);
      }
    case 1:
      if (r != null) r.power = clampD(r.power - 8, 0, 100);
      w.addLog('${a.name} по старой дружбе ${g(a.gender, 'рассказал', 'рассказала')} о планах ${r?.name ?? 'соперника'}.',
          LogKind.good);
    default:
      w.addLog('${a.name} остаётся у соперника. Вы пожелали удачи.', LogKind.info);
  }
}
