#!/usr/bin/env python3
"""Лейтмотив ночного рейса: три стингера на одних и тех же трёх нотах.

Мотив — A4 · D5 · F#5 (ля · ре · фа-диез: «огонёк зажёгся»).

  motif_piano.mp3    — гараж, вопрос наставницы: одинокое фортепиано
                       играет две ноты мотива и вместо третьей зависает
                       на вопросительной ми (E5);
  motif_strings.mp3  — проверка «Дела агента»: пульсирующие струнные
                       подхватывают те же две ноты, снова не доходя
                       до третьей;
  motif_full.mp3     — освещённая остановка: мотив целиком (A4 · D5 · F#5)
                       фортепиано со струнными и колокольчиком на мажорном
                       аккорде ре.

Синтез в духе tool/generate_audio.py (чистый Python + ffmpeg/libmp3lame),
моно mp3 80 кбит/с в assets/audio/. Готовые файлы не перезаписываются
без --force.

  python3 tool/gen_motif.py [--force]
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
TAU = math.tau
DIST = Path(__file__).resolve().parents[1] / "assets" / "audio"

# Три ноты мотива (MIDI) и «вопросительная» нота вместо третьей.
MOTIF = (69, 74, 78)
QUESTION = 76


def hz(pitch):
    return 440 * 2 ** ((pitch - 69) / 12)


def blank(seconds):
    return [0.0] * round(seconds * RATE)


def piano(buf, start, length, pitch, level):
    """Мягкое фортепиано: обертоны с разным затуханием и стук молоточка."""
    f = hz(pitch)
    base = round(start * RATE)
    noise = random.Random(pitch)
    partials = ((1, 1.0, 2.2), (2, 0.42, 3.4), (3, 0.18, 4.8), (4, 0.08, 6.5), (5, 0.04, 8.0))
    for i in range(round(length * RATE)):
        if base + i >= len(buf):
            break
        t = i / RATE
        s = 0.0
        for n, amp, decay in partials:
            # лёгкая негармоничность струны
            s += amp * math.sin(TAU * f * n * (1 + 0.0004 * n * n) * t) * math.exp(-decay * t)
        if t < 0.012:
            s += noise.uniform(-1, 1) * 0.12 * (1 - t / 0.012)
        edge = min(1, t / 0.004, (length - t) / 0.08)
        buf[base + i] += s * level * edge


def strings(buf, start, length, pitch, level, pulse=0.0, attack=0.18):
    """Струнные: пила из обертонов, вибрато; [pulse] — частота «пульса» (Гц)."""
    f = hz(pitch)
    base = round(start * RATE)
    for i in range(round(length * RATE)):
        if base + i >= len(buf):
            break
        t = i / RATE
        vib = 1 + 0.0035 * math.sin(TAU * 5.3 * t) * min(1, t / 0.4)
        phase = TAU * f * vib * t
        s = sum(math.sin(phase * n) / n for n in range(1, 7)) * 0.55
        # второй голос чуть расстроен — «группа», а не одна скрипка
        s += sum(math.sin(phase * 1.004 * n) / n for n in range(1, 5)) * 0.3
        env = min(1, t / attack, (length - t) / 0.35)
        if pulse:
            env *= 0.45 + 0.55 * (0.5 + 0.5 * math.cos(TAU * pulse * t)) ** 2
        buf[base + i] += s * level * max(0, env)


def bell(buf, start, length, pitch, level):
    f = hz(pitch)
    base = round(start * RATE)
    for i in range(round(length * RATE)):
        if base + i >= len(buf):
            break
        t = i / RATE
        s = (math.sin(TAU * f * t) + 0.5 * math.sin(TAU * f * 2.76 * t) * math.exp(-4 * t)
             + 0.25 * math.sin(TAU * f * 5.4 * t) * math.exp(-7 * t))
        buf[base + i] += s * level * math.exp(-2.6 * t) * min(1, t / 0.002)


def room(buf, taps=((0.083, 0.22), (0.131, 0.15), (0.197, 0.1), (0.29, 0.06))):
    """Пара отражений: звук не «сухой», но без хвоста, который режет файл."""
    out = list(buf)
    for delay, gain in taps:
        d = round(delay * RATE)
        for i in range(d, len(buf)):
            out[i] += buf[i - d] * gain
    return out


def normalize(buf, peak=0.5):
    top = max(abs(x) for x in buf) or 1
    return [x * peak / top for x in buf]


def motif_piano():
    """Гараж: A4 · D5 · … E5? — две ноты мотива и вопрос."""
    a, d, _ = MOTIF
    buf = blank(3.4)
    piano(buf, 0.05, 1.4, a, 0.5)
    piano(buf, 0.62, 1.6, d, 0.5)
    piano(buf, 1.45, 1.9, QUESTION, 0.34)  # тише: «а дальше?»
    piano(buf, 1.45, 1.9, a - 12, 0.16)
    return room(buf)


def motif_strings():
    """Проверка: пульсирующие струнные, A4 · D5 дважды, зависание на E5."""
    a, d, _ = MOTIF
    buf = blank(5.0)
    beat = 0.5
    strings(buf, 0.0, 4.9, 50, 0.10, pulse=4)  # ре в басу, пульс восьмыми
    strings(buf, 0.0, 4.9, 57, 0.07, pulse=4)
    for k in range(2):
        t = k * 4 * beat
        strings(buf, t, 0.95, a, 0.12, pulse=4, attack=0.06)
        strings(buf, t + 2 * beat, 1.0, d, 0.12, pulse=4, attack=0.06)
    strings(buf, 8 * beat, 0.9, QUESTION, 0.11, pulse=4, attack=0.1)
    return room(buf)


def motif_full():
    """Остановка зажглась: A4 · D5 · F#5 целиком на аккорде ре мажор."""
    a, d, fs = MOTIF
    buf = blank(5.6)
    piano(buf, 0.05, 1.3, a, 0.42)
    piano(buf, 0.55, 1.4, d, 0.42)
    piano(buf, 1.05, 3.2, fs, 0.48)
    strings(buf, 0.0, 1.05, a - 12, 0.05, attack=0.3)
    for p in (50, 57, 62, 66):  # ре мажор
        strings(buf, 1.0, 4.4, p, 0.055, attack=0.25)
    strings(buf, 1.05, 4.3, fs, 0.06, attack=0.2)
    bell(buf, 1.05, 3.0, fs + 12, 0.16)
    bell(buf, 1.75, 2.5, d + 12, 0.08)
    return room(buf)


STINGERS = {
    "motif_piano": motif_piano,
    "motif_strings": motif_strings,
    "motif_full": motif_full,
}


def save_mp3(samples, path, temp):
    with wave.open(str(temp), "wb") as wav:
        wav.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        wav.writeframes(array("h", (int(max(-1, min(1, v)) * 32767) for v in samples)).tobytes())
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-i", str(temp), "-map_metadata", "-1",
         "-ac", "1", "-codec:a", "libmp3lame", "-b:a", "80k", str(path)],
        check=True,
    )


def main():
    force = "--force" in sys.argv[1:]
    DIST.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as scratch:
        temp = Path(scratch) / "motif.wav"
        for name, build in STINGERS.items():
            out = DIST / f"{name}.mp3"
            if out.exists() and not force:
                print("есть", out.name)
                continue
            save_mp3(normalize(build()), out, temp)
            print("готово", out.name, out.stat().st_size // 1024, "КБ")


if __name__ == "__main__":
    main()
