"""Pixel-sprite web2 edition checks for noble2.graffold.com."""

from __future__ import annotations

import json
from pathlib import Path

from helpers import ROOT

WEB2 = ROOT / "web2"
SPRITE_ROOT = WEB2 / "assets" / "sprites"
MANIFEST = SPRITE_ROOT / "manifest.json"
FORBIDDEN = (
    "crazy castle",
    "crazycastle",
    "pizza",
    "live music",
    "livemusic",
    "guitar",
    "brassman",
    "rolling keg",
    "rolling-keg",
    "rollingkeg",
)
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
TEXT_SUFFIXES = {".html", ".js", ".css", ".json", ".svg", ".txt", ".md", ".toml", ".sh"}


def _web2_text_files() -> list[Path]:
    skip = {"dist", ".wrangler"}
    out: list[Path] = []
    for path in WEB2.rglob("*"):
        if not path.is_file():
            continue
        if any(part in skip for part in path.parts):
            continue
        if path.suffix.lower() in TEXT_SUFFIXES:
            out.append(path)
    return out


def test_web2_manifest_sprites_exist_and_are_pngs() -> None:
    assert MANIFEST.is_file()
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    assert manifest["tile"] == 16
    files = manifest["files"]
    assert files, "expected generated sprites in the web2 manifest"
    required = [
        "player/idle_down_0.png",
        "player/idle_up_1.png",
        "player/walk_left_3.png",
        "player/walk_right_0.png",
        "npc/thorne_idle_down_0.png",
        "npc/patron_a_walk_down_0.png",
        "props/mash_0.png",
        "props/mash_2.png",
        "props/lantern_0.png",
        "props/lantern_3.png",
        "props/badge_a.png",
        "props/badge_e.png",
        "props/badge_bang.png",
        "props/trophy.png",
        "ui/banner.png",
    ]
    for rel in required:
        assert rel in files, rel
    for rel in files:
        path = SPRITE_ROOT / rel
        assert path.is_file(), rel
        data = path.read_bytes()
        assert data.startswith(PNG_MAGIC), rel
        assert len(data) > 32, rel


def test_web2_has_zero_forbidden_game_mix_references() -> None:
    for path in _web2_text_files():
        text = path.read_text(encoding="utf-8", errors="ignore").lower()
        for needle in FORBIDDEN:
            assert needle not in text, f"{path.relative_to(ROOT)} contains {needle!r}"


def test_web2_wrangler_targets_noble2() -> None:
    text = (WEB2 / "wrangler.toml").read_text(encoding="utf-8")
    assert 'name = "noble-liquid-2"' in text
    assert 'pattern = "noble2.graffold.com"' in text
    assert "custom_domain = true" in text
    html = (WEB2 / "index.html").read_text(encoding="utf-8")
    assert 'id="btn-quick-start"' in html
    assert "Quick Start" in html
    assert "?v=1" in html
    assert "https://github.com/graffold/noble_liquid/releases/latest" in html
