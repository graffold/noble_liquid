"""Phase 2C: in-forest map, starting water kit, hidden taproom spots, plant cues."""

from __future__ import annotations

import math
import re

from helpers import read

WEAR_CELL = 40.0
FOREST_EXIT = (230.0, 5600.0)
HEADROOM = 1.25


def _vec2s(block: str) -> list[tuple[float, float]]:
    return [(float(x), float(y)) for x, y in re.findall(r"Vector2\(([-\d.]+),\s*([-\d.]+)\)", block)]


def _polyline_length(pts: list[tuple[float, float]]) -> float:
    total = 0.0
    for i in range(1, len(pts)):
        total += math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1])
    return total


def _closest_on_polyline(p: tuple[float, float], path: list[tuple[float, float]]) -> tuple[float, float]:
    best = p
    best_d = float("inf")
    for i in range(len(path) - 1):
        ax, ay = path[i]
        bx, by = path[i + 1]
        abx, aby = bx - ax, by - ay
        denom = abx * abx + aby * aby
        t = 0.0 if denom < 0.001 else max(0.0, min(1.0, ((p[0] - ax) * abx + (p[1] - ay) * aby) / denom))
        q = (ax + abx * t, ay + aby * t)
        d = math.hypot(p[0] - q[0], p[1] - q[1])
        if d < best_d:
            best_d = d
            best = q
    return best


def _dist_to_polyline(p: tuple[float, float], path: list[tuple[float, float]]) -> float:
    q = _closest_on_polyline(p, path)
    return math.hypot(p[0] - q[0], p[1] - q[1])


def _parse_trails() -> dict[str, dict]:
    src = read("scripts/forest/trail_state.gd")
    trails: dict[str, dict] = {}
    trails_block = src.split("const TRAILS: Dictionary = {", 1)[1].split("const CROSSROADS", 1)[0]
    for tid in ("farm", "national"):
        block = trails_block.split(f'"{tid}": {{', 1)[1]
        nxt = "national" if tid == "farm" else None
        if nxt:
            block = block.split(f'"{nxt}": {{', 1)[0]
        path_src = block.split('"path":', 1)[1]
        trails[tid] = {
            "trailhead": _vec2s(block.split('"trailhead":', 1)[1])[0],
            "path": _vec2s(path_src),
        }
        connect_src = block.split('"connect":', 1)[1].split("}", 1)[0]
        trails[tid]["connect"] = {k: int(v) for k, v in re.findall(r'"(\w+)":\s*(\d+)', connect_src)}
    return trails


def _parse_springs() -> dict[str, dict]:
    src = read("scripts/forest/trail_state.gd")
    block = src.split("const SPRINGS: Dictionary = {", 1)[1].split("}", 1)[0]
    springs: dict[str, dict] = {}
    for wid, trail, x, y, pipe in re.findall(
        r'"(\w+)": \{"trail": "(\w+)", "name": "[^"]+", "pos": Vector2\(([-\d.]+), ([-\d.]+)\), "pipe": (\d+)',
        src,
    ):
        springs[wid] = {"trail": trail, "pos": (float(x), float(y)), "pipe": int(pipe)}
    assert springs, block
    return springs


def _connector_points(trailhead: tuple[float, float]) -> list[tuple[float, float]]:
    mid_y = FOREST_EXIT[1] + (trailhead[1] - FOREST_EXIT[1]) * 0.5
    return [FOREST_EXIT, (FOREST_EXIT[0] + 60.0, mid_y), trailhead]


def _pipe_run(pos: tuple[float, float]) -> list[tuple[float, float]]:
    end = (FOREST_EXIT[0], FOREST_EXIT[1] - 40.0)
    return [(pos[0] + 96.0, pos[1] + 6.0), (pos[0] + 96.0, end[1]), end]


def _pathway(spring: dict, trails: dict) -> list[tuple[float, float]]:
    trail = trails[spring["trail"]]
    path = trail["path"]
    join = _closest_on_polyline(spring["pos"], path)
    pts = _connector_points(trail["trailhead"])
    acc = [path[0]]
    reached = False
    for i in range(len(path) - 1):
        acc.append(path[i + 1])
        ax, ay = path[i]
        bx, by = path[i + 1]
        abx, aby = bx - ax, by - ay
        denom = abx * abx + aby * aby
        t = 0.0 if denom < 0.001 else max(0.0, min(1.0, ((join[0] - ax) * abx + (join[1] - ay) * aby) / denom))
        q = (ax + abx * t, ay + aby * t)
        if math.hypot(join[0] - q[0], join[1] - q[1]) < 1.5:
            acc[-1] = join
            reached = True
            break
    if not reached:
        acc.append(join)
    pts.extend(acc)
    pts.append(spring["pos"])
    return pts


def _tiles(length_px: float) -> int:
    return int(math.ceil(length_px / WEAR_CELL))


def farthest_water() -> dict:
    trails = _parse_trails()
    springs = _parse_springs()
    best = None
    for wid, spring in springs.items():
        pipe_tiles = _tiles(_polyline_length(_pipe_run(spring["pos"])))
        path_tiles = _tiles(_polyline_length(_pathway(spring, trails)))
        tiles = max(pipe_tiles, path_tiles)
        row = {"id": wid, "tiles": tiles, "pipe_tiles": pipe_tiles, "path_tiles": path_tiles, **spring}
        if best is None or tiles > best["tiles"]:
            best = row
    assert best is not None
    return best


def test_in_forest_map_toggle_and_scenic_view_hook() -> None:
    controller = read("scripts/forest/forest_scene_controller.gd")
    view = read("scripts/forest/forest_map_view.gd")
    state = read("scripts/forest/forest_map_state.gd")
    inputs = read("scripts/core/input_setup.gd")
    open_fn = controller.split("func open_map()", 1)[1].split("func ", 1)[0]
    assert "player == null or _lookout.is_empty()" not in open_fn
    assert "ForestMapView.open" in open_fn
    unhandled = controller.split("func _unhandled_input", 1)[1].split("func ", 1)[0]
    assert 'event.is_action_pressed("forest_map")' in unhandled
    assert "open_map()" in unhandled
    assert "You can't see the lie of the land from down here" not in unhandled
    assert "opens anywhere in the forest" in inputs
    assert "func scenic_view_active" in controller
    assert "func scenic_map_update_hook" in controller
    assert "ScenicSketchCue" in controller
    assert "func scenic_sketch" in state
    assert "last_new_cells" in state
    assert "func _draw_sketch_cue" in view
    assert "sketching" in view
    assert "Sketching the view" in view


def test_starting_inventory_covers_farthest_water_source() -> None:
    far = farthest_water()
    assert far["id"] == "gypsum"
    need = int(math.ceil(far["tiles"] * HEADROOM))
    trails = _parse_trails()
    connect = trails[far["trail"]]["connect"]

    trail_src = read("scripts/forest/trail_state.gd")
    inv = read("scripts/progression/crafting_inventory.gd")
    db = read("scripts/data/crafting_database.gd")
    assert "func farthest_water_source" in trail_src
    assert "func starting_water_kit" in trail_src
    assert "spring_pipe_tiles" in trail_src and "spring_path_tiles" in trail_src
    assert "WATER_KIT_HEADROOM := 1.25" in trail_src
    assert "Trails.starting_water_kit()" in inv
    assert '"water_pump_kit"' in inv
    assert "water_pump_kit" in db
    assert "started_on" in trail_src
    # Independent recompute: kit must cover pipe + pathway tiles with headroom,
    # plus the connector stone/wood for the farthest spring's trail.
    assert far["tiles"] >= far["pipe"]
    assert need > far["tiles"]
    assert connect.get("oak_wood", 0) + connect.get("large_stone", 0) + connect.get("gravel", 0) > 0
    kit_fn = trail_src.split("static func starting_water_kit()", 1)[1].split("func ", 1)[0]
    assert '"water_pump_kit": 1' in kit_fn
    assert '"pipe": need' in kit_fn
    assert '"gravel"' in kit_fn and '"oak_wood"' in kit_fn and '"large_stone"' in kit_fn


def test_hidden_off_trail_taproom_spots_are_distinct_from_main_trails() -> None:
    spots_src = read("scripts/forest/hidden_taproom_spots.gd")
    spot_node = read("scripts/forest/hidden_taproom_spot.gd")
    controller = read("scripts/forest/forest_scene_controller.gd")
    trails = _parse_trails()
    assert "const SPOTS: Dictionary" in spots_src
    assert '"kind": "taproom"' in spots_src
    assert "_spawn_hidden_taprooms" in controller
    assert "ConcealFoliage" in spot_node
    assert 'set_meta("kind", "taproom")' in spot_node
    ids = re.findall(r'"(\w+)": \{\s*"name":', spots_src)
    assert len(ids) >= 3
    positions = _vec2s(spots_src)
    # Each SPOTS entry lists pos plus tree/bush offsets; the first Vector2 of each
    # block is the clearing centre.
    centres: list[tuple[float, float]] = []
    for sid in ids:
        block = spots_src.split(f'"{sid}": {{', 1)[1].split("},", 1)[0]
        centres.append(_vec2s(block.split('"pos":', 1)[1])[0])
        assert '"trees":' in block and '"bushes":' in block
        assert '"trail":' in block
    assert len(centres) == len(ids)
    for centre in centres:
        for trail in trails.values():
            assert _dist_to_polyline(centre, trail["path"]) > 80.0, centre
    # Existing fridge spots stay on / beside the trail; hidden taprooms do not share those tiles.
    trail_src = read("scripts/forest/trail_state.gd")
    fridge_block = trail_src.split("const SPOTS: Dictionary = {", 1)[1].split("const SPRINGS", 1)[0]
    fridge_pos = _vec2s(fridge_block)
    for centre in centres:
        for fridge in fridge_pos:
            assert math.hypot(centre[0] - fridge[0], centre[1] - fridge[1]) > 80.0


def test_interactive_plant_visual_cue_hooks_are_present() -> None:
    cues = read("scripts/forest/plant_readability.gd")
    patch = read("scripts/forest/forest_plant_patch.gd")
    forage = read("scripts/forest/forage_art.gd")
    ground = read("scripts/forest/forest_ground.gd")
    assert "CLOSE_TILES := 1.75" in cues
    assert "CLOSE_RANGE := TILE * CLOSE_TILES" in cues
    assert "func mute_bg" in cues
    assert "func pop_color" in cues
    assert "func draw_cues" in cues
    assert "_draw_pollen" in cues
    assert "_draw_hand_sickle" in cues
    assert "PlantReadability.draw_cues" in patch
    assert "PlantReadability.OUTLINE" in patch
    assert "PlantReadability.pop_color" in patch
    assert "PlantReadability.draw_cues" in forage
    assert "PlantReadability.pop_color" in forage
    assert "PlantReadability.mute_bg" in ground
