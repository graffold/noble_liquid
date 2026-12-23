"""The hop and the long hop: the game's first hops (Dec 18, "version 1"), restyled.

Same bracts in the same places, so it still reads as a hop; every cut between bracts is
one even width (vk.GAP), the corners are rounded, and the thin stem is thickened.
The outer outline and the bract tips are left as they were.
Sources are in hop_sources.json (v1 = first hops, v2 = the Dec 21 hops with leaves,
which the hop vines and hop skull designs were drawn with).
"""
import json
import os
from shapely.geometry import MultiPoint, Point, Polygon
from shapely.ops import unary_union, voronoi_diagram
from shapely.strtree import STRtree
from vk import GAP

SOURCES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "hop_sources.json")


def source(name):
    rings = json.load(open(SOURCES))[name]
    return [Polygon(list(zip(r[0::2], r[1::2]))).buffer(0) for r in rings]


def pieces(key):
    return source("v1_" + key)


def parts(g):
    return list(g.geoms) if hasattr(g, "geoms") else [g]


def restyle(key, gap=GAP, round_in=0.008, stem_w=0.012, tips=0.0):
    """gap: width of every cut. round_in: how round each bract's corners are.
    stem_w: how much the thin stem is thickened. tips: >0 softens the bract tips."""
    ps = pieces(key)
    stem, cone = unary_union(ps[:2]), [p for p in ps[2:] if p.area > 0.0001]
    close = gap * 0.6
    solid = unary_union(cone).buffer(close, join_style=1).buffer(-close, join_style=1)   # gaps filled, tips kept
    if tips:
        solid = solid.buffer(-tips, join_style=1).buffer(tips, join_style=1)
    pts, lab = [], []
    for i, p in enumerate(cone):
        for q in parts(p):
            n = max(12, int(q.exterior.length / 0.005))
            for k in range(n):
                c = q.exterior.interpolate(k / n, normalized=True)
                pts.append((c.x, c.y)); lab.append(i)
    seeds = [Point(p) for p in pts]
    tree = STRtree(seeds)
    cells = voronoi_diagram(MultiPoint(pts), envelope=solid.buffer(0.2))
    owned = {}
    for cell in cells.geoms:
        for j in tree.query(cell, predicate="contains"):
            owned.setdefault(lab[j], []).append(cell)
            break
    out = []
    for i, cs in owned.items():
        cell = unary_union(cs)
        region = cell.intersection(solid).difference(cell.boundary.buffer(gap / 2, join_style=2))
        region = region.buffer(-round_in, join_style=1).buffer(round_in, join_style=1)
        out += [q for q in parts(region) if q.area > 0.0025]
    body = unary_union(out)
    st = stem.buffer(stem_w, join_style=1).buffer(-stem_w * 0.3, join_style=1)
    st = st.difference(body.buffer(gap, join_style=1))
    st = [q for q in parts(st) if q.area > 0.0015]
    return unary_union(out + st)


def hop(key="hop"):
    """The pick: take A, "Pointed"."""
    return restyle(key)
