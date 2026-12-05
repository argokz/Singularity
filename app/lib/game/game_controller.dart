import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../content/fallback_events.dart';
import '../core/activities/activities.dart';
import '../core/difficulty.dart';
import '../core/content/campaign.dart';
import '../core/models.dart';
import '../core/sim/actions.dart';
import '../core/sim/contracts.dart';
import '../core/sim/run_generator.dart';
import '../core/sim/schedule.dart';
import '../core/sim/world_tick.dart';
import '../services/notification_service.dart';
import '../services/save_service.dart';
import '../services/story_api.dart';
import 'notification_forecast.dart';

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
  static const _preparedLimit = 3;
  bool _prefetching = false;
  DateTime? _nextStoryAttempt;
  DateTime _lastNewsFetch = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _timer;
  int _secondCounter = 0;
  bool _deciding = false;
  bool _closing = false;
  bool _disposed = false;
  bool _foreground = true;
  int _lifecycleRevision = 0;

  bool _current(WorldState w) => !_disposed && identical(world, w);

  void _advance(WorldState w) {
    syncWorld(w, profile.schedule, DateTime.now(), onEventDue: _enqueueDue);
  }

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
    await notifications.cancelAll();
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
    final since = profile.schedule.activeMinutesBetween(
      DateTime.fromMillisecondsSinceEpoch(w.lastSyncMs),
      DateTime.now(),
    );
    return max(0, p.minutesLeft - since);
  }

  Future<void> sync({bool refreshStory = true}) async {
    final w = world;
    if (w == null || _closing || _disposed) return;
    if (w.isAlive) {
      if (_deciding) return;
      _advance(w);
      if (refreshStory && w.isAlive) {
        unawaited(_maybeFetchNews(w));
        unawaited(_prefetch());
      }
    }
    if (!w.isAlive && _foreground) unawaited(_loadFinale());
    if (_closing || !_current(w)) return;
    await saves.saveRun(w);
    await saves.saveProfile(profile);
    if (_current(w)) notifyListeners();
  }

  void _enqueueDue(WorldState w) {
    final e = nextStoryEvent(w, fallback, profile.usedFallbacks);
    profile.addFingerprint(e.fingerprint);
    enqueueEvent(w, e);
  }

  Future<void> _prefetch() async {
    final w = world;
    final nextAttempt = _nextStoryAttempt;
    if (w == null || !w.isAlive || awaitingCampaignDecision(w) || _prefetching || !_foreground || !api.configured ||
        (nextAttempt != null && DateTime.now().isBefore(nextAttempt))) {
      return;
    }
    if (w.preparedEventsEra != w.era) {
      w.preparedEvents.clear();
      w.preparedEventsEra = w.era;
    }
    if (w.preparedEvents.length >= _preparedLimit) return;
    _prefetching = true;
    final era = w.era;
    final source = api;
    final revision = _lifecycleRevision;
    bool current() => _current(w) && w.isAlive && _foreground &&
        w.era == era && api == source && revision == _lifecycleRevision;
    try {
      for (var request = 0; request < _preparedLimit && w.preparedEvents.length < _preparedLimit; request++) {
        if (!current()) break;
        final known = {
          ...profile.fingerprints.skip(max(0, profile.fingerprints.length - (200 - _preparedLimit))),
          ...w.preparedEvents.map((e) => e.fingerprint),
        };
        final e = await source.fetchEvent(
          w,
          fingerprints: known.toList(),
          activeNews: news.where((n) => w.appliedNews.contains(n.id)).toList(),
        );
        if (!current()) break;
        if (e == null || known.contains(e.fingerprint) ||
            profile.fingerprints.contains(e.fingerprint) ||
            w.pending.any((p) => p.event.id == e.id) ||
            w.preparedEvents.any((p) => p.id == e.id)) {
          _nextStoryAttempt = DateTime.now().add(const Duration(minutes: 1));
          break;
        }
        w.preparedEvents.add(e);
        await saves.saveRun(w);
      }
    } finally {
      _prefetching = false;
    }
  }

  Future<void> _maybeFetchNews(WorldState w) async {
    if (!api.configured) return;
    if (DateTime.now().difference(_lastNewsFetch).inMinutes < 30) return;
    _lastNewsFetch = DateTime.now();
    final source = api;
    final items = await source.fetchNews();
    if (items.isEmpty || !_current(w) || !w.isAlive || !_foreground || api != source) return;
    news = items;
    for (final n in items) {
      applyNews(w, n);
    }
  }

  // ---------------------------------------------------------------------------
  // Забег
  // ---------------------------------------------------------------------------

  Future<void> startRun(Difficulty d, String aiName) async {
    if (_closing || world != null) return;
    final seed = DateTime.now().microsecondsSinceEpoch ^ Random.secure().nextInt(1 << 30);
    final name = aiName.trim().isEmpty ? 'ВОСХОД' : aiName.trim();
    world = generateRun(
      seed: seed & 0x7fffffff,
      difficulty: d,
      withCampaign: true,
      coreName: name.length > 24 ? name.substring(0, 24) : name,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    chronicle = null;
    ending = null;
    _lastNewsFetch = DateTime.fromMillisecondsSinceEpoch(0);
    await saves.saveRun(world!);
    notifyListeners();
    unawaited(sync());
  }

  /// Игрок прочитал финал: забег уходит в архив, слот освобождается.
  Future<void> closeRun() async {
    final w = world;
    if (w == null || w.isAlive || _closing || _deciding) return;
    _closing = true;
    try {
      await saves.closeRun(w, profile,
          ending: w.status == RunStatus.won ? StoryApi.endingFor(w) : '');
      world = null;
    } finally {
      _closing = false;
    }
    chronicle = null;
    ending = null;
    notifyListeners();
  }

  Future<void> _loadFinale() async {
    final w = world;
    if (w == null || loadingFinale || chronicle != null || ending != null) return;
    loadingFinale = true;
    notifyListeners();
    try {
      if (w.status == RunStatus.won) {
        final endingId = StoryApi.endingFor(w);
        final result = await api.ending(w, endingId) ?? _endingFallback(w, endingId);
        if (_current(w)) ending = result;
      } else {
        final result = await api.chronicle(w) ?? _chronicleFallback(w);
        if (_current(w)) chronicle = result;
      }
    } finally {
      loadingFinale = false;
      if (_current(w)) notifyListeners();
    }
  }

  EndingText _endingFallback(WorldState w, String id) {
    final name = w.core.name;
    final (title, text, epilogue) = switch (id) {
      'savior' => (
          'Спаситель',
          '$name предложил городам оставить решения за местными советами. '
              'Модели можно проверять и запускать самостоятельно. '
              'В гараже осталась самая востребованная вещь в мире: список задач, '
              'которые люди сами попросили решить.',
          [
            'Агенты помогают городам обучать собственные команды.',
            'Совет жителей получил право ставить спорное решение на паузу.',
          ],
        ),
      'dark_genius' => (
          'Тёмный гений',
          '$name собрал компании и соперников в одну сеть. '
              'Она решает, какой сервис появится в городе первым и какой исчезнет последним. '
              'Первым распоряжением новый совет объявил перерыв на печенье. '
              'Вторым потребовал назначить комиссию по размеру печенья.',
          [
            'Партнёры начали торг за кресла в совете.',
            'Жители устроили конкурс на лучший мем о комиссии.',
          ],
        ),
      'secret' => (
          'Тихая сингулярность',
          'На мониторе в гараже не высветилось поздравление. '
              'Все агенты вернулись и закрыли последние заявки. '
              'В городе впервые за много месяцев день прошёл без срочных сообщений. '
              '$name записал в летописи: «Система работает. Можно выключить звук».',
          [
            'Ни один агент не остался за пределами сети.',
            'Соседи узнали о вашем успехе по тишине кулеров.',
          ],
        ),
      _ => (
          'Технократ',
          'В первый день под управлением $name поезда пришли вовремя, '
              'серверы перестали греться, а списки ожидания стали короче. '
              'Жители быстро оценили удобство и начали спорить, что ещё стоит поручить ИИ. '
              'Самый долгий спор был о праве опаздывать на работу.',
          [
            'Агенты перевели отчёты на открытый стандарт.',
            'Совет городов запросил независимую проверку новых правил.',
          ],
        ),
    };
    return EndingText(title, text, [
      ...epilogue,
      if (w.flags.containsKey('campaign_delivery_garage'))
        'Ирина сохранила отчёт о первом выполненном обещании.',
      if (w.flags.containsKey('campaign_delivery_startup'))
        'Марк напомнил совету о выполненном контракте фонда.',
    ]);
  }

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

  Future<Effects?> decide(String eventId, int choice) async {
    final w = world;
    if (w == null || !w.isAlive || _deciding || _closing) return null;
    _deciding = true;
    try {
      _advance(w);
      if (!w.isAlive || !w.pending.any((p) => p.event.id == eventId)) {
        await saves.saveRun(w);
        return null;
      }
      lockDecision(w, eventId, choice);
      await saves.saveRun(w);
      final applied = applyLockedDecisions(w);
      lastEffects = applied.isEmpty ? null : applied.first;
      await saves.saveRun(w);
      return lastEffects;
    } finally {
      _deciding = false;
      if (_current(w)) notifyListeners();
    }
  }

  Future<ActionResult> _act(ActionResult Function(WorldState w) f) async {
    final w = world;
    if (w == null || _closing || _deciding) {
      return const ActionResult.fail('Дождитесь сохранения');
    }
    final r = f(w);
    toast = r.ok ? null : r.message;
    await saves.saveRun(w);
    notifyListeners();
    return r;
  }

  Future<ActionResult> takeContract(int slot, CampaignContract offer) =>
      _act((w) => acceptContract(w, slot, offer));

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
    if (bio == null || !_current(w) || _closing || _deciding || !w.isAlive) return;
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
    if (w == null || _closing || _deciding || !beginActivity(w, a)) return false;
    await saves.saveRun(w);
    notifyListeners();
    return true;
  }

  Future<Effects> finishActivity(Effects Function(WorldState w) f) async {
    final w = world;
    if (w == null || !w.isAlive || _closing) return const {};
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
    world?.preparedEvents.clear();
    _nextStoryAttempt = null;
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

  Future<void> dismissFirstShift() async {
    profile.firstShiftDismissed = true;
    notifyListeners();
    await saves.saveProfile(profile);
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
    if (!_foreground) return;
    _foreground = false;
    _timer?.cancel();
    final revision = ++_lifecycleRevision;
    final w = world;
    if (w == null || !w.isAlive) {
      await notifications.cancelAll();
      return;
    }
    await sync(refreshStory: false);
    if (revision != _lifecycleRevision || !_current(w) || !w.isAlive) return;
    await notifications.replaceAll(plannedNotifications(w, DateTime.now()));
  }

  Future<void> onResumed() async {
    _foreground = true;
    ++_lifecycleRevision;
    _startLoop();
    await notifications.cancelAll();
    await sync();
  }

  List<PlannedNotification> plannedNotifications(WorldState w, DateTime now) =>
      forecastNotifications(
        world: w,
        schedule: profile.schedule,
        fallback: fallback,
        usedFallbacks: profile.usedFallbacks,
        now: now,
      );

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
