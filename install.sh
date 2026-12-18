#!/usr/bin/env bash
# Install the latest Noble Liquid play build from GitHub releases.
set -euo pipefail

REPO="graffold/noble_liquid"
API="https://api.github.com/repos/${REPO}/releases/latest"

if ! command -v curl >/dev/null 2>&1; then
  echo "curl is required." >&2
  exit 1
fi

os="$(uname -s)"
case "$os" in
  Darwin)
    asset="NobleLiquid-macOS.zip"
    ;;
  Linux)
    asset="NobleLiquid-linux.tar.gz"
    if [ "$(uname -m)" != "x86_64" ]; then
      echo "The Linux build is x86_64. This machine is $(uname -m)." >&2
      echo "Open the project in Godot 4.6: https://github.com/${REPO}" >&2
      exit 1
    fi
    ;;
  MINGW*|MSYS*|CYGWIN*)
    asset="NobleLiquid-windows.zip"
    ;;
  *)
    echo "No build for ${os}. Open the project in Godot 4.6: https://github.com/${REPO}" >&2
    exit 1
    ;;
esac

echo "Looking up the latest Noble Liquid build..."
meta="$(curl -fsSL -H "Accept: application/vnd.github+json" -H "User-Agent: noble-liquid-install" "$API" || true)"
if [ -z "$meta" ] || ! printf '%s' "$meta" | grep -q '"assets"'; then
  echo "No playable build is published yet." >&2
  echo "Releases live at https://github.com/${REPO}/releases" >&2
  echo "Until one exists, open this folder in Godot 4.6 and press Play." >&2
  exit 1
fi

if command -v python3 >/dev/null 2>&1; then
  url="$(printf '%s' "$meta" | python3 -c '
import json, sys
name = sys.argv[1]
rel = json.load(sys.stdin)
for asset in rel.get("assets", []):
    if asset.get("name") == name:
        print(asset.get("browser_download_url", ""))
        raise SystemExit
' "$asset")"
else
  url="$(printf '%s' "$meta" | awk -v name="$asset" '
    index($0, "\"name\": \"" name "\"") { grab = 1; next }
    grab && index($0, "\"browser_download_url\"") {
      sub(/.*"browser_download_url": *"/, "")
      sub(/".*/, "")
      print
      exit
    }
  ')"
fi

if [ -z "${url}" ]; then
  echo "The latest release does not include ${asset}." >&2
  echo "See https://github.com/${REPO}/releases" >&2
  exit 1
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
echo "Downloading ${asset}..."
curl -fL --retry 3 -o "$tmp/pkg" "$url"

case "$os" in
  Darwin)
    unzip -q "$tmp/pkg" -d "$tmp/mac"
    app="$(find "$tmp/mac" -name '*.app' -maxdepth 3 | head -n 1)"
    if [ -z "$app" ]; then
      echo "The download did not contain a Mac app." >&2
      exit 1
    fi
    dest="${HOME}/Applications"
    mkdir -p "$dest"
    name="$(basename "$app")"
    rm -rf "${dest}/${name}"
    ditto "$app" "${dest}/${name}"
    xattr -dr com.apple.quarantine "${dest}/${name}" 2>/dev/null || true
    echo "Installed ${dest}/${name}"
    open "${dest}/${name}"
    ;;
  Linux)
    share="${HOME}/.local/share/noble-liquid"
    mkdir -p "$share" "${HOME}/.local/bin"
    tar -xzf "$tmp/pkg" -C "$share"
    chmod +x "${share}/NobleLiquid.x86_64"
    ln -sfn "${share}/NobleLiquid.x86_64" "${HOME}/.local/bin/noble-liquid"
    echo "Installed. Run: noble-liquid"
    case ":${PATH}:" in
      *":${HOME}/.local/bin:"*) ;;
      *) echo "Add ${HOME}/.local/bin to PATH if the shell cannot find it." ;;
    esac
    ;;
  MINGW*|MSYS*|CYGWIN*)
    dest="${LOCALAPPDATA:-${HOME}/AppData/Local}/NobleLiquid"
    mkdir -p "$dest"
    unzip -qo "$tmp/pkg" -d "$dest"
    echo "Installed ${dest}/NobleLiquid.exe"
    ;;
esac
