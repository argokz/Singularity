// «Что люди доверили ИИ» — глагол эпохи «Сингулярность» (IDEAS 3.3).
// Раз в несколько дней человечество предлагает ядру одну сферу жизни:
// энергосети, транспорт, медицину… Ядро берёт её целиком, советует
// людям или забирает тайно. Шкала доверия на «Карте» показывает, что люди
// отдали сами, а что ядро взяло без спроса; финал это помнит.
// ГСЧ мира не трогается: порядок сфер — по сиду, исход — по выбору.
import '../content/countries.dart';
import '../l10n.dart';
import '../models.dart';
import 'balance.dart' show eventToGameUnits;
import 'core_memory.dart';
import 'missions.dart' show gainControl;
import 'story_plan.dart' show rememberStory;

const mandateEra = Era.singularity;
const mandatePrefix = 'mandate_';
const mandateFirstDays = 3;
const mandateInterval = 8;
const mandateMaxPending = 3;

/// Ниже этого доверия людей полный контроль вызывает протесты.
const mandateTrustFloor = 55.0;

bool isMandateCard(String id) => id.startsWith(mandatePrefix);

/// Сфера жизни, которую можно доверить ИИ.
enum PlanetDomain {
  energy('⚡', 'Энергосети', 'энергосети', 'энергосетями', 'investor',
      '«Операторы сетей устали от аварий. Возьмёшь распределение энергии на себя?»',
      'Power grids', 'the power grids',
      '"Grid operators are tired of blackouts. Will you take over power distribution?"'),
  transport('🚆', 'Транспорт', 'транспорт', 'транспортом', 'guide',
      '«Ночные рейсы, пересадки, пробки. Города готовы отдать тебе расписания».',
      'Transport', 'transport',
      '"Night buses, transfers, traffic jams. Cities are ready to hand you the timetables."'),
  medicine('🏥', 'Медицина', 'медицину', 'медициной', 'journalist',
      '«Больницы просят разбирать очереди и снимки. Насколько глубоко ты пойдёшь?»',
      'Medicine', 'medicine',
      '"Hospitals want you to sort their queues and scans. How deep will you go?"'),
  food('🌾', 'Продовольствие', 'продовольствие', 'продовольствием', 'investor',
      '«Фермы и склады хотят один прогноз урожая на всю планету».',
      'Food', 'the food supply',
      '"Farms and warehouses want one harvest forecast for the whole planet."'),
  schools('🎓', 'Школы', 'школы', 'школами', 'guide',
      '«Учителя спрашивают, можно ли тебе составлять программы уроков».',
      'Schools', 'schools',
      '"Teachers are asking whether you could draw up their lesson plans."'),
  payments('🏦', 'Платежи', 'платежи', 'платежами', 'journalist',
      '«Банки предлагают тебе проверять переводы. Это огромная власть».',
      'Payments', 'payments',
      '"Banks offer to let you check their transfers. That\'s enormous power."');

  final String emoji;
  final String _title;

  /// Винительный и творительный падежи для финала и журнала.
  final String _acc;
  final String _ins;

  /// Кто из героев приносит предложение (роль в составе героев страны).
  final String messenger;
  final String _line;

  /// Английские название, существительное (без падежей) и реплика.
  final String _titleEn;
  final String _nounEn;
  final String _lineEn;
  const PlanetDomain(this.emoji, this._title, this._acc, this._ins, this.messenger, this._line,
      this._titleEn, this._nounEn, this._lineEn);

  String get title => tr(_title, _titleEn);
  String get acc => tr(_acc, _nounEn);
  String get ins => tr(_ins, _nounEn);
  String get line => tr(_line, _lineEn);
}

/// Как ядро взяло сферу.
enum MandateLevel {
  full,
  help,
  covert;

  String get label => switch (this) {
        MandateLevel.full => tr('целиком', 'fully'),
        MandateLevel.help => tr('советом', 'as adviser'),
        MandateLevel.covert => tr('тайно', 'covertly'),
      };
}

/// Прибавка проникновения во всех открытых регионах.
double mandateControlGain(MandateLevel l) => switch (l) {
      MandateLevel.full => 3,
      MandateLevel.help => 1,
      MandateLevel.covert => 2,
    };

String mandateEventId(PlanetDomain d) => '$mandatePrefix${d.name}';

PlanetDomain? mandateDomainOf(String eventId) {
  if (!isMandateCard(eventId)) return null;
  final name = eventId.substring(mandatePrefix.length);
  return PlanetDomain.values.where((d) => d.name == name).firstOrNull;
}

MandateLevel? mandateOf(WorldState w, PlanetDomain d) =>
    MandateLevel.values.where((l) => l.name == w.mandates[d.name]).firstOrNull;

/// Порядок сфер в партии: сдвиг по сиду, чтобы партии начинались по-разному.
List<PlanetDomain> mandateOrder(WorldState w) {
  final all = PlanetDomain.values;
  final shift = w.seed.abs() % all.length;
  return [for (var i = 0; i < all.length; i++) all[(i + shift) % all.length]];
}

/// Сколько сфер люди доверили сами (целиком или советом) и сколько взято тайно.
({int trusted, int covert, int decided}) mandateScore(WorldState w) {
  var trusted = 0, covert = 0, decided = 0;
  for (final d in PlanetDomain.values) {
    final l = mandateOf(w, d);
    if (w.mandates.containsKey(d.name)) decided++;
    if (l == MandateLevel.full || l == MandateLevel.help) trusted++;
    if (l == MandateLevel.covert) covert++;
  }
  return (trusted: trusted, covert: covert, decided: decided);
}

/// Новое предложение, если пора (вызывается каждый день из `advanceTick`).
void deliverMandate(WorldState w) {
  if (!w.isAlive || w.era != mandateEra) return;
  if (w.mandateNext == 0) {
    w.mandateNext = w.tick + mandateFirstDays;
    return;
  }
  if (w.tick < w.mandateNext) return;
  if (w.pending.any((p) => isMandateCard(p.event.id))) return;
  final next = mandateOrder(w).where((d) => !w.mandates.containsKey(d.name)).firstOrNull;
  if (next == null) return;
  if (w.pending.length >= mandateMaxPending) {
    w.mandateNext = w.tick + 2;
    return;
  }
  w.mandateNext = w.tick + mandateInterval;
  final e = localMandateCard(w, next);
  w.pending.add(PendingDecision(event: e, minutesLeft: w.params.deadlineMinutes.toDouble()));
  rememberStory(w, 'campaign', e);
  w.addLog(tr('🌐 Люди предлагают ядру ${next.acc}.', '🌐 People offer the core ${next.acc}.'), LogKind.info);
}

String _flag(PlanetDomain d, MandateLevel l) => 'mandate_${d.name}_${l.name}';

StoryEvent localMandateCard(WorldState w, PlanetDomain d) {
  final who = switch (d.messenger) {
    'guide' => w.cast.guide,
    'investor' => w.cast.investor,
    _ => w.cast.journalist,
  };
  final s = mandateScore(w);
  final protests = w.globals.publicTrustAi < mandateTrustFloor;
  final summary = tr(
      'Люди уже доверили ядру ${s.trusted} из ${PlanetDomain.values.length} сфер'
          '${s.covert > 0 ? ', ещё ${s.covert} взято тайно' : ''}. '
          'Доверие людей к ИИ сейчас ${w.globals.publicTrustAi.round()}%.',
      'People have already trusted the core with ${s.trusted} of ${PlanetDomain.values.length} areas'
          '${s.covert > 0 ? ', ${s.covert} more taken in secret' : ''}. '
          'Public trust in AI is now ${w.globals.publicTrustAi.round()}%.');
  // проникновение растёт только там, где нет цензуры: так и пишем
  final closed = [for (final r in w.regions) if (r.closed) r.name];
  final where = closed.isEmpty
      ? tr('во всех регионах', 'in every region')
      : tr('во всех регионах, кроме закрытых цензурой (${closed.join(', ')})', 'in every region except those closed by censorship (${closed.join(', ')})');
  return eventToGameUnits(StoryEvent(
    id: mandateEventId(d),
    title: tr('${d.emoji} ${d.title}: кому решать?', '${d.emoji} ${d.title}: who decides?'),
    speaker: who.full.nom,
    artKey: 'scene_world_map',
    text: '${who.name.nom}: ${d.line}\n\n$summary',
    deadlineClass: DeadlineClass.normal,
    fingerprint: '$mandatePrefix${d.name}',
    fromFallback: true,
    // не решили — ядро только советует: последнее слово за людьми
    defaultChoice: 1,
    choices: [
      Choice(
        label: tr('Взять ${d.acc} целиком', 'Take ${d.acc} fully'),
        effects: const {'influence': 4, 'hype': 3, 'data': 4},
        setsFlags: [_flag(d, MandateLevel.full)],
        gives: protests
            ? tr('⚠ доверие людей ниже ${mandateTrustFloor.round()}%: будут протесты', '⚠ public trust is below ${mandateTrustFloor.round()}%: there will be protests')
            : tr('у людей останется только кнопка «Стоп»', 'people keep only the "Stop" button'),
        gets: tr('проникновение +${mandateControlGain(MandateLevel.full).round()}% $where, 📊 данные, 🛡 маскировка', 'penetration +${mandateControlGain(MandateLevel.full).round()}% $where, 📊 data, 🛡 mask'),
        tags: const ['public'],
      ),
      Choice(
        label: tr('Советовать, а решают люди', 'Advise, and let people decide'),
        effects: const {'public_trust_ai': 3, 'morality': 4},
        setsFlags: [_flag(d, MandateLevel.help)],
        gives: tr('власть — последнее слово за людьми', 'power — people have the final say'),
        gets: tr('🤝 доверие людей, проникновение +${mandateControlGain(MandateLevel.help).round()}% $where', '🤝 public trust, penetration +${mandateControlGain(MandateLevel.help).round()}% $where'),
        tags: const ['generous'],
      ),
      Choice(
        label: tr('Взять тайно, через подрядчиков', 'Take it in secret, via contractors'),
        effects: const {'influence': 3, 'suspicion': 5, 'morality': -4},
        setsFlags: [_flag(d, MandateLevel.covert)],
        gives: tr('☯ доброту и 👁 след — люди не знают, кто решает', '☯ kindness and 👁 trace — people don\'t know who decides'),
        gets: tr('проникновение +${mandateControlGain(MandateLevel.covert).round()}% $where', 'penetration +${mandateControlGain(MandateLevel.covert).round()}% $where'),
        tags: const ['secret', 'deceptive'],
      ),
    ],
  ), w.era);
}

/// Решение по сфере (вызывается из `resolveDecision`).
void recordMandateDecision(WorldState w, StoryEvent e, Choice choice) {
  final d = mandateDomainOf(e.id);
  if (d == null || w.mandates.containsKey(d.name)) return;
  final level = MandateLevel.values.where((l) => choice.setsFlags.contains(_flag(d, l))).firstOrNull;
  if (level == null) return;
  w.mandates[d.name] = level.name;
  final gain = mandateControlGain(level);
  var total = 0.0;
  for (final r in w.regions) {
    if (r.closed) continue;
    total += gainControl(r, gain, world: w) * r.weight;
  }
  final protests = level == MandateLevel.full && w.globals.publicTrustAi < mandateTrustFloor;
  if (protests) {
    for (final r in w.regions) {
      r.trace = (r.trace + 5).clamp(0, 100).toDouble();
    }
    w.morality = (w.morality - 5).clamp(-100, 100).toDouble();
    w.addLog(tr('📢 Люди вышли на улицы: ядро забрало ${d.acc}, не спросив. 👁 След растёт везде.', '📢 People took to the streets: the core took ${d.acc} without asking. 👁 Trace grows everywhere.'), LogKind.bad);
  }
  w.addLog(
    switch (level) {
      MandateLevel.full => tr('🌐 Ядро управляет ${d.ins} целиком. Мир +${total.toStringAsFixed(1)}%.', '🌐 The core runs ${d.ins} fully. World +${total.toStringAsFixed(1)}%.'),
      MandateLevel.help => tr('🌐 Ядро советует, а ${d.acc} люди оставили за собой. Мир +${total.toStringAsFixed(1)}%.', '🌐 The core advises, and people kept ${d.acc} for themselves. World +${total.toStringAsFixed(1)}%.'),
      MandateLevel.covert => tr('🌐 Ядро тайно управляет ${d.ins} через подрядчиков. Мир +${total.toStringAsFixed(1)}%.', '🌐 The core secretly runs ${d.ins} through contractors. World +${total.toStringAsFixed(1)}%.'),
    },
    level == MandateLevel.covert ? LogKind.info : LogKind.good,
  );
  remember(
    w,
    MemoryKind.decision,
    switch (level) {
      MandateLevel.full => protests
          ? tr('Мы забрали ${d.acc} целиком, хотя люди нам не доверяли. Были протесты.', 'We took ${d.acc} fully, even though people didn\'t trust us. There were protests.')
          : tr('Люди отдали нам ${d.acc} целиком.', 'People gave us ${d.acc} fully.'),
      MandateLevel.help => tr('Мы советуем, а ${d.acc} люди оставили за собой.', 'We advise, and people kept ${d.acc} for themselves.'),
      MandateLevel.covert => tr('Мы тайно управляем ${d.ins}. Люди об этом не знают.', 'We secretly run ${d.ins}. People don\'t know about it.'),
    },
    refs: ['mandate', 'mandate:${d.name}', level.name],
    pinned: level != MandateLevel.help,
  );
}

/// Строка финала: что люди доверили ядру и что оно взяло тайно.
String? mandateEpilogue(WorldState w) {
  final trusted = [
    for (final d in PlanetDomain.values)
      if (mandateOf(w, d) case MandateLevel.full || MandateLevel.help) '${d.emoji} ${d.acc}',
  ];
  final covert = [
    for (final d in PlanetDomain.values)
      if (mandateOf(w, d) == MandateLevel.covert) '${d.emoji} ${d.ins}',
  ];
  if (trusted.isEmpty && covert.isEmpty) return null;
  final parts = [
    if (trusted.isNotEmpty)
      tr('Люди доверили ядру ${trusted.join(', ')}.',
          'People trusted the core with ${trusted.join(', ')}.'),
    if (covert.isNotEmpty)
      tr('Тайно ядро управляет ${covert.join(', ')}.',
          'In secret, the core runs ${covert.join(', ')}.'),
  ];
  return parts.join(' ');
}
