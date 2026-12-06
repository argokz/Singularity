"""Build the original Singularity Inc. soundtrack and cues with FFmpeg.

Run from any directory with Python 3 and ffmpeg (libmp3lame) installed.
"""
import math
import random
import subprocess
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


def main():
    cues = {
        "event": (0.26, [(0, 64, 0.13, 0.25), (0.082, 71, 0.17, 0.20)]),
        "decision": (0.29, [(0, 62, 0.12, 0.24), (0.09, 69, 0.19, 0.22)]),
        "hit": (0.13, [(0, 76, 0.12, 0.22)]),
        "miss": (0.19, [(0, 54, 0.17, 0.21), (0.035, 49, 0.14, 0.15)]),
        "success": (0.52, [(0, 62, 0.2, 0.24), (0.095, 69, 0.23, 0.22),
                           (0.20, 74, 0.31, 0.21), (0.20, 78, 0.31, 0.12)]),
        "failure": (0.38, [(0, 64, 0.15, 0.21), (0.11, 58, 0.26, 0.21)]),
    }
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
        for name, (length, sequence) in cues.items():
            save_mp3(cue(length, sequence), name + ".mp3", temp, "48k")


if __name__ == "__main__":
    main()
