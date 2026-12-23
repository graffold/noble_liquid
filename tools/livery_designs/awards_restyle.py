# awards_restyle.py — the 18 award stamps (fest medals and cup trophies): the same shapes,
# given the house feel: corners softened, tight notches eased, tiny specks dropped.
# Run once on the Blender set: AWARDS_SRC=<that json> python3 livery_export.py <repo>
import json
import os
from shapely.geometry import Polygon, MultiPolygon
from shapely.ops import unary_union
from vk import GAP, fit

SRC = os.environ.get("AWARDS_SRC", "")  # the Blender award set (tools/blender/awards/silhouettes.py output) before restyling

def load(key, part="fill"):
    d = json.load(open(SRC))[key][part]
    return [Polygon(list(zip(f[0::2], f[1::2]))).buffer(0) for f in d]

def restyle(key):
    """Gentle: the shape and its gaps stay; the corners are softened (outer corners
    rounded, tight inner notches eased) and specks dropped."""
    pieces = load(key, "fill")
    whole = unary_union(pieces)
    q = whole.buffer(-0.007, join_style=1).buffer(0.007, join_style=1)
    q = q.buffer(0.003, join_style=1).buffer(-0.003, join_style=1)
    q = q.intersection(whole.buffer(0.0015))
    parts = [p for p in (q.geoms if hasattr(q, "geoms") else [q]) if p.area > 0.0003]
    return (MultiPolygon(parts) if len(parts) > 1 else parts[0]), whole

def outline_of(g):
    """The outline mode traces the whole shape with its holes, gaps closed."""
    return g.buffer(0.02, join_style=1).buffer(-0.02, join_style=1)

EVENTS = list(json.load(open(SRC)).keys()) if SRC else []
