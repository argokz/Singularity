#!/usr/bin/env python3
"""Портреты героев кампании под каждую страну через OpenRouter.

Берёт исходный портрет роли (irina/mark/sofia) как образец стиля и просит
модель перерисовать человека под страну, сохранив рисовку, позу, одежду,
предмет в руках и фон. Результат: assets/art/characters/<страна>/<роль>.webp
(384×384), которые игра подхватывает сама (CastPortrait).

Ключ берётся из server/.env (OPENROUTER_API_KEY) и никуда не печатается.

  python3 tool/gen_portraits.py --dry-run          # показать промпты
  python3 tool/gen_portraits.py --only kz          # одна страна
  python3 tool/gen_portraits.py                    # все, кроме готовых
"""
import argparse
import base64
import io
import json
import pathlib
import sys
import urllib.request

from PIL import Image

APP = pathlib.Path(__file__).resolve().parent.parent
ROOT = APP.parent
CHARS = APP / 'assets' / 'art' / 'characters'
MODEL = 'google/gemini-nano-banana-2.1'

# роль → (исходный портрет, что сохранить)
ROLES = {
    'guide': ('irina.webp', 'the glasses on a cord, the red work jacket, the turtleneck and the folded bus route map in her hands'),
    'investor': ('mark.webp', 'the navy suit, pink shirt, loose orange tie, pocket square and the pen signing a paper'),
    'journalist': ('sofia.webp', 'the dark coat, teal scarf, hair clip and the small notebook in her hand'),
}

# страна → роль → кто изображён (уважительно, без карикатуры)
PEOPLE = {
    'kz': {
        'guide': 'Dinara, a Kazakh woman in her late 40s, dark hair with a few grey strands tied back, kind tired eyes',
        'investor': 'Yerlan, a Kazakh man around 50, short dark hair greying at the temples, neat moustache',
        'journalist': 'Kamila, a young Kazakh woman around 28, black bob haircut, sharp attentive look',
    },
    'uz': {
        'guide': 'Madina, an Uzbek woman in her late 40s, dark wavy hair, warm confident smile',
        'investor': 'Bakhtiyor, an Uzbek man around 50, short black hair with grey, trimmed moustache',
        'journalist': 'Lola, a young Uzbek woman around 28, long dark hair in a low ponytail, curious eyes',
    },
    'us': {
        'guide': 'Linda, an African-American woman in her late 40s, natural curly hair with grey streaks',
        'investor': 'Jake, a white American man around 50, sandy hair greying, clean-shaven, confident grin',
        'journalist': 'Emily, a young Latina American woman around 28, dark bob haircut, freckles',
    },
    'br': {
        'guide': 'Ana, a Brazilian woman in her late 40s, warm brown skin, curly dark hair with grey',
        'investor': 'Rafael, a Brazilian man around 50, tanned, wavy dark hair greying, short beard',
        'journalist': 'Julia, a young Brazilian woman around 28, light brown skin, dark bob haircut',
    },
    'de': {
        'guide': 'Helga, a German woman in her late 40s, short ash-blonde hair, practical look',
        'investor': 'Jonas, a German man around 50, light brown hair greying, short stubble',
        'journalist': 'Lena, a young German woman around 28, straight light-brown bob, freckles',
    },
    'jp': {
        'guide': 'Yuko, a Japanese woman in her late 40s, dark hair in a low bun with grey strands',
        'investor': 'Hiroshi, a Japanese man around 50, neat black hair greying at the sides, no moustache',
        'journalist': 'Miki, a young Japanese woman around 28, black bob haircut with bangs',
    },
    'kr': {
        'guide': 'Min-young, a Korean woman in her late 40s, dark shoulder-length hair, gentle smile',
        'investor': 'Jun-ho, a Korean man around 50, styled black hair with grey, clean-shaven',
        'journalist': 'So-hee, a young Korean woman around 28, black bob haircut, determined look',
    },
    'in': {
        'guide': 'Priya, an Indian woman in her late 40s, long dark hair in a braid with grey strands, small bindi',
        'investor': 'Arjun, an Indian man around 50, wavy black hair greying, neat moustache',
        'journalist': 'Ananya, a young Indian woman around 28, dark bob haircut, bright eyes',
    },
    'ng': {
        'guide': 'Ngozi, a Nigerian woman in her late 40s, dark skin, short natural hair with grey, warm smile',
        'investor': 'Chidi, a Nigerian man around 50, dark skin, close-cropped hair greying, short beard',
        'journalist': 'Aisha, a young Nigerian woman around 28, dark skin, braided hair in a bob',
    },
    'ae': {
        'guide': 'Fatima, an Emirati woman in her late 40s wearing a dark hijab instead of visible hair',
        'investor': 'Khalid, an Emirati man around 50, short dark hair greying, trimmed beard',
        'journalist': 'Mariam, a young Emirati woman around 28 wearing a light grey hijab',
    },
    'ke': {
        'guide': 'Wambui, a Kenyan woman in her late 40s, dark skin, short natural hair with grey',
        'investor': 'Otieno, a Kenyan man around 50, dark skin, close-cropped greying hair, clean-shaven',
        'journalist': 'Akinyi, a young Kenyan woman around 28, dark skin, short twists hairstyle',
    },
}


def api_key() -> str:
    for line in (ROOT / 'server' / '.env').read_text(encoding='utf-8').splitlines():
        if line.startswith('OPENROUTER_API_KEY='):
            key = line.split('=', 1)[1].strip()
            if key:
                return key
    sys.exit('Нет OPENROUTER_API_KEY в server/.env')


def prompt(role: str, person: str) -> str:
    keep = ROLES[role][1]
    return (
        'Redraw this exact character portrait for a family-friendly (10+) mobile game. '
        'Keep the same art style precisely: bold manga/comic ink lines, halftone dots, flat vivid colors. '
        f'Keep the same square framing, pose, background colors and composition, and keep {keep}. '
        f'Change only the person: {person}. '
        'Respectful and natural, no caricature, no text, no logos, no watermark.'
    )


def generate(key: str, model: str, role: str, person: str) -> bytes:
    src = (CHARS / ROLES[role][0]).read_bytes()
    body = {
        'model': model,
        'prompt': prompt(role, person),
        'input_references': [
            {'type': 'image_url', 'image_url': {'url': 'data:image/webp;base64,' + base64.b64encode(src).decode()}}
        ],
        'aspect_ratio': '1:1',
        'response_format': 'b64_json',
    }
    req = urllib.request.Request(
        'https://openrouter.ai/api/v1/images',
        data=json.dumps(body).encode(),
        headers={'Authorization': f'Bearer {key}', 'Content-Type': 'application/json'},
    )
    with urllib.request.urlopen(req, timeout=180) as r:
        data = json.load(r)
    return base64.b64decode(data['data'][0]['b64_json'])


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('--only', help='коды стран через запятую')
    ap.add_argument('--model', default=MODEL)
    ap.add_argument('--force', action='store_true', help='перерисовать готовые')
    ap.add_argument('--dry-run', action='store_true')
    args = ap.parse_args()
    only = set(args.only.split(',')) if args.only else None
    key = '' if args.dry_run else api_key()
    for country, people in PEOPLE.items():
        if only and country not in only:
            continue
        for role, person in people.items():
            out = CHARS / country / f'{role}.webp'
            if out.exists() and not args.force:
                print('есть', out.relative_to(APP))
                continue
            if args.dry_run:
                print(f'[{country}/{role}] {prompt(role, person)}\n')
                continue
            try:
                raw = generate(key, args.model, role, person)
            except Exception as e:  # noqa: BLE001 — продолжаем с остальными
                print('ОШИБКА', country, role, type(e).__name__, str(e)[:200])
                continue
            out.parent.mkdir(parents=True, exist_ok=True)
            img = Image.open(io.BytesIO(raw)).convert('RGB').resize((384, 384), Image.LANCZOS)
            img.save(out, 'WEBP', quality=86)
            print('готово', out.relative_to(APP), out.stat().st_size // 1024, 'КБ')


def register_assets() -> None:
    """Каждую папку страны с портретами — в pubspec.yaml (папки ассетов не рекурсивны)."""
    pubspec = APP / 'pubspec.yaml'
    text = pubspec.read_text(encoding='utf-8')
    anchor = '    - assets/art/characters/\n'
    added = []
    for d in sorted(p for p in CHARS.iterdir() if p.is_dir() and any(p.glob('*.webp'))):
        line = f'    - assets/art/characters/{d.name}/\n'
        if line not in text:
            text = text.replace(anchor, anchor + line, 1)
            added.append(d.name)
    if added:
        pubspec.write_text(text, encoding='utf-8')
        print('в pubspec добавлены:', ', '.join(added))


if __name__ == '__main__':
    main()
    register_assets()
