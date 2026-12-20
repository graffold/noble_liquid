"""Static checks for Phase 1B: full-mesh placement ghost, stack picker, brewhouse sell."""

from __future__ import annotations

from helpers import read


def _tier_name(idx: int, count: int) -> str:
    if count <= 1 or idx <= 0:
        return "Bottom"
    if idx >= count - 1:
        return "Top"
    return "Middle"


def _occupied_tiers(count: int) -> list[str]:
    return [_tier_name(i, count) for i in range(count - 1, -1, -1)]


def test_horizontal_stack_picker_tier_logic() -> None:
    src = read("scripts/brewing/horizontal_stack_picker.gd")
    assert "static func tier_name" in src
    assert '"Bottom"' in src and '"Middle"' in src and '"Top"' in src
    assert "occupied_tiers" in src
    assert "members.size() <= 1" in src
    assert _occupied_tiers(1) == ["Bottom"]
    assert _occupied_tiers(2) == ["Top", "Bottom"]
    assert _occupied_tiers(3) == ["Top", "Middle", "Bottom"]
    interaction = read("scripts/brewing/fermentor_interaction.gd")
    assert "HorizontalStackPicker.open_for_tank" in interaction
    assert "_open_tank_or_stack_picker" in interaction
    mover = read("scripts/core/vessel_move_manager.gd")
    assert "MAX_HORIZONTAL_STACK" in mover
    assert "new_count > MAX_HORIZONTAL_STACK" in mover


def test_full_mesh_ghost_preview_and_cleanup() -> None:
    ghost = read("scripts/core/equipment_ghost.gd")
    mover = read("scripts/core/vessel_move_manager.gd")
    assert "clone_visuals" in ghost
    assert "Sprite2D" in ghost
    assert "PROCESS_MODE_DISABLED" in ghost
    assert "CollisionShape2D" in ghost
    assert "EquipmentGhost.clone_visuals" in mover
    assert "EquipmentGhost.tint" in mover
    assert "EquipmentGhost.disarm" in mover
    assert "Color(0.30, 0.85, 0.35, 0.55)" in ghost
    assert "Color(0.90, 0.25, 0.22, 0.55)" in ghost
    cleanup = mover.split("func _cleanup()", 1)[1].split("func ", 1)[0]
    assert "_ghost_root.queue_free()" in cleanup
    assert "_ghost_root = null" in cleanup
    assert "_ghost_visual_count = 0" in cleanup
    # Ghost is built from live visuals before the real piece is hidden.
    start = mover.split("func start_move", 1)[1].split("func cancel_move", 1)[0]
    assert start.index("_create_ghost") < start.index("_set_vessel_visible(vessel, false)")


def test_brewhouse_count_invariant_and_sell_move() -> None:
    commerce = read("scripts/brewing/brewhouse_commerce.gd")
    assert "MIN_BREWHOUSES := 1" in commerce
    assert "brewhouse_count(tree) <= MIN_BREWHOUSES" in commerce
    assert "You must keep at least 1 brewhouse." in commerce
    assert "func can_sell" in commerce
    assert "func sell(" in commerce
    # Selling is refused unless at least one brewhouse would remain.
    assert "brewhouse_count >= 1" in commerce or "MIN_BREWHOUSES" in commerce
    menu = read("scripts/ui/brewhouse_menu.gd")
    vessel = read("scripts/brewing/vessel_interaction.gd")
    assert "Sell Brewhouse" in menu and "Move Brewhouse" in menu
    assert "Sell Brewhouse" in vessel and "Move Brewhouse" in vessel
    assert "BrewhouseCommerce.sell_block_reason" in menu
    assert "Finish the brew and empty every vessel before moving this brewhouse." in commerce
    save = read("scripts/core/save_system.gd")
    assert "brewhouse_primary_sold" in save
    assert "brewhouse_primary_size" in save
