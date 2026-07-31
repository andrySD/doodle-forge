#!/usr/bin/env bash
# Batch-render GLB models to isometric PNG sprites via Blender headless.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$ROOT/../.." && pwd)"

BLENDER="${BLENDER:-}"
if [[ -z "$BLENDER" ]]; then
  if [[ -x /Applications/Blender.app/Contents/MacOS/Blender ]]; then
    BLENDER="/Applications/Blender.app/Contents/MacOS/Blender"
  elif command -v blender >/dev/null 2>&1; then
    BLENDER="$(command -v blender)"
  else
    echo "Blender not found. Install Blender or set BLENDER=/path/to/Blender" >&2
    exit 1
  fi
fi

MODELS_DIR="${MODELS_DIR:-$HOME/Downloads/archivos/kenney_tower-defense-kit/Models/GLB format}"
OUT_DIR="${OUT_DIR:-$REPO_ROOT/assets/sprites}"
MANIFEST="${MANIFEST:-$ROOT/manifest.json}"
SIZE="${SIZE:-}"

ARGS=(
  --models-dir "$MODELS_DIR"
  --out-dir "$OUT_DIR"
  --manifest "$MANIFEST"
)

if [[ -n "$SIZE" ]]; then
  ARGS+=(--size "$SIZE")
fi

# Forward extra args (e.g. --only tower-square-top-a)
ARGS+=("$@")

echo "Using Blender: $BLENDER"
"$BLENDER" -b -P "$ROOT/render_sprites.py" -- "${ARGS[@]}"
