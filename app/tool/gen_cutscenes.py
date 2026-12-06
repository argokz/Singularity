#!/usr/bin/env python3
"""Кат-сцены через OpenRouter: первый кадр + короткое видео.

1. Первый кадр 16:9 рисует модель картинок по образцу арта сцены из игры
   (assets/art/scenes/...), чтобы стиль совпадал с иллюстрациями.
2. Видео-модель (Veo 3.1 Lite, 720p, без звука — в игре своя музыка)
   оживляет этот кадр на 6 секунд.
3. ffmpeg приводит ролик к формату остальных кат-сцен: 960×540, 24 к/с,
   без звука → assets/cutscenes/<имя>.mp4.

Ключ — OPENROUTER_API_KEY из server/.env, в вывод не попадает.

  python3 tool/gen_cutscenes.py --only startup
  python3 tool/gen_cutscenes.py              # все, кроме готовых
"""
import argparse
import base64
import io
import json
import pathlib
import subprocess
import sys
import tempfile
import time
import urllib.request

from PIL import Image

APP = pathlib.Path(__file__).resolve().parent.parent
ROOT = APP.parent
SCENES = APP / 'assets' / 'art' / 'scenes'
OUT = APP / 'assets' / 'cutscenes'
IMAGE_MODEL = 'google/gemini-nano-banana-2.1'
VIDEO_MODEL = 'google/veo-3.1-lite'

STYLE = ('Bold manga/comic illustration with thick ink outlines, halftone dots, flat vivid colors '
         '(acid yellow, teal, magenta on dark ink), cinematic 16:9 frame, family-friendly (10+). '
         'No text, no letters, no logos, no watermark, no real brands.')

# имя ролика → (арт-образец, кадр, движение)
CUTSCENES = {
    'startup': (
        'scene_office.webp',
        'A small startup office at night: a desk with a contract and a pen, a glowing holographic map of two '
        'small cities above the desk, a friendly AI core (a dark sphere with a teal ring and a simple smiling '
        'face) floating on a monitor.',
        'Slow camera push-in; the two cities on the hologram light up one after another with bus routes '
        'drawing between them; the pen gently signs the contract; soft screen glow flickers.',
    ),
    'corporation': (
        'scene_datacenter.webp',
        'A huge glassy corporate data center at night with rows of server racks; a big wall screen shows a '
        'city bus route map where one night route line flickers and breaks; a notebook and a cup on a railing '
        'in the foreground.',
        'Slow dolly along the server racks with blinking lights; on the wall screen the broken night route '
        'glitches, then redraws itself correctly in teal; subtle halftone shimmer.',
    ),
    'singularity': (
        'scene_singularity.webp',
        'A rooftop above a glowing city at dawn; a giant holographic globe with a network of light lines; '
        'in front of it a big plain red round button with NO text, letters or symbols on it, under a glass dome on a pedestal.',
        'Slow orbit around the globe as light lines spread over all continents; dawn light rises; the camera '
        'ends on the plain red button under the glass dome (no text on it), calm and solemn.',
    ),
    'victory': (
        'scene_singularity.webp',
        'A friendly AI core (dark sphere, teal ring, smiling face) hovering above a peaceful city at sunrise; '
        'people on rooftops and in windows wave; buses and trains move along glowing routes.',
        'Gentle rise of the camera into the sunrise; the AI core spins its ring and smiles; city lights '
        'switch from night to day in a wave; confetti-like halftone sparkles.',
    ),
    'shutdown': (
        'scene_garage.webp',
        'An old garage workshop at night full of monitors and cables; in the center a small AI core '
        '(dark sphere, teal ring, sleepy face) on a desk; on the wall a big old-fashioned power switch lever.',
        'A hand pulls the big wall switch down; the monitors go dark one by one; the AI core ring slows and '
        'dims, its face closes its eyes peacefully; a cat sits beside it. Gentle, not scary.',
    ),
}


def api_key() -> str:
    for line in (ROOT / 'server' / '.env').read_text(encoding='utf-8').splitlines():
        if line.startswith('OPENROUTER_API_KEY='):
            key = line.split('=', 1)[1].strip()
            if key:
                return key
    sys.exit('Нет OPENROUTER_API_KEY в server/.env')


def post(key: str, path: str, body: dict) -> dict:
    req = urllib.request.Request(
        f'https://openrouter.ai{path}',
        data=json.dumps(body).encode(),
        headers={'Authorization': f'Bearer {key}', 'Content-Type': 'application/json'},
    )
    with urllib.request.urlopen(req, timeout=300) as r:
        return json.load(r)


def get(key: str, url: str) -> bytes:
    req = urllib.request.Request(url, headers={'Authorization': f'Bearer {key}'})
    with urllib.request.urlopen(req, timeout=300) as r:
        return r.read()


def first_frame(key: str, art: str, scene: str) -> bytes:
    ref = (SCENES / art).read_bytes()
    data = post(key, '/api/v1/images', {
        'model': IMAGE_MODEL,
        'prompt': f'Using the reference only for art style and palette, draw a new scene: {scene} {STYLE}',
        'input_references': [{'type': 'image_url', 'image_url': {
            'url': 'data:image/webp;base64,' + base64.b64encode(ref).decode()}}],
        'aspect_ratio': '16:9',
        'response_format': 'b64_json',
    })
    raw = base64.b64decode(data['data'][0]['b64_json'])
    img = Image.open(io.BytesIO(raw)).convert('RGB').resize((1280, 720), Image.LANCZOS)
    buf = io.BytesIO()
    img.save(buf, 'PNG')
    return buf.getvalue()


def animate(key: str, frame: bytes, scene: str, motion: str) -> bytes:
    job = post(key, '/api/v1/videos', {
        'model': VIDEO_MODEL,
        'prompt': f'{scene} Motion: {motion} Keep the exact comic art style of the first frame. {STYLE}',
        'duration': 6,
        'resolution': '720p',
        'aspect_ratio': '16:9',
        'generate_audio': False,
        'frame_images': [{'type': 'image_url', 'frame_type': 'first_frame', 'image_url': {
            'url': 'data:image/png;base64,' + base64.b64encode(frame).decode()}}],
    })
    polling = job['polling_url']
    for _ in range(120):  # до 20 минут
        time.sleep(10)
        status = json.loads(get(key, polling))
        state = status.get('status')
        if state == 'completed':
            return get(key, status['unsigned_urls'][0])
        if state in ('failed', 'cancelled', 'expired'):
            raise RuntimeError(f'видео: {state} {str(status.get("error", ""))[:200]}')
    raise RuntimeError('видео: не дождались')


def encode(video: bytes, out: pathlib.Path) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        src = pathlib.Path(tmp) / 'src.mp4'
        src.write_bytes(video)
        subprocess.run(
            ['ffmpeg', '-y', '-v', 'error', '-i', str(src), '-an', '-vf', 'scale=960:540,fps=24',
             '-c:v', 'libx264', '-preset', 'slow', '-crf', '26', '-pix_fmt', 'yuv420p',
             '-movflags', '+faststart', '-map_metadata', '-1', str(out)],
            check=True)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('--only', help='имена через запятую')
    ap.add_argument('--force', action='store_true')
    ap.add_argument('--frames-dir', help='куда сохранить первые кадры для просмотра')
    args = ap.parse_args()
    only = set(args.only.split(',')) if args.only else None
    key = api_key()
    for name, (art, scene, motion) in CUTSCENES.items():
        if only and name not in only:
            continue
        out = OUT / f'{name}.mp4'
        if out.exists() and not args.force:
            print('есть', out.relative_to(APP))
            continue
        try:
            frame = first_frame(key, art, scene)
            if args.frames_dir:
                pathlib.Path(args.frames_dir, f'{name}.png').write_bytes(frame)
            video = animate(key, frame, scene, motion)
            encode(video, out)
        except Exception as e:  # noqa: BLE001 — продолжаем с остальными
            print('ОШИБКА', name, type(e).__name__, str(e)[:200])
            continue
        print('готово', out.relative_to(APP), out.stat().st_size // 1024, 'КБ')


if __name__ == '__main__':
    main()
