# livery_framing.py — FRAMING & CAN DESIGN livery symbols. Irregular ones get three
# designs; plain patterns (bold stripes, checker band, sunburst, colour block, circle slash) get one.
import random
from vk import *
from livery_brew import design, D, _leaf
from livery_farm import _heater
from livery_brew import _ear

def _shield_shape():
    return rect(-0.4, -0.46, 0.4, 0.0, 0.03).union(poly([(-0.4, -0.02), (0.4, -0.02), (0.36, 0.14), (0.22, 0.32), (0.0, 0.48), (-0.22, 0.32), (-0.36, 0.14)], 0.04))

def _scroll(y, w=1.0, h=0.14, curl=True):
    band = rect(-0.36 * w, y - h / 2, 0.36 * w, y + h / 2, 0.02)
    ends = U(poly([(-0.36 * w, y - h / 2 + 0.04), (-0.5 * w, y - h / 2 + 0.04), (-0.44 * w, y + 0.04), (-0.5 * w, y + h / 2 + 0.04), (-0.36 * w, y + h / 2 + 0.04)], 0.01),
             poly([(0.36 * w, y - h / 2 + 0.04), (0.5 * w, y - h / 2 + 0.04), (0.44 * w, y + 0.04), (0.5 * w, y + h / 2 + 0.04), (0.36 * w, y + h / 2 + 0.04)], 0.01))
    folds = U(cut([(-0.36 * w, y - h / 2), (-0.36 * w, y + h / 2 + 0.04)], 0.022), cut([(0.36 * w, y - h / 2), (0.36 * w, y + h / 2 + 0.04)], 0.022))
    return U(band, ends), folds

# ── crest ────────────────────────────────────────────────────────────────────
@design("crest", "A", "shield on a scroll with laurels")
def _():
    s = scale(_shield_shape(), 0.62, 0.62)
    s = move(s, 0, -0.1)
    laurel = U(*[ell(sx * (0.3 + 0.05 * math.sin(i)), -0.26 + i * 0.1, 0.06, 0.035, sx * (50 - i * 12)) for sx in (-1, 1) for i in range(6)])
    sc, folds = _scroll(0.34, 1.0, 0.13)
    return finish(U(s, laurel.difference(s.buffer(0.03)), sc.difference(s.buffer(0.03))), U(folds, s.buffer(-0.04).boundary.buffer(0.012)))

@design("crest", "B", "crowned crest")
def _():
    s = move(scale(_shield_shape(), 0.7, 0.66), 0, 0.12)
    crown = poly([(-0.26, -0.24), (-0.3, -0.46), (-0.15, -0.34), (0, -0.5), (0.15, -0.34), (0.3, -0.46), (0.26, -0.24)], 0.02)
    jewels = U(circ(-0.13, -0.3, 0.025), circ(0, -0.32, 0.03), circ(0.13, -0.3, 0.025))
    return finish(U(s, crown), U(jewels, cut([(-0.3, -0.21), (0.3, -0.21)], 0.025), s.buffer(-0.045).boundary.buffer(0.012), cut([(0, -0.1), (0, 0.4)], 0.022)))

@design("crest", "C", "round seal with a rope border")
def _():
    seal = circ(0, 0, 0.48)
    rope = U(*[cut([(0.43 * math.cos(math.radians(a)), 0.43 * math.sin(math.radians(a))), (0.38 * math.cos(math.radians(a + 8)), 0.38 * math.sin(math.radians(a + 8)))], 0.022) for a in range(0, 360, 12)])
    ring = cut(arc_pts(0, 0, 0.35, 0, 360, 64), 0.022)
    from livery_symbols import _star
    stars = U(_star(0, -0.04, 0.16), _star(-0.2, 0.12, 0.06), _star(0.2, 0.12, 0.06))
    return finish(seal, U(rope, ring, stars))

# ── ribbon ───────────────────────────────────────────────────────────────────
@design("ribbon", "A", "prize rosette with two tails")
def _():
    rosette = U(*[circ(0.24 * math.cos(math.radians(a)), -0.14 + 0.24 * math.sin(math.radians(a)), 0.09) for a in range(0, 360, 30)], circ(0, -0.14, 0.26))
    tails = U(poly([(-0.16, 0.02), (-0.02, 0.06), (-0.12, 0.5), (-0.2, 0.4), (-0.28, 0.46)], 0.01), poly([(0.16, 0.02), (0.02, 0.06), (0.12, 0.5), (0.2, 0.4), (0.28, 0.46)], 0.01))
    return finish(U(tails.difference(rosette.buffer(0.03)), rosette), U(cut(arc_pts(0, -0.14, 0.17, 0, 360, 48), 0.022), circ(0, -0.14, 0.06)))

@design("ribbon", "B", "ribbon tied in a bow")
def _():
    loops = U(blob([(0, 0), (-0.2, -0.24), (-0.42, -0.2), (-0.44, 0.02), (-0.2, 0.06)], 8), blob([(0, 0), (0.2, -0.24), (0.42, -0.2), (0.44, 0.02), (0.2, 0.06)], 8))
    knot = rect(-0.07, -0.08, 0.07, 0.08, 0.04)
    tails = U(poly([(-0.04, 0.04), (-0.24, 0.46), (-0.14, 0.4), (-0.08, 0.48), (0.02, 0.06)], 0.01), poly([(0.04, 0.04), (0.24, 0.46), (0.14, 0.4), (0.08, 0.48), (-0.02, 0.06)], 0.01))
    inner = U(blob([(-0.12, -0.04), (-0.24, -0.14), (-0.34, -0.12), (-0.34, -0.02), (-0.2, 0.0)], 6), blob([(0.12, -0.04), (0.24, -0.14), (0.34, -0.12), (0.34, -0.02), (0.2, 0.0)], 6))
    return finish(U(loops, tails, knot), U(inner, knot.boundary.buffer(GAP / 2)))

@design("ribbon", "C", "waving ribbon with notched ends")
def _():
    top = [(-0.42 + i / 20 * 0.84, -0.08 + 0.08 * math.sin(i / 20 * math.pi * 2)) for i in range(21)]
    band = poly(top + [(x, y + 0.18) for x, y in reversed(top)], 0.01)
    ends = U(poly([(-0.42, -0.08), (-0.5, -0.06), (-0.44, 0.02), (-0.5, 0.1), (-0.42, 0.1)]), poly([(0.42, -0.08), (0.5, -0.06), (0.44, 0.02), (0.5, 0.1), (0.42, 0.1)]))
    return finish(U(band, ends))

# ── banner ───────────────────────────────────────────────────────────────────
@design("banner", "A", "scroll with curled ends")
def _():
    band = rect(-0.34, -0.12, 0.34, 0.12, 0.02)
    curls = U(line(arc_pts(-0.36, 0.0, 0.1, 270, 90 + 360, 24)[:18], 0.08), line(arc_pts(0.36, 0.0, 0.1, -90, -450, 24)[:18], 0.08))
    lc = U(circ(-0.38, 0.06, 0.06), circ(0.38, 0.06, 0.06))
    return finish(U(band, lc, rect(-0.42, -0.12, -0.32, 0.12, 0.06), rect(0.32, -0.12, 0.42, 0.12, 0.06)), U(circ(-0.38, 0.06, 0.025), circ(0.38, 0.06, 0.025), cut([(-0.32, -0.14), (-0.32, 0.14)], 0.022), cut([(0.32, -0.14), (0.32, 0.14)], 0.022)))

@design("banner", "B", "straight banner, ends folded back")
def _():
    g, folds = _scroll(0.0, 1.0, 0.22)
    return finish(g, folds)

@design("banner", "C", "hanging banner with a notched bottom")
def _():
    bar = rect(-0.36, -0.48, 0.36, -0.42, 0.03)
    cloth = poly([(-0.28, -0.42), (0.28, -0.42), (0.28, 0.48), (0.0, 0.3), (-0.28, 0.48)], 0.02)
    cord = line([(-0.3, -0.45), (0.0, -0.58), (0.3, -0.45)], 0.025)
    return finish(U(bar, cloth, cord), U(cloth.buffer(-0.05).boundary.buffer(0.012), cut([(-0.4, -0.42), (0.4, -0.42)], 0.02)))

# ── wheat, hop vines, oak ────────────────────────────────────────────────────
def _stalk(cx, top, ang, n=6):
    e = U(_ear(cx, top, n, 0.07, 0.09, awns=False), line([(cx, top + n * 0.065), (cx, top + n * 0.065 + 0.34)], 0.03))
    return rot(e, ang, (cx, top + n * 0.065 + 0.34))

@design("wheat_stalks", "A", "two stalks leaning out, like a wreath's sides")
def _():
    return finish(U(_stalk(-0.12, -0.38, -22), _stalk(0.12, -0.38, 22)))

@design("wheat_stalks", "B", "a bundle of three tied together")
def _():
    g = U(_stalk(0, -0.46, 0), _stalk(-0.06, -0.36, -18), _stalk(0.06, -0.36, 18))
    tie = rect(-0.1, 0.16, 0.1, 0.22, 0.02)
    return finish(U(g.difference(tie.buffer(0.025)), tie))

@design("wheat_stalks", "C", "wheat wreath, half round")
def _():
    out = []
    for side in (-1, 1):
        for i in range(6):
            a = math.radians(200 - i * 26) if side < 0 else math.radians(-20 + i * 26)
            a = math.radians(90 + side * (30 + i * 24))
            x, y = 0.38 * math.cos(a), 0.1 + 0.38 * math.sin(a)
            out.append(ell(x, y, 0.07, 0.04, math.degrees(a) + 90 * side))
    stems = U(line(arc_pts(0, 0.1, 0.34, 100, 250, 20), 0.025), line(arc_pts(0, 0.1, 0.34, 80, -70, 20), 0.025))
    return finish(U(*out, stems))

def _vine(pts, leaf_every=2):
    stem = line(smooth(pts, 8, False), 0.03)
    path = smooth(pts, 8, False)
    leaves, veins, cones = [], [], []
    for i in range(4, len(path) - 2, 7):
        (x0, y0), (x1, y1) = path[i - 1], path[i + 1]
        ang = math.degrees(math.atan2(y1 - y0, x1 - x0))
        side = 1 if (i // 7) % 2 else -1
        l, v = _leaf(path[i][0], path[i][1], 0.2, ang + 90 + side * 60)
        leaves.append(l); veins.append(v)
    return stem, U(*leaves), U(*veins)

@design("hop_vines", "A", "an arch of vine with leaves and cones")
def _():
    from livery_r2 import existing, fit_into
    stem, leaves, veins = _vine(arc_pts(0, 0.3, 0.44, 190, 350, 8))
    cones = U(fit_into(existing("hop"), -0.46, 0.06, -0.26, 0.34), fit_into(existing("hop"), 0.26, 0.06, 0.46, 0.34))
    return finish(U(stem, leaves, cones), veins)

@design("hop_vines", "B", "a corner of curling vine")
def _():
    stem, leaves, veins = _vine([(-0.48, 0.48), (-0.4, 0.0), (-0.3, -0.3), (0.0, -0.42), (0.48, -0.46)])
    curls = U(line(arc_pts(0.2, -0.32, 0.06, 0, 300, 20), 0.022), line(arc_pts(-0.28, 0.16, 0.06, 180, 480, 20), 0.022))
    return finish(U(stem, leaves, curls), veins)

@design("hop_vines", "C", "a full round wreath of vine")
def _():
    stem, leaves, veins = _vine(arc_pts(0, 0, 0.38, 0, 350, 14))
    return finish(U(stem, leaves), veins)

def _oak(cx, cy, s, ang):
    lobes = U(ell(0, 0, 0.16, 0.38), *[ell(sx * 0.13, y, 0.1, 0.07, sx * -20) for sx in (-1, 1) for y in (-0.22, -0.06, 0.1, 0.24)])
    stem = line([(0, 0.34), (0.02, 0.46)], 0.035)
    vein = U(cut([(0, -0.32), (0, 0.34)], 0.025), *[cut([(0, y + 0.05), (sx * 0.14, y - 0.02)], 0.018) for sx in (-1, 1) for y in (-0.2, -0.04, 0.12)])
    return move(rot(scale(U(lobes, stem), s), ang), cx, cy), move(rot(scale(vein, s), ang), cx, cy)

def _acorn(cx, cy, s, ang=0):
    nut = ell(0, 0.06, 0.1, 0.13)
    cap = U(ell(0, -0.04, 0.13, 0.07).intersection(rect(-0.2, -0.2, 0.2, -0.0, 0)), rect(-0.13, -0.05, 0.13, 0.0, 0.02), rect(-0.015, -0.16, 0.015, -0.08, 0.01))
    cut_ = cut([(-0.14, -0.005), (0.14, -0.005)], 0.022)
    return move(rot(scale(U(nut, cap), s), ang), cx, cy), move(rot(scale(cut_, s), ang), cx, cy)

@design("oak_leaves", "A", "oak sprig with an acorn")
def _():
    l1, v1 = _oak(-0.1, -0.06, 1.0, -20)
    a1, c1 = _acorn(0.24, 0.3, 1.2, 15)
    return finish(U(l1, a1), U(v1, c1))

@design("oak_leaves", "B", "oak wreath")
def _():
    parts, cuts = [], []
    for i in range(8):
        a = i * 45 + 22
        x, y = 0.34 * math.cos(math.radians(a)), 0.34 * math.sin(math.radians(a))
        l, v = _oak(x, y, 0.42, a + 90)
        parts.append(l); cuts.append(v)
    return finish(U(*parts), U(*cuts))

@design("oak_leaves", "C", "two leaves crossed, two acorns")
def _():
    l1, v1 = _oak(-0.14, -0.08, 0.9, -32)
    l2, v2 = _oak(0.14, -0.08, 0.9, 32)
    a1, c1 = _acorn(-0.08, 0.34, 0.9, -15)
    a2, c2 = _acorn(0.1, 0.36, 0.9, 20)
    return finish(U(l1, l2.difference(l1.buffer(0.03)), a1, a2), U(v1, v2, c1, c2))

# ── beer mascot ──────────────────────────────────────────────────────────────
def _face(cx, cy, s=1.0, wink=False):
    eyes = U(circ(cx - 0.08 * s, cy, 0.03 * s), circ(cx + 0.08 * s, cy, 0.03 * s)) if not wink else U(circ(cx - 0.08 * s, cy, 0.03 * s), cut(arc_pts(cx + 0.08 * s, cy + 0.01, 0.035 * s, 200, 340, 6), 0.02))
    smile = cut(arc_pts(cx, cy + 0.02 * s, 0.09 * s, 30, 150, 12), 0.025)
    return U(eyes, smile)

@design("beer_mascot", "A", "happy pint waving its arms")
def _():
    glass = poly([(-0.22, -0.2), (0.22, -0.2), (0.17, 0.46), (-0.17, 0.46)], 0.03)
    foam = U(scallops(-0.25, 0.25, -0.24, 0.08, 4), circ(-0.1, -0.34, 0.08), circ(0.08, -0.36, 0.09))
    arms = U(line(smooth([(-0.2, 0.0), (-0.34, -0.06), (-0.42, -0.2)], 5, False), 0.05), circ(-0.43, -0.23, 0.05), line(smooth([(0.2, 0.04), (0.34, 0.12), (0.42, 0.06)], 5, False), 0.05), circ(0.44, 0.04, 0.05))
    return finish(U(glass, foam, arms), U(_face(0, 0.06), cut([(-0.24, -0.16), (0.24, -0.16)], 0.025)))

@design("beer_mascot", "B", "can buddy giving a thumbs up")
def _():
    can = poly([(-0.18, -0.42), (0.18, -0.42), (0.22, -0.36), (0.22, 0.4), (0.18, 0.46), (-0.18, 0.46), (-0.22, 0.4), (-0.22, -0.36)], 0.02)
    arm = U(line([(0.2, 0.1), (0.38, 0.06)], 0.05), rect(0.34, -0.04, 0.44, 0.1, 0.03), rect(0.37, -0.16, 0.42, -0.02, 0.02))
    arm2 = line(smooth([(-0.2, 0.08), (-0.34, 0.18), (-0.36, 0.3)], 5, False), 0.05)
    return finish(U(can, arm, arm2), U(_face(0, -0.06, 1.2, True), cut([(-0.3, -0.32), (0.3, -0.32)], 0.025), cut([(-0.3, 0.36), (0.3, 0.36)], 0.025)))

@design("beer_mascot", "C", "pint in a ball cap with a big grin")
def _():
    glass = poly([(-0.24, -0.18), (0.24, -0.18), (0.18, 0.46), (-0.18, 0.46)], 0.03)
    cap = U(circ(0, -0.2, 0.22).intersection(rect(-0.3, -0.5, 0.3, -0.2, 0)), poly([(0.12, -0.24), (0.42, -0.22), (0.4, -0.18), (0.1, -0.18)], 0.02))
    face = U(circ(-0.08, 0.04, 0.035), circ(0.08, 0.04, 0.035), U(ell(0, 0.18, 0.12, 0.07).intersection(rect(-0.2, 0.18, 0.2, 0.3, 0))))
    return finish(U(glass, cap), U(face, cut([(-0.3, -0.19), (0.44, -0.19)], 0.022), circ(0, -0.4, 0.025)))

# ── celtic knot (over-and-under made with little gaps at each crossing) ─────
def _interlace(strands, w=0.07, gap=0.03):
    ink = U(*[line(s, w) for s in strands])
    cuts = []
    shapes = [line(s, w) for s in strands]
    lines = [LineString(s) for s in strands]
    flip = 0
    for i in range(len(lines)):
        for j in range(i, len(lines)):
            pts = lines[i].intersection(lines[j]) if i != j else None
            if i == j:
                continue
            if pts is None or pts.is_empty:
                continue
            for p in (pts.geoms if hasattr(pts, "geoms") else [pts]):
                if p.geom_type != "Point":
                    continue
                over = shapes[i] if flip % 2 == 0 else shapes[j]
                flip += 1
                ring = over.buffer(gap).difference(over).intersection(Point(p.x, p.y).buffer(w * 1.6))
                cuts.append(ring)
    return ink, U(*cuts)

@design("celtic_knot", "A", "three-lobed knot")
def _():
    strands = []
    for k in range(3):
        a = math.radians(-90 + k * 120)
        cx, cy = 0.18 * math.cos(a), 0.18 * math.sin(a)
        strands.append(arc_pts(cx, cy, 0.26, 0, 360, 60))
    ring = arc_pts(0, 0, 0.2, 0, 360, 60)
    ink, cuts = _interlace(strands + [ring], 0.07)
    return finish(ink, cuts)

@design("celtic_knot", "B", "square knot of four loops")
def _():
    strands = [arc_pts(x, y, 0.2, 0, 360, 48) for x, y in ((-0.16, -0.16), (0.16, -0.16), (0.16, 0.16), (-0.16, 0.16))]
    ink, cuts = _interlace(strands, 0.07)
    return finish(ink, cuts)

@design("celtic_knot", "C", "ring woven through a knot")
def _():
    strands = []
    for k in range(3):
        a = math.radians(-90 + k * 120)
        strands.append(arc_pts(0.14 * math.cos(a), 0.14 * math.sin(a), 0.2, 0, 360, 60))
    ring = arc_pts(0, 0, 0.42, 0, 360, 80)
    ink, cuts = _interlace(strands + [arc_pts(0, 0, 0.3, 0, 360, 80)], 0.06)
    return finish(U(ink, line(ring, 0.06)), cuts)

# ── flames ───────────────────────────────────────────────────────────────────
def _flame(cx, base, w, h, lean=0.0):
    pts = []
    for i in range(31):
        t = i / 30
        x = cx - w / 2 * math.sin(math.pi * t) * (1 - 0.55 * t) + lean * t * t
        pts.append((x, base - h * t))
    right = [(2 * cx - x + 2 * lean * (1 - y / base if base else 0) * 0, y) for x, y in reversed(pts)]
    right = [(cx + (cx - x) + 2 * lean * ((base - y) / h) ** 2, y) for x, y in reversed(pts)]
    return poly(pts + right, 0.01).buffer(0)

@design("flames", "A", "a row of flames along a band")
def _():
    base = rect(-0.5, 0.2, 0.5, 0.34, 0.04)
    fl = U(*[_flame(x, 0.24, 0.22, h, 0.03) for x, h in ((-0.38, 0.4), (-0.18, 0.58), (0.02, 0.48), (0.22, 0.62), (0.4, 0.42))])
    return finish(U(base, fl), U(*[_flame(x, 0.2, 0.08, h * 0.4) for x, h in ((-0.18, 0.58), (0.22, 0.62))]))

@design("flames", "B", "one big flame with a flame inside")
def _():
    f = _flame(0, 0.48, 0.66, 0.98)
    return finish(f, U(_flame(0, 0.44, 0.3, 0.48), _flame(0.0, 0.18, 0.08, 0.16)))

@design("flames", "C", "flames licking sideways, hot-rod style")
def _():
    out = []
    for y, L in ((-0.24, 0.8), (0.0, 1.0), (0.24, 0.7)):
        pts = [(-0.5, y - 0.08)] + [(-0.5 + L * t, y - 0.08 * (1 - t) + 0.04 * math.sin(t * math.pi * 2)) for t in [i / 16 for i in range(1, 17)]]
        bot = [(-0.5 + L * t, y + 0.08 * (1 - t) + 0.04 * math.sin(t * math.pi * 2)) for t in [i / 16 for i in range(16, 0, -1)]] + [(-0.5, y + 0.08)]
        out.append(poly(pts + bot, 0.01).buffer(0))
    return finish(U(*out, rect(-0.5, -0.36, -0.42, 0.36, 0.03)))

# ── cave rock mosaic ─────────────────────────────────────────────────────────
def _mosaic(area, n, seed, gap=0.03):
    from shapely.ops import voronoi_diagram
    from shapely.geometry import MultiPoint
    r = random.Random(seed)
    x0, y0, x1, y1 = area.bounds
    pts = MultiPoint([(r.uniform(x0, x1), r.uniform(y0, y1)) for _ in range(n)])
    cells = voronoi_diagram(pts, envelope=area.envelope.buffer(0.2))
    tiles = [c.intersection(area).buffer(-gap / 2 - 0.006, join_style=2).buffer(0.006) for c in cells.geoms]
    return U(*[t for t in tiles if not t.is_empty and t.area > 0.002])

@design("mosaic_cave", "A", "square of rock tiles")
def _():
    return finish(_mosaic(rect(-0.48, -0.48, 0.48, 0.48, 0.06), 22, 4))

@design("mosaic_cave", "B", "round mosaic medallion")
def _():
    m = _mosaic(circ(0, 0, 0.36), 16, 7)
    ring = circ(0, 0, 0.48).difference(circ(0, 0, 0.4))
    return finish(U(m, ring))

@design("mosaic_cave", "C", "cave mouth framed in mosaic stones")
def _():
    arch = U(rect(-0.48, -0.1, 0.48, 0.48, 0.04), circ(0, -0.1, 0.48).intersection(rect(-0.5, -0.6, 0.5, -0.1, 0)))
    mouth = U(rect(-0.24, 0.0, 0.24, 0.6, 0), circ(0, 0.0, 0.24))
    frame = arch.difference(mouth.buffer(0.02))
    return finish(_mosaic(frame, 26, 11))

# ── plain patterns: one each, in the house style ────────────────────────────
@design("stripes_bold", "A", "bold rounded stripes")
def _():
    return finish(U(*[rect(-0.5, y, 0.5, y + 0.14, 0.04) for y in (-0.48, -0.18, 0.12, 0.42 - 0.08)]))

@design("checker_band", "A", "checker band, two rows")
def _():
    return finish(U(*[rect(-0.5 + i * 0.125, -0.125 + r * 0.125, -0.5 + (i + 1) * 0.125 - 0.012, r * 0.125, 0.012) for i in range(8) for r in range(2) if (i + r) % 2 == 0]))

@design("chess_board", "A", "chess board, 8 by 8, no border")
def _():
    s = 1.0 / 8
    sq = [rect(-0.5 + i * s + 0.006, -0.5 + j * s + 0.006, -0.5 + (i + 1) * s - 0.006, -0.5 + (j + 1) * s - 0.006, 0.0)
          for i in range(8) for j in range(8) if (i + j) % 2 == 0]
    return finish(U(*sq), None)

@design("sunburst", "A", "sunburst rays round a ring")
def _():
    rays = U(*[poly([(0.14 * math.cos(math.radians(a - 4)), 0.14 * math.sin(math.radians(a - 4))), (0.5 * math.cos(math.radians(a - 7)), 0.5 * math.sin(math.radians(a - 7))), (0.5 * math.cos(math.radians(a + 7)), 0.5 * math.sin(math.radians(a + 7))), (0.14 * math.cos(math.radians(a + 4)), 0.14 * math.sin(math.radians(a + 4)))], 0.01) for a in range(0, 360, 24)])
    return finish(U(rays, circ(0, 0, 0.13)))

@design("color_block", "A", "colour-block splitter, rounded")
def _():
    return finish(poly([(-0.5, -0.5), (0.5, -0.5), (0.5, -0.1), (-0.5, 0.3)], 0.03))

@design("prohibition", "A", "circle slash, chunky")
def _():
    ring = circ(0, 0, 0.48).difference(circ(0, 0, 0.35))
    slash = rot(rect(-0.4, -0.065, 0.4, 0.065, 0.0), -45).intersection(circ(0, 0, 0.4))
    return finish(U(ring, slash))

FRAME_ORDER = ["crest", "ribbon", "banner", "wheat_stalks", "hop_vines", "oak_leaves", "beer_mascot", "celtic_knot", "flames", "mosaic_cave"]
FRAME_EXTRA = ["celtic_line", "celtic_corner"]
FRAME_SINGLE = ["stripes_bold", "checker_band", "chess_board", "sunburst", "color_block", "prohibition"]
FRAME_NAMES = {"crest": "Crest", "ribbon": "Ribbon", "banner": "Banner", "wheat_stalks": "Wheat stalks", "hop_vines": "Hop vines",
               "oak_leaves": "Oak leaves", "beer_mascot": "Beer mascot", "celtic_knot": "Celtic knot", "flames": "Flames",
               "mosaic_cave": "Cave rock mosaic", "stripes_bold": "Bold stripes", "checker_band": "Checker band", "chess_board": "Chess board",
               "sunburst": "Sunburst", "color_block": "Colour block", "prohibition": "Circle slash"}


# ── celtic braids for corners and lines (user 12-22) ────────────────────────
def _path_points(pts, step=0.01):
    """Evenly spaced points (with unit normals) along a polyline."""
    out = []
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        L = math.hypot(x1 - x0, y1 - y0)
        n = max(1, int(L / step))
        for i in range(n):
            t = i / n
            out.append((x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, -(y1 - y0) / L, (x1 - x0) / L))
    (x0, y0), (x1, y1) = pts[-2], pts[-1]
    L = math.hypot(x1 - x0, y1 - y0)
    out.append((x1, y1, -(y1 - y0) / L, (x1 - x0) / L))
    return out

def _braid(path, amp=0.09, wave=0.26, w=0.06):
    P = _path_points(path)
    s, prev = 0.0, None
    a, b = [], []
    for x, y, nx, ny in P:
        if prev:
            s += math.hypot(x - prev[0], y - prev[1])
        prev = (x, y)
        o = amp * math.sin(2 * math.pi * s / wave)
        a.append((x + nx * o, y + ny * o)); b.append((x - nx * o, y - ny * o))
    return _interlace([a, b], w, 0.03)

@design("celtic_line", "A", "braided line, two strands")
def _():
    ink, cuts = _braid([(-0.5, 0.0), (0.5, 0.0)], 0.1, 0.25, 0.06)
    return finish(ink, cuts)

@design("celtic_line", "B", "braided border between two rails")
def _():
    ink, cuts = _braid([(-0.5, 0.0), (0.5, 0.0)], 0.08, 0.22, 0.05)
    rails = U(rect(-0.5, -0.2, 0.5, -0.16, 0.02), rect(-0.5, 0.16, 0.5, 0.2, 0.02))
    return finish(U(ink, rails), cuts)

def _corner_path(r=0.22, n=12):
    pts = [(-0.42, 0.5)]
    cx, cy = -0.42 + r, -0.42 + r
    pts += [(cx + r * math.cos(math.radians(180 + 90 * i / n)), cy + r * math.sin(math.radians(180 + 90 * i / n))) for i in range(n + 1)]
    pts.append((0.5, -0.42))
    return pts

@design("celtic_corner", "A", "braid turning a corner")
def _():
    ink, cuts = _braid(_corner_path(), 0.08, 0.24, 0.055)
    return finish(ink, cuts)

@design("celtic_corner", "B", "corner knot with braided arms")
def _():
    arm1, c1 = _braid([(-0.3, 0.5), (-0.3, -0.12)], 0.07, 0.22, 0.05)
    arm2, c2 = _braid([(-0.12, -0.3), (0.5, -0.3)], 0.07, 0.22, 0.05)
    loops = [arc_pts(-0.3, -0.3, 0.16, 0, 360, 48), arc_pts(-0.2, -0.2, 0.16, 0, 360, 48)]
    knot, c3 = _interlace(loops, 0.05, 0.03)
    return finish(U(arm1, arm2, knot), U(c1, c2, c3))


FRAME_FINAL = [
    ("crest", "Crest", "crest", "A"), ("crest_crowned", "Crowned crest", "crest", "B"), ("seal", "Round seal", "crest", "C"),
    ("ribbon", "Rosette", "ribbon", "A"), ("ribbon_bow", "Bow", "ribbon", "B"), ("ribbon_wave", "Wavy ribbon", "ribbon", "C"),
    ("banner", "Scroll banner", "banner", "A"), ("banner_folded", "Folded banner", "banner", "B"), ("banner_hanging", "Hanging banner", "banner", "C"),
    ("wheat_stalks", "Wheat stalks", "wheat_stalks", "A"), ("wheat_bundle", "Wheat bundle", "wheat_stalks", "B"), ("wheat_wreath", "Wheat wreath", "wheat_stalks", "C"),
    ("hop_vines", "Hop vine arch", "hop_vines", "A"), ("hop_vine_corner", "Hop vine corner", "hop_vines", "B"), ("hop_wreath", "Hop wreath", "hop_vines", "C"),
    ("oak_leaves", "Oak sprig", "oak_leaves", "A"), ("oak_wreath", "Oak wreath", "oak_leaves", "B"), ("oak_crossed", "Crossed oak leaves", "oak_leaves", "C"),
    ("beer_mascot", "Pint buddy", "beer_mascot", "A"), ("can_mascot", "Can buddy", "beer_mascot", "B"), ("pint_cap_mascot", "Pint in a cap", "beer_mascot", "C"),
    ("celtic_knot", "Three-lobed knot", "celtic_knot", "A"), ("celtic_square", "Four-loop knot", "celtic_knot", "B"), ("celtic_ring", "Ringed knot", "celtic_knot", "C"),
    ("celtic_line", "Celtic braid", "celtic_line", "A"), ("celtic_border", "Celtic border", "celtic_line", "B"),
    ("celtic_corner", "Celtic corner", "celtic_corner", "A"), ("celtic_corner_knot", "Celtic corner knot", "celtic_corner", "B"),
    ("flames", "Flame band", "flames", "A"), ("flame_big", "Big flame", "flames", "B"), ("flames_hotrod", "Hot-rod flames", "flames", "C"),
    ("mosaic_cave", "Cave mosaic", "mosaic_cave", "A"), ("mosaic_round", "Mosaic medallion", "mosaic_cave", "B"), ("mosaic_arch", "Mosaic cave mouth", "mosaic_cave", "C"),
] + [(k, FRAME_NAMES[k], k, "A") for k in FRAME_SINGLE]
