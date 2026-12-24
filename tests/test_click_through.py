"""World objects must not steal clicks from the menu drawn over them.

A script's _input() runs before the UI gets the click, so any script that takes the
left mouse button there has to ask MenuStack.pointer_over_ui() first. The in-game half
of this check is scripts/tests/click_through_test.gd.
"""
import re
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent.parent / "scripts"

# Full-screen screens and modes that own the mouse while they are up.
OWNS_THE_MOUSE = {
    "ui/pallet_packing_screen.gd",
    "ui/parts_builder_3d.gd",
    "ui/plumbing_mode.gd",            # has its own check for its banner buttons
    "cave/cave_map_view.gd",
    "core/vessel_move_manager.gd",    # puts a full-screen catcher over the UI
    "core/pad_ui.gd",                 # makes the controller's clicks
}


def input_body(source: str) -> str:
    m = re.search(r"^func _input\(.*?(?=^\S|\Z)", source, re.M | re.S)
    return m.group(0) if m else ""


def test_world_clicks_check_for_ui_first():
    missing = []
    for path in sorted(SCRIPTS.rglob("*.gd")):
        name = path.relative_to(SCRIPTS).as_posix()
        if name.startswith("tests/") or name in OWNS_THE_MOUSE:
            continue
        body = input_body(path.read_text(encoding="utf-8"))
        if "MOUSE_BUTTON_LEFT" in body and "pointer_over_ui" not in body:
            missing.append(name)
    assert not missing, (
        "these take left clicks in _input() without MenuStack.pointer_over_ui(), "
        f"so they react through menus drawn over them: {missing}"
    )
