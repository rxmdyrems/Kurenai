from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SHEET = ROOT / "assets/brand/kurenai-brand-sheet.png"
ICON = ROOT / "assets/icon"
EXP = ROOT / "assets/brand/expressions"

sheet = Image.open(SHEET).convert("RGBA")

# These boxes are manually identified from the supplied composite sheet. They
# preserve source pixels and transparent backgrounds; no artwork is invented.
boxes = {
    "logo_mark": (700, 645, 965, 930),
    "badge": (405, 640, 705, 935),
    "wordmark": (445, 75, 755, 270),
    "hero": (1035, 0, 1535, 405),
    "happy": (25, 380, 300, 650),
    "annoyed": (295, 380, 570, 650),
    "excited": (565, 380, 850, 650),
    "angry": (845, 380, 1145, 650),
    "love": (1160, 380, 1505, 650),
    "full_body": (0, 615, 430, 1024),
}


def square_fit(im, size, background=(0, 0, 0, 0), padding=0.08):
    side = max(im.width, im.height)
    canvas = Image.new("RGBA", (side, side), background)
    canvas.alpha_composite(im, ((side - im.width) // 2, (side - im.height) // 2))
    inner = int(size * (1 - padding * 2))
    canvas.thumbnail((inner, inner), Image.Resampling.LANCZOS)
    out = Image.new("RGBA", (size, size), background)
    out.alpha_composite(canvas, ((size - canvas.width) // 2, (size - canvas.height) // 2))
    return out

# Canonical Flutter assets.
logo = square_fit(sheet.crop(boxes["logo_mark"]), 192)
badge = square_fit(sheet.crop(boxes["badge"]), 690, background=(0, 0, 0, 255), padding=0.04)
logo.save(ICON / "logo_mark.png")
badge.save(ICON / "app_icon.png")

word = sheet.crop(boxes["wordmark"])
bbox = word.getchannel("A").getbbox()
if bbox:
    word = word.crop(bbox)
word.thumbnail((545, 70), Image.Resampling.LANCZOS)
word_out = Image.new("RGBA", (545, 70), (0, 0, 0, 0))
word_out.alpha_composite(word, ((545 - word.width) // 2, (70 - word.height) // 2))
word_out.save(ICON / "wordmark.png")

# All selectable previews are Kurenai-branded; none retain the legacy mark.
preview_sources = {
    "preview_default.png": "badge",
    "preview_crescent.png": "logo_mark",
    "preview_classic.png": "happy",
}
for target, source in preview_sources.items():
    crop = sheet.crop(boxes[source])
    square_fit(crop, 192, background=(0, 0, 0, 255), padding=0.04).save(ICON / target)

# Individual expression and character assets for future Android UI surfaces.
for name in ("happy", "annoyed", "excited", "angry", "love", "hero", "full_body"):
    EXP.mkdir(parents=True, exist_ok=True)
    sheet.crop(boxes[name]).save(EXP / f"{name}.png")

# Android launcher raster fallbacks: use the Kurenai badge consistently at all
# densities and for both adaptive-icon foreground fallbacks.
for path in (ROOT / "android/app/src/main/res").rglob("*.png"):
    if path.name.startswith("ic_launcher"):
        size = Image.open(path).size
        square_fit(sheet.crop(boxes["badge"]), max(size), background=(0, 0, 0, 255), padding=0.04).resize(size, Image.Resampling.LANCZOS).save(path)

# Adaptive icons use the canonical Kurenai foreground bitmap. This removes the
# inherited vector artwork while keeping all existing Android aliases intact.
for name in ("ic_launcher.xml", "ic_launcher_classic.xml", "ic_launcher_crescent.xml"):
    path = ROOT / "android/app/src/main/res/mipmap-anydpi-v26" / name
    path.write_text('''<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n    <background android:drawable="@color/ic_launcher_bg" />\n    <foreground android:drawable="@mipmap/ic_launcher_fg" />\n</adaptive-icon>\n''')

for path in (ROOT / "android/app/src/main/res/drawable").glob("ic_launcher_crescent_*.xml"):
    path.unlink()

# Make the supplied sheet and expression exports runtime-declared assets.
pubspec = ROOT / "pubspec.yaml"
text = pubspec.read_text()
needle = "    - assets/icon/wordmark.png\n"
replacement = "    - assets/brand/kurenai-brand-sheet.png\n    - assets/brand/expressions/\n" + needle
if "    - assets/brand/kurenai-brand-sheet.png\n" not in text:
    text = text.replace(needle, replacement)
pubspec.write_text(text)

print("Kurenai Android branding assets migrated from", SHEET)
