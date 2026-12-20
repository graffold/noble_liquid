#!/usr/bin/env bash
# Export the walking brewery teaser and brotli the engine so it fits Cloudflare's 25 MB file cap.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

find_godot() {
	if [[ -n "${GODOT:-}" && -x "${GODOT}" ]]; then
		printf '%s\n' "$GODOT"
		return
	fi
	local candidate
	for candidate in \
		"$(command -v godot 2>/dev/null || true)" \
		"$(command -v godot4 2>/dev/null || true)" \
		"/tmp/godot/godot" \
		"/tmp/godot-dl/Godot.app/Contents/MacOS/Godot" \
		"/Applications/Godot.app/Contents/MacOS/Godot" \
		"$HOME/Applications/Godot.app/Contents/MacOS/Godot"
	do
		if [[ -n "$candidate" && -x "$candidate" ]]; then
			printf '%s\n' "$candidate"
			return
		fi
	done
	echo "Godot 4.6.2 not found. Set GODOT to the editor binary." >&2
	exit 1
}

source_stamp() {
	python3 - <<'PY'
import hashlib
from pathlib import Path
root = Path(".")
h = hashlib.sha256()
skip = {".godot", "build", ".brotli-cache", ".wrangler"}
for path in sorted(p for p in root.rglob("*") if p.is_file()):
    if any(part in skip for part in path.parts):
        continue
    rel = path.as_posix()
    h.update(rel.encode())
    h.update(b"\0")
    h.update(path.read_bytes())
    h.update(b"\0")
print(h.hexdigest())
PY
}

GODOT="$(find_godot)"
echo "Using Godot: $GODOT"
"$GODOT" --version

if [[ ! -f assets/stations/brewhouse.png ]]; then
	python3 tools/prepare_assets.py
fi
python3 tools/generate_pixel_art.py

rm -rf build
mkdir -p build

STAMP_FILE=".godot/.nl_import_stamp"
CURRENT_STAMP="$(source_stamp)"
if [[ -d .godot/imported && -f "$STAMP_FILE" && "$(cat "$STAMP_FILE")" == "$CURRENT_STAMP" ]]; then
	echo "Skipping Godot import; sources match $STAMP_FILE"
else
	"$GODOT" --headless --path "$ROOT" --import --quit
	mkdir -p .godot
	printf '%s\n' "$CURRENT_STAMP" > "$STAMP_FILE"
fi

"$GODOT" --headless --path "$ROOT" --export-release "Web" "$ROOT/build/index.html"
cp "$ROOT/fonts/Outfit.ttf" "$ROOT/fonts/ZillaSlab-Bold.ttf" "$ROOT/build/"

compress_wasm() {
	local py="$1"
	"$py" - <<'PY'
import hashlib
import pathlib
import sys

import brotli

path = pathlib.Path("build/index.wasm")
raw = path.read_bytes()
digest = hashlib.sha256(raw).hexdigest()
cache_dir = pathlib.Path(".brotli-cache")
cache_dir.mkdir(exist_ok=True)
cache_path = cache_dir / f"{digest}.q11.br"
if cache_path.is_file():
    packed = cache_path.read_bytes()
    print(f"wasm cache hit {digest[:12]} {len(raw)} -> {len(packed)} bytes")
else:
    packed = brotli.compress(raw, quality=11)
    cache_path.write_bytes(packed)
    print(f"wasm {len(raw)} -> {len(packed)} bytes")
path.write_bytes(packed)
if len(packed) > 25 * 1024 * 1024:
    sys.exit("wasm is still over 25 MB")
PY
}

if python3 -c 'import brotli' 2>/dev/null; then
	compress_wasm python3
elif python3 -m pip install -q brotli >/dev/null 2>&1 && python3 -c 'import brotli' 2>/dev/null; then
	compress_wasm python3
elif command -v brotli >/dev/null 2>&1; then
	brotli -q 11 -c build/index.wasm > build/index.wasm.br
	mv build/index.wasm.br build/index.wasm
	echo "wasm compressed with brotli"
else
	python3 -m venv /tmp/nl-brotli
	/tmp/nl-brotli/bin/pip install -q brotli
	compress_wasm /tmp/nl-brotli/bin/python
fi

python3 - <<'PY'
from pathlib import Path
pck = Path("build/index.pck")
wasm = Path("build/index.wasm")
limit = 25 * 1024 * 1024
for path in Path("build").iterdir():
    if path.is_file() and path.stat().st_size > limit:
        raise SystemExit(f"{path.name} is {path.stat().st_size} bytes, over the 25 MiB cap")
print(f"pck {pck.stat().st_size} bytes")
print(f"wasm {wasm.stat().st_size} bytes")
if pck.stat().st_size > 15 * 1024 * 1024:
    raise SystemExit("index.pck is over the 15 MiB target")
if pck.stat().st_size > int(1.2 * 1024 * 1024):
    raise SystemExit("index.pck is over the 1.2 MiB slice target")
PY

cat > build/_headers <<'EOF'
/index.wasm
  Content-Type: application/wasm
  Cache-Control: public, max-age=60, must-revalidate

/index.pck
  Content-Type: application/octet-stream
  Cache-Control: public, max-age=60, must-revalidate

/index.js
  Content-Type: application/javascript
  Cache-Control: public, max-age=60, must-revalidate

/index.html
  Cache-Control: public, max-age=60, must-revalidate
EOF

# Phones may have cached earlier wasm/pck responses. A new query string
# makes the next load fetch the walking-brewery build.
python3 - <<'PY'
from pathlib import Path
path = Path("build/index.js")
text = path.read_text()
replacements = {
    "return `${loadPath}.wasm`;": "return `${loadPath}.wasm?v=11`;",
    "preloader.loadPromise(`${loadPath}.wasm`, size, true)": "preloader.loadPromise(`${loadPath}.wasm?v=11`, size, true)",
    "this.preloadFile(pack, pack),": "this.preloadFile(`${pack}?v=11`, pack),",
}
for old, new in replacements.items():
    if old not in text:
        raise SystemExit(f"could not cache-bust the wasm URL in index.js: {old}")
    text = text.replace(old, new, 1)
path.write_text(text)
print("cache-bust query set to v=11")
PY
echo "Ready in web/build. From web/: npx wrangler deploy"
