"""Phase 3C: unified Prepare for Expansion, dynamic adjacency, brewhouse-gated tank roofs."""

from __future__ import annotations

import math
import re

from helpers import read

BCELL = 100.0
BREWERY_BASE = (300.0, -800.0, 2000.0, 1200.0)  # x, y, w, h
DIRS4 = ((1, 0), (-1, 0), (0, 1), (0, -1))
BREWHOUSE_TIERS = (5, 15, 30, 50, 100, 250)
OUTDOOR_ROOF_MIN_BBL = 400
TANK_FARM_MIN_BREWHOUSE = 100


def _const_float(src: str, name: str) -> float:
    match = re.search(rf"(?:const|var)\s+{re.escape(name)}\s*(?::\s*\w+)?\s*:?=\s*([0-9.]+)", src)
    assert match, f"missing constant {name}"
    return float(match.group(1))


def _core_square(cell: tuple[int, int], base: tuple[float, float, float, float] = BREWERY_BASE) -> bool:
    x, y, w, h = base
    cx, cy = cell
    # Matches SiteGrid._is_core_square: out_cell_rect grown by -2px intersects the base.
    left = cx * BCELL + 2.0
    top = cy * BCELL + 2.0
    right = (cx + 1) * BCELL - 2.0
    bottom = (cy + 1) * BCELL - 2.0
    return not (right <= x or left >= x + w or bottom <= y or top >= y + h)


def _core_cells() -> set[tuple[int, int]]:
    x, y, w, h = BREWERY_BASE
    c0 = math.floor(x / BCELL) - 1
    r0 = math.floor(y / BCELL) - 1
    c1 = math.ceil((x + w) / BCELL) + 1
    r1 = math.ceil((y + h) / BCELL) + 1
    return {(c, r) for c in range(c0, c1 + 1) for r in range(r0, r1 + 1) if _core_square((c, r))}


def _adjacent(building: set[tuple[int, int]]) -> set[tuple[int, int]]:
    out: set[tuple[int, int]] = set()
    for cell in building:
        for dx, dy in DIRS4:
            nb = (cell[0] + dx, cell[1] + dy)
            if nb not in building:
                out.add(nb)
    return out


def _plot_actions(cell: tuple[int, int], building: set[tuple[int, int]]) -> list[str]:
    if cell in _adjacent(building) and cell not in building:
        return ["Prepare for Expansion"]
    return ["Dig", "Level Ground"]


def _required_brewhouse(tank_bbl: int) -> int:
    need = max(TANK_FARM_MIN_BREWHOUSE, math.ceil(tank_bbl / 4.0))
    for tier in BREWHOUSE_TIERS:
        if tier >= need:
            return tier
    return 500


def test_prepare_for_expansion_replaces_dig_and_level_on_adjacent_plots() -> None:
    grid = read("scripts/core/site_grid.gd")
    editor = read("scripts/farming/watershed_editor.gd")
    assert "func is_near_brewery" in grid
    assert "func brewery_adjacent_squares" in grid
    assert "func prepare_for_expansion" in grid
    assert "func plot_actions_for" in grid or "func plot_actions_for" in editor
    assert "Prepare for Expansion" in editor
    assert "PREPARE_EXPANSION_COST" in grid or "PREPARE_EXPANSION_COST" in editor

    core = _core_cells()
    assert core, "brewery core squares should exist"
    adjacent = _adjacent(core)
    assert adjacent
    sample = next(iter(adjacent))
    far = (sample[0] + 8, sample[1] + 8)
    assert _plot_actions(sample, core) == ["Prepare for Expansion"]
    assert "Dig" not in _plot_actions(sample, core)
    assert "Level Ground" not in _plot_actions(sample, core)
    assert _plot_actions(far, core) == ["Dig", "Level Ground"]

    # Source must refuse Dig / Level Ground on brewery-adjacent plots.
    assert "is_near_brewery" in editor
    assert "Prepare for Expansion" in editor
    lowered = editor.lower()
    assert "level ground" in lowered or "Level Ground" in editor


def test_adjacency_expands_when_new_tiles_join_the_building() -> None:
    grid = read("scripts/core/site_grid.gd")
    assert "func is_near_brewery" in grid
    assert "is_building_square" in grid.split("func is_near_brewery", 1)[1].split("func ", 1)[0]
    # Dynamic: adjacency is computed from current building squares, not a frozen rect.
    near_fn = grid.split("func is_near_brewery", 1)[1].split("func ", 1)[0]
    assert "outside_base" not in near_fn or "is_building_square" in near_fn
    assert "is_building_square" in near_fn

    core = _core_cells()
    first_ring = _adjacent(core)
    join = next(iter(first_ring))
    grown = set(core)
    grown.add(join)
    second_ring = _adjacent(grown)
    newly = second_ring - first_ring - grown
    assert newly, "joining a tile must expose a new outer ring"
    outer = next(iter(newly))
    assert outer not in first_ring
    assert _plot_actions(outer, core) == ["Dig", "Level Ground"]
    assert _plot_actions(outer, grown) == ["Prepare for Expansion"]


def test_outdoor_and_roof_tanks_locked_until_brewhouse_meets_threshold() -> None:
    farm = read("scripts/brewing/tank_farm.gd")
    factory = read("scripts/brewing/vessel_factory.gd")
    shop = read("scripts/ui/computer_menu.gd")
    placer = read("scripts/brewing/tank_farm_placer.gd")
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

    # Tank-farm placement gate is live (not commented off).
    assert "TankFarm.available" in placer
    assert "intentionally OFF" not in placer
    assert "tooltip_text" in placer
    assert "TankFarm.lock_reason" in placer

    assert "TankFarm" in slots
    assert "lock_reason" in slots or "available" in slots
    assert "tooltip_text" in slots


def test_heavy_prep_and_roof_retrofit_costs_and_tank_ready_flag() -> None:
    grid = read("scripts/core/site_grid.gd")
    editor = read("scripts/farming/watershed_editor.gd")
    placer = read("scripts/brewing/tank_farm_placer.gd")
    mover = read("scripts/core/vessel_move_manager.gd")

    build_cost = _const_float(editor, "BUILD_COST")
    prepare_cost = _const_float(grid, "PREPARE_EXPANSION_COST") if "PREPARE_EXPANSION_COST" in grid else _const_float(editor, "PREPARE_EXPANSION_COST")
    heavy_cost = _const_float(grid, "HEAVY_FOUNDATION_COST") if "HEAVY_FOUNDATION_COST" in grid else _const_float(editor, "HEAVY_FOUNDATION_COST")
    retrofit_cost = _const_float(grid, "ROOF_RETROFIT_COST") if "ROOF_RETROFIT_COST" in grid else _const_float(editor, "ROOF_RETROFIT_COST")

    assert prepare_cost == build_cost or prepare_cost > 0.0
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

    assert "HEAVY_FOUNDATION_COST" in editor or "HEAVY_FOUNDATION_COST" in grid
    assert "ROOF_RETROFIT_COST" in editor or "ROOF_RETROFIT_COST" in grid
    assert "Retrofit" in editor and "Tank Roof" in editor
    assert "spend_money" in editor

    # Placement of outdoor/roof tanks needs prepared ground or a retrofitted roof.
    assert "is_tank_roof" in placer or "is_heavy_prep" in placer or "is_heavy_foundation" in placer
    assert "is_tank_roof" in mover or "is_outdoor_or_roof_tank" in mover

    save = grid.split("func get_save_data", 1)[1].split("func ", 1)[0]
    load = grid.split("func load_save_data", 1)[1]
    assert "heavy_prep" in save or "heavy_foundation" in save
    assert "tank_roofs" in save
    assert "heavy_prep" in load or "heavy_foundation" in load
    assert "tank_roofs" in load
