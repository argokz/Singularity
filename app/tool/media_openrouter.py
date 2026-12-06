"""Export OpenRouter music or cutscenes for Singularity Inc."""

import argparse
import base64
import binascii
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

APP = Path(__file__).resolve().parents[1]
API = "https://openrouter.ai/api/v1"
MUSIC_MODEL = "google/lyria-3-clip-preview"
VIDEO_MODEL = "google/veo-3.1-fast"
REPLAY_MODEL = "google/veo-3.1-lite"
REPLAY_SLOTS = {"region_capture", "rack_burnout"}
CONTEXT_MUSIC = {
    "planning": "72 BPM. Slow, restrained and spacious. Low legato cellos, soft sustained analog tones, "
                "isolated felt piano notes and a warm distant low horn. No drums. Gentle crescendo and release. ",
    "action": "144 BPM. Urgent momentum and clear downbeat. Sixteenth-note hybrid string and synth ostinato, "
              "short low-brass punches and measured cinematic toms. Immediate sustained pulse. ",
    "pressure": "94 BPM with a heavy half-time pulse. Bowed low strings, deep analog bass pulse and sparse "
                "distant timpani. Rising chromatic inner voices with restrained brass swells. ",
}
MUSIC = {
    "garage": "108 BPM. Syncopated electric piano, warm picked bass, and dusty drums in a rainy garage.",
    "startup": "116 BPM. Energetic muted bass, staccato electric piano, and crisp syncopated drums.",
    "corporation": "92 BPM. Sparse half-time percussion, dark synth pads, and electric piano with space between phrases.",
    "singularity": "76 BPM. Wide warm synth pads, an exposed piano motif, and a quiet low pulse.",
    **CONTEXT_MUSIC,
}
VIDEO = {
    "garage": "Rain flickers outside a cramped garage. Turquoise rings pulse around a tiny black AI core. "
              "Slow camera push over an unfolded transit map.",
    "startup": "At a rainy city office, two folded transit plans slide onto a desk under a cobalt lamp. "
               "The camera glides towards moving city lights outside the window.",
    "corporation": "Turquoise server racks reflect in a glass corridor. A dashboard with abstract, unlabelled dots "
                   "drops one night route from its glowing transit map. Slow camera push.",
    "singularity": "Earth turns beneath the windows of an orbital deck. A ring of warm light closes around "
                  "a small black AI core and settles into a steady glow.",
    "region_capture": "High oblique view of a fictional district map. A single turquoise wave advances across "
                      "the district. Its lights turn on and settle into a readable network. Clear payoff and steady camera.",
    "rack_burnout": "Server racks in a graphite equipment room. One amber warning light, then a brief electrical "
                    "flash inside a single rack and a few sparks. That rack goes dark. The others stay on. No people.",
}
MAX_VIDEO_BYTES = 64 * 1024 * 1024
MAX_AUDIO_CHARS = 32 * 1024 * 1024


def music_payload(model, prompt):
    return {
        "model": model,
        "messages": [{"role": "user", "content": prompt}],
        "modalities": ["text", "audio"],
        "audio": {"format": "pcm16", "voice": "alloy"},
        "stream": True,
    }


def video_payload(model, prompt, duration, frame_url=None):
    result = {
        "model": model, "prompt": prompt, "aspect_ratio": "16:9",
        "duration": duration, "resolution": "720p", "generate_audio": False,
    }
    if frame_url:
        if urlsplit(frame_url).scheme != "https" or not urlsplit(frame_url).hostname:
            raise ValueError("URL первого кадра должен начинаться с https://.")
        result["frame_images"] = [{
            "type": "image_url",
            "image_url": {"url": frame_url},
            "frame_type": "first_frame",
        }]
    return result


def request(path, key, payload=None, accept="application/json"):
    headers = {"Accept": accept}
    body = None
    if payload is not None:
        headers["Content-Type"] = "application/json"
        body = json.dumps(payload).encode()
    req = Request(API + path, data=body, headers=headers)
    # Content downloads may redirect to a signed CDN URL.
    req.add_unredirected_header("Authorization", f"Bearer {key}")
    try:
        return urlopen(req, timeout=120)
    except HTTPError as error:
        detail = error.read(4096).decode("utf-8", errors="replace")
        try:
            detail = json.loads(detail).get("error", {}).get("message", "")
        except (AttributeError, ValueError):
            detail = ""
        raise RuntimeError(
            f"OpenRouter HTTP {error.code}. {str(detail).replace(key, '[скрыто]')[:350]}"
        ) from None


def json_request(path, key, payload=None):
    with request(path, key, payload) as response:
        return json.load(response)


def decode_music(lines):
    chunks = []
    size = 0
    complete = False
    for line in lines:
        line = line.strip()
        if not line.startswith(b"data:"):
            continue
        data = line[5:].strip()
        if data == b"[DONE]":
            complete = True
            break
        event = json.loads(data)
        if event.get("error"):
            raise RuntimeError("OpenRouter завершил аудиопоток с ошибкой.")
        for choice in event.get("choices", []):
            reason = choice.get("finish_reason")
            if reason not in (None, "stop"):
                raise RuntimeError(f"Генерация аудио прервана ({reason}).")
            complete = complete or reason == "stop"
            audio = choice.get("delta", {}).get("audio") or {}
            fragment = audio.get("data")
            if fragment:
                size += len(fragment)
                if size > MAX_AUDIO_CHARS:
                    raise RuntimeError("Аудио превышает лимит размера.")
                chunks.append(fragment)
    if not complete or not chunks:
        raise RuntimeError("OpenRouter не вернул завершённую аудиодорожку.")
    try:
        return base64.b64decode("".join(chunks), validate=True)
    except binascii.Error:
        return b"".join(base64.b64decode(chunk, validate=True) for chunk in chunks)


def download_video(path, payload, key, job_id):
    if job_id is None:
        job_id = json_request("/videos", key, payload)["id"]
    if not re.fullmatch(r"[A-Za-z0-9_-]+", job_id):
        raise ValueError("Некорректный идентификатор видеозадания.")
    print(f"Задание OpenRouter {job_id}", flush=True)
    endpoint = f"/videos/{job_id}"
    deadline = time.monotonic() + 12 * 60
    while time.monotonic() < deadline:
        result = json_request(endpoint, key)
        status = result.get("status")
        if status == "completed":
            with request(endpoint + "/content?index=0", key, accept="video/mp4") as response:
                with path.open("wb") as media:
                    received = 0
                    while chunk := response.read(1024 * 1024):
                        received += len(chunk)
                        if received > MAX_VIDEO_BYTES:
                            raise RuntimeError("Видео превышает лимит размера.")
                        media.write(chunk)
            return
        if status not in {"pending", "in_progress"}:
            raise RuntimeError(f"Задание {job_id} завершилось со статусом {status}.")
        time.sleep(15)
    raise RuntimeError(f"Задание ещё выполняется. Повторите команду с --job-id {job_id}.")


def audio_input(path, model):
    # Lyria can return an encoded file even when PCM was requested.
    probe = subprocess.run(
        ["ffprobe", "-v", "error", "-protocol_whitelist", "file,pipe", "-select_streams", "a:0", "-show_entries",
         "format=duration", "-of", "default=nw=1:nk=1", str(path)],
        capture_output=True, text=True, check=False,
    )
    if probe.returncode == 0:
        try:
            return [], float(probe.stdout.strip())
        except ValueError:
            pass
    rate, channels = (48000, 2) if model.startswith("google/lyria-") else (24000, 1)
    return ["-f", "s16le", "-ar", str(rate), "-ac", str(channels)], path.stat().st_size / (2 * channels * rate)


def encode_music(path, output, model):
    raw_options, duration = audio_input(path, model)
    duration = min(duration, 90)
    if duration < 5:
        raise RuntimeError("Дорожка короче пяти секунд.")
    seam = 0.28
    filters = (
        "[0:a]asplit=3[mid][head][tail];"
        f"[mid]atrim={seam}:{duration - seam},asetpts=N/SR/TB[m];"
        f"[head]atrim=0:{seam},asetpts=N/SR/TB[h];"
        f"[tail]atrim={duration - seam}:{duration},asetpts=N/SR/TB[t];"
        f"[t][h]acrossfade=d={seam}[join];"
        "[m][join]concat=n=2:v=0:a=1,loudnorm=I=-21:TP=-2:LRA=9[score]"
    )
    subprocess.run(
        ["ffmpeg", "-v", "error", "-protocol_whitelist", "file,pipe", *raw_options, "-i", str(path),
         "-filter_complex", filters, "-map", "[score]", "-map_metadata", "-1",
         "-ac", "2", "-ar", "44100", "-codec:a", "libmp3lame", "-b:a", "96k", str(output)],
        check=True,
    )


def encode_video(path, output):
    subprocess.run(
        ["ffmpeg", "-v", "error", "-protocol_whitelist", "file,pipe", "-i", str(path), "-map", "0:v:0", "-an",
         "-t", "12", "-vf",
         "scale=960:540:force_original_aspect_ratio=decrease:force_divisible_by=2,"
         "pad=960:540:(ow-iw)/2:(oh-ih)/2,fps=24",
         "-map_metadata", "-1", "-c:v", "libx264", "-crf", "24", "-pix_fmt", "yuv420p",
         "-movflags", "+faststart", str(output)],
        check=True,
    )


def command():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="kind", required=True)
    for kind, presets in (("music", MUSIC), ("scene", VIDEO)):
        branch = commands.add_parser(kind)
        branch.add_argument("slot", choices=presets)
        branch.add_argument("--model")
        branch.add_argument("--prompt-file", type=Path)
        branch.add_argument("--apply", action="store_true", help="Записать готовый ассет в игру.")
        branch.add_argument("--dry-run", action="store_true", help="Показать запрос без вызова API.")
        if kind == "scene":
            branch.add_argument("--duration", type=int, choices=range(1, 13))
            branch.add_argument("--frame-url")
            branch.add_argument("--job-id", help="Скачать ранее запущенное задание.")
    return parser.parse_args()


def main():
    args = command()
    music = args.kind == "music"
    replay = args.slot in REPLAY_SLOTS
    default_video_model = REPLAY_MODEL if replay else VIDEO_MODEL
    model = args.model or (MUSIC_MODEL if music else default_video_model)
    if music and args.slot in CONTEXT_MUSIC:
        prompt = (
            "Compose an original hybrid orchestral game score loop. D minor with a recurring D–A–C–F motif. "
            + CONTEXT_MUSIC[args.slot] +
            "Continuous flow with comparable texture at the beginning and end. No vocals, count-in, or ending flourish."
        )
    elif music:
        prompt = (
            f"Original instrumental strategy game loop. {MUSIC[args.slot]} "
            "D minor, a recognizable A–C–E–D–C motif. Maintain a steady groove from first to last beat. "
            "No speech, singing, lead vocal, count-in, or ending flourish. Background mix with room for dialogue."
        )
    else:
        prompt = (
            f"Original hand-inked comic cutscene for Singularity Inc. {VIDEO[args.slot]} "
            "Ivory paper, dense graphite blacks, teal highlights and raspberry accents. "
            "Cinematic widescreen composition, clear silhouettes, calm movement. No lettering or logos."
        )
    if args.prompt_file:
        prompt = args.prompt_file.read_text(encoding="utf-8").strip()
        if not prompt:
            raise ValueError("В файле нет промпта.")
    payload = music_payload(model, prompt) if music else video_payload(
        model, prompt, args.duration or (4 if replay else 6), args.frame_url)
    directory = APP / ("assets" if args.apply else "build/generated_media")
    output = directory / ("audio" if music else "cutscenes") / (
        args.slot + (".mp3" if music else ".mp4")
    )
    if args.dry_run:
        print(f"Файл: {output}")
        print(f"Задание: {args.job_id}" if not music and args.job_id else json.dumps(payload, indent=2, ensure_ascii=False))
        return
    key = os.environ.get("OPENROUTER_API_KEY", "").strip()
    if not key:
        raise RuntimeError("Задайте OPENROUTER_API_KEY в окружении.")
    if not shutil.which("ffmpeg") or (music and not shutil.which("ffprobe")):
        raise RuntimeError("Для подготовки ассетов нужны ffmpeg и ffprobe.")
    output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output.parent) as scratch:
        raw = Path(scratch) / "download"
        encoded = Path(scratch) / output.name
        if music:
            with request("/chat/completions", key, payload, accept="text/event-stream") as response:
                raw.write_bytes(decode_music(response))
            encode_music(raw, encoded, model)
        else:
            download_video(raw, payload, key, args.job_id)
            encode_video(raw, encoded)
        encoded.replace(output)
    print(f"Готово. {output}")


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, ValueError, KeyError, OSError, URLError, subprocess.CalledProcessError) as failure:
        sys.exit(str(failure))
