import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/content/countries.dart';
import '../core/models.dart';
import '../core/sim/compute.dart' show throttle;

/// Короткие звуки. [relay] — «модем» в начале нового мира, [shutdown] —
/// глухой удар рубильника, [teletype] — джингл срочной новости.
///
/// Лейтмотив ночного рейса — три ноты A4 · D5 · F#5 (tool/gen_motif.py):
/// [motifPiano] — фортепиано в гараже, когда наставница задаёт вопрос
/// (две ноты и вопросительная третья); [motifStrings] — пульсирующие
/// струнные на проверке «Дела агента» (снова без третьей ноты);
/// [motifFull] — мотив целиком, впервые, когда зажглась остановка.
enum GameCue {
  event('event'),
  decision('decision'),
  hit('hit'),
  miss('miss'),
  success('success'),
  failure('failure'),
  relay('relay'),
  shutdown('shutdown'),
  teletype('teletype'),
  motifPiano('motif_piano'),
  motifStrings('motif_strings'),
  motifFull('motif_full');

  const GameCue(this.file);
  final String file;

  /// Путь для [AssetSource] (без префикса `assets/`).
  String get asset => 'audio/$file.mp3';

  /// Стингер лейтмотива: звучит дольше обычного сигнала.
  bool get isMotif => file.startsWith('motif_');
}

/// Моменты эпизода ночного рейса, в которые звучит лейтмотив.
enum MotifMoment {
  /// Гараж: наставница задаёт вопрос про ночной маршрут.
  garageQuestion,

  /// «Дело агента»: проверка ведомостей («Сшивка журнала»).
  caseCheck,

  /// Освещённая остановка: вечерний рейс нашли и пустили.
  litStop,
}

/// Какой стингер звучит в момент эпизода: мотив растёт от вопроса
/// к ответу — фортепиано, струнные, целиком.
GameCue motifCue(MotifMoment moment) => switch (moment) {
  MotifMoment.garageQuestion => GameCue.motifPiano,
  MotifMoment.caseCheck => GameCue.motifStrings,
  MotifMoment.litStop => GameCue.motifFull,
};

enum MusicTheme {
  garage,
  startup,
  corporation,
  singularity,
  pressure,
  planning,
  action,
}

/// Что играет сейчас: сцена (головоломка, таймер, карточка) важнее всего;
/// на паузе — спокойная тема планирования; в игре — тема эпохи или кризиса.
MusicTheme contextualTheme(
  MusicTheme worldTheme, {
  MusicTheme? scene,
  bool paused = false,
}) => scene ?? (paused ? MusicTheme.planning : worldTheme);

MusicTheme musicThemeFor(WorldState? world, MusicTheme previous) {
  if (world == null) return MusicTheme.garage;
  if (world.isAlive) {
    final holding = previous == MusicTheme.pressure;
    if (world.rubilnik >= (holding ? 55 : 65) ||
        world.alarm >= (holding ? 65 : 75)) {
      return MusicTheme.pressure;
    }
  }
  return switch (world.era) {
    Era.garage => MusicTheme.garage,
    Era.startup => MusicTheme.startup,
    Era.corporation => MusicTheme.corporation,
    Era.singularity => MusicTheme.singularity,
  };
}

/// Громкость слоя «пульс тревоги» поверх темы: тишина до тревоги 45,
/// плавный рост (smoothstep) до 0.3 к тревоге 80.
double pressureLayerVolume(double alarm) {
  if (alarm <= 45) return 0;
  if (alarm >= 80) return 0.3;
  final t = (alarm - 45) / 35;
  return 0.3 * t * t * (3 - 2 * t);
}

/// «Поплывший звук»: ядро задыхается от нехватки мощности или галлюцинирует.
bool shouldWobble({required double throttle, required double hallucination}) =>
    throttle < 0.7 || hallucination > 65;

bool wobbleFor(WorldState w) =>
    w.isAlive && shouldWobble(throttle: throttle(w), hallucination: w.hallucination);

/// С какого значения рубильник впервые «щёлкает» предупреждением.
const rubilnikWarnLevel = 75.0;

/// Голоса-писки персонажей: у каждого свой тембр и высота.
enum BlipVoice {
  guide('guide'),
  investor('investor'),
  journalist('journalist'),
  cat('cat'),
  core('core'),
  coreGlitch('core_glitch'),
  neutral('neutral');

  const BlipVoice(this.file);
  final String file;

  /// Сколько вариантов фразы сгенерировано (tool/generate_audio.py).
  static const variants = 2;
}

/// Кто говорит → чей писк. Героев кампании узнаём по имени из страны
/// партии ([castMemberBySpeaker]); ядро — по имени или слову «Ядро», и
/// его голос портится, когда мораль уходит в минус.
BlipVoice blipVoiceFor(
  String speaker, {
  required Cast cast,
  String coreName = '',
  double morality = 0,
}) {
  final s = speaker.trim();
  final lower = s.toLowerCase();
  final core = coreName.trim();
  if ((core.isNotEmpty && s == core) ||
      const {'ядро', 'ии', 'ии-ядро', 'ядро ии', 'core', 'ai', 'ai core', 'the core'}
          .contains(lower)) {
    return morality >= 0 ? BlipVoice.core : BlipVoice.coreGlitch;
  }
  // кот — «Кот Байт» или просто «Байт» (но не соперник «Байтовед»);
  // по-английски — «Byte the Cat» / «Byte» (но не «Bytewise»)
  if (lower == 'байт' || lower == 'кот' || lower.startsWith('кот ') ||
      lower == 'byte' || lower == 'cat' || lower.startsWith('byte the cat') ||
      lower.startsWith('cat ')) {
    return BlipVoice.cat;
  }
  return switch (castMemberBySpeaker(cast, s)?.role) {
    'guide' => BlipVoice.guide,
    'investor' => BlipVoice.investor,
    'journalist' => BlipVoice.journalist,
    _ => BlipVoice.neutral,
  };
}

/// Файл фразы-писка: вариант выбирается по тексту, чтобы одна и та же
/// реплика всегда «звучала» одинаково.
String blipAsset(BlipVoice voice, String text) {
  var h = 0;
  for (final c in text.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return 'audio/blip_${voice.file}_${h % BlipVoice.variants}.mp3';
}

/// Не даёт звуку звучать чаще, чем раз в [gap] (без «спама» писков).
class CueGate {
  CueGate(this.gap);
  final Duration gap;
  DateTime? _last;

  bool allow(DateTime now) {
    final last = _last;
    if (last != null && now.difference(last) < gap) return false;
    _last = now;
    return true;
  }
}

/// Можно ли дрожать телефоном на манга-ударе: настройка «Вибрация»,
/// живое приложение на экране, не веб.
bool impactHapticsAllowed({
  required bool haptics,
  required bool playback,
  required bool foreground,
  required bool disposed,
  required bool web,
}) => haptics && playback && foreground && !disposed && !web;

/// Сигнал рубильника, который мир подал между двумя обновлениями.
enum RubilnikSignal { warning, shutdown }

/// Следит за миром между обновлениями и замечает моменты рубильника:
/// запуск протокола (рубильник сдвинулся с нуля — как запись «Мир запустил
/// Протокол Рубильник» в журнале), первое пересечение [rubilnikWarnLevel],
/// «последнее предупреждение» и отключение (проигрыш по рубильнику).
/// Загрузка или новый мир сигналов не дают.
class RubilnikWatch {
  WorldState? _world;
  bool _alive = false;
  bool _warningUsed = false;
  bool _warned = false;
  double _rubilnik = 0;

  RubilnikSignal? update(WorldState? w) {
    if (w == null) {
      _world = null;
      return null;
    }
    RubilnikSignal? signal;
    if (!identical(w, _world)) {
      _world = w;
      _warned = w.rubilnik >= rubilnikWarnLevel || w.warningUsed;
    } else if (_alive && !w.isAlive && w.lossReason == LossReason.shutdown) {
      signal = RubilnikSignal.shutdown;
    } else if (w.isAlive &&
        ((!_warningUsed && w.warningUsed) ||
            (_rubilnik <= 0 && w.rubilnik > 0) ||
            (!_warned && w.rubilnik >= rubilnikWarnLevel))) {
      signal = RubilnikSignal.warning;
      _warned = _warned || w.rubilnik >= rubilnikWarnLevel || w.warningUsed;
    }
    _alive = w.isAlive;
    _warningUsed = w.warningUsed;
    _rubilnik = w.rubilnik;
    return signal;
  }
}

/// Two reusable players. Music and effects follow the app lifecycle,
/// independently of the simulation clock or notification permission.
class GameAudio {
  GameAudio({
    required bool music,
    required bool effects,
    required bool haptics,
    this.enablePlayback = true,
  }) : _musicEnabled = music,
       _effectsEnabled = effects,
       _hapticsEnabled = haptics;

  static final _audioContext = AudioContext(
    android: const AudioContextAndroid(
      usageType: AndroidUsageType.game,
      audioFocus: AndroidAudioFocus.none,
    ),
    iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
  );

  final bool enablePlayback;
  bool _musicEnabled;
  bool _effectsEnabled;
  bool _hapticsEnabled;
  bool _unlocked = false;
  bool _foreground = true;
  bool _disposed = false;
  bool _musicUnavailable = false;
  bool _effectsUnavailable = false;
  MusicTheme _theme = MusicTheme.garage;
  final _scenes = <Object, MusicTheme>{};
  bool _planningPause = false;
  MusicTheme? _loadedTheme;
  bool _musicPlaying = false;
  double _musicVolume = 0;
  int _musicDucks = 0;
  int _effectsRevision = 0;
  AudioPlayer? _music;
  AudioPlayer? _effects;
  AudioPlayer? _voice;
  Future<void> _musicQueue = Future<void>.value();
  Future<void> _effectsQueue = Future<void>.value();

  // Слой «пульс тревоги» поверх темы.
  AudioPlayer? _layer;
  bool _layerUnavailable = false;
  bool _layerLoaded = false;
  bool _layerPlaying = false;
  double _layerVolume = 0;
  double? _layerQueued;
  double _alarm = 0;
  Future<void> _layerQueue = Future<void>.value();

  // Голоса-писки.
  AudioPlayer? _blips;
  bool _blipsUnavailable = false;
  Timer? _blipTimer;
  final _blipGate = CueGate(const Duration(milliseconds: 900));
  Future<void> _blipsQueue = Future<void>.value();

  // «Поплывший» звук и «оседание» музыки от рубильника.
  bool _rateUnsupported = false;
  Timer? _wobbleTimer;
  int _sinks = 0;
  final _sinkTimers = <Timer>{};
  String? _lastNews;

  // Лейтмотив: музыка приглушена, пока звучит стингер.
  Timer? _motifTimer;
  VoidCallback? _motifDuck;

  /// Wait for the first gesture, including on a browser that blocks autoplay.
  void activate() {
    if (!enablePlayback || _unlocked || _disposed) return;
    _unlocked = true;
    _updateMusic();
  }

  void configure({
    required bool music,
    required bool effects,
    required bool haptics,
  }) {
    final changeMusic = _musicEnabled != music;
    final stopEffects = _effectsEnabled && !effects;
    _musicEnabled = music;
    _effectsEnabled = effects;
    _hapticsEnabled = haptics;
    if (stopEffects) _stopEffects();
    if (changeMusic) _updateMusic();
  }

  void setForeground(bool foreground) {
    if (_foreground == foreground || _disposed) return;
    _foreground = foreground;
    if (!foreground) _stopEffects();
    _updateMusic();
  }

  MusicTheme get currentTheme => contextualTheme(
    _theme,
    scene: _scenes.values.lastOrNull,
    paused: _planningPause,
  );

  void selectFor(WorldState? world, {bool planningPause = false}) {
    final before = currentTheme;
    _theme = musicThemeFor(world, _theme);
    _planningPause = planningPause;
    _alarm = world != null && world.isAlive ? world.alarm : 0;
    if (before != currentTheme) {
      _updateMusic();
    } else {
      _updateLayer();
    }
  }

  VoidCallback useTheme(MusicTheme theme) {
    final scene = Object();
    _scenes[scene] = theme;
    _updateMusic();
    return () {
      if (_scenes.remove(scene) != null) _updateMusic();
    };
  }

  VoidCallback duckMusic() {
    _musicDucks++;
    _updateMusic();
    var released = false;
    return () {
      if (released) return;
      released = true;
      _musicDucks--;
      _updateMusic();
    };
  }

  bool get _canPlayMusic => !_disposed && _foreground && _musicEnabled;
  bool get _ducked => _musicDucks > 0 && _scenes.isEmpty;
  double get _targetVolume => _sinks > 0 ? 0 : (_ducked ? 0.12 : 0.29);

  /// Громкость слоя «пульс тревоги» сейчас: следует за тревогой, молчит
  /// без музыки, в фоне и пока музыка «оседает»; под карточкой — тише.
  double get pressureLayerTarget {
    if (!_canPlayMusic || _musicUnavailable || _sinks > 0) return 0;
    final volume = pressureLayerVolume(_alarm) * (_ducked ? 0.5 : 1);
    return (volume * 100).roundToDouble() / 100;
  }

  void play(GameCue cue, {bool tactile = false}) {
    if (_disposed || !_foreground || !_unlocked) return;
    if (tactile && _hapticsEnabled && !kIsWeb) {
      unawaited(_vibrate(cue));
    }
    if (!_effectsEnabled || _effectsUnavailable) return;
    if (cue.isMotif) _duckForMotif();
    final revision = ++_effectsRevision;
    _effectsQueue = _effectsQueue.then((_) async {
      if (revision != _effectsRevision ||
          _disposed ||
          !_effectsEnabled ||
          !_foreground) {
        return;
      }
      try {
        final player = _effects ??= AudioPlayer();
        await player.stop();
        if (revision != _effectsRevision || !_foreground || _disposed) return;
        await player.play(
          AssetSource(cue.asset),
          volume: 0.60,
          ctx: _audioContext,
        );
      } catch (error) {
        _effectsUnavailable = true;
        debugPrint('Singularity audio effects unavailable: $error');
      }
    });
  }

  /// Пока звучит стингер лейтмотива, музыка эпохи уходит на задний план.
  void _duckForMotif() {
    _motifTimer?.cancel();
    _motifDuck ??= duckMusic();
    _motifTimer = Timer(motifDuckTime, () {
      _motifTimer = null;
      _motifDuck?.call();
      _motifDuck = null;
    });
  }

  /// Сколько музыка тише под стингером лейтмотива (стингеры 3–6 с).
  static const motifDuckTime = Duration(seconds: 5);

  /// Манга-удар: два средних толчка подряд. Только с включённой
  /// вибрацией и пока приложение на экране.
  void impact() {
    if (!impactHapticsAllowed(
      haptics: _hapticsEnabled,
      playback: enablePlayback,
      foreground: _foreground,
      disposed: _disposed,
      web: kIsWeb,
    )) {
      return;
    }
    unawaited(_doubleThump());
  }

  Future<void> _doubleThump() async {
    try {
      await HapticFeedback.mediumImpact();
      await Future<void>.delayed(const Duration(milliseconds: 90));
      if (_disposed || !_hapticsEnabled) return;
      await HapticFeedback.mediumImpact();
    } on PlatformException {
      // Haptics are optional on this device.
    } on MissingPluginException {
      // Haptics are optional on this platform.
    }
  }

  Future<void> _vibrate(GameCue cue) async {
    try {
      if (cue == GameCue.shutdown) {
        await HapticFeedback.heavyImpact();
      } else if (cue == GameCue.success ||
          cue == GameCue.failure ||
          cue == GameCue.motifFull) {
        await HapticFeedback.lightImpact();
      } else {
        await HapticFeedback.selectionClick();
      }
    } on PlatformException {
      // Haptics are optional on this device.
    } on MissingPluginException {
      // Haptics are optional on this platform.
    }
  }

  void _updateMusic() {
    _updateLayer();
    if (!_unlocked || _disposed || _musicUnavailable) return;
    _musicQueue = _musicQueue.then((_) async {
      if (_disposed || _musicUnavailable) return;
      try {
        if (!_canPlayMusic) {
          await _pauseMusic();
          return;
        }
        final player = _music ??= AudioPlayer();
        if (_loadedTheme != currentTheme) {
          if (_musicPlaying) {
            await _fadeMusic(player, 0);
            if (!_canPlayMusic) {
              await _pauseMusic();
              return;
            }
            await player.stop();
            _musicPlaying = false;
            _loadedTheme = null;
          }
          await player.setReleaseMode(ReleaseMode.loop);
          if (!_canPlayMusic) return;
          final next = currentTheme;
          await _playTheme(player, next);
          _musicVolume = 0;
          _loadedTheme = next;
          _musicPlaying = true;
        } else if (!_musicPlaying) {
          await player.resume();
          _musicPlaying = true;
        }
        await _fadeMusic(player, _targetVolume);
        if (!_canPlayMusic) await _pauseMusic();
      } catch (error) {
        _musicUnavailable = true;
        debugPrint('Singularity music unavailable: $error');
      }
    });
  }

  Future<void> _playTheme(AudioPlayer player, MusicTheme theme) async {
    try {
      await player.play(
        AssetSource('audio/${theme.name}.mp3'),
        volume: 0,
        ctx: _audioContext,
      );
    } catch (_) {
      if (theme == _theme) rethrow;
      final fallback = _theme == MusicTheme.pressure
          ? MusicTheme.garage
          : _theme;
      await player.play(
        AssetSource('audio/${fallback.name}.mp3'),
        volume: 0,
        ctx: _audioContext,
      );
    }
  }

  Future<void> _pauseMusic() async {
    if (!_musicPlaying) return;
    await _music?.pause();
    _musicPlaying = false;
  }

  Future<void> _fadeMusic(AudioPlayer player, double target) async {
    final start = _musicVolume;
    if (start == target) return;
    // рубильник: музыка медленно «оседает» вниз
    final slow = _sinks > 0 && target == 0;
    final steps = slow ? 14 : 5;
    final pause = Duration(milliseconds: slow ? 90 : 34);
    for (var i = 1; i <= steps && _canPlayMusic; i++) {
      final volume = start + (target - start) * i / steps;
      await player.setVolume(volume);
      _musicVolume = volume;
      if (i < steps) await Future<void>.delayed(pause);
    }
  }

  void _updateLayer() {
    if (!_unlocked || _disposed || _layerUnavailable) return;
    final target = pressureLayerTarget;
    if (target == _layerQueued) return;
    _layerQueued = target;
    _layerQueue = _layerQueue.then((_) async {
      if (_disposed || _layerUnavailable) return;
      final goal = pressureLayerTarget;
      try {
        if (goal == 0) {
          final player = _layer;
          if (player == null || !_layerPlaying) return;
          await _fadeLayer(player, 0);
          if (pressureLayerTarget == 0 || _disposed) {
            await player.pause();
            _layerPlaying = false;
          }
          return;
        }
        final player = _layer ??= AudioPlayer();
        if (!_layerLoaded) {
          await player.setReleaseMode(ReleaseMode.loop);
          await player.play(
            AssetSource('audio/pressure_layer.mp3'),
            volume: 0,
            ctx: _audioContext,
          );
          _layerLoaded = true;
          _layerVolume = 0;
        } else if (!_layerPlaying) {
          await player.resume();
        }
        _layerPlaying = true;
        await _fadeLayer(player, goal);
      } catch (error) {
        _layerUnavailable = true;
        debugPrint('Singularity pressure layer unavailable: $error');
      }
    });
  }

  Future<void> _fadeLayer(AudioPlayer player, double target) async {
    final start = _layerVolume;
    if (start == target) return;
    final steps = _sinks > 0 ? 12 : 6;
    for (var i = 1; i <= steps && !_disposed; i++) {
      final volume = start + (target - start) * i / steps;
      await player.setVolume(volume);
      _layerVolume = volume;
      if (i < steps) await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }

  /// «Поплывший звук»: на [length] музыка замедляется до 0.95.
  /// Где плеер не умеет менять скорость, ничего не происходит.
  void wobble({Duration length = const Duration(seconds: 2)}) {
    if (!_unlocked || _disposed || _rateUnsupported || !_canPlayMusic) return;
    _wobbleTimer?.cancel();
    _setRate(0.95);
    _wobbleTimer = Timer(length, () {
      _wobbleTimer = null;
      if (_sinks == 0) _setRate(1);
    });
  }

  void _setRate(double rate) {
    if (_disposed || _rateUnsupported) return;
    _musicQueue = _musicQueue.then((_) async {
      final player = _music;
      if (_disposed || _rateUnsupported || player == null) return;
      // на части платформ смена скорости будит остановленный плеер
      if (rate != 1 && !_musicPlaying) return;
      try {
        await player.setPlaybackRate(rate);
      } catch (error) {
        _rateUnsupported = true;
        debugPrint('Singularity playback rate unsupported: $error');
      }
    });
  }

  /// Рубильник: глухой удар и музыка «оседает» вниз; после отключения —
  /// надолго, после предупреждения — на пару секунд.
  void rubilnik(RubilnikSignal signal) {
    play(GameCue.shutdown, tactile: true);
    sinkMusic(
      signal == RubilnikSignal.shutdown
          ? const Duration(seconds: 5)
          : const Duration(milliseconds: 1800),
    );
  }

  /// Музыка замедляется и медленно затухает, через [hold] возвращается.
  void sinkMusic(Duration hold) {
    if (!_unlocked || _disposed) return;
    _sinks++;
    _setRate(0.9);
    _updateMusic();
    late final Timer timer;
    timer = Timer(hold, () {
      _sinkTimers.remove(timer);
      _sinks--;
      if (_sinks == 0) _setRate(_wobbleTimer == null ? 1 : 0.95);
      _updateMusic();
    });
    _sinkTimers.add(timer);
  }

  /// Джингл телетайпа — один раз на каждую срочную новость.
  void announceNews(String id) {
    if (id == _lastNews) return;
    _lastNews = id;
    play(GameCue.teletype);
  }

  /// Фраза-писк персонажа: звучит при включённых звуках, не чаще раза
  /// в 0.9 с; новая фраза сменяет недоигранную.
  void blip(BlipVoice voice, String text, {Duration delay = Duration.zero}) {
    if (!_unlocked ||
        _disposed ||
        !_foreground ||
        !_effectsEnabled ||
        _blipsUnavailable) {
      return;
    }
    if (!_blipGate.allow(DateTime.now())) return;
    _blipTimer?.cancel();
    final asset = blipAsset(voice, text);
    if (delay <= Duration.zero) {
      _playBlip(asset);
    } else {
      _blipTimer = Timer(delay, () => _playBlip(asset));
    }
  }

  void _playBlip(String asset) {
    _blipTimer = null;
    _blipsQueue = _blipsQueue.then((_) async {
      if (_disposed || !_foreground || !_effectsEnabled || _blipsUnavailable) {
        return;
      }
      try {
        final player = _blips ??= AudioPlayer();
        await player.stop();
        await player.play(AssetSource(asset), volume: 0.5, ctx: _audioContext);
      } catch (error) {
        _blipsUnavailable = true;
        debugPrint('Singularity voice blips unavailable: $error');
      }
    });
  }

  void _stopEffects() {
    ++_effectsRevision;
    _blipTimer?.cancel();
    _blipTimer = null;
    _effectsQueue = _effectsQueue.then((_) async {
      try {
        await _effects?.stop();
      } catch (_) {
        // The audio platform may already have gone away.
      }
    });
    _blipsQueue = _blipsQueue.then((_) async {
      try {
        await _blips?.stop();
      } catch (_) {
        // The audio platform may already have gone away.
      }
    });
  }

  /// Реплика ядра (mp3 от сервера). Звучит, если включены звуки.
  Future<void> speak(Uint8List mp3) async {
    if (!enablePlayback || _disposed || !_effectsEnabled || !_foreground) return;
    try {
      final player = _voice ??= AudioPlayer();
      await player.setAudioContext(_audioContext);
      await player.stop();
      await player.play(BytesSource(mp3, mimeType: 'audio/mpeg'));
    } catch (_) {
      // голос — украшение: без него игра идёт дальше
    }
  }

  void dispose() {
    _disposed = true;
    _blipTimer?.cancel();
    _motifTimer?.cancel();
    _wobbleTimer?.cancel();
    for (final timer in _sinkTimers) {
      timer.cancel();
    }
    _sinkTimers.clear();
    unawaited(_disposePlayer(_voice));
    ++_effectsRevision;
    unawaited(_musicQueue.then((_) => _disposePlayer(_music)));
    unawaited(_effectsQueue.then((_) => _disposePlayer(_effects)));
    unawaited(_layerQueue.then((_) => _disposePlayer(_layer)));
    unawaited(_blipsQueue.then((_) => _disposePlayer(_blips)));
  }

  Future<void> _disposePlayer(AudioPlayer? player) async {
    try {
      await player?.dispose();
    } catch (_) {
      // An inactive or unsupported platform may reject teardown.
    }
  }
}
