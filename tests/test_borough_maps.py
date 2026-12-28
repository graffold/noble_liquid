"""The Town Map's pictures match data/boroughs.json, and the boroughs line up with the valley map."""
import importlib.util
import json
import math
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("borough_maps", ROOT / "tools" / "borough_maps.py")
bm = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(bm)
ALL = bm.boroughs()


def test_the_pictures_are_up_to_date():
    drawn = json.loads(bm.STAMP.read_text(encoding="utf-8"))
    for bid in ["valley", *ALL]:
        assert (bm.OUT / f"{bid}.png").exists(), bid
        assert drawn.get(bid) == bm.stamp(bid), f"run: python tools/borough_maps.py {bid}"


def test_roads_leave_town_where_the_valley_map_says():
    roads = {k: bm.vm.smooth(v) for k, v in bm.vm.ROADS.items()}
    for bid, b in ALL.items():
        for g in b["gates"]:
            if g["road"] in roads:
                off = bm.vm.line_dist(bm.to_valley(b, g["at"]), roads[g["road"]])
                assert off < 70, (bid, g["road"], round(off))


def test_rival_breweries_are_near_their_valley_map_pins():
    pins = {n: at for n, _b, at in bm.vm.BREWERIES if at}
    for bid, b in ALL.items():
        for s in b["spots"]:
            if s["name"] in pins:
                assert math.dist(bm.to_valley(b, s["at"]), pins[s["name"]]) < 90, s["name"]


def test_every_street_joins_another():
    for bid, b in ALL.items():
        ways = bm.streets(b)
        for r in b["roads"]:
            def ends_on(a, w):
                return any(bm.vm.line_dist(p, w["pts"]) < 16 for p in (a["pts"][0], a["pts"][-1]))
            assert any(ends_on(r, w) or ends_on(w, r) for w in ways if w is not r), (bid, r["name"])


def test_jumps_start_and_land_on_their_road():
    for bid, b in ALL.items():
        roads = {r["name"]: r for r in b["roads"]}
        for j in b["jumps"]:
            way = bm.line(roads[j["road"]])
            assert max(bm.vm.line_dist(j[e], way) for e in ("from", "to")) < 8, (bid, j["name"])
            assert 30 <= math.dist(j["from"], j["to"]) <= 52, (bid, j["name"])      # the two real jumps are 47 and 50 m


def test_every_borough_has_its_fun():
    for bid, b in ALL.items():
        assert sum(r["kind"] == "shortcut" for r in b["roads"]) >= 3, bid
        assert len(b["jumps"]) >= 3, bid
        assert sum(s["kind"] == "fun" for s in b["spots"]) >= 3, bid
        names = [x["name"] for x in b["spots"] + b["jumps"] + [r for r in b["roads"] if r["kind"] == "shortcut"]]
        assert len(names) == len(set(names)), bid
