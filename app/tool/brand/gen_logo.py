#!/usr/bin/env python3
"""Генератор логотипа Singularity Inc.

Всё рисуется кодом: собственные рубленые буквы из штрихов, эмблемы,
растровые точки. Запуск: python3 tool/brand/gen_logo.py
Результат: assets/brand/*.svg
"""
import math
import os

OUT = os.path.join(os.path.dirname(__file__), '..', '..', 'assets', 'brand')

INK = '#0B0B10'
PAPER = '#F6F1E7'
ACID = '#E8FF1A'
TEAL = '#00E0D0'

# ---------------------------------------------------------------------------
# Шрифт: буквы из штрихов на сетке 4×6 (y вниз), квадратные концы.
# ---------------------------------------------------------------------------
GLYPHS = {
    'S': [[(4, 0), (1, 0), (0, 1), (0, 3), (4, 3), (4, 5), (3, 6), (0, 6)]],
    'I': [[(0, 0), (0, 6)]],
    'N': [[(0, 6), (0, 0), (4, 6), (4, 0)]],
    'G': [[(4, 0), (1, 0), (0, 1), (0, 6), (4, 6), (4, 3), (2.2, 3)]],
    'U': [[(0, 0), (0, 6), (4, 6), (4, 0)]],
    'L': [[(0, 0), (0, 6), (3.4, 6)]],
    'A': [[(0, 6), (0, 1), (1, 0), (4, 0), (4, 6)], [(0, 3.4), (4, 3.4)]],
    'R': [[(0, 6), (0, 0), (3, 0), (4, 1), (4, 3), (0, 3)], [(2.2, 3), (4, 6)]],
    'T': [[(0, 0), (4, 0)], [(2, 0), (2, 6)]],
    'Y': [[(0, 0), (2, 3.1), (4, 0)], [(2, 3.1), (2, 6)]],
    'C': [[(4, 0), (1, 0), (0, 1), (0, 6), (4, 6)]],
    '.': [[(0, 5.6), (0, 6)]],
    ' ': [],
}
STROKE = 1.3
GAP = 1.35


def glyph_width(ch):
    pts = [p for line in GLYPHS[ch] for p in line]
    if not pts:
        return 1.6
    return max(x for x, _ in pts)


def text_paths(text, x0=0.0):
    """Список (d, ширина) для строки; возвращает d-строку и общую ширину."""
    ds = []
    x = x0
    for ch in text:
        for line in GLYPHS[ch]:
            d = 'M' + ' L'.join(f'{x + px:.2f},{py:.2f}' for px, py in line)
            ds.append(d)
        x += glyph_width(ch) + STROKE + GAP
    return ' '.join(ds), x - GAP - STROKE


def lettering(text, fill, outline=INK, shadow=TEAL, scale=10.0, skew=-12,
              outline_extra=1.0, shadow_dx=0.6, shadow_dy=0.55, tx=0.0, ty=0.0):
    """Буквы с контуром и тенью в стиле комикса. Возвращает (svg, ширина, высота)."""
    d, width = text_paths(text)
    pad = STROKE / 2 + outline_extra / 2
    common = 'fill="none" stroke-linecap="square" stroke-linejoin="miter" stroke-miterlimit="2.2"'
    g = [f'<g transform="translate({tx:.2f},{ty:.2f}) scale({scale}) translate({pad + 1.4:.2f},{pad:.2f}) skewX({skew})">']
    if shadow:
        g.append(f'<path d="{d}" {common} stroke="{shadow}" stroke-width="{STROKE + outline_extra:.2f}" '
                 f'transform="translate({shadow_dx},{shadow_dy})"/>')
        g.append(f'<path d="{d}" {common} stroke="{outline}" stroke-width="{STROKE + outline_extra:.2f}" '
                 f'transform="translate({shadow_dx},{shadow_dy})" stroke-opacity="0"/>')
    if outline:
        g.append(f'<path d="{d}" {common} stroke="{outline}" stroke-width="{STROKE + outline_extra:.2f}"/>')
    g.append(f'<path d="{d}" {common} stroke="{fill}" stroke-width="{STROKE:.2f}"/>')
    g.append('</g>')
    w = (width + 2 * pad + 1.4 + 6 * math.tan(math.radians(-skew)) + shadow_dx + 1) * scale
    h = (6 + 2 * pad + shadow_dy) * scale
    return '\n'.join(g), w, h


def svg(w, h, body, bg=None):
    rect = f'<rect width="100%" height="100%" fill="{bg}"/>' if bg else ''
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w:.0f} {h:.0f}" '
            f'width="{w:.0f}" height="{h:.0f}">{rect}{body}</svg>')


# ---------------------------------------------------------------------------
# Растровые точки (скринтон)
# ---------------------------------------------------------------------------
def halftone(cx, cy, r, color, step=7.0, max_dot=2.9, direction=(1, 1), clip_id=None):
    dots = []
    dx, dy = direction
    norm = math.hypot(dx, dy)
    dx, dy = dx / norm, dy / norm
    y = cy - r
    row = 0
    while y <= cy + r:
        x = cx - r + (step / 2 if row % 2 else 0)
        while x <= cx + r:
            # градиент по направлению: в одном углу точки крупные, в другом исчезают
            t = ((x - cx) * dx + (y - cy) * dy) / r  # -1..1
            size = max_dot * max(0.0, (t + 0.35) / 1.35)
            if size > 0.35 and math.hypot(x - cx, y - cy) < r:
                dots.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{size:.2f}"/>')
            x += step
        y += step * 0.866
        row += 1
    clip = f' clip-path="url(#{clip_id})"' if clip_id else ''
    return f'<g fill="{color}"{clip}>{"".join(dots)}</g>'


def star(cx, cy, r_out, r_in, n, rot=0.0):
    pts = []
    for i in range(n * 2):
        r = r_out if i % 2 == 0 else r_in
        a = math.radians(rot) + math.pi * i / n
        pts.append(f'{cx + r * math.sin(a):.1f},{cy - r * math.cos(a):.1f}')
    return ' '.join(pts)


def sparkle(cx, cy, s, fill=ACID, stroke=INK, sw=3):
    p = (f'M{cx},{cy - s} Q{cx + s * 0.18},{cy - s * 0.18} {cx + s},{cy} '
         f'Q{cx + s * 0.18},{cy + s * 0.18} {cx},{cy + s} '
         f'Q{cx - s * 0.18},{cy + s * 0.18} {cx - s},{cy} '
         f'Q{cx - s * 0.18},{cy - s * 0.18} {cx},{cy - s} Z')
    return f'<path d="{p}" fill="{fill}" stroke="{stroke}" stroke-width="{sw}" stroke-linejoin="round"/>'


# ---------------------------------------------------------------------------
# Эмблема A: «Горизонт событий» — чёрная дыра с лицом ИИ
# ---------------------------------------------------------------------------
def emblem_horizon(uid='a', badge=True):
    cx, cy = 100, 100
    parts = [f'<defs><clipPath id="c{uid}"><circle cx="{cx}" cy="{cy}" r="88"/></clipPath>'
             f'<clipPath id="back{uid}"><rect x="-50" y="-50" width="300" height="{cy + 50 + 6}"/></clipPath>'
             f'<clipPath id="front{uid}"><rect x="-50" y="{cy + 6}" width="300" height="200"/></clipPath></defs>']
    if badge:
        parts.append(f'<circle cx="{cx}" cy="{cy}" r="92" fill="{ACID}" stroke="{INK}" stroke-width="8"/>')
        parts.append(halftone(cx, cy, 88, TEAL, step=8, max_dot=3.4, direction=(-1, 1), clip_id=f'c{uid}'))
        # линии скорости
        lines = []
        for i in range(16):
            a = math.radians(i * 22.5 + 8)
            r1, r2 = (64, 86) if i % 2 else (70, 86)
            lines.append(f'<line x1="{cx + r1 * math.cos(a):.1f}" y1="{cy + r1 * math.sin(a):.1f}" '
                         f'x2="{cx + r2 * math.cos(a):.1f}" y2="{cy + r2 * math.sin(a):.1f}"/>')
        parts.append(f'<g stroke="{INK}" stroke-width="2.4" stroke-linecap="round">{"".join(lines)}</g>')

    ring = (f'<ellipse cx="{cx}" cy="{cy + 6}" rx="80" ry="21" fill="none" stroke="{INK}" stroke-width="15"/>'
            f'<ellipse cx="{cx}" cy="{cy + 6}" rx="80" ry="21" fill="none" stroke="{TEAL}" stroke-width="8"/>'
            f'<ellipse cx="{cx}" cy="{cy + 6}" rx="80" ry="21" fill="none" stroke="{PAPER}" stroke-width="2" '
            f'stroke-dasharray="14 10" opacity="0.9"/>')
    rot = f'rotate(-16 {cx} {cy + 6})'
    parts.append(f'<g transform="{rot}"><g clip-path="url(#back{uid})">{ring}</g></g>')

    # сама дыра: фотонное кольцо + горизонт
    parts.append(f'<circle cx="{cx}" cy="{cy}" r="49" fill="{INK}"/>')
    parts.append(f'<circle cx="{cx}" cy="{cy}" r="43" fill="none" stroke="{PAPER}" stroke-width="2.5"/>')
    parts.append(f'<circle cx="{cx}" cy="{cy}" r="40" fill="{INK}"/>')
    # лицо: глаза-прорези и ухмылка
    parts.append(f'<g fill="{PAPER}">'
                 f'<path d="M78,80 l10,-3 l0,18 l-10,3 Z"/>'
                 f'<path d="M106,77 l12,-2 l0,9 l-12,2 Z"/></g>')
    parts.append(f'<path d="M80,106 Q99,118 121,101" fill="none" stroke="{ACID}" stroke-width="5.5" '
                 f'stroke-linecap="round"/>')
    parts.append(f'<g transform="{rot}"><g clip-path="url(#front{uid})">{ring}</g></g>')
    parts.append(sparkle(156, 44, 17))
    parts.append(sparkle(42, 150, 9, fill=PAPER, sw=2.5))
    return '\n'.join(parts)


# ---------------------------------------------------------------------------
# Эмблема B: «Курсор-король» — курсор в короне на взрыве
# ---------------------------------------------------------------------------
def emblem_cursor(uid='b'):
    cx, cy = 100, 100
    burst = star(cx, cy, 94, 74, 14, rot=6)
    parts = [f'<defs><clipPath id="c{uid}"><polygon points="{burst}"/></clipPath></defs>',
             f'<polygon points="{burst}" fill="{ACID}" stroke="{INK}" stroke-width="7" stroke-linejoin="miter"/>',
             halftone(cx, cy, 94, TEAL, step=8, max_dot=3.4, direction=(1, 1), clip_id=f'c{uid}')]
    arrow = [(0, 0), (0, 78), (19, 61), (32, 90), (47, 83), (34, 55), (59, 55)]
    def poly(dx, dy):
        return ' '.join(f'{x + dx},{y + dy}' for x, y in arrow)
    g = 'translate(74,58) rotate(-12)'
    parts.append(f'<g transform="{g}">'
                 f'<polygon points="{poly(7, 7)}" fill="{INK}"/>'
                 f'<polygon points="{poly(0, 0)}" fill="{PAPER}" stroke="{INK}" stroke-width="7" stroke-linejoin="miter"/>'
                 f'<polygon points="{poly(0, 0)}" fill="none" stroke="{TEAL}" stroke-width="0" />'
                 f'</g>')
    # корона на острие
    crown = '-20,0 -14,-24 -4,-10 4,-30 12,-10 22,-24 26,0'
    parts.append(f'<g transform="translate(78,52) rotate(-18)">'
                 f'<polygon points="{crown}" fill="{TEAL}" stroke="{INK}" stroke-width="5" stroke-linejoin="miter"/>'
                 f'<circle cx="4" cy="-30" r="3.5" fill="{ACID}" stroke="{INK}" stroke-width="2"/></g>')
    # линии движения
    parts.append(f'<g stroke="{INK}" stroke-width="4" stroke-linecap="round">'
                 f'<line x1="140" y1="132" x2="160" y2="148"/><line x1="128" y1="150" x2="142" y2="166"/>'
                 f'<line x1="150" y1="116" x2="168" y2="126"/></g>')
    parts.append(sparkle(48, 58, 12, fill=PAPER, sw=2.5))
    return '\n'.join(parts)


# ---------------------------------------------------------------------------
# Эмблема C: «Точка невозврата» — корпоративная печать со спиралью
# ---------------------------------------------------------------------------
def emblem_seal(uid='c'):
    cx, cy = 100, 100
    def hexagon(r, rot=0):
        return ' '.join(f'{cx + r * math.cos(math.radians(60 * i + rot)):.1f},'
                        f'{cy + r * math.sin(math.radians(60 * i + rot)):.1f}' for i in range(6))
    parts = [f'<polygon points="{hexagon(92, 30)}" fill="{INK}" stroke="{ACID}" stroke-width="5" stroke-linejoin="miter"/>',
             f'<polygon points="{hexagon(80, 30)}" fill="none" stroke="{ACID}" stroke-width="2" stroke-dasharray="3 5"/>']
    # спираль, затягивающая в точку
    pts = []
    turns = 3.2
    n = 240
    for i in range(n + 1):
        t = i / n
        a = t * turns * 2 * math.pi
        r = 62 * (1 - t) ** 1.25 + 4
        pts.append(f'{cx + r * math.cos(a):.1f},{cy + r * math.sin(a):.1f}')
    parts.append(f'<polyline points="{" ".join(pts)}" fill="none" stroke="{ACID}" stroke-width="7" '
                 f'stroke-linecap="round" stroke-linejoin="round"/>')
    parts.append(f'<circle cx="{cx}" cy="{cy}" r="9" fill="{TEAL}" stroke="{INK}" stroke-width="3"/>')
    for i in range(6):
        a = math.radians(60 * i)
        parts.append(f'<circle cx="{cx + 86 * math.cos(a):.1f}" cy="{cy + 86 * math.sin(a):.1f}" r="3" fill="{TEAL}"/>')
    return '\n'.join(parts)


# ---------------------------------------------------------------------------
# Шрифтовой логотип и композиции
# ---------------------------------------------------------------------------
def inc_tag(x, y, scale=5.2, rot=-6, dark=False):
    plate, letters = (ACID, INK) if dark else (INK, ACID)
    body, w, h = lettering('INC.', fill=letters, outline=None, shadow=None, scale=scale, skew=-12)
    pad = 6
    return (f'<g transform="translate({x},{y}) rotate({rot})">'
            f'<rect x="{-pad + 4}" y="{-pad + 4}" width="{w + pad}" height="{h + 2 * pad}" fill="{TEAL}"/>'
            f'<rect x="{-pad}" y="{-pad}" width="{w + pad}" height="{h + 2 * pad}" fill="{plate}"/>'
            f'{body}</g>'), w + pad, h + 2 * pad


def wordmark(dark=False):
    fill = ACID if dark else PAPER
    body, w, h = lettering('SINGULARITY', fill=fill, scale=10)
    tag, tw, th = inc_tag(w - 70, h - 8, dark=dark)
    total_w = w + tw - 40
    total_h = h + th - 4
    return body + tag, total_w, total_h


def lockup(dark=False):
    word, ww, wh = wordmark(dark)
    emb = 132
    gap = 14
    body = (f'<g transform="translate(0,{(wh - emb) / 2 - 6:.1f}) scale({emb / 200})">{emblem_horizon("L" + str(dark))}</g>'
            f'<g transform="translate({emb + gap},0)">{word}</g>')
    return body, emb + gap + ww, max(wh, emb)


def stacked(dark=False):
    word, ww, wh = wordmark(dark)
    emb = 220
    w = max(ww, emb)
    body = (f'<g transform="translate({(w - emb) / 2:.1f},0) scale({emb / 200})">{emblem_horizon("S" + str(dark))}</g>'
            f'<g transform="translate({(w - ww) / 2:.1f},{emb + 10})">{word}</g>')
    return body, w, emb + 10 + wh


def app_icon():
    # квадрат с кромкой под маску Android/iOS: эмблема без внешнего бейджа
    s = 1024
    inner = (f'<rect width="{s}" height="{s}" fill="{INK}"/>'
             f'{halftone(s / 2, s / 2, s * 0.75, "#1A2A2E", step=34, max_dot=13, direction=(-1, 1))}'
             f'<circle cx="{s / 2}" cy="{s / 2}" r="{s * 0.36}" fill="{ACID}"/>'
             f'<g transform="translate({s * 0.14},{s * 0.14}) scale({s * 0.72 / 200})">'
             f'{emblem_horizon("I", badge=False)}</g>')
    return svg(s, s, inner)


def write(name, content):
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, name), 'w', encoding='utf-8') as f:
        f.write(content)


def main():
    write('emblem_horizon.svg', svg(200, 200, emblem_horizon()))
    write('emblem_cursor.svg', svg(200, 200, emblem_cursor()))
    write('emblem_seal.svg', svg(200, 200, emblem_seal()))
    for dark in (False, True):
        sfx = '_dark' if dark else ''
        b, w, h = wordmark(dark)
        write(f'wordmark{sfx}.svg', svg(w + 10, h + 10, f'<g transform="translate(5,5)">{b}</g>'))
        b, w, h = lockup(dark)
        write(f'logo_horizontal{sfx}.svg', svg(w + 10, h + 10, f'<g transform="translate(5,5)">{b}</g>'))
        b, w, h = stacked(dark)
        write(f'logo_stacked{sfx}.svg', svg(w + 10, h + 10, f'<g transform="translate(5,5)">{b}</g>'))
    write('app_icon.svg', app_icon())
    print('ok:', sorted(os.listdir(OUT)))


if __name__ == '__main__':
    main()
