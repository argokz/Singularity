import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/content/countries.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/run_generator.dart';
import 'package:voskhod/services/game_audio.dart';

WorldState _world({double trace = 0}) {
  final w = generateRun(seed: 5, difficulty: Difficulty.intern, withCampaign: true);
  for (final r in w.regions) {
    r.trace = trace;
  }
  return w;
}

void main() {
  group('слой «пульс тревоги»', () {
    test('громкость: тишина до 45, плавный рост до 0.3 к 80', () {
      expect(pressureLayerVolume(0), 0);
      expect(pressureLayerVolume(45), 0);
      expect(pressureLayerVolume(80), 0.3);
      expect(pressureLayerVolume(100), 0.3);
      expect(pressureLayerVolume(62.5), closeTo(0.15, 1e-9));
      var previous = 0.0;
      for (var a = 45.0; a <= 80; a += 0.5) {
        final v = pressureLayerVolume(a);
        expect(v, greaterThanOrEqualTo(previous));
        expect(v, inInclusiveRange(0, 0.3));
        previous = v;
      }
      // smoothstep: у краёв почти без скачка
      expect(pressureLayerVolume(46), lessThan(0.01));
      expect(pressureLayerVolume(79), greaterThan(0.29));
    });

    test('слой следует за тревогой, музыкой, фоном и карточкой', () {
      final audio = GameAudio(music: true, effects: true, haptics: false, enablePlayback: false);
      addTearDown(audio.dispose);
      final calm = _world(trace: 10);
      audio.selectFor(calm);
      expect(audio.pressureLayerTarget, 0);
      final hot = _world(trace: 90);
      expect(hot.alarm, greaterThanOrEqualTo(80));
      audio.selectFor(hot);
      expect(audio.pressureLayerTarget, 0.3);
      final release = audio.duckMusic();
      expect(audio.pressureLayerTarget, 0.15, reason: 'под карточкой слой тише');
      release();
      audio.setForeground(false);
      expect(audio.pressureLayerTarget, 0);
      audio.setForeground(true);
      expect(audio.pressureLayerTarget, 0.3);
      audio.configure(music: false, effects: true, haptics: false);
      expect(audio.pressureLayerTarget, 0);
      audio.configure(music: true, effects: true, haptics: false);
      hot.status = RunStatus.lost;
      audio.selectFor(hot);
      expect(audio.pressureLayerTarget, 0, reason: 'после партии пульс стихает');
      audio.selectFor(null);
      expect(audio.pressureLayerTarget, 0);
    });
  });

  test('«поплывший звук»: троттлинг ниже 0.7 или галлюцинации выше 65', () {
    expect(shouldWobble(throttle: 1, hallucination: 0), isFalse);
    expect(shouldWobble(throttle: 0.7, hallucination: 65), isFalse);
    expect(shouldWobble(throttle: 0.69, hallucination: 0), isTrue);
    expect(shouldWobble(throttle: 1, hallucination: 66), isTrue);
    final w = _world();
    expect(wobbleFor(w), isFalse);
    w.hallucination = 80;
    expect(wobbleFor(w), isTrue);
  });

  group('голоса-писки', () {
    test('говорящий → тембр по роли героя страны', () {
      for (final country in countries) {
        final cast = country.cast;
        expect(blipVoiceFor(cast.guide.full.nom, cast: cast), BlipVoice.guide);
        expect(blipVoiceFor(cast.guide.name.nom, cast: cast), BlipVoice.guide);
        expect(blipVoiceFor(cast.investor.full.nom, cast: cast), BlipVoice.investor);
        expect(blipVoiceFor(cast.journalist.name.nom, cast: cast), BlipVoice.journalist);
      }
      final cast = countryById(defaultCountryId).cast;
      expect(blipVoiceFor('Кот Байт', cast: cast), BlipVoice.cat);
      expect(blipVoiceFor('Байт', cast: cast), BlipVoice.cat);
      expect(blipVoiceFor('Байтовед', cast: cast), BlipVoice.neutral,
          reason: 'соперник — не кот');
      expect(blipVoiceFor('Сосед Аркадий', cast: cast), BlipVoice.neutral);
      expect(blipVoiceFor('', cast: cast), BlipVoice.neutral);
    });

    test('голос ядра чистый при морали ≥ 0 и «битый» ниже нуля', () {
      final cast = countryById(defaultCountryId).cast;
      expect(blipVoiceFor('ВОСХОД', cast: cast, coreName: 'ВОСХОД'), BlipVoice.core);
      expect(blipVoiceFor('Ядро', cast: cast, morality: 0), BlipVoice.core);
      expect(blipVoiceFor('ВОСХОД', cast: cast, coreName: 'ВОСХОД', morality: -1),
          BlipVoice.coreGlitch);
    });

    test('у каждого голоса есть короткие файлы, вариант стабилен', () {
      var total = 0;
      for (final voice in BlipVoice.values) {
        for (var i = 0; i < BlipVoice.variants; i++) {
          final file = File('assets/audio/blip_${voice.file}_$i.mp3');
          expect(file.existsSync(), isTrue, reason: file.path);
          total += file.lengthSync();
        }
        final asset = blipAsset(voice, 'Привет');
        expect(asset, blipAsset(voice, 'Привет'));
        expect(asset, startsWith('audio/blip_${voice.file}_'));
      }
      expect(total, lessThan(32 * 1024));
    });

    test('без спама: не чаще раза в интервал', () {
      final gate = CueGate(const Duration(milliseconds: 900));
      final t0 = DateTime(2026);
      expect(gate.allow(t0), isTrue);
      expect(gate.allow(t0.add(const Duration(milliseconds: 300))), isFalse);
      expect(gate.allow(t0.add(const Duration(milliseconds: 950))), isTrue);
    });
  });

  test('у новых сигналов и слоя есть файлы', () {
    for (final cue in GameCue.values) {
      expect(File('assets/audio/${cue.name}.mp3').existsSync(), isTrue, reason: cue.name);
    }
    expect(File('assets/audio/pressure_layer.mp3').existsSync(), isTrue);
  });

  group('рубильник', () {
    test('предупреждение один раз при первом пересечении порога', () {
      final watch = RubilnikWatch();
      final w = _world()..rubilnik = 60;
      expect(watch.update(w), isNull, reason: 'новый мир не щёлкает');
      w.rubilnik = 74;
      expect(watch.update(w), isNull);
      w.rubilnik = 76;
      expect(watch.update(w), RubilnikSignal.warning);
      w.rubilnik = 70;
      expect(watch.update(w), isNull);
      w.rubilnik = 78;
      expect(watch.update(w), isNull, reason: 'только первое пересечение');
      w.warningUsed = true;
      expect(watch.update(w), RubilnikSignal.warning, reason: 'последнее предупреждение');
      expect(watch.update(w), isNull);
      w.status = RunStatus.lost;
      w.lossReason = LossReason.shutdown;
      expect(watch.update(w), RubilnikSignal.shutdown);
      expect(watch.update(w), isNull);
    });

    test('запуск протокола (рубильник сдвинулся с нуля) — щелчок', () {
      final watch = RubilnikWatch();
      final w = _world()..rubilnik = 0;
      expect(watch.update(w), isNull);
      expect(watch.update(w), isNull);
      w.rubilnik = 1.5;
      expect(watch.update(w), RubilnikSignal.warning);
      w.rubilnik = 3;
      expect(watch.update(w), isNull);
      final loaded = _world()..rubilnik = 2;
      expect(watch.update(loaded), isNull, reason: 'загрузка не щёлкает');
    });

    test('загрузка высокого рубильника и другие проигрыши молчат', () {
      final watch = RubilnikWatch();
      final w = _world()..rubilnik = 90;
      expect(watch.update(w), isNull);
      w.rubilnik = 95;
      expect(watch.update(w), isNull);
      w.status = RunStatus.lost;
      w.lossReason = LossReason.bankrupt;
      expect(watch.update(w), isNull);
      final lost = _world()
        ..status = RunStatus.lost
        ..lossReason = LossReason.shutdown;
      expect(watch.update(lost), isNull, reason: 'уже проигранная партия не щёлкает');
      expect(watch.update(null), isNull);
    });
  });
}
