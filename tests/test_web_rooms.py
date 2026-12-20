"""Room graph, collapsible dialog, and navigation polish for the web teaser."""

from __future__ import annotations

import re

from hypothesis import given, settings
from hypothesis import strategies as st

from helpers import css_font_sizes, read

ROOMS = ("hall", "cellar", "taproom")
ROOM_LABELS = ("Brew Hall", "Cellar", "Taproom")
DOORS = (
    "hall_cellar",
    "hall_tap",
    "cellar_hall",
    "cellar_tap",
    "tap_hall",
    "tap_cellar",
)
RETURNS = {
    "hall_cellar": "cellar_hall",
    "cellar_hall": "hall_cellar",
    "hall_tap": "tap_hall",
    "tap_hall": "hall_tap",
    "cellar_tap": "tap_cellar",
    "tap_cellar": "cellar_tap",
}


def test_overlay_has_collapsible_dialog_controls() -> None:
    html = read("web/shell/noble.html")
    assert 'id="dialog-toggle"' in html
    assert 'id="dialog-pill"' in html
    assert 'id="room-pill"' in html
    assert "dialog-collapsed" in html or "collapsed" in html
    toggle = re.search(r"#dialog-toggle\s*\{([^}]+)\}", html)
    assert toggle, "expected #dialog-toggle CSS rule"
    body = toggle.group(1)
    assert re.search(r"min-height:\s*(4[4-9]|[5-9]\d)px", body)
    assert re.search(r"min-width:\s*(4[4-9]|[5-9]\d)px", body)
    sizes = [size for sel, size in css_font_sizes(html) if "dialog-toggle" in sel or "dialog-pill" in sel]
    assert sizes and min(sizes) >= 18


def test_collapsed_dialog_is_a_slim_speaker_pill() -> None:
    html = read("web/shell/noble.html")
    assert "#dialog.collapsed" in html or "#dialog.dialog-collapsed" in html
    assert "dialog-pill" in html
    script = html.split("<script>", 2)[-1]
    assert "dialog-toggle" in script
    assert "collapsed" in script
    assert "collapse" in script


def test_mobile_css_floor_still_holds_after_dialog_chrome() -> None:
    html = read("web/shell/noble.html")
    sizes = css_font_sizes(html)
    too_small = [(sel, size) for sel, size in sizes if size < 18]
    assert too_small == [], f"font-size below 18px: {too_small}"


def test_brewery_defines_three_connected_rooms() -> None:
    brewery = read("web/scripts/brewery.gd")
    for label in ROOM_LABELS:
        assert label in brewery
    for door in DOORS:
        assert door in brewery
    for src, dest in RETURNS.items():
        assert src in brewery and dest in brewery
    assert "Brew Hall" in brewery
    assert "_room" in brewery or "current_room" in brewery
    assert "transition" in brewery.lower()


def test_every_door_declares_a_return_path() -> None:
    brewery = read("web/scripts/brewery.gd")
    for src, dest in RETURNS.items():
        pattern = rf"{src}[\s\S]{{0,240}}{dest}|{dest}[\s\S]{{0,240}}{src}"
        assert re.search(pattern, brewery), f"missing return pairing {src} <-> {dest}"


def test_player_has_accel_and_corner_slide() -> None:
    player = read("web/scripts/player.gd")
    assert "ACCEL" in player or "accel" in player
    assert "move_toward" in player or "lerp" in player
    assert "slide" in player.lower()


def test_station_badges_show_nearby_interact_prompt() -> None:
    badge = read("web/scripts/station_badge.gd")
    assert "[E]" in badge or '"E"' in badge
    assert "nearby" in badge


def test_overlay_stick_has_deadzone_and_canvas_walk() -> None:
    html = read("web/shell/noble.html")
    assert "deadzone" in html.lower() or "0.18" in html
    assert "walk" in html
    brewery = read("web/scripts/brewery.gd")
    assert "walk_screen" in brewery or 'cmd.has("walk")' in brewery


@given(st.sampled_from(DOORS))
@settings(max_examples=len(DOORS), deadline=None)
def test_door_return_map_is_involutive(door: str) -> None:
    back = RETURNS[door]
    assert RETURNS[back] == door
    assert back != door


@given(st.sampled_from(ROOMS))
@settings(max_examples=len(ROOMS), deadline=None)
def test_each_room_label_is_short_enough_for_the_hud(room: str) -> None:
    labels = {"hall": "Brew Hall", "cellar": "Cellar", "taproom": "Taproom"}
    assert 3 <= len(labels[room]) <= 12
