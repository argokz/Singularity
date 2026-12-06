import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/services/game_audio.dart';

void main() {
  test('у каждой эпохи своя тема', () {
    final world = generateRun(seed: 17, difficulty: Difficulty.intern);
    expect(musicThemeFor(null, MusicTheme.pressure), MusicTheme.garage);
    for (final (era, theme) in [
      (Era.garage, MusicTheme.garage),
      (Era.startup, MusicTheme.startup),
      (Era.corporation, MusicTheme.corporation),
      (Era.singularity, MusicTheme.singularity),
    ]) {
      world.era = era;
      expect(musicThemeFor(world, MusicTheme.garage), theme);
    }
  });

  test(
    'планирование, кризис и таймер возвращаются к предыдущему контексту',
    () {
      final audio = GameAudio(
        music: true,
        effects: true,
        haptics: false,
        enablePlayback: false,
      );
      addTearDown(audio.dispose);
      final w = generateRun(seed: 9, difficulty: Difficulty.intern)
        ..rubilnik = 70;
      audio.selectFor(w);
      expect(audio.currentTheme, MusicTheme.pressure);
      audio.selectFor(w, planningPause: true);
      expect(audio.currentTheme, MusicTheme.planning);
      final timed = audio.useTheme(MusicTheme.action);
      expect(audio.currentTheme, MusicTheme.action);
      final puzzle = audio.useTheme(MusicTheme.planning);
      expect(audio.currentTheme, MusicTheme.planning);
      puzzle();
      expect(audio.currentTheme, MusicTheme.action);
      audio.selectFor(w);
      timed();
      timed();
      expect(audio.currentTheme, MusicTheme.pressure);
      w.rubilnik = 0;
      audio.selectFor(w);
      expect(audio.currentTheme, MusicTheme.garage, reason: 'в игре звучит тема эпохи');
      audio.selectFor(w, planningPause: true);
      expect(audio.currentTheme, MusicTheme.planning);
      for (final (era, theme) in [
        (Era.startup, MusicTheme.startup),
        (Era.corporation, MusicTheme.corporation),
        (Era.singularity, MusicTheme.singularity),
      ]) {
        w.era = era;
        audio.selectFor(w);
        expect(audio.currentTheme, theme);
      }
    },
  );

  test('кризисная тема держится до спада угрозы', () {
    final world = generateRun(seed: 1, difficulty: Difficulty.intern)
      ..era = Era.corporation
      ..rubilnik = 65;
    expect(musicThemeFor(world, MusicTheme.corporation), MusicTheme.pressure);
    world.rubilnik = 62;
    expect(musicThemeFor(world, MusicTheme.pressure), MusicTheme.pressure);
    world.rubilnik = 54;
    expect(musicThemeFor(world, MusicTheme.pressure), MusicTheme.corporation);
    world.rubilnik = 80;
    world.status = RunStatus.lost;
    expect(musicThemeFor(world, MusicTheme.pressure), MusicTheme.corporation);
  });
}
