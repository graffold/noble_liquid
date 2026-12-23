"""Write every picked livery symbol into the game's data files.

  data/livery_vinyls.json      id -> keyhole rings, [x, y, x, y, ...] in unit space
  data/award_silhouettes.json  restyled medals / cups ("fill" pieces + "outline" rings),
                               only when AWARDS_SRC points at the Blender award set

The editor's palette order and names live in scripts/ui/livery/livery_shape_library.gd
(CATEGORIES, DISPLAY_NAMES); entries() below gives them, and the tests check both agree.
Then run scripts/tests/livery_vinyls_test.gd: Godot must be able to fill every ring.

Each shape is drawn in Python (shapely) in the house style: chunky, rounded, detail cut
as even gaps. vk.py is the drawing kit; livery_<area>.py hold the A/B/C designs.

Run:  python3 tools/livery_designs/livery_export.py .
"""
import contextlib
import io
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from shapely.geometry import MultiPolygon, Polygon, box
from shapely.geometry.polygon import orient

with contextlib.redirect_stdout(io.StringIO()):
    import livery_picks_brew as FB
    import livery_nature as N
    import livery_animals as AN
    import livery_dogs as DG
    import livery_symbols as SY
    import livery_farm as FA
    import livery_games as GA
    import livery_framing as FR
    import awards_restyle as AW
    from livery_brew import D

KEEP = {"hop", "hop_long", "barrel"}  # already in the data file; left exactly as they are
SIMPLIFY = 0.0015


def _title(label):
    for tail in (" (kept)", " (new)"):
        label = label.replace(tail, "")
    words = label.split(" ")
    small = {"and", "on", "in", "of", "a", "the", "with", "oz"}
    out = []
    for i, w in enumerate(words):
        if i and w.lower() in small:
            out.append(w.lower())
        else:
            out.append(w[:1].upper() + w[1:])
    return " ".join(out)


def entries():
    """(id, name, category, geometry function) for every picked symbol, in palette order."""
    out = []
    for gid, label, fn in FB.FINAL:
        cat = "Lauter" if gid.startswith("lauter") else "Brewing"
        out.append((gid, _title(label), cat, fn))
    for gid, label, L in N.NATURE_FINAL:
        out.append((gid, _title(label), "Nature", D[N.NATURE_KEY[gid]][L][0]))
    for gid, label, key, L in AN.ANIMAL_FINAL:
        out.append((gid, _title(label), "Animals", D[key][L][0]))
    for gid, label, key, L in DG.DOG_FINAL:
        out.append((gid, _title(label), "Dogs", D[key][L][0]))
    for gid, label, key, L in SY.SYMBOL_FINAL:
        out.append((gid, _title(label), "Symbols", D[key][L][0]))
    crest = {"shield", "lion"}
    for gid, label, key, L in FA.FARM_FINAL:
        out.append((gid, _title(label), "Crest" if key in crest else "Farm", D[key][L][0]))
    props = {"skull", "hop_head_skull", "eyeglasses", "safety_goggles", "hat", "hardhat"}
    for gid, label, key, L in GA.GAME_FINAL:
        out.append((gid, _title(label), "Characters & Props" if key in props else "Bar Games & Sports", D[key][L][0]))
    for gid, label, key, L in FR.FRAME_FINAL:
        out.append((gid, _title(label), "Framing & Can Design", D[key][L][0]))
    ids = [e[0] for e in out]
    dupes = {i for i in ids if ids.count(i) > 1}
    assert not dupes, dupes
    return out


def _parts(g):
    return list(g.geoms) if hasattr(g, "geoms") else [g]


def _bridge(outer, hole, others):
    """Splice a hole into its outline with a zero-width cut, at the closest pair of points
    whose cut crosses no other edge (so Godot can still triangulate the result)."""
    from shapely.geometry import LineString
    from shapely.ops import unary_union
    walls = unary_union([LineString(outer + outer[:1])] + [LineString(h + h[:1]) for h in others] + [LineString(hole + hole[:1])])
    pairs = sorted(((ax - bx) ** 2 + (ay - by) ** 2, i, j)
                   for i, (ax, ay) in enumerate(outer) for j, (bx, by) in enumerate(hole))
    bi, bj = pairs[0][1], pairs[0][2]
    from collections import Counter
    used = {p for p, c in Counter(outer).items() if c > 1}
    for _d, i, j in pairs[:4000]:
        if outer[i] in used:
            continue
        seg = LineString([outer[i], hole[j]])
        hit = seg.intersection(walls)
        if hit.is_empty or hit.difference(unary_union([seg.boundary])).is_empty or hit.length == 0 and \
                all(min(abs(px - qx) + abs(py - qy) for qx, qy in (outer[i], hole[j])) < 1e-9
                    for px, py in (list(hit.coords) if hit.geom_type == "Point" else [c for g in hit.geoms for c in g.coords])):
            bi, bj = i, j
            break
    return outer[:bi + 1] + [hole[(bj + k) % len(hole)] for k in range(len(hole) + 1)] + outer[bi:]


def _dedupe(ring):
    out = []
    for p in ring:
        p = (round(p[0], 4), round(p[1], 4))
        if not out or p != out[-1]:
            out.append(p)
    if len(out) > 1 and out[0] == out[-1]:
        out.pop()
    return out


# Shapes whose holes are too close together to bridge into one fillable ring: each
# part is cut down the middle first (found by scripts/tests/livery_vinyls_test.gd).
SPLIT = {"bridge_stone_arch"}
PIECES = {"beanie"}   # holes right against the edge: cut through each hole instead


def halves(g):
    out = []
    for p in _parts(g):
        if not p.interiors:
            out.append(p)
            continue
        a, b, c, d = p.bounds
        x = (a + c) / 2
        for s in (box(a - 1, b - 1, x, d + 1), box(x, b - 1, c + 1, d + 1)):
            out += [q for q in _parts(p.intersection(s)) if q.geom_type == "Polygon" and q.area > 0]
    return MultiPolygon(out)


def keyholes(g):
    """Each part as one ring with its holes bridged in, the way tools/livery_trace.gd writes them."""
    rings = []
    for p in _parts(g):
        p = orient(p.simplify(SIMPLIFY, preserve_topology=True), 1.0)
        if p.is_empty or p.area < 0.0003:
            continue
        outer = _dedupe(p.exterior.coords)
        holes = [_dedupe(h.coords) for h in p.interiors if Polygon(h).area > 0.00008]
        holes = [h for h in holes if len(h) >= 3]
        # rightmost holes first, as ear-clipping libraries do
        holes.sort(key=lambda h: -max(x for x, _ in h))
        for k, hole in enumerate(holes):
            outer = _bridge(outer, hole, holes[k + 1:])
        rings.append(outer)
    return rings


def flat(ring):
    return [round(v, 4) for xy in ring for v in xy]


def check_unit(g, gid):
    a, b, c, d = g.bounds
    assert -0.5 <= a and c <= 0.5 and -0.5 <= b and d <= 0.5, (gid, g.bounds)


def award_pieces(g):
    """Cut each shape through its holes so every piece is a plain outline (as silhouettes.py does)."""
    out = []
    todo = _parts(g.buffer(0))
    while todo:
        p = todo.pop()
        if p.geom_type != "Polygon" or p.area < 0.0004:
            for q in _parts(p) if p.geom_type != "Polygon" else []:
                todo.append(q)
            continue
        if not p.interiors:
            out.append(p.simplify(0.001))
            continue
        x = Polygon(p.interiors[0]).representative_point().x
        a, b, c, d = p.bounds
        for s in (box(a - 1, b - 1, x, d + 1), box(x, b - 1, c + 1, d + 1)):
            todo += [q for q in _parts(p.intersection(s)) if q.geom_type == "Polygon"]
    return out


def dump(d):
    return "{\n" + ",\n".join(f'"{k}": ' + json.dumps(v, separators=(",", ":")) for k, v in d.items()) + "\n}\n"


def main(repo):
    vin_path = os.path.join(repo, "data", "livery_vinyls.json")
    old = json.load(open(vin_path))
    vinyls = {}
    for gid, name, cat, fn in entries():
        if gid in KEEP:
            vinyls[gid] = old[gid]
            continue
        g = fn()
        check_unit(g, gid)
        vinyls[gid] = [flat(r) for r in keyholes(MultiPolygon(award_pieces(g)) if gid in PIECES else halves(g) if gid in SPLIT else g)]
    open(vin_path, "w").write(dump(vinyls))
    print(len(vinyls), "vinyls,", os.path.getsize(vin_path) // 1024, "KB")
    if not AW.EVENTS:
        return

    aw_path = os.path.join(repo, "data", "award_silhouettes.json")
    awards = {}
    for k in AW.EVENTS:
        new, _old = AW.restyle(k)
        awards[k] = {"fill": [flat(list(p.exterior.coords)[:-1]) for p in award_pieces(new)],
                     "outline": [flat(list(r.coords)[:-1]) for p in _parts(new) for r in (p.exterior, *p.interiors)]}
    open(aw_path, "w").write(dump(awards))
    print(len(awards), "award stamps restyled")


if __name__ == "__main__":
    main(sys.argv[1])
