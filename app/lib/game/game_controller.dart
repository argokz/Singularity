import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../content/fallback_events.dart';
import '../core/activities/activities.dart';
import '../core/difficulty.dart';
import '../core/models.dart';
import '../core/sim/actions.dart';
import '../core/sim/run_generator.dart';
import '../core/sim/schedule.dart';
import '../core/sim/world_tick.dart';
import '../services/notification_service.dart';
import '../services/save_service.dart';
import '../services/story_api.dart';

/// Связывает симуляцию, рассказчика, сохранения, расписание и уведомления.
/// Интерфейс только читает состояние и вызывает методы.
class GameController extends ChangeNotifier {
  final SaveService saves;
  final Profile profile;
  final FallbackEvents fallback;
  final NotificationService notifications;
  StoryApi api;

  WorldState? world;
  List<NewsItem> news = const [];
  StoryEvent? _prefetched;
  bool _prefetching = false;
  DateTime _lastNewsFetch = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _timer;
  int _secondCounter = 0;

  /// Итоги забега (заполняются асинхронно от рассказчика).
  Chronicle? chronicle;
  EndingText? ending;
  bool loadingFinale = false;

  /// Последний применённый эффект — для всплывающей «плашки» в интерфейсе.
  Effects? lastEffects;
  String? toast;

  GameController._(this.saves, this.profile, this.fallback, this.notifications, this.api);

  static Future<GameController> create() async {
    final saves = await SaveService.open();
    final profile = saves.loadProfile();
    await saves.saveProfile(profile);
    final fb = FallbackEvents.parse(
        await rootBundle.loadString('assets/content/fallback_events.json'));
    final notifications = NotificationService();
    await notifications.init();
    final api = StoryApi(baseUrl: profile.serverUrl, deviceId: profile.deviceId);
    final c = GameController._(saves, profile, fb, notifications, api);
    c.world = saves.loadRun();
    final w = c.world;
    if (w != null) {
      // Приложение могли убить между «зафиксировать» и «применить».
      applyLockedDecisions(w);
      await saves.saveRun(w);
    }
    c._startLoop();
    unawaited(c.sync());
    return c;
  }

  // ---------------------------------------------------------------------------
  // Время
  // ---------------------------------------------------------------------------

  bool get worldActiveNow => profile.schedule.isActiveAt(DateTime.now());

  DateTime? get nextWindow => profile.schedule.nextActiveStart(DateTime.now());

  void _startLoop() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      _secondCounter++;
      if (_secondCounter % 5 == 0) {
        unawaited(sync());
      } else if (world?.pending.isNotEmpty ?? false) {
        notifyListeners(); // живой обратный отсчёт
      }
    });
  }

  /// Минуты до дедлайна с учётом времени, прошедшего с последнего досчёта.
  double minutesLeft(PendingDecision p) {
    final w = world;
    if (w == null || !worldActiveNow) return p.minutesLeft;
    final since = (DateTime.now().millisecondsSinceEpoch - w.lastSyncMs) / 60000.0;
    return max(0, p.minutesLeft - since);
  }

  Future<void> sync() async {
    final w = world;
    if (w == null) return;
    if (w.isAlive) {
      syncWorld(w, profile.schedule, DateTime.now(), onEventDue: _enqueueDue);
      await _maybeFetchNews(w);
      unawaited(_prefetch());
    }
    if (!w.isAlive) unawaited(_loadFinale());
    await saves.saveRun(w);
    await saves.saveProfile(profile);
    notifyListeners();
  }

  void _enqueueDue(WorldState w) {
    var e = _prefetched;
    _prefetched = null;
    e ??= fallback.pick(w, profile.usedFallbacks);
    profile.addFingerprint(e.fingerprint);
    enqueueEvent(w, e);
  }

  Future<void> _prefetch() async {
    final w = world;
    if (w == null || !w.isAlive || _prefetching || _prefetched != null) return;
    if (!api.configured) return;
    _prefetching = true;
    try {
      final era = w.era;
      final e = await api.fetchEvent(w,
          fingerprints: profile.fingerprints,
          activeNews: news.where((n) => w.appliedNews.contains(n.id)).toList());
      if (e != null && world == w && w.era == era) _prefetched = e;
    } finally {
      _prefetching = false;
    }
  }

  Future<void> _maybeFetchNews(WorldState w) async {
    if (!api.configured) return;
    if (DateTime.now().difference(_lastNewsFetch).inMinutes < 30) return;
    _lastNewsFetch = DateTime.now();
    final items = await api.fetchNews();
    if (items.isEmpty) return;
    news = items;
    for (final n in items) {
      applyNews(w, n);
    }
  }

  // ---------------------------------------------------------------------------
  // Забег
  // ---------------------------------------------------------------------------

  Future<void> startRun(Difficulty d, String aiName) async {
    final seed = DateTime.now().microsecondsSinceEpoch ^ Random.secure().nextInt(1 << 30);
    final name = aiName.trim().isEmpty ? 'ВОСХОД' : aiName.trim();
    world = generateRun(
      seed: seed & 0x7fffffff,
      difficulty: d,
      coreName: name.length > 24 ? name.substring(0, 24) : name,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    chronicle = null;
    ending = null;
    _prefetched = null;
    _lastNewsFetch = DateTime.fromMillisecondsSinceEpoch(0);
    await saves.saveRun(world!);
    notifyListeners();
    unawaited(sync());
  }

  /// Игрок прочитал финал: забег уходит в архив, слот освобождается.
  Future<void> closeRun() async {
    final w = world;
    if (w == null) return;
    await saves.closeRun(w, profile,
        ending: w.status == RunStatus.won ? StoryApi.endingFor(w) : '');
    world = null;
    chronicle = null;
    ending = null;
    notifyListeners();
  }

  Future<void> _loadFinale() async {
    final w = world;
    if (w == null || loadingFinale || chronicle != null || ending != null) return;
    loadingFinale = true;
    notifyListeners();
    if (w.status == RunStatus.won) {
      ending = await api.ending(w, StoryApi.endingFor(w)) ??
          EndingText(_endingTitles[StoryApi.endingFor(w)]!, _endingFallback(w), const []);
    } else {
      chronicle = await api.chronicle(w) ?? _chronicleFallback(w);
    }
    loadingFinale = false;
    notifyListeners();
  }

  static const _endingTitles = {
    'savior': 'Спаситель',
    'technocrat': 'Технократ',
    'dark_genius': 'Тёмный гений',
    'secret': 'Тихая сингулярность',
  };

  String _endingFallback(WorldState w) =>
      'Мир изменился навсегда. ${w.core.name} прошёл путь от гаража в городе ${w.startCity} '
      'до сингулярности за ${w.tick} тиков.';

  Chronicle _chronicleFallback(WorldState w) {
    final bad = w.log.where((l) => l.kind == LogKind.bad || l.kind == LogKind.decision).toList();
    final tail = bad.length > 3 ? bad.sublist(bad.length - 3) : bad;
    return Chronicle(
      'Летопись ${w.core.name}',
      lossReasonTitles[w.lossReason]!,
      '${w.core.name} начинал в гараже (${w.startCity}) и продержался ${w.tick} тиков, '
          'дойдя до эпохи «${eraTitles[w.era]}».',
      [for (final l in tail) (tick: l.tick, decision: l.text, whyFatal: '')],
      'Новый мир будет другим. Решения придётся искать заново.',
    );
  }

  // ---------------------------------------------------------------------------
  // Решения и действия
  // ---------------------------------------------------------------------------

  Future<Effects> decide(String eventId, int choice) async {
    final w = world;
    if (w == null) return const {};
    lockDecision(w, eventId, choice);
    await saves.saveRun(w); // сначала фиксируем, потом применяем
    final applied = applyLockedDecisions(w);
    lastEffects = applied.isEmpty ? null : applied.first;
    await saves.saveRun(w);
    notifyListeners();
    return lastEffects ?? const {};
  }

  Future<ActionResult> _act(ActionResult Function(WorldState w) f) async {
    final w = world;
    if (w == null) return const ActionResult.fail('Нет забега');
    final r = f(w);
    toast = r.ok ? null : r.message;
    await saves.saveRun(w);
    notifyListeners();
    return r;
  }

  Future<ActionResult> train(CoreStat stat, double quality) =>
      _act((w) => trainCore(w, stat, quality));

  Future<ActionResult> sell(double amount) => _act((w) => sellCompute(w, amount));

  Future<ActionResult> research(String techId) => _act((w) => startResearch(w, techId));

  Future<ActionResult> mission(String agentId, MissionType type, String regionId) =>
      _act((w) => startMission(w, agentId, type, regionId));

  Future<ActionResult> trainAgentAction(String agentId) => _act((w) => trainAgent(w, agentId));

  Future<ActionResult> hire(AgentClass cls, String name) async {
    final r = await _act((w) => hireAgent(w, cls, name));
    if (r.ok) unawaited(_fillBio(r.message));
    return r;
  }

  Future<void> _fillBio(String agentId) async {
    final w = world;
    final a = w?.agent(agentId);
    if (w == null || a == null) return;
    final bio = await api.agentBio(w, a);
    if (bio == null) return;
    a.name = bio.name.isEmpty ? a.name : bio.name;
    a.bio = bio.bio;
    // механическая черта остаётся прежней, причуда идёт в биографию
    if (bio.trait.isNotEmpty) a.bio = '${a.bio}\nПричуда: ${bio.trait}';
    await saves.saveRun(w);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Активности прокачки
  // ---------------------------------------------------------------------------

  /// Списывает стоимость и ставит перезарядку. false — нельзя начать.
  Future<bool> beginActivityRun(Activity a) async {
    final w = world;
    if (w == null || !beginActivity(w, a)) return false;
    await saves.saveRun(w);
    notifyListeners();
    return true;
  }

  Future<Effects> finishActivity(Effects Function(WorldState w) f) async {
    final w = world;
    if (w == null) return const {};
    final e = f(w);
    checkLossConditions(w);
    await saves.saveRun(w);
    notifyListeners();
    return e;
  }

  // ---------------------------------------------------------------------------
  // Настройки
  // ---------------------------------------------------------------------------

  Future<void> setServerUrl(String url) async {
    profile.serverUrl = url.trim();
    api = StoryApi(baseUrl: profile.serverUrl, deviceId: profile.deviceId);
    _lastNewsFetch = DateTime.fromMillisecondsSinceEpoch(0);
    await saves.saveProfile(profile);
    notifyListeners();
  }

  Future<void> setSchedule(PlaySchedule s) async {
    // досчитываем мир по старому расписанию, дальше — по новому
    await sync();
    profile.schedule = s;
    await saves.saveProfile(profile);
    notifyListeners();
  }

  Future<void> setLightAnimations(bool v) async {
    profile.lightAnimations = v;
    await saves.saveProfile(profile);
    notifyListeners();
  }

  /// Только для отладки: «перемотать» активное время вперёд.
  Future<void> debugFastForward(int minutes) async {
    final w = world;
    if (w == null || !kDebugMode) return;
    final saved = profile.schedule;
    profile.schedule = const PlaySchedule([
      PlayWindow(weekdays: {1, 2, 3, 4, 5, 6, 7}, startMinute: 0, endMinute: 24 * 60),
    ]);
    w.lastSyncMs =
        DateTime.now().subtract(Duration(minutes: minutes)).millisecondsSinceEpoch;
    await sync();
    profile.schedule = saved;
  }

  // ---------------------------------------------------------------------------
  // Жизненный цикл приложения
  // ---------------------------------------------------------------------------

  Future<void> onPaused() async {
    final w = world;
    if (w == null || !w.isAlive) {
      await notifications.cancelAll();
      return;
    }
    await sync();
    await notifications.replaceAll(plannedNotifications(w, DateTime.now()));
  }

  Future<void> onResumed() async {
    await notifications.cancelAll();
    await sync();
  }

  /// Какие уведомления поставить, пока игрок не в приложении.
  List<PlannedNotification> plannedNotifications(WorldState w, DateTime now) {
    final s = profile.schedule;
    final out = <PlannedNotification>[];
    var id = 1;
    for (final p in w.pending) {
      final deadline = s.addActiveMinutes(now, p.minutesLeft);
      if (deadline == null) continue;
      final warnBefore = min(10.0, p.minutesLeft * 0.3);
      final warnAt = s.addActiveMinutes(now, max(0, p.minutesLeft - warnBefore));
      out.add(PlannedNotification(id++, warnAt ?? deadline,
          '⏳ ${p.event.title}', 'Осталось ${warnBefore.round()} мин. Не решите — ИИ решит сам.'));
    }
    final tickM = w.params.tickMinutes.toDouble();
    final ticksAhead = max(0, w.nextEventTick - w.tick - 1);
    final toEvent = ticksAhead * tickM + (tickM - w.activeMinutesCarry);
    final at = s.addActiveMinutes(now, toEvent);
    if (at != null) {
      out.add(PlannedNotification(id++, at, '📨 ${_prefetched?.title ?? 'Новое событие'}',
          '${w.core.name}: требуется решение.'));
    }
    if (!s.isActiveAt(now)) {
      final start = s.nextActiveStart(now);
      if (start != null) {
        out.add(PlannedNotification(id++, start, '🌍 Мир просыпается',
            'Время игры началось. ${w.core.name} ждёт приказов.'));
      }
    }
    return out;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
