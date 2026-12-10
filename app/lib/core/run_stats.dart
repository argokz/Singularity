import 'content/campaign.dart' show campaignFlag;
import 'l10n.dart';
import 'models.dart';
import 'sim/ai_mind.dart' show dominantHabit;
import 'sim/council.dart' show isCouncilCard;
import 'sim/deadline_cards.dart' show isDeadlineCard;
import 'sim/mandate.dart' show isMandateCard;
import 'sim/news_scenes.dart' show isNewsScene;
import 'sim/run_generator.dart' show goalProgress;

// ---------------------------------------------------------------------------
// Аналитика без личных данных: короткая сводка партии для сервера
// (`server/src/stats.ts`). В ней нет ни устройства, ни имени ИИ, ни зерна,
// ни времени — только закрытые списки и числа: сложность, где кончилась
// партия, сколько дней, характер, концовка и сколько карточек каждого вида
// решено или пропущено по таймауту. Отправку можно выключить в настройках.
// ---------------------------------------------------------------------------

/// Версия приложения в сводке; тест сверяет её с `pubspec.yaml`.
const appVersion = '1.0.0+1';

/// Виды карточек — тот же закрытый список, что принимает сервер.
const cardKinds = ['story', 'campaign', 'deadline', 'council', 'mandate', 'core', 'news', 'contact', 'project'];

/// Вид карточки по её id. Всё, что не узнали, — обычная сюжетная карточка.
String cardKind(String eventId) {
  if (eventId.startsWith('campaign_')) return 'campaign';
  if (isDeadlineCard(eventId)) return 'deadline';
  if (isCouncilCard(eventId)) return 'council';
  if (isMandateCard(eventId)) return 'mandate';
  if (eventId.startsWith('core_') || eventId.startsWith('last_bus')) return 'core';
  if (isNewsScene(eventId)) return 'news';
  if (eventId.startsWith('arc_') || eventId.startsWith('defector_')) return 'contact';
  if (eventId.startsWith('megaproject_')) return 'project';
  return 'story';
}

/// Учитывает решение по карточке: вовремя или по таймауту.
void countDecision(WorldState w, String eventId, {required bool timedOut}) {
  final m = timedOut ? w.cardsMissed : w.cardsDecided;
  final k = cardKind(eventId);
  m[k] = (m[k] ?? 0) + 1;
}

/// Сводка законченной партии для `POST /v1/stats/run`.
Map<String, Object> runStatsPayload(WorldState w, {String ending = ''}) {
  final habit = dominantHabit(w);
  String id(String s) => RegExp(r'^[a-z_]{0,32}$').hasMatch(s) ? s : '';
  return {
    'v': 1,
    'app': appVersion,
    'lang': L.en ? 'en' : 'ru',
    'difficulty': w.difficulty.name,
    'protocol': w.protocol.clamp(0, 10),
    'campaign': w.flags.containsKey(campaignFlag),
    'daily': w.daily.isNotEmpty,
    'status': w.status == RunStatus.won ? 'won' : 'lost',
    'reason': w.lossReason.name,
    'era': w.era.name,
    'chapter': w.chapter.clamp(0, 20),
    'goal': id(w.goal.templateId),
    'goal_progress': (goalProgress(w).clamp(0.0, 1.0) * 100).round() / 100,
    'days': w.tick.clamp(0, 100000),
    'habit': habit?.name ?? '',
    'ending': id(ending),
    'decided': {for (final e in w.cardsDecided.entries) if (cardKinds.contains(e.key)) e.key: e.value},
    'missed': {for (final e in w.cardsMissed.entries) if (cardKinds.contains(e.key)) e.key: e.value},
  };
}
