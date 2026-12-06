import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../content/fallback_events.dart';
import '../core/content/codex.dart';
import '../core/content/contacts.dart';
import '../core/content/ai_lines.dart';
import '../core/content/countries.dart';
import '../core/content/fusion.dart';
import '../core/content/rival_diplomacy.dart';
import '../core/sim/operations.dart';
import '../core/activities/activities.dart';
import '../core/activities/arcade.dart';
import '../core/activities/city_pilots.dart';
import '../core/activities/night_route.dart';
import '../core/activities/route_audit.dart';
import '../core/difficulty.dart';
import '../core/content/campaign.dart';
import '../core/models.dart';
import '../core/sim/actions.dart';
import '../core/sim/ai_mind.dart';
import '../core/sim/contracts.dart';
import '../core/sim/flagship.dart';
import '../core/content/megaprojects.dart';
import '../core/sim/megaprojects.dart';
import '../core/sim/rival_deals.dart';
import '../core/sim/run_generator.dart';
import '../core/sim/schedule.dart';
import '../core/sim/world_tick.dart';
import '../services/notification_service.dart';
import '../services/game_audio.dart';
import '../services/save_service.dart';
import '../services/story_api.dart';
import 'impact.dart';
import 'notification_forecast.dart';
import '../core/content/daily.dart';
import '../core/content/legacy.dart';
import '../core/content/lore.dart';
import '../core/sim/recap.dart';
import '../core/sim/rescue.dart';
import '../core/sim/story_plan.dart';

/// Связывает симуляцию, рассказчика, сохранения, расписание и уведомления.
/// Интерфейс только читает состояние и вызывает методы.
class GameController extends ChangeNotifier {
  final SaveService saves;
  final Profile profile;
  final FallbackEvents fallback;
  final NotificationService notifications;
  StoryApi api;
  final bool _enableAudio;
  late final GameAudio audio = GameAudio(
    music: profile.musicEnabled,
    effects: profile.soundEnabled,
    haptics: profile.hapticsEnabled,
    enablePlayback: _enableAudio,
  );

  WorldState? world;
  List<NewsItem> news = const [];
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
    if (w.mode == GameMode.live) {
      syncWorld(w, profile.schedule, DateTime.now(), onEventDue: _enqueueDue);
    }
  }

  // ---------------------------------------------------------------------------
  // Режим «Сессия»: часы с паузой и ускорением
  // ---------------------------------------------------------------------------

  /// Скорость сессии: 0 — пауза, 1..3 — 1x/2x/3x.
  int speed = 1;
  int _resumeSpeed = 1;

  /// Почему игра стоит: 'user', 'event', 'cycle', 'codex' или null.
  String? pauseReason;
  double _dayAccumulator = 0;
  DateTime? _lastFrame;

  bool get isSession => world?.mode == GameMode.session;
  bool get paused => speed == 0;

  /// Доля текущего дня (для плавной полоски времени).
  double get dayFraction => (_dayAccumulator / sessionSecondsPerDay).clamp(0.0, 1.0);

  /// Та же доля дня, но отдельным сигналом: её слушает только полоска
  /// времени, а весь экран партии перестраивается лишь при смене дня.
  final dayProgress = ValueNotifier<double>(0);

  /// На «Сингулярности» мир не ждёт: события не ставят игру на паузу.
  bool _eventsPause(WorldState w) => w.difficulty != Difficulty.singularity;

  void setSpeed(int s) {
    _lastFrame = DateTime.now();
    if (s == 0) {
      if (speed != 0) _resumeSpeed = speed;
      speed = 0;
      // ручная пауза — всегда «user»: решение события её не снимет
      pauseReason = 'user';
    } else {
      speed = s.clamp(1, 3);
      _resumeSpeed = speed;
      pauseReason = null;
    }
    notifyListeners();
  }

  void togglePause() => setSpeed(paused ? _resumeSpeed : 0);

  void _pauseFor(String reason) {
    if (speed != 0) _resumeSpeed = speed;
    speed = 0;
    pauseReason = reason;
  }

  /// Все решения приняты: часы сессии идут дальше с прежней скоростью —
  /// или встают на паузу цикла, если цикл закончился, пока мы ждали решения.
  void _resumeAfterEvents(WorldState w) {
    if (w.mode != GameMode.session || pauseReason != 'event' || w.pending.isNotEmpty) return;
    if (codexDue(w)) {
      pauseReason = 'codex';
      return;
    }
    if (cycleEndDue(w) && profile.cyclePause) {
      w.lastCyclePause = w.tick;
      pauseReason = 'cycle';
      return;
    }
    speed = _resumeSpeed;
    pauseReason = null;
    _lastFrame = DateTime.now();
  }

  /// Директива Кодекса принята: дальше — ждущие решения, конец цикла или ход времени.
  void _resumeAfterCodex(WorldState w) {
    if (w.mode != GameMode.session || pauseReason != 'codex' || codexDue(w)) return;
    if (w.pending.isNotEmpty && _eventsPause(w)) {
      pauseReason = 'event';
      return;
    }
    if (cycleEndDue(w)) {
      w.lastCyclePause = w.tick;
      if (profile.cyclePause) {
        pauseReason = 'cycle';
        return;
      }
    }
    speed = _resumeSpeed;
    pauseReason = null;
    _lastFrame = DateTime.now();
  }

  /// Игрок закрыл экран конца цикла.
  void finishCyclePause() {
    if (pauseReason == 'cycle') setSpeed(_resumeSpeed);
  }

  VoidCallback pauseForReplay() {
    final w = world;
    if (w == null || !w.isAlive || !isSession || !_eventsPause(w) || paused) {
      return () {};
    }
    _pauseFor('replay');
    notifyListeners();
    return () {
      if (_current(w) && pauseReason == 'replay') setSpeed(_resumeSpeed);
    };
  }

  /// Кадр сессии: накапливаем реальное время и крутим игровые дни.
  void _sessionFrame() {
    final w = world;
    final now = DateTime.now();
    final last = _lastFrame ?? now;
    _lastFrame = now;
    if (w == null || !w.isAlive || !isSession || _deciding || _closing) return;
    final before = (speed, pauseReason);
    // новая эпоха ждёт директиву Кодекса — стоим на любой сложности
    if (speed > 0 && codexDue(w)) {
      _pauseFor('codex');
    }
    // ждём решения — стоим (кроме «Сингулярности»)
    if (speed > 0 && w.pending.isNotEmpty && _eventsPause(w)) {
      _pauseFor('event');
    }
    if (speed == 0) {
      if (before != (speed, pauseReason)) notifyListeners();
      return;
    }
    final dt = now.difference(last).inMilliseconds / 1000.0;
    _dayAccumulator += dt.clamp(0.0, 1.0) * speed;
    var changed = false;
    while (_dayAccumulator >= sessionSecondsPerDay && w.isAlive && speed > 0) {
      _dayAccumulator -= sessionSecondsPerDay;
      stepSessionDay(w, onEventDue: _enqueueDue, deadlinesRun: !_eventsPause(w));
      changed = true;
      if (codexDue(w)) {
        _pauseFor('codex'); // события и конец цикла — после директивы
      } else if (w.pending.isNotEmpty && _eventsPause(w)) {
        _pauseFor('event'); // цикл (если наступил) покажем сразу после решения
      } else if (cycleEndDue(w)) {
        w.lastCyclePause = w.tick;
        if (profile.cyclePause) _pauseFor('cycle');
      }
    }
    if (changed) _deliverProjectCards(w);
    if (changed) unawaited(saves.saveRun(w));
    if (!w.isAlive) unawaited(_loadFinale());
    dayProgress.value = dayFraction;
    // экран перестраиваем только когда что-то изменилось, а не 4 раза в секунду
    if (changed || before != (speed, pauseReason) || !w.isAlive) notifyListeners();
  }

  /// Мир, финал которого уже сохранён (чтобы не писать его каждые 5 секунд).
  WorldState? _finalSaved;

  /// Итоги забега (заполняются асинхронно от рассказчика).
  Chronicle? chronicle;
  EndingText? ending;
  bool loadingFinale = false;

  /// Последний применённый эффект — для всплывающей «плашки» в интерфейсе.
  Effects? lastEffects;
  /// Последняя реплика ядра (по касанию на «Ядре»).
  String? aiSaid;

  /// Ядро говорит о своём состоянии; с выбранным голосом — вслух.
  Future<void> aiSpeak() async {
    final w = world;
    if (w == null) return;
    final line = aiLine(w, Random());
    aiSaid = line;
    notifyListeners();
    final voice = w.core.look.voice;
    if (voice.isEmpty) {
      // без выбранного голоса ядро «пищит» своей фразой
      audio.blip(
        blipVoiceFor(w.core.name, cast: w.cast, coreName: w.core.name, morality: w.morality),
        line,
      );
      return;
    }
    final mp3 = await api.voice(line, voice);
    if (mp3 != null && !_disposed && identical(world, w)) await audio.speak(mp3);
  }

  /// Пробная фраза голосом из конструктора облика. false — озвучка недоступна.
  Future<bool> previewVoice(String voice) async {
    final mp3 = await api.voice('Привет! Я твой новый ИИ. Ну что, захватим мир — по-доброму?', voice);
    if (mp3 == null || _disposed) return false;
    await audio.speak(mp3);
    return true;
  }

  /// Ошибка последнего действия. Экран партии забирает её через [takeToast]
  /// и показывает всплывающей подсказкой на любой вкладке.
  String? toast;

  String? takeToast() {
    final t = toast;
    toast = null;
    return t;
  }

  GameController._(this.saves, this.profile, this.fallback, this.notifications, this.api, this._enableAudio);

  static Future<GameController> create({bool enableAudio = true}) async {
    final saves = await SaveService.open();
    final profile = saves.loadProfile();
    await saves.saveProfile(profile);
    final fb = FallbackEvents.parse(
        await rootBundle.loadString('assets/content/fallback_events.json'));
    final notifications = NotificationService();
    await notifications.init();
    await notifications.cancelAll();
    final api = StoryApi(baseUrl: profile.serverUrl, deviceId: profile.deviceId);
    final c = GameController._(saves, profile, fb, notifications, api, enableAudio);
    c.world = saves.loadRun();
    final w = c.world;
    if (w != null) {
      // Приложение могли убить между «зафиксировать» и «применить».
      applyLockedDecisions(w);
      await saves.saveRun(w);
    }
    c._updateSoundtrack();
    c.addListener(c._updateSoundtrack);
    c._startLoop();
    unawaited(c.sync());
    return c;
  }

  final _rubilnikWatch = RubilnikWatch();
  final _impactWatch = ImpactWatch();
  int _impactSerial = 0;

  /// Последний манга-удар (зачистка, Рубильник за 80%): экран партии
  /// встряхивает кадр, когда значение меняется.
  final impact = ValueNotifier<MangaImpact?>(null);

  /// Дать манга-удар: кадр подписан на [impact], вибрация — по настройке.
  void triggerImpact(ImpactKind kind) {
    if (_disposed) return;
    impact.value = MangaImpact(kind, ++_impactSerial);
    audio.impact();
  }

  void _updateSoundtrack() {
    audio.selectFor(
      world,
      planningPause: pauseReason == 'user' || pauseReason == 'cycle',
    );
    final signal = _rubilnikWatch.update(world);
    if (signal != null) audio.rubilnik(signal);
    final kind = _impactWatch.update(world);
    if (kind != null) triggerImpact(kind);
  }

  // ---------------------------------------------------------------------------
  // Время
  // ---------------------------------------------------------------------------

  bool get worldActiveNow => profile.schedule.isActiveAt(DateTime.now());

  DateTime? get nextWindow => profile.schedule.nextActiveStart(DateTime.now());

  void _startLoop() {
    _timer?.cancel();
    _lastFrame = DateTime.now();
    // 4 кадра в секунду: плавные часы сессии; раз в 5 секунд — досчёт,
    // сохранение и подгрузка событий.
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      _secondCounter++;
      if (isSession) _sessionFrame();
      if (_secondCounter % 20 == 0) {
        unawaited(sync());
      } else if (!isSession && _secondCounter % 4 == 0 &&
          (world?.pending.isNotEmpty ?? false)) {
        notifyListeners(); // живой обратный отсчёт
      }
    });
  }

  /// Минуты до дедлайна с учётом времени, прошедшего с последнего досчёта.
  double minutesLeft(PendingDecision p) {
    final w = world;
    if (w == null || w.mode == GameMode.session || !worldActiveNow) return p.minutesLeft;
    final since = profile.schedule.activeMinutesBetween(
      DateTime.fromMillisecondsSinceEpoch(w.lastSyncMs),
      DateTime.now(),
    );
    return max(0, p.minutesLeft - since);
  }

  Future<void> sync({bool refreshStory = true}) async {
    final w = world;
    if (w == null || _closing || _disposed) return;
    // рецепт, открытый хоть раз, остаётся в наследии и виден в новых мирах
    for (final r in fusionRecipes) {
      if (recipeKnown(w, r)) profile.knownRecipes.add(r.result);
    }
    if (w.isAlive) {
      if (_deciding) return;
      _advance(w);
      _deliverProjectCards(w);
      if (refreshStory && w.isAlive) {
        unawaited(_maybeFetchNews(w));
        unawaited(_prefetch());
      }
      unawaited(_maybeRecap(w));
    }
    if (!w.isAlive) {
      if (_foreground) unawaited(_loadFinale());
      // Финал сохраняем один раз: дальше мир не меняется, а таймер тикает каждые 5 с.
      if (identical(_finalSaved, w)) return;
      _finalSaved = w;
    }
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
    final target = preparedEventsTarget(w.mode);
    if (w.preparedEvents.length >= target) return;
    _prefetching = true;
    final era = w.era;
    final source = api;
    final revision = _lifecycleRevision;
    bool current() => _current(w) && w.isAlive && _foreground &&
        w.era == era && api == source && revision == _lifecycleRevision;
    try {
      for (var request = 0; request < target && w.preparedEvents.length < target; request++) {
        if (!current()) break;
        final known = {
          ...profile.fingerprints.skip(max(0, profile.fingerprints.length - 40)),
          ...w.preparedEvents.map((e) => e.fingerprint),
        };
        final applied = news.where((n) => w.appliedNews.contains(n.id)).toList();
        final plan = planStory(w, unusedNews: [
          for (final n in applied)
            if (!w.newsInEvents.contains(n.id)) (id: n.id, headline: n.headline)
        ]);
        final e = await source.fetchEvent(
          w,
          fingerprints: known.toList(),
          plan: plan,
          activeNews: applied,
        );
        if (!current()) break;
        if (e == null || known.contains(e.fingerprint) ||
            profile.fingerprints.contains(e.fingerprint) ||
            w.pending.any((p) => p.event.id == e.id) ||
            w.preparedEvents.any((p) => p.id == e.id)) {
          _nextStoryAttempt = DateTime.now().add(const Duration(minutes: 1));
          break;
        }
        rememberStory(w, plan.kind, e, newsId: plan.newsId);
        w.preparedEvents.add(e);
        await saves.saveRun(w);
      }
    } finally {
      _prefetching = false;
    }
  }

  bool _recapping = false;

  /// Пока рассказчик дописывает итог цикла (экран цикла показывает ожидание).
  bool get recapPending => _recapping;

  /// Конец цикла: рассказчик сжимает прошедшее в «сюжет на сейчас» и рисует
  /// комикс. Без сети — комикс из журнала, сюжет остаётся прежним.
  Future<void> _maybeRecap(WorldState w) async {
    final cycle = recapDue(w);
    if (cycle == null || _recapping) return;
    if (!api.configured) {
      applyRecap(w, cycle, w.storySoFar, localRecapPanels(w), fromNarrator: false);
      return;
    }
    _recapping = true;
    notifyListeners();
    final source = api;
    try {
      final r = await source.recap(w, cycle);
      if (!_current(w) || api != source) return;
      if (r != null) {
        applyRecap(w, cycle, r.story, r.panels);
      } else {
        applyRecap(w, cycle, w.storySoFar, localRecapPanels(w), fromNarrator: false);
      }
      await saves.saveRun(w);
    } finally {
      _recapping = false;
      if (_current(w)) notifyListeners();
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
    // новости не обрушиваются разом: встают в очередь и выходят по одной
    queueNews(w, items);
  }

  // ---------------------------------------------------------------------------
  // Забег
  // ---------------------------------------------------------------------------

  Future<void> startRun(
    Difficulty d,
    String aiName, {
    GameMode mode = GameMode.session,
    String? country,
    String? founder,
    CoreLook? look,
  }) async {
    if (_closing || world != null) return;
    // закрытые ступени и режим открываются победами (наследие ядра)
    if (!difficultyUnlocked(d, profile.pastRuns)) return;
    if (mode == GameMode.live && !liveModeUnlocked(profile.pastRuns)) mode = GameMode.session;
    final seed = DateTime.now().microsecondsSinceEpoch ^ Random.secure().nextInt(1 << 30);
    final name = aiName.trim().isEmpty ? 'ВОСХОД' : aiName.trim();
    world = generateRun(
      seed: seed & 0x7fffffff,
      difficulty: d,
      withCampaign: true,
      mode: mode,
      founders: profile.unlockedFounders,
      country: country,
      founder: founder,
      coreName: name.length > 24 ? name.substring(0, 24) : name,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (look != null) {
      world!.core.look = look;
      profile.lastLook = look;
    }
    aiSaid = null;
    chronicle = null;
    ending = null;
    speed = 1;
    _resumeSpeed = 1;
    pauseReason = null;
    _dayAccumulator = 0;
    dayProgress.value = 0;
    _lastNewsFetch = DateTime.fromMillisecondsSinceEpoch(0);
    await saves.saveRun(world!);
    audio.play(GameCue.relay);
    notifyListeners();
    unawaited(sync());
  }

  /// «Серверная» после партии (null — сразу меню).
  HubVisit? hub;

  /// Экран «Мира дня» открыт; таблица и результат последней попытки.
  bool dailyOpen = false;
  DailyBoard? dailyBoard;
  int? dailyLastScore;

  String get todayDaily => dailyDate(DateTime.now());
  bool get dailyAvailable => world == null && profile.dailyPlayed != todayDaily;

  void openDaily() {
    dailyOpen = true;
    notifyListeners();
    unawaited(refreshDailyBoard());
  }

  void leaveDaily() {
    dailyOpen = false;
    dailyLastScore = null;
    notifyListeners();
  }

  Future<void> refreshDailyBoard() async {
    final b = await api.dailyTop(todayDaily);
    if (b != null) {
      dailyBoard = b;
      notifyListeners();
    }
  }

  /// Одна попытка в день: тот же мир и то же правило, что у всех.
  Future<void> startDaily(String aiName) async {
    if (!dailyAvailable || _closing) return;
    final date = todayDaily;
    final name = aiName.trim().isEmpty ? 'ВОСХОД' : aiName.trim();
    world = generateRun(
      seed: dailySeed(date),
      difficulty: Difficulty.engineer,
      mode: GameMode.session,
      daily: date,
      dailyMod: dailyModFor(date).id,
      coreName: name.length > 24 ? name.substring(0, 24) : name,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    profile.dailyPlayed = date;
    dailyOpen = false;
    chronicle = null;
    ending = null;
    speed = 1;
    _resumeSpeed = 1;
    pauseReason = null;
    _dayAccumulator = 0;
    dayProgress.value = 0;
    _lastNewsFetch = DateTime.fromMillisecondsSinceEpoch(0);
    await saves.saveRun(world!);
    await saves.saveProfile(profile);
    audio.play(GameCue.relay);
    notifyListeners();
    unawaited(sync());
  }

  /// Игрок прочитал финал: забег уходит в архив, слот освобождается,
  /// а герои «Серверной» обсуждают, что было (и находят кусочек тайны).
  Future<void> closeRun() async {
    final w = world;
    if (w == null || w.isAlive || _closing || _deciding) return;
    _closing = true;
    final won = w.status == RunStatus.won;
    final daily = w.daily.isNotEmpty;
    profile.lastCountry = w.country;
    final summary = won ? (ending?.text ?? '') : (chronicle?.summary ?? '');
    final title = won ? (ending?.title ?? '') : (chronicle?.title ?? '');
    try {
      await saves.closeRun(w, profile, ending: won ? StoryApi.endingFor(w) : '');
      world = null;
    } finally {
      _closing = false;
    }
    chronicle = null;
    ending = null;
    if (daily) {
      // «Мир дня» не ведёт в «Серверную»: результат идёт в таблицу дня
      dailyLastScore = dailyScore(w);
      dailyOpen = true;
      notifyListeners();
      final b = await api.dailyScore(
          date: w.daily, name: w.core.name, score: dailyLastScore!, era: w.era, days: w.tick);
      if (_disposed) return;
      if (b != null) dailyBoard = b;
      notifyListeners();
      return;
    }
    final fragment = nextLoreFragment(profile.loreFound.toSet(), profile.loreHistory);
    if (fragment != null) profile.loreFound.add(fragment.id);
    hub = HubVisit(
      fragment: fragment,
      lines: localHubScene(won: won, reason: w.lossReason, era: w.era, cast: w.cast),
      title: won ? 'Мир ваш. Что дальше?' : 'Гараж после бури',
      loading: api.configured,
    );
    await saves.saveProfile(profile);
    notifyListeners();
    if (api.configured) unawaited(_loadHub(w, won, title, summary, fragment));
  }

  Future<void> _loadHub(WorldState w, bool won, String title, String summary, LoreFragment? fragment) async {
    final visit = hub;
    final r = await api.hub(
      aiName: w.core.name,
      runs: profile.history.length,
      legacy: profile.legacy,
      lastRun: {
        'won': won,
        'era': w.era.name,
        'difficulty': w.difficulty.params.title,
        'loss_reason': won ? '' : lossReasonTitles[w.lossReason],
        'days': w.tick,
        'title': title,
        'summary': summary.length > 690 ? summary.substring(0, 690) : summary,
      },
      fragment: fragment,
      cast: w.cast,
      previousScene: _clip690([for (final (s, t) in profile.lastHubLines) '$s: $t'].join(' ')),
    );
    if (_disposed || hub != visit || visit == null) return;
    hub = HubVisit(
      fragment: fragment,
      title: r?.title ?? visit.title,
      lines: r?.lines ?? visit.lines,
      loading: false,
    );
    profile.lastHubTitle = hub!.title;
    profile.lastHubLines = hub!.lines;
    await saves.saveProfile(profile);
    notifyListeners();
  }

  /// Открыть «Серверную» из меню: последняя сцена и архив тайны.
  void openHub() {
    hub = HubVisit(
      fragment: null,
      title: profile.lastHubTitle.isEmpty ? 'Серверная' : profile.lastHubTitle,
      lines: profile.lastHubLines,
      loading: false,
    );
    notifyListeners();
  }

  void leaveHub() {
    hub = null;
    notifyListeners();
  }

  Future<void> _loadFinale() async {
    final w = world;
    if (w == null || loadingFinale || chronicle != null || ending != null) return;
    if (w.daily.isNotEmpty) return; // у «Мира дня» вместо летописи — очки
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
          'Ядро «$name» предложило городам оставить решения за местными советами. '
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
          'Ядро «$name» собрало компании и соперников в одну сеть. '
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
              'Ядро «$name» записало в летописи: «Система работает. Можно выключить звук».',
          [
            'Ни один агент не остался за пределами сети.',
            'Соседи узнали о вашем успехе по тишине кулеров.',
          ],
        ),
      _ => (
          'Технократ',
          'В первый день под управлением ядра «$name» поезда пришли вовремя, '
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
        '${w.cast.guide.name.nom} сохранила отчёт о первом выполненном обещании.',
      if (w.flags.containsKey('campaign_delivery_startup'))
        '${w.cast.investor.name.nom} напомнил совету о выполненном контракте фонда.',
    ]);
  }

  Chronicle _chronicleFallback(WorldState w) {
    final bad = w.log.where((l) => l.kind == LogKind.bad || l.kind == LogKind.decision).toList();
    final tail = bad.length > 3 ? bad.sublist(bad.length - 3) : bad;
    return Chronicle(
      'Летопись ${w.core.name}',
      lossReasonTitles[w.lossReason]!,
      'Ядро «${w.core.name}» начинало в гараже (${w.startCity}) и продержалось ${w.tick} дн., '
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
        _resumeAfterEvents(w);
        await saves.saveRun(w);
        return null;
      }
      // ядро может отказаться от варианта («Скучно. Не буду») или ещё не
      // иметь своей идеи — такой выбор не фиксируем
      final event = w.pending.firstWhere((p) => p.event.id == eventId).event;
      final problem = aiChoiceProblem(w, event, choice);
      if (problem != null) {
        toast = problem;
        await saves.saveRun(w);
        return null;
      }
      lockDecision(w, eventId, choice);
      await saves.saveRun(w);
      final applied = applyLockedDecisions(w);
      lastEffects = applied.isEmpty ? null : applied.first;
      _resumeAfterEvents(w);
      await saves.saveRun(w);
      if (lastEffects != null && _current(w)) {
        audio.play(w.isAlive ? GameCue.decision : GameCue.failure, tactile: true);
      }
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
    if (!w.isAlive) return const ActionResult.fail('Игра окончена');
    final r = f(w);
    toast = r.ok ? null : r.message;
    await saves.saveRun(w);
    notifyListeners();
    return r;
  }

  Future<ActionResult> _submitCampaignActivity(
    String eventId,
    String closedMessage,
    ActionResult Function(WorldState) submit,
  ) async {
    final result = await _act((w) {
      _advance(w);
      if (!w.isAlive || !w.pending.any((item) => item.event.id == eventId)) {
        return ActionResult.fail(castText(w.cast, closedMessage));
      }
      return submit(w);
    });
    if (result.ok) audio.play(GameCue.success, tactile: true);
    return result;
  }

  Future<ActionResult> submitNightRoute(int inbound, int outbound) =>
      _submitCampaignActivity(
        nightRouteEventId,
        '{guide} уже закрыла обсуждение маршрута.',
        (w) {
          if (w.flags.containsKey(nightRouteSolved)) {
            return const ActionResult.fail('Этот маршрут уже проверен.');
          }
          if (!NightRoute.forSeed(w.seed).accepts(inbound, outbound)) {
            return const ActionResult.fail(
              'Проверьте остановку и время пересадки.',
            );
          }
          w.flags[nightRouteSolved] = w.tick;
          w.res.data += nightRouteData;
          w.addLog('${w.cast.guide.name.nom} приняла ночной маршрут. Данные +8.', LogKind.good);
          return const ActionResult.ok();
        },
      );

  Future<ActionResult> submitCityPilots(Set<CityPilot> cities) {
    final plan = PilotPlan(cities);
    return _submitCampaignActivity(
      cityPilotsEventId,
      '{investor} уже закрыл обсуждение пилотов.',
      (w) {
        if (PilotPackage.fromFlags(w.flags) != null) {
          return const ActionResult.fail('План пилотов уже утверждён.');
        }
        final package = plan.package;
        if (package == null) {
          return const ActionResult.fail(
            'Подберите два пилота в пределах лимитов.',
          );
        }
        w.flags[package.flag] = w.tick;
        w.res.data += package.data;
        w.res.money += package.money;
        final names = package.cities.map((city) => city.title).join(' и ');
        w.addLog(
          '${w.cast.investor.name.nom} утвердил план: $names. ${package.reward}.',
          LogKind.good,
        );
        return const ActionResult.ok();
      },
    );
  }

  Future<ActionResult> submitRouteAudit(
    AuditTheory theory,
    AuditLead lead,
  ) => _submitCampaignActivity(
    routeAuditEventId,
    '{journalist} уже закончила разбор.',
    (w) {
      if (AuditLead.fromFlags(w.flags) != null) {
        return const ActionResult.fail(
          'Причина исчезновения рейса уже записана.',
        );
      }
      if (theory.error case final error?) {
        return ActionResult.fail(error);
      }
      w.flags[lead.flag] = w.tick;
      w.res.data += routeAuditData;
      w.addLog(
        '${w.cast.journalist.name.nom} подтвердила причину сбоя. Данные +${routeAuditData.toInt()}.',
        LogKind.good,
      );
      return const ActionResult.ok();
    },
  );

  /// Принять директиву «Кодекса ИИ» (навсегда).
  Future<ActionResult> adoptCodexDirective(String directiveId) async {
    final r = await _act((w) {
      final result = adoptDirective(w, directiveId);
      if (result.ok) _resumeAfterCodex(w);
      return result;
    });
    if (r.ok) audio.play(GameCue.decision, tactile: true);
    return r;
  }

  Future<ActionResult> takeContract(int slot, CampaignContract offer) =>
      _act((w) => acceptContract(w, slot, offer));

  Future<ActionResult> train(CoreStat stat, double quality) =>
      _act((w) => trainCore(w, stat, quality));

  Future<ActionResult> rent(double flops) => _act((w) => rentCapacity(w, flops));

  Future<ActionResult> learn(String moduleId) => _act((w) => startLearning(w, moduleId));

  Future<ActionResult> toggle(String moduleId) => _act((w) => toggleModule(w, moduleId));

  Future<ActionResult> tune() => _act(fineTune);

  /// «Мировые проекты»: оплатить и запустить следующий этап.
  Future<ActionResult> fundProject(String projectId) async {
    final r = await _act((w) => fundStage(w, projectId));
    if (r.ok) audio.play(GameCue.success, tactile: true);
    return r;
  }

  /// Проекты, карточку о завершении которых сейчас пишет рассказчик.
  final Set<String> _narratingProjects = {};

  /// Достроенный мировой проект получает карточку: от рассказчика, если он
  /// подключён, иначе — сразу запасную.
  void _deliverProjectCards(WorldState w) {
    for (final p in projectCardsDue(w)) {
      if (!api.configured || !_foreground) {
        deliverProjectCard(w, p);
      } else if (_narratingProjects.add(p.id)) {
        unawaited(_narrateProject(w, p));
      }
    }
  }

  Future<void> _narrateProject(WorldState w, Megaproject p) async {
    StoryEvent? e;
    try {
      final known = profile.fingerprints.skip(max(0, profile.fingerprints.length - 40)).toList();
      e = await api.fetchEvent(w,
          fingerprints: known, plan: StoryPlan('opportunity', projectFocus(w, p)));
    } catch (_) {
      e = null;
    } finally {
      _narratingProjects.remove(p.id);
    }
    if (!_current(w) || _closing) return;
    deliverProjectCard(w, p, narrated: e);
    if (e != null) profile.addFingerprint(e.fingerprint);
    await saves.saveRun(w);
    if (_current(w)) notifyListeners();
  }

  /// «Витрина приложений»: запустить или сменить флагманский продукт.
  Future<ActionResult> launch(String productId) => _act((w) => launchProduct(w, productId));

  Future<ActionResult> fuse(FusionRecipe r) => _act((w) {
        final blocker = fusionBlocker(w, r);
        if (blocker != null) return ActionResult.fail(blocker);
        fuseModules(w, r);
        return const ActionResult.ok();
      });

  Future<ActionResult> invest(String contactId, {required bool withData}) => _act((w) {
        final c = w.contact(contactId);
        if (c == null) return const ActionResult.fail('Нет такой связи');
        final blocker = investBlocker(w, c, withData: withData);
        if (blocker != null) return ActionResult.fail(blocker);
        investContact(w, c, withData: withData);
        c.line = localContactLine(c, w.res.mask);
        unawaited(_contactLine(w, c, 'rank_up'));
        return const ActionResult.ok();
      });

  Future<ActionResult> operate(Operation op, {String? regionId}) => _act((w) {
        final blocker = operationBlocker(w, op);
        if (blocker != null) return ActionResult.fail(blocker);
        if (op.needsRegion && regionId == null) return const ActionResult.fail('Выберите регион');
        if (!runOperation(w, op, regionId: regionId)) return const ActionResult.fail('Операцию сейчас нельзя запустить');
        checkLossConditions(w);
        return const ActionResult.ok();
      });

  /// Сделка с соперником (эпоха «Корпорация»): сразу — запасная реплика,
  /// потом, если сервер ответит, — реплика рассказчика.
  Future<ActionResult> rivalDeal(String rivalId, RivalDeal deal, {String? regionId}) =>
      _act((w) {
        final result = performRivalDeal(w, rivalId, deal, regionId: regionId);
        if (!result.ok) return result;
        final rival = w.rival(rivalId)!;
        final region = regionId == null ? '' : (w.region(regionId)?.name ?? '');
        rival.line = localRivalLine(rival, deal, region: region);
        checkLossConditions(w);
        unawaited(_rivalReaction(w, rival, deal, region));
        return result;
      });

  Future<void> _rivalReaction(WorldState w, Rival r, RivalDeal deal, String region) async {
    final move = await api.rivalMove(w, r, deal: deal, region: region);
    // шторка сама берёт реплику в «ёлочки»: снимаем кавычки рассказчика
    final line = (move?.line ?? '').trim().replaceAll(RegExp(r'^["«“„]+|["»”]+$'), '').trim();
    if (line.isEmpty || !_current(w) || _closing) return;
    r.line = line;
    await saves.saveRun(w);
    if (_current(w)) notifyListeners();
  }

  /// Реплика фигуры от рассказчика (если сервер подключён).
  Future<void> _contactLine(WorldState w, Contact c, String action) async {
    final line = await api.contactLine(w, c, action);
    if (line == null || !_current(w)) return;
    c.line = line;
    await saves.saveRun(w);
    if (_current(w)) notifyListeners();
  }

  /// Задание агенту; [partnerId] — напарник (с эпохи «Корпорация»,
  /// только в закрытом регионе).
  Future<ActionResult> mission(String agentId, MissionType type, String regionId,
          {String? partnerId}) =>
      _act((w) => startMission(w, agentId, type, regionId, partnerId: partnerId));

  /// Операция «Вызволение»: [rescuerId] идёт за пойманным [capturedId].
  Future<ActionResult> rescue(String rescuerId, String capturedId) =>
      _act((w) => startRescue(w, rescuerId, capturedId));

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
    // имя уже выбрано по роду из пула (или игроком) — рассказчик его не меняет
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
    if (w == null || !w.isAlive || _closing || _deciding || !beginActivity(w, a)) return false;
    // мини-игра — это «работа ядра» вне времени: часы сессии стоят
    if (w.mode == GameMode.session && !paused) _pauseFor('activity');
    await saves.saveRun(w);
    notifyListeners();
    return true;
  }

  Future<Effects> finishActivity(Effects Function(WorldState w) f) async {
    final w = world;
    if (w == null || !w.isAlive || _closing) return const {};
    final e = f(w);
    checkLossConditions(w);
    if (pauseReason == 'activity') {
      speed = _resumeSpeed;
      pauseReason = null;
      _lastFrame = DateTime.now();
    }
    await saves.saveRun(w);
    notifyListeners();
    return e;
  }

  /// Принять вызов мира: мини-игра бесплатно и с бонусом. false — вызова нет.
  Future<bool> beginChallengeRun() async {
    final w = world;
    if (w == null || _closing || _deciding || !beginChallenge(w)) return false;
    if (w.mode == GameMode.session && !paused) _pauseFor('activity');
    await saves.saveRun(w);
    notifyListeners();
    return true;
  }

  /// Итог аркады: применяет к миру, обновляет рекорд. Второе значение —
  /// новый ли это рекорд.
  Future<(ArcadeOutcome, bool)> finishArcade(Activity a, ArcadeOutcome Function(WorldState w) f) async {
    final w = world;
    if (w == null || !w.isAlive || _closing) {
      return (const ArcadeOutcome(good: false, lines: ['Мир уже закрыт.'], score: 0), false);
    }
    final r = f(w);
    w.challengeRegion = '';
    checkLossConditions(w);
    if (pauseReason == 'activity') {
      speed = _resumeSpeed;
      pauseReason = null;
      _lastFrame = DateTime.now();
    }
    final best = profile.bestScores[a.name];
    final record = r.score > 0 && (best == null || r.score > best);
    if (record) {
      profile.bestScores[a.name] = r.score;
      await saves.saveProfile(profile);
    }
    await saves.saveRun(w);
    notifyListeners();
    if (_current(w)) {
      audio.play(r.good ? GameCue.success : GameCue.failure, tactile: true);
    }
    return (r, record);
  }

  // ---------------------------------------------------------------------------
  // Настройки
  // ---------------------------------------------------------------------------

  Future<void> setServerUrl(String url) async {
    profile.serverUrl = url.trim();
    world?.preparedEvents.clear();
    _nextStoryAttempt = null;
    final old = api;
    api = StoryApi(baseUrl: profile.serverUrl, deviceId: profile.deviceId);
    old.close(); // запросы старого клиента завершатся ошибкой и уйдут в запасной текст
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

  Future<void> setAudio({bool? music, bool? sound, bool? haptics}) async {
    profile.musicEnabled = music ?? profile.musicEnabled;
    profile.soundEnabled = sound ?? profile.soundEnabled;
    profile.hapticsEnabled = haptics ?? profile.hapticsEnabled;
    audio.configure(
      music: profile.musicEnabled,
      effects: profile.soundEnabled,
      haptics: profile.hapticsEnabled,
    );
    if (sound == true || haptics == true) {
      audio.play(GameCue.decision, tactile: haptics == true);
    }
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
    audio.setForeground(false);
    _timer?.cancel();
    final revision = ++_lifecycleRevision;
    final w = world;
    if (w == null || !w.isAlive || w.mode == GameMode.session) {
      // В сессии мир замирает вместе с приложением — уведомления не нужны.
      await notifications.cancelAll();
      if (w != null) await saves.saveRun(w);
      return;
    }
    await sync(refreshStory: false);
    if (revision != _lifecycleRevision || !_current(w) || !w.isAlive) return;
    await notifications.replaceAll(plannedNotifications(w, DateTime.now()));
  }

  Future<void> onResumed() async {
    _foreground = true;
    audio.setForeground(true);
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

  /// После dispose асинхронные хвосты (сеть, запись) молча ничего не будят.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    audio.dispose();
    _timer?.cancel();
    dayProgress.dispose();
    impact.dispose();
    api.close();
    super.dispose();
  }
}

String _clip690(String s) => s.length > 690 ? s.substring(0, 690) : s;

/// Визит в «Серверную»: сцена героев и найденный фрагмент тайны.
class HubVisit {
  final LoreFragment? fragment;
  final String title;
  final List<(String, String)> lines;

  /// Рассказчик ещё пишет сцену (пока показана запасная).
  final bool loading;
  const HubVisit({required this.fragment, required this.title, required this.lines, required this.loading});
}

