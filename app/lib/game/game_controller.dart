import '../core/l10n.dart';
import '../core/sim/last_bus.dart' show deliverLastBusStory;
import '../core/sim/ghosts.dart';
import '../core/sim/automation.dart';
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../content/fallback_events.dart';
import '../core/content/tips.dart' show Tip, currentTip, tipRunsLimit;
import '../core/content/codex.dart';
import '../core/content/contacts.dart';
import '../core/content/ai_lines.dart';
import '../core/content/countries.dart';
import '../core/content/fusion.dart';
import '../core/content/name_filter.dart';
import '../core/content/rival_diplomacy.dart';
import '../core/sim/operations.dart';
import '../core/activities/activities.dart';
import '../core/activities/arcade.dart';
import '../core/activities/city_pilots.dart';
import '../core/activities/night_route.dart';
import '../core/activities/load_shift.dart' show LoadShiftOrder;
import '../core/sim/load_shift.dart';
import '../core/activities/witness_case.dart';
import '../core/sim/witness_hearing.dart';
import '../core/activities/route_audit.dart';
import '../core/sim/council.dart';
import '../core/sim/news_scenes.dart' show applyNewsSceneText, markNewsSceneTold, newsSceneBrief, newsSceneForNarrator;
import '../core/activities/route_case.dart';
import '../core/difficulty.dart';
import '../core/content/campaign.dart';
import '../core/models.dart';
import '../core/run_stats.dart';
import '../core/sim/actions.dart';
import '../core/sim/ai_mind.dart';
import '../core/sim/codex_rules.dart';
import '../core/sim/contracts.dart';
import '../core/sim/core_memory.dart';
import '../core/sim/core_proposals.dart';
import '../core/sim/deadline_cards.dart';
import '../core/sim/flagship.dart';
import '../core/sim/habit_shift.dart';
import '../core/content/megaprojects.dart';
import '../core/sim/megaprojects.dart';
import '../core/sim/rival_deals.dart';
import '../core/sim/run_generator.dart';
import '../core/sim/schedule.dart';
import '../core/sim/compute.dart';
import '../core/sim/world_tick.dart';
import '../services/notification_service.dart';
import '../services/game_audio.dart';
import '../services/save_service.dart';
import '../services/story_api.dart';
import 'impact.dart';
import 'notification_forecast.dart';
import '../core/content/daily.dart';
import '../core/content/endings.dart';
import '../core/content/legacy.dart';
import '../core/content/lore.dart';
import '../core/sim/recap.dart';
import '../core/sim/rescue.dart';
import '../core/sim/story_plan.dart';
import '../core/sim/agent_dreams.dart';
import '../core/sim/contact_arc_sim.dart';
import '../core/content/protocols.dart';
import '../core/content/seasons.dart';

/// Связывает симуляцию, рассказчика, сохранения, расписание и уведомления.
/// Интерфейс только читает состояние и вызывает методы.
class GameController extends ChangeNotifier {
  final SaveService saves;
  Profile profile;
  final FallbackEvents _fallbackRu;
  FallbackEvents? _fallbackEn;

  /// Запасные события на языке интерфейса (английские грузятся, когда нужны).
  FallbackEvents get fallback => L.en ? (_fallbackEn ?? _fallbackRu) : _fallbackRu;

  Future<void> _loadFallbackEn() async {
    if (!L.en || _fallbackEn != null) return;
    try {
      _fallbackEn = FallbackEvents.parse(await rootBundle.loadString('assets/content/fallback_events_en.json'));
    } catch (_) {
      // нет файла — остаются русские
    }
  }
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

  /// Почему игра стоит: 'user', 'event', 'cycle', 'codex', 'resume'
  /// (партия открыта заново или приложение вернулось из фона) или null.
  String? pauseReason;

  /// Строка «с возвращением»: что вы обещали, кто в пути, какой срок ближе
  /// всего (см. [resumeLine]). Пропадает, когда часы снова пошли.
  /// Хранится только «показывать ли»: текст собирается из мира при каждом
  /// показе, поэтому решённая карточка, вернувшийся агент или истёкший срок
  /// не застревают в строке.
  String? get resumeNote {
    final w = world;
    return _resumeOn && w != null ? resumeLine(w) : null;
  }

  set resumeNote(String? note) => _resumeOn = note != null;
  bool _resumeOn = false;

  /// Сколько нужно пробыть в фоне, чтобы при возвращении напомнить, где вы.
  static const resumeNoteAfter = Duration(minutes: 3);

  /// Часы для учёта фона (в тестах подменяются).
  @visibleForTesting
  DateTime Function() clock = DateTime.now;
  DateTime? _backgroundAt;

  void dismissResumeNote() {
    if (resumeNote == null) return;
    resumeNote = null;
    notifyListeners();
  }

  /// Партия снова на экране: в «Сессии» часы стоят, пока игрок не нажмёт ▶.
  void _pauseForReturn(WorldState w) {
    if (w.mode != GameMode.session || !w.isAlive || speed == 0) return;
    _pauseFor('resume');
    _holdForReturn = true;
  }

  /// Пауза «с возвращением» уступила место решению или Кодексу: когда они
  /// приняты, часы не идут сами — снова пауза 'resume' до ▶.
  bool _holdForReturn = false;

  /// Решения приняты: если партию открыли заново, ждём ▶, а не запускаем часы.
  bool _holdAfterReturn() {
    if (!_holdForReturn) return false;
    pauseReason = 'resume';
    return true;
  }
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
      _holdForReturn = false;
      // часы пошли — игрок вернулся в партию, напоминание больше не нужно
      resumeNote = null;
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
    if (_holdAfterReturn()) return;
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
    if (_holdAfterReturn()) return;
    speed = _resumeSpeed;
    pauseReason = null;
    _lastFrame = DateTime.now();
  }

  /// Игрок закрыл экран конца цикла.
  void finishCyclePause() {
    if (pauseReason == 'cycle') setSpeed(_resumeSpeed);
  }

  VoidCallback pauseForReplay() => _holdClock('replay');

  /// Каталог мини-игр открыт: часы стоят, пока игрок выбирает, — иначе
  /// карточка события выскакивает поверх меню. Возвращает «снять паузу».
  VoidCallback pauseForMenu() => _holdClock('menu');

  VoidCallback _holdClock(String reason) {
    final w = world;
    if (w == null || !w.isAlive || !isSession || !_eventsPause(w) || paused) {
      return () {};
    }
    _pauseFor(reason);
    notifyListeners();
    return () {
      if (_current(w) && pauseReason == reason) setSpeed(_resumeSpeed);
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
    // вернулись в партию, а она ждёт Кодекса или решения: пауза становится
    // их паузой — после выбора часы пойдут, как обычно
    if (pauseReason == 'resume') {
      if (codexDue(w)) {
        pauseReason = 'codex';
      } else if (w.pending.isNotEmpty && _eventsPause(w)) {
        pauseReason = 'event';
      }
    }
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
    // часы идут — напоминание о перерыве больше не нужно
    if (resumeNote != null) {
      resumeNote = null;
      notifyListeners();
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
    if (changed) {
      _deliverProjectCards(w);
      _deliverCaseCards(w);
      _deliverStoryCards(w);
    }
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

  /// Черновики финала, пока рассказчик дописывает текст (потоковый ответ).
  Chronicle? chronicleDraft;
  EndingText? endingDraft;

  /// Черновик «сюжета на сейчас», пока рассказчик пишет итог цикла.
  String? recapDraft;
  bool loadingFinale = false;

  /// Концовка законченной партии (null — партия идёт или это «Мир дня»).
  /// Считается один раз: финал, страница манги и архив видят одно и то же,
  /// даже если профиль успел найти новый фрагмент тайны.
  RunEnding? get runEnding {
    final w = world;
    if (w == null || w.isAlive || w.daily.isNotEmpty) return null;
    if (!identical(_endingWorld, w)) {
      _endingWorld = w;
      _runEnding = resolveEnding(w, loreFound: profile.loreFound.toSet());
    }
    return _runEnding;
  }

  WorldState? _endingWorld;
  RunEnding? _runEnding;

  /// Концовка открыта впервые (её ещё нет в коллекции профиля).
  bool get endingIsNew {
    final e = runEnding;
    return e != null && !profile.endings.contains(e.id);
  }

  /// Последний применённый эффект — для всплывающей «плашки» в интерфейсе.
  Effects? lastEffects;

  /// Реплика ядра о нарушении Кодекса в последнем решении (или null).
  String? lastCodexReaction;

  /// Как последнее решение заметно сдвинуло характер ядра (стрелки
  /// привычек на итоге карточки; пусто — сдвиг мелкий или его нет).
  List<HabitShift> lastHabitShifts = const [];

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
    // имя старого сохранения, не прошедшее фильтр, не уходит на сервер
    final mp3 = await api.voice(voiceSafeLine(line, w.core.name), voice);
    if (mp3 != null && !_disposed && identical(world, w)) await audio.speak(mp3);
  }

  /// Пробная фраза голосом из конструктора облика. false — озвучка недоступна.
  Future<bool> previewVoice(String voice) async {
    final mp3 = await api.voice(tr('Привет! Я твой новый ИИ. Ну что, захватим мир — по-доброму?', 'Hi! I am your new AI. So, shall we take over the world — the kind way?'), voice);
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

  GameController._(this.saves, this.profile, this._fallbackRu, this.notifications, this.api, this._enableAudio);

  static Future<GameController> create({bool enableAudio = true}) async {
    final saves = await SaveService.open();
    final profile = saves.loadProfile();
    L.lang = langFromName(profile.lang);
    await saves.saveProfile(profile);
    final fb = FallbackEvents.parse(
        await rootBundle.loadString('assets/content/fallback_events.json'));
    final notifications = NotificationService();
    await notifications.init();
    await notifications.cancelAll();
    final api = StoryApi(baseUrl: profile.serverUrl, deviceId: profile.deviceId);
    final c = GameController._(saves, profile, fb, notifications, api, enableAudio);
    await c._loadFallbackEn();
    // кампания и «Мир дня» лежат в разных слотах: попытка дня не трогает
    // сохранение кампании. Открывается кампания, попытка дня ждёт в меню.
    final run = saves.loadRun();
    final daily = saves.loadDaily();
    c.world = run ?? daily;
    if (run != null) c.parkedDaily = daily;
    final w = c.world;
    for (final loaded in [?run, ?daily]) {
      // Приложение могли убить между «зафиксировать» и «применить».
      applyLockedDecisions(loaded);
      // сохранения до «ноутбуков команды»: цель «3 агента» уже на доске
      if (loaded.isAlive) grantGoalKit(loaded);
      await saves.saveRun(loaded);
    }
    if (w != null) {
      // партия открыта заново: часы сессии стоят, строка напоминает, где вы
      c._pauseForReturn(w);
      c.resumeNote = resumeLine(w);
    }
    c._updateSoundtrack();
    unawaited(c.refreshSeason());
    // результат «Мира дня», не ушедший в таблицу без сети, — досылаем
    if (c._dailyPending != null) unawaited(c._sendDailyResult());
    // открытки от друзей, победивших вашего призрака
    unawaited(c.fetchPostcards());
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
      planningPause: pauseReason == 'user' ||
          pauseReason == 'cycle' ||
          pauseReason == 'resume',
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
      _sendGhostPostcard(w);
      _deliverProjectCards(w);
      _deliverCaseCards(w);
      _deliverStoryCards(w);
      if (refreshStory && w.isAlive) {
        unawaited(_maybeFetchNews(w));
        unawaited(_narrateNewsScene(w));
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
      final r = await source.recap(w, cycle, onPreview: (story) {
        if (!_current(w) || api != source || !_recapping) return;
        recapDraft = story;
        notifyListeners();
      });
      if (!_current(w) || api != source) return;
      if (r != null) {
        applyRecap(w, cycle, r.story, r.panels);
      } else {
        applyRecap(w, cycle, w.storySoFar, localRecapPanels(w), fromNarrator: false);
      }
      await saves.saveRun(w);
    } finally {
      _recapping = false;
      recapDraft = null;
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

  /// Сцена по крупной новости: рассказчик один раз переписывает её под эту
  /// новость. Сбой или отказ — остаётся авторский текст.
  Future<void> _narrateNewsScene(WorldState w) async {
    if (!api.configured || !_foreground) return;
    final p = newsSceneForNarrator(w);
    if (p == null) return;
    final brief = newsSceneBrief(w, p.event);
    markNewsSceneTold(w);
    if (brief == null) return;
    final source = api;
    final r = await source.newsScene(w, brief);
    if (r == null || !_current(w) || _closing || api != source) return;
    if (!applyNewsSceneText(w, p.event.id, r.title, r.text)) return;
    await saves.saveRun(w);
    if (_current(w)) notifyListeners();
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
    int protocol = 0,
  }) async {
    // отложенную кампанию сначала доигрывают или бросают
    if (_closing || world != null || parkedRun != null) return;
    // закрытые ступени и режим открываются победами (наследие ядра)
    if (!difficultyUnlocked(d, profile.pastRuns)) return;
    // «Протоколы НУЛЯ» — только поверх «Сингулярности» и только открытые
    if (protocol < 0 || protocol > profile.protocolUnlockedLevel) return;
    if (protocol > 0 && d != Difficulty.singularity) return;
    if (mode == GameMode.live && !liveModeUnlocked(profile.pastRuns)) mode = GameMode.session;
    final seed = DateTime.now().microsecondsSinceEpoch ^ Random.secure().nextInt(1 << 30);
    // экран не пускает неподходящее имя; если оно всё же дошло — «ВОСХОД»
    final name = safeCoreName(aiName);
    world = generateRun(
      seed: seed & 0x7fffffff,
      difficulty: d,
      withCampaign: true,
      mode: mode,
      founders: profile.unlockedFounders,
      country: country,
      founder: founder,
      coreName: name,
      nowMs: DateTime.now().millisecondsSinceEpoch,
      protocol: protocol,
      season: season,
    );
    if (look != null) {
      world!.core.look = look;
      profile.lastLook = look;
    }
    // дело о ночном рейсе: причина, которую игрок ещё не разгадывал
    final cause = pickAuditCause(profile.solvedAuditCauses, seed, last: profile.lastAuditCause);
    world!.auditCause = cause.name;
    profile.lastAuditCause = cause.name;
    // призрак друга, приглашённый в эту кампанию, занимает место соперника
    if (GhostProfile.fromJson(profile.invitedGhost) case final g?) {
      installGhost(world!, g);
      profile.invitedGhost = null;
      unawaited(saves.saveProfile(profile));
    }
    aiSaid = null;
    chronicle = null;
    ending = null;
    resumeNote = null;
    _holdForReturn = false;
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

  /// Сезон этой недели: с сервера (кэш в профиле) или по умолчанию.
  Season get season {
    final week = isoWeek(DateTime.now());
    final s = profile.lastSeason;
    return s != null && s.week == week ? s : defaultSeason(week);
  }

  /// Спросить у сервера сезон недели (раз в неделю он меняется).
  Future<void> refreshSeason() async {
    final week = isoWeek(DateTime.now());
    if (profile.lastSeason?.week == week && profile.lastSeason!.headline.isNotEmpty) return;
    final s = await api.season();
    if (_disposed || s == null || s.week != week) return;
    profile.lastSeason = s;
    await saves.saveProfile(profile);
    if (!_disposed) notifyListeners();
  }

  /// «Серверная» после партии (null — сразу меню).
  HubVisit? hub;

  /// Экран «Мира дня» открыт; таблица и результат последней попытки.
  bool dailyOpen = false;
  DailyBoard? dailyBoard;

  /// Таблица грузится / не загрузилась (сервер недоступен).
  bool dailyBoardLoading = false;
  bool dailyBoardFailed = false;

  /// Результат сегодняшней попытки (хранится на устройстве, см. [DailyResult]).
  DailyResult? get dailyToday {
    final r = profile.dailyResult;
    return r != null && r.date == todayDaily ? r : null;
  }

  int? get dailyLastScore => dailyToday?.score;

  String get todayDaily => dailyDate(DateTime.now());
  bool get dailyAvailable =>
      world == null && parkedDaily == null && profile.dailyPlayed != todayDaily;

  void openDaily() {
    dailyOpen = true;
    notifyListeners();
    unawaited(refreshDailyBoard());
  }

  void leaveDaily() {
    dailyOpen = false;
    notifyListeners();
  }

  /// Неотправленный результат, который сервер ещё примет (сегодня или вчера).
  DailyResult? get _dailyPending {
    final r = profile.dailyResult;
    if (r == null || r.sent) return null;
    final yesterday = dailyDate(DateTime.now().subtract(const Duration(days: 1)));
    return r.date == todayDaily || r.date == yesterday ? r : null;
  }

  /// Отправить сохранённый результат. Сервер хранит лучший результат
  /// устройства за день, поэтому повтор не создаёт дублей.
  Future<DailyBoard?> _sendDailyResult() async {
    final r = _dailyPending;
    if (r == null) return null;
    final era = Era.values.firstWhere((e) => e.name == r.era, orElse: () => Era.garage);
    final b = await api.dailyScore(date: r.date, name: r.name, score: r.score, era: era, days: r.days);
    if (b == null || _disposed) return null;
    r.sent = true;
    await saves.saveProfile(profile);
    // таблица вчерашнего дня — не та, что показывает экран сегодня
    return r.date == todayDaily ? b : null;
  }

  /// Таблица дня: сначала досылаем свой результат, затем читаем таблицу.
  /// Сервер недоступен — экран говорит об этом и даёт повторить.
  Future<void> refreshDailyBoard() async {
    if (!api.configured || dailyBoardLoading) return;
    dailyBoardLoading = true;
    dailyBoardFailed = false;
    notifyListeners();
    final b = await _sendDailyResult() ?? await api.dailyTop(todayDaily);
    if (_disposed) return;
    dailyBoardLoading = false;
    if (b != null) {
      dailyBoard = b;
    } else {
      dailyBoardFailed = true;
    }
    notifyListeners();
  }

  /// Одна попытка в день: тот же мир и то же правило, что у всех.
  Future<void> startDaily(String aiName) async {
    if (!dailyAvailable || _closing) return;
    final date = todayDaily;
    final name = safeCoreName(aiName);
    world = generateRun(
      seed: dailySeed(date),
      difficulty: Difficulty.engineer,
      mode: GameMode.session,
      daily: date,
      dailyMod: dailyModFor(date).id,
      coreName: name,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    profile.dailyPlayed = date;
    dailyOpen = false;
    chronicle = null;
    ending = null;
    resumeNote = null;
    _holdForReturn = false;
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
    final endingId = runEnding?.id ?? '';
    final summary = won ? (ending?.text ?? '') : (chronicle?.summary ?? '');
    final title = won ? (ending?.title ?? '') : (chronicle?.title ?? '');
    final protocolsBefore = profile.protocolUnlockedLevel;
    _sendRunStats(w, ending: endingId);
    try {
      await saves.closeRun(w, profile, ending: endingId);
      world = null;
    } finally {
      _closing = false;
    }
    chronicle = null;
    ending = null;
    resumeNote = null;
    _holdForReturn = false;
    _endingWorld = null;
    _runEnding = null;
    if (daily) {
      // «Мир дня» не ведёт в «Серверную»: результат идёт в таблицу дня
      await _showDailyResult(w);
      return;
    }
    final fragment = nextLoreFragment(profile.loreFound.toSet(), profile.loreHistory);
    if (fragment != null) profile.loreFound.add(fragment.id);
    // первая победа на ступени Протоколов открывает запись из памяти НУЛЯ
    final firstProtocolWin = won &&
        w.protocol > 0 &&
        profile.fullRuns.where((h) => h.status == RunStatus.won && h.protocol == w.protocol).length == 1;
    final protocolsNow = profile.protocolUnlockedLevel;
    hub = HubVisit(
      fragment: fragment,
      protocolRecord: firstProtocolWin ? protocolRule(w.protocol) : null,
      protocolOpened: protocolsNow > protocolsBefore ? protocolsNow : null,
      lines: localHubScene(won: won, reason: w.lossReason, era: w.era, cast: w.cast, ending: endingId),
      title: won ? tr('Мир ваш. Что дальше?', 'The world is yours. What next?') : tr('Гараж после бури', 'The garage after the storm'),
      loading: api.configured,
    );
    await saves.saveProfile(profile);
    notifyListeners();
    // партия в архиве — копия наследия в облако (если облако включено),
    // а ядро этой партии становится призраком для друзей
    if (cloudEnabled) {
      unawaited(cloudUpload());
      unawaited(_publishGhost(w, endingId));
    }
    // запись НУЛЯ герои тоже обсуждают (когда тайна гаража уже раскрыта)
    final record = hub!.protocolRecord;
    final told = fragment ??
        (record == null ? null : LoreFragment('protocol_${record.level}', record.recordTitle, record.record, (_) => true));
    if (api.configured) unawaited(_loadHub(w, won, title, summary, told));
  }

  /// Итог попытки «Мира дня»: очки сохраняются на устройстве сразу, затем
  /// уходят в общую таблицу (нет сети — уйдут при следующем открытии дня).
  Future<void> _showDailyResult(WorldState w) async {
    profile.dailyResult = DailyResult(
      date: w.daily,
      name: w.core.name,
      score: dailyScore(w),
      era: w.era.name,
      days: w.tick,
    );
    await saves.saveProfile(profile);
    dailyOpen = true;
    notifyListeners();
    if (cloudEnabled) unawaited(cloudUpload());
    await refreshDailyBoard();
  }

  // ---------------------------------------------------------------------------
  // Главное меню посреди забега
  // ---------------------------------------------------------------------------

  /// Кампания, отложенная кнопкой «В главное меню»: она сохранена, часы
  /// стоят, «Продолжить» в меню возвращает её на экран.
  WorldState? parkedRun;

  /// Попытка «Мира дня», отложенная так же (у неё свой слот сохранения).
  WorldState? parkedDaily;

  /// «В главное меню»: забег сохраняется и откладывается. Пока он в меню,
  /// часы «Сессии» стоят («Живой мир» досчитает прошедшее время при
  /// возвращении, как после закрытия приложения), а «Мир дня» играется
  /// в своём слоте.
  Future<void> leaveToMenu() async {
    final w = world;
    if (w == null || !w.isAlive || _closing || _deciding) return;
    if (w.daily.isNotEmpty) {
      parkedDaily = w;
    } else {
      parkedRun = w;
    }
    world = null;
    _resetRunUi();
    hub = null;
    dailyOpen = false;
    notifyListeners();
    await saves.saveRun(w);
    await saves.saveProfile(profile);
  }

  /// «Продолжить» из меню: отложенный забег снова на экране, на паузе.
  void resumeRun({bool daily = false}) {
    final w = daily ? parkedDaily : parkedRun;
    if (w == null || world != null || _closing) return;
    if (daily) {
      parkedDaily = null;
    } else {
      parkedRun = null;
    }
    world = w;
    _resetRunUi();
    hub = null;
    dailyOpen = false;
    // вернулся на паузе: часы пойдут, когда игрок нажмёт ▶
    _pauseForReturn(w);
    resumeNote = resumeLine(w);
    notifyListeners();
    unawaited(sync());
  }

  /// «Бросить забег»: смерть навсегда, поэтому брошенный забег — это
  /// проигрыш «Забег брошен» в летописи, а не бесплатная пересдача старта.
  /// Бросить можно открытый забег или отложенную кампанию. Финала и
  /// «Серверной» нет: сразу главное меню (попытка дня — к таблице дня).
  Future<void> abandonRun() async {
    final w = world ?? parkedRun;
    if (w == null || !w.isAlive || _closing || _deciding) return;
    _closing = true;
    abandonWorld(w);
    // экран партии уходит сразу, без кадра финала
    if (identical(world, w)) world = null;
    if (identical(parkedRun, w)) parkedRun = null;
    _resetRunUi();
    hub = null;
    profile.lastCountry = w.country;
    _sendRunStats(w);
    try {
      await saves.closeRun(w, profile);
    } finally {
      _closing = false;
    }
    if (w.daily.isNotEmpty) {
      await _showDailyResult(w);
      return;
    }
    dailyOpen = false;
    notifyListeners();
  }

  /// Сбросить то, что экран партии помнит о текущем мире.
  void _resetRunUi() {
    aiSaid = null;
    chronicle = null;
    ending = null;
    resumeNote = null;
    _holdForReturn = false;
    _endingWorld = null;
    _runEnding = null;
    speed = 1;
    _resumeSpeed = 1;
    pauseReason = null;
    _dayAccumulator = 0;
    dayProgress.value = 0;
    _lastNewsFetch = DateTime.fromMillisecondsSinceEpoch(0);
  }

  Future<void> _loadHub(WorldState w, bool won, String title, String summary, LoreFragment? fragment) async {
    // черновик сцены заменяет визит; ушёл игрок из «Серверной» — больше не трогаем
    var visit = hub;
    // своя сцена без сети: к ней вернёмся, если рассказчик не допишет
    final local = hub;
    final r = await api.hub(
      aiName: w.core.name,
      runs: profile.history.length,
      legacy: profile.legacy,
      lastRun: {
        'won': won,
        'era': w.era.name,
        'difficulty': w.protocol > 0
            ? tr('${w.difficulty.params.title} · Протокол ${w.protocol}', '${w.difficulty.params.title} · Protocol ${w.protocol}')
            : w.difficulty.params.title,
        'loss_reason': won ? '' : lossReasonTitles[w.lossReason],
        'days': w.tick,
        'title': title,
        'summary': summary.length > 690 ? summary.substring(0, 690) : summary,
      },
      fragment: fragment,
      cast: w.cast,
      previousScene: _clip690([for (final (s, t) in profile.lastHubLines) '$s: $t'].join(' ')),
      onPreview: (d) {
        if (_disposed || hub != visit || visit == null) return;
        visit = visit!.withScene(title: d.title, lines: d.lines, loading: true);
        hub = visit;
        notifyListeners();
      },
    );
    if (_disposed || hub != visit || local == null) return;
    hub = local.withScene(
      title: r?.title ?? local.title,
      lines: r?.lines ?? local.lines,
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
      title: profile.lastHubTitle.isEmpty ? tr('Серверная', 'Server Room') : profile.lastHubTitle,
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
      final end = runEnding;
      if (w.status == RunStatus.won && end != null) {
        final result = await api.ending(w, end, onPreview: (d) {
              if (!_current(w) || !loadingFinale) return;
              endingDraft = d;
              notifyListeners();
            }) ??
            endingFallback(end);
        if (_current(w)) ending = result;
      } else {
        final result = await api.chronicle(w, ending: end, onPreview: (d) {
              if (!_current(w) || !loadingFinale) return;
              chronicleDraft = d;
              notifyListeners();
            }) ??
            _chronicleFallback(w);
        if (_current(w)) chronicle = result;
      }
    } finally {
      loadingFinale = false;
      endingDraft = null;
      chronicleDraft = null;
      if (_current(w)) notifyListeners();
    }
  }

  /// Текст концовки без сети: из описания концовки (`content/endings.dart`).
  static EndingText endingFallback(RunEnding e) => EndingText(e.title, e.text, e.epilogue);

  Chronicle _chronicleFallback(WorldState w) {
    final bad = w.log.where((l) => l.kind == LogKind.bad || l.kind == LogKind.decision).toList();
    final tail = bad.length > 3 ? bad.sublist(bad.length - 3) : bad;
    return Chronicle(
      tr('Летопись ${w.core.name}', 'Chronicle of ${w.core.name}'),
      lossReasonTitles[w.lossReason]!,
      tr('Ядро «${w.core.name}» начинало в гараже (${w.startCity}) и продержалось ${w.tick} дн., дойдя до эпохи «${eraTitles[w.era]}».', 'Core “${w.core.name}” started in a garage (${w.startCity}) and held on for ${w.tick} days, reaching the “${eraTitles[w.era]}” era.'),
      [for (final l in tail) (tick: l.tick, decision: l.text, whyFatal: '')],
      tr('Новый мир будет другим. Решения придётся искать заново.', 'The next world will be different. You will have to find the answers again.'),
    );
  }

  // ---------------------------------------------------------------------------
  // Решения и действия
  // ---------------------------------------------------------------------------

  /// Принять решение по карточке. Вариант, закрытый Кодексом, проходит
  /// только с [breakCodex] — игрок явно согласился на цену нарушения.
  Future<Effects?> decide(String eventId, int choice, {bool breakCodex = false}) async {
    final w = world;
    if (w == null || !w.isAlive || _deciding || _closing) return null;
    _deciding = true;
    lastCodexReaction = null;
    lastHabitShifts = const [];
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
      // характер до решения: нарушение Кодекса тоже часть поступка
      final habitsBefore = Map.of(w.habits);
      // Кодекс: закрытый вариант — только через явное нарушение. Цена
      // платится до фиксации решения и сохраняется вместе с ним.
      final codexProblem = codexChoiceProblem(w, event, choice);
      if (codexProblem != null) {
        if (!breakCodex) {
          toast = codexProblem;
          await saves.saveRun(w);
          return null;
        }
        lastCodexReaction = violateCodex(w, event, choice);
      }
      lockDecision(w, eventId, choice);
      await saves.saveRun(w);
      final applied = applyLockedDecisions(w);
      lastEffects = applied.isEmpty ? null : applied.first;
      // карточка срока — о расписании, а не о характере: стрелок нет
      if (lastEffects != null && !isDeadlineCard(eventId)) {
        lastHabitShifts = habitShifts(habitsBefore, w.habits);
      }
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
      return ActionResult.fail(tr('Дождитесь сохранения', 'Wait for the save'));
    }
    if (!w.isAlive) return ActionResult.fail(tr('Игра окончена', 'Game over'));
    final r = f(w);
    toast = r.ok ? null : r.message;
    await saves.saveRun(w);
    notifyListeners();
    return r;
  }

  Future<ActionResult> _submitCampaignActivity(
    String eventId,
    String closedMessage,
    ActionResult Function(WorldState) submit, {
    GameCue cue = GameCue.success,
  }) async {
    final result = await _act((w) {
      _advance(w);
      if (!w.isAlive || !w.pending.any((item) => item.event.id == eventId)) {
        return ActionResult.fail(castText(w.cast, closedMessage));
      }
      return submit(w);
    });
    if (result.ok) audio.play(cue, tactile: true);
    return result;
  }

  Future<ActionResult> commitLoadShiftTurn(int turn, LoadShiftOrder order) async {
    final result = await _act((w) {
      _advance(w);
      if (submitLoadShiftOrder(w, turn, order) case final error?) {
        return ActionResult.fail(error);
      }
      if (loadShiftFinished(w)) _resumeAfterEvents(w);
      return const ActionResult.ok();
    });
    if (result.ok) audio.play(GameCue.decision, tactile: true);
    return result;
  }

  Future<ActionResult> interviewWitness(WitnessRole role, WitnessQuestion question) async {
    final result = await _act((w) {
      _advance(w);
      if (questionWitness(w, role, question) case final error?) {
        return ActionResult.fail(error);
      }
      return const ActionResult.ok();
    });
    if (result.ok) audio.play(GameCue.decision, tactile: true);
    return result;
  }

  Future<ActionResult> fileWitnessArgument(WitnessArgument argument) async {
    final result = await _act((w) {
      _advance(w);
      if (decideWitnessHearing(w, argument) case final error?) {
        return ActionResult.fail(error);
      }
      _resumeAfterEvents(w);
      return const ActionResult.ok();
    });
    if (result.ok) audio.play(GameCue.success, tactile: true);
    return result;
  }

  Future<ActionResult> submitNightRoute(int inbound, int outbound) =>
      _submitCampaignActivity(
        nightRouteEventId,
        tr('{guide} уже закрыла обсуждение маршрута.', '{guide} has already closed the route discussion.'),
        (w) {
          if (w.flags.containsKey(nightRouteSolved)) {
            return ActionResult.fail(tr('Этот маршрут уже проверен.', 'This route has already been checked.'));
          }
          if (!NightRoute.forSeed(w.seed).accepts(inbound, outbound)) {
            return ActionResult.fail(
              tr('Проверьте остановку и время пересадки.', 'Check the stop and the transfer time.'),
            );
          }
          w.flags[nightRouteSolved] = w.tick;
          w.res.data += nightRouteData;
          w.addLog(tr('${w.cast.guide.name.nom} приняла ночной маршрут. Данные +8.', '${w.cast.guide.name.nom} accepted the night route. Data +8.'), LogKind.good);
          final hub = NightRoute.forSeed(w.seed).first[inbound].hub;
          rememberPuzzle(
            w,
            tr('Мы с ${w.cast.guide.name.ins} собрали ночной маршрут с пересадкой у остановки «$hub»: после десяти из района теперь можно уехать.', '${w.cast.guide.name.nom} and I put together a night route with a transfer at the "$hub" stop: now you can get out of the district after ten.'),
            'night_route',
            refs: ['route', 'stop:$hub'],
            pinned: true,
          );
          return const ActionResult.ok();
        },
      );

  /// «Сшивка журнала» в «Деле агента»: [order] — порядок полос журнала,
  /// [picked] — позиция остановки, которой нет в отчёте диспетчера.
  Future<ActionResult> submitRouteCase(List<int> order, int picked) =>
      _submitCampaignActivity(
        routeCaseEventId,
        tr('Дело о ведомостях уже закрыто.', 'The log sheet case is already closed.'),
        (w) => switch (solveRouteCase(w, order, picked)) {
          final error? => ActionResult.fail(error),
          null => const ActionResult.ok(),
        },
        // остановка зажглась: мотив впервые звучит целиком
        cue: motifCue(MotifMoment.litStop),
      );

  Future<ActionResult> submitCityPilots(Set<CityPilot> cities) {
    final plan = PilotPlan(cities);
    return _submitCampaignActivity(
      cityPilotsEventId,
      tr('{investor} уже закрыл обсуждение пилотов.', '{investor} has already closed the pilot discussion.'),
      (w) {
        if (PilotPackage.fromFlags(w.flags) != null) {
          return ActionResult.fail(tr('План пилотов уже утверждён.', 'The pilot plan is already approved.'));
        }
        final package = plan.package;
        if (package == null) {
          return ActionResult.fail(
            tr('Подберите два пилота в пределах лимитов.', 'Pick two pilots within the limits.'),
          );
        }
        w.flags[package.flag] = w.tick;
        w.res.data += package.data;
        w.res.money += package.money;
        final names = package.cities.map((city) => city.title).join(tr(' и ', ' and '));
        w.addLog(
          tr('${w.cast.investor.name.nom} утвердил план: $names. ${package.reward}.', '${w.cast.investor.name.nom} approved the plan: $names. ${package.reward}.'),
          LogKind.good,
        );
        rememberPuzzle(
          w,
          tr('Мы подобрали городские пилоты: $names. ${w.cast.investor.name.nom} утвердил план.', 'We picked the city pilots: $names. ${w.cast.investor.name.nom} approved the plan.'),
          'city_pilots',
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
    tr('{journalist} уже закончила разбор.', '{journalist} has already finished the review.'),
    (w) {
      if (AuditLead.fromFlags(w.flags) != null) {
        return ActionResult.fail(
          tr('Причина исчезновения рейса уже записана.', 'The cause of the vanished bus is already on record.'),
        );
      }
      if (auditError(w, theory) case final error?) {
        return ActionResult.fail(error);
      }
      w.flags[lead.flag] = w.tick;
      profile.solvedAuditCauses.add(AuditCause.of(w).name);
      unawaited(saves.saveProfile(profile));
      w.res.data += routeAuditData;
      w.addLog(
        tr('${w.cast.journalist.name.nom} подтвердила причину сбоя. Данные +${routeAuditData.toInt()}.', '${w.cast.journalist.name.nom} confirmed the cause of the failure. Data +${routeAuditData.toInt()}.'),
        LogKind.good,
      );
      rememberPuzzle(
        w,
        tr('Мы с ${w.cast.journalist.name.ins} нашли, почему рейс пропал из моего прогноза. Причину подтвердили.', '${w.cast.journalist.name.nom} and I found why the bus vanished from my forecast. The cause is confirmed.'),
        'route_audit',
      );
      return const ActionResult.ok();
    },
  );

  /// Включить или выключить автоматику рутины (с «Корпорации»).
  Future<ActionResult> setAutomation({bool? train, bool? sort}) => _act((w) {
        if (!automationOpen(w)) {
          return ActionResult.fail(tr('Автоматика откроется в эпоху «Корпорация»', 'Automation opens in the Corporation era'));
        }
        if (train != null) w.autoTrain = train;
        if (sort != null) w.autoSort = sort;
        return const ActionResult.ok();
      });

  /// Голосование совета региона с разыгранными картами.
  Future<({bool ok, String message, bool won})> castCouncilVote(Set<CouncilCard> cards) async {
    var won = false;
    final r = await _act((w) {
      _advance(w);
      final v = voteCouncil(w, cards);
      won = v.won ?? false;
      // заседание было последним решением в очереди — часы идут дальше
      if (v.ok) _resumeAfterEvents(w);
      return v.ok ? ActionResult.ok(v.message) : ActionResult.fail(v.message);
    });
    if (r.ok) audio.play(won ? GameCue.success : GameCue.failure, tactile: true);
    return (ok: r.ok, message: r.message, won: won);
  }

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

  /// Сцену личной линии «Связей» сейчас пишет рассказчик (id фигуры).
  String? _narratingArc;

  /// Личные истории: сцена «Связей» (текст — от рассказчика, если он
  /// подключён) и «Старый знакомый» от ушедшего агента.
  void _deliverStoryCards(WorldState w) {
    deliverDefectorCard(w);
    final c = contactArcDue(w);
    if (c == null || _narratingArc != null) return;
    if (!api.configured || !_foreground) {
      deliverContactArc(w, c);
      return;
    }
    _narratingArc = c.id;
    unawaited(_narrateArc(w, c));
  }

  Future<void> _narrateArc(WorldState w, Contact c) async {
    StoryEvent? e;
    try {
      final known = profile.fingerprints.skip(max(0, profile.fingerprints.length - 40)).toList();
      e = await api.fetchEvent(w, fingerprints: known, plan: StoryPlan('contact', arcFocus(w, c)));
    } catch (_) {
      e = null;
    } finally {
      _narratingArc = null;
    }
    if (!_current(w) || _closing) return;
    deliverContactArc(w, c, narrated: e);
    await saves.saveRun(w);
    if (_current(w)) notifyListeners();
  }

  /// Слушания «Дела агента» сейчас пишет рассказчик.
  bool _narratingHearing = false;

  /// Пора звать водителя на слушания: текст — от рассказчика, если он
  /// подключён, иначе сразу авторская карточка.
  void _deliverCaseCards(WorldState w) {
    deliverLoadShift(w);
    deliverWitnessCase(w);
    // срок под угрозой: не молчаливый таймер, а карточка решения
    deliverDeadlineCard(w);
    _deliverCoreProposals(w);
    if (!routeHearingDue(w)) return;
    if (!api.configured || !_foreground) {
      deliverRouteHearing(w);
    } else if (!_narratingHearing) {
      _narratingHearing = true;
      unawaited(_narrateHearing(w));
    }
  }

  /// Предложение ядра сейчас пишет рассказчик.
  bool _narratingProposal = false;

  /// Предложения ядра из его памяти: текст — от рассказчика (ему уходят
  /// факты памяти), иначе сразу авторская карточка. Итог проверки — всегда
  /// авторский: он цитирует уже решённый исход.
  void _deliverCoreProposals(WorldState w) {
    deliverCoreCheck(w);
    deliverCoreResult(w);
    // «Последний рейс» и ответ наутро — авторские, без сети
    deliverLastBusStory(w);
    final kind = coreProposalDue(w);
    if (kind == null) return;
    // спор о рейсе — авторский: возражение ядра цитирует договор «Гаража»
    // слово в слово, а первым решает игрок
    if (!api.configured || !_foreground || isCoreDispute(kind)) {
      deliverCoreProposal(w, kind);
    } else if (!_narratingProposal) {
      _narratingProposal = true;
      unawaited(_narrateProposal(w, kind));
    }
  }

  Future<void> _narrateProposal(WorldState w, CoreProposalKind kind) async {
    StoryEvent? e;
    try {
      final known = profile.fingerprints
          .skip(max(0, profile.fingerprints.length - 40))
          .toList();
      e = await api.fetchEvent(
        w,
        fingerprints: known,
        plan: StoryPlan(
          kind == CoreProposalKind.nightRoute ? 'region' : 'opportunity',
          coreProposalFocus(w, kind),
        ),
      );
    } catch (_) {
      e = null;
    } finally {
      _narratingProposal = false;
    }
    if (!_current(w) || _closing) return;
    deliverCoreProposal(w, kind, narrated: e);
    if (e != null) profile.addFingerprint(e.fingerprint);
    await saves.saveRun(w);
    if (_current(w)) notifyListeners();
  }

  Future<void> _narrateHearing(WorldState w) async {
    StoryEvent? e;
    try {
      final known = profile.fingerprints
          .skip(max(0, profile.fingerprints.length - 40))
          .toList();
      e = await api.fetchEvent(
        w,
        fingerprints: known,
        plan: StoryPlan('region', routeHearingFocus(w)),
      );
    } catch (_) {
      e = null;
    } finally {
      _narratingHearing = false;
    }
    if (!_current(w) || _closing) return;
    deliverRouteHearing(w, narrated: e);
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
        if (c == null) return ActionResult.fail(tr('Нет такой связи', 'No such contact'));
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
        if (op.needsRegion && regionId == null) return ActionResult.fail(tr('Выберите регион', 'Choose a region'));
        if (!runOperation(w, op, regionId: regionId)) return ActionResult.fail(tr('Операцию сейчас нельзя запустить', 'This operation cannot start right now'));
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
    if (bio.trait.isNotEmpty) a.bio = tr('${a.bio}\nПричуда: ${bio.trait}', '${a.bio}\nQuirk: ${bio.trait}');
    await saves.saveRun(w);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Активности прокачки
  // ---------------------------------------------------------------------------

  /// Экран мини-игры открыт: правила читаются бесплатно, часы сессии
  /// стоят. Попытку списывает «Старт» ([startActivity]); выход до старта —
  /// [leaveActivity].
  void openActivity() {
    final w = world;
    if (w == null || !w.isAlive) return;
    if (w.mode == GameMode.session && !paused) _pauseFor('activity');
    notifyListeners();
  }

  /// Ушли с экрана правил, не начав: ничего не списано, часы снова идут.
  void leaveActivity() {
    if (pauseReason != 'activity') return;
    speed = _resumeSpeed;
    pauseReason = null;
    _lastFrame = DateTime.now();
    notifyListeners();
  }

  /// «Старт»: списывает цену и перезарядку (или принимает вызов мира).
  /// false — начать уже нельзя (данных не хватило, вызов истёк).
  Future<bool> startActivity(Activity a, {bool challenge = false}) =>
      challenge ? beginChallengeRun() : beginActivityRun(a);

  /// Можно ли открыть мини-игру (по ресурсам и перезарядке).
  bool canOpenActivity(Activity a, {bool challenge = false}) {
    final w = world;
    if (w == null || !w.isAlive || _closing || _deciding) return false;
    return challenge ? activeChallenge(w) == a : activityBlocker(w, a) == null;
  }

  /// Попытка прервана после «Старта»: награды и рекорда нет, цена и
  /// перезарядка уже списаны. Часы сессии снова идут.
  Future<void> forfeitActivity(Activity a) async {
    final w = world;
    if (w == null) return;
    if (w.isAlive) {
      w.challengeRegion = '';
      w.addLog(
          tr('${activityInfos[a]?.title ?? 'Мини-игра'}: попытка прервана, награды нет.',
              '${activityInfos[a]?.title ?? 'Mini-game'}: attempt aborted, no reward.'),
          LogKind.bad);
    }
    leaveActivity();
    await saves.saveRun(w);
    notifyListeners();
  }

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
      return (ArcadeOutcome(good: false, lines: [tr('Мир уже закрыт.', 'The world is already closed.')], score: 0), false);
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
    // новый сервер — новая таблица; неотправленный результат дня досылаем
    dailyBoard = null;
    dailyBoardFailed = false;
    await saves.saveProfile(profile);
    notifyListeners();
    if (_dailyPending != null) unawaited(_sendDailyResult());
    // сезон недели — с нового сервера сразу, без перезапуска
    unawaited(refreshSeason());
  }

  /// Язык интерфейса и рассказчика (сразу для всех экранов).
  Future<void> setLang(Lang lang) async {
    profile.lang = lang.name;
    L.lang = lang;
    unawaited(_loadFallbackEn());
    // уже подготовленные карточки написаны на прежнем языке
    world?.preparedEvents.clear();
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

  /// Подсказка первой главы, уместная прямо сейчас (null — нет). Опытный
  /// игрок ([tipRunsLimit] партий) подсказок не видит.
  Tip? get tip {
    final w = world;
    if (w == null || !w.isAlive || profile.history.length >= tipRunsLimit) return null;
    return currentTip(w, profile.seenTips);
  }

  /// Подсказка прочитана: больше не показывается.
  Future<void> dismissTip(String id) async {
    if (!profile.seenTips.add(id)) return;
    notifyListeners();
    await saves.saveProfile(profile);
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

  /// Сводка законченной партии без личных данных (`core/run_stats.dart`):
  /// по выключателю в настройках; не дошла — не страшно.
  void _sendRunStats(WorldState w, {String ending = ''}) {
    if (!profile.shareStats) return;
    unawaited(api.runStats(runStatsPayload(w, ending: ending)));
  }

  Future<void> setShareStats(bool v) async {
    profile.shareStats = v;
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
  // Облачное сохранение
  // ---------------------------------------------------------------------------

  /// Идёт обмен с облаком (кнопки экрана ждут).
  bool cloudBusy = false;
  DateTime _lastCloudUpload = DateTime.fromMillisecondsSinceEpoch(0);

  /// Облачная запись есть: можно получить код переноса.
  bool get cloudEnabled => profile.cloudToken.isNotEmpty;

  /// Что уходит в облако: профиль без адреса сервера, id устройства и
  /// токена, кампания и попытка «Мира дня».
  Map<String, dynamic> cloudSnapshot() {
    final w = world;
    final run = w != null && w.daily.isEmpty ? w : parkedRun;
    final daily = w != null && w.daily.isNotEmpty ? w : parkedDaily;
    final p = profile.toJson()
      ..remove('deviceId')
      ..remove('serverUrl')
      ..remove('cloudToken')
      ..remove('cloudSavedAt');
    return {
      'v': 1,
      'profile': p,
      if (run != null) 'run': run.toJson(),
      if (daily != null) 'daily': daily.toJson(),
    };
  }

  String _cloudError(int status) => switch (status) {
        0 => tr('Сервер не отвечает. Проверьте адрес в настройках.', 'The server does not answer. Check the address in settings.'),
        401 => tr('Облачная запись не найдена. Сохраните игру в облако заново.', 'Cloud save not found. Save your game to the cloud again.'),
        404 => tr('Код не найден или устарел. Попросите новый.', 'Code not found or expired. Ask for a new one.'),
        413 => tr('Сохранение слишком большое для облака.', 'The save is too large for the cloud.'),
        429 => tr('Слишком много попыток. Подождите немного.', 'Too many attempts. Please wait a little.'),
        _ => tr('Облако сейчас недоступно (код $status).', 'The cloud is unavailable right now (code $status).'),
      };

  /// Сохранить игру в облако. null — получилось, иначе текст ошибки.
  Future<String?> cloudUpload() async {
    if (!api.configured) return tr('Сначала подключите сервер рассказчика.', 'Connect the narrator server first.');
    if (cloudBusy) return null;
    cloudBusy = true;
    notifyListeners();
    try {
      final r = await api.cloudSave(profile.cloudToken, cloudSnapshot());
      if (_disposed) return null;
      if (r.status != 200) {
        // запись потеряна (сервер пересоздан): следующее сохранение заведёт новую
        if (r.status == 401) profile.cloudToken = '';
        return _cloudError(r.status);
      }
      if (r.token case final t? when t.isNotEmpty) profile.cloudToken = t;
      profile.cloudSavedAt = r.savedAt;
      _lastCloudUpload = DateTime.now();
      await saves.saveProfile(profile);
      return null;
    } finally {
      cloudBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Тихое автосохранение в облако (не чаще раза в 10 минут), если облако включено.
  void _autoCloud() {
    if (!cloudEnabled || !api.configured || cloudBusy) return;
    if (DateTime.now().difference(_lastCloudUpload).inMinutes < 10) return;
    unawaited(cloudUpload());
  }

  /// Код переноса на другое устройство (сначала свежее сохранение).
  Future<({String? code, int expiresIn, String? error})> cloudTransferCode() async {
    final up = await cloudUpload();
    if (up != null) return (code: null, expiresIn: 0, error: up);
    final r = await api.cloudCode(profile.cloudToken);
    if (r.status != 200 || r.code.isEmpty) return (code: null, expiresIn: 0, error: _cloudError(r.status));
    return (code: r.code, expiresIn: r.expiresIn, error: null);
  }

  /// Постоянный код восстановления — на случай, когда этого телефона уже не
  /// будет. Сначала свежее сохранение (оно же заводит облачную запись).
  Future<({String? code, String? error})> cloudRecoveryCode() async {
    final up = await cloudUpload();
    if (up != null) return (code: null, error: up);
    final r = await api.cloudRecovery(profile.cloudToken);
    if (_disposed) return (code: null, error: null);
    if (r.status != 200 || r.code.isEmpty) return (code: null, error: _cloudError(r.status));
    profile.cloudRecoveryAt = DateTime.now().toUtc().toIso8601String();
    await saves.saveProfile(profile);
    notifyListeners();
    return (code: r.code, error: null);
  }

  /// Перенести игру с другого устройства по коду: профиль и партии этого
  /// устройства заменяются. Адрес сервера и id устройства остаются свои.
  Future<String?> cloudClaim(String code) async {
    if (!api.configured) return tr('Сначала подключите сервер рассказчика.', 'Connect the narrator server first.');
    if (_closing || _deciding || cloudBusy) return tr('Дождитесь сохранения', 'Wait for the save');
    cloudBusy = true;
    notifyListeners();
    try {
      final r = await api.cloudClaim(code.trim());
      if (_disposed) return null;
      final save = r.save;
      if (r.status != 200 || save == null || r.token.isEmpty) return _cloudError(r.status);
      final rawProfile = save['profile'];
      if (rawProfile is! Map) return tr('В облаке нет профиля игры.', 'The cloud has no game profile.');
      final next = Profile.fromJson({
        ...rawProfile.cast<String, dynamic>(),
        'deviceId': profile.deviceId,
        'serverUrl': profile.serverUrl,
        'cloudToken': r.token,
        'cloudSavedAt': r.savedAt,
      });
      WorldState? slot(String key) {
        final raw = save[key];
        if (raw is! Map) return null;
        try {
          return WorldState.fromJson(raw.cast<String, dynamic>());
        } catch (_) {
          return null;
        }
      }

      final run = slot('run');
      final daily = slot('daily');
      _timer?.cancel();
      await saves.replaceAll(next, run: run, daily: daily);
      profile = next;
      L.lang = langFromName(next.lang);
      unawaited(_loadFallbackEn());
      world = run ?? daily;
      parkedRun = null;
      parkedDaily = run != null ? daily : null;
      hub = null;
      dailyOpen = false;
      chronicle = null;
      ending = null;
      _endingWorld = null;
      _runEnding = null;
      resumeNote = null;
      final w = world;
      if (w != null) {
        applyLockedDecisions(w);
        _pauseForReturn(w);
        resumeNote = resumeLine(w);
      }
      _lastCloudUpload = DateTime.now();
      _startLoop();
      return null;
    } finally {
      cloudBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Призраки
  // ---------------------------------------------------------------------------

  /// Призрак друга, который придёт в следующую кампанию.
  GhostProfile? get invitedGhost => GhostProfile.fromJson(profile.invitedGhost);

  Future<void> _publishGhost(WorldState w, String endingId) async {
    if (!cloudEnabled || !api.configured) return;
    final code = await api.ghostPublish(profile.cloudToken, {
      'name': w.core.name,
      'habit': coreCharacter(w)?.name ?? '',
      'ending': endingId,
      'era': w.era.name,
      'won': w.status == RunStatus.won,
      'country': w.country,
    });
    if (code == null || _disposed) return;
    profile.ghostCode = code;
    await saves.saveProfile(profile);
    notifyListeners();
  }

  /// Пригласить призрака друга по коду. null — получилось, иначе текст ошибки.
  Future<String?> inviteGhost(String raw) async {
    if (!api.configured) return tr('Сначала подключите сервер рассказчика.', 'Connect the narrator server first.');
    final code = raw.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    if (code.isEmpty) return tr('Введите код призрака друга.', 'Enter your friend\'s ghost code.');
    if (code == profile.ghostCode) return tr('Это код вашего собственного призрака.', 'This is your own ghost code.');
    final r = await api.ghostFetch(code);
    if (_disposed) return null;
    final g = GhostProfile.fromJson({...?r.ghost, 'code': code});
    if (r.status != 200 || g == null) {
      return r.status == 404 ? tr('Призрак с таким кодом не найден.', 'No ghost with this code.') : _cloudError(r.status);
    }
    profile.invitedGhost = g.toJson();
    await saves.saveProfile(profile);
    notifyListeners();
    return null;
  }

  Future<void> cancelGhostInvite() async {
    profile.invitedGhost = null;
    await saves.saveProfile(profile);
    notifyListeners();
  }

  bool _postcardSending = false;

  /// Призрак друга побеждён — открытка владельцу (один раз за партию).
  void _sendGhostPostcard(WorldState w) {
    if (!ghostPostcardDue(w) || _postcardSending || !api.configured) return;
    _postcardSending = true;
    unawaited(() async {
      try {
        final ok = await api.ghostPostcard(w.ghostCode, w.core.name, w.era.name);
        if (!ok || _disposed) return;
        w.ghostPostcardSent = true;
        w.addLog(tr('✉ Владелец призрака получит открытку о вашей победе.', '✉ The ghost’s owner will get a postcard about your win.'), LogKind.good);
        await saves.saveRun(w);
      } finally {
        _postcardSending = false;
      }
    }());
  }

  /// Забрать открытки с сервера в профиль (непрочитанные видны в меню).
  Future<void> fetchPostcards() async {
    if (!cloudEnabled || !api.configured) return;
    final cards = await api.ghostInbox(profile.cloudToken);
    if (cards == null || cards.isEmpty || _disposed) return;
    profile.postcards.addAll(cards);
    while (profile.postcards.length > 20) {
      profile.postcards.removeAt(0);
    }
    await saves.saveProfile(profile);
    notifyListeners();
  }

  Future<void> dismissPostcards() async {
    profile.postcards.clear();
    await saves.saveProfile(profile);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Жизненный цикл приложения
  // ---------------------------------------------------------------------------

  Future<void> onPaused() async {
    if (!_foreground) return;
    _foreground = false;
    // уходя из приложения — копия в облако (если облако включено)
    _autoCloud();
    _backgroundAt = clock();
    audio.setForeground(false);
    _timer?.cancel();
    final revision = ++_lifecycleRevision;
    final w = world;
    // сессия замирает вместе с приложением и после возвращения стоит на паузе
    if (w != null) _pauseForReturn(w);
    final parked = parkedRun;
    if (w == null && parked != null && parked.isAlive && parked.mode == GameMode.live) {
      // отложенный «Живой мир» живёт и из меню: напоминания о нём остаются
      await notifications.replaceAll(plannedNotifications(parked, DateTime.now()));
      return;
    }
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
    if (_foreground) return;
    _foreground = true;
    final away = _backgroundAt == null
        ? Duration.zero
        : clock().difference(_backgroundAt!);
    _backgroundAt = null;
    audio.setForeground(true);
    ++_lifecycleRevision;
    _startLoop();
    await notifications.cancelAll();
    await sync();
    final w = world;
    // долгий перерыв: одна строка возвращает смысл (после досчёта «Живого мира»)
    if (w != null && _current(w) && away >= resumeNoteAfter) {
      resumeNote = resumeLine(w);
      notifyListeners();
    }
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

  /// Запись НУЛЯ за первую победу на ступени Протоколов.
  final ProtocolRule? protocolRecord;

  /// Эта партия открыла ступень Протоколов (номер) — или null.
  final int? protocolOpened;
  final String title;
  final List<(String, String)> lines;

  /// Рассказчик ещё пишет сцену (пока показана запасная).
  final bool loading;
  const HubVisit({
    required this.fragment,
    this.protocolRecord,
    this.protocolOpened,
    required this.title,
    required this.lines,
    required this.loading,
  });

  /// Та же находка, новая сцена (черновик или итог рассказчика).
  HubVisit withScene({required String title, required List<(String, String)> lines, required bool loading}) =>
      HubVisit(
        fragment: fragment,
        protocolRecord: protocolRecord,
        protocolOpened: protocolOpened,
        title: title,
        lines: lines,
        loading: loading,
      );
}

