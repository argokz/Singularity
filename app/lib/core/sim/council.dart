// «Совет региона» — глагол эпохи «Корпорация» (IDEAS 3.3). Раз в две
// недели совет региона, где у ядра больше всего доли, голосует по закону.
// Игрок видит, сколько из 9 голосов сейчас за его позицию, и до заседания
// разыгрывает до двух политических карт: каждая добавляет голоса, но
// стоит денег, данных, следа или доброты. Исход детерминирован: ГСЧ мира
// совет не трогает.
import '../l10n.dart';
import '../models.dart';
import 'ai_mind.dart' show nudgeHabit;
import 'balance.dart';
import 'core_memory.dart';
import 'story_plan.dart' show rememberStory;

const councilEra = Era.corporation;
const councilSeats = 9;
const councilMajority = 5;

/// Первое заседание — через несколько дней после начала эпохи, потом раз в
/// [councilInterval] дней.
const councilFirstDays = 4;
const councilInterval = 14;

/// Сколько карт можно разыграть на одном заседании.
const councilMaxCards = 2;

/// Очередь занята — заседание переносится на неделю, чтобы не копить карточки.
const councilMaxPending = 3;
const councilPrefix = 'council_';

/// Насколько карта сдвигает характер ядра (как решение по предложению ядра).
const councilHabitNudge = 1.5;

bool isCouncilCard(String id) => id.startsWith(councilPrefix);

/// Закон на голосовании. [wantPass] — позиция ядра: нужен ли ему этот закон.
enum CouncilBill {
  auditLaw(
    'Закон об аудите ИИ',
    'Каждую модель в регионе будут проверять перед запуском, а журналы — хранить три года.',
    false,
    'AI Audit Act',
    'Every model in the region will be checked before launch, and its logs kept for three years.',
  ),
  computeTax(
    'Налог на вычисления',
    'Дата-центры заплатят разовый сбор с каждой мощности, работающей в регионе.',
    false,
    'Compute Tax',
    'Data centers will pay a one-off levy on every bit of compute running in the region.',
  ),
  openData(
    'Открытые данные городов',
    'Транспорт, погода и очереди в поликлиниках станут открытыми для всех сервисов.',
    true,
    'Open City Data',
    'Transit, weather and clinic queues will be open to every service.',
  ),
  aiClinics(
    'ИИ-помощники в поликлиниках',
    'Поликлиники смогут записывать пациентов через ИИ-сервисы.',
    true,
    'AI Helpers in Clinics',
    'Clinics will be able to book patients through AI services.',
  );

  final String _title;
  final String _text;
  final bool wantPass;
  final String _titleEn;
  final String _textEn;
  const CouncilBill(this._title, this._text, this.wantPass, this._titleEn, this._textEn);

  String get title => tr(_title, _titleEn);
  String get text => tr(_text, _textEn);

  /// Позиция ядра словами.
  String get goal => wantPass ? tr('закон прошёл', 'the bill passes') : tr('закон провалился', 'the bill fails');
}

/// Политическая карта. Цена — в «сюжетных очках» (данные и деньги растут с
/// эпохой, как у карточек рассказчика).
enum CouncilCard {
  lobby('Лобби', 'Нанять лоббистов в совете.', 2, Habit.ambition,
      money: 6, trace: 4, note: '👁 след в регионе растёт',
      en: ('Lobby', 'Hire lobbyists on the council.', '👁 trace in the region grows')),
  coalition('Коалиция', 'Договориться с местной компанией.', 1, Habit.ambition,
      data: 6, stance: 6, note: 'власти региона теплеют',
      en: ('Coalition', 'Strike a deal with a local company.', 'regional authorities warm up')),
  leak('Утечка', 'Слить журналистам скандал соперника.', 2, Habit.cunning,
      trace: 6, morality: -6, note: '☯ доброта падает, 👁 след растёт',
      en: ('Leak', "Leak a rival's scandal to journalists.", '☯ kindness drops, 👁 trace grows')),
  hearings('Открытые слушания', 'Выступить перед жителями и ответить на вопросы.', 1, Habit.care,
      money: 2, morality: 4, note: '☯ доброта растёт; голос — только если ядро не злое',
      en: ('Public hearings', 'Face the residents and answer their questions.',
          "☯ kindness grows; the vote counts only if the core isn't evil"));

  final String _title;
  final String _text;

  /// Английские название, описание и примечание.
  final (String, String, String) en;
  final int votes;

  /// Какую черту характера ядра учит карта.
  final Habit habit;
  final double money;
  final double data;
  final double trace;
  final double stance;
  final double morality;
  /// Примечание к цене (по-русски; на экран — [sideNote]).
  final String note;
  const CouncilCard(
    this._title,
    this._text,
    this.votes,
    this.habit, {
    this.money = 0,
    this.data = 0,
    this.trace = 0,
    this.stance = 0,
    this.morality = 0,
    required this.note,
    required this.en,
  });

  String get title => tr(_title, en.$1);
  String get text => tr(_text, en.$2);
  String get sideNote => tr(note, en.$3);

  double moneyCost(WorldState w) => money * 5 * eraScale(w.era);
  double dataCost(WorldState w) => data * 5 * eraScale(w.era);
}

Region? councilRegion(WorldState w) {
  final s = w.council;
  return s == null ? null : w.region(s.regionId);
}

String councilEventId(CouncilSession s) => '$councilPrefix${s.number}';

/// Сколько голосов за позицию ядра без карт: власти, доля ядра, законы и
/// соперники региона.
int councilBaseVotes(WorldState w, Region r) {
  final v = 2.0 + r.stance / 40 + r.control / 40 - r.regulation / 30 - r.rivalTotal / 40;
  return v.round().clamp(1, councilSeats - 1).toInt();
}

/// Голоса карты сейчас (слушания не помогают злому ядру).
int councilCardVotes(WorldState w, CouncilCard c) =>
    c == CouncilCard.hearings && w.morality < 0 ? 0 : c.votes;

/// Во что обойдётся набор карт целиком.
({double money, double data}) councilCost(WorldState w, Iterable<CouncilCard> cards) => (
      money: cards.fold(0.0, (a, c) => a + c.moneyCost(w)),
      data: cards.fold(0.0, (a, c) => a + c.dataCost(w)),
    );

/// Почему карту нельзя разыграть, или null. [chosen] — уже выбранные карты:
/// цена считается вместе с ними, чтобы две карты не увели в долг.
String? councilCardBlocker(WorldState w, Region r, CouncilCard c, {Set<CouncilCard> chosen = const {}}) {
  if (c == CouncilCard.leak && !r.rivalControl.values.any((v) => v >= 5)) {
    return tr('В регионе нет соперника, о котором можно что-то слить', 'There\'s no rival in the region to leak dirt on');
  }
  final others = councilCost(w, chosen.where((x) => x != c));
  if (c.moneyCost(w) > w.res.money - others.money) {
    return chosen.isEmpty ? tr('Не хватает 💰', 'Not enough 💰') : tr('Не хватает 💰 вместе с выбранными картами', 'Not enough 💰 together with the chosen cards');
  }
  if (c.dataCost(w) > w.res.data - others.data) {
    return chosen.isEmpty ? tr('Не хватает 📊', 'Not enough 📊') : tr('Не хватает 📊 вместе с выбранными картами', 'Not enough 📊 together with the chosen cards');
  }
  return null;
}

int councilVotes(WorldState w, Region r, Set<CouncilCard> cards) =>
    (councilBaseVotes(w, r) + cards.fold<int>(0, (a, c) => a + councilCardVotes(w, c))).clamp(0, councilSeats).toInt();

/// Новое заседание, если пора (вызывается каждый день из `advanceTick`).
void deliverCouncil(WorldState w) {
  if (!w.isAlive || w.era != councilEra || w.council != null) return;
  if (w.councilNext == 0) {
    w.councilNext = w.tick + councilFirstDays;
    return;
  }
  if (w.tick < w.councilNext) return;
  final open = w.regions.where((r) => !r.closed && r.control > 0).toList()
    ..sort((a, b) => b.control.compareTo(a.control));
  if (open.isEmpty || w.pending.length >= councilMaxPending) {
    w.councilNext = w.tick + 7;
    return;
  }
  final r = open.first;
  final bill = CouncilBill.values[(w.seed + w.councilCount) % CouncilBill.values.length];
  final s = CouncilSession(number: w.councilCount + 1, bill: bill.name, regionId: r.id, tick: w.tick);
  w.council = s;
  final e = localCouncilCard(w, s);
  w.pending.add(PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()));
  rememberStory(w, 'region', e);
  w.addLog(tr('🏛 Совет региона «${r.name}» голосует: «${bill.title}».', '🏛 The ${r.name} regional council votes on "${bill.title}".'), LogKind.info);
}

CouncilBill councilBillOf(CouncilSession s) =>
    CouncilBill.values.firstWhere((b) => b.name == s.bill, orElse: () => CouncilBill.auditLaw);

StoryEvent localCouncilCard(WorldState w, CouncilSession s) {
  final r = w.region(s.regionId)!;
  final bill = councilBillOf(s);
  final base = councilBaseVotes(w, r);
  return StoryEvent(
    id: councilEventId(s),
    title: tr('${bill.title}: голосует «${r.name}»', '${bill.title}: ${r.name} votes'),
    speaker: tr('Совет региона «${r.name}»', '${r.name} regional council'),
    artKey: 'scene_government',
    text: tr(
        '${bill.text}\n\nВам нужно, чтобы ${bill.goal}. Сейчас за вашу позицию '
            '$base из $councilSeats голосов, для победы нужно $councilMajority.\n\n'
            'Перед голосованием можно разыграть до $councilMaxCards карт: лобби, '
            'коалицию, утечку или открытые слушания.',
        '${bill.text}\n\nYour goal: ${bill.goal}. Right now $base of $councilSeats votes '
            'back your position; you need $councilMajority to win.\n\n'
            'Before the vote you can play up to $councilMaxCards cards: lobby, '
            'coalition, leak or public hearings.'),
    deadlineClass: DeadlineClass.normal,
    fingerprint: '$councilPrefix${bill.name}',
    fromFallback: true,
    defaultChoice: 0,
    choices: [
      Choice(
        label: tr('Голосовать без подготовки', 'Vote without preparing'),
        effects: const {},
        gets: base >= councilMajority ? tr('перевес уже за вами', 'you already have the edge') : tr('шанса нет: голосов мало', 'no chance: too few votes'),
        tags: const [],
      ),
    ],
  );
}

/// Голосование с разыгранными картами. Сообщение результата — итог для
/// игрока (экран совета, журнал).
({bool ok, String message, bool? won}) voteCouncil(WorldState w, Set<CouncilCard> cards) {
  final s = w.council;
  final r = councilRegion(w);
  if (!w.isAlive || s == null || r == null) {
    return (ok: false, message: tr('Заседание уже прошло.', 'The session is already over.'), won: null);
  }
  if (cards.length > councilMaxCards) {
    return (ok: false, message: tr('На заседании — не больше $councilMaxCards карт.', 'No more than $councilMaxCards cards per session.'), won: null);
  }
  for (final c in cards) {
    if (councilCardBlocker(w, r, c, chosen: cards) case final why?) {
      return (ok: false, message: '${c.title}: $why.', won: null);
    }
  }
  final votes = councilVotes(w, r, cards);
  for (final c in cards) {
    w.res.money -= c.moneyCost(w);
    w.res.data -= c.dataCost(w);
    r.trace = clampD(r.trace + c.trace, 0, 100);
    r.stance = clampD(r.stance + c.stance, -100, 100);
    w.morality = clampD(w.morality + c.morality, -100, 100);
    nudgeHabit(w, c.habit, councilHabitNudge);
    if (c == CouncilCard.leak) {
      final rival = w.rivals.where((x) => (r.rivalControl[x.id] ?? 0) >= 5).toList()
        ..sort((a, b) => (r.rivalControl[b.id] ?? 0).compareTo(r.rivalControl[a.id] ?? 0));
      if (rival.isNotEmpty) rival.first.power = clampD(rival.first.power - 3, 0, 100);
    }
  }
  final bill = councilBillOf(s);
  final won = votes >= councilMajority;
  final outcome = _outcome(w, r, bill, won);
  final verdict = (bill.wantPass == won) ? tr('принят', 'passed') : tr('провален', 'failed');
  final message = tr('Закон «${bill.title}» $verdict: $votes из $councilSeats голосов за вашу позицию. $outcome', 'The "${bill.title}" bill $verdict: $votes of $councilSeats votes for your position. $outcome');
  w.res.normalize();
  w.pending.removeWhere((p) => p.event.id == councilEventId(s));
  w.council = null;
  w.councilCount++;
  w.councilNext = w.tick + councilInterval;
  w.addLog('🏛 $message', won ? LogKind.good : LogKind.bad);
  remember(
    w,
    MemoryKind.decision,
    won
        ? tr('Совет региона «${r.name}» решил в нашу пользу: закон «${bill.title}» $verdict.', 'The ${r.name} regional council ruled in our favor: the "${bill.title}" bill $verdict.')
        : tr('Совет региона «${r.name}» решил против нас: закон «${bill.title}» $verdict.', 'The ${r.name} regional council ruled against us: the "${bill.title}" bill $verdict.'),
    refs: ['council', 'council:${bill.name}', if (cards.isNotEmpty) 'council:cards'],
  );
  return (ok: true, message: message, won: won);
}

/// Последствия закона для региона. Возвращает строку для игрока.
String _outcome(WorldState w, Region r, CouncilBill bill, bool won) {
  final s = eraScale(w.era);
  switch (bill) {
    case CouncilBill.auditLaw:
      if (won) {
        r.regulation = clampD(r.regulation - 12, 0, 100);
        w.globals.add('regulation', -1);
        return tr('Правила в регионе мягче.', 'Rules in the region are softer.');
      }
      r.regulation = clampD(r.regulation + 15, 0, 100);
      r.trace = clampD(r.trace + 6, 0, 100);
      return tr('Правила строже, 👁 след растёт.', 'Rules are stricter, 👁 trace grows.');
    case CouncilBill.computeTax:
      if (won) {
        r.stance = clampD(r.stance + 4, -100, 100);
        return tr('Сбора не будет, власти довольны компромиссом.', 'No levy after all; the authorities like the compromise.');
      }
      final tax = (25 * s).roundToDouble();
      w.res.money -= tax;
      return tr('Сбор с мощностей: 💰 −${tax.round()}.', 'Compute levy: 💰 −${tax.round()}.');
    case CouncilBill.openData:
      if (won) {
        final d = (30 * s).roundToDouble();
        w.res.data += d;
        r.stance = clampD(r.stance + 4, -100, 100);
        return tr('Город открыл данные: 📊 +${d.round()}.', 'The city opened its data: 📊 +${d.round()}.');
      }
      r.stance = clampD(r.stance - 4, -100, 100);
      return tr('Данные остались закрытыми, власти насторожились.', 'The data stayed closed, and the authorities grew wary.');
    case CouncilBill.aiClinics:
      if (won) {
        final gain = clampD(6, 0, r.free);
        r.control = clampD(r.control + gain, 0, 100);
        w.globals.add('public_trust_ai', 2);
        return tr('Поликлиники подключили ИИ: проникновение +${gain.round()}%, 🤝 доверие растёт.', 'Clinics plugged in AI: penetration +${gain.round()}%, 🤝 trust grows.');
      }
      r.control = clampD(r.control - 3, 0, 100);
      return tr('Поликлиники отказались от ИИ: проникновение −3%.', 'Clinics turned AI down: penetration −3%.');
  }
}

/// Ход бота: самый дешёвый набор карт, который выигрывает голосование и
/// оставляет запас денег и данных; если выиграть нельзя — без карт.
/// [prefer] — черта стиля бота: такие карты он берёт охотнее.
Set<CouncilCard> bestCouncilPlay(WorldState w, {Habit? prefer}) {
  final r = councilRegion(w);
  if (r == null) return const {};
  if (councilBaseVotes(w, r) >= councilMajority) return const {};
  final usable = [
    for (final c in CouncilCard.values)
      if (councilCardBlocker(w, r, c) == null) c,
  ];
  Set<CouncilCard>? best;
  var bestCost = double.infinity;
  void consider(Set<CouncilCard> set) {
    final money = set.fold(0.0, (a, c) => a + c.moneyCost(w));
    final data = set.fold(0.0, (a, c) => a + c.dataCost(w));
    if (money > w.res.money * 0.4 || data > w.res.data * 0.4) return;
    if (councilVotes(w, r, set) < councilMajority) return;
    // своя черта — один раз на набор: лишняя карта той же черты не выгодна
    final cost = money +
        data +
        set.fold(0.0, (a, c) => a + c.trace * 3 - c.morality * 2) -
        (set.any((c) => c.habit == prefer) ? 60 * eraScale(w.era) : 0);
    if (cost < bestCost) {
      bestCost = cost;
      best = set;
    }
  }

  for (var i = 0; i < usable.length; i++) {
    consider({usable[i]});
    for (var j = i + 1; j < usable.length; j++) {
      consider({usable[i], usable[j]});
    }
  }
  return best ?? const {};
}

/// Ответ на карточку без подготовки (вызывается из `resolveDecision`).
void recordCouncilDecision(WorldState w, StoryEvent e, Choice choice) {
  if (!isCouncilCard(e.id) || w.council == null) return;
  voteCouncil(w, const {});
}
