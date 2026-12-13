#!/usr/bin/env python3
"""Render production PNG exports from the Kurenai SVG brand masters.

Requires Pillow and CairoSVG. Run from the repository root:
    python3 assets/branding/kurenai/tools/render_assets.py
"""
from __future__ import annotations

from io import BytesIO
from pathlib import Path

import cairosvg
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
REPO = ROOT.parents[2]
BRAND = {
    "crimson": "#F20B2D",
    "black": "#090507",
    "white": "#FFF4F4",
    "gray": "#8E8588",
}

# The outlined multi-petal lotus is redrawn as simple scalable paths from the
# attached Kurenai reference sheet. It intentionally has no crescent geometry.
LOTUS_PATHS = [
    "M256 406 C201 354 173 282 188 174 C250 225 280 300 256 406Z",
    "M256 406 C281 322 328 259 411 222 C395 312 346 372 256 406Z",
    "M256 406 C346 378 425 384 509 430 C417 462 333 454 256 406Z",
    "M256 406 C166 378 87 384 3 430 C95 462 179 454 256 406Z",
    "M256 406 C231 322 184 259 101 222 C117 312 166 372 256 406Z",
    "M256 406 C232 334 238 244 256 129 C274 244 280 334 256 406Z",
]


def svg_doc(content: str, width: int, height: int, viewbox: str | None = None) -> str:
    vb = viewbox or f"0 0 {width} {height}"
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" '
        f'viewBox="{vb}">{content}</svg>'
    )


def lotus(color: str = BRAND["crimson"], stroke: bool = False) -> str:
    if stroke:
        paths = "".join(
            f'<path d="{p}" fill="none" stroke="{color}" stroke-width="17" '
            'stroke-linejoin="round" stroke-linecap="round"/>'
            for p in LOTUS_PATHS
        )
    else:
        paths = "".join(f'<path d="{p}" fill="{color}"/>' for p in LOTUS_PATHS)
    return paths


def render(svg: str, out: Path, width: int, height: int) -> Image.Image:
    png = cairosvg.svg2png(bytestring=svg.encode(), output_width=width, output_height=height)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(png)
    return Image.open(BytesIO(png)).convert("RGBA")


def centered_mark(canvas_size: int, mark_size: int, color: str) -> Image.Image:
    pad = (canvas_size - mark_size) // 2
    mark = render(svg_doc(lotus(color), 512, 512), ROOT / "_mark_tmp.png", mark_size, mark_size)
    result = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    result.alpha_composite(mark, (pad, pad))
    (ROOT / "_mark_tmp.png").unlink(missing_ok=True)
    return result


def save_icon(path: Path, color: str, plate: str, variant: str) -> None:
    size = 1024
    icon = Image.new("RGBA", (size, size), plate)
    draw = ImageDraw.Draw(icon)
    if variant == "circle":
        draw.ellipse((58, 58, 966, 966), fill=BRAND["black"], outline=BRAND["crimson"], width=22)
        mark = centered_mark(830, 620, color)
        icon.alpha_composite(mark, (97, 80))
    elif variant == "soft-square":
        draw.rounded_rectangle((52, 52, 972, 972), radius=218, fill=BRAND["black"])
        mark = centered_mark(790, 590, color)
        icon.alpha_composite(mark, (117, 117))
    else:
        mark = centered_mark(850, 620, color)
        icon.alpha_composite(mark, (87, 87))
    path.parent.mkdir(parents=True, exist_ok=True)
    icon.convert("RGB").save(path, quality=100)


def main() -> None:
    logo_dir = ROOT / "logo"
    palette_dir = ROOT / "palette"
    icon_dir = ROOT / "app_icon"
    for directory in (logo_dir, palette_dir, icon_dir, ROOT / "decorations"):
        directory.mkdir(parents=True, exist_ok=True)
    # Standalone editable vector artwork.
    (logo_dir / "kurenai-lotus.svg").write_text(svg_doc(lotus(BRAND["crimson"], stroke=True), 512, 512), encoding="utf-8")
    word = (
        f'<text x="30" y="208" fill="{BRAND["white"]}" '
        'font-family="Montserrat, DejaVu Sans, sans-serif" font-size="170" '
        'font-weight="700" letter-spacing="16">KURENAI</text>'
    )
    (logo_dir / "kurenai-wordmark.svg").write_text(svg_doc(word, 1300, 260), encoding="utf-8")
    horizontal = (
        f'<g transform="translate(8,8) scale(.40)">{lotus(BRAND["crimson"], stroke=True)}</g>'
        f'<text x="250" y="190" fill="{BRAND["white"]}" '
        'font-family="Montserrat, DejaVu Sans, sans-serif" font-size="150" '
        'font-weight="700" letter-spacing="13">KURENAI</text>'
    )
    (logo_dir / "kurenai-primary.svg").write_text(svg_doc(horizontal, 1320, 230), encoding="utf-8")
    primary = (
        f'<circle cx="256" cy="256" r="237" fill="{BRAND["black"]}" '
        f'stroke="{BRAND["crimson"]}" stroke-width="12"/>'
        f'<g transform="translate(58,55) scale(.77)">{lotus(BRAND["crimson"], stroke=True)}</g>'
        f'<text x="256" y="452" text-anchor="middle" fill="{BRAND["white"]}" '
        'font-family="Montserrat, DejaVu Sans, sans-serif" font-size="48" '
        'font-weight="700" letter-spacing="3">KURENAI</text>'
    )
    (logo_dir / "kurenai-circular.svg").write_text(svg_doc(primary, 512, 512), encoding="utf-8")
    # Reference lotus pattern: repeat only the approved mark; do not introduce a new motif.
    decor = (
        f'<defs><pattern id="p" width="220" height="220" patternUnits="userSpaceOnUse">'
        f'<g transform="translate(38,28) scale(.28)" opacity=".18">{lotus(BRAND["crimson"], stroke=True)}</g>'
        '</pattern></defs><rect width="880" height="440" fill="url(#p)"/>'
    )
    (ROOT / "decorations" / "kurenai-lotus-pattern.svg").write_text(svg_doc(decor, 880, 440), encoding="utf-8")
    palette = {
        "name": "Kurenai",
        "source": "User-supplied Kurenai brand sheet",
        "colors": {
            "crimson": {"hex": BRAND["crimson"], "usage": "Primary lotus and accent"},
            "black": {"hex": BRAND["black"], "usage": "Primary background and ink"},
            "white": {"hex": BRAND["white"], "usage": "Wordmark and light fur"},
            "gray": {"hex": BRAND["gray"], "usage": "Neutral UI support"},
        },
    }
    import json
    (palette_dir / "kurenai-colors.json").write_text(json.dumps(palette, indent=2) + "\n", encoding="utf-8")
    # Common transparent logo exports.
    render(svg_doc(lotus(BRAND["crimson"], stroke=True), 512, 512), logo_dir / "kurenai-lotus.png", 1024, 1024)
    render(svg_doc(word, 1300, 260), logo_dir / "kurenai-wordmark.png", 1300, 260)
    render(svg_doc(horizontal, 1320, 230), logo_dir / "kurenai-primary.png", 1320, 230)
    render(svg_doc(primary, 512, 512), logo_dir / "kurenai-circular.png", 1024, 1024)
    icon_dir.mkdir(parents=True, exist_ok=True)
    save_icon(icon_dir / "kurenai-launcher-square.png", BRAND["crimson"], BRAND["black"], "plain")
    save_icon(icon_dir / "kurenai-launcher-circle.png", BRAND["white"], BRAND["crimson"], "circle")
    save_icon(icon_dir / "kurenai-launcher-soft-square.png", BRAND["crimson"], BRAND["white"], "soft-square")
    # Transparent adaptive-icon foregrounds at 1024px. Safe mark occupies 62% of canvas.
    fg = centered_mark(1024, 640, BRAND["crimson"])
    fg.save(icon_dir / "kurenai-adaptive-foreground.png")
    Image.new("RGB", (1024, 1024), BRAND["black"]).save(icon_dir / "kurenai-adaptive-background.png")
    # App's existing asset paths are retained so old settings and references remain valid.
    for name, src in {
        "app_icon.png": icon_dir / "kurenai-launcher-square.png",
        "logo_mark.png": logo_dir / "kurenai-lotus.png",
        "wordmark.png": logo_dir / "kurenai-wordmark.png",
        "preview_crescent.png": icon_dir / "kurenai-launcher-square.png",
        "preview_default.png": icon_dir / "kurenai-launcher-circle.png",
        "preview_classic.png": icon_dir / "kurenai-launcher-soft-square.png",
    }.items():
        im = Image.open(src).convert("RGBA")
        if "wordmark" in name:
            im.thumbnail((1090, 140), Image.Resampling.LANCZOS)
        else:
            im = im.resize((690 if name == "app_icon.png" else 192,) * 2, Image.Resampling.LANCZOS)
        im.save(REPO / "assets" / "icon" / name)
    # Android legacy density fallbacks and adaptive foreground density resources.
    for density, pixels in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        target = REPO / "android/app/src/main/res" / f"mipmap-{density}"
        target.mkdir(parents=True, exist_ok=True)
        for name, src in {
            "ic_launcher.png": icon_dir / "kurenai-launcher-square.png",
            "ic_launcher_crescent.png": icon_dir / "kurenai-launcher-square.png",
            "ic_launcher_classic.png": icon_dir / "kurenai-launcher-soft-square.png",
        }.items():
            Image.open(src).convert("RGBA").resize((pixels, pixels), Image.Resampling.LANCZOS).save(target / name)
        fgpx = int(pixels * 4.5)
        for name in ("ic_launcher_fg.png", "ic_launcher_classic_fg.png", "ic_launcher_crescent_fg.png"):
            Image.open(icon_dir / "kurenai-adaptive-foreground.png").convert("RGBA").resize((fgpx, fgpx), Image.Resampling.LANCZOS).save(target / name)
    # If an iOS asset catalog is present in a future checkout, keep its opaque
    # square icon slots synchronized too. Current main is Android-only.
    ios_set = REPO / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    if ios_set.is_dir():
        ios_config = json.loads((ios_set / "Contents.json").read_text(encoding="utf-8"))
        ios_master = Image.open(icon_dir / "kurenai-launcher-square.png").convert("RGB")
        for item in ios_config.get("images", []):
            filename = item.get("filename")
            if not filename:
                continue
            logical_size = float(item["size"].split("x")[0])
            scale = float(item["scale"].removesuffix("x"))
            pixels = round(logical_size * scale)
            ios_master.resize((pixels, pixels), Image.Resampling.LANCZOS).save(ios_set / filename)
    print("Rendered Kurenai logo, app icons, palette, and Android launcher exports.")


if __name__ == "__main__":
    main()
