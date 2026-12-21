"""Fruit growing in the Breeding House boosts new hops by growth stage:
trees give the most in full bloom (least as saplings), bushes give the most
before any fruit shows (least once ripe). The boost is drawn on the spider
chart as a gold band. (The full behaviour runs in Godot:
scripts/tests/fruit_coculture_test.gd.)"""
from __future__ import annotations

import re

from helpers import read

STAGES = ["sprout", "young", "growing", "fruiting", "ripe"]
NO_FRUIT_YET = ["sprout", "young", "growing"]


def _curves() -> dict[str, dict[str, float]]:
    src = read("scripts/farming/fruit_coculture.gd")
    block = src[src.index("const STRENGTH"):]
    block = block[: block.index("\n}\n")]
    out = {}
    for habit, body in re.findall(r'"(tree|bush)": \{([^}]*)\}', block):
        out[habit] = {k: float(v) for k, v in re.findall(r'"(\w+)": ([0-9.]+)', body)}
    return out


def test_each_curve_covers_every_stage() -> None:
    curves = _curves()
    assert set(curves) == {"tree", "bush"}
    for c in curves.values():
        assert list(c) == STAGES
        assert max(c.values()) == 1.0          # the peak is the full +2.5
        assert all(0.0 <= v <= 1.0 for v in c.values())


def test_highest_boost_is_two_and_a_half_points() -> None:
    src = read("scripts/farming/fruit_coculture.gd")
    assert "const BOOST: float = 2.5" in src
    assert "const MAX_PER_SPOKE: float = 2.5" in src


def test_trees_peak_in_full_bloom_and_are_weakest_as_saplings() -> None:
    tree = _curves()["tree"]
    assert max(tree, key=tree.get) == "growing"     # the blossom stage
    assert min(tree, key=tree.get) == "sprout"
    src = read("scripts/farming/fruit_coculture.gd")
    assert '"growing": "full bloom"' in src


def test_bushes_peak_before_fruit_shows_and_are_weakest_ripe() -> None:
    bush = _curves()["bush"]
    peak = max(bush.values())
    assert all(bush[s] < peak for s in ("fruiting", "ripe"))
    assert any(bush[s] == peak for s in NO_FRUIT_YET)
    assert min(bush, key=bush.get) == "ripe"


def test_trees_and_bushes_really_differ() -> None:
    c = _curves()
    assert c["tree"]["ripe"] > c["bush"]["ripe"]
    assert c["bush"]["young"] > c["tree"]["young"]


def test_plant_types_map_to_a_curve() -> None:
    src = read("scripts/farming/fruit_coculture.gd")
    assert '"tree": "tree"' in src and '"bush": "bush"' in src
    assert '"plant": "bush"' in src and '"flower": "tree"' in src
    db = read("scripts/data/fruit_database.gd")
    assert re.search(r'"orange":.*"plant": "tree"', db)
    assert re.search(r'"blueberry":.*"plant": "bush"', db)


def test_boost_uses_the_beds_real_stage_at_cross_time() -> None:
    co = read("scripts/farming/fruit_coculture.gd")
    assert "NurseryArt.bed_stage(" in co            # same stage the sprite shows
    ns = read("scripts/farming/nursery_state.gd")
    assert "FruitCoculture.growing_plants()" in ns
    assert "cv.boost_axes" in ns
    cv = read("scripts/farming/cultivar.gd")
    assert '"boost_axes": boost_axes.duplicate()' in cv
    assert 'd.get("boost_axes", {})' in cv


def test_spider_chart_draws_the_boost() -> None:
    chart = read("scripts/ui/hop_spider_chart.gd")
    assert "BOOST_COLOR" in chart and "boost_values" in chart
    assert '"boost_axes"' in chart
    assert '"fruit boost"' in chart                 # legend
    assert "func base_values" in chart
    prof = read("scripts/farming/hop_flavor_profile.gd")
    assert 'profile["boost_axes"]' in prof
    bench = read("scripts/farming/nursery_bench.gd")
    assert "_attach_boost_preview" in bench         # preview before you cross
    assert "FruitCoculture.growing_plants()" in bench


def test_breeding_scripts_keep_their_global_class_names() -> None:
    # other scripts call these by name (FruitCoculture.apply_boosts, ...)
    for path, name in (
        ("scripts/farming/fruit_coculture.gd", "FruitCoculture"),
        ("scripts/farming/nursery_art.gd", "NurseryArt"),
        ("scripts/farming/hop_flavor_profile.gd", "HopFlavorProfile"),
        ("scripts/ui/hop_spider_chart.gd", "HopSpiderChart"),
    ):
        assert re.search(rf"^class_name {name}\b", read(path), re.MULTILINE), path
