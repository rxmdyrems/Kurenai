# Kurenai brand assets

This production asset library follows the Kurenai brand sheet supplied for the migration. The lotus is the primary mark; the kitsune mascot is a secondary illustration for onboarding and selected empty states. The palette stays black, crimson, white, and neutral gray. No inherited crescent artwork is used as Kurenai identity.

## Library map

- `logo/kurenai-lotus.svg` and `.png` — standalone lotus symbol; SVG is the scalable master and PNG is a 1024px transparent export.
- `logo/kurenai-wordmark.svg` and `.png` — standalone KURENAI wordmark on transparency. For exact typography use the SVG source.
- `logo/kurenai-primary.svg` and `.png` — horizontal lotus + wordmark lockup on transparency.
- `logo/kurenai-circular.svg` and `.png` — circular lotus/wordmark lockup; PNG is 1024px.
- `mascot/kurenai-mascot-full.png` — full-body transparent mascot master, 1920×1920.
- `expressions/kurenai-expression-*.png` — five separate 1920×1920 transparent head-and-shoulders expressions: affectionate, focused, happy, neutral, and surprised.
- `app_icon/` — opaque square/circle/soft-square launcher compositions and transparent adaptive foreground/background masters, all 1024px.
- `decorations/kurenai-lotus-pattern.svg` — subtle repeat of the approved lotus mark.
- `palette/kurenai-colors.json` — machine-readable brand palette.
- `tools/render_assets.py` — reproducible vector-to-PNG and Android launcher export source; updates an iOS icon catalog only when that platform directory exists.
- `tools/validate_assets.py` — checks image transparency and dimensions, asset references, localization JSON, and platform metadata.

The app-facing legacy paths in `assets/icon/` and Android mipmap directories are intentionally retained where their names/IDs are persisted or referenced by installed versions; their actual artwork has been replaced with Kurenai lotus assets.

## Palette

| Token | Hex | Intended use |
|---|---|---|
| Crimson | `#F20B2D` | Lotus mark and accent |
| Black | `#090507` | Icon/background and ink |
| White | `#FFF4F4` | Wordmark and light mascot fur |
| Gray | `#8E8588` | Neutral UI support |

## Regenerate vector-derived assets

Requires Python 3, Pillow, and CairoSVG:

```sh
python3 -m pip install Pillow CairoSVG
python3 assets/branding/kurenai/tools/render_assets.py
python3 assets/branding/kurenai/tools/validate_assets.py
```

The renderer writes standalone logo exports, app-icon masters, Flutter compatibility assets, and density-specific Android launcher PNGs. It updates iOS AppIcon catalog sizes only when that platform is present. Mascot artwork is supplied as transparent production PNGs and is not altered by the renderer.
