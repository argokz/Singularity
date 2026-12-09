import '../content/world_content.dart';
import '../l10n.dart';
import '../models.dart';
import 'missions.dart';

/// Напарники на задании: с эпохи «Корпорация» на трудное задание в закрытом
/// цензурой регионе (👁 ≥ 50) можно отправить пару агентов. Связка классов
/// даёт свой бонус; любая другая пара — немного шанса.
///
/// Итог пары разрешает ведущий агент (его класс задаёт тип задания), напарник
/// занят на тот же срок и получает тот же опыт и лояльность.

/// С какой эпохи можно брать напарника.
const pairMinEra = Era.corporation;

enum PairCombo { quietEntry, sciPop, viralWave, softPower, deepScan, teamwork }

class PairComboInfo {
  final PairCombo id;
  final String title;
  final String description;

  /// Пара классов связки (пусто — «любая другая пара»).
  final Set<AgentClass> classes;

  /// Прибавка к шансу успеха сверх общей для всех пар.
  final double chanceBonus;

  /// Множитель роста 👁 следа от этого задания.
  final double traceMult;

  /// Множители 📊 и 💰, добытых заданием (на успехе).
  final double dataMult;
  final double moneyMult;

  /// 🛡 на успехе.
  final double mask;

  /// Отношение властей региона на успехе.
  final double stance;

  /// Цензура не мешает: штраф закрытого региона к шансу снимается.
  final bool bypassCensorship;

  const PairComboInfo({
    required this.id,
    required this.title,
    required this.description,
    this.classes = const {},
    this.chanceBonus = 0,
    this.traceMult = 1,
    this.dataMult = 1,
    this.moneyMult = 1,
    this.mask = 0,
    this.stance = 0,
    this.bypassCensorship = false,
  });
}

/// Общая прибавка к шансу для любой пары: вдвоём надёжнее.
const pairBaseBonus = 0.04;

/// Штраф закрытого региона в [missionChance], который снимает «Тихий вход».
const censorshipPenalty = 0.12;

Map<PairCombo, PairComboInfo> get pairCombos => {
  PairCombo.quietEntry: PairComboInfo(
    id: PairCombo.quietEntry,
    title: tr('Тихий вход', 'Quiet Entry'),
    description: tr('Хакер открывает дверь, дипломат держит её открытой: цензура не мешает, след от задания не растёт.', 'The hacker opens the door, the diplomat holds it open: censorship doesn\'t interfere, and the mission leaves no trace.'),
    classes: {AgentClass.hacker, AgentClass.diplomat},
    traceMult: 0,
    bypassCensorship: true,
  ),
  PairCombo.sciPop: PairComboInfo(
    id: PairCombo.sciPop,
    title: tr('Научпоп-бум', 'Pop-Science Boom'),
    description: tr('Наука простыми словами: 📊 с задания ×1.5 (ролик тоже приносит данные), 🛡 +3.', 'Science in plain words: 📊 from the mission ×1.5 (the video brings data too), 🛡 +3.'),
    classes: {AgentClass.scientist, AgentClass.blogger},
    dataMult: 1.5,
    mask: 3,
  ),
  PairCombo.viralWave: PairComboInfo(
    id: PairCombo.viralWave,
    title: tr('Вирусная волна', 'Viral Wave'),
    description: tr('Кампания и ролик в один день: 💰 с задания ×1.5 (кампания тоже приносит деньги), 🛡 +2.', 'Campaign and video on the same day: 💰 from the mission ×1.5 (the campaign brings money too), 🛡 +2.'),
    classes: {AgentClass.marketer, AgentClass.blogger},
    moneyMult: 1.5,
    mask: 2,
  ),
  PairCombo.softPower: PairComboInfo(
    id: PairCombo.softPower,
    title: tr('Мягкая сила', 'Soft Power'),
    description: tr('Переговоры под добрые новости: власти региона теплеют, след от задания вдвое меньше.', 'Talks backed by good news: the regional authorities warm up, and the mission leaves half the trace.'),
    classes: {AgentClass.diplomat, AgentClass.marketer},
    traceMult: 0.5,
    stance: 10,
  ),
  PairCombo.deepScan: PairComboInfo(
    id: PairCombo.deepScan,
    title: tr('Цифровая разведка', 'Digital Recon'),
    description: tr('Хакер находит архивы, учёная понимает, что в них: шанс +8%, на успехе ещё и 📊.', 'The hacker finds the archives, the scientist understands what\'s in them: chance +8%, plus 📊 on success.'),
    classes: {AgentClass.hacker, AgentClass.scientist},
    chanceBonus: 0.08,
    dataMult: 1.5,
  ),
  PairCombo.teamwork: PairComboInfo(
    id: PairCombo.teamwork,
    title: tr('Слаженная пара', 'Well-Matched Pair'),
    description: tr('Особой связки нет, но вдвоём спокойнее: шанс чуть выше.', 'No special combo, but two is calmer than one: slightly higher chance.'),
    chanceBonus: 0.04,
  ),
};

/// Связка по паре классов (порядок не важен).
PairCombo pairComboOf(AgentClass a, AgentClass b) {
  for (final info in pairCombos.values) {
    if (info.classes.length == 2 && info.classes.containsAll({a, b}) && a != b) {
      return info.id;
    }
  }
  return PairCombo.teamwork;
}

PairComboInfo pairComboInfo(AgentClass a, AgentClass b) => pairCombos[pairComboOf(a, b)]!;

/// Открыты ли напарники в этой эпохе.
bool pairsUnlocked(WorldState w) => w.era.index >= pairMinEra.index;

/// Почему этого напарника нельзя взять (null — можно).
String? partnerBlocker(
    WorldState w, Agent lead, Agent partner, MissionType type, Region region) {
  if (type == MissionType.rescue) return tr('Вызволение — дело одного агента', 'A rescue is a one-agent job');
  if (!pairsUnlocked(w)) return tr('Напарники — с эпохи «${eraTitles[pairMinEra]}»', 'Partners open in the "${eraTitles[pairMinEra]}" era');
  if (!region.closed) return tr('Напарник нужен только в закрытом регионе (👁 50%+)', 'A partner is only needed in a closed region (👁 50%+)');
  if (partner.id == lead.id) return tr('Нужен другой агент', 'Needs a different agent');
  if (!partner.isIdle) return tr('Напарник занят', 'Partner is busy');
  return null;
}

/// Шанс пары: шанс ведущего плюс бонус связки.
double pairMissionChance(
    WorldState w, Agent lead, Agent partner, MissionType type, Region region) {
  final info = pairComboInfo(lead.cls, partner.cls);
  final c = missionChance(w, lead, type, region, ignoreCensorship: info.bypassCensorship) +
      pairBaseBonus +
      info.chanceBonus;
  return clampD(c, 0.08, 0.92);
}

/// Напарник ведущего, который всё ещё на этом задании (null — в одиночку
/// или напарник выбыл: перешёл к сопернику и т.п.).
Agent? missionPartner(WorldState w, Agent lead) {
  final m = lead.mission;
  if (m == null || m.partnerId.isEmpty) return null;
  final p = w.agent(m.partnerId);
  if (p == null || p.status != AgentStatus.mission || p.mission?.leadId != lead.id) return null;
  return p;
}

/// Напарник дождался конца срока, а ведущего на задании уже нет:
/// возвращается домой ни с чем. Если ведущий ещё в деле — итог разрешит он.
void releaseOrphanPartner(WorldState w, Agent partner) {
  final m = partner.mission;
  if (m == null || m.leadId.isEmpty) return;
  final lead = w.agent(m.leadId);
  if (lead != null &&
      lead.status == AgentStatus.mission &&
      lead.mission?.partnerId == partner.id) {
    return;
  }
  partner.mission = null;
  partner.status = AgentStatus.idle;
  w.addLog(
      tr(
          '${partner.name} ${g(partner.gender, 'вернулся', 'вернулась')}: '
              'напарник выбыл, задание «${missionInfos[m.type]!.title}» сорвалось.',
          '${partner.name} is back: the partner dropped out, '
              'the mission "${missionInfos[m.type]!.title}" fell through.'),
      LogKind.bad);
}

/// Эффекты связки на успехе. [dataGained] и [moneyGained] — что задание
/// уже принесло; [base] — масштаб эпохи и уровня для заданий, которые
/// сами такой ресурс не дают.
String applyPairSuccess(WorldState w, PairComboInfo info, Region region,
    {required double dataGained, required double moneyGained, required double base}) {
  final parts = <String>[];
  if (info.dataMult > 1) {
    final extra = dataGained > 0 ? dataGained * (info.dataMult - 1) : 20 * base;
    w.res.data += extra;
    parts.add('📊 +${extra.toStringAsFixed(0)}');
  }
  if (info.moneyMult > 1) {
    final extra = moneyGained > 0 ? moneyGained * (info.moneyMult - 1) : 25 * base;
    w.res.money += extra;
    parts.add('💰 +${extra.toStringAsFixed(0)}');
  }
  if (info.mask > 0) {
    w.res.mask += info.mask;
    parts.add('🛡 +${info.mask.toStringAsFixed(0)}');
  }
  if (info.stance > 0) {
    region.stance = clampD(region.stance + info.stance, -100, 100);
    parts.add(tr('власти теплеют', 'authorities warm up'));
  }
  if (info.traceMult == 0) parts.add(tr('👁 след не вырос', '👁 trace didn\'t grow'));
  return parts.join(', ');
}
