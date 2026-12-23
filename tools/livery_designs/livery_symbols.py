# livery_symbols.py — the SYMBOLS livery set (flag, compass, anchor, web, beehive, bridges), three designs each.
from vk import *
from livery_brew import design, D

def _water(y, w=1.0, amp=0.025, n=4, th=0.05):
    return line([(-0.5 * w + i / 30 * w, y + amp * math.sin(i / 30 * math.pi * 2 * n)) for i in range(31)], th)

def _star(cx, cy, r, k=0.45, pts=5):
    return poly([(cx + (r if i % 2 == 0 else r * k) * math.cos(-math.pi / 2 + i * math.pi / pts), cy + (r if i % 2 == 0 else r * k) * math.sin(-math.pi / 2 + i * math.pi / pts)) for i in range(pts * 2)], 0.008)

# ── flag ─────────────────────────────────────────────────────────────────────
@design("flag", "A", "pennant flying from a pole")
def _():
    pole = U(rect(-0.4, -0.46, -0.34, 0.5, 0.02), circ(-0.37, -0.47, 0.05))
    pen = poly(smooth([(-0.34, -0.4), (0.0, -0.3), (0.3, -0.2), (0.48, -0.12), (0.26, -0.06), (-0.04, 0.02), (-0.34, 0.08)], 6), 0.0)
    return finish(U(pole, pen))

@design("flag", "B", "waving banner with a star")
def _():
    pole = U(rect(-0.44, -0.46, -0.38, 0.5, 0.02), circ(-0.41, -0.47, 0.05))
    top = [(-0.38 + i / 20 * 0.86, -0.38 + 0.06 * math.sin(i / 20 * math.pi * 2)) for i in range(21)]
    bot = [(x, y + 0.42) for x, y in reversed(top)]
    flag = poly(top + bot, 0.02)
    return finish(U(pole, flag), _star(0.05, -0.17, 0.12))

@design("flag", "C", "string of bunting")
def _():
    string = line(smooth([(-0.5, -0.3), (-0.2, -0.18), (0.2, -0.18), (0.5, -0.3)], 8, False), 0.03)
    flags = U(*[poly([(x - 0.11, y), (x + 0.11, y), (x, y + 0.32)], 0.02) for x, y in [(-0.33, -0.24), (0.0, -0.19), (0.33, -0.24)]])
    return finish(U(string, flags), U(*[circ(x, y + 0.1, 0.03) for x, y in [(-0.33, -0.24), (0.0, -0.19), (0.33, -0.24)]]))

# ── compass ──────────────────────────────────────────────────────────────────
def _rose(r, r2, k=0.18):
    big = U(*[poly([(0, -r), (k * r, 0), (0, 0), (-k * r, 0)], 0.005) for _ in [0]])
    pts = []
    for i in range(16):
        a = -math.pi / 2 + i * math.pi / 8
        rr = r if i % 4 == 0 else (r2 if i % 2 == 0 else r * 0.22)
        pts.append((rr * math.cos(a), rr * math.sin(a)))
    return poly(pts, 0.006)

@design("compass", "A", "compass rose in a ring")
def _():
    ring = circ(0, 0, 0.4).difference(circ(0, 0, 0.33))
    rose = _rose(0.5, 0.3)
    halves = U(*[cut([(0, 0), (0.5 * math.cos(-math.pi / 2 + i * math.pi / 2), 0.5 * math.sin(-math.pi / 2 + i * math.pi / 2))], 0.02) for i in range(4)])
    return finish(U(ring, rose), U(halves, circ(0, 0, 0.04)))

@design("compass", "B", "pocket compass with a needle")
def _():
    case = U(circ(0, 0.04, 0.42), rect(-0.06, -0.48, 0.06, -0.34, 0.02), circ(0, -0.47, 0.05).difference(circ(0, -0.47, 0.022)))
    face = circ(0, 0.04, 0.32)
    needle = U(poly([(0, -0.24), (0.07, 0.04), (0, 0.04), (-0.07, 0.04)], 0.005), poly([(0, 0.32), (0.07, 0.04), (-0.07, 0.04)], 0.005).difference(poly([(0, 0.26), (0.04, 0.08), (-0.04, 0.08)])))
    ticks = U(*[cut([(0.26 * math.cos(a), 0.04 + 0.26 * math.sin(a)), (0.3 * math.cos(a), 0.04 + 0.3 * math.sin(a))], 0.02) for a in [i * math.pi / 4 for i in range(8)]])
    return finish(case, U(face.difference(U(needle, ticks.symmetric_difference(ticks))), circ(0, 0.04, 0.025)))

@design("compass", "C", "four-point star with N")
def _():
    st = poly([(0, -0.5), (0.1, -0.1), (0.4, 0), (0.1, 0.1), (0, 0.5), (-0.1, 0.1), (-0.4, 0), (-0.1, -0.1)], 0.01)
    ring = circ(0, 0, 0.27).difference(circ(0, 0, 0.21))
    return finish(U(st, ring), U(cut([(0, -0.5), (0, 0.5)], 0.02), circ(0, 0, 0.035)))

# ── anchor ───────────────────────────────────────────────────────────────────
def _anchor():
    shank = rect(-0.045, -0.34, 0.045, 0.38, 0.02)
    ring = circ(0, -0.4, 0.09).difference(circ(0, -0.4, 0.045))
    stock = rect(-0.24, -0.26, 0.24, -0.19, 0.035)
    arms = line(arc_pts(0, 0.04, 0.36, 15, 165, 30), 0.08)
    flukes = U(poly([(0.36, 0.12), (0.46, 0.04), (0.42, 0.22)], 0.01), poly([(-0.36, 0.12), (-0.46, 0.04), (-0.42, 0.22)], 0.01))
    crown = circ(0, 0.4, 0.06)
    return U(shank, ring, stock, arms, flukes, crown)

@design("anchor", "A", "classic anchor")
def _():
    return finish(_anchor())

@design("anchor", "B", "anchor with a rope wrapped round")
def _():
    a = _anchor()
    rope = line(smooth([(0.0, -0.32), (0.14, -0.28), (0.12, -0.12), (-0.12, -0.04), (-0.12, 0.08), (0.12, 0.16), (0.2, 0.3), (0.32, 0.36)], 8, False), 0.04)
    return finish(U(a.difference(rope.buffer(0.03)), rope))

@design("anchor", "C", "anchor in a round badge")
def _():
    badge = circ(0, 0, 0.48)
    a = scale(_anchor(), 0.68)
    return finish(badge.difference(a.buffer(0.03)).union(a).difference(cut(arc_pts(0, 0, 0.42, 0, 360, 64), 0.02)))

# ── spiderweb ────────────────────────────────────────────────────────────────
def _web(cx, cy, r, a0, a1, spokes, rings, th=0.03):
    g = []
    for i in range(spokes + 1):
        a = math.radians(a0 + (a1 - a0) * i / spokes)
        g.append(line([(cx, cy), (cx + r * math.cos(a), cy + r * math.sin(a))], th))
    for k in range(1, rings + 1):
        rr = r * k / rings
        pts = []
        for i in range(spokes + 1):
            a = math.radians(a0 + (a1 - a0) * i / spokes)
            pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
        # sag each strand a little toward the centre
        sag = []
        for i in range(len(pts) - 1):
            mx, my = (pts[i][0] + pts[i + 1][0]) / 2, (pts[i][1] + pts[i + 1][1]) / 2
            sag += [pts[i], (cx + (mx - cx) * 0.9, cy + (my - cy) * 0.9)]
        sag.append(pts[-1])
        g.append(line(sag, th * 0.85))
    return U(*g)

@design("spiderweb", "A", "corner web")
def _():
    return finish(_web(-0.48, -0.48, 1.0, 0, 90, 5, 5, 0.035))

@design("spiderweb", "B", "round web")
def _():
    return finish(_web(0, 0, 0.5, 0, 360, 10, 4, 0.03))

@design("spiderweb", "C", "web with a spider hanging")
def _():
    w = _web(-0.48, -0.48, 0.95, 0, 90, 5, 4, 0.032)
    thread = line([(0.26, -0.48), (0.26, 0.12)], 0.025)
    spider = U(circ(0.26, 0.2, 0.08), circ(0.26, 0.08, 0.05), *[line([(0.26, 0.18), (0.26 + s * 0.16, 0.12 + k * 0.08), (0.26 + s * 0.2, 0.2 + k * 0.08)], 0.025) for s in (-1, 1) for k in (-1, 0, 1)])
    return finish(U(w.difference(spider.buffer(0.04)), thread, spider))

# ── beehive ──────────────────────────────────────────────────────────────────
@design("beehive", "A", "straw skep with a little door")
def _():
    skep = U(ell(0, 0.04, 0.4, 0.44).intersection(rect(-0.5, -0.5, 0.5, 0.4, 0)), rect(-0.44, 0.36, 0.44, 0.46, 0.03))
    bands = U(*[cut([(-0.5, y), (0.5, y)], 0.028) for y in (-0.22, -0.08, 0.06, 0.2)])
    door = ell(0, 0.33, 0.08, 0.06).union(rect(-0.08, 0.33, 0.08, 0.38, 0))
    return finish(skep, U(bands, door, cut([(-0.5, 0.35), (0.5, 0.35)], 0.025)))

@design("beehive", "B", "stacked box hive with a roof")
def _():
    roof = poly([(-0.44, -0.3), (0, -0.48), (0.44, -0.3), (0.44, -0.24), (-0.44, -0.24)], 0.02)
    boxes = U(*[rect(-0.36, y, 0.36, y + 0.2, 0.02) for y in (-0.22, 0.0, 0.22)])
    stand = U(rect(-0.4, 0.42, 0.4, 0.46, 0.01), rect(-0.34, 0.4, -0.28, 0.5, 0.01), rect(0.28, 0.4, 0.34, 0.5, 0.01))
    handles = U(*[rect(-0.08, y + 0.08, 0.08, y + 0.12, 0.02) for y in (-0.22, 0.0)])
    door = rect(-0.12, 0.34, 0.12, 0.4, 0.01)
    return finish(U(roof, boxes, stand), U(handles, door, cut([(-0.5, -0.01), (0.5, -0.01)], 0.024), cut([(-0.5, 0.21), (0.5, 0.21)], 0.024)))

@design("beehive", "C", "skep with bees buzzing round")
def _():
    skep = U(ell(0.0, 0.12, 0.3, 0.34).intersection(rect(-0.5, -0.5, 0.5, 0.42, 0)), rect(-0.34, 0.38, 0.34, 0.46, 0.03))
    bands = U(*[cut([(-0.5, y), (0.5, y)], 0.026) for y in (-0.06, 0.08, 0.22)])
    door = ell(0, 0.36, 0.06, 0.05)
    def bee(x, y):
        return U(ell(x, y, 0.05, 0.035), ell(x - 0.01, y - 0.05, 0.03, 0.025))
    bees = U(bee(-0.36, -0.3), bee(0.34, -0.22), bee(0.08, -0.42))
    trail = U(*[circ(-0.26 + i * 0.07, -0.36 + 0.05 * math.sin(i), 0.016) for i in range(4)])
    return finish(U(skep, bees, trail), U(bands, door))

# ── bridges ──────────────────────────────────────────────────────────────────
@design("bridge", "A", "simple arched footbridge over water")
def _():
    deck = line(arc_pts(0, 0.62, 0.62, 225, 315, 30), 0.08)
    rail = line(arc_pts(0, 0.62, 0.62, 225, 315, 30), 0.03)
    rail = move(rail, 0, -0.16)
    posts = U(*[line([(x, 0.62 - math.sqrt(0.62 ** 2 - x * x) - 0.17), (x, 0.62 - math.sqrt(0.62 ** 2 - x * x))], 0.03) for x in (-0.36, -0.18, 0.0, 0.18, 0.36)])
    return finish(U(deck, rail, posts, _water(0.36, 1.0, 0.025), _water(0.46, 0.7, 0.02, 3, 0.04)))

@design("bridge", "B", "truss bridge")
def _():
    deck = rect(-0.5, 0.06, 0.5, 0.14, 0.02)
    top = rect(-0.36, -0.24, 0.36, -0.18, 0.02)
    ends = U(line([(-0.5, 0.1), (-0.36, -0.21)], 0.06), line([(0.5, 0.1), (0.36, -0.21)], 0.06))
    web = U(*[line([(x, 0.1), (x + 0.18, -0.21)], 0.035) for x in (-0.36, 0.0)], *[line([(x, -0.21), (x + 0.18, 0.1)], 0.035) for x in (-0.18, 0.18)], *[line([(x, -0.21), (x, 0.1)], 0.03) for x in (-0.18, 0.0, 0.18)])
    piers = U(rect(-0.5, 0.14, -0.4, 0.4, 0.02), rect(0.4, 0.14, 0.5, 0.4, 0.02))
    return finish(U(deck, top, ends, web, piers, _water(0.38, 0.8, 0.02, 3, 0.045)))

@design("bridge", "C", "plank footbridge with railings")
def _():
    deck = rect(-0.5, 0.1, 0.5, 0.18, 0.02)
    rails = U(rect(-0.5, -0.16, 0.5, -0.11, 0.02), rect(-0.5, -0.02, 0.5, 0.02, 0.015))
    posts = U(*[rect(x - 0.025, -0.18, x + 0.025, 0.12, 0.01) for x in (-0.45, -0.15, 0.15, 0.45)])
    legs = U(*[rect(x - 0.025, 0.18, x + 0.025, 0.34, 0.01) for x in (-0.3, 0.3)])
    return finish(U(deck, rails, posts, legs, _water(0.38, 1.0, 0.025, 4, 0.05)), U(*[cut([(x, 0.08), (x, 0.2)], 0.018) for x in (-0.3, -0.1, 0.1, 0.3)]))

@design("bridge_modern", "A", "cable-stayed, one tall pylon")
def _():
    deck = rect(-0.5, 0.14, 0.5, 0.21, 0.02)
    pylon = poly([(-0.05, -0.5), (0.05, -0.5), (0.08, 0.4), (-0.08, 0.4)], 0.02)
    cables = U(*[line([(0, -0.4 + i * 0.06), (s * (0.12 + i * 0.09), 0.15)], 0.02) for s in (-1, 1) for i in range(4)])
    return finish(U(deck, pylon, cables, _water(0.38, 1.0, 0.02, 4, 0.04)))

@design("bridge_modern", "B", "steel tied-arch bridge")
def _():
    deck = rect(-0.5, 0.12, 0.5, 0.2, 0.02)
    arch = line(arc_pts(0, 0.62, 0.7, 225, 315, 30), 0.07)
    hangers = U(*[line([(x, 0.62 - math.sqrt(0.7 ** 2 - x * x)), (x, 0.14)], 0.022) for x in (-0.3, -0.18, -0.06, 0.06, 0.18, 0.3)])
    piers = U(rect(-0.44, 0.2, -0.34, 0.42, 0.02), rect(0.34, 0.2, 0.44, 0.42, 0.02))
    return finish(U(deck, arch, hangers, piers))

@design("bridge_modern", "C", "sleek girder on tall piers")
def _():
    deck = rect(-0.5, -0.06, 0.5, 0.06, 0.03)
    piers = U(*[poly([(x - 0.06, 0.06), (x + 0.06, 0.06), (x + 0.04, 0.46), (x - 0.04, 0.46)], 0.02) for x in (-0.25, 0.25)])
    lights = U(*[circ(x, -0.12, 0.022) for x in (-0.4, -0.2, 0.0, 0.2, 0.4)])
    poles = U(*[line([(x, -0.06), (x, -0.12)], 0.016) for x in (-0.4, -0.2, 0.0, 0.2, 0.4)])
    return finish(U(deck, piers, lights, poles, _water(0.42, 1.0, 0.02, 5, 0.04)), cut([(-0.5, 0.0), (0.5, 0.0)], 0.02))

def _covered(x0, x1, base, h, roof=0.14):
    body = rect(x0, base - h, x1, base, 0.02)
    rf = poly([(x0 - 0.04, base - h + 0.01), ((x0 + x1) / 2, base - h - roof), (x1 + 0.04, base - h + 0.01)], 0.02)
    return U(body, rf)

@design("bridge_covered", "A", "covered bridge with its portal")
def _():
    b = _covered(-0.46, 0.46, 0.16, 0.32, 0.22)
    portal = U(rect(-0.14, -0.06, 0.14, 0.16, 0.0), circ(0, -0.06, 0.14).intersection(rect(-0.2, -0.3, 0.2, -0.06, 0)))
    boards = U(*[cut([(x, -0.16), (x, 0.16)], 0.018) for x in (-0.36, -0.28, -0.2, 0.2, 0.28, 0.36)])
    banks = U(poly([(-0.5, 0.16), (-0.32, 0.16), (-0.42, 0.3), (-0.5, 0.3)]), poly([(0.5, 0.16), (0.32, 0.16), (0.42, 0.3), (0.5, 0.3)]))
    return finish(U(b, banks, _water(0.36, 0.7, 0.02, 3, 0.04)), U(portal, boards, cut([(-0.5, -0.17), (0.5, -0.17)], 0.02)))

@design("bridge_covered", "B", "long covered bridge with windows")
def _():
    b = _covered(-0.5, 0.5, 0.06, 0.24, 0.18)
    wins = U(*[rect(x - 0.05, -0.12, x + 0.05, -0.04, 0.01) for x in (-0.3, -0.1, 0.1, 0.3)])
    piers = U(*[rect(x - 0.04, 0.06, x + 0.04, 0.34, 0.01) for x in (-0.25, 0.25)])
    return finish(U(b, piers, _water(0.36, 1.0, 0.02, 4, 0.045)), U(wins, cut([(-0.5, 0.0), (0.5, 0.0)], 0.02)))

@design("bridge_covered", "C", "covered bridge over a stream, front on")
def _():
    body = rect(-0.3, -0.12, 0.3, 0.2, 0.02)
    rf = poly([(-0.36, -0.1), (0, -0.4), (0.36, -0.1)], 0.02)
    portal = U(rect(-0.16, 0.0, 0.16, 0.2, 0.0), circ(0, 0.0, 0.16).intersection(rect(-0.2, -0.2, 0.2, 0.0, 0)))
    boards = U(*[cut([(x, -0.12), (x, 0.2)], 0.018) for x in (-0.24, 0.24)])
    return finish(U(body, rf, _water(0.32, 1.0, 0.025, 3, 0.05), _water(0.44, 0.7, 0.02, 3, 0.04)), U(portal, boards, cut([(-0.2, -0.16), (0.2, -0.16)], 0.02)))

@design("bridge_suspension", "A", "two towers and the main cable")
def _():
    deck = rect(-0.5, 0.16, 0.5, 0.22, 0.015)
    towers = U(*[U(rect(x - 0.06, -0.46, x - 0.025, 0.38, 0.01), rect(x + 0.025, -0.46, x + 0.06, 0.38, 0.01), rect(x - 0.06, -0.3, x + 0.06, -0.26, 0.005), rect(x - 0.06, -0.06, x + 0.06, -0.02, 0.005)) for x in (-0.24, 0.24)])
    cable = line([(-0.5, 0.0)] + [(-0.24 + 0.48 * i / 20, -0.44 + 0.5 * (1 - ((i / 10) - 1) ** 2) * 0.92) for i in range(21)] + [(0.5, 0.0)], 0.025)
    hang = U(*[line([(x, -0.44 + 0.46 * (1 - ((x + 0.24) / 0.24 - 1) ** 2)), (x, 0.17)], 0.015) for x in (-0.16, -0.08, 0.0, 0.08, 0.16)])
    return finish(U(deck, towers, cable, hang, _water(0.42, 1.0, 0.02, 5, 0.04)))

@design("bridge_suspension", "B", "one tower, cables swooping down")
def _():
    deck = rect(-0.5, 0.18, 0.5, 0.24, 0.015)
    tower = U(rect(-0.07, -0.48, -0.03, 0.42, 0.01), rect(0.03, -0.48, 0.07, 0.42, 0.01), rect(-0.07, -0.3, 0.07, -0.26, 0.005))
    cables = U(line(smooth([(-0.05, -0.46), (-0.25, -0.12), (-0.5, 0.08)], 8, False), 0.025), line(smooth([(0.05, -0.46), (0.25, -0.12), (0.5, 0.08)], 8, False), 0.025))
    hang = U(*[line([(x, -0.46 + 0.5 * abs(x) / 0.5 * 1.0 + 0.02), (x, 0.19)], 0.014) for x in (-0.4, -0.3, -0.2, 0.2, 0.3, 0.4)])
    return finish(U(deck, tower, cables, hang, _water(0.42, 1.0, 0.02, 5, 0.04)))

@design("bridge_suspension", "C", "suspension bridge in a round badge")
def _():
    badge = circ(0, 0, 0.48)
    inner = circ(0, 0, 0.4)
    deck = rect(-0.4, 0.1, 0.4, 0.15, 0.01)
    towers = U(*[rect(x - 0.03, -0.34, x + 0.03, 0.4, 0.01) for x in (-0.18, 0.18)])
    cable = line([(-0.4, -0.04)] + [(-0.18 + 0.36 * i / 20, -0.32 + 0.38 * (1 - ((i / 10) - 1) ** 2) * 0.9) for i in range(21)] + [(0.4, -0.04)], 0.022)
    art = U(deck, towers, cable)
    return finish(badge.difference(inner.difference(art)).union(art.intersection(inner)), cut([(-0.4, 0.28), (0.4, 0.28)], 0.02))

def _stone_arch(cx, base, span, rise, top, th=0.13):
    outer = circ(cx, base, span / 2 + th)
    hole = circ(cx, base, span / 2).union(rect(cx - span / 2, base, cx + span / 2, 0.6, 0))
    body = rect(cx - span / 2 - th - 0.06, top, cx + span / 2 + th + 0.06, base + 0.4, 0.0).difference(hole)
    vous = U(*[cut([(cx + (span / 2 + 0.01) * math.cos(math.radians(a)), base - (span / 2 + 0.01) * math.sin(math.radians(a))),
                    (cx + (span / 2 + th) * math.cos(math.radians(a)), base - (span / 2 + th) * math.sin(math.radians(a)))], 0.02) for a in range(15, 180, 22)])
    return body, vous

@design("bridge_stone_arch", "A", "one stone arch, keystones showing")
def _():
    body, vous = _stone_arch(0, 0.2, 0.48, 0.24, -0.24)
    body = body.intersection(rect(-0.5, -0.24, 0.5, 0.36, 0))
    courses = U(cut([(-0.5, -0.12), (-0.38, -0.12)], 0.02), cut([(0.38, -0.12), (0.5, -0.12)], 0.02), cut([(-0.5, 0.06), (-0.4, 0.06)], 0.02), cut([(0.4, 0.06), (0.5, 0.06)], 0.02))
    return finish(U(body, _water(0.44, 0.6, 0.02, 3, 0.04)), U(vous, courses, cut([(-0.5, -0.2), (0.5, -0.2)], 0.02)))

@design("bridge_stone_arch", "B", "three-arch stone viaduct")
def _():
    deck = rect(-0.5, -0.24, 0.5, 0.36, 0.0)
    holes = U(*[circ(x, 0.14, 0.11).union(rect(x - 0.11, 0.14, x + 0.11, 0.5, 0)) for x in (-0.3, 0.0, 0.3)])
    vous = U(*[U(*[cut([(x + 0.12 * math.cos(math.radians(a)), 0.14 - 0.12 * math.sin(math.radians(a))), (x + 0.2 * math.cos(math.radians(a)), 0.14 - 0.2 * math.sin(math.radians(a)))], 0.018) for a in range(20, 180, 32)]) for x in (-0.3, 0.0, 0.3)])
    return finish(U(deck.difference(holes), _water(0.44, 1.0, 0.02, 4, 0.04)), U(vous, cut([(-0.5, -0.18), (0.5, -0.18)], 0.02)))

@design("bridge_stone_arch", "C", "humpback bridge over a stream")
def _():
    top = [(-0.5, 0.06), (-0.3, -0.1), (0.0, -0.2), (0.3, -0.1), (0.5, 0.06)]
    body = poly(smooth(top, 8, False) + [(0.5, 0.34), (-0.5, 0.34)], 0.0)
    hole = circ(0, 0.3, 0.24).union(rect(-0.24, 0.3, 0.24, 0.6, 0))
    stones = U(*[cut([(0.25 * math.cos(math.radians(a)), 0.3 - 0.25 * math.sin(math.radians(a))), (0.36 * math.cos(math.radians(a)), 0.3 - 0.36 * math.sin(math.radians(a)))], 0.02) for a in range(15, 180, 24)])
    parapet = line(smooth([(-0.5, 0.0), (-0.3, -0.16), (0.0, -0.26), (0.3, -0.16), (0.5, 0.0)], 8, False), 0.04)
    return finish(U(body.difference(hole), parapet, _water(0.42, 0.6, 0.02, 3, 0.04)), U(stones, cut(smooth([(-0.5, 0.04), (-0.3, -0.12), (0.0, -0.22), (0.3, -0.12), (0.5, 0.04)], 8, False), 0.02)))

SYMBOL_ORDER = ["flag", "compass", "anchor", "spiderweb", "beehive", "bridge", "bridge_modern", "bridge_covered", "bridge_suspension", "bridge_stone_arch"]
SYMBOL_NAMES = {"flag": "Flag", "compass": "Compass", "anchor": "Anchor", "spiderweb": "Spiderweb", "beehive": "Beehive",
                "bridge": "Bridge", "bridge_modern": "Modern bridge", "bridge_covered": "Covered bridge",
                "bridge_suspension": "Suspension bridge", "bridge_stone_arch": "Stone arch bridge"}

# Final symbol picks (12-22).
SYMBOL_FINAL = [
    ("flag", "Flag", "flag", "A"), ("flag_banner", "Banner flag", "flag", "B"), ("bunting", "Bunting", "flag", "C"),
    ("compass", "Compass rose", "compass", "A"), ("compass_pocket", "Pocket compass", "compass", "B"), ("compass_star", "Compass star", "compass", "C"),
    ("anchor", "Anchor", "anchor", "A"), ("anchor_rope", "Anchor and rope", "anchor", "B"), ("anchor_badge", "Anchor badge", "anchor", "C"),
    ("spiderweb", "Corner web", "spiderweb", "A"), ("spiderweb_round", "Round web", "spiderweb", "B"), ("spiderweb_spider", "Web and spider", "spiderweb", "C"),
    ("beehive", "Box hive", "beehive", "B"), ("beehive_bees", "Skep and bees", "beehive", "C"),
    ("bridge", "Truss bridge", "bridge", "B"), ("bridge_footbridge", "Footbridge", "bridge", "C"),
    ("bridge_modern", "Arch bridge", "bridge_modern", "B"), ("bridge_girder", "Girder bridge", "bridge_modern", "C"),
    ("bridge_covered", "Covered bridge", "bridge_covered", "C"),
    ("bridge_suspension", "Suspension bridge", "bridge_suspension", "B"),
    ("bridge_stone_arch", "Stone arch bridge", "bridge_stone_arch", "C"),
]
