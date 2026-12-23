# livery_farm.py — FARM and CREST livery symbols, three designs each.
from vk import *
from livery_brew import design, D
from livery_symbols import _water

def _gambrel(x0, x1, base, wall, roof):
    w = x1 - x0; cx = (x0 + x1) / 2
    return poly([(x0, base), (x0, base - wall), (x0 + w * 0.12, base - wall - roof * 0.6), (cx, base - wall - roof), (x1 - w * 0.12, base - wall - roof * 0.6), (x1, base - wall), (x1, base)], 0.02)

def _xdoor(cx, base, w, h):
    d = rect(cx - w / 2, base - h, cx + w / 2, base, 0.01)
    inner = d.buffer(-0.025)
    x = U(line([(cx - w / 2, base - h), (cx + w / 2, base)], 0.03), line([(cx + w / 2, base - h), (cx - w / 2, base)], 0.03), line([(cx, base - h), (cx, base)], 0.03))
    return inner.difference(x)

@design("barn", "A", "gambrel barn with X doors")
def _():
    b = _gambrel(-0.42, 0.42, 0.44, 0.38, 0.4)
    loft = rect(-0.07, -0.2, 0.07, -0.08, 0.01)
    return finish(b, U(_xdoor(0, 0.44, 0.34, 0.32), loft, cut([(-0.5, 0.06), (0.5, 0.06)], 0.025)))

@design("barn", "B", "barn and a silo")
def _():
    b = _gambrel(-0.5, 0.18, 0.44, 0.32, 0.34)
    silo = U(rect(0.22, -0.3, 0.46, 0.44, 0.02), ell(0.34, -0.3, 0.12, 0.12))
    bands = U(*[cut([(0.2, y), (0.5, y)], 0.022) for y in (-0.12, 0.06, 0.24)])
    return finish(U(b, silo), U(_xdoor(-0.16, 0.44, 0.28, 0.26), bands, cut([(0.2, -0.3), (0.2, 0.44)], 0.03)))

@design("barn", "C", "barn with a weathervane and hayloft")
def _():
    b = _gambrel(-0.42, 0.42, 0.46, 0.32, 0.36)
    vane = U(line([(0, -0.22), (0, -0.46)], 0.025), poly([(-0.14, -0.4), (0.08, -0.4), (0.14, -0.38), (0.08, -0.36), (-0.14, -0.36)], 0.005), circ(0, -0.33, 0.025))
    loft = U(rect(-0.1, -0.12, 0.1, 0.04, 0.02))
    hay = cut([(-0.06, -0.02), (0.06, -0.06)], 0.02)
    return finish(U(b, vane), U(_xdoor(0, 0.46, 0.3, 0.28), loft.difference(hay), circ(-0.28, 0.06, 0.04), circ(0.28, 0.06, 0.04)))

@design("field", "A", "crop rows under the sun")
def _():
    sun = circ(0.28, -0.3, 0.13)
    ground = poly([(-0.5, -0.06), (0.5, -0.06), (0.5, 0.46), (-0.5, 0.46)], 0.02)
    rows = U(*[cut([(x * 0.18, -0.06), (x, 0.48)], 0.035) for x in (-0.6, -0.36, -0.12, 0.12, 0.36, 0.6)])
    return finish(U(sun, ground), rows)

@design("field", "B", "rolling field with a fence")
def _():
    hill1 = ell(-0.18, 0.5, 0.5, 0.46).intersection(rect(-0.6, -0.5, 0.6, 0.46, 0))
    hill2 = ell(0.3, 0.6, 0.46, 0.46).intersection(rect(-0.6, -0.5, 0.6, 0.46, 0))
    fence = U(*[rect(x - 0.022, -0.02, x + 0.022, 0.22, 0.01) for x in (-0.44, -0.24, -0.04, 0.16, 0.36)], rect(-0.48, 0.04, 0.42, 0.07, 0.01), rect(-0.48, 0.13, 0.42, 0.16, 0.01))
    hills = U(hill1, hill2.difference(hill1.buffer(0.03)))
    return finish(U(hills.difference(fence.buffer(0.03)), fence))

@design("field", "C", "hop yard, bines up the strings")
def _():
    poles = U(*[rect(x - 0.025, -0.44, x + 0.025, 0.46, 0.01) for x in (-0.4, 0.0, 0.4)])
    wire = rect(-0.46, -0.44, 0.46, -0.4, 0.01)
    bines = U(*[line([(x + 0.04 * math.sin(i / 10 * math.pi * 4), -0.4 + 0.84 * i / 20) for i in range(21)], 0.05) for x in (-0.2, 0.2)])
    leaves = U(*[ell(x + s * 0.06, y, 0.05, 0.03, s * 30) for x in (-0.2, 0.2) for y, s in ((-0.24, 1), (-0.04, -1), (0.16, 1), (0.34, -1))])
    ground = rect(-0.5, 0.42, 0.5, 0.48, 0.02)
    return finish(U(poles, wire, bines, leaves, ground))

@design("road", "A", "road running off into the distance")
def _():
    road = poly([(-0.46, 0.46), (0.46, 0.46), (0.06, -0.24), (-0.06, -0.24)], 0.0)
    dashes = U(*[poly([(-w, y), (w, y), (w * 0.8, y - h), (-w * 0.8, y - h)]) for y, w, h in ((0.42, 0.03, 0.12), (0.18, 0.022, 0.08), (0.0, 0.015, 0.05), (-0.13, 0.01, 0.03))])
    ground = rect(-0.5, -0.28, 0.5, -0.22, 0.02)
    sun = circ(0.0, -0.3, 0.18).intersection(rect(-0.3, -0.6, 0.3, -0.31, 0))
    return finish(U(road, ground, sun), U(dashes, cut([(-0.5, -0.29), (0.5, -0.29)], 0.0)))

@design("road", "B", "winding country road")
def _():
    road = line(smooth([(-0.1, 0.5), (0.3, 0.26), (-0.2, 0.02), (0.14, -0.2), (0.0, -0.36)], 10, False), 0.18)
    dash = U(*[c for c in [line(smooth([(-0.1, 0.5), (0.3, 0.26), (-0.2, 0.02), (0.14, -0.2), (0.0, -0.36)], 10, False), 0.025)]])
    gaps = U(*[circ(x, y, 0.03) for x, y in [(0.12, 0.38), (0.05, 0.13), (-0.04, -0.09), (0.06, -0.28)]])
    return finish(road, dash.difference(gaps))

@design("road", "C", "road sign on a post")
def _():
    sign = poly([(0, -0.48), (0.3, -0.18), (0, 0.12), (-0.3, -0.18)], 0.04)
    post = rect(-0.04, 0.08, 0.04, 0.48, 0.01)
    arrow = U(line([(-0.08, -0.08), (-0.08, -0.22), (0.1, -0.22)], 0.05), poly([(0.08, -0.3), (0.18, -0.22), (0.08, -0.14)], 0.01))
    return finish(U(sign, post), U(arrow, sign.boundary.buffer(0.012).intersection(sign.buffer(-0.04)).buffer(0)))

@design("river", "A", "river winding through its banks")
def _():
    land = rect(-0.48, -0.48, 0.48, 0.48, 0.08)
    river = line(smooth([(-0.1, -0.5), (0.18, -0.22), (-0.16, 0.06), (0.14, 0.3), (0.0, 0.5)], 10, False), 0.2)
    ripples = U(*[cut([(x - 0.05, y), (x + 0.05, y)], 0.02) for x, y in [(0.12, -0.24), (-0.1, 0.04), (0.1, 0.28)]])
    return finish(land.difference(river), ripples.intersection(land))

@design("river", "B", "river with pines on the bank")
def _():
    water = U(_water(0.18, 1.0, 0.025, 3, 0.07), _water(0.32, 0.9, 0.02, 3, 0.06), _water(0.44, 0.8, 0.02, 3, 0.05))
    pines = U(*[poly([(x, -0.42 + o), (x + 0.11, -0.02 + o), (x - 0.11, -0.02 + o)], 0.02) for x, o in ((-0.3, 0.06), (-0.1, -0.02), (0.14, 0.04), (0.34, 0.0))])
    trunks = U(*[rect(x - 0.02, -0.04 + o, x + 0.02, 0.06, 0.005) for x, o in ((-0.3, 0.06), (-0.1, -0.02), (0.14, 0.04), (0.34, 0.0))])
    return finish(U(water, pines, trunks))

@design("river", "C", "river falling over a little waterfall")
def _():
    rock = poly([(-0.5, -0.1), (-0.12, -0.1), (-0.06, 0.12), (-0.5, 0.12)], 0.03)
    rock2 = poly([(0.12, -0.1), (0.5, -0.1), (0.5, 0.12), (0.06, 0.12)], 0.03)
    top = _water(-0.3, 0.9, 0.02, 3, 0.06)
    fall = U(*[line([(x, -0.2), (x, 0.24)], 0.04) for x in (-0.06, 0.0, 0.06)])
    pool = U(_water(0.32, 1.0, 0.025, 4, 0.06), _water(0.44, 0.8, 0.02, 3, 0.05))
    return finish(U(rock, rock2, top, fall, pool))

# ── crest ────────────────────────────────────────────────────────────────────
def _heater():
    return poly(smooth([(-0.4, -0.46), (0.4, -0.46), (0.4, 0.0), (0.24, 0.3), (0.0, 0.48), (-0.24, 0.3), (-0.4, 0.0)], 6), 0.0).buffer(0)

@design("shield", "A", "heater shield with a chevron")
def _():
    s = rect(-0.4, -0.46, 0.4, 0.0, 0.03).union(poly([(-0.4, -0.02), (0.4, -0.02), (0.36, 0.14), (0.22, 0.32), (0.0, 0.48), (-0.22, 0.32), (-0.36, 0.14)], 0.04))
    chev = line([(-0.4, 0.2), (0.0, -0.12), (0.4, 0.2)], 0.12)
    rim = s.boundary.buffer(0.012).intersection(s.buffer(-0.05)).buffer(0)
    return finish(s, U(chev.buffer(0.02).difference(chev), s.buffer(-0.04).boundary.buffer(0.012)))

@design("shield", "B", "quartered shield")
def _():
    s = rect(-0.4, -0.46, 0.4, 0.0, 0.03).union(poly([(-0.4, -0.02), (0.4, -0.02), (0.36, 0.14), (0.22, 0.32), (0.0, 0.48), (-0.22, 0.32), (-0.36, 0.14)], 0.04))
    cross = U(cut([(0, -0.5), (0, 0.5)], 0.035), cut([(-0.5, -0.06), (0.5, -0.06)], 0.035))
    q = U(rect(-0.4, -0.46, 0.0, -0.06, 0), rect(0.0, -0.06, 0.4, 0.5, 0)).intersection(s.buffer(-0.07))
    return finish(s, U(cross, q.difference(q.buffer(-0.03))))

@design("shield", "C", "round-bottom shield with a border")
def _():
    s = U(rect(-0.4, -0.46, 0.4, 0.06, 0.03), circ(0, 0.06, 0.4).intersection(rect(-0.5, 0.06, 0.5, 0.5, 0)))
    return finish(s, s.buffer(-0.06).boundary.buffer(0.014))

@design("lion", "A", "lion head with a big mane")
def _():
    mane = U(*[circ(0.33 * math.cos(math.radians(a)), 0.02 + 0.33 * math.sin(math.radians(a)), 0.13) for a in range(0, 360, 30)], circ(0, 0.02, 0.36))
    face = blob([(0, -0.2), (0.14, -0.18), (0.22, -0.04), (0.2, 0.12), (0.12, 0.26), (0, 0.3), (-0.12, 0.26), (-0.2, 0.12), (-0.22, -0.04), (-0.14, -0.18)], 8)
    ears = U(circ(-0.16, -0.2, 0.06), circ(0.16, -0.2, 0.06))
    eyes = U(ell(-0.09, -0.02, 0.035, 0.025, 10), ell(0.09, -0.02, 0.035, 0.025, -10))
    nose = poly([(-0.06, 0.08), (0.06, 0.08), (0.0, 0.14)], 0.01)
    mouth = cut(smooth([(-0.08, 0.2), (-0.03, 0.23), (0.0, 0.15), (0.03, 0.23), (0.08, 0.2)], 4, False), 0.02)
    sep = U(face, ears).boundary.buffer(GAP / 2)
    return finish(U(mane, face, ears), U(sep.intersection(mane), eyes, nose, mouth))

@design("lion", "B", "lion sitting tall, side on")
def _():
    body = blob([(-0.08, -0.02), (0.08, 0.02), (0.2, 0.16), (0.26, 0.36), (0.22, 0.46), (-0.16, 0.46), (-0.18, 0.36), (-0.12, 0.18)], 8)
    mane = U(*[circ(-0.06 + 0.2 * math.cos(math.radians(a)), -0.16 + 0.22 * math.sin(math.radians(a)), 0.09) for a in range(-60, 250, 28)], circ(-0.06, -0.16, 0.2))
    head = poly(smooth([(-0.46, -0.14), (-0.44, -0.24), (-0.34, -0.3), (-0.2, -0.32), (-0.12, -0.24), (-0.12, -0.08), (-0.2, -0.02), (-0.3, -0.04), (-0.42, -0.06)], 5))
    ear = circ(-0.16, -0.3, 0.045)
    tail = U(line(smooth([(0.22, 0.42), (0.38, 0.44), (0.46, 0.32), (0.46, 0.18)], 6, False), 0.04), circ(0.46, 0.15, 0.05))
    sep = U(head, ear).boundary.buffer(GAP / 2).intersection(mane)
    legs = U(cut([(0.0, 0.2), (-0.02, 0.44)], 0.024), cut([(0.06, 0.46), (0.18, 0.42)], 0.022))
    face = U(circ(-0.28, -0.2, 0.02), ell(-0.45, -0.14, 0.025, 0.02), cut([(-0.44, -0.08), (-0.34, -0.08)], 0.018))
    return finish(U(body, mane, head, ear, tail), U(sep, legs, face))

@design("lion", "C", "lion head inside a shield")
def _():
    s = rect(-0.4, -0.46, 0.4, 0.0, 0.03).union(poly([(-0.4, -0.02), (0.4, -0.02), (0.36, 0.14), (0.22, 0.32), (0.0, 0.48), (-0.22, 0.32), (-0.36, 0.14)], 0.04))
    lion = scale(D["lion"]["A"][0](), 0.62)
    lion = move(lion, 0, -0.03)
    return finish(s.difference(lion.buffer(0.03)).union(lion), s.buffer(-0.04).boundary.buffer(0.012).difference(lion.buffer(0.03)))

FARM_ORDER = ["barn", "field", "road", "river", "shield", "lion"]
FARM_NAMES = {"barn": "Barn", "field": "Field", "road": "Road", "river": "River", "shield": "Shield", "lion": "Lion"}

FARM_FINAL = [
    ("barn", "Barn", "barn", "A"), ("barn_silo", "Barn and silo", "barn", "B"),
    ("field", "Field", "field", "A"), ("field_fence", "Field and fence", "field", "B"),
    ("ufo", "UFO", "road", "A"), ("road", "Winding road", "road", "B"), ("road_sign", "Road sign", "road", "C"),
    ("river", "River", "river", "A"), ("river_pines", "River and pines", "river", "B"),
    ("shield", "Shield", "shield", "A"), ("shield_quartered", "Quartered shield", "shield", "B"), ("shield_round", "Round shield", "shield", "C"),
    ("lion", "Lion", "lion", "A"), ("lion_shield", "Lion shield", "lion", "C"),
]
