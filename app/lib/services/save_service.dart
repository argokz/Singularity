import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/difficulty.dart';
import '../core/models.dart';
import '../core/sim/schedule.dart';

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

  const RunRecord({
    required this.seed,
    required this.difficulty,
    required this.status,
    required this.reason,
    required this.era,
    required this.ticks,
    required this.ending,
    required this.finishedAtMs,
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
      );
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

  final Set<String> endings;
  final List<RunRecord> history;
  bool lightAnimations;
  bool firstShiftDismissed;

  Profile({
    required this.deviceId,
    this.serverUrl = '',
    this.schedule = PlaySchedule.fallback,
    List<String>? fingerprints,
    Set<String>? usedFallbacks,
    Set<String>? endings,
    List<RunRecord>? history,
    this.lightAnimations = false,
    this.firstShiftDismissed = false,
  })  : fingerprints = fingerprints ?? [],
        usedFallbacks = usedFallbacks ?? {},
        endings = endings ?? {},
        history = history ?? [];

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
        'lightAnimations': lightAnimations,
        'firstShiftDismissed': firstShiftDismissed,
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
        endings: ((j['endings'] as List?) ?? const []).whereType<String>().toSet(),
        history: ((j['history'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => RunRecord.fromJson(e.cast<String, dynamic>()))
            .toList(),
        lightAnimations: j['lightAnimations'] == true,
        firstShiftDismissed: j['firstShiftDismissed'] == true,
      );

  factory Profile.fresh() => Profile(deviceId: _newDeviceId());
}

String _newDeviceId() {
  final r = Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Один слот сохранения забега + профиль.
class SaveService {
  static const _runKey = 'voskhod_run_v1';
  static const _profileKey = 'voskhod_profile_v1';

  final SharedPreferences _prefs;
  SaveService(this._prefs);

  static Future<SaveService> open() async =>
      SaveService(await SharedPreferences.getInstance());

  WorldState? loadRun() {
    final raw = _prefs.getString(_runKey);
    if (raw == null) return null;
    try {
      return WorldState.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveRun(WorldState w) =>
      _prefs.setString(_runKey, jsonEncode(w.toJson()));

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
    ));
    if (ending.isNotEmpty) p.endings.add(ending);
    await saveProfile(p);
    await _prefs.remove(_runKey);
  }

  Profile loadProfile() {
    final raw = _prefs.getString(_profileKey);
    if (raw == null) return Profile.fresh();
    try {
      return Profile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return Profile.fresh();
    }
  }

  Future<void> saveProfile(Profile p) =>
      _prefs.setString(_profileKey, jsonEncode(p.toJson()));
}
