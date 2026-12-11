import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/content/endings.dart';
import '../core/content/legacy.dart';
import '../core/content/lore.dart';
import '../core/content/world_content.dart';
import '../core/difficulty.dart';
import '../core/models.dart';
import '../core/sim/schedule.dart';
import '../core/content/protocols.dart';
import '../core/content/seasons.dart';

/// Запись в архиве забегов профиля.
class RunRecord {
  final int seed;
  final Difficulty difficulty;
  final RunStatus status;
  final LossReason reason;
  final Era era;
  final int ticks;
  final String ending;
  final int finishedAtMs;

  /// Очки наследия, заработанные в этой партии.
  final int legacy;

  /// Партия «Мира дня»: не открывает сложности и тайну.
  final bool daily;

  /// Ступень «Протоколов НУЛЯ» (0 — обычная партия).
  final int protocol;

  const RunRecord({
    required this.seed,
    required this.difficulty,
    required this.status,
    required this.reason,
    required this.era,
    required this.ticks,
    required this.ending,
    required this.finishedAtMs,
    this.legacy = 0,
    this.daily = false,
    this.protocol = 0,
  });

  Map<String, dynamic> toJson() => {
        'seed': seed,
        'difficulty': difficulty.name,
        'status': status.name,
        'reason': reason.name,
        'era': era.name,
        'ticks': ticks,
        'ending': ending,
        'at': finishedAtMs,
        'legacy': legacy,
        'daily': daily,
        if (protocol > 0) 'protocol': protocol,
      };

  factory RunRecord.fromJson(Map<String, dynamic> j) => RunRecord(
        seed: (j['seed'] as num?)?.toInt() ?? 0,
        difficulty: Difficulty.values.firstWhere((d) => d.name == j['difficulty'],
            orElse: () => Difficulty.engineer),
        status: RunStatus.values.firstWhere((d) => d.name == j['status'],
            orElse: () => RunStatus.lost),
        reason: LossReason.values.firstWhere((d) => d.name == j['reason'],
            orElse: () => LossReason.none),
        era: Era.values.firstWhere((d) => d.name == j['era'], orElse: () => Era.garage),
        ticks: (j['ticks'] as num?)?.toInt() ?? 0,
        ending: j['ending'] as String? ?? '',
        finishedAtMs: (j['at'] as num?)?.toInt() ?? 0,
        legacy: (j['legacy'] as num?)?.toInt() ?? 0,
        daily: j['daily'] == true,
        protocol: ((j['protocol'] as num?)?.toInt() ?? 0).clamp(0, maxProtocol),
      );
}

/// Версия проверки рекордов: до версии 1 «Выйти» и «Назад» в «Перегреве» и
/// «Уходе от трассировки» засчитывали игру по нетронутому полю (рекорды 900
/// и 100 без единого касания, см. docs/PLAYTEST-2026-12-08.md). Отличить
/// такой рекорд от честного по числу нельзя, поэтому рекорды этих двух игр
/// в старых профилях сбрасываются один раз.
const recordsAuditVersion = 1;
const _recordsBefore1 = {'overheat', 'escape'};

bool _untrustedRecord(Map<String, dynamic> j, String activity) {
  final audit = (j['recordsAudit'] as num?)?.toInt() ?? 0;
  return audit < 1 && _recordsBefore1.contains(activity);
}

/// Профиль игрока: переживает смерть забега. Никакой силы не переносит —
/// только знания, архив и настройки.
class Profile {
  final String deviceId;
  String serverUrl;
  PlaySchedule schedule;

  /// Отпечатки прошлых событий (чтобы рассказчик не повторялся).
  final List<String> fingerprints;

  /// Запасные события, уже показанные этому профилю.
  final Set<String> usedFallbacks;

  /// Открытые концовки (коллекция «Концовки: N / M», см. `content/endings.dart`).
  final Set<String> endings;
  final List<RunRecord> history;

  /// Рецепты Синтез-ядра, открытые в любой из партий (наследие знаний).
  final Set<String> knownRecipes;

  /// Найденные фрагменты тайны «Серверной» (по порядку) и последняя сцена.
  final List<String> loreFound;
  String lastHubTitle;

  /// Страна последней партии: её герои встречают игрока в «Серверной».
  String lastCountry;

  /// Облик ядра из прошлой партии — по умолчанию в конструкторе.
  CoreLook lastLook;
  List<(String, String)> lastHubLines;

  LoreHistory get loreHistory => (
        runs: fullRuns.length,
        wins: fullRuns.where((h) => h.status == RunStatus.won).length,
        wonOn: {for (final h in fullRuns) if (h.status == RunStatus.won) h.difficulty},
        endings: endings,
      );

  int get legacy => history.fold(0, (a, h) => a + h.legacy);

  /// Полные партии (без «Мира дня»): по ним открываются сложности и тайна.
  Iterable<RunRecord> get fullRuns => history.where((h) => !h.daily);

  /// Партии для открытия «Протоколов НУЛЯ».
  Iterable<ProtocolRun> get protocolRuns => history.map((h) => (
        difficulty: h.difficulty,
        won: h.status == RunStatus.won,
        protocol: h.protocol,
        daily: h.daily,
      ));

  /// Самая высокая доступная ступень Протоколов (0 — закрыты).
  int get protocolUnlockedLevel => protocolUnlocked(protocolRuns);

  /// Самая высокая пройденная ступень: столько записей НУЛЯ открыто.
  int get protocolWonLevel => protocolsWon(protocolRuns);

  Iterable<PastRun> get pastRuns =>
      fullRuns.map((h) => (difficulty: h.difficulty, won: h.status == RunStatus.won));

  /// День, в который уже сыграна попытка «Мира дня».
  String dailyPlayed;

  /// Итог последней попытки «Мира дня»: хранится на устройстве, чтобы очки
  /// не пропадали с экрана, и уходит в таблицу, когда сервер доступен.
  DailyResult? dailyResult;

  /// Облачное сохранение: секретный токен записи (пусто — облако не включено)
  /// и время последнего сохранения по часам сервера.
  String cloudToken;
  String cloudSavedAt;

  /// Когда выдан действующий код восстановления (сам код не хранится).
  String cloudRecoveryAt;

  /// Язык интерфейса и рассказчика: ru или en.
  String lang;

  /// Призраки: код вашего призрака (выдаёт сервер), призрак друга, который
  /// придёт в следующую кампанию, и непрочитанные открытки.
  String ghostCode;
  Map<String, dynamic>? invitedGhost;
  final List<Map<String, dynamic>> postcards;

  /// Причины исчезновения ночного рейса, которые игрок уже разгадал, и
  /// причина прошлой партии: следующая партия даёт новую загадку.
  final Set<String> solvedAuditCauses;

  /// Подсказки первой главы, которые игрок уже видел (content/tips.dart).
  final Set<String> seenTips;
  String lastAuditCause;

  /// Последний сезон недели с сервера (null — ещё не было).
  Season? lastSeason;

  /// Рекорды мини-игр: имя активности → лучший счёт.
  final Map<String, int> bestScores;

  /// Основатели, доступные в новых партиях.
  Set<String> get unlockedFounders => {
        for (final f in founderTraits)
          if ((founderLegacy[f.title] ?? 0) <= legacy) f.title,
      };
  bool lightAnimations;
  bool firstShiftDismissed;
  bool musicEnabled;
  bool soundEnabled;
  bool hapticsEnabled;

  /// Пауза на конце каждого цикла в режиме «Сессия».
  bool cyclePause;

  /// Отправлять анонимную сводку партии (`core/run_stats.dart`).
  bool shareStats;

  Profile({
    required this.deviceId,
    this.serverUrl = '',
    this.schedule = PlaySchedule.fallback,
    List<String>? fingerprints,
    Set<String>? usedFallbacks,
    Set<String>? endings,
    List<RunRecord>? history,
    Set<String>? knownRecipes,
    List<String>? loreFound,
    this.lastHubTitle = '',
    this.lastCountry = 'ru',
    this.lastLook = const CoreLook(),
    this.dailyPlayed = '',
    this.dailyResult,
    Set<String>? solvedAuditCauses,
    Set<String>? seenTips,
    this.lastAuditCause = '',
    this.cloudToken = '',
    this.cloudSavedAt = '',
    this.cloudRecoveryAt = '',
    this.lang = 'ru',
    this.ghostCode = '',
    this.invitedGhost,
    List<Map<String, dynamic>>? postcards,
    this.lastSeason,
    Map<String, int>? bestScores,
    List<(String, String)>? lastHubLines,
    this.lightAnimations = false,
    this.firstShiftDismissed = false,
    this.musicEnabled = true,
    this.soundEnabled = true,
    this.hapticsEnabled = true,
    this.cyclePause = true,
    this.shareStats = true,
  })  : fingerprints = fingerprints ?? [],
        usedFallbacks = usedFallbacks ?? {},
        endings = endings ?? {},
        history = history ?? [],
        knownRecipes = knownRecipes ?? {},
        bestScores = bestScores ?? {},
        solvedAuditCauses = solvedAuditCauses ?? {},
        seenTips = seenTips ?? {},
        postcards = postcards ?? [],
        loreFound = loreFound ?? [],
        lastHubLines = lastHubLines ?? [];

  static const maxFingerprints = 200;

  void addFingerprint(String f) {
    if (f.isEmpty) return;
    fingerprints.remove(f);
    fingerprints.add(f);
    if (fingerprints.length > maxFingerprints) {
      fingerprints.removeRange(0, fingerprints.length - maxFingerprints);
    }
  }

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'serverUrl': serverUrl,
        'schedule': schedule.toJson(),
        'fingerprints': fingerprints,
        'usedFallbacks': usedFallbacks.toList(),
        'endings': endings.toList(),
        'history': history.map((h) => h.toJson()).toList(),
        'knownRecipes': knownRecipes.toList(),
        'loreFound': loreFound,
        'lastHubTitle': lastHubTitle,
        'lastCountry': lastCountry,
        'lastLook': lastLook.toJson(),
        'dailyPlayed': dailyPlayed,
        if (dailyResult != null) 'dailyResult': dailyResult!.toJson(),
        if (solvedAuditCauses.isNotEmpty) 'solvedAuditCauses': solvedAuditCauses.toList(),
        if (seenTips.isNotEmpty) 'seenTips': seenTips.toList(),
        if (lastAuditCause.isNotEmpty) 'lastAuditCause': lastAuditCause,
        if (cloudToken.isNotEmpty) 'cloudToken': cloudToken,
        if (cloudSavedAt.isNotEmpty) 'cloudSavedAt': cloudSavedAt,
        if (cloudRecoveryAt.isNotEmpty) 'cloudRecoveryAt': cloudRecoveryAt,
        if (lang != 'ru') 'lang': lang,
        if (ghostCode.isNotEmpty) 'ghostCode': ghostCode,
        if (invitedGhost != null) 'invitedGhost': invitedGhost,
        if (postcards.isNotEmpty) 'postcards': postcards,
        if (lastSeason != null) 'lastSeason': lastSeason!.toJson(),
        'bestScores': bestScores,
        'recordsAudit': recordsAuditVersion,
        'lastHubLines': [for (final (sp, t) in lastHubLines) {'speaker': sp, 'text': t}],
        'lightAnimations': lightAnimations,
        'firstShiftDismissed': firstShiftDismissed,
        'musicEnabled': musicEnabled,
        'soundEnabled': soundEnabled,
        'hapticsEnabled': hapticsEnabled,
        'cyclePause': cyclePause,
        if (!shareStats) 'shareStats': false,
      };

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        deviceId: j['deviceId'] as String? ?? _newDeviceId(),
        serverUrl: j['serverUrl'] as String? ?? '',
        schedule: j['schedule'] is Map
            ? PlaySchedule.fromJson((j['schedule'] as Map).cast<String, dynamic>())
            : PlaySchedule.fallback,
        fingerprints:
            ((j['fingerprints'] as List?) ?? const []).whereType<String>().toList(),
        usedFallbacks:
            ((j['usedFallbacks'] as List?) ?? const []).whereType<String>().toSet(),
        // старые id концовок (до характера ядра) переводятся в новые
        endings: ((j['endings'] as List?) ?? const []).whereType<String>().map(normalizeEndingId).toSet(),
        knownRecipes: ((j['knownRecipes'] as List?) ?? const []).whereType<String>().toSet(),
        loreFound: ((j['loreFound'] as List?) ?? const []).whereType<String>().toList(),
        lastHubTitle: j['lastHubTitle'] as String? ?? '',
        lastCountry: j['lastCountry'] as String? ?? 'ru',
        lastLook: CoreLook.fromJson((j['lastLook'] as Map?)?.cast<String, dynamic>()),
        dailyPlayed: j['dailyPlayed'] as String? ?? '',
        dailyResult: DailyResult.fromJson(j['dailyResult']),
        solvedAuditCauses: ((j['solvedAuditCauses'] as List?) ?? const []).whereType<String>().toSet(),
        seenTips: ((j['seenTips'] as List?) ?? const []).whereType<String>().toSet(),
        lastAuditCause: j['lastAuditCause'] as String? ?? '',
        cloudToken: j['cloudToken'] as String? ?? '',
        cloudSavedAt: j['cloudSavedAt'] as String? ?? '',
        cloudRecoveryAt: j['cloudRecoveryAt'] as String? ?? '',
        lang: j['lang'] == 'en' ? 'en' : 'ru',
        ghostCode: j['ghostCode'] as String? ?? '',
        invitedGhost: (j['invitedGhost'] as Map?)?.cast<String, dynamic>(),
        postcards: [
          for (final c in ((j['postcards'] as List?) ?? const []).whereType<Map>()) c.cast<String, dynamic>(),
        ],
        lastSeason: Season.fromJson(j['lastSeason']),
        bestScores: {
          for (final e in ((j['bestScores'] as Map?) ?? const {}).entries)
            if (e.value is num && !_untrustedRecord(j, '${e.key}')) '${e.key}': (e.value as num).toInt(),
        },
        lastHubLines: [
          for (final l in ((j['lastHubLines'] as List?) ?? const []).whereType<Map>())
            ((l['speaker'] as String?) ?? '', (l['text'] as String?) ?? ''),
        ],
        history: ((j['history'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => RunRecord.fromJson(e.cast<String, dynamic>()))
            .toList(),
        lightAnimations: j['lightAnimations'] == true,
        firstShiftDismissed: j['firstShiftDismissed'] == true,
        musicEnabled: j['musicEnabled'] != false,
        soundEnabled: j['soundEnabled'] != false,
        hapticsEnabled: j['hapticsEnabled'] != false,
        cyclePause: j['cyclePause'] != false,
        shareStats: j['shareStats'] != false,
      );

  factory Profile.fresh() => Profile(deviceId: _newDeviceId());
}

String _newDeviceId() {
  final r = Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Слоты сохранения: кампания, попытка «Мира дня» и профиль. У «Мира дня»
/// свой слот: его попытка не перезаписывает отложенную кампанию.
class SaveService {
  static const _runKey = 'voskhod_run_v1';
  static const _dailyKey = 'voskhod_daily_v1';
  static const _profileKey = 'voskhod_profile_v1';

  final SharedPreferences _prefs;
  SaveService(this._prefs);

  static Future<SaveService> open() async =>
      SaveService(await SharedPreferences.getInstance());

  /// Сырой JSON, который не удалось прочитать, не выбрасываем: кладём рядом,
  /// чтобы забег или наследие можно было спасти миграцией.
  static String backupKey(String key) => '${key}_unreadable';

  static String _keyFor(WorldState w) => w.daily.isNotEmpty ? _dailyKey : _runKey;

  /// Сохранённая кампания (null — её нет).
  WorldState? loadRun() {
    final w = _load(_runKey);
    if (w == null || w.daily.isEmpty) return w;
    // старые версии держали попытку дня в слоте кампании: переносим её
    if (_prefs.getString(_dailyKey) == null) {
      unawaited(_prefs.setString(_dailyKey, _prefs.getString(_runKey)!));
    }
    unawaited(_prefs.remove(_runKey));
    return null;
  }

  /// Сохранённая попытка «Мира дня» (null — её нет).
  WorldState? loadDaily() {
    final w = _load(_dailyKey);
    return w == null || w.daily.isEmpty ? null : w;
  }

  WorldState? _load(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return null;
    try {
      return WorldState.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      unawaited(_prefs.setString(backupKey(key), raw));
      return null;
    }
  }

  // Запись идёт строго по очереди: новая просьба сохранить, пришедшая во
  // время записи, не начинает вторую параллельную, а дописывается следом —
  // и только самым свежим состоянием своего слота (частые сохранения
  // склеиваются, а кампания и попытка дня не вытесняют друг друга).
  final _pendingRuns = <String, WorldState>{};
  Future<void>? _runWrite;

  Future<void> saveRun(WorldState w) {
    _pendingRuns[_keyFor(w)] = w;
    return _runWrite ??= _flushRun();
  }

  Future<void> _flushRun() async {
    try {
      while (_pendingRuns.isNotEmpty) {
        final key = _pendingRuns.keys.first;
        final w = _pendingRuns.remove(key)!;
        await _prefs.setString(key, jsonEncode(w.toJson()));
      }
    } finally {
      _runWrite = null;
    }
  }

  /// Забег окончен: слот очищается, итог уходит в архив профиля.
  Future<void> closeRun(WorldState w, Profile p, {String ending = ''}) async {
    p.history.add(RunRecord(
      seed: w.seed,
      difficulty: w.difficulty,
      status: w.status,
      reason: w.lossReason,
      era: w.era,
      ticks: w.tick,
      ending: ending,
      finishedAtMs: DateTime.now().millisecondsSinceEpoch,
      legacy: w.daily.isNotEmpty
          ? w.chaptersDone
          : legacyFor(
              era: w.era,
              chapter: w.chapter,
              won: w.status == RunStatus.won,
              difficulty: w.difficulty,
              protocol: w.protocol),
      daily: w.daily.isNotEmpty,
      protocol: w.protocol,
    ));
    if (ending.isNotEmpty) p.endings.add(ending);
    await saveProfile(p);
    // недописанное сохранение не должно воскресить закрытый забег;
    // другой слот (кампания или попытка дня) остаётся как был
    final key = _keyFor(w);
    _pendingRuns.remove(key);
    await _runWrite;
    _pendingRuns.remove(key);
    await _prefs.remove(key);
  }

  /// Заменить всё сохранение (перенос из облака): профиль и оба слота.
  /// Пустой слот очищается.
  Future<void> replaceAll(Profile p, {WorldState? run, WorldState? daily}) async {
    _pendingRuns.clear();
    await _runWrite;
    if (run != null) {
      await _prefs.setString(_runKey, jsonEncode(run.toJson()));
    } else {
      await _prefs.remove(_runKey);
    }
    if (daily != null) {
      await _prefs.setString(_dailyKey, jsonEncode(daily.toJson()));
    } else {
      await _prefs.remove(_dailyKey);
    }
    await saveProfile(p);
  }

  Profile loadProfile() {
    final raw = _prefs.getString(_profileKey);
    if (raw == null) return Profile.fresh();
    try {
      return Profile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      // архив и наследие не стираем молча: сырой профиль остаётся в резерве
      unawaited(_prefs.setString(backupKey(_profileKey), raw));
      return Profile.fresh();
    }
  }

  Profile? _pendingProfile;
  Future<void>? _profileWrite;

  Future<void> saveProfile(Profile p) {
    _pendingProfile = p;
    return _profileWrite ??= _flushProfile();
  }

  Future<void> _flushProfile() async {
    try {
      while (_pendingProfile != null) {
        final p = _pendingProfile!;
        _pendingProfile = null;
        await _prefs.setString(_profileKey, jsonEncode(p.toJson()));
      }
    } finally {
      _profileWrite = null;
    }
  }
}


/// Итог попытки «Мира дня» на устройстве. [sent] — таблица его приняла.
class DailyResult {
  final String date;
  final String name;
  final int score;
  final String era;
  final int days;
  bool sent;

  DailyResult({
    required this.date,
    required this.name,
    required this.score,
    required this.era,
    required this.days,
    this.sent = false,
  });

  Map<String, dynamic> toJson() =>
      {'date': date, 'name': name, 'score': score, 'era': era, 'days': days, 'sent': sent};

  static DailyResult? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final date = raw['date'];
    if (date is! String || date.isEmpty) return null;
    return DailyResult(
      date: date,
      name: raw['name'] as String? ?? '',
      score: (raw['score'] as num?)?.toInt() ?? 0,
      era: raw['era'] as String? ?? '',
      days: (raw['days'] as num?)?.toInt() ?? 0,
      sent: raw['sent'] == true,
    );
  }
}
