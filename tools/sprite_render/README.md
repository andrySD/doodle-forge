# Sprite render (GLB → isometric PNG)

Offline Blender tool that re-renders 3D `.glb` models into square isometric
PNG sprites for the Flutter/Flame app. The game stays 2D; only asset quality
improves.

## Provenance

The checked-in sprites in `assets/sprites/` were rendered from the
**Kenney Tower Defense Kit** (<https://kenney.nl/assets/tower-defense-kit>),
licensed **CC0 1.0** (public domain dedication). The source `.glb` files are
not committed; keep your own copy from Kenney and point `MODELS_DIR` at it.
Attribution and license notices for all repository assets are in
[`CREDITS.md`](../../CREDITS.md).

## Requirements

- **Blender** 4.x or 5.x (macOS app is fine)
- Source `.glb` files on disk (not committed to this repo)

Default Blender binary (macOS):

```text
/Applications/Blender.app/Contents/MacOS/Blender
```

Override with `BLENDER=/path/to/Blender`.

## Inputs

| Flag / env | Meaning |
| --- | --- |
| `--models-dir` / `MODELS_DIR` | Folder of `.glb` files (+ textures as required by the pack) |
| `--out-dir` / `OUT_DIR` | Output PNGs (default: `assets/sprites`) |
| `--manifest` / `MANIFEST` | JSON list of basenames to render |
| `--size` / `SIZE` | Square resolution (default from manifest: 256) |
| `--only a,b` | Render a subset of the manifest |

Default `MODELS_DIR` in [`run.sh`](run.sh) points at the local tower-defense
kit GLB folder under Downloads. Change it if your models live elsewhere.

## Run

From the repo root:

```bash
chmod +x tools/sprite_render/run.sh
./tools/sprite_render/run.sh
```

Smoke-test one model:

```bash
./tools/sprite_render/run.sh --only tower-square-top-a
```

Custom paths:

```bash
MODELS_DIR=/path/to/glbs OUT_DIR=assets/sprites ./tools/sprite_render/run.sh
```

Or call Blender directly:

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b \
  -P tools/sprite_render/render_sprites.py -- \
  --models-dir /path/to/glbs \
  --out-dir assets/sprites \
  --manifest tools/sprite_render/manifest.json
```

## After rendering

Regenerate typed assets:

```bash
fvm dart run build_runner build
```

## Camera conventions

- Orthographic camera
- Isometric rotation: X ≈ 35.264°, Z = 45°
- Transparent background (RGBA PNG)
- Model centered; ortho scale fitted to bounds with margin
- Soft dual sun lights (EEVEE)

Keep this camera fixed so all sprites share the same angle as you add models
to [`manifest.json`](manifest.json).
