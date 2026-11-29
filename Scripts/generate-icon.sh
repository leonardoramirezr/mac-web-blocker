#!/bin/bash
# Renders Resources/AppIcon.svg (the source of the app icon) into Resources/AppIcon.icns.
# Needs rsvg-convert (`brew install librsvg`) and iconutil (part of macOS).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SVG="$ROOT/Resources/AppIcon.svg"
ICONSET="$ROOT/build/AppIcon.iconset"

if ! command -v rsvg-convert >/dev/null; then
  echo "rsvg-convert not found. Install it with: brew install librsvg" >&2
  exit 1
fi

rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  rsvg-convert -w "$size" -h "$size" "$SVG" -o "$ICONSET/icon_${size}x${size}.png"
  rsvg-convert -w "$((size * 2))" -h "$((size * 2))" "$SVG" -o "$ICONSET/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$ICONSET" -o "$ROOT/Resources/AppIcon.icns"
echo "Wrote $ROOT/Resources/AppIcon.icns"
