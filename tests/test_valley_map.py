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


def test_each_trail_leaves_the_forest_toward_its_borough():
    assert set(vm.TRAIL_ENDS) == set(vm.trails()) - {"national"}
    for tid, (borough, on) in vm.TRAIL_ENDS.items():
        out = vm.trail_exit(tid)
        dists = {b: vm.poly_dist(out, a) for b, a in AREAS.items()}
        if tid == "clonewood":      # the rail trail passes under the city to the suburbs behind it
            assert not any(vm.inside(p, AREAS["The Heights"]) for p in vm.smooth([out] + on))
        else:
            assert min(dists, key=dists.get) == borough, (tid, dists)
        assert vm.inside(on[-1], AREAS[borough]), tid


def test_the_city_is_in_the_middle_and_clonewood_outside_it():
    mid = {b: vm.centroid(a) for b, a in AREAS.items()}
    others = [c for b, c in mid.items() if b != "Maple Meadows"]
    town = (sum(c[0] for c in others) / 4, sum(c[1] for c in others) / 4)
    far = {b: math.dist(mid[b], town) for b in mid}
    assert min(far, key=far.get) == "The Heights"
    assert math.dist(mid["Clonewood"], vm.FARM) == max(math.dist(c, vm.FARM) for c in mid.values())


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
