#!/usr/bin/env python3
"""Static validation for the Kurenai production asset library and app references."""
from __future__ import annotations

import json
import plistlib
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[4]
BRAND = ROOT / "assets/branding/kurenai"
errors: list[str] = []
checks = 0


def check(condition: bool, message: str) -> None:
    global checks
    checks += 1
    if not condition:
        errors.append(message)


# Raster assets: require real alpha on production transparent masters.
transparent_pngs = [
    BRAND / "mascot/kurenai-mascot-full.png",
    *sorted((BRAND / "expressions").glob("kurenai-expression-*.png")),
    BRAND / "logo/kurenai-lotus.png",
    BRAND / "logo/kurenai-wordmark.png",
    BRAND / "logo/kurenai-primary.png",
    BRAND / "logo/kurenai-circular.png",
    BRAND / "app_icon/kurenai-adaptive-foreground.png",
]
for path in transparent_pngs:
    check(path.is_file(), f"Missing transparent PNG: {path.relative_to(ROOT)}")
    if path.is_file():
        with Image.open(path) as image:
            check(image.mode in ("RGBA", "LA"), f"Expected alpha channel: {path.relative_to(ROOT)}")
            check(image.size[0] > 0 and image.size[1] > 0, f"Invalid image size: {path.relative_to(ROOT)}")
            if image.mode in ("RGBA", "LA"):
                alpha = image.getchannel("A")
                check(alpha.getextrema()[0] == 0, f"Expected transparent background: {path.relative_to(ROOT)}")

mascot = BRAND / "mascot/kurenai-mascot-full.png"
if mascot.is_file():
    with Image.open(mascot) as image:
        check(image.size == (1920, 1920), "Full mascot master must be 1920x1920")
for path in (BRAND / "expressions").glob("kurenai-expression-*.png"):
    with Image.open(path) as image:
        check(image.size == (1920, 1920), f"Expression master must be 1920x1920: {path.name}")

# Parse vector sources and palette data.
for path in sorted(BRAND.rglob("*.svg")):
    try:
        ET.parse(path)
        check(True, f"Valid SVG: {path.relative_to(ROOT)}")
    except ET.ParseError as exc:
        check(False, f"Invalid SVG {path.relative_to(ROOT)}: {exc}")
try:
    json.loads((BRAND / "palette/kurenai-colors.json").read_text(encoding="utf-8"))
    check(True, "Palette JSON is valid")
except (OSError, json.JSONDecodeError) as exc:
    check(False, f"Palette JSON is invalid: {exc}")

# Every bundled Kurenai asset referenced by Dart source must exist.
asset_prefix = "assets/branding/kurenai/"
for source in (ROOT / "lib").rglob("*.dart"):
    text = source.read_text(encoding="utf-8")
    for relative in re.findall(r"assets/branding/kurenai/[A-Za-z0-9_./-]+", text):
        check((ROOT / relative).is_file(), f"Missing Dart asset reference in {source.relative_to(ROOT)}: {relative}")
pubspec = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
check("assets/branding/kurenai/" in pubspec, "pubspec.yaml must bundle the Kurenai asset directory")

# Localizations and changed Android XML must remain parseable.
for path in sorted((ROOT / "lib/l10n").glob("*.arb")):
    try:
        json.loads(path.read_text(encoding="utf-8"))
        check(True, f"Valid ARB JSON: {path.name}")
    except json.JSONDecodeError as exc:
        check(False, f"Invalid ARB JSON {path.name}: {exc}")
xml_paths = [ROOT / "android/app/src/main/AndroidManifest.xml"]
xml_paths += sorted((ROOT / "android/app/src/main/res/mipmap-anydpi-v26").glob("*.xml"))
xml_paths += sorted((ROOT / "android/app/src/main/res/drawable").glob("ic_kurenai_*.xml"))
for path in xml_paths:
    try:
        ET.parse(path)
        check(True, f"Valid Android XML: {path.relative_to(ROOT)}")
    except ET.ParseError as exc:
        check(False, f"Invalid Android XML {path.relative_to(ROOT)}: {exc}")

# Validate iOS metadata only when the platform project is present.
ios_set = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
if ios_set.is_dir():
    try:
        ios_config = json.loads((ios_set / "Contents.json").read_text(encoding="utf-8"))
        for item in ios_config.get("images", []):
            filename = item.get("filename")
            if not filename:
                continue
            icon_path = ios_set / filename
            check(icon_path.is_file(), f"Missing iOS app icon: {filename}")
            if icon_path.is_file():
                expected = round(float(item["size"].split("x")[0]) * float(item["scale"].removesuffix("x")))
                with Image.open(icon_path) as image:
                    check(image.size == (expected, expected), f"Wrong iOS icon dimensions: {filename}")
                    check(image.mode == "RGB", f"iOS app icon must be opaque RGB: {filename}")
        check(True, "iOS AppIcon catalog JSON is valid")
    except (OSError, json.JSONDecodeError, KeyError, ValueError) as exc:
        check(False, f"iOS AppIcon catalog is invalid: {exc}")
    try:
        info = plistlib.loads((ROOT / "ios/Runner/Info.plist").read_bytes())
        check(info.get("CFBundleDisplayName") == "Kurenai", "iOS bundle display name must be Kurenai")
        schemes = [scheme for entry in info.get("CFBundleURLTypes", []) for scheme in entry.get("CFBundleURLSchemes", [])]
        check("kurenai" in schemes, "iOS must register the Kurenai deep-link scheme")
        check("zangetsu" in schemes, "iOS must retain the legacy deep-link scheme")
    except (OSError, plistlib.InvalidFileException, ValueError) as exc:
        check(False, f"iOS Info.plist is invalid: {exc}")

if errors:
    print(f"FAILED: {len(errors)} of {checks} checks")
    for error in errors:
        print(f"- {error}")
    sys.exit(1)
print(f"PASS: {checks} static asset, reference, localization, and platform metadata checks")
