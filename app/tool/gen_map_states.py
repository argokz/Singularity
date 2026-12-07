#!/usr/bin/env python3
"""Плашки «перемен мира» на карте: итог дела о вечернем рейсе.

Три маленькие иллюстрации для родного города (эпизод ночного рейса 4):

  lit_stop      — освещённая остановка: вечерний рейс нашли и пустили;
  closed_stop   — очередь у закрытой остановки: отчёт приняли как есть;
  hearing       — жители на городских слушаниях с водителем.

Модель картинок рисует их по образцу арта сцен из игры
(assets/art/scenes/*.webp), чтобы стиль совпадал с остальными
иллюстрациями. Результат: assets/art/map/<имя>.webp, 384×256.

Ключ — OPENROUTER_API_KEY из server/.env, в вывод не попадает.

  python3 tool/gen_map_states.py               # все, кроме готовых
  python3 tool/gen_map_states.py --only hearing --force
"""
import argparse
import base64
import io
import json
import pathlib
import sys
import urllib.error
import urllib.request

from PIL import Image

APP = pathlib.Path(__file__).resolve().parent.parent
ROOT = APP.parent
SCENES = APP / 'assets' / 'art' / 'scenes'
OUT = APP / 'assets' / 'art' / 'map'
IMAGE_MODEL = 'google/gemini-nano-banana-2.1'
SIZE = (384, 256)

STYLE = ('Bold manga/comic illustration with thick ink outlines, halftone dots, flat vivid colors '
         '(acid yellow, teal, magenta on dark ink), 3:2 frame, simple readable composition that still '
         'reads as a tiny map badge, family-friendly (10+), gentle mood, no violence. '
         'No text, no letters, no numbers, no signs with writing, no logos, no watermark, no real brands.')

# имя → (арт-образец, сцена)
STATES = {
    'lit_stop': (
        'scene_garage.webp',
        'A small city bus stop at late evening glowing with warm golden light under a lamp; a friendly '
        'evening bus with lit windows pulls up; a few residents (a grandmother, a student with a backpack, '
        'a parent with a child) happily board. Teal night sky with a few stars.',
    ),
    'closed_stop': (
        'scene_office.webp',
        'A quiet city bus stop at evening where the stop shelter is dark and closed with a plain striped '
        'barrier tape (no writing); a calm line of residents waits patiently in the cold blue light, '
        'one checks a watch, one holds a thermos; no bus in sight. Slightly sad but gentle mood.',
    ),
    'hearing': (
        'scene_office.webp',
        'A small town-hall hearing room in the evening: residents sit on chairs facing a long table; a bus '
        'driver in a simple uniform cap stands and points to a big paper route map pinned on a board '
        '(lines and dots only, no writing); people listen and nod. Warm, hopeful, civic mood.',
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
    try:
        with urllib.request.urlopen(req, timeout=300) as r:
            return json.load(r)
    except urllib.error.HTTPError as error:
        detail = error.read(400).decode('utf-8', errors='replace').replace(key, '[скрыто]')
        raise RuntimeError(f'HTTP {error.code}: {detail}') from None


def draw(key: str, art: str, scene: str) -> Image.Image:
    ref = (SCENES / art).read_bytes()
    data = post(key, '/api/v1/images', {
        'model': IMAGE_MODEL,
        'prompt': f'Using the reference only for art style and palette, draw a new scene: {scene} {STYLE}',
        'input_references': [{'type': 'image_url', 'image_url': {
            'url': 'data:image/webp;base64,' + base64.b64encode(ref).decode()}}],
        'aspect_ratio': '3:2',
        'response_format': 'b64_json',
    })
    raw = base64.b64decode(data['data'][0]['b64_json'])
    img = Image.open(io.BytesIO(raw)).convert('RGB')
    # обрезка по центру до 3:2, затем уменьшение
    w, h = img.size
    target = SIZE[0] / SIZE[1]
    if w / h > target:
        nw = round(h * target)
        img = img.crop(((w - nw) // 2, 0, (w - nw) // 2 + nw, h))
    else:
        nh = round(w / target)
        img = img.crop((0, (h - nh) // 2, w, (h - nh) // 2 + nh))
    return img.resize(SIZE, Image.LANCZOS)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('--only', help='имена через запятую')
    ap.add_argument('--force', action='store_true')
    args = ap.parse_args()
    only = set(args.only.split(',')) if args.only else None
    OUT.mkdir(parents=True, exist_ok=True)
    key = None
    for name, (art, scene) in STATES.items():
        if only and name not in only:
            continue
        out = OUT / f'{name}.webp'
        if out.exists() and not args.force:
            print('есть', out.relative_to(APP))
            continue
        key = key or api_key()
        try:
            draw(key, art, scene).save(out, 'WEBP', quality=82)
        except Exception as e:  # noqa: BLE001 — продолжаем с остальными
            print('ОШИБКА', name, type(e).__name__, str(e)[:200])
            continue
        print('готово', out.relative_to(APP), out.stat().st_size // 1024, 'КБ')


if __name__ == '__main__':
    main()
