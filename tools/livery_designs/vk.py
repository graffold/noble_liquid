# vk.py — a tiny kit for drawing livery vinyl silhouettes with shapely.
# Unit space, y DOWN (like the game), art roughly inside [-0.5, 0.5].
# House rules for the Noble Liquid look:
#   * chunky and rounded: every corner gets a small round (R)
#   * detail comes from GAPS cut through the ink, all the same width (GAP)
#   * bubbles are round holes; foam is scallops of circles
import math
from shapely.geometry import Polygon, Point, LineString, MultiPolygon, box as _box
from shapely.ops import unary_union
from shapely import affinity

GAP = 0.03      # width of every cut line
R = 0.018       # corner round
MIN_AREA = 0.0004


def rect(x0, y0, x1, y1, r=R):
    b = _box(min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1))
    if r <= 0:
        return b
    return b.buffer(-r, join_style=2).buffer(r, resolution=12) if min(abs(x1 - x0), abs(y1 - y0)) > 2.2 * r else b


def circ(cx, cy, r):
    return Point(cx, cy).buffer(r, resolution=24)


def ell(cx, cy, rx, ry, rot=0.0):
    e = affinity.scale(Point(0, 0).buffer(1.0, resolution=32), rx, ry)
    if rot:
        e = affinity.rotate(e, rot, origin=(0, 0))
    return affinity.translate(e, cx, cy)


def poly(pts, r=0.0):
    p = Polygon(pts)
    if not p.is_valid:
        p = p.buffer(0)
    if r > 0:
        p = p.buffer(-r, join_style=2).buffer(r, resolution=12)
    return p


def line(pts, w, cap=1):
    """A stroke of width w along pts (cap 1 round, 2 flat, 3 square)."""
    return LineString(pts).buffer(w / 2.0, cap_style=cap, join_style=1, resolution=12)


def cut(pts, w=GAP, cap=1):
    return line(pts, w, cap)


def arc_pts(cx, cy, r, a0, a1, n=24):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)), cy + r * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


def U(*g):
    return unary_union([x for x in g if x is not None and not x.is_empty])


def rot(g, deg, origin=(0, 0)):
    return affinity.rotate(g, deg, origin=origin)


def move(g, dx, dy):
    return affinity.translate(g, dx, dy)


def scale(g, sx, sy=None, origin=(0, 0)):
    return affinity.scale(g, sx, sy if sy is not None else sx, origin=origin)


def mirror_x(g):
    return affinity.scale(g, -1, 1, origin=(0, 0))


def scallops(x0, x1, y, r, n=None, up=True):
    """A row of foam bubbles along y from x0 to x1."""
    n = n or max(2, int(round((x1 - x0) / (r * 1.5))))
    out = []
    for i in range(n):
        x = x0 + (x1 - x0) * (i + 0.5) / n
        out.append(circ(x, y, r * (0.9 + 0.2 * ((i * 7) % 3) / 2)))
    return U(*out)


def finish(ink, cuts=None, smooth=0.004):
    g = ink
    if cuts is not None and not cuts.is_empty:
        g = g.difference(cuts)
    g = g.buffer(smooth, resolution=8).buffer(-smooth, resolution=8)
    parts = [p for p in (g.geoms if hasattr(g, "geoms") else [g]) if p.area > MIN_AREA]
    g = MultiPolygon(parts) if len(parts) > 1 else (parts[0] if parts else Polygon())
    return fit(g)


def fit(g, size=0.96):
    x0, y0, x1, y1 = g.bounds
    s = size / max(x1 - x0, y1 - y0)
    g = affinity.translate(g, -(x0 + x1) / 2, -(y0 + y1) / 2)
    return affinity.scale(g, s, s, origin=(0, 0))


def svg_path(g, px=1.0, ox=0.0, oy=0.0):
    """SVG path data (evenodd) for a (Multi)Polygon in unit space scaled by px."""
    d = []
    for p in (g.geoms if hasattr(g, "geoms") else [g]):
        for ring in [p.exterior, *p.interiors]:
            c = list(ring.coords)
            d.append("M" + " L".join(f"{ox + x * px:.1f} {oy + y * px:.1f}" for x, y in c) + "Z")
    return " ".join(d)


def smooth(pts, n=10, closed=True):
    """A Catmull-Rom curve through pts (a list of (x, y)), as a list of points."""
    P = list(pts)
    m = len(P)
    out = []
    rng = range(m) if closed else range(m - 1)
    for i in rng:
        p0 = P[(i - 1) % m] if closed else P[max(i - 1, 0)]
        p1 = P[i]
        p2 = P[(i + 1) % m] if closed else P[i + 1]
        p3 = P[(i + 2) % m] if closed else P[min(i + 2, m - 1)]
        for k in range(n):
            t = k / n
            t2, t3 = t * t, t * t * t
            x = 0.5 * ((2 * p1[0]) + (-p0[0] + p2[0]) * t + (2 * p0[0] - 5 * p1[0] + 4 * p2[0] - p3[0]) * t2 + (-p0[0] + 3 * p1[0] - 3 * p2[0] + p3[0]) * t3)
            y = 0.5 * ((2 * p1[1]) + (-p0[1] + p2[1]) * t + (2 * p0[1] - 5 * p1[1] + 4 * p2[1] - p3[1]) * t2 + (-p0[1] + 3 * p1[1] - 3 * p2[1] + p3[1]) * t3)
            out.append((x, y))
    if not closed:
        out.append(P[-1])
    return out


def blob(pts, n=10):
    """A smooth closed shape through the given points."""
    return poly(smooth(pts, n))
