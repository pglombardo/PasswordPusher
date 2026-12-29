#!/usr/bin/env bash
# Render the 1200x630 Open Graph image from template.html.
# Requires Google Chrome (or Chromium) and Python 3 with Pillow.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
SRC="$(cd "$(dirname "$0")" && pwd)"
OUT="${ROOT}/app/assets/images/og-image.png"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

CHROME="$(command -v google-chrome || command -v google-chrome-stable || command -v chromium || command -v chromium-browser)"

# Some environments wrap Chrome with a CDP debugging port that never exits.
# Bound the process when GNU timeout is available; the screenshot is written
# before Chrome would hang.
CHROME_ARGS=(
  --headless=new
  --disable-gpu
  --hide-scrollbars
  --force-device-scale-factor=1
  --window-size=1200,630
  --default-background-color=FFF8F9FA
  --virtual-time-budget=8000
  --screenshot="${TMP}/shot.png"
  "file://${SRC}/template.html"
)
if command -v timeout >/dev/null 2>&1; then
  timeout 20 "${CHROME}" "${CHROME_ARGS[@]}" || true
else
  "${CHROME}" "${CHROME_ARGS[@]}"
fi

if [[ ! -s "${TMP}/shot.png" ]]; then
  echo "Chrome did not write ${TMP}/shot.png" >&2
  exit 1
fi

python3 - "${TMP}/shot.png" "${OUT}" << 'PY'
import sys
from pathlib import Path
from PIL import Image

src, dest = sys.argv[1], sys.argv[2]
im = Image.open(src).convert("RGBA")
if im.size != (1200, 630):
    im = im.resize((1200, 630), Image.Resampling.LANCZOS)

# Flatten onto the template background so no platform paints transparency black.
bg = Image.new("RGBA", im.size, (248, 249, 250, 255))
flat = Image.alpha_composite(bg, im).convert("RGB")
flat.save(dest, "PNG", optimize=True, compress_level=9)

size = Path(dest).stat().st_size
print(f"wrote {dest} {flat.size[0]}x{flat.size[1]} {size} bytes")
PY
