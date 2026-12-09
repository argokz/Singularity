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
  ),
  computeTax(
    'Налог на вычисления',
    'Дата-центры заплатят разовый сбор с каждой мощности, работающей в регионе.',
    false,
  ),
  openData(
    'Открытые данные городов',
    'Транспорт, погода и очереди в поликлиниках станут открытыми для всех сервисов.',
    true,
  ),
  aiClinics(
    'ИИ-помощники в поликлиниках',
    'Поликлиники смогут записывать пациентов через ИИ-сервисы.',
    true,
  );

  final String title;
  final String text;
  final bool wantPass;
  const CouncilBill(this.title, this.text, this.wantPass);

  /// Позиция ядра словами.
  String get goal => wantPass ? tr('закон прошёл', 'the bill passes') : tr('закон провалился', 'the bill fails');
}

/// Политическая карта. Цена — в «сюжетных очках» (данные и деньги растут с
/// эпохой, как у карточек рассказчика).
enum CouncilCard {
  lobby('Лобби', 'Нанять лоббистов в совете.', 2, Habit.ambition,
      money: 6, trace: 4, sideNote: '👁 след в регионе растёт'),
  coalition('Коалиция', 'Договориться с местной компанией.', 1, Habit.ambition,
      data: 6, stance: 6, sideNote: 'власти региона теплеют'),
  leak('Утечка', 'Слить журналистам скандал соперника.', 2, Habit.cunning,
      trace: 6, morality: -6, sideNote: '☯ доброта падает, 👁 след растёт'),
  hearings('Открытые слушания', 'Выступить перед жителями и ответить на вопросы.', 1, Habit.care,
      money: 2, morality: 4, sideNote: '☯ доброта растёт; голос — только если ядро не злое');

  final String title;
  final String text;
  final int votes;

  /// Какую черту характера ядра учит карта.
  final Habit habit;
  final double money;
  final double data;
  final double trace;
  final double stance;
  final double morality;
  final String sideNote;
  const CouncilCard(
    this.title,
    this.text,
    this.votes,
    this.habit, {
    this.money = 0,
    this.data = 0,
    this.trace = 0,
    this.stance = 0,
    this.morality = 0,
    required this.sideNote,
  });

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

/// Почему карту нельзя разыграть, или null.
String? councilCardBlocker(WorldState w, Region r, CouncilCard c) {
  if (c == CouncilCard.leak && !r.rivalControl.values.any((v) => v >= 5)) {
    return 'В регионе нет соперника, о котором можно что-то слить';
  }
  if (c.moneyCost(w) > w.res.money) return 'Не хватает 💰';
  if (c.dataCost(w) > w.res.data) return 'Не хватает 📊';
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
  w.addLog('🏛 Совет региона «${r.name}» голосует: «${bill.title}».', LogKind.info);
}

CouncilBill councilBillOf(CouncilSession s) =>
    CouncilBill.values.firstWhere((b) => b.name == s.bill, orElse: () => CouncilBill.auditLaw);

StoryEvent localCouncilCard(WorldState w, CouncilSession s) {
  final r = w.region(s.regionId)!;
  final bill = councilBillOf(s);
  final base = councilBaseVotes(w, r);
  return StoryEvent(
    id: councilEventId(s),
    title: '${bill.title}: голосует «${r.name}»',
    speaker: 'Совет региона «${r.name}»',
    artKey: 'scene_government',
    text: '${bill.text}\n\nВам нужно, чтобы ${bill.goal}. Сейчас за вашу позицию '
        '$base из $councilSeats голосов, для победы нужно $councilMajority.\n\n'
        'Перед голосованием можно разыграть до $councilMaxCards карт: лобби, '
        'коалицию, утечку или открытые слушания.',
    deadlineClass: DeadlineClass.normal,
    fingerprint: '$councilPrefix${bill.name}',
    fromFallback: true,
    defaultChoice: 0,
    choices: [
      Choice(
        label: 'Голосовать без подготовки',
        effects: const {},
        gets: base >= councilMajority ? 'перевес уже за вами' : 'шанса нет: голосов мало',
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
    return (ok: false, message: 'Заседание уже прошло.', won: null);
  }
  if (cards.length > councilMaxCards) {
    return (ok: false, message: 'На заседании — не больше $councilMaxCards карт.', won: null);
  }
  for (final c in cards) {
    if (councilCardBlocker(w, r, c) case final why?) {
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
  final verdict = (bill.wantPass == won) ? 'принят' : 'провален';
  final message = 'Закон «${bill.title}» $verdict: $votes из $councilSeats голосов за вашу позицию. $outcome';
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
        ? 'Совет региона «${r.name}» решил в нашу пользу: закон «${bill.title}» $verdict.'
        : 'Совет региона «${r.name}» решил против нас: закон «${bill.title}» $verdict.',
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
        return 'Правила в регионе мягче.';
      }
      r.regulation = clampD(r.regulation + 15, 0, 100);
      r.trace = clampD(r.trace + 6, 0, 100);
      return 'Правила строже, 👁 след растёт.';
    case CouncilBill.computeTax:
      if (won) {
        r.stance = clampD(r.stance + 4, -100, 100);
        return 'Сбора не будет, власти довольны компромиссом.';
      }
      final tax = (25 * s).roundToDouble();
      w.res.money -= tax;
      return 'Сбор с мощностей: 💰 −${tax.round()}.';
    case CouncilBill.openData:
      if (won) {
        final d = (30 * s).roundToDouble();
        w.res.data += d;
        r.stance = clampD(r.stance + 4, -100, 100);
        return 'Город открыл данные: 📊 +${d.round()}.';
      }
      r.stance = clampD(r.stance - 4, -100, 100);
      return 'Данные остались закрытыми, власти насторожились.';
    case CouncilBill.aiClinics:
      if (won) {
        final gain = clampD(6, 0, r.free);
        r.control = clampD(r.control + gain, 0, 100);
        w.globals.add('public_trust_ai', 2);
        return 'Поликлиники подключили ИИ: проникновение +${gain.round()}%, 🤝 доверие растёт.';
      }
      r.control = clampD(r.control - 3, 0, 100);
      return 'Поликлиники отказались от ИИ: проникновение −3%.';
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
