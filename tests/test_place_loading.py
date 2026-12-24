"""Place loading screens: every place you walk or drive into gets its own screen."""

from __future__ import annotations

import re

from helpers import ROOT, read


def _places() -> dict[str, str]:
    src = read("scripts/ui/nl_place_loading.gd")
    block = src.split("const PLACES := {", 1)[1].split("}", 1)[0]
    return dict(re.findall(r'"(res://scenes/[a-z0-9_]+\.tscn)":\s*"(\w+)"', block))


def test_every_place_scene_exists() -> None:
    places = _places()
    assert len(places) >= 13
    for path in places:
        assert (ROOT / path.replace("res://", "")).is_file(), path


def test_every_place_has_a_picture_a_meter_text_and_tips() -> None:
    loading = read("scripts/ui/nl_place_loading.gd")
    art = read("scripts/ui/nl_place_art.gd")
    for key in set(_places().values()):
        assert f'"{key}": _art_' in art, f"no picture for {key}"
        assert f'\t\t"{key}":' in art.split("func _draw_meter", 1)[1], f"no meter for {key}"
        assert f'"{key}":' in loading.split("const TEXT := {", 1)[1].split("\n}", 1)[0], f"no title for {key}"
        assert f'"{key}":' in loading.split("const TIPS := {", 1)[1].split("\n}", 1)[0], f"no tips for {key}"


def test_player_mover_sends_scene_changes_through_the_loading_screens() -> None:
    mover = read("scripts/player/player_mover.gd")
    assert 'preload("res://scripts/ui/nl_place_loading.gd")' in mover
    assert mover.count("_change_scene(") >= 4  # the helper + outside, inside, go_to
    assert "get_tree().change_scene_to_file(OUTSIDE_SCENE)" not in mover
    assert "get_tree().change_scene_to_file(INSIDE_SCENE)" not in mover
    # The screen hangs off the autoload, not the root (see _on_node_added).
    assert "try_go_to(get_tree(), path, self," in mover


def test_tests_and_headless_runs_skip_the_screens() -> None:
    loading = read("scripts/ui/nl_place_loading.gd")
    assert 'DisplayServer.get_name() == "headless"' in loading


def test_forest_screen_draws_the_players_own_map() -> None:
    art = read("scripts/ui/nl_place_art.gd")
    assert "ForestMapState" in art
    assert "cell_revealed" in art


def test_meter_is_not_full_until_the_new_place_is_running() -> None:
    loading = read("scripts/ui/nl_place_loading.gd")
    process = loading.split("func _process", 1)[1].split("\nfunc ", 1)[0]
    swap = loading.split("func _swap", 1)[1].split("\nfunc ", 1)[0]
    assert "_set_progress(1.0)" not in process
    assert "_level >= READY_AT" in process
    assert swap.index("change_scene_to_packed") < swap.index("tween_method(_set_progress, _level, 1.0")
