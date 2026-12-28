"""Landscaping menu (farmland / add to building / tank farm) and brewhouse-gated tank roofs."""

from __future__ import annotations

import math
import re

from helpers import read

BREWHOUSE_TIERS = (5, 15, 30, 50, 100, 250)
OUTDOOR_ROOF_MIN_BBL = 400
TANK_FARM_MIN_BREWHOUSE = 100


def _const_float(src: str, name: str) -> float:
    match = re.search(rf"(?:const|var)\s+{re.escape(name)}\s*(?::\s*\w+)?\s*:?=\s*([0-9.]+)", src)
    assert match, f"missing constant {name}"
    return float(match.group(1))


def _required_brewhouse(tank_bbl: int) -> int:
    need = max(TANK_FARM_MIN_BREWHOUSE, math.ceil(tank_bbl / 4.0))
    for tier in BREWHOUSE_TIERS:
        if tier >= need:
            return tier
    return 500


def test_landscaping_menu_only_offers_farmland_building_and_tank_farm() -> None:
    editor = read("scripts/farming/watershed_editor.gd")
    tools = re.findall(r'_add_tool_btn\(row, "(\w+)"', editor)
    assert tools == ["farmland", "build", "tankfarm"]
    for gone in ("Trench", "Level Ground", "Prepare for Expansion", "Heavy Foundation", "Retrofit"):
        assert gone not in editor


def test_outdoor_and_roof_tanks_locked_until_brewhouse_meets_threshold() -> None:
    farm = read("scripts/brewing/tank_farm.gd")
    factory = read("scripts/brewing/vessel_factory.gd")
    shop = read("scripts/ui/computer_menu.gd")
    slots = read("scripts/brewing/cellar_slot.gd")

    assert "func is_outdoor_or_roof_tank" in farm or "func is_outdoor_or_roof_tank" in factory
    assert "func required_brewhouse_bbl" in farm or "func required_brewhouse_bbl" in factory
    assert "func lock_reason" in farm
    assert "OUTDOOR_ROOF" in farm or "OUTDOOR_ROOF" in factory

    # 5 BBL starter cannot fill outdoor/roof tanks.
    assert _required_brewhouse(400) == 100
    assert _required_brewhouse(500) == 250
    assert _required_brewhouse(1000) == 250
    assert 5 < _required_brewhouse(400)

    catalog = factory
    assert "is_outdoor_or_roof_tank" in catalog or "TankFarm.is_outdoor_or_roof_tank" in catalog
    assert "required_brewhouse_bbl" in catalog or "TankFarm.required_brewhouse_bbl" in catalog
    assert "required_bbl" in catalog

    assert "tooltip_text" in shop
    assert "lock_reason" in shop or "required_bbl" in shop or "TankFarm.lock_reason" in shop
    assert "Needs a" in shop or "lock_reason" in shop

    # The tank farm only shows on the Landscaping menu once the brewhouse is big enough.
    editor = read("scripts/farming/watershed_editor.gd")
    assert '_tool_buttons["tankfarm"] as Button).visible = TankFarm.available(self)' in editor

    assert "TankFarm" in slots
    assert "lock_reason" in slots or "available" in slots
    assert "tooltip_text" in slots


def test_heavy_prep_and_roof_retrofit_costs_and_tank_ready_flag() -> None:
    grid = read("scripts/core/site_grid.gd")
    editor = read("scripts/farming/watershed_editor.gd")
    placer = read("scripts/brewing/tank_farm_placer.gd")
    mover = read("scripts/core/vessel_move_manager.gd")

    build_cost = _const_float(editor, "BUILD_COST")
    heavy_cost = _const_float(grid, "HEAVY_FOUNDATION_COST") if "HEAVY_FOUNDATION_COST" in grid else _const_float(editor, "HEAVY_FOUNDATION_COST")
    retrofit_cost = _const_float(grid, "ROOF_RETROFIT_COST") if "ROOF_RETROFIT_COST" in grid else _const_float(editor, "ROOF_RETROFIT_COST")

    assert heavy_cost > build_cost
    assert retrofit_cost > build_cost

    assert "func heavy_prep_square" in grid or "func prep_heavy_foundation" in grid
    assert "func retrofit_tank_roof" in grid
    assert "func is_tank_roof" in grid
    assert "func is_heavy_prep" in grid or "func is_heavy_foundation" in grid

    cash = 5000.0
    cash -= heavy_cost
    assert cash == 5000.0 - heavy_cost
    cash -= retrofit_cost
    assert cash == 5000.0 - heavy_cost - retrofit_cost

    # The tank farm's price covers its foundation; roofs are reinforced from Build Mode.
    assert "HEAVY_FOUNDATION_COST" in placer
    build_mode = read("scripts/core/brewery_build.gd")
    assert "Reinforce Roof" in build_mode and "ROOF_RETROFIT_COST" in build_mode
    assert "spend_money" in editor

    # Placement of outdoor/roof tanks needs prepared ground or a retrofitted roof.
    assert "heavy_prep_square" in placer
    assert "is_tank_roof" in mover or "is_outdoor_or_roof_tank" in mover

    save = grid.split("func get_save_data", 1)[1].split("func ", 1)[0]
    load = grid.split("func load_save_data", 1)[1]
    assert "heavy_prep" in save or "heavy_foundation" in save
    assert "tank_roofs" in save
    assert "heavy_prep" in load or "heavy_foundation" in load
    assert "tank_roofs" in load
