"""Hop nursery art: the greenhouse outside, the room inside, and a rendered
growth stage for every crop a greenhouse bed can grow."""

from __future__ import annotations

import json
import re

from helpers import ROOT, read

ART = ROOT / "assets" / "hop_nursery"
FRUIT_STAGES = ("sprout", "young", "growing", "fruiting", "ripe")
HOP_STAGES = ("seedling", "climbing", "flowering", "mature")


def _sprites(target: str) -> dict:
    return json.loads((ART / f"{target}.json").read_text())["sprites"]


def _plantable() -> list[str]:
    """FruitDB keys growable in a greenhouse bed: the tropicals + the wild fruit."""
    src = read("scripts/data/fruit_database.gd")
    return re.findall(r'^\t"(\w+)":\s*\{[^\n]*"where": "(?:greenhouse|forest)"', src, re.MULTILINE)


def _check(target: str, key: str, sprites: dict) -> None:
    assert key in sprites, f"{target}.json has no {key}"
    png = ART / target / f"{key}.png"
    assert png.exists(), png
    w, h = sprites[key]["w"], sprites[key]["h"]
    assert w > 0 and h > 0
    # PNG header holds the size: the JSON must describe the file it sits beside
    head = png.read_bytes()[16:24]
    assert (int.from_bytes(head[:4], "big"), int.from_bytes(head[4:], "big")) == (w, h), key


def test_every_greenhouse_crop_has_every_growth_stage() -> None:
    keys = _plantable()
    assert len(keys) >= 30 and "banana" in keys and "strawberry" in keys
    sprites = _sprites("plants")
    for k in keys:
        for st in FRUIT_STAGES:
            _check("plants", f"{k}_{st}", sprites)


def test_hop_slots_beds_bench_room_and_exterior_are_rendered() -> None:
    hops = _sprites("hops")
    for slot in range(3):
        for st in HOP_STAGES:
            _check("hops", f"hop_{slot}_{st}", hops)
    beds = _sprites("beds")
    for k in ("bed_greenhouse", "bed_hop"):
        _check("beds", k, beds)
    inside = _sprites("interior")
    _check("interior", "greenhouse_int", inside)
    _check("interior", "breeding_bench", inside)
    assert inside["greenhouse_int"]["origin"] == [390.0, 280.0]
    outside = _sprites("exterior")
    _check("exterior", "greenhouse_ext", outside)
    _check("exterior", "greenhouse_ext_ground", outside)
    _check("exterior", "greenhouse_ext_back", outside)
    # every exterior pass shares one frame, so they line up
    a = outside["greenhouse_ext"]
    for k in ("greenhouse_ext_ground", "greenhouse_ext_back"):
        b = outside[k]
        assert (a["w"], a["h"], a["anchor"]) == (b["w"], b["h"], b["anchor"])


def test_exterior_glass_shows_whats_growing_inside() -> None:
    ext = read("scripts/farming/nursery_exterior.gd")
    # the live contents sit between the back and front layers of the glasshouse
    assert ext.index('"greenhouse_ext_back"') < ext.index('"Inside"') < ext.index('add_child(house)')
    assert "NurseryArt.bed_key(" in ext            # each bed's plant at its real stage
    assert "NurseryArt.hop_slot_stage(" in ext     # each breeding slot's bine
    assert "GreenhouseState" in ext and "NurseryState" in ext and "day_changed" in ext
    # the same stage helpers drive the room inside
    assert "NurseryArt.bed_key(" in read("scripts/farming/greenhouse_bed.gd")
    assert "NurseryArt.hop_slot_stage(" in read("scripts/farming/hop_breeding_art.gd")


def test_art_is_wired_into_the_scenes() -> None:
    art = read("scripts/farming/nursery_art.gd")
    for st in FRUIT_STAGES + HOP_STAGES:
        assert f'"{st}"' in art
    bed = read("scripts/farming/greenhouse_bed.gd")
    assert "NurseryArt.bed_key" in bed and "bed_greenhouse" in bed
    breeding = read("scripts/farming/hop_breeding_art.gd")
    assert "NurseryArt.hop_slot_stage" in breeding and "greenhouse_int" in breeding and "breeding_bench" in breeding
    nursery = read("scenes/hop_nursery.tscn")
    assert "y_sort_enabled = true" in nursery
    outside = read("scenes/outside.tscn")
    assert "nursery_exterior.gd" in outside
    assert (ROOT / "tools" / "blender" / "hop_nursery" / "build.py").exists()


def test_stage_thresholds_match_the_growth_rules() -> None:
    """Mirror of NurseryArt.fruit_stage / hop_stage, so a change there is deliberate."""
    src = read("scripts/farming/nursery_art.gd")
    for needle in ("growth < 0.2", "growth < 0.5", "growth < 0.8", "p >= 0.6", "p >= 0.25"):
        assert needle in src, needle
