"""Ladder snap/dismount, walk-in warp doors, and varied micro-game verbs."""

from __future__ import annotations

from helpers import read


def test_ladder_state_machine_snaps_and_dismounts_on_landings() -> None:
    brewery = read("web/scripts/brewery.gd")
    player = read("web/scripts/player.gd")
    assert "LADDER_GRAB := 32.0" in brewery
    assert "LADDER_LAND := 24.0" in brewery
    assert "func _tick_ladder()" in brewery
    assert "func _grab_ladder" in brewery
    assert "func _dismount_ladder" in brewery
    assert "func grab_ladder" in player
    assert "func leave_ladder" in player
    assert "global_position.x = ladder_x" in player
    assert "_on_ladder()" not in brewery
    assert "absf(x - 70.0) < 28.0" not in brewery


def test_warp_doors_enter_on_up_not_accidental_walk_in() -> None:
    brewery = read("web/scripts/brewery.gd")
    assert "func _try_up_door()" in brewery
    assert "func _try_walk_door()" not in brewery
    assert "Press Up to duck through the warp door." in brewery
    assert "_stun_grace = 0.95" in brewery
    assert 'banner_text = "OPEN!"' in brewery


def test_microgames_use_distinct_verbs() -> None:
    brewery = read("web/scripts/brewery.gd")
    html = read("web/shell/noble.html")
    assert "_stir_mash" in brewery
    assert "A/D STIR" in brewery
    assert "_settle_foam" in brewery
    assert "HOLD A + TAP B" in brewery
    assert "A/D PEEL" in brewery
    assert "_roll_sound_seq" in brewery
    assert "_slide_pint" in brewery
    assert "B SLIDE PINT" in brewery
    assert "B KICK KEG" in brewery
    assert 'id="play-prompt"' in html
    assert 'id="micro-foam-meter"' in html
    assert 'id="micro-notes"' in html
    assert "HOLD A + TAP B" in html or "Hold A, tap B" in html


def test_overlay_restores_canvas_focus_after_chrome() -> None:
    html = read("web/shell/noble.html")
    assert "tabindex" in html
    assert "active.blur()" in html
    assert 'window.addEventListener("pointerup"' in html
