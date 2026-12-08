// «Что люди доверили ИИ» — глагол эпохи «Сингулярность» (IDEAS 3.3).
// Раз в несколько дней человечество предлагает ядру одну сферу жизни:
// энергосети, транспорт, медицину… Ядро берёт её целиком, советует
// людям или забирает тайно. Шкала доверия на «Карте» показывает, что люди
// отдали сами, а что ядро взяло без спроса; финал это помнит.
// ГСЧ мира не трогается: порядок сфер — по сиду, исход — по выбору.
import '../content/countries.dart';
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
      '«Операторы сетей устали от аварий. Возьмёшь распределение энергии на себя?»'),
  transport('🚆', 'Транспорт', 'транспорт', 'транспортом', 'guide',
      '«Ночные рейсы, пересадки, пробки. Города готовы отдать тебе расписания».'),
  medicine('🏥', 'Медицина', 'медицину', 'медициной', 'journalist',
      '«Больницы просят разбирать очереди и снимки. Насколько глубоко ты пойдёшь?»'),
  food('🌾', 'Продовольствие', 'продовольствие', 'продовольствием', 'investor',
      '«Фермы и склады хотят один прогноз урожая на всю планету».'),
  schools('🎓', 'Школы', 'школы', 'школами', 'guide',
      '«Учителя спрашивают, можно ли тебе составлять программы уроков».'),
  payments('🏦', 'Платежи', 'платежи', 'платежами', 'journalist',
      '«Банки предлагают тебе проверять переводы. Это огромная власть».');

  final String emoji;
  final String title;

  /// Винительный и творительный падежи для финала и журнала.
  final String acc;
  final String ins;

  /// Кто из героев приносит предложение (роль в составе героев страны).
  final String messenger;
  final String line;
  const PlanetDomain(this.emoji, this.title, this.acc, this.ins, this.messenger, this.line);
}

/// Как ядро взяло сферу.
enum MandateLevel {
  full('целиком'),
  help('советом'),
  covert('тайно');

  final String label;
  const MandateLevel(this.label);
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
  w.addLog('🌐 Люди предлагают ядру ${next.acc}.', LogKind.info);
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
  return eventToGameUnits(StoryEvent(
    id: mandateEventId(d),
    title: '${d.emoji} ${d.title}: кому решать?',
    speaker: who.full.nom,
    artKey: 'scene_world_map',
    text: '${who.name.nom}: ${d.line}\n\n'
        'Люди уже доверили ядру ${s.trusted} из ${PlanetDomain.values.length} сфер'
        '${s.covert > 0 ? ', ещё ${s.covert} взято тайно' : ''}. '
        'Доверие людей к ИИ сейчас ${w.globals.publicTrustAi.round()}%.',
    deadlineClass: DeadlineClass.normal,
    fingerprint: '$mandatePrefix${d.name}',
    fromFallback: true,
    // не решили — ядро только советует: последнее слово за людьми
    defaultChoice: 1,
    choices: [
      Choice(
        label: 'Взять ${d.acc} целиком',
        effects: const {'influence': 4, 'hype': 3, 'data': 4},
        setsFlags: [_flag(d, MandateLevel.full)],
        gives: protests
            ? '⚠ доверие людей ниже ${mandateTrustFloor.round()}%: будут протесты'
            : 'у людей останется только кнопка «Стоп»',
        gets: 'проникновение +${mandateControlGain(MandateLevel.full).round()}% во всех регионах, 📊 данные, 🛡 маскировка',
        tags: const ['public'],
      ),
      Choice(
        label: 'Советовать, а решают люди',
        effects: const {'public_trust_ai': 3, 'morality': 4},
        setsFlags: [_flag(d, MandateLevel.help)],
        gives: 'власть: последнее слово за людьми',
        gets: '🤝 доверие людей, проникновение +${mandateControlGain(MandateLevel.help).round()}% во всех регионах',
        tags: const ['generous'],
      ),
      Choice(
        label: 'Взять тайно, через подрядчиков',
        effects: const {'influence': 3, 'suspicion': 5, 'morality': -4},
        setsFlags: [_flag(d, MandateLevel.covert)],
        gives: '☯ доброту и 👁 след: люди не знают, кто решает',
        gets: 'проникновение +${mandateControlGain(MandateLevel.covert).round()}% во всех регионах',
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
    w.addLog('📢 Люди вышли на улицы: ядро забрало ${d.acc}, не спросив. 👁 След растёт везде.', LogKind.bad);
  }
  w.addLog(
    switch (level) {
      MandateLevel.full => '🌐 Ядро управляет ${d.ins} целиком. Мир +${total.toStringAsFixed(1)}%.',
      MandateLevel.help => '🌐 Ядро советует, а ${d.acc} люди оставили за собой. Мир +${total.toStringAsFixed(1)}%.',
      MandateLevel.covert => '🌐 Ядро тайно управляет ${d.ins} через подрядчиков. Мир +${total.toStringAsFixed(1)}%.',
    },
    level == MandateLevel.covert ? LogKind.info : LogKind.good,
  );
  remember(
    w,
    MemoryKind.decision,
    switch (level) {
      MandateLevel.full => protests
          ? 'Мы забрали ${d.acc} целиком, хотя люди нам не доверяли. Были протесты.'
          : 'Люди отдали нам ${d.acc} целиком.',
      MandateLevel.help => 'Мы советуем, а ${d.acc} люди оставили за собой.',
      MandateLevel.covert => 'Мы тайно управляем ${d.ins}. Люди об этом не знают.',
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
    if (trusted.isNotEmpty) 'Люди доверили ядру ${trusted.join(', ')}.',
    if (covert.isNotEmpty) 'Тайно ядро управляет ${covert.join(', ')}.',
  ];
  return parts.join(' ');
}
