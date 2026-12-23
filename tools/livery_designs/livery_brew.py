# livery_brew.py — round 1 of the livery vinyl remake: the 19 BREWING symbols,
# three designs each (A, B, C). Each returns finish(ink, cuts) in unit space.
from vk import *

D = {}


def design(key, letter, note):
    def wrap(f):
        D.setdefault(key, {})[letter] = (f, note)
        return f
    return wrap


# ── mash paddle: always a T-bar on the end of the handle ────────────────────
def _tbar(y, w=0.34, h=0.07):
    return U(rect(-w / 2, y - h / 2, w / 2, y + h / 2, 0.034), circ(-w / 2, y, h * 0.62), circ(w / 2, y, h * 0.62))

@design("mash_paddle", "A", "round holes, T-bar grip")
def _():
    ink = U(_tbar(-0.44), rect(-0.035, -0.44, 0.035, 0.02, 0.02), rect(-0.15, 0.0, 0.15, 0.48, 0.07))
    holes = U(*[circ(x, y, 0.032) for x in (-0.07, 0.0, 0.07) for y in (0.1, 0.2, 0.3, 0.4)])
    return finish(ink, holes)

@design("mash_paddle", "B", "long slots, tilted, T-bar grip")
def _():
    ink = U(_tbar(-0.44, 0.3), rect(-0.032, -0.44, 0.032, 0.04, 0.02), poly([(-0.1, 0.02), (0.1, 0.02), (0.16, 0.12), (0.16, 0.46), (-0.16, 0.46), (-0.16, 0.12)], 0.04))
    slots = U(*[line([(x, 0.15), (x, 0.38)], 0.035) for x in (-0.09, -0.03, 0.03, 0.09)])
    return finish(rot(ink, 18), rot(slots, 18))

@design("mash_paddle", "C", "oar blade with bubble holes, knobbed T-bar")
def _():
    blade = U(ell(0, 0.24, 0.17, 0.25), rect(-0.06, -0.02, 0.06, 0.08, 0.02))
    ink = U(_tbar(-0.45, 0.3, 0.06), circ(-0.17, -0.45, 0.055), circ(0.17, -0.45, 0.055), rect(-0.034, -0.45, 0.034, 0.05, 0.02), blade)
    holes = U(circ(0, 0.14, 0.04), circ(-0.07, 0.24, 0.032), circ(0.07, 0.24, 0.032), circ(0, 0.33, 0.04), circ(-0.06, 0.41, 0.024), circ(0.06, 0.41, 0.024), circ(0, 0.24, 0.022))
    return finish(ink, holes)


# ── hops ─────────────────────────────────────────────────────────────────────
def _cone(cx, cy, w, h, rows, bump=None, scales=False):
    """A hop cone: a teardrop with bract tips bumping out of the sides.
    With scales=True it also returns the scale lines to cut (a row of U's per bract row)."""
    top, bot = cy - h / 2, cy + h / 2

    def hw(y):  # half width at y
        t = (y - top) / h
        if t <= 0.42:
            return w / 2 * math.sqrt(max(0.0, 1 - ((0.42 - t) / 0.42) ** 2))
        return w / 2 * max(0.0, (1 - (t - 0.42) / 0.58)) ** 0.8

    n = 40
    right = [(cx + hw(top + h * i / n), top + h * i / n) for i in range(n + 1)]
    left = [(2 * cx - x, y) for x, y in reversed(right)]
    g = poly(right + left)
    rows_y = [top + h * (0.2 + 0.68 * r / max(rows - 1, 1)) for r in range(rows)]
    bumps = []
    for r, y in enumerate(rows_y):
        b = hw(y) * 0.32 + 0.012
        bumps += [circ(cx - hw(y) + b * 0.55, y + b * 0.3, b), circ(cx + hw(y) - b * 0.55, y + b * 0.3, b)]
    g = U(g, *bumps, circ(cx, bot - 0.012, 0.022))
    if not scales:
        return g
    lines = []
    for r, y in enumerate(rows_y[:-1]):
        k = 2 if r % 2 == 0 else 3
        span = hw(y) * 2 * 0.92
        rr = span / k / 2
        for i in range(k):
            x = cx - span / 2 + rr * (2 * i + 1)
            lines.append(cut(arc_pts(x, y, rr, 15, 165, 14), GAP * 0.75))
    return g, U(*lines).intersection(g.buffer(-0.018))

def _leaf(cx, cy, s, ang=0.0):
    """A hop leaf: three pointed lobes with a centre vein cut. s = length."""
    pts = [(0, 0), (-0.18, -0.12), (-0.42, -0.22), (-0.3, -0.38), (-0.36, -0.5), (-0.16, -0.5), (-0.1, -0.72),
           (0, -0.62), (0.1, -0.72), (0.16, -0.5), (0.36, -0.5), (0.3, -0.38), (0.42, -0.22), (0.18, -0.12)]
    lobes = poly([(x * 1.0, y * 1.0) for x, y in pts], 0.02)
    g = move(rot(scale(lobes, s), ang), cx, cy)
    vein = move(rot(scale(U(LineString([(0, -0.02), (0, -0.5)]).buffer(0.035), LineString([(0, -0.18), (-0.24, -0.3)]).buffer(0.03), LineString([(0, -0.18), (0.24, -0.3)]).buffer(0.03)), s), ang), cx, cy)
    return g, vein

@design("hop", "A", "scaly cone, one leaf")
def _():
    cone, sc = _cone(0, 0.1, 0.6, 0.76, 5, scales=True)
    leaf, vein = _leaf(0.08, -0.22, 0.5, 32)
    stem = line([(0, -0.26), (0.02, -0.4), (0.1, -0.46)], 0.04)
    return finish(U(cone, leaf, stem), U(vein, sc))

@design("hop", "B", "smooth cone, chevron bract seams, curly tendril")
def _():
    cone = U(ell(0, 0.06, 0.27, 0.36), poly([(-0.06, 0.38), (0.06, 0.38), (0, 0.47)], 0.01))
    chev = U(*[cut([(-0.3, y + 0.12), (0, y), (0.3, y + 0.12)]) for y in (-0.22, -0.08, 0.06, 0.2)], cut([(0, -0.3), (0, 0.4)]))
    tendril = line(arc_pts(-0.12, -0.36, 0.08, 0, 300, 30), 0.03)
    stem = line([(0, -0.3), (0, -0.4), (-0.04, -0.44)], 0.045)
    return finish(U(cone, stem, tendril), chev)

@design("hop", "C", "scaly cone between two leaves")
def _():
    cone, sc = _cone(0, 0.14, 0.52, 0.68, 4, scales=True)
    l1, v1 = _leaf(-0.04, -0.2, 0.5, -48)
    l2, v2 = _leaf(0.04, -0.2, 0.5, 48)
    stem = line([(0, -0.22), (0, -0.4)], 0.045)
    return finish(U(cone, l1, l2, stem), U(v1, v2, sc))

@design("hop_long", "A", "long scaly cone")
def _():
    cone, sc = _cone(0, 0.06, 0.4, 0.88, 7, scales=True)
    stem = line([(0, -0.38), (0.0, -0.48), (0.06, -0.5)], 0.035)
    return finish(U(cone, stem), sc)

@design("hop_long", "B", "long cone hanging from a bine curl")
def _():
    cone = U(ell(0.05, 0.14, 0.18, 0.33), poly([(0.0, 0.44), (0.1, 0.44), (0.05, 0.5)]))
    seams = U(*[cut([(-0.15, y + 0.06), (0.05, y), (0.25, y + 0.06)]) for y in (-0.08, 0.04, 0.16, 0.28)])
    bine = line([(-0.4, -0.46)] + arc_pts(-0.2, -0.3, 0.16, 210, 360, 20) + [(0.05, -0.2)], 0.04)
    return finish(U(cone, bine), seams)

@design("hop_long", "C", "two long cones on one stem")
def _():
    c1, s1 = _cone(-0.13, 0.12, 0.3, 0.7, 6, scales=True)
    c2, s2 = _cone(0.13, 0.14, 0.3, 0.66, 6, scales=True)
    c1, s1 = rot(c1, 10, (-0.13, -0.24)), rot(s1, 10, (-0.13, -0.24))
    c2, s2 = rot(c2, -10, (0.13, -0.22)), rot(s2, -10, (0.13, -0.22))
    stem = line([(-0.13, -0.25), (0, -0.38), (0.13, -0.23)], 0.04)
    top = line([(0, -0.38), (0, -0.5)], 0.04)
    return finish(U(c1, c2, stem, top), U(s1, s2))


# ── barley ───────────────────────────────────────────────────────────────────
def _ear(cx, top, n, kw, kh, awns=True, tilt=0.0):
    parts, cuts = [], []
    for i in range(n):
        y = top + i * kh * 0.72
        for side in (-1, 1):
            k = rot(ell(cx + side * kw * 0.62, y, kw * 0.55, kh * 0.55), side * -28, (cx + side * kw * 0.62, y))
            parts.append(k)
            if awns and i < n - 2:
                parts.append(line([(cx + side * kw * 0.9, y - kh * 0.3), (cx + side * kw * 2.2, y - kh * 1.8)], 0.016))
    parts.append(ell(cx, top - kh * 0.5, kw * 0.4, kh * 0.6))
    return U(*parts)

@design("barley", "A", "one ear with long awns")
def _():
    ear = _ear(0, -0.25, 7, 0.1, 0.12)
    stalk = line([(0, 0.18), (0.02, 0.48)], 0.035)
    return finish(U(ear, stalk))

@design("barley", "B", "chunky kernels, no awns, curved stalk")
def _():
    ear = _ear(0, -0.36, 6, 0.13, 0.15, awns=False)
    stalk = line([(0, 0.12), (0.03, 0.3), (0.12, 0.48)], 0.045)
    leaf = poly([(0.03, 0.3), (0.2, 0.18), (0.26, 0.1), (0.12, 0.26)], 0.01)
    return finish(U(ear, stalk, leaf))

@design("barley", "C", "two crossed stalks")
def _():
    a = U(_ear(0, -0.3, 6, 0.08, 0.1), line([(0, 0.1), (0, 0.5)], 0.03))
    return finish(U(rot(a, -18, (0, 0.45)), rot(a, 18, (0, 0.45))))


# ── pint (a full beer) and pint glass ────────────────────────────────────────
def _shaker(top=-0.32, bot=0.48, wt=0.27, wb=0.2):
    return poly([(-wt, top), (wt, top), (wb, bot), (-wb, bot)], 0.03)

@design("pint", "A", "foam spilling over the top, bubbles")
def _():
    glass = _shaker()
    foam = U(scallops(-0.3, 0.3, -0.33, 0.085, 5), circ(-0.12, -0.42, 0.09), circ(0.08, -0.44, 0.1), rect(-0.27, -0.34, 0.27, -0.22, 0.0))
    drip = U(line([(0.27, -0.3), (0.29, -0.16)], 0.05), circ(0.29, -0.15, 0.035))
    head = cut([(-0.27, -0.2), (0.26, -0.2)])
    bubbles = U(circ(-0.08, 0.05, 0.028), circ(0.05, 0.18, 0.022), circ(-0.03, 0.3, 0.032), circ(0.08, -0.03, 0.02))
    return finish(U(glass, foam, drip), U(head, bubbles))

@design("pint", "B", "nonic pint, tidy head")
def _():
    glass = U(poly([(-0.24, -0.34), (0.24, -0.34), (0.27, -0.2), (0.24, -0.12), (0.19, 0.48), (-0.19, 0.48), (-0.24, -0.12), (-0.27, -0.2)], 0.03))
    foam = U(scallops(-0.24, 0.24, -0.36, 0.07, 5))
    head = cut([(-0.25, -0.22), (0.25, -0.22)])
    bubbles = U(circ(-0.06, 0.1, 0.025), circ(0.06, 0.25, 0.025), circ(0.0, 0.0, 0.02))
    return finish(U(glass, foam), U(head, bubbles))

@design("pint", "C", "big foam drip down one side")
def _():
    glass = _shaker()
    foam = U(scallops(-0.3, 0.3, -0.36, 0.09, 4), circ(0.24, -0.2, 0.07), circ(0.22, -0.08, 0.05), line([(0.22, -0.08), (0.2, 0.06)], 0.06), circ(0.2, 0.07, 0.04))
    head = cut([(-0.27, -0.24), (0.14, -0.24)])
    shine = cut([(-0.17, -0.1), (-0.13, 0.35)])
    return finish(U(glass, foam), U(head, shine))

@design("pint_glass", "A", "empty shaker, glass wall as a gap")
def _():
    g = _shaker(-0.48, 0.48, 0.3, 0.22)
    inner = poly([(-0.23, -0.48), (0.23, -0.48), (0.17, 0.36), (-0.17, 0.36)], 0.02)
    shine = cut([(-0.12, -0.3), (-0.09, 0.2)], 0.035)
    return finish(g, U(inner.difference(shine.buffer(0.02)), ))

@design("pint_glass", "B", "nonic glass, solid with shine lines")
def _():
    g = poly([(-0.27, -0.48), (0.27, -0.48), (0.3, -0.3), (0.27, -0.2), (0.21, 0.48), (-0.21, 0.48), (-0.27, -0.2), (-0.3, -0.3)], 0.03)
    return finish(g, U(cut([(-0.16, -0.36), (-0.1, 0.32)]), cut([(-0.06, -0.36), (-0.04, -0.1)]), cut([(-0.27, -0.27), (0.27, -0.27)])))

@design("pint_glass", "C", "tall Willi glass, thick base")
def _():
    g = U(poly([(-0.2, -0.48), (0.2, -0.48), (0.25, 0.1), (0.2, 0.38), (-0.2, 0.38), (-0.25, 0.1)], 0.04), rect(-0.21, 0.36, 0.21, 0.48, 0.03))
    return finish(g, U(cut([(-0.24, 0.36), (0.24, 0.36)]), cut([(-0.12, -0.34), (-0.13, 0.22)])))


# ── barrel and cask ──────────────────────────────────────────────────────────
def _barrel(w=0.36, h=0.48, bulge=0.07):
    pts = [(-w + bulge * math.sin(math.pi * (t / 20)) * -1 - 0.0, -h + 2 * h * t / 20) for t in range(21)]
    right = [(w + bulge * math.sin(math.pi * (t / 20)), -h + 2 * h * t / 20) for t in range(21)]
    left = [(-x, y) for x, y in reversed(right)]
    return poly(right + left, 0.02)

@design("barrel", "A", "standing barrel, hoops and staves")
def _():
    b = _barrel()
    hoops = U(*[cut([(-0.5, y), (0.5, y)]) for y in (-0.33, -0.2, 0.2, 0.33)])
    staves = U(*[cut([(x * 0.7, -0.48), (x, 0), (x * 0.7, 0.48)], GAP * 0.7) for x in (-0.22, 0.0, 0.22)])
    return finish(b, U(hoops, staves))

@design("barrel", "B", "barrel on its side, head facing you")
def _():
    head = circ(0, 0, 0.44)
    rings = U(cut(arc_pts(0, 0, 0.4, 0, 360, 60)), cut(arc_pts(0, 0, 0.31, 0, 360, 60)))
    boards = U(*[cut([(-0.3, y), (0.3, y)], GAP * 0.8) for y in (-0.15, 0.0, 0.15)])
    bung = circ(0, -0.22, 0.03)
    return finish(head, U(rings, boards.intersection(circ(0, 0, 0.3)), bung))

@design("barrel", "C", "barrel on a stand with a spigot")
def _():
    b = rot(scale(_barrel(0.3, 0.4, 0.07), 1, 1), 90)
    stand = U(line([(-0.34, 0.44), (-0.22, 0.2)], 0.05), line([(0.34, 0.44), (0.22, 0.2)], 0.05), line([(-0.4, 0.44), (0.4, 0.44)], 0.05))
    spig = U(rect(0.38, -0.04, 0.48, 0.03, 0.01), rect(0.43, 0.0, 0.47, 0.1, 0.01))
    hoops = U(*[cut([(x, -0.5), (x, 0.5)]) for x in (-0.26, -0.15, 0.15, 0.26)])
    return finish(U(b, stand, spig), hoops.intersection(b))

def _cask_side():
    return rot(_barrel(0.27, 0.42, 0.08), 90)

@design("cask", "A", "firkin on its side, shive on top")
def _():
    c = _cask_side()
    shive = rect(-0.04, -0.4, 0.04, -0.3, 0.01)
    hoops = U(*[cut([(x, -0.5), (x, 0.5)]) for x in (-0.3, -0.2, 0.2, 0.3)])
    return finish(U(c, shive), hoops.intersection(c))

@design("cask", "B", "cask on a wooden stillage wedge")
def _():
    c = move(rot(_cask_side(), -6), 0, -0.06)
    wedge = U(poly([(-0.38, 0.32), (-0.18, 0.32), (-0.18, 0.46), (-0.38, 0.46)], 0.02), poly([(0.18, 0.28), (0.38, 0.28), (0.38, 0.46), (0.18, 0.46)], 0.02))
    hoops = U(*[cut([(x, -0.5), (x - 0.02, 0.5)]) for x in (-0.28, 0.28)])
    return finish(U(c, wedge), hoops.intersection(c))

@design("cask", "C", "cask head with keystone tap")
def _():
    head = circ(-0.06, 0, 0.42)
    rings = U(cut(arc_pts(-0.06, 0, 0.36, 0, 360, 60)))
    key = circ(-0.06, 0.12, 0.07)
    tap = U(rect(-0.06, 0.08, 0.32, 0.16, 0.02), rect(0.26, 0.12, 0.33, 0.34, 0.02), rect(0.2, -0.06, 0.26, 0.1, 0.015))
    return finish(U(head, tap), U(rings, key.difference(circ(-0.06, 0.12, 0.035))))


# ── fermenters ───────────────────────────────────────────────────────────────
def _unitank(w=0.26, top=-0.38, mid=0.18, cone=0.36):
    body = poly([(-w, top + 0.06), (-w + 0.06, top), (w - 0.06, top), (w, top + 0.06), (w, mid), (0.03, cone), (-0.03, cone), (-w, mid)], 0.03)
    return body

@design("fermentor_vertical", "A", "conical, jacket bands, three legs")
def _():
    t = _unitank()
    legs = U(line([(-0.22, 0.12), (-0.3, 0.48)], 0.045), line([(0.22, 0.12), (0.3, 0.48)], 0.045), line([(0, 0.3), (0, 0.48)], 0.04))
    feet = U(rect(-0.35, 0.45, -0.25, 0.49, 0.01), rect(0.25, 0.45, 0.35, 0.49, 0.01))
    man = rect(-0.08, -0.46, 0.08, -0.37, 0.02)
    bands = U(*[cut([(-0.3, y), (0.3, y)]) for y in (-0.22, -0.16, 0.0, 0.06)])
    return finish(U(t, legs, feet, man), bands)

@design("fermentor_vertical", "B", "blow-off arm into a bubbling bucket")
def _():
    t = move(_unitank(0.24), -0.08, 0)
    legs = U(line([(-0.28, 0.12), (-0.34, 0.48)], 0.045), line([(0.12, 0.12), (0.18, 0.48)], 0.045))
    arm = line([(-0.08, -0.38), (-0.08, -0.46), (0.3, -0.46), (0.3, 0.2)], 0.035)
    bucket = poly([(0.2, 0.2), (0.44, 0.2), (0.41, 0.46), (0.23, 0.46)], 0.02)
    bub = U(circ(0.36, 0.08, 0.035), circ(0.4, -0.02, 0.025))
    return finish(U(t, legs, arm, bucket, bub), U(cut([(-0.34, -0.1), (0.18, -0.1)]), circ(0.32, 0.33, 0.025)))

@design("fermentor_vertical", "C", "dimple jacket and sample valve")
def _():
    t = _unitank(0.27)
    legs = U(line([(-0.22, 0.12), (-0.28, 0.48)], 0.05), line([(0.22, 0.12), (0.28, 0.48)], 0.05))
    valve = U(rect(0.27, 0.0, 0.36, 0.04, 0.01), circ(0.37, 0.02, 0.03))
    dimples = U(*[circ(x, y, 0.022) for x in (-0.16, -0.05, 0.06, 0.17) for y in (-0.24, -0.12)])
    return finish(U(t, legs, valve), dimples)

def _htank(w=0.46, top=-0.22, bot=0.2):
    return U(rect(-w + 0.08, top, w - 0.08, bot, 0.02), ell(-w + 0.08, (top + bot) / 2, 0.1, (bot - top) / 2), ell(w - 0.08, (top + bot) / 2, 0.1, (bot - top) / 2))

@design("fermentor_horizontal", "A", "lager tank on two saddles")
def _():
    t = _htank()
    saddles = U(*[poly([(x - 0.1, 0.12), (x + 0.1, 0.12), (x + 0.08, 0.44), (x - 0.08, 0.44)], 0.02) for x in (-0.24, 0.24)])
    seams = U(cut([(-0.36, -0.3), (-0.36, 0.3)]), cut([(0.36, -0.3), (0.36, 0.3)]))
    return finish(U(t, saddles), U(seams, cut([(-0.5, 0.16), (0.5, 0.16)])))

@design("fermentor_horizontal", "B", "manway door on the end")
def _():
    t = _htank(0.44)
    door = U(ell(-0.4, -0.01, 0.06, 0.11))
    legs = U(*[line([(x, 0.15), (x, 0.44)], 0.05) for x in (-0.28, -0.08, 0.12, 0.32)])
    rail = line([(-0.38, 0.44), (0.42, 0.44)], 0.04)
    return finish(U(t, legs, rail), U(door.difference(ell(-0.4, -0.01, 0.03, 0.07)), cut([(-0.3, -0.24), (-0.3, 0.24)])))

@design("fermentor_horizontal", "C", "two tanks stacked")
def _():
    top = move(_htank(0.44, -0.16, 0.12), 0, -0.22)
    bot = move(_htank(0.44, -0.16, 0.12), 0, 0.16)
    frame = U(line([(-0.36, -0.42), (-0.36, 0.48)], 0.04), line([(0.36, -0.42), (0.36, 0.48)], 0.04))
    return finish(U(top, bot, frame), U(cut([(-0.5, -0.04), (0.5, -0.04)], 0.035)))


# ── brewhouse ────────────────────────────────────────────────────────────────
def _vessel(cx, w, top, bot, stack=False, dome=False):
    g = rect(cx - w / 2, top, cx + w / 2, bot, 0.04)
    if dome:
        g = U(g, ell(cx, top, w / 2, w * 0.32))
    if stack:
        g = U(g, rect(cx - 0.025, top - (0.26 if dome else 0.2), cx + 0.025, top, 0.01))
    legs = U(line([(cx - w * 0.35, bot), (cx - w * 0.38, 0.46)], 0.035), line([(cx + w * 0.35, bot), (cx + w * 0.38, 0.46)], 0.035))
    return U(g, legs)

@design("brewhouse", "A", "mash tun and kettle with vent stack")
def _():
    m = _vessel(-0.22, 0.34, -0.1, 0.32)
    k = _vessel(0.22, 0.36, -0.14, 0.32, stack=True)
    pipe = line([(-0.05, 0.22), (0.04, 0.22)], 0.04)
    return finish(U(m, k, pipe), U(cut([(-0.4, 0.02), (0.4, 0.02)]), cut([(-0.06, -0.18), (-0.06, 0.4)])))

@design("brewhouse", "B", "three vessels on a platform")
def _():
    v = U(_vessel(-0.32, 0.24, -0.02, 0.28), _vessel(0.0, 0.26, -0.08, 0.28, stack=True), _vessel(0.32, 0.24, -0.02, 0.28))
    deck = rect(-0.48, 0.32, 0.48, 0.38, 0.015)
    rail = U(line([(-0.48, 0.12), (0.48, 0.12)], 0.025))
    return finish(U(v, deck), U(cut([(-0.5, 0.3), (0.5, 0.3)]), cut([(-0.19, -0.1), (-0.19, 0.3)]), cut([(0.15, -0.1), (0.15, 0.3)])))

@design("brewhouse", "C", "copper kettle with an onion dome")
def _():
    k = _vessel(0.1, 0.48, -0.06, 0.34, stack=True, dome=True)
    m = _vessel(-0.34, 0.24, 0.04, 0.34)
    pipe = line([(-0.22, 0.2), (-0.14, 0.2)], 0.04)
    rivets = U(*[circ(x, 0.06, 0.018) for x in (-0.08, 0.04, 0.16, 0.28)])
    return finish(U(k, m, pipe), U(rivets, cut([(-0.18, -0.06), (0.38, -0.06)])))


# ── tri-clamp ────────────────────────────────────────────────────────────────
@design("tri_clamp", "A", "clamp ring with a wing nut")
def _():
    ring = circ(0, 0.05, 0.36).difference(circ(0, 0.05, 0.22))
    hinge = rect(-0.07, 0.36, 0.07, 0.47, 0.03)
    bolt = U(rect(-0.05, -0.42, 0.05, -0.26, 0.015), poly([(-0.2, -0.5), (-0.05, -0.44), (-0.05, -0.38), (-0.2, -0.42)], 0.02), poly([(0.2, -0.5), (0.05, -0.44), (0.05, -0.38), (0.2, -0.42)], 0.02))
    return finish(U(ring, hinge, bolt), U(cut(arc_pts(0, 0.05, 0.29, 0, 360, 60), 0.02), circ(0, 0.41, 0.02)))

@design("tri_clamp", "B", "ferrule face with clamp ears")
def _():
    face = circ(0, 0, 0.4)
    groove = cut(arc_pts(0, 0, 0.3, 0, 360, 64))
    bore = circ(0, 0, 0.18)
    ears = U(rect(-0.5, -0.06, -0.36, 0.06, 0.03), rect(0.36, -0.06, 0.5, 0.06, 0.03))
    return finish(U(face, ears), U(groove, bore, circ(-0.43, 0, 0.022), circ(0.43, 0, 0.022)))

@design("tri_clamp", "C", "side view: two pipes clamped together")
def _():
    pipes = U(rect(-0.5, -0.1, -0.06, 0.1, 0.01), rect(0.06, -0.1, 0.5, 0.1, 0.01))
    flare = U(rect(-0.1, -0.2, -0.02, 0.2, 0.02), rect(0.02, -0.2, 0.1, 0.2, 0.02))
    clamp = U(rect(-0.14, -0.26, 0.14, 0.26, 0.06), rect(-0.04, -0.44, 0.04, -0.26, 0.015), rect(-0.12, -0.48, 0.12, -0.42, 0.02))
    return finish(U(pipes, flare, clamp), U(cut([(0, -0.24), (0, 0.24)], 0.025)))


# ── mugs, bottles, cans ──────────────────────────────────────────────────────
def _handle(x0, y0, y1, w=0.16):
    outer = rect(x0 - 0.04, y0, x0 + w, y1, 0.08)
    inner = rect(x0, y0 + 0.07, x0 + w - 0.06, y1 - 0.07, 0.04)
    return outer.difference(inner)

@design("beer_mug", "A", "dimpled mug with foam")
def _():
    body = rect(-0.34, -0.24, 0.16, 0.46, 0.05)
    foam = scallops(-0.36, 0.18, -0.26, 0.085, 4)
    dimples = U(*[ell(x, y, 0.05, 0.06) for x in (-0.22, -0.09) for y in (-0.06, 0.12, 0.3)] + [ell(0.04, y, 0.04, 0.06) for y in (-0.06, 0.12, 0.3)])
    return finish(U(body, foam, _handle(0.14, -0.14, 0.32)), U(dimples, cut([(-0.36, -0.18), (0.18, -0.18)])))

@design("beer_mug", "B", "stein with a hinged lid")
def _():
    body = poly([(-0.28, -0.24), (0.14, -0.24), (0.18, 0.46), (-0.32, 0.46)], 0.04)
    lid = U(ell(-0.07, -0.28, 0.24, 0.07), circ(-0.07, -0.36, 0.05))
    thumb = U(line([(0.12, -0.3), (0.22, -0.44)], 0.05), circ(0.23, -0.45, 0.04))
    bands = U(cut([(-0.4, -0.12), (0.2, -0.12)]), cut([(-0.4, 0.34), (0.2, 0.34)]))
    return finish(U(body, lid, thumb, _handle(0.12, -0.18, 0.32)), U(bands, cut([(-0.32, -0.25), (0.15, -0.25)], 0.022)))

@design("beer_mug", "C", "glass mug with bubbles")
def _():
    body = rect(-0.32, -0.3, 0.16, 0.46, 0.06)
    foam = scallops(-0.32, 0.16, -0.32, 0.07, 4)
    bub = U(circ(-0.18, 0.1, 0.03), circ(-0.06, 0.26, 0.024), circ(-0.2, 0.32, 0.02), circ(0.0, 0.0, 0.02))
    return finish(U(body, foam, _handle(0.14, -0.2, 0.34, 0.18)), U(bub, cut([(-0.33, -0.22), (0.17, -0.22)]), cut([(-0.33, 0.38), (0.17, 0.38)])))

def _bottle(shoulder=-0.1, neck=0.07, body=0.17, top=-0.48):
    return poly([(-neck, top + 0.04), (neck, top + 0.04), (neck, shoulder - 0.12), (body, shoulder + 0.02), (body, 0.48), (-body, 0.48), (-body, shoulder + 0.02), (-neck, shoulder - 0.12)], 0.03)

@design("bottle", "A", "longneck with a label")
def _():
    b = U(_bottle(), rect(-0.085, -0.5, 0.085, -0.43, 0.015))
    return finish(b, U(rect(-0.2, 0.06, 0.2, 0.3, 0.02).difference(rect(-0.13, 0.1, 0.13, 0.26, 0.02)), cut([(-0.1, -0.42), (0.1, -0.42)])))

@design("bottle", "B", "stubby bottle, fat and short")
def _():
    b = U(poly([(-0.08, -0.4), (0.08, -0.4), (0.1, -0.22), (0.24, -0.08), (0.24, 0.46), (-0.24, 0.46), (-0.24, -0.08), (-0.1, -0.22)], 0.05), rect(-0.1, -0.48, 0.1, -0.4, 0.02))
    return finish(b, U(cut([(-0.3, 0.06), (0.3, 0.06)]), cut([(-0.3, 0.3), (0.3, 0.3)]), cut([(-0.15, -0.02), (-0.15, 0.4)], 0.025)))

@design("bottle", "C", "swing-top bottle")
def _():
    b = _bottle(-0.06, 0.075, 0.18, -0.4)
    cap = rect(-0.09, -0.48, 0.09, -0.4, 0.03)
    wire = U(line([(-0.1, -0.44), (-0.12, -0.3)], 0.022), line([(0.1, -0.44), (0.12, -0.3)], 0.022), line([(0.12, -0.3), (0.2, -0.36)], 0.03))
    return finish(U(b, cap, wire), U(cut([(-0.2, 0.18), (0.2, 0.18)]), cut([(-0.11, -0.4), (0.11, -0.4)], 0.02)))

def _can(w=0.22, top=-0.46, bot=0.46):
    return poly([(-w + 0.04, top), (w - 0.04, top), (w, top + 0.06), (w, bot - 0.05), (w - 0.04, bot), (-w + 0.04, bot), (-w, bot - 0.05), (-w, top + 0.06)], 0.02)

@design("can", "A", "tallboy with rim lines")
def _():
    c = _can()
    return finish(c, U(cut([(-0.3, -0.36), (0.3, -0.36)]), cut([(-0.3, 0.37), (0.3, 0.37)]), rect(-0.14, -0.2, 0.14, 0.22, 0.03).difference(rect(-0.09, -0.15, 0.09, 0.17, 0.02))))

@design("can", "B", "tilted can showing the pull tab")
def _():
    c = U(_can(0.22, -0.36, 0.46), ell(0, -0.36, 0.22, 0.08))
    tab = U(ell(0.04, -0.37, 0.07, 0.03))
    return finish(c, U(cut(arc_pts(0, -0.36, 0.17, 180, 360, 30) + [(0.17, -0.36)], 0.02), tab.difference(ell(0.04, -0.37, 0.035, 0.012)), cut([(-0.3, -0.24), (0.3, -0.24)])))

@design("can", "C", "crowler, wide and short, with bubbles")
def _():
    c = _can(0.3, -0.42, 0.46)
    bub = U(circ(-0.1, 0.0, 0.035), circ(0.08, 0.14, 0.03), circ(-0.02, 0.26, 0.04), circ(0.12, -0.08, 0.022))
    return finish(c, U(cut([(-0.4, -0.31), (0.4, -0.31)]), cut([(-0.4, 0.36), (0.4, 0.36)]), bub))


# ── taps ─────────────────────────────────────────────────────────────────────
def _faucet(x, y):
    """A faucet with its tap handle above, spout below, at the tower at (x, y)."""
    return U(rect(x - 0.04, y - 0.03, x + 0.04, y + 0.03, 0.01), rect(x - 0.025, y, x + 0.025, y + 0.11, 0.012), rect(x - 0.035, y - 0.24, x + 0.035, y - 0.03, 0.03), circ(x, y - 0.25, 0.04))

@design("tap_fountain", "A", "T-tower with two taps and a drip tray")
def _():
    tower = U(rect(-0.34, -0.1, 0.34, 0.0, 0.03), rect(-0.06, 0.0, 0.06, 0.42, 0.015))
    taps = U(_faucet(-0.22, 0.03), _faucet(0.22, 0.03))
    tray = rect(-0.4, 0.4, 0.4, 0.47, 0.02)
    return finish(U(tower, taps, tray), U(cut([(-0.42, 0.42), (0.42, 0.42)], 0.02), circ(0, -0.05, 0.02)))

@design("tap_fountain", "B", "single pillar tap with a big handle")
def _():
    pillar = U(rect(-0.1, -0.1, 0.1, 0.4, 0.04), ell(0, -0.1, 0.1, 0.06))
    spout = U(rect(0.08, -0.04, 0.24, 0.02, 0.015), rect(0.2, 0.0, 0.25, 0.13, 0.015))
    handle = U(rect(0.0, -0.48, 0.1, -0.12, 0.04), rect(-0.02, -0.5, 0.12, -0.42, 0.03))
    base = rect(-0.24, 0.38, 0.24, 0.46, 0.03)
    return finish(U(pillar, spout, handle, base), U(cut([(-0.11, 0.1), (0.11, 0.1)]), cut([(0.0, -0.28), (0.1, -0.28)], 0.02)))

@design("tap_fountain", "C", "gooseneck arch with three handles")
def _():
    arch = line([(-0.36, 0.46)] + arc_pts(0, 0.1, 0.36, 180, 360, 30) + [(0.36, 0.46)], 0.08)
    taps = U(*[_faucet(x, -0.12 + abs(x) * 0.6) for x in (-0.2, 0.0, 0.2)])
    base = rect(-0.46, 0.42, 0.46, 0.48, 0.02)
    return finish(U(arch, taps, base))

@design("side_pull_tap", "A", "side-pull faucet with lever")
def _():
    body = U(rect(-0.3, -0.08, 0.12, 0.08, 0.06), rect(0.06, 0.0, 0.16, 0.32, 0.04), ell(0.11, 0.32, 0.06, 0.04))
    lever = U(line([(0.0, 0.0), (0.18, -0.4)], 0.07), circ(0.19, -0.42, 0.06))
    wall = rect(-0.42, -0.18, -0.3, 0.18, 0.03)
    return finish(U(body, lever, wall), U(cut([(-0.2, -0.1), (-0.2, 0.1)], 0.02), circ(0.0, 0.0, 0.025)))

@design("side_pull_tap", "B", "chrome font with a side lever")
def _():
    font = U(rect(-0.12, -0.3, 0.1, 0.4, 0.05), ell(-0.01, -0.3, 0.11, 0.05))
    spout = U(line([(0.06, -0.12), (0.3, -0.12), (0.3, 0.06)], 0.06))
    lever = U(line([(-0.12, -0.18), (-0.36, -0.4)], 0.06), circ(-0.37, -0.42, 0.055))
    base = rect(-0.24, 0.38, 0.22, 0.47, 0.03)
    return finish(U(font, spout, lever, base), U(cut([(-0.13, 0.15), (0.11, 0.15)]), cut([(-0.13, 0.22), (0.11, 0.22)])))

@design("side_pull_tap", "C", "lever tap with a little hop knob")
def _():
    body = U(rect(-0.26, -0.06, 0.18, 0.08, 0.06), rect(0.1, 0.0, 0.2, 0.34, 0.04))
    lever = U(line([(0.12, 0.0), (0.02, -0.34)], 0.06))
    knob = _cone(0.0, -0.4, 0.16, 0.18, 3)
    return finish(U(body, lever, knob), U(cut([(-0.27, 0.01), (0.1, 0.01)], 0.02)))


# ── opener and cap ───────────────────────────────────────────────────────────
@design("bottle_opener", "A", "church key")
def _():
    g = rect(-0.12, -0.48, 0.12, 0.48, 0.12)
    mouth = U(rect(-0.07, -0.4, 0.07, -0.22, 0.05), rect(-0.12, -0.42, -0.02, -0.33, 0.02))
    hang = circ(0, 0.36, 0.05)
    return finish(g, U(mouth, hang, cut([(-0.06, -0.05), (0.06, -0.05)])))

@design("bottle_opener", "B", "wall-mount opener with a cap catcher")
def _():
    plate = rect(-0.26, -0.48, 0.26, 0.16, 0.08)
    lip = U(rect(-0.16, -0.06, 0.16, 0.04, 0.02))
    catcher = poly([(-0.22, 0.2), (0.22, 0.2), (0.18, 0.48), (-0.18, 0.48)], 0.04)
    return finish(U(plate, lip, catcher), U(rect(-0.12, -0.2, 0.12, -0.08, 0.03), circ(-0.17, -0.38, 0.025), circ(0.17, -0.38, 0.025), cut([(-0.2, 0.3), (0.2, 0.3)])))

@design("bottle_opener", "C", "opener with a hop-shaped handle")
def _():
    head = rect(-0.16, -0.48, 0.16, -0.12, 0.1)
    neck = rect(-0.06, -0.14, 0.06, 0.1, 0.02)
    hop, sc = _cone(0, 0.27, 0.38, 0.46, 4, scales=True)
    return finish(U(head, neck, hop), U(rect(-0.09, -0.4, 0.09, -0.24, 0.06), sc))

def _crown(r=0.46, teeth=21, depth=0.05):
    pts = []
    for i in range(teeth * 2):
        a = 2 * math.pi * i / (teeth * 2)
        rr = r if i % 2 == 0 else r - depth
        pts.append((rr * math.cos(a), rr * math.sin(a)))
    return poly(pts, 0.012)

@design("bottle_cap", "A", "crown cap with crimp teeth")
def _():
    return finish(_crown(), U(cut(arc_pts(0, 0, 0.33, 0, 360, 64)), cut(arc_pts(0, 0, 0.24, 0, 360, 64), 0.02)))

@design("bottle_cap", "B", "cap from the side, crimped skirt")
def _():
    top = rect(-0.4, -0.2, 0.4, -0.06, 0.05)
    skirt = U(*[poly([(x - 0.06, -0.08), (x + 0.06, -0.08), (x + 0.05, 0.2), (x - 0.05, 0.2)], 0.02) for x in [i * 0.13 - 0.39 for i in range(7)]])
    return finish(U(top, skirt))

@design("bottle_cap", "C", "crown cap with a hop stamped in")
def _():
    hop, sc = _cone(0, 0.03, 0.34, 0.44, 4, scales=True)
    return finish(_crown(), U(cut(arc_pts(0, 0, 0.38, 0, 360, 64), 0.022), hop.difference(sc.buffer(0.012))))


ORDER = ["mash_paddle", "hop", "hop_long", "barley", "pint", "pint_glass", "barrel", "cask", "fermentor_vertical",
         "fermentor_horizontal", "brewhouse", "tri_clamp", "beer_mug", "bottle", "can", "tap_fountain",
         "side_pull_tap", "bottle_opener", "bottle_cap"]
NAMES = {"mash_paddle": "Mash paddle", "hop": "Hop", "hop_long": "Hop (long)", "barley": "Barley", "pint": "Pint",
         "pint_glass": "Pint glass", "barrel": "Barrel", "cask": "Cask", "fermentor_vertical": "Fermenter (upright)",
         "fermentor_horizontal": "Fermenter (lying)", "brewhouse": "Brewhouse", "tri_clamp": "Tri-clamp",
         "beer_mug": "Beer mug", "bottle": "Bottle", "can": "Can", "tap_fountain": "Tap tower",
         "side_pull_tap": "Side-pull tap", "bottle_opener": "Bottle opener", "bottle_cap": "Bottle cap"}


def build():
    out = {}
    for k in ORDER:
        out[k] = {}
        for letter in "ABC":
            f, note = D[k][letter]
            out[k][letter] = (f(), note)
    return out
