"""The remade livery symbols: every palette shape has drawn art in data/livery_vinyls.json,
the art fits the unit box, and every shape has a name. (Godot itself checks that each ring
can be filled: scripts/tests/livery_vinyls_test.gd.)"""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LIB = (ROOT / "scripts/ui/livery/livery_shape_library.gd").read_text(encoding="utf-8")
EXTRA = (ROOT / "scripts/ui/livery/livery_shape_extra.gd").read_text(encoding="utf-8")
VINYLS = json.loads((ROOT / "data/livery_vinyls.json").read_text(encoding="utf-8"))
CODE_DRAWN = {"Primitives", "Patterns", "Competition Unlocks"}


def _categories() -> dict:
    block = LIB.split("const CATEGORIES := {", 1)[1].split("\n}", 1)[0]
    out = {}
    for name, ids in re.findall(r'^\t"([^"]+)":\s*\[(.*?)\]', block, re.M | re.S):
        out[name] = re.findall(r'"([a-z0-9_]+)"', ids)
    return out


def test_every_palette_shape_has_drawn_art() -> None:
    cats = _categories()
    for want in ("Brewing", "Lauter", "Nature", "Animals", "Dogs", "Symbols", "Farm", "Crest",
                 "Bar Games & Sports", "Framing & Can Design", "Characters & Props"):
        assert cats.get(want), want
    for cat, ids in cats.items():
        if cat in CODE_DRAWN:
            continue
        for sid in ids:
            assert sid in VINYLS, f"{cat}: {sid} has no art in data/livery_vinyls.json"


def test_old_ids_from_saved_designs_are_still_in_the_palette() -> None:
    ids = {sid for v in _categories().values() for sid in v}
    old = ["hop", "hop_long", "barley", "pint", "barrel", "fermentor_vertical", "fermentor_horizontal",
           "brewhouse", "mash_paddle", "tri_clamp", "beer_mug", "pint_glass", "bottle", "can",
           "tap_fountain", "side_pull_tap", "cask", "bottle_opener", "bottle_cap", "leaf", "mountain",
           "sun", "moon", "raindrop", "cloud", "waves", "tree", "pine", "pine_tree", "tall_grass",
           "campfire", "paw", "fish", "bird", "cat", "wolf", "rabbit", "bee", "flag", "compass", "anchor",
           "spiderweb", "beehive", "bridge", "bridge_modern", "bridge_covered", "bridge_suspension",
           "bridge_stone_arch", "barn", "field", "road", "river", "shield", "lion", "dartboard", "dart",
           "cornhole_board", "cornhole_bags", "football", "hockey_sticks", "crest", "ribbon", "banner",
           "wheat_stalks", "hop_vines", "oak_leaves", "stripes_bold", "checker_band", "sunburst",
           "color_block", "beer_mascot", "celtic_knot", "flames", "mosaic_cave", "prohibition", "skull",
           "hop_head_skull", "eyeglasses", "safety_goggles", "hat", "hardhat"]
    assert not [sid for sid in old if sid not in ids]
    assert '"hop_wide": return _baked("hop")' in LIB


def test_art_fits_the_unit_box() -> None:
    for sid, rings in VINYLS.items():
        assert rings, sid
        for flat in rings:
            assert len(flat) >= 6 and len(flat) % 2 == 0, sid
            assert all(-0.5 <= v <= 0.5 for v in flat), sid


def test_drawn_art_wins_over_the_code_drawn_fallbacks() -> None:
    body = LIB.split("static func polygons(id: String) -> Array:", 1)[1]
    assert body.index("if has_baked(id):") < body.index("match id:")


def test_every_shape_has_a_name() -> None:
    names = set(re.findall(r'^\t"([a-z0-9_]+)":', LIB.split("const DISPLAY_NAMES", 1)[1].split("\n}", 1)[0], re.M))
    names |= set(re.findall(r'^\t"([a-z0-9_]+)":', EXTRA.split("const NAMES", 1)[1], re.M))
    simple = {"hop", "barley", "barrel", "cask", "leaf"}
    for cat, ids in _categories().items():
        if cat in CODE_DRAWN:
            continue
        for sid in ids:
            assert sid in names or sid in simple or "_" not in sid, sid
