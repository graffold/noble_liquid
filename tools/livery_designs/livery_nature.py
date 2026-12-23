# livery_nature.py — round 1 of the NATURE livery symbols, three designs each.
from vk import *
from livery_brew import design, D

def _flame(cx, base, w, h):
    pts = []
    for i in range(41):
        t = i / 40
        a = math.pi * t
        x = cx - w / 2 * math.sin(a) * (1 - 0.5 * t)
        pts.append((x, base - h * t ** 1.2 * 0.95))
    right = [(2 * cx - x, y) for x, y in reversed(pts)]
    return poly(pts + [(cx, base - h)] + right + [(cx, base)], 0.01).buffer(0.01)

def _tri_tier(cx, top, w, h, r=0.03):
    return poly([(cx, top), (cx + w / 2, top + h), (cx - w / 2, top + h)], r)

# ── leaf ─────────────────────────────────────────────────────────────────────
@design("leaf", "A", "oak leaf with veins")
def _():
    lobes = U(ell(0, -0.02, 0.2, 0.44), *[ell(s * 0.17, y, 0.13, 0.09, s * -20) for s in (-1, 1) for y in (-0.26, -0.08, 0.1, 0.26)])
    stem = line([(0, 0.38), (0.03, 0.5)], 0.04)
    veins = U(cut([(0, -0.38), (0, 0.38)]), *[cut([(0, y + 0.06), (s * 0.18, y - 0.02)], 0.022) for s in (-1, 1) for y in (-0.24, -0.06, 0.12)])
    return finish(U(lobes, stem), veins)

@design("leaf", "B", "simple leaf, centre vein and stem")
def _():
    leaf = rot(poly([(0, -0.48)] + [(0.3 * math.sin(math.pi * t / 20), -0.48 + 0.86 * t / 20) for t in range(1, 21)] + [(-0.3 * math.sin(math.pi * t / 20), -0.48 + 0.86 * t / 20) for t in range(19, 0, -1)]), 20)
    stem = rot(line([(0, 0.36), (0, 0.5)], 0.045), 20)
    veins = rot(U(cut([(0, -0.38), (0, 0.34)]), *[cut([(0, y + 0.08), (s * 0.16, y - 0.04)], 0.022) for s in (-1, 1) for y in (-0.18, 0.0, 0.16)]), 20)
    return finish(U(leaf, stem), veins)

@design("leaf", "C", "two leaves on a twig")
def _():
    one = poly([(0, -0.3)] + [(0.16 * math.sin(math.pi * t / 16), -0.3 + 0.5 * t / 16) for t in range(1, 17)] + [(-0.16 * math.sin(math.pi * t / 16), -0.3 + 0.5 * t / 16) for t in range(15, 0, -1)])
    v = cut([(0, -0.22), (0, 0.16)], 0.022)
    l1, v1 = move(rot(one, -40), -0.18, -0.08), move(rot(v, -40), -0.18, -0.08)
    l2, v2 = move(rot(one, 35), 0.18, -0.16), move(rot(v, 35), 0.18, -0.16)
    twig = line([(0.02, 0.5), (0.0, 0.2), (-0.05, 0.08)], 0.045)
    twig2 = line([(0.0, 0.24), (0.1, 0.06)], 0.04)
    return finish(U(l1, l2, twig, twig2), U(v1, v2))

# ── mountain ─────────────────────────────────────────────────────────────────
@design("mountain", "A", "two peaks with snow caps")
def _():
    big = poly([(-0.2, 0.42), (0.12, -0.42), (0.5, 0.42)], 0.02)
    small = poly([(-0.5, 0.42), (-0.2, -0.12), (0.06, 0.42)], 0.02)
    snow = U(cut([(0.0, -0.1), (0.06, -0.16), (0.12, -0.1), (0.18, -0.16), (0.24, -0.1)]), cut([(-0.3, 0.06), (-0.24, 0.0), (-0.18, 0.06), (-0.12, 0.0)]))
    return finish(U(big, small), U(snow, cut([(-0.06, 0.42), (0.04, 0.2)], 0.025)))

@design("mountain", "B", "three peaks with a zigzag trail")
def _():
    m = U(poly([(-0.5, 0.4), (-0.25, -0.06), (-0.05, 0.4)], 0.02), poly([(-0.25, 0.4), (0.02, -0.4), (0.3, 0.4)], 0.02), poly([(0.05, 0.4), (0.3, 0.0), (0.5, 0.4)], 0.02))
    trail = cut([(-0.02, 0.4), (0.1, 0.3), (-0.04, 0.2), (0.07, 0.08), (-0.02, -0.04), (0.03, -0.16)], 0.025)
    return finish(m, U(trail, cut([(-0.2, 0.4), (-0.25, 0.1)], 0.02)))

@design("mountain", "C", "Appalachian ridge, sun and pines")
def _():
    ridge = poly([(-0.5, 0.42), (-0.5, 0.1), (-0.3, -0.06), (-0.12, 0.04), (0.08, -0.18), (0.3, -0.02), (0.5, -0.1), (0.5, 0.42)], 0.04)
    sun = circ(0.22, -0.3, 0.13)
    pines = U(*[U(_tri_tier(x, 0.12, 0.14, 0.18), _tri_tier(x, 0.2, 0.18, 0.2)) for x in (-0.3, -0.12, 0.34)])
    gaps = U(*[_tri_tier(x, 0.12, 0.14, 0.18).buffer(0.02).union(_tri_tier(x, 0.2, 0.18, 0.2).buffer(0.02)) for x in (-0.3, -0.12, 0.34)])
    return finish(U(ridge.difference(gaps), pines, sun.difference(ridge.buffer(0.03))))

# ── sun ──────────────────────────────────────────────────────────────────────
@design("sun", "A", "round sun, chunky rounded rays")
def _():
    rays = U(*[rot(rect(-0.045, -0.5, 0.045, -0.36, 0.045), i * 30) for i in range(12)])
    return finish(U(circ(0, 0, 0.28), rays), cut(arc_pts(0, 0, 0.2, 0, 360, 48), 0.025))

@design("sun", "B", "sun with wavy rays")
def _():
    rays = U(*[rot(line([(0, -0.34), (0.04, -0.4), (-0.03, -0.45), (0.0, -0.5)], 0.05), i * 360 / 10) for i in range(10)])
    return finish(U(circ(0, 0, 0.27), rays))

@design("sun", "C", "sun rising over the hills")
def _():
    half = circ(0, 0.18, 0.32).intersection(rect(-0.5, -0.5, 0.5, 0.18, 0))
    rays = U(*[rot(rect(-0.04, -0.3, 0.04, -0.2, 0.04), a, (0, 0)) for a in (-75, -45, -15, 15, 45, 75)])
    rays = move(scale(rays, 1.6), 0, 0.18)
    hills = U(rect(-0.5, 0.2, 0.5, 0.3, 0.04), rect(-0.4, 0.34, 0.4, 0.42, 0.04))
    return finish(U(half, rays.difference(circ(0, 0.18, 0.36)), hills))

# ── moon ─────────────────────────────────────────────────────────────────────
@design("moon", "A", "fat crescent")
def _():
    return finish(circ(0, 0, 0.46).difference(circ(0.2, -0.1, 0.38)))

@design("moon", "B", "crescent with three stars")
def _():
    def star(cx, cy, r):
        return poly([(cx + (r if i % 2 == 0 else r * 0.45) * math.cos(-math.pi / 2 + i * math.pi / 5), cy + (r if i % 2 == 0 else r * 0.45) * math.sin(-math.pi / 2 + i * math.pi / 5)) for i in range(10)], 0.01)
    m = circ(-0.08, 0.04, 0.4).difference(circ(0.1, -0.06, 0.34))
    return finish(U(m, star(0.3, -0.32, 0.1), star(0.38, 0.06, 0.07), star(0.18, 0.3, 0.06)))

@design("moon", "C", "full moon with craters")
def _():
    craters = U(circ(-0.14, -0.12, 0.08), circ(0.14, 0.06, 0.1), circ(-0.06, 0.22, 0.05), circ(0.16, -0.22, 0.04))
    rims = U(*[c.boundary.buffer(0.012) for c in craters.geoms])
    return finish(circ(0, 0, 0.46), U(craters.difference(U(*[c.buffer(-0.025) for c in craters.geoms])), circ(0.14, 0.06, 0.04)))

# ── raindrop ─────────────────────────────────────────────────────────────────
def _drop(cx, cy, s):
    """A raindrop: a round bottom, and the sides run up to the tip straight out of
    the widest part of the circle (no pinch where the tail starts)."""
    r, c, tip = 0.32, 0.1, -0.5
    def side(sign):   # widest point → tip, bowing out a little
        pts = []
        for i in range(1, 21):
            t = i / 20
            cx_, cy_ = sign * r, c - (c - tip) * 0.45
            pts.append(((1 - t) ** 2 * sign * r + 2 * (1 - t) * t * cx_, (1 - t) ** 2 * c + 2 * (1 - t) * t * cy_ + t * t * tip))
        return pts
    bottom = [(r * math.cos(a), c + r * math.sin(a)) for a in [math.pi * i / 40 for i in range(41)]]  # right → bottom → left
    g = poly(bottom + side(-1)[:-1] + [(0.0, tip)] + list(reversed(side(1)[:-1])))
    return move(scale(g, s), cx, cy)

@design("raindrop", "A", "drop with a shine")
def _():
    return finish(_drop(0, 0, 1.0), cut(arc_pts(0, 0.1, 0.2, 200, 250, 12), 0.04))

@design("raindrop", "B", "three falling drops")
def _():
    a, b, c = _drop(-0.2, 0.06, 0.55), _drop(0.2, -0.14, 0.6), _drop(0.06, 0.32, 0.4)
    return finish(U(a.difference(b.buffer(0.03)), b, c.difference(U(a, b).buffer(0.03))))

@design("raindrop", "C", "drop with ripples under it")
def _():
    d = _drop(0, -0.14, 0.62)
    rip = U(ell(0, 0.38, 0.4, 0.09).difference(ell(0, 0.38, 0.33, 0.06)), ell(0, 0.38, 0.22, 0.045))
    return finish(U(d, rip))

# ── cloud ────────────────────────────────────────────────────────────────────
def _cloud(cx, cy, s):
    g = U(circ(-0.22, 0.04, 0.16), circ(0.0, -0.08, 0.24), circ(0.24, 0.02, 0.17), rect(-0.36, 0.0, 0.38, 0.2, 0.1))
    return move(scale(g, s), cx, cy)

@design("cloud", "A", "puffy cloud, flat bottom")
def _():
    c = _cloud(0, 0, 1.25)
    return finish(c, U(cut(arc_pts(-0.27, 0.05, 0.2, 200, 300, 14), 0.025), cut(arc_pts(0.0, -0.1, 0.3, 200, 320, 16), 0.025)))

@design("cloud", "B", "rain cloud")
def _():
    c = _cloud(0, -0.16, 1.15)
    rain = U(*[line([(x, 0.2), (x - 0.06, 0.42)], 0.05) for x in (-0.24, -0.04, 0.16, 0.34)])
    return finish(U(c, rain))

@design("cloud", "C", "sun peeking out from behind")
def _():
    c = _cloud(-0.06, 0.12, 1.15)
    sun = U(circ(0.2, -0.16, 0.2), *[rot(rect(0.17, -0.48, 0.23, -0.4, 0.03), a, (0.2, -0.16)) for a in (-80, -40, 0, 40, 80)])
    return finish(U(c, sun.difference(c.buffer(0.035))))

# ── waves ────────────────────────────────────────────────────────────────────
def _curl_crest(y, w=1.0):
    """A band of water that rolls over into a curl at its right end."""
    xs = [i / 30 for i in range(31)]
    top = [(-0.5 * w + 0.72 * w * x, y + 0.035 * math.sin(x * math.pi * 2.5)) for x in xs]
    cx, cy = top[-1][0], y - 0.07 * w
    curl = arc_pts(cx, cy, 0.07 * w, 90, -200, 22)
    return line(top + curl, 0.085 * w)

@design("waves", "A", "three stacked crests, each rolling into a curl")
def _():
    return finish(U(_curl_crest(-0.24), move(_curl_crest(0.02, 0.92), 0.04, 0), move(_curl_crest(0.28, 0.84), 0.08, 0)))

@design("waves", "B", "one big wave curling over")
def _():
    body = U(circ(0.04, -0.08, 0.32), rect(-0.12, -0.08, 0.5, 0.42, 0.0), poly([(-0.5, 0.42), (-0.5, 0.26), (-0.2, 0.1), (0.0, 0.1), (0.0, 0.42)], 0.0))
    hollow = U(circ(-0.02, -0.04, 0.15), poly([(-0.6, -0.04), (-0.02, -0.04), (-0.02, 0.11), (-0.6, 0.2)]))
    body = body.difference(hollow)
    lip = circ(-0.2, -0.12, 0.08)
    foam = U(circ(-0.27, -0.2, 0.05), circ(-0.15, -0.3, 0.06), circ(-0.02, -0.38, 0.06))
    g = U(body, lip, foam).intersection(rect(-0.5, -0.5, 0.5, 0.42, 0))
    return finish(g, U(cut([(-0.5, 0.3), (0.5, 0.3)]), cut(arc_pts(0.04, -0.08, 0.24, 180, 330, 18), 0.025)))

@design("waves", "C", "river ripples")
def _():
    rows = U(*[line([(-0.5 + i / 30, y + 0.05 * math.sin(i / 30 * math.pi * 4 + k)) for i in range(31)], 0.09) for k, y in enumerate((-0.3, -0.1, 0.1, 0.3))])
    return finish(rows)

# ── trees ────────────────────────────────────────────────────────────────────
@design("tree", "A", "round oak with branch gaps")
def _():
    crown = U(circ(0, -0.14, 0.34), circ(-0.24, 0.0, 0.18), circ(0.24, 0.0, 0.18))
    trunk = poly([(-0.07, 0.1), (0.07, 0.1), (0.1, 0.5), (-0.1, 0.5)], 0.02)
    branches = U(cut([(0, 0.12), (0, -0.12)], 0.03), cut([(0, 0.0), (-0.16, -0.12)], 0.025), cut([(0, -0.04), (0.15, -0.18)], 0.025))
    return finish(U(crown, trunk), U(branches, cut(arc_pts(0, -0.14, 0.42, 200, 340, 20), 0.0)))

@design("tree", "B", "bubbly canopy")
def _():
    crown = U(*[circ(x, y, r) for x, y, r in [(0, -0.3, 0.17), (-0.2, -0.18, 0.16), (0.2, -0.18, 0.16), (-0.24, 0.04, 0.15), (0.24, 0.04, 0.15), (0, -0.08, 0.2), (0, 0.1, 0.16)]])
    trunk = rect(-0.06, 0.18, 0.06, 0.5, 0.02)
    branches = U(cut([(0, 0.2), (0, -0.04)], 0.03), cut([(0, 0.1), (-0.14, -0.04)], 0.025), cut([(0, 0.06), (0.14, -0.08)], 0.025))
    return finish(U(crown, trunk), branches)

@design("tree", "C", "apple tree with fruit")
def _():
    crown = U(circ(0, -0.12, 0.36), circ(-0.24, 0.02, 0.16), circ(0.24, 0.02, 0.16))
    trunk = poly([(-0.06, 0.12), (0.06, 0.12), (0.08, 0.5), (-0.08, 0.5)], 0.02)
    fruit = U(*[circ(x, y, 0.05) for x, y in [(-0.16, -0.18), (0.12, -0.28), (0.18, 0.0), (-0.06, 0.04), (-0.26, 0.04), (0.02, -0.12)]])
    return finish(U(crown, trunk), fruit)

@design("pine", "A", "three soft tiers with gaps")
def _():
    t = U(_tri_tier(0, -0.5, 0.42, 0.34), _tri_tier(0, -0.28, 0.6, 0.38), _tri_tier(0, -0.04, 0.8, 0.42))
    trunk = rect(-0.06, 0.36, 0.06, 0.5, 0.015)
    gaps = U(cut([(-0.3, -0.16), (0.3, -0.16)], 0.028), cut([(-0.4, 0.1), (0.4, 0.1)], 0.028))
    return finish(U(t, trunk), gaps)

@design("pine", "B", "slim spruce, jagged edges")
def _():
    pts = [(0, -0.5)]
    for i in range(1, 8):
        y = -0.5 + i * 0.12; w = 0.06 + i * 0.045
        pts += [(w, y), (w * 0.5, y - 0.01)]
    right = pts[1:]
    left = [(-x, y) for x, y in reversed(right)]
    tree = poly([pts[0]] + right + [(0.06, 0.36), (-0.06, 0.36)] + left, 0.01)
    trunk = rect(-0.05, 0.34, 0.05, 0.5, 0.012)
    return finish(U(tree, trunk))

@design("pine", "C", "pine with snow on its branches")
def _():
    t = U(_tri_tier(0, -0.5, 0.42, 0.34), _tri_tier(0, -0.28, 0.6, 0.38), _tri_tier(0, -0.04, 0.8, 0.42))
    trunk = rect(-0.06, 0.36, 0.06, 0.5, 0.015)
    snow = U(cut([(-0.18, -0.2), (-0.08, -0.24), (0.0, -0.2), (0.08, -0.24), (0.18, -0.2)], 0.025), cut([(-0.28, 0.06), (-0.14, 0.02), (0.0, 0.06), (0.14, 0.02), (0.28, 0.06)], 0.025), cut([(-0.36, 0.32), (-0.18, 0.28), (0.0, 0.32), (0.18, 0.28), (0.36, 0.32)], 0.025))
    return finish(U(t, trunk), snow)

def _pine_simple(cx, base, h):
    s = h / 1.0
    t = U(_tri_tier(cx, base - h, 0.42 * s, 0.34 * s), _tri_tier(cx, base - h + 0.22 * s, 0.6 * s, 0.38 * s), _tri_tier(cx, base - h + 0.46 * s, 0.8 * s, 0.42 * s))
    return U(t, rect(cx - 0.05 * s, base - 0.16 * s, cx + 0.05 * s, base, 0.01))

@design("pine_tree", "A", "a little stand of three pines")
def _():
    a = _pine_simple(-0.26, 0.5, 0.7); b = _pine_simple(0.24, 0.5, 0.78); c = _pine_simple(0.0, 0.5, 1.0)
    return finish(U(a.difference(c.buffer(0.03)), b.difference(c.buffer(0.03)), c))

@design("pine_tree", "B", "a pine on a hill")
def _():
    hill = ell(0, 0.5, 0.52, 0.2).intersection(rect(-0.6, 0.3, 0.6, 0.5, 0))
    p = _pine_simple(0.0, 0.34, 0.82)
    return finish(U(hill.difference(p.buffer(0.03)), p))

@design("pine_tree", "C", "pine in a round badge")
def _():
    ring = circ(0, 0, 0.48)
    p = _pine_simple(0, 0.32, 0.66)
    return finish(ring, U(circ(0, 0, 0.4).difference(p.buffer(0.0)).difference(rect(-0.5, 0.32, 0.5, 0.5, 0)), cut([(-0.4, 0.32), (0.4, 0.32)], 0.0)))

# ── tall grass ───────────────────────────────────────────────────────────────
def _blade(x0, tipx, tipy, w=0.05, bend=0.0):
    pts = [(x0 + (tipx - x0) * t + bend * math.sin(math.pi * t), 0.48 + (tipy - 0.48) * t) for t in [i / 16 for i in range(17)]]
    left = [(x - w / 2 * (1 - i / 16), y) for i, (x, y) in enumerate(pts)]
    right = [(x + w / 2 * (1 - i / 16), y) for i, (x, y) in enumerate(pts)]
    return poly(left + list(reversed(right)), 0.0)

@design("tall_grass", "A", "tuft of curving blades")
def _():
    return finish(U(_blade(-0.08, -0.4, -0.2, 0.07, -0.06), _blade(-0.04, -0.14, -0.48, 0.07), _blade(0.0, 0.1, -0.42, 0.07, 0.04), _blade(0.04, 0.36, -0.28, 0.07, 0.08), _blade(0.06, 0.22, -0.05, 0.06), rect(-0.14, 0.42, 0.14, 0.5, 0.03)))

@design("tall_grass", "B", "cattails by the water")
def _():
    stems = U(*[line([(x, 0.5), (x + d, -0.1)], 0.03) for x, d in ((-0.18, -0.06), (0.02, 0.0), (0.2, 0.06))])
    heads = U(*[rect(x + d - 0.05, -0.32 + o, x + d + 0.05, -0.06 + o, 0.05) for (x, d), o in zip(((-0.18, -0.06), (0.02, 0.0), (0.2, 0.06)), (0.06, -0.08, 0.02))])
    tips = U(*[line([(x + d, -0.32 + o), (x + d, -0.42 + o)], 0.025) for (x, d), o in zip(((-0.18, -0.06), (0.02, 0.0), (0.2, 0.06)), (0.06, -0.08, 0.02))])
    leaf = U(_blade(-0.06, -0.42, 0.0, 0.06, -0.04), _blade(0.1, 0.42, -0.06, 0.06, 0.04))
    return finish(U(stems, heads, tips, leaf))

@design("tall_grass", "C", "a row of grass tufts")
def _():
    def tuft(cx, s):
        return move(scale(U(_blade(-0.03, -0.18, -0.1, 0.06), _blade(0.0, 0.0, -0.3, 0.06), _blade(0.03, 0.18, -0.14, 0.06)), s, s, origin=(0, 0.48)), cx, 0)
    return finish(U(tuft(-0.32, 0.9), tuft(0.0, 1.3), tuft(0.32, 1.0), rect(-0.5, 0.42, 0.5, 0.5, 0.04)))

# ── campfire ─────────────────────────────────────────────────────────────────
@design("campfire", "A", "crossed logs, flame with an inner flame")
def _():
    logs = U(rot(rect(-0.4, 0.32, 0.4, 0.44, 0.06), 12, (0, 0.38)), rot(rect(-0.4, 0.32, 0.4, 0.44, 0.06), -12, (0, 0.38)))
    f = _flame(0, 0.32, 0.5, 0.78)
    inner = _flame(0, 0.3, 0.22, 0.38)
    rings = U(circ(-0.33, 0.43, 0.025), circ(0.33, 0.43, 0.025))
    return finish(U(logs.difference(f.buffer(0.03)), f), U(inner, rings))

@design("campfire", "B", "log teepee with a flame")
def _():
    logs = U(*[line([(x, 0.48), (x * 0.25, -0.02)], 0.07) for x in (-0.36, -0.12, 0.12, 0.36)])
    f = _flame(0, 0.4, 0.4, 0.62)
    return finish(U(logs.difference(f.buffer(0.03)), f), _flame(0, 0.38, 0.16, 0.28))

@design("campfire", "C", "stone ring and a curl of smoke")
def _():
    stones = U(*[ell(x, 0.4, 0.09, 0.07) for x in (-0.36, -0.18, 0.0, 0.18, 0.36)])
    f = _flame(0, 0.36, 0.42, 0.52)
    smoke = line([(0.0, -0.18), (0.08, -0.26), (-0.04, -0.36), (0.06, -0.46)], 0.05)
    return finish(U(stones.difference(f.buffer(0.03)), f, smoke), U(_flame(0, 0.34, 0.16, 0.24), *[s.boundary.buffer(0.012) for s in stones.geoms] if hasattr(stones, "geoms") else []))

NATURE_ORDER = ["leaf", "mountain", "sun", "moon", "raindrop", "cloud", "waves", "tree", "pine", "pine_tree", "tall_grass", "campfire"]
NATURE_NAMES = {"leaf": "Leaf", "mountain": "Mountain", "sun": "Sun", "moon": "Moon", "raindrop": "Raindrop", "cloud": "Cloud",
                "waves": "Waves", "tree": "Tree", "pine": "Pine", "pine_tree": "Pine trees", "tall_grass": "Tall grass", "campfire": "Campfire"}


# Final nature picks (12-22): every design goes in except mountain C, moon C, campfire B.
# The first one keeps the old id so saved designs still find it.
NATURE_FINAL = [
    ("leaf", "Leaf", "B"), ("leaf_oak", "Oak leaf", "A"), ("leaf_twig", "Leaves on a twig", "C"),
    ("mountain", "Mountain", "A"), ("mountain_trail", "Mountain trail", "B"),
    ("sun", "Sun", "A"), ("sun_wavy", "Wavy sun", "B"), ("sunrise", "Sunrise", "C"),
    ("moon", "Moon", "A"), ("moon_stars", "Moon and stars", "B"),
    ("raindrop", "Raindrop", "A"), ("raindrops", "Raindrops", "B"), ("raindrop_ripple", "Drop and ripple", "C"),
    ("cloud", "Cloud", "A"), ("cloud_rain", "Rain cloud", "B"), ("cloud_sun", "Sun and cloud", "C"),
    ("waves", "Waves", "A"), ("wave_big", "Big wave", "B"), ("ripples", "Ripples", "C"),
    ("tree", "Tree", "A"), ("tree_bubbly", "Bubbly tree", "B"), ("tree_apple", "Apple tree", "C"),
    ("pine", "Pine", "A"), ("spruce", "Spruce", "B"), ("pine_snow", "Snowy pine", "C"),
    ("pine_tree", "Pine trees", "A"), ("pine_hill", "Pine on a hill", "B"), ("pine_badge", "Pine badge", "C"),
    ("tall_grass", "Tall grass", "A"), ("cattails", "Cattails", "B"), ("grass_tufts", "Grass tufts", "C"),
    ("campfire", "Campfire", "A"), ("campfire_stones", "Campfire, stones", "C"),
]
NATURE_KEY = {"leaf": "leaf", "leaf_oak": "leaf", "leaf_twig": "leaf", "mountain": "mountain", "mountain_trail": "mountain",
    "sun": "sun", "sun_wavy": "sun", "sunrise": "sun", "moon": "moon", "moon_stars": "moon", "raindrop": "raindrop",
    "raindrops": "raindrop", "raindrop_ripple": "raindrop", "cloud": "cloud", "cloud_rain": "cloud", "cloud_sun": "cloud",
    "waves": "waves", "wave_big": "waves", "ripples": "waves", "tree": "tree", "tree_bubbly": "tree", "tree_apple": "tree",
    "pine": "pine", "spruce": "pine", "pine_snow": "pine", "pine_tree": "pine_tree", "pine_hill": "pine_tree",
    "pine_badge": "pine_tree", "tall_grass": "tall_grass", "cattails": "tall_grass", "grass_tufts": "tall_grass",
    "campfire": "campfire", "campfire_stones": "campfire"}
