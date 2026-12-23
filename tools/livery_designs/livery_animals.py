# livery_animals.py — the ANIMAL livery symbols, three designs each (12-22).
# Drawn as smooth curves through hand-placed points, details cut as gaps.
from vk import *
from livery_brew import design, D

# ── paw ──────────────────────────────────────────────────────────────────────
def _paw(cx, cy, s, claws=False):
    pad = blob([(0, -0.02), (0.16, 0.04), (0.24, 0.2), (0.16, 0.32), (0, 0.28), (-0.16, 0.32), (-0.24, 0.2), (-0.16, 0.04)])
    toes = U(ell(-0.3, -0.08, 0.09, 0.12, -20), ell(-0.11, -0.25, 0.1, 0.13, -6), ell(0.11, -0.25, 0.1, 0.13, 6), ell(0.3, -0.08, 0.09, 0.12, 20))
    g = U(pad, toes)
    if claws:
        g = U(g, *[rot(poly([(x - 0.03, y), (x + 0.03, y), (x, y - 0.1)], 0.01), a, (x, y + 0.04)) for x, y, a in ((-0.34, -0.2, -24), (-0.12, -0.38, -8), (0.12, -0.38, 8), (0.34, -0.2, 24))])
    return move(scale(g, s), cx, cy)

@design("paw", "A", "round paw print")
def _():
    return finish(_paw(0, 0, 1.0))

@design("paw", "B", "dog paw with claws")
def _():
    return finish(_paw(0, 0.04, 1.0, True))

@design("paw", "C", "two prints walking")
def _():
    return finish(U(rot(_paw(-0.2, 0.2, 0.55), -15, (-0.2, 0.2)), rot(_paw(0.2, -0.2, 0.55), -15, (0.2, -0.2))))

# ── fish ─────────────────────────────────────────────────────────────────────
def _fish_body(arch=0.0):
    pts = [(-0.46, 0.0), (-0.36, -0.12), (-0.16, -0.19), (0.06, -0.18), (0.24, -0.1), (0.3, -0.03),
           (0.42, -0.16), (0.5, -0.17), (0.44, 0.0), (0.5, 0.17), (0.42, 0.16), (0.3, 0.03),
           (0.24, 0.1), (0.06, 0.17), (-0.16, 0.18), (-0.36, 0.12)]
    pts = [(x, y - arch * (1 - (x / 0.5) ** 2)) for x, y in pts]
    return blob(pts, 8)

@design("fish", "A", "trout with spots and fins")
def _():
    body = _fish_body()
    fins = U(blob([(-0.08, -0.17), (0.02, -0.28), (0.12, -0.24), (0.1, -0.16)], 6), blob([(0.0, 0.16), (0.08, 0.26), (0.14, 0.15)], 6), blob([(-0.2, 0.15), (-0.14, 0.24), (-0.08, 0.16)], 6))
    eye = circ(-0.34, -0.03, 0.03)
    gill = cut(arc_pts(-0.36, 0.0, 0.14, -60, 60, 12), 0.025)
    spots = U(*[circ(x, y, 0.02) for x, y in [(-0.12, -0.06), (-0.02, 0.04), (0.08, -0.06), (0.16, 0.03), (-0.08, 0.08), (0.04, -0.1)]])
    return finish(U(body, fins), U(eye, gill, spots, cut([(0.3, -0.03), (0.3, 0.03)], 0.0)))

@design("fish", "B", "simple fish with scale lines")
def _():
    body = _fish_body()
    scales = U(*[cut(arc_pts(x, 0.0, 0.11, 110, 250, 10), 0.022) for x in (-0.06, 0.06, 0.18)])
    eye = circ(-0.33, -0.03, 0.035)
    return finish(body, U(scales.intersection(body.buffer(-0.04)), eye, cut(arc_pts(-0.36, 0.0, 0.13, -55, 55, 12), 0.025)))

@design("fish", "C", "fish leaping out of the water")
def _():
    body = rot(_fish_body(0.08), -28)
    body = move(scale(body, 0.85), 0.0, -0.1)
    splash = U(*[line([(x, 0.34), (x + d, 0.2)], 0.04) for x, d in ((-0.3, -0.06), (-0.2, -0.02), (0.22, 0.04), (0.32, 0.08))])
    water = U(line([(-0.5 + i / 20, 0.42 + 0.03 * math.sin(i / 20 * math.pi * 6)) for i in range(21)], 0.06))
    eye = move(rot(circ(-0.33, -0.03, 0.035), -28), 0, 0)
    eye = move(scale(rot(circ(-0.33, -0.0, 0.035), -28), 0.85), 0.0, -0.1)
    return finish(U(body, splash, water), eye)

# ── bird ─────────────────────────────────────────────────────────────────────
@design("bird", "A", "songbird perched on a branch")
def _():
    body = blob([(-0.3, -0.18), (-0.18, -0.28), (-0.04, -0.26), (0.08, -0.14), (0.24, -0.02), (0.46, 0.06), (0.44, 0.12), (0.22, 0.14), (0.06, 0.22), (-0.14, 0.2), (-0.26, 0.06), (-0.3, -0.06)], 8)
    beak = poly([(-0.29, -0.14), (-0.42, -0.1), (-0.29, -0.06)], 0.005)
    wing = cut(smooth([(-0.12, -0.06), (0.04, -0.04), (0.2, 0.04), (0.3, 0.08)], 6, False), 0.028)
    eye = circ(-0.18, -0.16, 0.028)
    branch = U(line([(-0.5, 0.36), (0.5, 0.28)], 0.06), line([(0.3, 0.3), (0.42, 0.42)], 0.04))
    legs = U(line([(-0.06, 0.2), (-0.08, 0.34)], 0.025), line([(0.04, 0.2), (0.04, 0.33)], 0.025))
    return finish(U(body, beak, branch, legs), U(wing, eye))

@design("bird", "B", "swallow in flight")
def _():
    body = blob([(-0.08, -0.06), (0.0, -0.1), (0.1, -0.06), (0.14, 0.04), (0.06, 0.2), (0.0, 0.26), (-0.06, 0.2), (-0.14, 0.04)], 8)
    wl = poly(smooth([(-0.06, -0.02), (-0.24, -0.16), (-0.42, -0.2), (-0.5, -0.18), (-0.36, -0.06), (-0.12, 0.08)], 8, False), 0.01)
    wr = poly([(-x, y) for x, y in smooth([(-0.06, -0.02), (-0.24, -0.16), (-0.42, -0.2), (-0.5, -0.18), (-0.36, -0.06), (-0.12, 0.08)], 8, False)], 0.01)
    tail = U(poly([(-0.02, 0.22), (-0.12, 0.46), (0.0, 0.3), (0.12, 0.46), (0.02, 0.22)], 0.005))
    head = circ(0.0, -0.12, 0.08)
    return finish(U(body, wl, wr, tail, head), U(circ(-0.03, -0.14, 0.018), circ(0.03, -0.14, 0.018)))

@design("bird", "C", "owl, big round eyes")
def _():
    body = blob([(0, -0.34), (0.2, -0.38), (0.3, -0.48), (0.32, -0.24), (0.3, 0.06), (0.2, 0.32), (0, 0.42), (-0.2, 0.32), (-0.3, 0.06), (-0.32, -0.24), (-0.3, -0.48), (-0.2, -0.38)], 8)
    eyes = U(circ(-0.13, -0.16, 0.11), circ(0.13, -0.16, 0.11))
    pupils = U(circ(-0.13, -0.16, 0.045), circ(0.13, -0.16, 0.045))
    beak = poly([(-0.04, -0.06), (0.04, -0.06), (0.0, 0.04)], 0.005)
    belly = U(*[cut(arc_pts(x, y, 0.05, 20, 160, 8), 0.022) for x, y in [(-0.1, 0.12), (0.1, 0.12), (0.0, 0.2), (-0.1, 0.28), (0.1, 0.28)]])
    feet = U(*[circ(x, 0.42, 0.035) for x in (-0.1, -0.04, 0.04, 0.1)])
    return finish(U(body, feet), U(eyes.difference(pupils), beak.buffer(0.012).difference(beak), belly))

# ── cat ──────────────────────────────────────────────────────────────────────
@design("cat", "A", "sitting cat with a curled tail")
def _():
    body = blob([(-0.06, -0.22), (0.08, -0.14), (0.16, 0.04), (0.2, 0.26), (0.18, 0.42), (0.04, 0.46), (-0.16, 0.46), (-0.2, 0.38), (-0.14, 0.2), (-0.16, 0.0), (-0.16, -0.14)], 8)
    head = U(circ(-0.06, -0.3, 0.15), poly([(-0.2, -0.36), (-0.2, -0.52), (-0.1, -0.42)], 0.01), poly([(0.08, -0.36), (0.08, -0.52), (-0.02, -0.42)], 0.01))
    tail = line(smooth([(0.16, 0.42), (0.34, 0.4), (0.44, 0.26), (0.38, 0.14), (0.3, 0.2)], 6, False), 0.07)
    leg = cut([(-0.04, 0.24), (-0.06, 0.46)], 0.025)
    return finish(U(body, head, tail), U(leg, circ(-0.11, -0.31, 0.022), circ(0.0, -0.31, 0.022)))

@design("cat", "B", "cat face with whiskers")
def _():
    face = blob([(0, -0.18), (0.22, -0.2), (0.38, -0.3), (0.4, 0.0), (0.34, 0.2), (0.16, 0.34), (0, 0.38), (-0.16, 0.34), (-0.34, 0.2), (-0.4, 0.0), (-0.38, -0.3), (-0.22, -0.2)], 8)
    ears = U(poly([(-0.38, -0.12), (-0.4, -0.48), (-0.12, -0.24)], 0.03), poly([(0.38, -0.12), (0.4, -0.48), (0.12, -0.24)], 0.03))
    eyes = U(ell(-0.15, -0.02, 0.06, 0.08), ell(0.15, -0.02, 0.06, 0.08))
    slits = U(ell(-0.15, -0.02, 0.015, 0.06), ell(0.15, -0.02, 0.015, 0.06))
    nose = poly([(-0.05, 0.1), (0.05, 0.1), (0.0, 0.16)], 0.01)
    whisk = U(*[cut([(s * 0.12, 0.17 + d * 0.02), (s * 0.4, 0.12 + d * 0.06)], 0.02) for s in (-1, 1) for d in (-1, 1)])
    mouth = cut(smooth([(-0.08, 0.2), (-0.03, 0.23), (0.0, 0.18), (0.03, 0.23), (0.08, 0.2)], 4, False), 0.02)
    return finish(U(face, ears), U(eyes.difference(slits), nose, whisk, mouth))

@design("cat", "C", "cat curled up asleep")
def _():
    body = blob([(-0.42, 0.1), (-0.36, -0.12), (-0.16, -0.24), (0.1, -0.24), (0.32, -0.14), (0.44, 0.06), (0.38, 0.26), (0.1, 0.32), (-0.2, 0.32), (-0.38, 0.26)], 8)
    head = U(circ(0.22, 0.06, 0.16), poly([(0.14, -0.04), (0.14, -0.2), (0.24, -0.08)], 0.01), poly([(0.32, -0.02), (0.38, -0.16), (0.4, -0.0)], 0.01))
    tail = line(smooth([(-0.36, 0.2), (-0.2, 0.36), (0.06, 0.38), (0.2, 0.3)], 6, False), 0.07)
    eyes = U(cut(arc_pts(0.17, 0.06, 0.035, 20, 160, 8), 0.02), cut(arc_pts(0.29, 0.06, 0.035, 20, 160, 8), 0.02))
    zz = U(line([(-0.1, -0.44), (0.0, -0.44), (-0.1, -0.34), (0.0, -0.34)], 0.03), line([(0.08, -0.5), (0.14, -0.5), (0.08, -0.44), (0.14, -0.44)], 0.025))
    sep = head.boundary.buffer(GAP / 2).intersection(body)
    return finish(U(body, head, tail, zz), U(eyes, sep, tail.buffer(GAP / 2).difference(tail).intersection(body)))

# ── wolf ─────────────────────────────────────────────────────────────────────
@design("wolf", "A", "wolf howling, sitting")
def _():
    pts = [(-0.32, -0.5), (-0.22, -0.45), (-0.12, -0.41), (-0.07, -0.42), (-0.02, -0.54), (0.03, -0.42), (0.08, -0.34),
           (0.13, -0.2), (0.18, -0.04), (0.25, 0.1), (0.33, 0.2), (0.37, 0.32), (0.34, 0.46), (0.06, 0.46),
           (-0.04, 0.42), (-0.14, 0.46), (-0.24, 0.46), (-0.24, 0.41), (-0.16, 0.36), (-0.13, 0.16), (-0.15, 0.04),
           (-0.2, -0.02), (-0.16, -0.08), (-0.22, -0.13), (-0.18, -0.2), (-0.23, -0.27), (-0.26, -0.36), (-0.33, -0.44)]
    w = poly(smooth(pts, 6))
    tail = blob([(0.28, 0.4), (0.4, 0.3), (0.5, 0.34), (0.48, 0.44), (0.36, 0.48)], 6)
    eye = ell(-0.12, -0.34, 0.025, 0.016, -30)
    ear = cut([(-0.03, -0.44), (0.0, -0.36)], 0.022)
    legs = U(cut([(-0.06, 0.2), (-0.07, 0.42)], 0.025), cut(smooth([(0.08, 0.1), (0.2, 0.22), (0.2, 0.4)], 5, False), 0.025))
    moon = circ(0.32, -0.32, 0.13).difference(circ(0.39, -0.36, 0.11))
    return finish(U(w, tail, moon), U(eye, ear, legs, tail.boundary.buffer(GAP / 2).intersection(w)))

@design("wolf", "B", "wolf head, front, bold planes")
def _():
    head = poly([(0, 0.48), (-0.12, 0.3), (-0.3, 0.12), (-0.42, -0.08), (-0.38, -0.48), (-0.18, -0.24), (0, -0.28), (0.18, -0.24), (0.38, -0.48), (0.42, -0.08), (0.3, 0.12), (0.12, 0.3)], 0.02)
    eyes = U(poly([(-0.24, -0.06), (-0.08, -0.02), (-0.16, 0.04)], 0.005), poly([(0.24, -0.06), (0.08, -0.02), (0.16, 0.04)], 0.005))
    nose = poly([(-0.07, 0.3), (0.07, 0.3), (0.0, 0.38)], 0.01)
    planes = U(cut([(0, -0.26), (0, 0.24)], 0.022), cut([(-0.3, 0.12), (-0.08, 0.18)], 0.022), cut([(0.3, 0.12), (0.08, 0.18)], 0.022), cut([(-0.28, -0.3), (-0.2, -0.14)], 0.022), cut([(0.28, -0.3), (0.2, -0.14)], 0.022))
    return finish(head, U(eyes, nose, planes))

@design("wolf", "C", "wolf trotting, side on")
def _():
    body = blob([(-0.26, -0.1), (-0.1, -0.15), (0.12, -0.14), (0.3, -0.1), (0.34, 0.02), (0.26, 0.1), (0.0, 0.1), (-0.2, 0.08), (-0.3, 0.0)], 8)
    neck = poly([(-0.3, -0.04), (-0.22, -0.16), (-0.12, -0.1), (-0.18, 0.06)], 0.02)
    head = poly(smooth([(-0.5, -0.12), (-0.44, -0.16), (-0.36, -0.2), (-0.32, -0.24), (-0.29, -0.36), (-0.25, -0.24), (-0.2, -0.2), (-0.18, -0.1), (-0.28, -0.04), (-0.4, -0.06), (-0.48, -0.08)], 5))
    legs = U(line([(-0.18, 0.04), (-0.24, 0.22), (-0.2, 0.42), (-0.26, 0.44)], 0.06),
             line([(-0.08, 0.06), (-0.04, 0.24), (-0.1, 0.42), (-0.16, 0.44)], 0.055),
             line([(0.22, 0.04), (0.3, 0.2), (0.26, 0.42), (0.2, 0.44)], 0.06),
             line([(0.12, 0.06), (0.08, 0.22), (0.14, 0.4), (0.08, 0.42)], 0.055))
    tail = poly(smooth([(0.28, -0.1), (0.4, -0.08), (0.48, 0.04), (0.52, 0.2), (0.46, 0.3), (0.42, 0.18), (0.34, 0.08), (0.28, 0.04)], 5))
    eye = ell(-0.33, -0.14, 0.02, 0.014, -10)
    return finish(U(body, neck, head, legs, tail), U(eye, cut([(-0.29, -0.3), (-0.26, -0.22)], 0.02)))

# ── rabbit ───────────────────────────────────────────────────────────────────
@design("rabbit", "A", "rabbit sitting, long ears")
def _():
    body = blob([(-0.02, -0.06), (0.16, -0.02), (0.3, 0.12), (0.34, 0.32), (0.26, 0.44), (-0.08, 0.46), (-0.2, 0.4), (-0.2, 0.24), (-0.14, 0.08)], 8)
    head = circ(-0.14, -0.08, 0.15)
    ears = U(rot(ell(-0.12, -0.36, 0.06, 0.18), 12, (-0.12, -0.2)), rot(ell(-0.02, -0.34, 0.06, 0.18), 30, (-0.04, -0.18)))
    tail = circ(0.34, 0.3, 0.07)
    foot = cut([(-0.06, 0.34), (0.16, 0.36)], 0.025)
    return finish(U(body, head, ears, tail), U(circ(-0.18, -0.1, 0.022), foot, ears.boundary.buffer(GAP / 2).intersection(head)))

@design("rabbit", "B", "rabbit head, front")
def _():
    head = blob([(0, -0.04), (0.2, 0.0), (0.28, 0.16), (0.22, 0.34), (0, 0.42), (-0.22, 0.34), (-0.28, 0.16), (-0.2, 0.0)], 8)
    ears = U(ell(-0.12, -0.24, 0.08, 0.24), ell(0.12, -0.24, 0.08, 0.24))
    inner = U(ell(-0.12, -0.24, 0.035, 0.17), ell(0.12, -0.24, 0.035, 0.17))
    face = U(circ(-0.1, 0.14, 0.03), circ(0.1, 0.14, 0.03), poly([(-0.04, 0.24), (0.04, 0.24), (0.0, 0.29)], 0.01), cut([(0, 0.29), (0, 0.33)], 0.02))
    return finish(U(head, ears), U(inner, face, cut([(-0.2, 0.02), (-0.06, 0.0)], 0.0)))

@design("rabbit", "C", "rabbit mid-hop")
def _():
    body = blob([(-0.3, -0.1), (-0.1, -0.16), (0.16, -0.1), (0.34, 0.02), (0.4, 0.14), (0.3, 0.2), (0.1, 0.16), (-0.12, 0.14), (-0.3, 0.06)], 8)
    head = circ(-0.34, -0.12, 0.12)
    ears = U(rot(ell(-0.28, -0.32, 0.05, 0.16), 40, (-0.32, -0.2)), rot(ell(-0.2, -0.3, 0.05, 0.16), 55, (-0.26, -0.18)))
    legs = U(line([(0.28, 0.16), (0.48, 0.3)], 0.07), line([(-0.18, 0.1), (-0.36, 0.28)], 0.05))
    tail = circ(0.4, 0.02, 0.06)
    return finish(U(body, head, ears, legs, tail), U(circ(-0.38, -0.14, 0.02), ears.boundary.buffer(GAP / 2).intersection(head)))

# ── bee ──────────────────────────────────────────────────────────────────────
def _bee_body(cx, cy, s, ang=0.0):
    body = ell(0, 0.06, 0.16, 0.26)
    head = circ(0, -0.24, 0.1)
    stinger = poly([(-0.04, 0.3), (0.04, 0.3), (0, 0.4)], 0.005)
    stripes = U(*[cut([(-0.2, y), (0.2, y)], 0.045) for y in (-0.04, 0.08, 0.2)])
    neck = cut([(-0.12, -0.15), (0.12, -0.15)], 0.025)
    g = U(body, head, stinger)
    c = U(stripes.intersection(body), neck)
    return move(rot(scale(g, s), ang), cx, cy), move(rot(scale(c, s), ang), cx, cy)

@design("bee", "A", "bee from above, striped, four wings")
def _():
    b, c = _bee_body(0, 0.04, 1.0)
    wings = U(rot(ell(-0.2, -0.14, 0.18, 0.1), 25, (-0.08, -0.08)), rot(ell(0.2, -0.14, 0.18, 0.1), -25, (0.08, -0.08)), rot(ell(-0.18, 0.04, 0.13, 0.07), -10, (-0.08, 0.0)), rot(ell(0.18, 0.04, 0.13, 0.07), 10, (0.08, 0.0)))
    antenna = U(line(smooth([(-0.04, -0.3), (-0.1, -0.42), (-0.18, -0.46)], 5, False), 0.025), line(smooth([(0.04, -0.3), (0.1, -0.42), (0.18, -0.46)], 5, False), 0.025))
    return finish(U(b, wings.difference(b.buffer(0.03)), antenna), c)

@design("bee", "B", "bee buzzing along a dotted trail")
def _():
    body = ell(0.16, 0.0, 0.26, 0.15)
    head = circ(-0.14, -0.02, 0.1)
    sting = poly([(0.4, -0.03), (0.4, 0.03), (0.5, 0.0)], 0.005)
    stripes = U(*[cut([(x, -0.2), (x, 0.2)], 0.045) for x in (0.06, 0.16, 0.26)]).intersection(body)
    wings = U(rot(ell(0.08, -0.22, 0.09, 0.14), -20, (0.1, -0.1)), rot(ell(0.22, -0.2, 0.07, 0.11), 15, (0.2, -0.1)))
    bee = U(body, head, sting)
    trail = U(*[circ(-0.3 - i * 0.07, 0.2 + 0.08 * math.sin(i * 1.2), 0.026 - i * 0.002) for i in range(4)])
    eye = circ(-0.17, -0.04, 0.02)
    return finish(mirror_x(U(bee, wings.difference(bee.buffer(0.03)), trail)), mirror_x(U(stripes, eye, cut([(-0.05, -0.12), (-0.05, 0.1)], 0.025))))

@design("bee", "C", "bee on a honeycomb hex")
def _():
    hexo = poly([(0.48 * math.cos(math.radians(30 + 60 * i)), 0.48 * math.sin(math.radians(30 + 60 * i))) for i in range(6)], 0.04)
    cells = U(*[poly([(cx + 0.09 * math.cos(math.radians(30 + 60 * i)), cy + 0.09 * math.sin(math.radians(30 + 60 * i))) for i in range(6)], 0.01) for cx, cy in [(-0.3, 0.16), (-0.15, 0.25), (0.0, 0.32), (0.15, 0.25), (0.3, 0.16), (-0.22, 0.02), (0.22, 0.02)]])
    b, c = _bee_body(0, -0.06, 0.62)
    wings = U(rot(ell(-0.14, -0.14, 0.12, 0.06), 25, (-0.05, -0.1)), rot(ell(0.14, -0.14, 0.12, 0.06), -25, (0.05, -0.1)))
    bee = U(b, wings)
    return finish(hexo, U(cells.difference(bee.buffer(0.03)), bee.buffer(0.03).difference(U(b.difference(c), wings.difference(b.buffer(0.02))))))

ANIMAL_ORDER = ["paw", "fish", "bird", "cat", "wolf", "rabbit", "bee"]
ANIMAL_NAMES = {"paw": "Paw", "fish": "Fish", "bird": "Bird", "cat": "Cat", "wolf": "Wolf", "rabbit": "Rabbit", "bee": "Bee"}

# Final animal picks (12-22): all but fish C, wolf A, wolf C, rabbit C.
ANIMAL_FINAL = [
    ("paw", "Paw", "paw", "A"), ("paw_claws", "Paw with claws", "paw", "B"), ("paw_prints", "Paw prints", "paw", "C"),
    ("fish", "Fish (trout)", "fish", "A"),
    ("bird", "Songbird", "bird", "A"), ("bird_swallow", "Swallow", "bird", "B"), ("owl", "Owl", "bird", "C"),
    ("cat", "Cat", "cat", "A"), ("cat_face", "Cat face", "cat", "B"), ("cat_sleeping", "Sleeping cat", "cat", "C"),
    ("wolf", "Wolf head", "wolf", "B"),
    ("rabbit", "Rabbit", "rabbit", "A"), ("rabbit_face", "Rabbit face", "rabbit", "B"),
    ("bee", "Bee", "bee", "A"), ("bee_buzz", "Buzzing bee", "bee", "B"), ("bee_hex", "Bee on honeycomb", "bee", "C"),
]
