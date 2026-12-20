"""Nintendo A/B/1/2 overlay, WASD desktop keys, and overlay canvas refocus."""

from __future__ import annotations

import re

from helpers import css_font_sizes, read


def test_overlay_has_nintendo_action_cluster() -> None:
    html = read("web/shell/noble.html")
    for element_id in ("action-cluster", "touch-a", "touch-b", "touch-1", "touch-2"):
        assert f'id="{element_id}"' in html
        assert html.count(f'id="{element_id}"') == 1
    assert ">A</button>" in html
    assert ">B</button>" in html
    cluster = re.search(r"#action-cluster\s*\{([^}]+)\}", html)
    assert cluster, "expected #action-cluster CSS"
    assert re.search(r"#touch-a,\s*#touch-e\s*\{[^}]*width:\s*88px", html)
    assert re.search(r"#touch-a,\s*#touch-e\s*\{[^}]*height:\s*88px", html)
    assert re.search(r"#touch-b\s*\{[^}]*width:\s*68px", html)
    assert re.search(r"#touch-b\s*\{[^}]*height:\s*68px", html)
    pills = None
    for match in re.finditer(r"#touch-1,\s*#touch-2\s*\{([^}]+)\}", html):
        if "min-height" in match.group(1):
            pills = match
            break
    assert pills, "expected shared 1/2 pill CSS"
    assert re.search(r"min-height:\s*48px", pills.group(1))
    assert re.search(r"min-width:\s*52px", pills.group(1))


def test_nintendo_buttons_keep_the_mobile_css_floor() -> None:
    html = read("web/shell/noble.html")
    sizes = css_font_sizes(html)
    too_small = [(sel, size) for sel, size in sizes if size < 18]
    assert too_small == [], f"font-size below 18px: {too_small}"
    labels = [size for sel, size in sizes if any(token in sel for token in ("touch-a", "touch-b", "touch-1", "touch-2", "key-hints"))]
    assert labels and min(labels) >= 18


def test_desktop_keyboard_maps_wasd_and_action_keys() -> None:
    project = read("web/project.godot")
    html = read("web/shell/noble.html")
    brewery = read("web/scripts/brewery.gd")
    player = read("web/scripts/player.gd")
    assert "move_left" in project and "physical_keycode\":65" in project
    assert "move_right" in project and "physical_keycode\":68" in project
    assert "move_up" in project and "physical_keycode\":87" in project
    assert "move_down" in project and "physical_keycode\":83" in project
    assert "interact={" in project
    assert "physical_keycode\":69" in project  # E
    assert "physical_keycode\":32" in project  # Space
    assert "physical_keycode\":74" in project  # J
    assert "secondary={" in project
    assert "physical_keycode\":75" in project  # K
    assert "physical_keycode\":81" in project  # Q
    assert "action_1={" in project and "physical_keycode\":49" in project
    assert "action_2={" in project and "physical_keycode\":50" in project
    assert 'is_action_pressed("secondary")' in brewery
    assert 'is_action_pressed("action_1")' in brewery
    assert 'is_action_pressed("action_2")' in brewery
    assert "on_ladder" in player
    assert "WASD climb/doors · A brew · B slide/kick · 1 · 2" in html


def test_overlay_buttons_refocus_the_canvas() -> None:
    html = read("web/shell/noble.html")
    script = html.split("<script>", 2)[-1]
    assert "function focusCanvas()" in script
    assert "sendCmd({ secondary: true })" in script
    assert "sendCmd({ action1: true })" in script
    assert "sendCmd({ action2: true })" in script
    assert script.count("focusCanvas()") >= 8
    brewery = read("web/scripts/brewery.gd")
    assert 'cmd.has("secondary")' in brewery
    assert 'cmd.has("action1")' in brewery
    assert 'cmd.has("action2")' in brewery


def test_safe_area_and_dialog_clear_the_nintendo_cluster() -> None:
    html = read("web/shell/noble.html")
    assert "safe-area-inset-bottom" in html
    assert "safe-area-inset-right" in html
    assert "196px + env(safe-area-inset-bottom" in html
