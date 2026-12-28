"""Saved livery colours: a ROYGBIV starter set plus the game's own house colours."""

from __future__ import annotations

import re

from helpers import read

# Classic rainbow, as 8-digit HTML hex with alpha (the palette's stored form).
RAINBOW = {
    "red": "ff0000ff",
    "orange": "ff7f00ff",
    "yellow": "ffff00ff",
    "green": "00aa00ff",
    "blue": "0055ffff",
    "indigo": "4b0082ff",
    "violet": "8b00ffff",
}

# Original starter swatches — still present so existing looks stay one click away.
ORIGINAL = ["ffffffff", "000000ff", "d4a832ff", "8b1e1eff", "1e5f8bff", "2e7d32ff"]

# House / livery defaults the game already uses (not an invented palette).
HOUSE = {
    "ffa914ff": "StarterBrands gold (Pale Never Fails lid, Saison label)",
    "f2cf7eff": "DESIGN.md brass",
    "fbf5f0ff": "DESIGN.md cream",
    "2f5f78ff": "DESIGN.md board / Gold Hop mark",
    "1b3342ff": "DESIGN.md navy",
    "335757ff": "GameManager default brand teal",
    "8c1a1fff": "livery wax default",
    "b5652cff": "Copper Pint logo base",
    "8b5a3cff": "DESIGN.md wood",
    "ccccd1ff": "LiveryDesign lid / crown silver",
}


def _hexes(src: str) -> list[str]:
    return [h.lower() for h in re.findall(r'"([0-9a-fA-F]{8})"', src)]


def test_starter_palette_has_rainbow_originals_and_house_colours() -> None:
    pal = read("scripts/ui/livery/livery_palette.gd")
    assert "STARTER_COLORS" in pal
    starter = pal.split("STARTER_COLORS", 1)[1]
    hexes = _hexes(starter.split("]", 1)[0] + "]")
    for name, hx in RAINBOW.items():
        assert hx in hexes, f"rainbow {name} ({hx}) missing from STARTER_COLORS"
    for hx in ORIGINAL:
        assert hx in hexes, f"original starter {hx} missing from STARTER_COLORS"
    for hx, why in HOUSE.items():
        assert hx in hexes, f"house colour {hx} ({why}) missing from STARTER_COLORS"
    assert len(hexes) == len(set(hexes)), "STARTER_COLORS has duplicate hexes"


def test_game_manager_default_palette_matches_starters() -> None:
    gm = read("scripts/core/game_manager.gd")
    pal = read("scripts/ui/livery/livery_palette.gd")
    starter = pal.split("STARTER_COLORS", 1)[1]
    starter_hexes = _hexes(starter.split("]", 1)[0] + "]")
    # GameManager's default array is the new-game palette.
    block = gm.split("var livery_palette", 1)[1].split("\n", 2)[0]
    # The default may span the next line if the array is long.
    if "]" not in block:
        block = gm.split("var livery_palette", 1)[1].split("]", 1)[0]
    gm_hexes = _hexes(block)
    assert gm_hexes == starter_hexes


def test_palette_cap_leaves_room_for_player_saves() -> None:
    pal = read("scripts/ui/livery/livery_palette.gd")
    starter = pal.split("STARTER_COLORS", 1)[1]
    n = len(_hexes(starter.split("]", 1)[0] + "]"))
    m = re.search(r"MAX_COLORS\s*:?=\s*(\d+)", pal)
    assert m, "MAX_COLORS missing"
    assert int(m.group(1)) >= n + 12, "cap must leave room for colours the player saves"


def test_old_saves_keep_custom_colours_and_gain_starters() -> None:
    pal = read("scripts/ui/livery/livery_palette.gd")
    save = read("scripts/core/save_system.gd")
    assert "func merge_starters" in pal or "static func merge_starters" in pal
    assert "merge_starters" in save
    assert "SAVE_VERSION" in save
    version = re.search(r"SAVE_VERSION:\s*int\s*=\s*(\d+)", save)
    assert version and int(version.group(1)) >= 2


def test_colour_dialog_swatch_grid_fits_and_clears_the_label() -> None:
    dlg = read("scripts/ui/color_dialog.gd")
    assert "Saved colours" in dlg
    assert "GridContainer" in dlg
    # Extra starter swatches wrap onto more rows; the picker scroll must shrink
    # so Apply / Cancel stay on the 1280x720 screen.
    assert "swatch_rows" in dlg
    assert "chrome" in dlg
