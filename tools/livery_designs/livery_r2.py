# livery_r2.py — round 2 of the brewing livery symbols, after the first picks (12-22).
import json
import os
from vk import *
from shapely.geometry import Polygon, Point
import livery_brew as B
from livery_brew import design, D

VINYLS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "data", "livery_vinyls.json")  # hop, hop_long and barrel are kept as they are

def existing(key):
    """A vinyl the game already has (data/livery_vinyls.json), as geometry.
    "hop"/"hop_long" give the Dec 21 hops the vine and skull designs were drawn with."""
    if key in ("hop", "hop_long"):
        import hop_restyle
        return U(*hop_restyle.source("v2_" + key))
    d = json.load(open(VINYLS))
    return U(*[Polygon(list(zip(f[0::2], f[1::2]))).buffer(0) for f in d[key]])

def fit_into(g, x0, y0, x1, y1):
    a, b, c, e = g.bounds
    s = min((x1 - x0) / (c - a), (y1 - y0) / (e - b))
    g = scale(move(g, -(a + c) / 2, -(b + e) / 2), s)
    return move(g, (x0 + x1) / 2, (y0 + y1) / 2)


# ── upright fermenter: legs straight down, at 90° to the tank ───────────────
def _ut(w=0.25, top=-0.42, mid=0.1, cone=0.3):
    return poly([(-w, top + 0.07), (-w + 0.07, top), (w - 0.07, top), (w, top + 0.07), (w, mid), (0.035, cone), (-0.035, cone), (-w, mid)], 0.03)

def _straight_legs(xs, y0, y1, w=0.05):
    return U(*[U(rect(x - w / 2, y0, x + w / 2, y1, 0.012), rect(x - w * 0.9, y1 - 0.03, x + w * 0.9, y1, 0.01)) for x in xs])

@design("fermentor_vertical", "A2", "two straight legs, jacket bands")
def _():
    t = _ut()
    legs = _straight_legs((-0.22, 0.22), 0.0, 0.48)
    man = rect(-0.08, -0.48, 0.08, -0.41, 0.02)
    out = cut([(0.035, 0.3), (0.035, 0.38)], 0.0)
    valve = rect(-0.03, 0.29, 0.03, 0.4, 0.012)
    bands = U(*[cut([(-0.3, y), (0.3, y)]) for y in (-0.26, -0.2, -0.04, 0.02)])
    return finish(U(t, legs, man, valve), bands)

@design("fermentor_vertical", "B2", "three straight legs with a brace")
def _():
    t = _ut(0.26)
    legs = _straight_legs((-0.23, 0.0, 0.23), 0.05, 0.48, 0.045)
    brace = rect(-0.25, 0.36, 0.25, 0.39, 0.01)
    arm = U(rect(0.26, 0.0, 0.36, 0.035, 0.01), circ(0.37, 0.018, 0.028))
    return finish(U(t, legs, brace, arm), U(cut([(-0.3, -0.18), (0.3, -0.18)]), cut([(-0.3, -0.06), (0.3, -0.06)]), t.boundary.buffer(GAP / 2).intersection(legs)))

@design("fermentor_vertical", "C2", "straight legs, dimple jacket, sample valve")
def _():
    t = _ut(0.27)
    legs = _straight_legs((-0.24, 0.24), 0.0, 0.48, 0.055)
    collar = rect(-0.29, 0.06, 0.29, 0.12, 0.02)
    valve = U(rect(0.27, -0.06, 0.36, -0.02, 0.01), circ(0.37, -0.04, 0.03))
    dimples = U(*[circ(x, y, 0.022) for x in (-0.16, -0.05, 0.06, 0.17) for y in (-0.28, -0.16)])
    return finish(U(t, legs, collar, valve), U(dimples, cut([(-0.32, 0.055), (0.32, 0.055)])))


# ── lying fermenter: much shorter legs ──────────────────────────────────────
def _ht(w=0.48, top=-0.2, bot=0.2):
    return U(rect(-w + 0.09, top, w - 0.09, bot, 0.02), ell(-w + 0.09, (top + bot) / 2, 0.1, (bot - top) / 2), ell(w - 0.09, (top + bot) / 2, 0.1, (bot - top) / 2))

@design("fermentor_horizontal", "A2", "low saddles")
def _():
    t = _ht()
    sad = U(*[poly([(x - 0.11, 0.14), (x + 0.11, 0.14), (x + 0.09, 0.3), (x - 0.09, 0.3)], 0.02) for x in (-0.25, 0.25)])
    return finish(U(t, sad), U(cut([(-0.37, -0.26), (-0.37, 0.26)]), cut([(0.37, -0.26), (0.37, 0.26)]), cut([(-0.5, 0.15), (0.5, 0.15)])))

@design("fermentor_horizontal", "B2", "four stubby legs, manway door")
def _():
    t = _ht(0.47)
    legs = _straight_legs((-0.3, -0.1, 0.1, 0.3), 0.16, 0.3, 0.05)
    door = ell(-0.43, 0.0, 0.055, 0.1).difference(ell(-0.43, 0.0, 0.025, 0.065))
    return finish(U(t, legs), U(door, cut([(-0.31, -0.24), (-0.31, 0.24)])))

@design("fermentor_horizontal", "C2", "short square legs and a top manway")
def _():
    t = _ht(0.48, -0.16, 0.2)
    man = U(rect(-0.07, -0.25, 0.07, -0.15, 0.03), rect(-0.1, -0.27, 0.1, -0.23, 0.015))
    legs = _straight_legs((-0.28, 0.28), 0.16, 0.3, 0.07)
    return finish(U(t, man, legs), U(cut([(-0.11, -0.19), (0.11, -0.19)], 0.02), cut([(-0.5, 0.02), (0.5, 0.02)])))


# ── tri-clamp, open ─────────────────────────────────────────────────────────
def _half(a0, a1, cx=0.0, cy=0.0, ro=0.34, ri=0.21):
    outer = arc_pts(cx, cy, ro, a0, a1, 30)
    inner = arc_pts(cx, cy, ri, a1, a0, 30)
    return poly(outer + inner, 0.02)

def _wing(x, y, ang):
    w = U(rect(-0.045, -0.12, 0.045, 0.0, 0.015), poly([(-0.18, -0.2), (-0.045, -0.13), (-0.045, -0.07), (-0.18, -0.11)], 0.02), poly([(0.18, -0.2), (0.045, -0.13), (0.045, -0.07), (0.18, -0.11)], 0.02))
    return move(rot(w, ang, (0, 0)), x, y)

def _open_clamp(ang, cy=0.06, ro=0.34, ri=0.21, groove=True):
    hinge = (0, cy + ro - 0.02)
    left = rot(_half(90, 270, 0, cy, ro, ri), -ang, hinge)
    right = rot(_half(-90, 90, 0, cy, ro, ri), ang, hinge)
    g = U(left, right, rect(-0.07, hinge[1] - 0.05, 0.07, hinge[1] + 0.07, 0.03))
    cuts = circ(0, hinge[1] + 0.01, 0.02)
    if groove:
        rm = (ro + ri) / 2
        cuts = U(cuts, rot(cut(arc_pts(0, cy, rm, 100, 260, 30), 0.02), -ang, hinge), rot(cut(arc_pts(0, cy, rm, -80, 80, 30), 0.02), ang, hinge))
    return g, cuts, hinge

@design("tri_clamp", "O1", "open a little at the top, wing nut swung out")
def _():
    ang = 18
    g, c, h = _open_clamp(ang)
    tip = rot(Point(0.02, 0.06 - 0.275), ang, h)
    bolt = rot(U(rect(-0.026, -0.22, 0.026, 0.0, 0.012), _wing(0, -0.2, 0)), ang + 25, (0, 0))
    bolt = move(bolt, tip.x, tip.y)
    return finish(U(g, bolt), c)

@design("tri_clamp", "O2", "swung wide open, like a C")
def _():
    g, c, h = _open_clamp(38, 0.1)
    return finish(g, c)

@design("tri_clamp", "O3", "open clamp with the gasket floating in it")
def _():
    g, c, h = _open_clamp(30, 0.1, 0.38, 0.28, groove=False)
    gasket = circ(0, 0.04, 0.15).difference(circ(0, 0.04, 0.085))
    return finish(U(g, gasket), c)


# ── 12 oz can (the crowler with bubbles, thinned down) ──────────────────────
def _can12(hw, top=-0.46, bot=0.46):
    n = 0.035  # the neck tapers in at the top
    return poly([(-hw + n, top), (hw - n, top), (hw, top + 0.08), (hw, bot - 0.04), (hw - 0.03, bot), (-hw + 0.03, bot), (-hw, bot - 0.04), (-hw, top + 0.08)], 0.02)

def _can_bubbles(hw):
    k = hw / 0.3
    return U(circ(-0.1 * k, 0.0, 0.035), circ(0.08 * k, 0.14, 0.03), circ(-0.02 * k, 0.27, 0.038), circ(0.11 * k, -0.08, 0.022), circ(-0.06 * k, -0.16, 0.02))

@design("can", "T1", "standard 12 oz can")
def _():
    hw = 0.25
    c = _can12(hw)
    return finish(c, U(cut([(-0.4, -0.33), (0.4, -0.33)]), cut([(-0.4, 0.37), (0.4, 0.37)]), _can_bubbles(hw)))

@design("can", "T2", "sleek 12 oz can (tall and slim)")
def _():
    hw = 0.17
    c = _can12(hw)
    return finish(c, U(cut([(-0.4, -0.34), (0.4, -0.34)]), cut([(-0.4, 0.39), (0.4, 0.39)]), _can_bubbles(hw)))


# ── opener and cap, with the game's own hop ─────────────────────────────────
@design("bottle_opener", "H", "hop handle, using the hop the game has now")
def _():
    head = rect(-0.16, -0.48, 0.16, -0.12, 0.1)
    neck = rect(-0.06, -0.14, 0.06, 0.06, 0.02)
    hop = fit_into(existing("hop"), -0.26, 0.0, 0.26, 0.5)
    return finish(U(head, neck, hop), rect(-0.09, -0.4, 0.09, -0.24, 0.06))

@design("bottle_cap", "H", "crown cap, the game's hop cut through it")
def _():
    import hop_restyle
    hop = fit_into(hop_restyle.hop("hop"), -0.22, -0.24, 0.22, 0.24)
    return finish(B._crown(), U(cut(arc_pts(0, 0, 0.36, 0, 360, 64), 0.022), hop))

@design("bottle_cap", "P", "crown cap, no hop")
def _():
    return finish(B._crown(), U(cut(arc_pts(0, 0, 0.36, 0, 360, 64), 0.022), cut(arc_pts(0, 0, 0.27, 0, 360, 64), 0.022)))


ROUND2 = [("mash_paddle", ["R1", "R2", "R3"], "Mash paddle"),
          ("fermentor_vertical", ["A2", "B2", "C2"], "Fermenter (upright)"),
          ("fermentor_horizontal", ["A2", "B2", "C2"], "Fermenter (lying)"),
          ("tri_clamp", ["O1", "O2", "O3"], "Tri-clamp (open)"),
          ("can", ["T1", "T2"], "Can (12 oz)"),
          ("bottle_opener", ["H"], "Bottle opener"),
          ("bottle_cap", ["H", "P"], "Bottle cap")]

# What's picked so far: (label, geometry-maker)
LOCKED = [("Hop", lambda: existing("hop")), ("Hop (long)", lambda: existing("hop_long")),
          ("Barley C", D["barley"]["C"][0]), ("Pint C", D["pint"]["C"][0]), ("Pint glass C", D["pint_glass"]["C"][0]),
          ("Barrel", lambda: existing("barrel")), ("Barrel, side C", D["barrel"]["C"][0]), ("Cask A", D["cask"]["A"][0]),
          ("Brewhouse B", D["brewhouse"]["B"][0]), ("Tri-clamp A", D["tri_clamp"]["A"][0]),
          ("Beer mug C", D["beer_mug"]["C"][0]), ("Beer mug A", D["beer_mug"]["A"][0]), ("Bottle A", D["bottle"]["A"][0]),
          ("Tap tower A", D["tap_fountain"]["A"][0]), ("Side-pull A", D["side_pull_tap"]["A"][0])]


# ── mash paddle, from the user's reference (12-22): diagonal, T-bar at the top,
#    a lattice blade at the bottom ──────────────────────────────────────────
def _paddle(blade, holes, tbar_w=0.26):
    shaft = rect(-0.04, -0.62, 0.04, 0.3, 0.025)
    tbar = rect(-tbar_w / 2, -0.7, tbar_w / 2, -0.59, 0.05)
    ink = U(shaft, tbar, blade)
    return finish(rot(ink, 45, (0, 0)), rot(holes, 45, (0, 0)))

@design("mash_paddle", "R1", "like your sketch: lattice blade, 2 by 3")
def _():
    blade = rect(-0.12, 0.26, 0.12, 0.66, 0.03)
    holes = U(*[rect(x0, y, x0 + 0.075, y + 0.08, 0.012) for x0 in (-0.085, 0.01) for y in (0.31, 0.43, 0.55)])
    return _paddle(blade, holes)

@design("mash_paddle", "R2", "slanted rungs, like the sketch's cross bars")
def _():
    blade = poly([(-0.1, 0.26), (0.1, 0.26), (0.13, 0.66), (-0.13, 0.66)], 0.03)
    rungs = U(*[cut([(-0.2, y + 0.06), (0.2, y - 0.06)], 0.04) for y in (0.36, 0.47, 0.58)], cut([(0, 0.3), (0, 0.63)], 0.035))
    return _paddle(blade, rungs.intersection(blade.buffer(-0.035)))

@design("mash_paddle", "R3", "chunkier blade with three long slots")
def _():
    blade = rect(-0.14, 0.24, 0.14, 0.68, 0.05)
    slots = U(*[line([(x, 0.31), (x, 0.6)], 0.045) for x in (-0.07, 0.0, 0.07)])
    tb = U(circ(-0.15, -0.64, 0.05), circ(0.15, -0.64, 0.05))
    return _paddle(U(blade, tb), slots, 0.3)
