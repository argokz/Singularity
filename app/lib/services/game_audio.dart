import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';

enum GameCue { event, decision, hit, miss, success, failure }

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
    if (before != currentTheme) _updateMusic();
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
  double get _targetVolume => _musicDucks > 0 && _scenes.isEmpty ? 0.12 : 0.29;

  void play(GameCue cue, {bool tactile = false}) {
    if (_disposed || !_foreground || !_unlocked) return;
    if (tactile && _hapticsEnabled && !kIsWeb) {
      unawaited(_vibrate(cue));
    }
    if (!_effectsEnabled || _effectsUnavailable) return;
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
          AssetSource('audio/${cue.name}.mp3'),
          volume: 0.60,
          ctx: _audioContext,
        );
      } catch (error) {
        _effectsUnavailable = true;
        debugPrint('Singularity audio effects unavailable: $error');
      }
    });
  }

  Future<void> _vibrate(GameCue cue) async {
    try {
      if (cue == GameCue.success || cue == GameCue.failure) {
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
    const steps = 5;
    for (var i = 1; i <= steps && _canPlayMusic; i++) {
      final volume = start + (target - start) * i / steps;
      await player.setVolume(volume);
      _musicVolume = volume;
      if (i < steps) {
        await Future<void>.delayed(const Duration(milliseconds: 34));
      }
    }
  }

  void _stopEffects() {
    ++_effectsRevision;
    _effectsQueue = _effectsQueue.then((_) async {
      try {
        await _effects?.stop();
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
    unawaited(_disposePlayer(_voice));
    ++_effectsRevision;
    unawaited(_musicQueue.then((_) => _disposePlayer(_music)));
    unawaited(_effectsQueue.then((_) => _disposePlayer(_effects)));
  }

  Future<void> _disposePlayer(AudioPlayer? player) async {
    try {
      await player?.dispose();
    } catch (_) {
      // An inactive or unsupported platform may reject teardown.
    }
  }
}
