#!/usr/bin/env bash
# Export the one-pint page and brotli the engine so it fits Cloudflare's 25 MB file cap.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
GODOT="${GODOT:-/tmp/godot-dl/Godot.app/Contents/MacOS/Godot}"
cd "$ROOT"
rm -rf build
mkdir -p build
"$GODOT" --headless --path "$ROOT" --import --quit
"$GODOT" --headless --path "$ROOT" --export-release "Web" "$ROOT/build/index.html"
compress_py() {
	python3 - <<'PY'
import pathlib, sys
import brotli
path = pathlib.Path("build/index.wasm")
raw = path.read_bytes()
packed = brotli.compress(raw, quality=11)
path.write_bytes(packed)
print(f"wasm {len(raw)} -> {len(packed)} bytes")
if len(packed) > 25 * 1024 * 1024:
    sys.exit("wasm is still over 25 MB")
PY
}
if python3 -c 'import brotli' 2>/dev/null; then
	compress_py
elif command -v brotli >/dev/null 2>&1; then
	brotli -q 11 -c build/index.wasm > build/index.wasm.br
	mv build/index.wasm.br build/index.wasm
	echo "wasm compressed with brotli"
else
	python3 -m venv /tmp/nl-brotli
	/tmp/nl-brotli/bin/pip install -q brotli
	/tmp/nl-brotli/bin/python - <<'PY'
import pathlib, sys
import brotli
path = pathlib.Path("build/index.wasm")
raw = path.read_bytes()
packed = brotli.compress(raw, quality=11)
path.write_bytes(packed)
print(f"wasm {len(raw)} -> {len(packed)} bytes")
if len(packed) > 25 * 1024 * 1024:
    sys.exit("wasm is still over 25 MB")
PY
fi
cat > build/_headers <<'EOF'
/index.wasm
  Content-Type: application/wasm
  Cache-Control: public, max-age=60, must-revalidate

/index.pck
  Content-Type: application/octet-stream
  Cache-Control: public, max-age=60, must-revalidate

/*.js
  Content-Type: application/javascript
EOF
# Phones may have cached the earlier wasm response for a year. A new query
# string makes the next load fetch the engine again.
python3 - <<'PY'
from pathlib import Path
path = Path("build/index.js")
text = path.read_text()
replacements = {
    "return `${loadPath}.wasm`;": "return `${loadPath}.wasm?v=2`;",
    "preloader.loadPromise(`${loadPath}.wasm`, size, true)": "preloader.loadPromise(`${loadPath}.wasm?v=2`, size, true)",
    "this.preloadFile(pack, pack),": "this.preloadFile(`${pack}?v=3`, pack),",
}
for old, new in replacements.items():
    if old not in text:
        raise SystemExit(f"could not cache-bust the wasm URL in index.js: {old}")
    text = text.replace(old, new, 1)
path.write_text(text)
PY
echo "Ready in web/build. From web/: npx wrangler deploy"
