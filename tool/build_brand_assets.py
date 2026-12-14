#!/usr/bin/env python3
"""Build the Kurenai production brand assets from the authoritative ZIP package.

Source: assets/Kurenai_identity_assets.zip (extracted). Output: assets/branding/
kurenai/*, assets/icon/* and the Android launcher mipmaps. Only resampling,
alpha-component isolation and transparent padding are applied - no drawing.
"""
import os
from collections import deque
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, '.build-tmp/identity/Kurenai_identity_assets')
DEST = os.path.join(ROOT, 'assets/branding/kurenai')
RED = (227, 30, 36)


def load(rel):
    return Image.open(os.path.join(SRC, rel)).convert('RGBA')


def keep_main_component(im):
    """Drop disconnected alpha fragments left over from the neighbouring
    mascot in the reaction crops. Keeps only the largest component."""
    w, h = im.size
    a = im.split()[3].load()
    seen = bytearray(w * h)
    best = None
    for y in range(h):
        for x in range(w):
            i = y * w + x
            if a[x, y] > 8 and not seen[i]:
                q = deque([(x, y)])
                seen[i] = 1
                pts = []
                while q:
                    cx, cy = q.popleft()
                    pts.append((cx, cy))
                    for dx in (-1, 0, 1):
                        for dy in (-1, 0, 1):
                            nx, ny = cx + dx, cy + dy
                            if 0 <= nx < w and 0 <= ny < h:
                                j = ny * w + nx
                                if not seen[j] and a[nx, ny] > 8:
                                    seen[j] = 1
                                    q.append((nx, ny))
                if best is None or len(pts) > len(best):
                    best = pts
    keep = bytearray(w * h)
    for cx, cy in best:
        keep[cy * w + cx] = 1
    px = im.load()
    out = Image.new('RGBA', im.size, (0, 0, 0, 0))
    op = out.load()
    for y in range(h):
        row = y * w
        for x in range(w):
            if keep[row + x]:
                op[x, y] = px[x, y]
    return out


def crop(im, pad=0.04):
    bbox = im.split()[3].point(lambda v: 255 if v > 8 else 0).getbbox()
    im = im.crop(bbox)
    w, h = im.size
    pw, ph = int(round(w * pad)), int(round(h * pad))
    out = Image.new('RGBA', (w + 2 * pw, h + 2 * ph), (0, 0, 0, 0))
    out.paste(im, (pw, ph))
    return out


def center_visible(im, thresh=8):
    """Centre the VISIBLE art on the canvas. Some masters carry a large patch of
    near-invisible alpha (values <= 8) beside the artwork; cropping on full
    alpha centres that patch instead, which pushed the lotus up and left in the
    launcher icon. Faint pixels are dropped here."""
    mask = im.split()[3].point(lambda v: 255 if v > thresh else 0)
    bbox = mask.getbbox()
    if bbox is None:
        return im
    vis = im.crop(bbox)
    out = Image.new('RGBA', im.size, (0, 0, 0, 0))
    out.paste(vis, ((im.width - vis.width) // 2, (im.height - vis.height) // 2))
    return out


def fit(im, size, pad_ratio=0.0):
    """Scale into a transparent square canvas; pad_ratio is the total empty
    margin as a fraction of the canvas (used for launcher safe zones)."""
    inner = int(round(size * (1 - pad_ratio)))
    w, h = im.size
    s = min(inner / w, inner / h)
    rgb = im.resize((max(1, int(w * s)), max(1, int(h * s))), Image.LANCZOS)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(rgb, ((size - rgb.width) // 2, (size - rgb.height) // 2))
    return out


def save(im, rel, size=None):
    if size:
        w, h = im.size
        s = size / max(w, h)
        if s < 1:
            im = im.resize((int(w * s), int(h * s)), Image.LANCZOS)
    p = os.path.join(ROOT, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    im.save(p, optimize=True)
    print('wrote', rel, im.size)


mark = center_visible(crop(load('branding/kurenai_logo_mark_2048.png'), 0.06), 200)
wordmark = crop(load('branding/kurenai_wordmark_hd.png'), 0.05)
app_logo = load('branding/kurenai_app_logo_2048.png')
hero = crop(load('mascots/kurenai_mascot_hero_hd.png'), 0.015)

# Hero keeps its full master size; the UI scales it down.
save(hero, 'assets/branding/kurenai/mascot/kurenai-mascot-full.png', 1400)
save(mark, 'assets/branding/kurenai/logo/kurenai-lotus.png', 1024)
save(wordmark, 'assets/branding/kurenai/logo/kurenai-wordmark.png', 1400)
save(fit(app_logo, 1024, 0.02), 'assets/branding/kurenai/logo/kurenai-app-logo.png')

for name in ('happy', 'annoyed', 'surprised', 'angry', 'love'):
    im = load(f'reactions/kurenai_reaction_{name}_hd.png')
    im = keep_main_component(im)
    im = crop(im, 0.05)
    save(im, f'assets/branding/kurenai/expressions/kurenai-expression-{name}.png')

# Icon masters used by the UI (wordmark in headers, mark in transitions).
save(wordmark, 'assets/icon/wordmark.png', 900)
save(fit(mark, 1024, 0.04), 'assets/icon/logo_mark.png')
save(fit(app_logo, 1024, 0.015), 'assets/icon/app_icon.png')

# Launcher art: legacy PNGs plus adaptive-icon foreground layers (72dp safe
# zone inside a 108dp canvas => the art occupies ~62% of the canvas).
legacy = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}
adaptive_fg = {'mdpi': 108, 'hdpi': 162, 'xhdpi': 216, 'xxhdpi': 324, 'xxxhdpi': 432}
black_circle = None


def on_disc(art, size, shape):
    base = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    plate = Image.new('RGBA', (size, size), (0, 0, 0, 255))
    mask = Image.new('L', (size, size), 0)
    from PIL import ImageDraw
    d = ImageDraw.Draw(mask)
    if shape == 'circle':
        d.ellipse((0, 0, size - 1, size - 1), fill=255)
    else:
        r = int(size * 0.22)
        d.rounded_rectangle((0, 0, size - 1, size - 1), radius=r, fill=255)
    base.paste(plate, (0, 0), mask)
    inner = fit(art, size, 0.30)
    base.alpha_composite(inner)
    return base


for dpi, size in legacy.items():
    d = f'android/app/src/main/res/mipmap-{dpi}'
    save(on_disc(mark, size, 'circle'), f'{d}/ic_launcher_crescent.png')
    save(fit(app_logo, size, 0.02), f'{d}/ic_launcher.png')
    save(on_disc(mark, size, 'square'), f'{d}/ic_launcher_classic.png')
for dpi, size in adaptive_fg.items():
    d = f'android/app/src/main/res/mipmap-{dpi}'
    save(fit(mark, size, 0.38), f'{d}/ic_launcher_fg.png')
    save(fit(mark, size, 0.38), f'{d}/ic_launcher_crescent_fg.png')
    save(fit(mark, size, 0.38), f'{d}/ic_launcher_classic_fg.png')

# Settings previews for the icon picker (the alias names are persisted).
save(on_disc(mark, 256, 'circle'), 'assets/icon/preview_crescent.png')
save(fit(app_logo, 256, 0.02), 'assets/icon/preview_default.png')
save(on_disc(mark, 256, 'square'), 'assets/icon/preview_classic.png')
