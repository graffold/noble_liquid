"""Phase 3B: zoomed-in cave pipe editor, cellar loops, cave stone/copper taproom decor."""

from __future__ import annotations

import re
from dataclasses import dataclass, field

from helpers import ROOT, read


# ── Spec algorithms (must match the GDScript helpers) ─────────────────────────

MAP_ZOOM_MIN = 0.6
BUILDER_ZOOM_MIN = 0.12
BUILDER_ZOOM_MAX = 5.0
BUILDER_ZOOM_DEFAULT = 0.32

ROLE_COLORS = {
    "yeast": (0.92, 0.72, 0.22),
    "airflow": (0.35, 0.78, 0.95),
    "cip": (0.82, 0.28, 0.70),
    "transfer": (0.78, 0.48, 0.28),
}
ROLE_LABELS = {
    "yeast": "Yeast",
    "airflow": "Airflow / Ventilation",
    "cip": "CIP",
    "transfer": "Transfer / Outlet",
}

UPGRADES = ("dual_outlet", "automated_valves", "cip_return", "dedicated_yeast_loop")

DECOR_IDS = (
    "hammered_copper_bar_top",
    "slate_copper_inlay_bar_top",
    "veined_cave_marble_flight_rail",
    "cave_rock_mosaic",
    "raw_quartz_copper_accents",
)


def clamp_builder_zoom(distance: float) -> float:
    return max(BUILDER_ZOOM_MIN, min(BUILDER_ZOOM_MAX, distance))


def classify_pipe_role(*, tagged: str, intake: bool, exhaust: bool) -> str:
    if tagged in ROLE_COLORS:
        return tagged
    if intake and not exhaust:
        return "airflow"
    if exhaust:
        return "yeast"
    return "transfer"


def max_ops_for_loop(upgrades: set[str]) -> int:
    return 2 if "dual_outlet" in upgrades else 1


def can_start_operation(active_ops: int, upgrades: set[str], op: str) -> bool:
    if op == "yeast" and "dedicated_yeast_loop" not in upgrades:
        return False
    return active_ops < max_ops_for_loop(upgrades)


@dataclass
class CellarLoop:
    loop_id: str
    name: str
    tanks: list[str] = field(default_factory=list)
    pipes: list[str] = field(default_factory=list)
    upgrades: set[str] = field(default_factory=set)
    active_ops: list[str] = field(default_factory=list)

    def combine_tanks(self, tank_ids: list[str]) -> None:
        for tank_id in tank_ids:
            if tank_id not in self.tanks:
                self.tanks.append(tank_id)

    def start_op(self, op: str) -> bool:
        if not can_start_operation(len(self.active_ops), self.upgrades, op):
            return False
        self.active_ops.append(op)
        return True

    def finish_op(self, op: str) -> None:
        if op in self.active_ops:
            self.active_ops.remove(op)


def _parse_const_float(src: str, name: str) -> float:
    match = re.search(rf"const {name} := ([0-9.]+)", src)
    assert match, f"{name} missing"
    return float(match.group(1))


def _parse_color(src: str, name: str) -> tuple[float, float, float]:
    match = re.search(
        rf"const {name} := Color\(([0-9.]+),\s*([0-9.]+),\s*([0-9.]+)",
        src,
    )
    assert match, f"{name} color missing"
    return (float(match.group(1)), float(match.group(2)), float(match.group(3)))


# ── Cave pipe zoom bounds & role color/label definitions ─────────────────────

def test_cave_pipe_builder_zoom_goes_way_in_with_smooth_pan() -> None:
    roles = read("scripts/cave/cave_pipe_roles.gd")
    view = read("scripts/cave/cave_map_view.gd")

    assert _parse_const_float(roles, "MAP_ZOOM_MIN") == MAP_ZOOM_MIN
    assert _parse_const_float(roles, "BUILDER_ZOOM_MIN") == BUILDER_ZOOM_MIN
    assert _parse_const_float(roles, "BUILDER_ZOOM_MAX") == BUILDER_ZOOM_MAX
    assert _parse_const_float(roles, "BUILDER_ZOOM_DEFAULT") == BUILDER_ZOOM_DEFAULT
    assert BUILDER_ZOOM_MIN < MAP_ZOOM_MIN
    assert clamp_builder_zoom(0.01) == BUILDER_ZOOM_MIN
    assert clamp_builder_zoom(9.0) == BUILDER_ZOOM_MAX
    assert clamp_builder_zoom(0.32) == 0.32

    assert "CavePipeRoles.BUILDER_ZOOM_MIN" in view
    assert "CavePipeRoles.clamp_builder_zoom" in view
    assert "BUILDER_ZOOM_DEFAULT" in view
    assert "_cam_distance_target" in view
    assert "smooth" in view.lower() or "lerpf" in view
    assert "middle-drag to pan" in view or "middle-mouse" in view.lower() or "MOUSE_BUTTON_MIDDLE" in view


def test_pipe_role_colors_labels_and_legend_badges() -> None:
    roles = read("scripts/cave/cave_pipe_roles.gd")
    view = read("scripts/cave/cave_map_view.gd")
    cave_2d = read("scripts/cave/cave_dig_controller.gd")

    assert _parse_color(roles, "COLOR_YEAST") == ROLE_COLORS["yeast"]
    assert _parse_color(roles, "COLOR_AIRFLOW") == ROLE_COLORS["airflow"]
    assert _parse_color(roles, "COLOR_CIP") == ROLE_COLORS["cip"]
    assert _parse_color(roles, "COLOR_TRANSFER") == ROLE_COLORS["transfer"]

    for role, label in ROLE_LABELS.items():
        assert f'"{role}"' in roles
        assert label in roles

    assert "Yeast" in roles and "Airflow" in roles and "CIP" in roles
    assert "legend" in view.lower() or "Legend" in view
    assert "flow arrow" in view.lower() or "FlowArrow" in view or "_make_flow_arrow" in view
    assert "CavePipeRoles.color_for_role" in view
    assert "CavePipeRoles.role_for_cell" in view or "pipe_role_at" in view
    assert "CavePipeRoles" in cave_2d

    assert classify_pipe_role(tagged="", intake=False, exhaust=True) == "yeast"
    assert classify_pipe_role(tagged="", intake=True, exhaust=False) == "airflow"
    assert classify_pipe_role(tagged="cip", intake=True, exhaust=False) == "cip"
    assert classify_pipe_role(tagged="", intake=False, exhaust=False) == "transfer"
    assert "static func classify_role" in roles
    assert "static func color_for_role" in roles
    assert "static func label_for_role" in roles


# ── Tank-to-loop combining rules ─────────────────────────────────────────────

def test_combine_tanks_onto_named_loops_and_one_op_invariant() -> None:
    loop = CellarLoop("loop_a", "North Cellar")
    loop.combine_tanks(["fv_1", "fv_2", "bbt_1"])
    loop.combine_tanks(["fv_2", "fv_3"])
    assert loop.tanks == ["fv_1", "fv_2", "bbt_1", "fv_3"]
    assert loop.name == "North Cellar"

    assert loop.start_op("transfer") is True
    assert loop.start_op("cip") is False
    assert len(loop.active_ops) == 1
    loop.finish_op("transfer")
    assert loop.start_op("cip") is True

    src = read("scripts/cave/cellar_loops.gd")
    assert "func combine_tanks" in src
    assert "func create_loop" in src
    assert "func start_operation" in src
    assert "1 active operation" in src or "MAX_OPS_DEFAULT := 1" in src
    assert "MAX_OPS_DEFAULT := 1" in src
    view = read("scripts/cave/cave_map_view.gd")
    assert "CellarLoops" in view
    assert "combine" in view.lower()
    assert "highlight" in view.lower() or "_rebuild_loop_highlight" in view


def test_dual_outlet_and_dedicated_yeast_loop_upgrades() -> None:
    base: set[str] = set()
    dual = {"dual_outlet"}
    yeast = {"dedicated_yeast_loop"}
    both = {"dual_outlet", "dedicated_yeast_loop"}

    assert max_ops_for_loop(base) == 1
    assert max_ops_for_loop(dual) == 2
    assert can_start_operation(0, base, "transfer") is True
    assert can_start_operation(1, base, "cip") is False
    assert can_start_operation(1, dual, "cip") is True
    assert can_start_operation(2, dual, "transfer") is False
    assert can_start_operation(0, base, "yeast") is False
    assert can_start_operation(0, yeast, "yeast") is True
    assert can_start_operation(1, both, "yeast") is True

    src = read("scripts/cave/cellar_loops.gd")
    for upgrade in UPGRADES:
        assert upgrade in src
    assert "Dual-Outlet" in src
    assert "Automated Valves" in src
    assert "CIP Return" in src
    assert "Dedicated Yeast Loop" in src
    assert "func install_upgrade" in src
    assert "func max_ops" in src
    assert "dedicated_yeast_loop" in src
    view = read("scripts/cave/cave_map_view.gd")
    assert "install_upgrade" in view or "Dual-Outlet" in view


# ── Cave stone & copper taproom decor ────────────────────────────────────────

def test_cave_stone_copper_decor_catalog_costs_and_score_hooks() -> None:
    catalog = read("scripts/taproom/cave_taproom_decor.gd")
    recipes = read("scripts/data/crafting_recipe_database.gd")
    items = read("scripts/data/crafting_database.gd")
    rating = read("scripts/taproom/taproom_reputation.gd")
    view = read("scripts/taproom/cave_taproom_decor_view.gd")
    computer = read("scripts/ui/computer_menu.gd")
    cave = read("scripts/cave/cave_state.gd")

    names = {
        "hammered_copper_bar_top": "Hammered Copper Bar Top",
        "slate_copper_inlay_bar_top": "Slate & Copper-Inlay Bar Top",
        "veined_cave_marble_flight_rail": "Veined Cave Marble Flight Rail",
        "cave_rock_mosaic": "Cave Rock Mosaic",
        "raw_quartz_copper_accents": "Raw Quartz & Copper Accents",
    }
    for item_id, title in names.items():
        assert item_id in catalog
        assert title in catalog
        assert item_id in recipes

    for material in ("slate", "marble", "quartz", "copper"):
        assert material in catalog
        assert material in items or material in ("quartz", "copper")
    assert '"slate"' in items
    assert '"marble"' in items
    assert "slate" in cave
    assert "marble" in cave

    assert "beauty" in catalog
    assert "prestige" in catalog
    assert "func taproom_beauty_score" in catalog
    assert "taproom_beauty_score" in rating
    assert "CaveTaproomDecor" in rating or "cave_taproom_decor" in rating

    assert "Hammered Copper" in view or "hammered_copper_bar_top" in view
    assert "mosaic" in view.lower()
    assert "quartz" in view.lower()
    assert "CaveDecorCatalog" in computer or "cave stone" in computer.lower()

    gm = read("scripts/core/game_manager.gd")
    save = read("scripts/core/save_system.gd")
    assert "taproom_cave_decor" in gm
    assert "taproom_cave_decor" in save
    assert "CellarLoops" in read("project.godot")
    assert (ROOT / "scripts/ui/cave_decor_catalog.gd").is_file()


def test_phase_3b_does_not_touch_web_hop_breeding_or_roof_tanks() -> None:
    assert (ROOT / "web/shell/noble.html").is_file()
    assert not (ROOT / "web/scripts/cave_pipe_roles.gd").exists()
    hop = read("scripts/farming/cultivar.gd")
    roof = read("scripts/brewing/tank_farm_placer.gd")
    assert "CellarLoops" not in hop
    assert "CaveTaproomDecor" not in hop
    assert "hammered_copper_bar_top" not in roof
    assert "BUILDER_ZOOM_MIN" not in roof
