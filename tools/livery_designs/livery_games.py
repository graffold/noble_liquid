# livery_games.py — BAR GAMES & SPORTS and CHARACTERS & PROPS livery symbols, three designs each.
from vk import *
from livery_brew import design, D

def _board(cx, cy, r):
    g = circ(cx, cy, r)
    rings = U(*[cut(arc_pts(cx, cy, r * k, 0, 360, 64), 0.022) for k in (0.86, 0.6, 0.48)])
    wedges = U(*[cut([(cx + r * 0.2 * math.cos(math.radians(a)), cy + r * 0.2 * math.sin(math.radians(a))), (cx + r * 0.86 * math.cos(math.radians(a)), cy + r * 0.86 * math.sin(math.radians(a)))], 0.018) for a in range(9, 369, 18)])
    bull = circ(cx, cy, r * 0.11)
    return g, U(rings, wedges, bull.difference(circ(cx, cy, r * 0.045)))

def _dart(L=0.9, flight=True):
    tip = poly([(-0.012, -0.5), (0.012, -0.5), (0.02, -0.34), (-0.02, -0.34)], 0.0)
    barrel = rect(-0.045, -0.36, 0.045, -0.08, 0.02)
    shaft = rect(-0.02, -0.1, 0.02, 0.26, 0.01)
    fl = U(poly([(0, 0.12), (0.16, 0.32), (0.14, 0.48), (0, 0.4)], 0.02), poly([(0, 0.12), (-0.16, 0.32), (-0.14, 0.48), (0, 0.4)], 0.02))
    grips = U(*[cut([(-0.06, y), (0.06, y)], 0.016) for y in (-0.3, -0.25, -0.2, -0.15)])
    return U(tip, barrel, shaft, fl), grips

@design("dartboard", "A", "dartboard, rings and wedges")
def _():
    g, c = _board(0, 0, 0.48)
    return finish(g, c)

@design("dartboard", "B", "dartboard with a dart stuck in")
def _():
    g, c = _board(-0.06, 0.06, 0.42)
    d, gr = _dart()
    d, gr = move(rot(scale(d, 0.6), 135), 0.22, -0.2), move(rot(scale(gr, 0.6), 135), 0.22, -0.2)
    return finish(U(g.difference(d.buffer(0.03)), d), U(c.difference(d.buffer(0.03)), gr))

@design("dartboard", "C", "dartboard in its cabinet, doors open")
def _():
    back = rect(-0.22, -0.3, 0.22, 0.3, 0.03)
    doors = U(poly([(-0.24, -0.3), (-0.48, -0.36), (-0.48, 0.36), (-0.24, 0.3)], 0.02), poly([(0.24, -0.3), (0.48, -0.36), (0.48, 0.36), (0.24, 0.3)], 0.02))
    g, c = _board(0, 0, 0.18)
    chalk = U(*[cut([(-0.42, y), (-0.3, y)], 0.016) for y in (-0.2, -0.12, -0.04)], *[cut([(0.3, y), (0.42, y)], 0.016) for y in (-0.2, -0.12)])
    return finish(U(back, doors), U(back.buffer(-0.03).difference(g.buffer(0.03)), c, chalk))

@design("dart", "A", "classic dart, grip rings and flights")
def _():
    d, g = _dart()
    return finish(rot(d, 35), rot(g, 35))

@design("dart", "B", "dart flying, with speed lines")
def _():
    d, g = _dart()
    d, g = rot(scale(d, 0.8), 60), rot(scale(g, 0.8), 60)
    lines = U(*[line([(x, y), (x - 0.22, y + 0.12)], 0.03) for x, y in ((-0.14, 0.16), (-0.08, 0.26), (-0.22, 0.04))])
    return finish(U(d, lines), g)

@design("dart", "C", "three darts fanned out")
def _():
    out, cuts = [], []
    for a in (-30, 0, 30):
        d, g = _dart()
        out.append(rot(scale(d, 0.85), a, (0, 0.45))); cuts.append(rot(scale(g, 0.85), a, (0, 0.45)))
    return finish(U(*out), U(*cuts))

def _cornhole(cx, cy, w, h, persp=0.0):
    b = poly([(cx - w / 2 + persp, cy - h / 2), (cx + w / 2 - persp, cy - h / 2), (cx + w / 2, cy + h / 2), (cx - w / 2, cy + h / 2)], 0.02)
    hole = ell(cx, cy - h * 0.28, w * 0.17, w * 0.17 * (0.6 if persp else 1.0))
    return b, hole

@design("cornhole_board", "A", "board leaning back, hole up top")
def _():
    b, h = _cornhole(0, 0.02, 0.6, 0.82, 0.12)
    legs = U(line([(-0.24, 0.0), (-0.3, 0.46)], 0.04), line([(0.24, 0.0), (0.3, 0.46)], 0.04))
    return finish(U(b, legs.difference(b.buffer(0.02))), U(h, b.buffer(-0.04).boundary.buffer(0.012)))

@design("cornhole_board", "B", "board flat on, with a stripe")
def _():
    b, h = _cornhole(0, 0, 0.5, 0.96)
    stripe = rect(-0.25, 0.08, 0.25, 0.18, 0)
    return finish(b, U(h, stripe.intersection(b.buffer(-0.04)), cut([(-0.3, 0.06), (0.3, 0.06)], 0.0)))

@design("cornhole_board", "C", "two boards facing off")
def _():
    b1, h1 = _cornhole(-0.24, 0.0, 0.36, 0.7, 0.07)
    b2, h2 = _cornhole(0.26, 0.04, 0.32, 0.62, 0.06)
    return finish(U(b1, b2), U(h1, h2))

def _bag(cx, cy, s, ang=0.0):
    b = poly(smooth([(-0.3, -0.28), (0.0, -0.32), (0.3, -0.28), (0.32, 0.0), (0.3, 0.28), (0.0, 0.32), (-0.3, 0.28), (-0.32, 0.0)], 6))
    st = b.buffer(-0.07).boundary.buffer(0.012)
    return move(rot(scale(b, s), ang), cx, cy), move(rot(scale(st, s), ang), cx, cy)

@design("cornhole_bags", "A", "one bag with stitching")
def _():
    b, s = _bag(0, 0, 1.3, 8)
    return finish(b, s)

@design("cornhole_bags", "B", "a stack of three bags")
def _():
    parts, cuts = [], []
    for cx, cy, a in ((0.0, 0.24, -4), (0.04, 0.0, 8), (-0.04, -0.24, -10)):
        b, s = _bag(cx, cy, 0.7, a)
        b = b.intersection(rect(-0.6, -0.6, 0.6, 0.6, 0)); parts.append(b); cuts.append(s)
    g = parts[0]
    for p in parts[1:]:
        g = U(g.difference(p.buffer(0.03)), p)
    return finish(g, U(*cuts))

@design("cornhole_bags", "C", "bag flying toward the hole")
def _():
    b, s = _bag(0.16, -0.16, 0.75, 20)
    lines = U(*[line([(x, y), (x - 0.24, y + 0.14)], 0.035) for x, y in ((-0.12, 0.0), (-0.06, 0.12), (-0.2, -0.12))])
    hole = ell(-0.2, 0.38, 0.22, 0.08).difference(ell(-0.2, 0.38, 0.14, 0.045))
    return finish(U(b, lines, hole), s)

def _pigskin():
    """An American football: a lens with pointed, slightly rounded tips."""
    lens = circ(0, 0.5, 0.78).intersection(circ(0, -0.5, 0.78))   # wide lens along x
    return lens.buffer(-0.02).buffer(0.02)

@design("football", "A", "American football, pointed ends and laces")
def _():
    ball = _pigskin()
    laces = U(cut([(-0.16, 0.0), (0.16, 0.0)], 0.03), *[cut([(x, -0.065), (x, 0.065)], 0.026) for x in (-0.12, -0.06, 0.0, 0.06, 0.12)])
    stripes = U(cut(arc_pts(-0.08, 0.0, 0.3, 150, 210, 12), 0.032), cut(arc_pts(0.08, 0.0, 0.3, -30, 30, 12), 0.032))
    return finish(rot(ball, -30), rot(U(laces, stripes.intersection(ball.buffer(-0.03))), -30))

@design("football", "B", "soccer ball, classic pattern")
def _():
    ball = circ(0, 0, 0.48)
    P = lambda r, a: (r * math.cos(math.radians(a)), r * math.sin(math.radians(a)))
    def pent(cx, cy, r, a):
        return [(cx + r * math.cos(math.radians(a + i * 72)), cy + r * math.sin(math.radians(a + i * 72))) for i in range(5)]
    angs = [-90 + 72 * i for i in range(5)]
    centre = pent(0, 0, 0.13, -90)
    holes, seams, outer = [poly(centre, 0.008)], [], []
    for a_ in angs:
        cx, cy = P(0.38, a_)
        pts = pent(cx, cy, 0.12, a_ + 180)          # a corner points back at the centre
        outer.append(pts)
        holes.append(poly(pts, 0.008))
        seams.append(cut([P(0.13, a_), pts[0]], 0.024))
    for i in range(5):
        o1, o2 = outer[i], outer[(i + 1) % 5]
        p1, p2 = o1[4], o2[1]                         # the corners that face each other
        mid = ((p1[0] + p2[0]) / 2, (p1[1] + p2[1]) / 2)
        seams += [cut([p1, mid], 0.024), cut([p2, mid], 0.024)]
        L = math.hypot(*mid)
        seams.append(cut([mid, (mid[0] / L * 0.5, mid[1] / L * 0.5)], 0.024))
        # centre edge to the hex corner beside it
        seams.append(cut([centre[i], centre[(i + 1) % 5]], 0.0))
    return finish(ball, U(*holes, *[x for x in seams if not x.is_empty]).intersection(circ(0, 0, 0.445)))

@design("football", "C", "football flying through the uprights")
def _():
    post = U(line([(-0.3, -0.48), (-0.3, -0.02), (0.3, -0.02), (0.3, -0.48)], 0.05), rect(-0.025, -0.02, 0.025, 0.48, 0.01))
    ball = move(rot(U(ell(0, 0, 0.2, 0.12)), -30), 0.02, -0.26)
    lace = move(rot(cut([(-0.06, 0), (0.06, 0)], 0.022), -30), 0.02, -0.26)
    return finish(U(post.difference(ball.buffer(0.03)), ball), lace)

def _stick(ang, cx=0.0, cy=0.0):
    s = U(rect(-0.03, -0.5, 0.03, 0.3, 0.015), poly([(-0.03, 0.26), (0.03, 0.26), (0.2, 0.4), (0.2, 0.48), (-0.03, 0.42)], 0.02))
    tape = U(cut([(-0.05, -0.42), (0.05, -0.42)], 0.016), cut([(-0.05, -0.36), (0.05, -0.36)], 0.016))
    return move(rot(s, ang), cx, cy), move(rot(tape, ang), cx, cy)

@design("hockey_sticks", "A", "two crossed sticks and a puck")
def _():
    s1, t1 = _stick(-28)
    s2, t2 = mirror_x(s1), mirror_x(t1)
    puck = ell(0, 0.42, 0.12, 0.05)
    return finish(U(s1, s2.difference(s1.buffer(0.03)), puck), U(t1, t2))

@design("hockey_sticks", "B", "one stick and a puck")
def _():
    s, t = _stick(-20)
    puck = U(ell(0.3, 0.38, 0.12, 0.05), rect(-0.12 + 0.3, 0.38, 0.12 + 0.3, 0.44, 0), ell(0.3, 0.44, 0.12, 0.05))
    return finish(U(s, puck), U(t, cut([(0.18, 0.4), (0.42, 0.4)], 0.016)))

@design("hockey_sticks", "C", "crossed sticks over a net")
def _():
    net = U(line([(-0.4, 0.46), (-0.4, 0.0), (0.4, 0.0), (0.4, 0.46)], 0.05))
    mesh = U(*[line([(x, 0.0), (x, 0.44)], 0.015) for x in (-0.26, -0.13, 0.0, 0.13, 0.26)], *[line([(-0.4, y), (0.4, y)], 0.015) for y in (0.14, 0.28, 0.42)])
    s1, t1 = _stick(-30, 0, -0.06)
    s2, t2 = mirror_x(s1), mirror_x(t1)
    sticks = U(scale(s1, 0.85), scale(s2, 0.85).difference(scale(s1, 0.85).buffer(0.03)))
    return finish(U(U(net, mesh).difference(sticks.buffer(0.03)), sticks), U(scale(t1, 0.85), scale(t2, 0.85)))

# ── characters & props ───────────────────────────────────────────────────────
def _skull(cx=0, cy=0, s=1.0):
    head = blob([(0, -0.44), (0.24, -0.4), (0.36, -0.2), (0.36, 0.02), (0.26, 0.16), (0.22, 0.3), (0.12, 0.38), (-0.12, 0.38), (-0.22, 0.3), (-0.26, 0.16), (-0.36, 0.02), (-0.36, -0.2), (-0.24, -0.4)], 8)
    eyes = U(ell(-0.15, -0.04, 0.1, 0.11), ell(0.15, -0.04, 0.1, 0.11))
    nose = poly([(0, 0.06), (0.05, 0.16), (-0.05, 0.16)], 0.012)
    teeth = U(*[cut([(x, 0.24), (x, 0.36)], 0.02) for x in (-0.08, 0.0, 0.08)], cut([(-0.14, 0.26), (0.14, 0.26)], 0.02))
    return move(scale(head, s), cx, cy), move(scale(U(eyes, nose, teeth), s), cx, cy)

@design("skull", "A", "round friendly skull")
def _():
    h, c = _skull()
    return finish(h, c)

@design("skull", "B", "skull and crossbones")
def _():
    h, c = _skull(0, -0.1, 0.8)
    def bone(a):
        b = U(rect(-0.4, -0.035, 0.4, 0.035, 0.03), circ(-0.42, -0.04, 0.045), circ(-0.42, 0.04, 0.045), circ(0.42, -0.04, 0.045), circ(0.42, 0.04, 0.045))
        return move(rot(b, a), 0, 0.12)
    bones = U(bone(30), bone(-30).difference(bone(30).buffer(0.03)))
    return finish(U(bones.difference(h.buffer(0.03)), h), c)

@design("skull", "C", "skull wearing a foamy beer head")
def _():
    h, c = _skull(0, 0.08, 0.86)
    foam = U(scallops(-0.34, 0.34, -0.3, 0.1, 5), rect(-0.3, -0.32, 0.3, -0.22, 0.03), circ(0.3, -0.16, 0.05))
    return finish(U(h, foam), U(c, cut([(-0.34, -0.2), (0.34, -0.2)], 0.03)))

@design("hop_head_skull", "A", "skull with a hop cone for a head")
def _():
    from livery_r2 import existing, fit_into
    hop = fit_into(existing("hop"), -0.5, -0.56, 0.5, 0.2)
    h, c = _skull(0, 0.2, 0.78)
    face = h.intersection(rect(-0.5, 0.1, 0.5, 0.6, 0))
    return finish(U(hop.difference(face.buffer(0.03)), face), c.intersection(face.buffer(-0.01)))

@design("hop_head_skull", "B", "skull with a crown of hop leaves")
def _():
    from livery_brew import _leaf
    h, c = _skull(0, 0.08, 0.86)
    leaves = []
    veins = []
    for x, a in ((-0.24, -40), (0.0, 0), (0.24, 40)):
        l, v = _leaf(x, -0.24, 0.36, a)
        leaves.append(l); veins.append(v)
    crown = U(*leaves)
    return finish(U(crown.difference(h.buffer(0.03)), h), U(c, *veins))

@design("hop_head_skull", "C", "hop cone with a skull face cut in")
def _():
    from livery_r2 import existing, fit_into
    hop = fit_into(existing("hop"), -0.44, -0.5, 0.44, 0.5)
    x0, y0, x1, y1 = hop.bounds
    cy = y0 + (y1 - y0) * 0.62
    plate = blob([(0, cy - 0.16), (0.2, cy - 0.12), (0.22, cy + 0.04), (0.14, cy + 0.18), (-0.14, cy + 0.18), (-0.22, cy + 0.04), (-0.2, cy - 0.12)], 6)
    face = U(ell(-0.09, cy - 0.02, 0.06, 0.07), ell(0.09, cy - 0.02, 0.06, 0.07), poly([(0, cy + 0.05), (0.03, cy + 0.11), (-0.03, cy + 0.11)], 0.008), *[cut([(x, cy + 0.13), (x, cy + 0.18)], 0.016) for x in (-0.05, 0.0, 0.05)])
    return finish(U(hop.difference(plate.buffer(0.03)), plate), face)

def _lens_pair(shape, w=0.18, h=0.16, gap=0.08, th=0.045):
    out, holes = [], []
    for s in (-1, 1):
        cx = s * (gap / 2 + w)
        if shape == "round":
            o, i = circ(cx, 0, w), circ(cx, 0, w - th)
        elif shape == "square":
            o, i = rect(cx - w, -h, cx + w, h, 0.06), rect(cx - w + th, -h + th, cx + w - th, h - th, 0.04)
        else:  # aviator
            pts = [(cx - s * w, -h), (cx + s * w, -h), (cx + s * w * 0.9, h * 0.4), (cx, h), (cx - s * w * 0.8, h * 0.5)]
            o = poly(pts, 0.06); i = o.buffer(-th)
        out.append(o); holes.append(i)
    return U(*out), U(*holes)

@design("eyeglasses", "A", "round specs")
def _():
    o, i = _lens_pair("round", 0.2)
    bridge = line(arc_pts(0, 0.02, 0.06, 200, 340, 8), 0.04)
    arms = U(rect(-0.5, -0.04, -0.4, 0.0, 0.01), rect(0.4, -0.04, 0.5, 0.0, 0.01))
    return finish(U(o, bridge, arms), U(i, cut(arc_pts(-0.24, 0, 0.12, 200, 250, 6), 0.025)))

@design("eyeglasses", "B", "thick square frames")
def _():
    o, i = _lens_pair("square", 0.2, 0.15, 0.08, 0.06)
    bridge = rect(-0.06, -0.08, 0.06, -0.03, 0.02)
    return finish(U(o, bridge), U(i, cut([(-0.34, -0.06), (-0.28, 0.0)], 0.025)))

@design("eyeglasses", "C", "aviators")
def _():
    o, i = _lens_pair("aviator", 0.2, 0.16, 0.06, 0.035)
    bar = rect(-0.12, -0.17, 0.12, -0.14, 0.01)
    return finish(U(o, bar), i)

@design("safety_goggles", "A", "lab goggles with a strap")
def _():
    body = blob([(-0.36, -0.14), (0.0, -0.18), (0.36, -0.14), (0.4, 0.04), (0.3, 0.16), (0.08, 0.14), (0.0, 0.08), (-0.08, 0.14), (-0.3, 0.16), (-0.4, 0.04)], 8)
    lens = body.buffer(-0.05)
    strap = U(rect(-0.5, -0.06, -0.38, 0.06, 0.02), rect(0.38, -0.06, 0.5, 0.06, 0.02))
    return finish(U(body, strap), U(lens.difference(cut([(0, -0.2), (0, 0.2)], 0.04)), cut([(-0.24, -0.08), (-0.14, 0.04)], 0.025)))

@design("safety_goggles", "B", "goggles with side vents")
def _():
    body = rect(-0.4, -0.16, 0.4, 0.16, 0.12)
    lens = rect(-0.33, -0.1, 0.33, 0.1, 0.08)
    vents = U(*[circ(x, y, 0.018) for x in (-0.37, 0.37) for y in (-0.06, 0.0, 0.06)])
    strap = U(rect(-0.5, -0.05, -0.4, 0.05, 0.02), rect(0.4, -0.05, 0.5, 0.05, 0.02))
    return finish(U(body, strap), U(lens, vents, cut([(-0.2, -0.06), (-0.12, 0.04)], 0.025)))

@design("safety_goggles", "C", "goggles pushed up on a band")
def _():
    band = line(arc_pts(0, 0.5, 0.56, 200, 340, 30), 0.06)
    o, i = _lens_pair("round", 0.16, gap=0.06)
    o, i = move(o, 0, -0.02), move(i, 0, -0.02)
    return finish(U(band.difference(o.buffer(0.03)), o), U(i, cut([(-0.06, -0.02), (0.06, -0.02)], 0.0)))

@design("hat", "A", "brimmed hat with a band")
def _():
    crown = poly(smooth([(-0.24, 0.1), (-0.26, -0.18), (-0.14, -0.3), (0.0, -0.24), (0.14, -0.3), (0.26, -0.18), (0.24, 0.1)], 6, False) + [(0.24, 0.12), (-0.24, 0.12)], 0.02)
    brim = ell(0, 0.14, 0.48, 0.1)
    return finish(U(crown, brim), U(cut([(-0.3, 0.02), (0.3, 0.02)], 0.06).intersection(crown.buffer(-0.02)).difference(cut([(-0.3, 0.02), (0.3, 0.02)], 0.0)), brim.boundary.buffer(GAP / 2).intersection(crown)))

@design("hat", "B", "beanie with a pom-pom")
def _():
    body = U(circ(0, 0.08, 0.32).intersection(rect(-0.5, -0.5, 0.5, 0.2, 0)), rect(-0.34, 0.16, 0.34, 0.36, 0.06))
    pom = circ(0, -0.3, 0.12)
    ribs = U(*[cut([(x, 0.2), (x, 0.34)], 0.022) for x in (-0.24, -0.12, 0.0, 0.12, 0.24)])
    return finish(U(body, pom), U(ribs, cut([(-0.4, 0.17), (0.4, 0.17)], 0.025)))

@design("hat", "C", "trucker cap, side on")
def _():
    crown = poly(smooth([(-0.32, 0.12), (-0.34, -0.06), (-0.2, -0.24), (0.04, -0.28), (0.24, -0.18), (0.3, 0.0), (0.3, 0.12)], 6, False) + [(-0.32, 0.12)], 0.0)
    bill = poly(smooth([(0.24, 0.06), (0.4, 0.06), (0.5, 0.14), (0.4, 0.18), (0.22, 0.14)], 5), 0.0)
    mesh = U(*[circ(x, y, 0.015) for x in (-0.24, -0.16, -0.08) for y in (-0.08, 0.0, 0.08)])
    button = circ(0.0, -0.3, 0.03)
    return finish(U(crown, bill, button), U(mesh, cut([(-0.04, -0.26), (-0.06, 0.12)], 0.022), bill.boundary.buffer(GAP / 2).intersection(crown)))

def _hardhat():
    dome = circ(0, 0.12, 0.38).intersection(rect(-0.5, -0.5, 0.5, 0.12, 0))
    brim = rect(-0.48, 0.1, 0.48, 0.18, 0.04)
    ridge = rect(-0.06, -0.27, 0.06, 0.1, 0.03)
    return U(dome, brim), ridge

@design("hardhat", "A", "hard hat with a ridge")
def _():
    g, ridge = _hardhat()
    return finish(g, U(ridge.boundary.buffer(GAP / 2).intersection(g.buffer(-0.02)), cut([(-0.5, 0.11), (0.5, 0.11)], 0.025)))

@design("hardhat", "B", "hard hat with a sticker star")
def _():
    g, ridge = _hardhat()
    from livery_symbols import _star
    return finish(g, U(_star(-0.16, -0.02, 0.09), cut([(-0.5, 0.11), (0.5, 0.11)], 0.025), cut([(0.04, -0.24), (0.04, 0.1)], 0.022)))

@design("hardhat", "C", "hard hat with a headlamp for the cave")
def _():
    g, ridge = _hardhat()
    lamp = U(rect(-0.1, -0.12, 0.1, 0.04, 0.03))
    beam = poly([(0.1, -0.08), (0.5, -0.24), (0.5, 0.08), (0.1, 0.0)], 0.0)
    beam_lines = U(*[line([(0.16, y0), (0.48, y1)], 0.03) for y0, y1 in ((-0.08, -0.22), (-0.04, -0.07), (0.0, 0.08))])
    return finish(U(g, lamp, beam_lines), U(lamp.buffer(-0.035), cut([(-0.5, 0.11), (0.5, 0.11)], 0.025)))

GAME_ORDER = ["dartboard", "dart", "cornhole_board", "cornhole_bags", "football", "hockey_sticks"]
PROP_ORDER = ["skull", "hop_head_skull", "eyeglasses", "safety_goggles", "hat", "hardhat"]
GAME_NAMES = {"dartboard": "Dartboard", "dart": "Dart", "cornhole_board": "Cornhole board", "cornhole_bags": "Cornhole bags",
              "football": "Football", "hockey_sticks": "Hockey sticks", "skull": "Skull", "hop_head_skull": "Hop-head skull",
              "eyeglasses": "Eyeglasses", "safety_goggles": "Safety goggles", "hat": "Hat", "hardhat": "Hard hat"}


GAME_FINAL = [
    ("dartboard", "Dartboard", "dartboard", "C"), ("dart", "Dart", "dart", "A"), ("cornhole_board", "Cornhole board", "cornhole_board", "A"),
    ("cornhole_bags", "Cornhole bag", "cornhole_bags", "A"), ("cornhole_bag_stack", "Cornhole bags", "cornhole_bags", "B"),
    ("football", "Football", "football", "A"), ("soccer_ball", "Soccer ball", "football", "B"), ("football_goal", "Field goal", "football", "C"),
    ("hockey_sticks", "Hockey sticks", "hockey_sticks", "A"),
    ("skull", "Skull", "skull", "A"), ("skull_bones", "Skull and crossbones", "skull", "B"), ("skull_foam", "Foamy skull", "skull", "C"),
    ("hop_head_skull", "Hop-head skull", "hop_head_skull", "A"), ("hop_crown_skull", "Hop-crown skull", "hop_head_skull", "B"), ("hop_skull_face", "Hop with a face", "hop_head_skull", "C"),
    ("eyeglasses", "Round specs", "eyeglasses", "A"), ("eyeglasses_square", "Square frames", "eyeglasses", "B"), ("aviators", "Aviators", "eyeglasses", "C"),
    ("safety_goggles", "Lab goggles", "safety_goggles", "A"), ("goggles_vents", "Vented goggles", "safety_goggles", "B"), ("goggles_band", "Goggles on a band", "safety_goggles", "C"),
    ("hat", "Brimmed hat", "hat", "A"), ("beanie", "Beanie", "hat", "B"), ("trucker_cap", "Trucker cap", "hat", "C"),
    ("hardhat", "Hard hat", "hardhat", "A"), ("hardhat_star", "Hard hat, star", "hardhat", "B"), ("hardhat_lamp", "Hard hat, headlamp", "hardhat", "C"),
]
