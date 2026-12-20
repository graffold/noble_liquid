"""Pixel-art pipeline and modern-retro slice asset checks."""

from __future__ import annotations

import json

from helpers import ROOT, read

SPRITE_ROOT = ROOT / "web/assets/sprites"
REQUIRED = (
    "rooms/building.png",
    "player/idle_down_0.png",
    "player/walk_left_3.png",
    "player/walk_right_0.png",
    "props/mash_0.png",
    "props/mash_3.png",
    "props/barrel.png",
    "props/tapwall.png",
    "props/oven_0.png",
    "props/door_brass.png",
    "props/door_crimson.png",
    "props/stairs.png",
    "props/inspector_0.png",
    "props/rival_0.png",
    "props/trap_keg.png",
    "props/lantern_0.png",
    "props/badge_e.png",
    "props/badge_a.png",
    "manifest.json",
)


def test_pixel_art_generator_and_manifest_exist() -> None:
    script = read("web/tools/generate_pixel_art.py")
    assert "outline_opaque" in script
    assert "bake_building" in script
    manifest = json.loads((SPRITE_ROOT / "manifest.json").read_text(encoding="utf-8"))
    assert manifest["tile"] == 16
    assert manifest["building"] == [1280, 720]
    for rel in REQUIRED:
        if rel == "manifest.json":
            continue
        assert rel in manifest["files"]
        path = SPRITE_ROOT / rel
        assert path.is_file(), rel
        assert path.stat().st_size < 400_000


def test_slice_uses_generated_pixel_sprites() -> None:
    brewery = read("web/scripts/brewery.gd")
    player = read("web/scripts/player.gd")
    export = read("web/export_web.sh")
    assert "assets/sprites/rooms/building.png" in brewery
    assert "assets/sprites/props/mash_" in brewery
    assert "TEXTURE_FILTER_NEAREST" in brewery
    assert "assets/sprites/player/idle_%s_0.png" in player
    assert "generate_pixel_art.py" in export
    assert "iris.gd" in brewery


def test_generated_sprite_pack_stays_tiny() -> None:
    total = sum(path.stat().st_size for path in SPRITE_ROOT.rglob("*") if path.is_file())
    assert total < 1_200_000
