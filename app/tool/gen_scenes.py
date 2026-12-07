#!/usr/bin/env python3
"""Иллюстрации сцен событий: assets/art/scenes/<ключ>.webp, 960×320.

Ключи — `sceneArtKeys` из lib/content/art_keys.dart. Карточки событий,
концовки, страницы манги и комикс итога цикла показывают эти картинки
с BoxFit.cover в рамках от 3:1 до примерно 2:1, поэтому главное в кадре
держим в средней трети.

Модель картинок рисует новую сцену по образцам уже готовых сцен
(scene_office.webp и сцена, ближайшая по настроению), чтобы стиль совпадал.

Ключ — OPENROUTER_API_KEY из server/.env, в вывод не попадает.

  python3 tool/gen_scenes.py                       # все, кроме готовых
  python3 tool/gen_scenes.py --only scene_lab --force --preview-dir /tmp/art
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
IMAGE_MODEL = 'google/gemini-nano-banana-2.1'
SIZE = (960, 320)
# вес файла: качество подбираем, пока не попадём в коридор
MIN_BYTES, MAX_BYTES = 80 * 1024, 160 * 1024

STYLE = ('Bold manga/comic illustration matching the reference: thick irregular black ink outlines, '
         'halftone dots, flat vivid colors (acid yellow, teal, magenta and cream on dark graphite ink), '
         'editorial screenprint texture. Very wide panoramic 3:1 banner composition: keep the main subject '
         'in the middle third horizontally and in the vertical center band, so it survives cropping to 2:1. '
         'Family-friendly for ages 10+, gentle mood, no violence, no weapons, no blood. '
         'Absolutely no text, no letters, no numbers, no writing on signs, screens or paper, no logos, '
         'no watermark, no real brands, no real people, no flags.')

CORE = 'the friendly AI core (a small dark glossy sphere with a glowing teal ring around it and a simple cute face)'

# ключ → (образец по настроению, сцена)
PROMPTS = {
    'scene_generic': (
        'scene_garage.webp',
        f'A cozy small kitchen-living room at night seen from the side: in the center a low coffee table with an '
        f'open laptop whose screen shows one big blank speech bubble shape; {CORE} hovers above the laptop, '
        'looking curious; three cute round robot vacuum cleaners with little glowing eyes stand in a row on the '
        'rug right in front of the table, fully visible, looking up at it; a round window with a crescent moon '
        'and night rooftops. Mysterious but friendly mood.',
    ),
    'scene_city_night': (
        'scene_garage.webp',
        'A rainy city street at late evening: a friendly city bus with warmly lit windows waits at a glowing bus '
        'stop in the center; a few people with umbrellas board it; rows of parked rental bicycles on the sidewalk; '
        'wet asphalt reflects magenta and teal street lights; thin glowing teal network lines connect the street '
        'lamps like a gentle web. Calm, hopeful mood.',
    ),
    'scene_press': (
        'scene_office.webp',
        'A television talk-show studio seen from the audience: in the center a small round desk with a cluster '
        'of microphones and an empty guest chair under a bright spotlight; a big TV camera on a tripod on the left, '
        'a boom microphone above; studio lights and a dark audience silhouette in the foreground; the big back '
        'screen shows only an abstract glowing teal ring pattern.',
    ),
    'scene_government': (
        'scene_office.webp',
        'A modern city council chamber of a fictional capital: a semicircle of wooden desks with small desk lamps, '
        'a long commission table in the center with neat stacks of blank paper and a carafe of water; behind it a '
        'huge round window showing a fictional futuristic city skyline at dusk with a glass-and-steel spire, wide '
        'avenues and rows of glowing traffic lights. The architecture must not resemble any real famous building. '
        'Serious but calm mood. No flags, no emblems, no columns.',
    ),
    'scene_investor': (
        'scene_datacenter.webp',
        'A glass elevator rising along the outside of a tall skyscraper at dusk; inside, a confident investor in a '
        'dark suit with a slim briefcase listens while a young founder in a hoodie eagerly holds up a tablet that '
        'shows a glowing teal upward line chart with no numbers; the city lights spread far below. Figures shown '
        'from the waist up, simple clear faces.',
    ),
    'scene_lab': (
        'scene_office.webp',
        f'A bright research lab: in the center {CORE} floats inside a clear glass test chamber wired to sensors; '
        'around it workbenches with laptops, a small robot arm, oscilloscopes showing smooth waves, tangled cables, '
        'sticky notes without writing, and a whiteboard with only arrows, circles and simple diagrams; plants and '
        'warm lamps. Curious, inventive mood.',
    ),
    'scene_social_media': (
        'scene_office.webp',
        f'A cozy bedroom streaming corner: a big ring light and a phone on a tripod are filming a fluffy orange cat '
        f'sitting on a desk next to {CORE}; the cat and the core look at each other; floating above them are many '
        'simple glowing hearts, stars and round speech bubbles with no writing, bursting like confetti. Fun, '
        'playful, viral mood.',
    ),
    'scene_hacker_den': (
        'scene_garage.webp',
        'A cramped dark basement den lit only by many monitors that show abstract glowing teal waveforms, grids '
        'and dots; tangled cables hang from the ceiling; a mysterious figure in a hooded jacket is seen from behind '
        '(no face visible), sitting in a chair in the center; on the desk an unlabeled small data drive glows '
        'magenta; empty plain cans and pizza box. Secretive but not scary mood.',
    ),
    'scene_rival': (
        'scene_datacenter.webp',
        f'Two AI cores face off close together in the center of a futuristic hall, both inside the middle half '
        f'of the frame: on the left of center {CORE} with a determined face; on the right of center a rival AI — '
        'a sleek angular magenta crystal cube with a glowing visor and a smug grin, sitting on a polished chrome '
        'pedestal; between them a bright zigzag of teal and magenta sparks like a duel of glances. The hall is '
        'split into a teal half and a magenta half. Screens show only abstract shapes. Friendly rivalry, not menacing.',
    ),
    'scene_protest': (
        'scene_office.webp',
        'A peaceful, funny rally on a city square at magenta dusk under glowing street lamps: a crowd of small '
        'cute robot helpers and a few people march together toward the viewer; in the center one robot holds a '
        'megaphone; the robots raise a few large clean picket signs, each showing exactly one big simple '
        'picture — a heart, a crescent moon, a battery — drawn cleanly, no writing, no small symbols; '
        'a fountain and trees behind. Dark graphite ink shadows like the reference. '
        'Cheerful, determined, non-violent mood.',
    ),
    'scene_market': (
        'scene_datacenter.webp',
        'A futuristic trade and energy exchange hall overlooking a container port at dusk: a huge curved wall of '
        'glowing line charts and bar graphs with no numbers above curved trader desks; through the panoramic '
        'windows giant cranes, stacked shipping containers, a cargo ship and tall power pylons with glowing lines.',
    ),
    'scene_space': (
        'scene_singularity.webp',
        f'Outer space above the night side of the Earth: a modular orbital space station with long solar panels '
        f'and a big dish antenna in the center; through its round porthole window {CORE} is visible; a few small '
        'satellites with solar wings drift nearby; the planet below glows with city lights and the stars and a '
        'magenta nebula fill the sky. Wondrous mood.',
    ),
    'scene_world_map': (
        'scene_singularity.webp',
        'A dark round command room: a huge glowing holographic world map floats over a round table in the center, '
        'continents drawn in teal halftone, bright arcs of light connecting many cities across oceans; people of '
        'different ages and backgrounds sit around the table and look up at it; several plain round wall clocks '
        'with only hands and no numerals. Global, thoughtful mood.',
    ),
    'scene_family': (
        'scene_garage.webp',
        f'A warm cozy kitchen in the evening: a family dinner at a round table — a grandmother, a mother, a father '
        f'and two kids — sharing steaming bowls of soup and bread and laughing; on a shelf nearby {CORE} rests '
        'quietly with its ring dimmed, eyes closed peacefully; a window shows a small garden with seed packets '
        'and flower pots on the sill. Calm, loving mood. Simple clear faces.',
    ),
    'scene_school': (
        'scene_office.webp',
        'A bright school classroom: a girl with a backpack proudly presents a big papier-mache model volcano on '
        'a desk; classmates watch from their desks; a chalkboard behind her shows only a chalk drawing of a '
        'volcano and arrows, no writing; a projector, a chess board on a side table and colorful paper garlands. '
        'Curious, cheerful mood. Simple clear faces.',
    ),
    'scene_server_room_alarm': (
        'scene_datacenter.webp',
        f'A server room bathed in magenta-red warning light: rotating alarm beacons on the ceiling; rows of racks '
        f'with blinking lights; one rack in the center gives off small sparks and a thin wisp of smoke; '
        f'{CORE} hovers in front of it with a worried face and a flickering ring; a big wall power switch lever '
        'on the side. Tense but not scary, no fire, no crowds.',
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


def ref_url(name: str) -> dict:
    data = base64.b64encode((SCENES / name).read_bytes()).decode()
    return {'type': 'image_url', 'image_url': {'url': 'data:image/webp;base64,' + data}}


def trim_margins(img: Image.Image, threshold: int = 240) -> Image.Image:
    """Срезает белые поля по краям: модель иногда рисует сцену с рамкой-паспарту.

    Край считается полем, только если в нём все пиксели почти белые, поэтому
    светлые сцены (класс, лаборатория) не страдают.
    """
    gray = img.convert('L')
    w, h = gray.size
    px = gray.load()

    def white_col(x: int) -> bool:
        return all(px[x, y] > threshold for y in range(h))

    def white_row(y: int) -> bool:
        return all(px[x, y] > threshold for x in range(w))

    left, right, top, bottom = 0, w, 0, h
    while left < right - 1 and white_col(left):
        left += 1
    while right - 1 > left and white_col(right - 1):
        right -= 1
    while top < bottom - 1 and white_row(top):
        top += 1
    while bottom - 1 > top and white_row(bottom - 1):
        bottom -= 1
    if (left, top, right, bottom) == (0, 0, w, h) or right - left < w // 2 or bottom - top < h // 2:
        return img  # полей нет или «поле» — это почти вся картинка
    return img.crop((left, top, right, bottom))


def fit_banner(img: Image.Image, size=SIZE) -> Image.Image:
    """Белые поля долой, обрезка по центру до пропорций [size], затем уменьшение."""
    img = trim_margins(img.convert('RGB'))
    w, h = img.size
    target = size[0] / size[1]
    if w / h > target:
        nw = round(h * target)
        img = img.crop(((w - nw) // 2, 0, (w - nw) // 2 + nw, h))
    else:
        nh = round(w / target)
        img = img.crop((0, (h - nh) // 2, w, (h - nh) // 2 + nh))
    return img.resize(size, Image.LANCZOS)


def encode_webp(img: Image.Image) -> bytes:
    """WebP с качеством, подобранным под коридор MIN_BYTES…MAX_BYTES."""
    best = b''
    for quality in (84, 80, 76, 72, 68, 62, 56, 50):
        buf = io.BytesIO()
        img.save(buf, 'WEBP', quality=quality, method=6)
        best = buf.getvalue()
        if len(best) <= MAX_BYTES:
            break
    if len(best) < MIN_BYTES:
        for quality in (88, 92, 95):
            buf = io.BytesIO()
            img.save(buf, 'WEBP', quality=quality, method=6)
            if len(buf.getvalue()) > MAX_BYTES:
                break
            best = buf.getvalue()
            if len(best) >= MIN_BYTES:
                break
    return best


def draw(key: str, art: str, scene: str) -> Image.Image:
    refs = ['scene_office.webp'] + ([art] if art != 'scene_office.webp' else ['scene_garage.webp'])
    data = post(key, '/api/v1/images', {
        'model': IMAGE_MODEL,
        'prompt': ('Using the reference images only for art style, line work and palette (do not copy their '
                   f'content), draw a new scene: {scene} {STYLE}'),
        'input_references': [ref_url(r) for r in refs],
        'aspect_ratio': '21:9',
        'response_format': 'b64_json',
    })
    raw = base64.b64decode(data['data'][0]['b64_json'])
    return fit_banner(Image.open(io.BytesIO(raw)))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('--only', help='ключи через запятую')
    ap.add_argument('--force', action='store_true', help='перерисовать готовые')
    ap.add_argument('--preview-dir', help='куда положить PNG для просмотра')
    args = ap.parse_args()
    only = set(args.only.split(',')) if args.only else None
    if only and only - PROMPTS.keys():
        sys.exit(f'Неизвестные ключи: {", ".join(sorted(only - PROMPTS.keys()))}')
    preview = pathlib.Path(args.preview_dir) if args.preview_dir else None
    if preview:
        preview.mkdir(parents=True, exist_ok=True)
    key = None
    for name, (art, scene) in PROMPTS.items():
        if only and name not in only:
            continue
        out = SCENES / f'{name}.webp'
        if out.exists() and not args.force:
            print('есть', out.relative_to(APP))
            continue
        key = key or api_key()
        try:
            img = draw(key, art, scene)
        except Exception as e:  # noqa: BLE001 — продолжаем с остальными
            print('ОШИБКА', name, type(e).__name__, str(e)[:200])
            continue
        out.write_bytes(encode_webp(img))
        if preview:
            Image.open(out).save(preview / f'{name}.png')  # как в игре, после сжатия
        print('готово', out.relative_to(APP), out.stat().st_size // 1024, 'КБ')


if __name__ == '__main__':
    main()
