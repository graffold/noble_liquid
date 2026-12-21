"""Pixel-art pipeline and modern-retro teaser asset checks."""

from __future__ import annotations

import json

from helpers import ROOT, read

SPRITE_ROOT = ROOT / "web/assets/sprites"
REQUIRED = (
    "rooms/hall.png",
    "rooms/cellar.png",
    "rooms/taproom.png",
    "rooms/garden.png",
    "player/idle_down_0.png",
    "player/walk_left_3.png",
    "player/walk_right_0.png",
    "props/mash_0.png",
    "props/mash_3.png",
    "props/barrel.png",
    "props/bar.png",
    "props/door_hall.png",
    "props/door_cellar.png",
    "props/door_garden.png",
    "props/trellis_0.png",
    "props/npc_aris.png",
    "props/lantern_0.png",
    "props/badge_e.png",
    "manifest.json",
)


def test_pixel_art_generator_and_manifest_exist() -> None:
    script = read("web/tools/generate_pixel_art.py")
    assert "outline_opaque" in script
    assert "bake_room" in script
    manifest = json.loads((SPRITE_ROOT / "manifest.json").read_text(encoding="utf-8"))
    assert manifest["tile"] == 16
    assert manifest["room"] == [960, 720]
    for rel in REQUIRED:
        if rel == "manifest.json":
            continue
        assert rel in manifest["files"]
        path = SPRITE_ROOT / rel
        assert path.is_file(), rel
        assert path.stat().st_size < 400_000


def test_teaser_uses_generated_pixel_sprites() -> None:
    brewery = read("web/scripts/brewery.gd")
    player = read("web/scripts/player.gd")
    export = read("web/export_web.sh")
    assert "assets/sprites/rooms/" in brewery
    assert "assets/sprites/props/mash_" in brewery
    assert "TEXTURE_FILTER_NEAREST" in brewery
    assert "assets/sprites/player/idle_%s_0.png" in player
    assert "generate_pixel_art.py" in export
    assert "iris.gd" in brewery


def test_generated_sprite_pack_stays_tiny() -> None:
    total = sum(path.stat().st_size for path in SPRITE_ROOT.rglob("*") if path.is_file())
    assert total < 1_500_000
