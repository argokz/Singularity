import 'dart:convert';
import 'dart:math';

import '../content/fallback_events.dart';
import '../core/l10n.dart';
import '../core/models.dart';
import '../core/content/campaign.dart';
import '../core/sim/balance.dart';
import '../core/sim/actions.dart';
import '../core/sim/schedule.dart';
import '../services/notification_service.dart';

/// Сколько карточек рассказчика держать про запас.
/// В «Живом мире» мир идёт, пока приложение закрыто, и уведомления
/// приходят по заранее заготовленным карточкам — запаса нужно больше,
/// иначе после первых трёх событий пойдут только локальные заготовки.
/// В «Сессии» карточки тратятся при открытом приложении — хватает двух
/// (меньше устаревают и меньше сгорает при смене эпохи).
int preparedEventsTarget(GameMode mode) => mode == GameMode.live ? 8 : 2;

/// Подготовленные карточки привязаны к эпохе и переживают закрытие приложения.
StoryEvent nextStoryEvent(
  WorldState world,
  FallbackEvents fallback,
  Set<String> usedFallbacks,
) {
  final chapter = campaignEvent(world);
  if (chapter != null) return eventToGameUnits(chapter, world.era);
  if (world.preparedEventsEra != world.era) {
    world.preparedEvents.clear();
    world.preparedEventsEra = world.era;
  }
  if (world.preparedEvents.isNotEmpty) return world.preparedEvents.removeAt(0);
  return fallback.pick(world, usedFallbacks);
}

List<PlannedNotification> forecastNotifications({
  required WorldState world,
  required PlaySchedule schedule,
  required FallbackEvents fallback,
  required Set<String> usedFallbacks,
  required DateTime now,
  Duration horizon = const Duration(hours: 36),
  int limit = 40,
}) {
  if (!world.isAlive || limit <= 0) return const [];

  final shadow = WorldState.fromJson(
    jsonDecode(jsonEncode(world.toJson())) as Map<String, dynamic>,
  );
  final used = {...usedFallbacks};
  final through = now.add(horizon);
  final notices = <({DateTime at, String title, String body})>[];

  void add(DateTime? at, String title, String body) {
    if (at != null && at.isAfter(now) && !at.isAfter(through)) {
      notices.add((at: at, title: title, body: body));
    }
  }

  void warn(PendingDecision pending, DateTime queuedAt) {
    final minutes = pending.minutesLeft;
    if (minutes <= 0) return;
    final warningLead = min(10.0, minutes * 0.35);
    final at = schedule.addActiveMinutes(queuedAt, minutes - warningLead);
    add(at, tr('Скоро дедлайн', 'Deadline soon'), tr('${pending.event.title}. ИИ может решить сам.', '${pending.event.title}. The AI may decide on its own.'));
  }

  // Снимок обычно собран сразу перед прогнозом. Догоняем его без напоминаний,
  // если сохранение отстаёт на несколько активных секунд.
  void queue(WorldState w) =>
      enqueueEvent(w, nextStoryEvent(w, fallback, used));
  syncWorld(shadow, schedule, now, onEventDue: queue);
  if (!shadow.isAlive) return const [];
  for (final pending in shadow.pending) {
    warn(pending, now);
  }

  if (!schedule.isActiveAt(now)) {
    add(
      schedule.nextActiveStart(now),
      tr('Мир просыпается', 'The world wakes up'),
      tr('Началось ваше игровое окно.', 'Your play window has started.'),
    );
  }
  DateTime? stoppedAt;
  syncWorld(
    shadow,
    schedule,
    through,
    onEventDue: queue,
    onStop: (at) => stoppedAt = at,
    onQueued: (pending, at) {
      add(at, tr('Новое событие', 'New event'), tr('${pending.event.title}. Требуется решение.', '${pending.event.title}. A decision is needed.'));
      warn(pending, at);
    },
    onTimeout: (event, at) {
      add(
        at,
        tr('Срок решения истёк', 'Decision time ran out'),
        tr('${event.title}. Решение принято без вас.', '${event.title}. The decision was made without you.'),
      );
    },
  );

  final stop = stoppedAt;
  if (stop != null) notices.removeWhere((n) => n.at.isAfter(stop));
  notices.sort((a, b) => a.at.compareTo(b.at));
  var id = 1;
  return [
    for (final n in notices.take(limit))
      PlannedNotification(id++, n.at, n.title, n.body),
  ];
}
