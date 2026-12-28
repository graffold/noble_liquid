"""The valley map keeps the rules in docs/design/valley_map.md, and still matches the game's forest."""
import importlib.util
import math
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("valley_map", ROOT / "tools" / "valley_map.py")
vm = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(vm)

AREAS = {k: vm.smooth(v, True) for k, v in vm.BOROUGHS.items()}


def test_brewery_is_in_maple_meadows_with_forest_ne_and_mountain_east():
    assert vm.inside(vm.FARM, AREAS["Maple Meadows"])
    fx = vm.FOREST_AT[0] + vm.FOREST_SIZE[0] * vm.S / 2
    fy = vm.FOREST_AT[1] + vm.FOREST_SIZE[1] * vm.S / 2
    assert fx > vm.FARM[0] and fy < vm.FARM[1]
    mx, my = vm.centroid(vm.MOUNTAIN)
    assert mx > vm.FARM[0] and abs(my - vm.FARM[1]) < mx - vm.FARM[0]
    assert vm.poly_dist(vm.CAVE, vm.smooth(vm.MOUNTAIN, True)) < 10


def test_each_trail_leaves_the_forest_on_its_boroughs_side_and_gets_there():
    x0, y0 = vm.FOREST_AT
    side = {"farm": (0, x0), "vista": (1, y0)}      # west edge, north edge; the rest leave by the south
    south = y0 + vm.FOREST_SIZE[1] * vm.S
    assert set(vm.TRAIL_ENDS) == set(vm.trails()) - {"national"}
    for tid, (borough, on) in vm.TRAIL_ENDS.items():
        axis, edge = side.get(tid, (1, south))
        assert abs(vm.trail_exit(tid)[axis] - edge) < 10, tid
        assert vm.inside(on[-1], AREAS[borough]), tid
        for other, area in AREAS.items():           # it goes round the other boroughs, not through them
            assert other == borough or not any(vm.inside(p, area) for p in vm.smooth([vm.trail_exit(tid)] + on)), (tid, other)


def test_the_city_is_in_the_middle_and_the_forest_is_not():
    mid = {b: vm.centroid(a) for b, a in AREAS.items()}
    far = {b: math.dist(c, (vm.W / 2, vm.H / 2)) for b, c in mid.items()}
    assert min(far, key=far.get) == "The Heights"
    wx, wy = vm.centroid(vm.WOODS)
    assert wx > vm.W / 2 and wy < mid["The Heights"][1]
    assert mid["Clonewood"][0] > mid["The Heights"][0] > vm.FARM[0]


def test_the_brewery_is_near_every_borough_but_the_suburb():
    away = {b: vm.poly_dist(vm.FARM, a) for b, a in AREAS.items()}
    assert max(away, key=away.get) == "Clonewood"
    assert all(v < 520 for b, v in away.items() if b != "Clonewood"), away


def test_boroughs_do_not_overlap():
    for a, pa in AREAS.items():
        for b, pb in AREAS.items():
            assert a == b or not any(vm.inside(p, pb) for p in pa), (a, b)


def test_every_rival_brewery_is_in_its_own_borough():
    cat = (ROOT / "scripts/brewtown/npc_brewery_catalog.gd").read_text(encoding="utf-8")
    game = dict(re.findall(r'"id": "\w+", "name": "([^"]+)".*?"borough": "([^"]+)"', cat, re.S))
    assert game == {n: b for n, b, _ in vm.BREWERIES}
    for name, borough, at in vm.BREWERIES:
        if at and borough in AREAS:
            assert vm.inside(at, AREAS[borough]), name


def test_the_committed_map_is_up_to_date():
    assert vm.OUT.read_text(encoding="utf-8") == vm.build_svg(), "run: python tools/valley_map.py --png"


def test_grown_boroughs_keep_their_heart_and_their_breweries():
    cells = vm.lands()
    for name, borough, at in vm.BREWERIES:
        if at:
            assert cells[int(at[0] // vm.GRID), int(at[1] // vm.GRID)] == borough, name
    assert cells[int(vm.FARM[0] // vm.GRID), int(vm.FARM[1] // vm.GRID)] == "Maple Meadows"
