#!/bin/sh
# Stage the 2D pixel-sprite edition into web2/dist for Cloudflare assets.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
cd "$ROOT"

python3 tools/generate_pixel_art.py

rm -rf dist
mkdir -p dist/css dist/js dist/assets/sprites

cp index.html dist/index.html
cp css/game.css dist/css/game.css
cp js/*.js dist/js/
cp -R assets/sprites/. dist/assets/sprites/
cp _headers dist/_headers

# Keep cache-bust query on the staged HTML.
python3 - <<'PY'
from pathlib import Path
p = Path("dist/index.html")
text = p.read_text(encoding="utf-8")
if "?v=1" not in text:
    raise SystemExit("staged index.html is missing ?v=1 cache-busting")
p.write_text(text, encoding="utf-8")
PY

echo "staged web2/dist"
