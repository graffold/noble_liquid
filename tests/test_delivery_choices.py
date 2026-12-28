"""Maple Meadows is laid out for deliveries: every trip between two stops can be driven more than one way."""
import importlib.util
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("delivery_choices", ROOT / "tools" / "delivery_choices.py")
dc = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(dc)


def test_every_trip_has_a_choice():
    trips = dc.trips(dc.bm.boroughs()["maple_meadows"])
    assert len(trips) > 60
    stuck = [t for t, ways in trips.items() if len(ways) < 2]
    assert not stuck, stuck
    assert sum(len(ways) >= 3 for ways in trips.values()) >= len(trips) * .75


def test_ways_are_different():
    # a square with one diagonal: three ways across, and doubling back isn't one of them
    def road(name, *pts):
        return {"name": name, "kind": "local", "pts": [list(p) for p in pts]}
    b = {"roads": [road("Top", (0, 0), (300, 0)), road("Right", (300, 0), (300, 300)), road("Left", (0, 0), (0, 300)),
                   road("Bottom", (0, 300), (300, 300)), road("Across", (0, 0), (300, 300))]}
    ways = dc.ways_between(dc.graph(b), (0, 0), (300, 300))
    assert [w[1] for w in ways][0] == ["Across"]
    assert sorted(w[1] for w in ways)[1:] == [["Left", "Bottom"], ["Top", "Right"]]
