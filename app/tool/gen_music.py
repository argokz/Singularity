#!/usr/bin/env python3
"""Музыкальные темы игры через Lyria 3 (OpenRouter).

Каждая тема — инструментальный трек; результат перекодируется ffmpeg в моно
80 кбит/с с мягким началом и концом (треки играют по кругу) и кладётся в
assets/audio/<тема>.mp3 вместо синтезированной заглушки (tool/generate_audio.py
по-прежнему делает короткие звуки-эффекты).

Ключ — OPENROUTER_API_KEY из server/.env, в вывод не попадает.

  python3 tool/gen_music.py --only garage          # одна тема
  python3 tool/gen_music.py --clip                 # 30-секундные клипы (дешевле)
"""
import argparse
import base64
import json
import pathlib
import subprocess
import sys
import tempfile
import urllib.request

APP = pathlib.Path(__file__).resolve().parent.parent
ROOT = APP.parent
AUDIO = APP / 'assets' / 'audio'

COMMON = ('Instrumental only, no vocals, no lyrics, no spoken words. '
          'Original composition for a family-friendly (10+) mobile strategy game with a bold manga/cyberpunk look. '
          'Loop-friendly: steady groove from start to end, no long intro, no big ending.')

THEMES = {
    'garage': 'Cozy lo-fi chiptune in a late-night garage workshop: warm analog synth pads, soft dusty drums, '
              'gentle arpeggios, curious and hopeful mood, about 85 BPM.',
    'startup': 'Upbeat optimistic synth-pop: bright plucks, bouncy bass, clap snare, feeling of a small team '
               'that just got funding, energetic but friendly, about 112 BPM.',
    'corporation': 'Sleek modern electronic: pulsing sidechained bass, glassy synths, confident and slightly '
                   'tense corporate atmosphere, glossy skyscrapers at night, about 100 BPM.',
    'singularity': 'Epic ambient synthwave: vast wide pads, wordless choir-like synth textures, slow powerful '
                   'drums, awe and mystery of a mind that sees the whole world, about 88 BPM.',
    'pressure': 'Tense dark electronic: ticking hi-hats, urgent low pulse, alarm-like synth stabs, '
                'feeling that someone is reaching for the off switch, suspenseful but not scary, about 126 BPM.',
    'planning': 'Calm thoughtful ambient for a strategy pause: soft electric piano, warm pads, light vinyl crackle, '
                'slow and focused, about 70 BPM.',
    'action': 'Fast arcade chiptune for mini-games: driving drums, punchy square-wave lead, quick arpeggios, '
              'fun and exciting, about 140 BPM.',
}


def api_key() -> str:
    for line in (ROOT / 'server' / '.env').read_text(encoding='utf-8').splitlines():
        if line.startswith('OPENROUTER_API_KEY='):
            key = line.split('=', 1)[1].strip()
            if key:
                return key
    sys.exit('Нет OPENROUTER_API_KEY в server/.env')


def generate(key: str, model: str, prompt: str) -> bytes:
    body = {
        'model': model,
        'stream': True,
        'modalities': ['text', 'audio'],
        'messages': [{'role': 'user', 'content': f'{prompt} {COMMON}'}],
    }
    req = urllib.request.Request(
        'https://openrouter.ai/api/v1/chat/completions',
        data=json.dumps(body).encode(),
        headers={'Authorization': f'Bearer {key}', 'Content-Type': 'application/json'},
    )
    chunks = []
    with urllib.request.urlopen(req, timeout=600) as r:
        for raw in r:
            line = raw.decode('utf-8', 'replace').strip()
            if not line.startswith('data:'):
                continue
            payload = line[5:].strip()
            if payload == '[DONE]':
                break
            event = json.loads(payload)
            if 'error' in event:
                raise RuntimeError(event['error'].get('message', 'error'))
            for choice in event.get('choices', []):
                audio = choice.get('delta', {}).get('audio') or {}
                if audio.get('data'):
                    chunks.append(audio['data'])
    if not chunks:
        raise RuntimeError('пустой ответ без звука')
    return base64.b64decode(''.join(chunks))


def encode(raw: bytes, out: pathlib.Path) -> float:
    with tempfile.TemporaryDirectory() as tmp:
        src = pathlib.Path(tmp) / 'src.mp3'
        src.write_bytes(raw)
        duration = float(subprocess.check_output(
            ['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', str(src)]).strip())
        fade_out = max(0.0, duration - 2.0)
        subprocess.run(
            ['ffmpeg', '-y', '-v', 'error', '-i', str(src), '-ac', '1', '-b:a', '80k', '-ar', '44100',
             '-af', f'afade=t=in:d=1.2,afade=t=out:st={fade_out:.2f}:d=2', '-map_metadata', '-1', str(out)],
            check=True)
        return duration


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('--only', help='темы через запятую')
    ap.add_argument('--clip', action='store_true', help='30-секундные клипы вместо полных треков')
    args = ap.parse_args()
    model = 'google/lyria-3-clip-preview' if args.clip else 'google/lyria-3-pro-preview'
    only = set(args.only.split(',')) if args.only else None
    key = api_key()
    for theme, prompt in THEMES.items():
        if only and theme not in only:
            continue
        try:
            raw = generate(key, model, prompt)
            duration = encode(raw, AUDIO / f'{theme}.mp3')
        except Exception as e:  # noqa: BLE001 — продолжаем с остальными
            print('ОШИБКА', theme, type(e).__name__, str(e)[:200])
            continue
        size = (AUDIO / f'{theme}.mp3').stat().st_size // 1024
        print(f'готово {theme}: {duration:.0f} с, {size} КБ')


if __name__ == '__main__':
    main()
