"""Build the original Singularity Inc. soundtrack and cues with FFmpeg.

Run from any directory with Python 3 and ffmpeg (libmp3lame) installed.
Music themes are Lyria tracks (tool/gen_music.py) and are never overwritten;
existing cue files are kept too unless the script is run with --force.
"""
import math
import random
import subprocess
import sys
import wave
from array import array
from pathlib import Path
from tempfile import TemporaryDirectory

RATE = 32000
DIST = Path(__file__).resolve().parents[1] / "assets" / "audio"
TAU = math.tau


def note(buffer, start, length, pitch, volume, voice="keys"):
    frequency = 440 * 2 ** ((pitch - 69) / 12)
    base = round(start * RATE)
    for i in range(round(length * RATE)):
        t = i / RATE
        phase = TAU * frequency * t
        if voice == "keys":
            sample = (0.77 * math.sin(phase) + 0.19 * math.sin(2 * phase)
                      + 0.04 * math.sin(3 * phase))
            envelope = math.exp(-3.0 * t)
        elif voice == "bass":
            sample = 0.9 * math.sin(phase) + 0.1 * math.sin(2 * phase)
            envelope = math.exp(-1.7 * t)
        elif voice == "pad":
            sample = (0.65 * math.sin(phase) + 0.18 * math.sin(phase * 1.003)
                      + 0.17 * math.sin(phase * 2))
            envelope = min(1, t / 0.27, (length - t) / 0.35)
        else:
            sample = 0.78 * math.sin(phase) + 0.22 * math.sin(phase * 2.01)
            envelope = math.exp(-5 * t)
        edge = min(1, t / 0.013, (length - t) / 0.047)
        buffer[(base + i) % len(buffer)] += sample * volume * envelope * edge


def drum(buffer, start, volume, generator, kick=False):
    offset = round(start * RATE)
    duration = 0.14 if kick else 0.075
    previous = 0.0
    for i in range(round(duration * RATE)):
        t = i / RATE
        if kick:
            sample = math.sin(TAU * (42 * t + 1.9 * (1 - math.exp(-26 * t))))
        else:
            noise = generator.uniform(-1, 1)
            sample = (noise - previous) * 0.42
            previous = noise
        buffer[(offset + i) % len(buffer)] += sample * volume * min(1, t / 0.003) * math.exp(-36 * t)


# The same five-note motif returns at a different pace in each era.
MOTIF = [(0.25, 69), (0.75, 72), (1.5, 76), (2.75, 74), (3.5, 72)]
HARMONY = [
    (38, (53, 57, 60, 64)), (33, (55, 58, 62, 64)),
    (34, (53, 57, 60, 65)), (36, (52, 55, 59, 62)),
    (38, (53, 57, 60, 64)), (41, (53, 57, 59, 64)),
    (34, (53, 57, 62, 64)), (33, (55, 58, 61, 65)),
]
# BPM, chord entrances, bass entrances, kick, snare, lead phrase bars.
ARRANGEMENTS = {
    "garage": (108, (0.5, 1.75, 3), (0, 1.5, 2.5, 3.25),
               (0, 2.5), (1, 3), (0, 2, 8, 12)),
    "startup": (116, (0.75, 1.5, 2.75, 3.5), (0, 0.75, 1.5, 2.25, 3.25),
                (0, 1.5, 2.5), (1, 3), (0, 2, 4, 8, 10, 12)),
    "corporation": (92, (0.5, 2.75), (0, 2.5, 3.5),
                    (0, 2.5), (2,), (2, 6, 10, 14)),
    "singularity": (76, (0, 2.5), (0, 3),
                    (0,), (), (0, 4, 8, 12)),
    "pressure": (132, (0, 1.5, 3), (0, 0.5, 1.5, 2, 2.75, 3.5),
                 (0, 0.75, 2, 3.25), (1, 3), (0, 2, 8, 14)),
}
# Measured per arrangement so the five loops start near the same loudness.
MUSIC_GAIN_DB = {"garage": 3.8, "startup": 2.6, "corporation": 5, "singularity": 6.3, "pressure": 1.4}


def arrangement(theme):
    tempo, keys, bass_steps, kicks, snares, phrases = ARRANGEMENTS[theme]
    beat = 60 / tempo
    count = round(64 * beat * RATE)
    low, harmony, melody = ([0.0] * count for _ in range(3))
    generator = random.Random(2026)
    spacious = theme in {"corporation", "singularity"}
    for bar in range(16):
        bass, chord = HARMONY[bar % len(HARMONY)]
        time = bar * 4 * beat
        for i, entry in enumerate(bass_steps):
            pitch = bass + (12 if i % 4 == 1 else 7 if i % 4 == 3 else 0)
            note(low, time + entry * beat, 0.43, pitch, 0.14, "bass")
        for entry in keys:
            for pitch in chord:
                note(harmony, time + entry * beat, 0.70 if spacious else 0.48,
                     pitch, 0.048 if spacious else 0.042)
        if spacious or bar % 4 == 3:
            for pitch in chord[1:]:
                note(harmony, time, 3.8 * beat, pitch + 12, 0.028, "pad")
        if bar in phrases:
            for entry, pitch in MOTIF:
                if bar % 4 == 2:
                    pitch -= 2
                if theme == "pressure":
                    pitch -= 12
                offset = time + entry * beat
                note(melody, offset, 0.75 if spacious else 0.53, pitch, 0.073, "lead")
                note(melody, offset + 0.75 * beat, 0.53, pitch, 0.023, "lead")
        for entry in kicks:
            drum(low, time + entry * beat, 0.15 if spacious else 0.22, generator, kick=True)
        for entry in snares:
            drum(low, time + entry * beat, 0.10, generator)
        for step in range(8 if not spacious else 4):
            swing = 0.055 if step % 2 else 0
            drum(harmony, time + (step * (1 if spacious else 0.5) + swing) * beat,
                 0.019 if step % 2 else 0.033, generator)
    # Circular taps keep the stereo image and the tails continuous across the loop.
    lag = round(beat * 0.75 * RATE)
    for i, (bass, keys, lead) in enumerate(zip(low, harmony, melody)):
        tail = melody[(i - lag) % count] * 0.19
        yield 0.86 * bass + keys + 0.70 * lead + tail
        yield 0.86 * bass + 0.72 * keys + lead + tail * 0.55


def cue(length, sequence):
    sound = [0.0] * round(length * RATE)
    for offset, pitch, duration, level in sequence:
        note(sound, offset, duration, pitch, level, "lead")
    return sound


def save_mp3(samples, name, temp, bitrate, channels=1, gain_db=0):
    gain = 10 ** (gain_db / 20)
    with wave.open(str(temp), "wb") as wav:
        wav.setparams((channels, 2, RATE, 0, "NONE", "not compressed"))
        wav.writeframes(array("h", (
            int(max(-1, min(1, value * gain)) * 32767) for value in samples
        )).tobytes())
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-i", str(temp), "-map_metadata", "-1",
         "-codec:a", "libmp3lame", "-b:a", bitrate, str(DIST / name)],
        check=True,
    )


# ---------------------------------------------------------------------------
# Слой «пульс тревоги», голоса-писки героев и особые сигналы
# ---------------------------------------------------------------------------

def pressure_layer():
    """Low «lub-dub» pulse; silent edges keep the MP3 loop seamless.

    Phone speakers barely play below ~150 Hz, so the low body carries
    upper harmonics and a soft knock: the pulse stays audible there too.
    """
    length = 1.6
    beat = 0.36
    sound = [0.0] * round(length * RATE)
    for start, level in ((0.08, 0.55), (0.36, 0.38), (0.88, 0.50), (1.16, 0.34)):
        base = round(start * RATE)
        for i in range(round(beat * RATE)):
            t = i / RATE
            pitch = 55 + 20 * math.exp(-30 * t)
            phase = TAU * pitch * t
            sample = (0.62 * math.sin(phase) + 0.22 * math.sin(2 * phase)
                      + 0.12 * math.sin(3 * phase) + 0.07 * math.sin(4 * phase))
            sample += 0.12 * math.sin(TAU * 330 * t) * math.exp(-45 * t)
            # мягкий хвост: без щелчка на обрыве удара
            envelope = min(1, t / 0.012, (beat - t) / 0.06) * math.exp(-9 * t)
            sound[base + i] += sample * level * envelope
    return sound


def blip(buffer, start, pitch, voice):
    """One ≈40 ms syllable of a speaker's original «voice»."""
    frequency = 440 * 2 ** ((pitch - 69) / 12)
    length = {"investor": 0.034, "cat": 0.075, "core": 0.05, "core_glitch": 0.05}.get(voice, 0.042)
    base = round(start * RATE)
    for i in range(round(length * RATE)):
        t = i / RATE
        phase = TAU * frequency * t
        if voice == "guide":  # тёплый альт
            sample = 0.8 * math.sin(phase) + 0.2 * math.sin(2 * phase)
        elif voice == "investor":  # короткий баритон, «квадратный»
            sample = (0.7 * math.sin(phase) + 0.22 * math.sin(3 * phase)
                      + 0.08 * math.sin(5 * phase))
        elif voice == "journalist":  # яркий
            sample = (0.55 * math.sin(phase) + 0.25 * math.sin(2 * phase)
                      + 0.13 * math.sin(3 * phase) + 0.07 * math.sin(4 * phase))
        elif voice == "cat":  # мурлыкающая трель
            glide = TAU * frequency * (t - 1.6 * t * t)
            sample = math.sin(glide) * (0.55 + 0.45 * math.sin(TAU * 34 * t))
        elif voice == "core":  # чистый интервал: квинта
            sample = 0.6 * math.sin(phase) + 0.4 * math.sin(phase * 1.5)
        elif voice == "core_glitch":  # расстроенная квинта, «битый» звук
            hold = math.floor(t * 5333) / 5333
            raw = (0.6 * math.sin(TAU * frequency * hold)
                   + 0.4 * math.sin(TAU * frequency * 1.47 * hold))
            sample = round(raw * 4) / 4
        else:  # нейтральный
            sample = 0.85 * math.sin(phase) + 0.15 * math.sin(3 * phase)
        envelope = min(1, t / 0.004, (length - t) / 0.012)
        buffer[base + i] += sample * 0.32 * envelope


# Speaker role → (base MIDI pitch, two melodic phrase variants).
BLIP_VOICES = {
    "guide": (64, ((0, 2, 4, 2), (0, 3, 2, -1))),
    "investor": (48, ((0, -2, 0), (0, 3, -2))),
    "journalist": (79, ((0, 2, 5, 4), (0, 4, 2, 7))),
    "cat": (74, ((0, 3), (3, 0))),
    "core": (72, ((0, 5, 7, 12), (0, 7, 5, 0))),
    "core_glitch": (66, ((0, 6, 1, 6), (6, 0, 5, -1))),
    "neutral": (67, ((0, 2, 0, -3), (0, -2, 2, 0))),
}


def blip_phrase(voice, steps):
    base, _ = BLIP_VOICES[voice]
    gap = 0.11 if voice == "cat" else 0.075
    sound = [0.0] * round((gap * len(steps) + 0.09) * RATE)
    for i, step in enumerate(steps):
        blip(sound, i * gap, base + step, voice)
    return sound


def relay():
    """Soft modem handshake that ends with a relay click."""
    sound = [0.0] * round(0.95 * RATE)
    for start, pitch, length in ((0.0, 79, 0.12), (0.14, 86, 0.10), (0.27, 79, 0.08),
                                 (0.37, 84, 0.08), (0.47, 81, 0.12)):
        note(sound, start, length, pitch, 0.10, "pad")
    generator = random.Random(7)
    for i in range(round(0.55 * RATE)):
        t = i / RATE
        sound[i] += generator.uniform(-1, 1) * 0.018 * (0.5 + 0.5 * math.sin(TAU * 9 * t))
    click = round(0.66 * RATE)
    for i in range(round(0.06 * RATE)):
        t = i / RATE
        sound[click + i] += (0.5 * math.sin(TAU * 1900 * t) + generator.uniform(-0.4, 0.4)) * 0.22 * math.exp(-90 * t)
        sound[click + i] += math.sin(TAU * 140 * t) * 0.18 * math.exp(-40 * t)
    return sound


def shutdown():
    """Heavy dull switch thud of the Rubilnik protocol."""
    sound = [0.0] * round(0.9 * RATE)
    generator = random.Random(11)
    for i in range(len(sound)):
        t = i / RATE
        body = math.sin(TAU * (34 * t + 30 * (1 - math.exp(-18 * t)) / 18))
        sound[i] += body * 0.5 * min(1, t / 0.003) * math.exp(-5.5 * t)
        if t < 0.03:
            sound[i] += generator.uniform(-1, 1) * 0.25 * math.exp(-120 * t)
    return sound


def teletype():
    """Two-note news jingle over a teletype tick."""
    sound = cue(0.42, [(0, 76, 0.14, 0.22), (0.12, 83, 0.26, 0.20)])
    generator = random.Random(5)
    for start in (0.0, 0.05, 0.10, 0.20, 0.25):
        base = round(start * RATE)
        for i in range(round(0.012 * RATE)):
            sound[base + i] += generator.uniform(-1, 1) * 0.10 * math.exp(-300 * i / RATE)
    return sound


def main():
    force = "--force" in sys.argv[1:]
    cues = {
        "event": (0.26, [(0, 64, 0.13, 0.25), (0.082, 71, 0.17, 0.20)]),
        "decision": (0.29, [(0, 62, 0.12, 0.24), (0.09, 69, 0.19, 0.22)]),
        "hit": (0.13, [(0, 76, 0.12, 0.22)]),
        "miss": (0.19, [(0, 54, 0.17, 0.21), (0.035, 49, 0.14, 0.15)]),
        "success": (0.52, [(0, 62, 0.2, 0.24), (0.095, 69, 0.23, 0.22),
                           (0.20, 74, 0.31, 0.21), (0.20, 78, 0.31, 0.12)]),
        "failure": (0.38, [(0, 64, 0.15, 0.21), (0.11, 58, 0.26, 0.21)]),
    }
    effects = {name: (lambda spec=spec: cue(*spec)) for name, spec in cues.items()}
    effects.update({"relay": relay, "shutdown": shutdown, "teletype": teletype})
    for voice, (_, variants) in BLIP_VOICES.items():
        for index, steps in enumerate(variants):
            effects[f"blip_{voice}_{index}"] = (lambda v=voice, s=steps: blip_phrase(v, s))
    DIST.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as scratch:
        temp = Path(scratch) / "audio.wav"
        for theme in ARRANGEMENTS:
            # музыку теперь делает Lyria (tool/gen_music.py): синтезированную
            # заглушку пишем, только если трека ещё нет
            if (DIST / (theme + ".mp3")).exists():
                continue
            save_mp3(arrangement(theme), theme + ".mp3", temp, "96k",
                     channels=2, gain_db=MUSIC_GAIN_DB[theme])
        if force or not (DIST / "pressure_layer.mp3").exists():
            save_mp3(pressure_layer(), "pressure_layer.mp3", temp, "32k")
        for name, build in effects.items():
            if force or not (DIST / (name + ".mp3")).exists():
                save_mp3(build(), name + ".mp3", temp, "32k" if name.startswith("blip_") else "48k")


if __name__ == "__main__":
    main()
