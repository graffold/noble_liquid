"""Render the ways over the forest's creeks, and what lies in the water:

  bridge_<m|b>_<heading>   the footbridge (m = Mill Creek, b = a brook)
  log_<m|b>_<heading>      a felled tree across it
  stones_<m|b>_<heading>   stepping stones
  ford_m_<heading>         the cobbles of the old ford
  wrock_0..4               rocks standing in the stream, foam round them
  driftwood_0..1           a stranded branch on the bank

heading = which way you walk over it, in whole degrees clockwise from "to the right"
(every 22.5: ForestGround._draw_crossing_art picks the nearest and turns the rest).
Lengths match the 55 px and 30 px half widths ForestGround scales them from.

Uses the hop nursery's rig (same camera, sun and scale). Run with Blender or the
`bpy` module from PyPI:
  python tools/blender/forest_crossings/build.py [--only bridge_m,wrock]
"""
from __future__ import annotations

import fcntl
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "hop_nursery"))

import common as C  # noqa: E402
from mathutils import Vector as V  # noqa: E402

OUT = os.path.abspath(os.path.join(HERE, "..", "..", "..", "assets", "forest", "ground"))
META = os.path.join(OUT, "forest_ground_meta.json")
SHADOW = (-4.0, -4.0, 5.0, 5.0)
PX = 54.7                                   # game px in a metre
HALF = {"m": 55.0 / PX, "b": 30.0 / PX}     # half the water's width
LAND = 34.0 / PX                            # how far each end reaches past it
HEADINGS = [0, 22.5, 45, 67.5, 90, 112.5, 135, 157.5]


def mats():
    return {
        "wood": C.mat_basic("Wood", "#8a6a48", rough=0.88, vcol=True, noise=0.4, noise_scale=8.0, bump=0.45, bump_scale=16.0),
        "pale": C.mat_basic("PaleWood", "#a98a62", rough=0.85, vcol=True, noise=0.35, noise_scale=9.0, bump=0.35, bump_scale=18.0),
        "bark": C.mat_basic("Bark", "#5d4835", rough=1.0, vcol=True, noise=0.6, noise_scale=11.0, bump=1.2, bump_scale=18.0),
        "stone": C.mat_basic("Stone", "#969084", rough=0.9, vcol=True, noise=0.32, noise_scale=6.0, bump=0.55, bump_scale=9.0),
        "wet": C.mat_basic("WetStone", "#5b5f5c", rough=0.35, vcol=True, noise=0.3, noise_scale=7.0, bump=0.4, bump_scale=9.0),
        "moss": C.mat_basic("Moss", "#64803a", rough=1.0, vcol=True, noise=0.4, noise_scale=12.0, bump=0.8, bump_scale=30.0),
        "foam": C.mat_basic("Foam", "#cfe4e8", rough=0.7),
        "fungus": C.mat_basic("Fungus", "#d9a066", rough=0.7, vcol=True),
        "leaf": C.mat_leaf("Leaf", "#5c8a38"),
    }


def shade(rng, lo=0.82, hi=1.15):
    k = rng.uniform(lo, hi)
    return (k, k * rng.uniform(0.96, 1.02), k * rng.uniform(0.92, 1.0))


def rock(mb, mat, c, s, rng, squash=0.7, col=None):
    n = len(mb.verts)
    mb.ellipsoid(c, (s * rng.uniform(0.95, 1.3), s * rng.uniform(0.85, 1.1), s * squash), mat, col or shade(rng), segs=11, rings=7, smooth=False)
    moved = {}      # the ring at each pole is many corners in one spot: shift them together
    for i in range(n, len(mb.verts)):
        v = tuple(mb.verts[i])
        k = tuple(round(a, 4) for a in v)
        if k not in moved:
            moved[k] = tuple(a + rng.uniform(-0.07, 0.07) * s for a in v)
        mb.verts[i] = moved[k]


def tuft(mb, M, at, rng, n=9, size=0.3):
    for _ in range(n):
        g = rng.uniform(0.75, 1.15)
        b = V(at) + V((rng.uniform(-0.12, 0.12), rng.uniform(-0.1, 0.1), 0))
        C.add_leaf(mb, b, V((rng.uniform(-0.5, 0.5), rng.uniform(-0.45, 0.3), 1)), size * rng.uniform(0.6, 1.2), 0.018, M["leaf"], (g, g, g * 0.75), "strap", nu=1, nv=4)


def foam_ring(mb, M, c, r, rng, gap=0.35):
    """Broken white water where the stream meets a stone."""
    a = rng.uniform(0, 1)
    end = a + math.tau
    while a < end:
        reach = rng.uniform(0.5, 1.3)
        if rng.random() > gap:
            d = r * rng.uniform(1.1, 1.2)
            n = 7
            pts = [V((c[0] + math.cos(a + reach * i / n) * d * 1.06, c[1] + math.sin(a + reach * i / n) * d * 0.95, 0.0)) for i in range(n + 1)]
            mb.tube(pts, [0.004 + 0.013 * math.sin(math.pi * i / n) for i in range(n + 1)], M["foam"], sides=6)
        a += reach + rng.uniform(0.1, 0.3)


def bridge(mb, M, size):
    rng = C.rng_for("bridge", size)
    L, W = 2 * (HALF[size] + LAND), 1.16
    up = lambda x: 0.1 + 0.3 * (1 - (2 * x / L) ** 2)
    xs = [-L / 2 + L * i / 14 for i in range(15)]
    for sy in (-1, 1):     # the two bearers it's built on
        mb.tube([V((x, sy * W * 0.42, up(x) - 0.08)) for x in xs], [0.085] * 15, M["wood"], (0.62, 0.6, 0.58), sides=10)
    n = round(L / 0.158)
    for i in range(n):
        x = -L / 2 + (i + 0.5) * L / n
        mb.box((x, rng.uniform(-0.015, 0.015), up(x)), (L / n * 0.88, W * rng.uniform(0.97, 1.04), 0.05), M["pale"], shade(rng, 0.78, 1.16), rot_z=rng.uniform(-0.014, 0.014))
        for sy in (-1, 1):  # pegs
            mb.ellipsoid((x, sy * W * 0.42, up(x) + 0.027), (0.014, 0.014, 0.008), M["bark"], (0.7, 0.7, 0.7), segs=6, rings=4)
    posts = 4 if size == "m" else 3
    top = 0.46
    for sy in (-1, 1):
        y = sy * W * 0.5
        for i in range(posts):
            x = lerp(-L / 2 + 0.16, L / 2 - 0.16, i / (posts - 1))
            mb.tube([V((x, y, up(x) - 0.14)), V((x, y, up(x) + top + 0.05))], [0.052, 0.046], M["wood"], shade(rng, 0.85, 1.05), sides=9)
            mb.ellipsoid((x, y, up(x) + top + 0.05), (0.052, 0.052, 0.028), M["pale"], (1.1, 1.08, 1.0), segs=9, rings=5)
        span = [lerp(-L / 2 + 0.08, L / 2 - 0.08, i / 12) for i in range(13)]
        mb.tube([V((x, y, up(x) + top - 0.03)) for x in span], [0.036] * 13, M["wood"], (1.08, 1.05, 1.0), sides=9)
        mb.tube([V((x, y, up(x) + 0.22)) for x in span], [0.024] * 13, M["wood"], (0.95, 0.93, 0.9), sides=8)
    for sx in (-1, 1):     # stone footings, a step up at each end, and what's grown round them
        for sy in (-1, 1):
            for k in range(4):
                rock(mb, M["stone"], (sx * (L / 2 - 0.06 + rng.uniform(-0.16, 0.12)), sy * (W * 0.5 + rng.uniform(-0.05, 0.16)), 0.03), rng.uniform(0.09, 0.16), rng)
            tuft(mb, M, (sx * (L / 2 + rng.uniform(-0.05, 0.12)), sy * (W * 0.5 + 0.22), 0), rng)
        mb.box((sx * (L / 2 + 0.07), 0, 0.03), (0.2, W * 0.86, 0.09), M["stone"], shade(rng, 0.95, 1.1), rot_z=0.03 * sx)
    for k in range(5):
        x = rng.uniform(-L / 2, L / 2)
        mb.ellipsoid((x, rng.choice([-1, 1]) * W * 0.46, up(x) + 0.03), (0.07, 0.045, 0.014), M["moss"], shade(rng, 0.8, 1.1), segs=9, rings=5)


def lerp(a, b, t):
    return a + (b - a) * t


def log(mb, M, size):
    rng = C.rng_for("log", size)
    L = 2 * (HALF[size] + LAND)
    n = 16
    line = [V((lerp(-L / 2, L / 2, i / n), 0.03 * math.sin(i * 0.8), 0.17 + 0.01 * math.sin(i * 1.7))) for i in range(n + 1)]
    r = [lerp(0.235, 0.165, i / n) * (1 + 0.05 * math.sin(i * 2.3)) for i in range(n + 1)]
    mb.tube(line, r, M["bark"], (1, 1, 1), sides=18)
    for k in range(9):     # ridges of bark
        a = lerp(0.3, 2.85, k / 8)
        pts = [p + V((0, math.cos(a) * q * 0.99, math.sin(a) * q * 0.99)) for p, q in zip(line, r)]
        mb.tube(pts, [0.014 + 0.008 * math.sin(i * 1.9 + k) for i in range(n + 1)], M["bark"], shade(rng, 0.65, 1.4), sides=6)
    # the top's been walked flat: pale worn wood
    for i in range(1, n):
        mb.box((line[i].x, line[i].y, line[i].z + r[i] * 0.93), (L / n * 1.04, r[i] * rng.uniform(0.75, 1.0), 0.035), M["pale"], shade(rng, 0.78, 0.98))
    for x, q in ((-L / 2, r[0]), (L / 2, r[-1])):     # cut end, torn roots
        s = -1 if x < 0 else 1
        c = V((x + s * 0.004, line[0].y if s < 0 else line[-1].y, 0.17))
        for k in range(4):
            f = 1 - k * 0.24
            mb.tube([c + V((s * 0.004 * k, 0, 0)), c + V((s * (0.006 + 0.004 * k), 0, 0))], [q * f * 0.97] * 2, M["pale"], (1.12, 1.05, 0.95) if k % 2 == 0 else (0.82, 0.74, 0.64), sides=18)
    for k in range(7):
        a = k * math.tau / 7 + 0.3
        d = V((-0.55, math.cos(a), math.sin(a) * 0.8))
        p = V((-L / 2 + 0.1, math.cos(a) * 0.17, 0.17 + math.sin(a) * 0.15))
        if p.z + d.z * 0.2 > 0.0:
            mb.tube([p, p + d * 0.12, p + d * rng.uniform(0.2, 0.3) + V((0, 0, -0.04))], [0.07, 0.045, 0.015], M["bark"], shade(rng, 0.8, 1.1), sides=8)
    for x, s in ((L * 0.18, 1), (L * 0.33, -1), (-L * 0.12, -1)):   # snapped branches
        p = V((x, s * 0.14, 0.22))
        q = p + V((0.1, s * 0.17, 0.12))
        mb.tube([p, q], [0.045, 0.032], M["bark"], (0.95, 0.95, 0.95), sides=9)
        mb.ellipsoid(q, (0.03, 0.03, 0.03), M["pale"], (1.05, 1, 0.9), segs=8, rings=5)
    for k in range(9):
        i = rng.randrange(2, n - 1)
        a = rng.choice([rng.uniform(0.2, 0.8), rng.uniform(2.3, 2.9)])
        mb.ellipsoid(line[i] + V((0, math.cos(a) * r[i], math.sin(a) * r[i])), (rng.uniform(0.07, 0.15), 0.05, 0.045), M["moss"], shade(rng, 0.75, 1.1), segs=10, rings=6)
    for k in range(4):
        mb.ellipsoid((-L * 0.28 + k * 0.075, -0.225, 0.14 + 0.04 * (k % 2)), (0.05, 0.05, 0.014), M["fungus"], shade(rng, 0.85, 1.15), segs=10, rings=5)
    for s in (-1, 1):
        for k in range(3):
            rock(mb, M["stone"], (s * (L / 2 - rng.uniform(0.1, 0.35)), rng.choice([-1, 1]) * rng.uniform(0.22, 0.32), 0.02), rng.uniform(0.07, 0.12), rng)
        tuft(mb, M, (s * (L / 2 - 0.1), -0.3, 0), rng, 7)


def standing_stone(mb, M, c, r, rng, foam=True, tall=0.11):
    """Flat on top, dark and wet at the waterline."""
    ox = rng.uniform(1.0, 1.22)
    m = 11
    ring = [(math.cos(k * math.tau / m) * ox * rng.uniform(0.9, 1.08), math.sin(k * math.tau / m) * rng.uniform(0.86, 1.04)) for k in range(m)]
    g = shade(rng, 0.92, 1.14)
    levels = [(0.0, 1.03, "wet"), (tall * 0.42, 1.0, "wet"), (tall * 0.8, 0.95, "stone"), (tall, 0.82, "stone")]
    for (z0, s0, mat), (z1, s1, _) in zip(levels, levels[1:]):
        vs = [(c[0] + x * r * s0, c[1] + y * r * s0, z0) for x, y in ring] + [(c[0] + x * r * s1, c[1] + y * r * s1, z1) for x, y in ring]
        mb.add(vs, [(k, (k + 1) % m, m + (k + 1) % m, m + k) for k in range(m)], M[mat], g, False)
    vs = [(c[0] + x * r * 0.82, c[1] + y * r * 0.82, tall) for x, y in ring] + [(c[0], c[1], tall + 0.012)]
    mb.add(vs, [(k, (k + 1) % m, m) for k in range(m)], M["stone"], tuple(q * 1.05 for q in g), False)
    if rng.random() < 0.55:
        a = rng.uniform(0, math.tau)
        mb.ellipsoid((c[0] + math.cos(a) * r * 0.6, c[1] + math.sin(a) * r * 0.6, tall), (r * 0.36, r * 0.24, 0.014), M["moss"], shade(rng, 0.8, 1.1), segs=10, rings=5)
    if foam:
        foam_ring(mb, M, c, r, rng)


def stones(mb, M, size):
    rng = C.rng_for("stones", size)
    h = HALF[size]
    n = 6 if size == "m" else 3
    for i in range(n):
        x = lerp(-h + 0.12, h - 0.12, i / (n - 1))
        standing_stone(mb, M, (x, 0.085 * (1 if i % 2 else -1) + rng.uniform(-0.02, 0.02)), rng.uniform(0.145, 0.168), rng)
    for s in (-1, 1):       # one on each bank
        standing_stone(mb, M, (s * (h + 0.26), rng.uniform(-0.05, 0.05)), 0.17, rng, False, 0.06)


def ford(mb, M, _size):
    rng = C.rng_for("ford")
    h = HALF["m"] + 0.1
    got = []
    for size, tries in ((0.15, 60), (0.105, 260), (0.065, 700), (0.04, 900)):
        for _ in range(tries):
            x, y, r = rng.uniform(-h, h), rng.uniform(-1, 1), size * rng.uniform(0.85, 1.15)
            if abs(y) > 0.86 + 0.12 * math.sin(x * 4.1 + (1.7 if y > 0 else 0)):
                continue
            if any((x - a) ** 2 + (y - b) ** 2 < (r + q) ** 2 * 1.1 for a, b, q in got):
                continue
            got.append((x, y, r))
    for x, y, r in got:
        g = rng.uniform(1.25, 2.1)
        rock(mb, M["wet"], (x, y, -0.01), r, rng, 0.3, (g, g * rng.uniform(0.92, 1.0), g * rng.uniform(0.78, 0.96)))
    for sy in (-1, 1):      # a few stand clear and mark the way
        for i in range(4):
            x = lerp(-h * 0.85, h * 0.85, i / 3) + rng.uniform(-0.12, 0.12)
            standing_stone(mb, M, (x, sy * rng.uniform(0.98, 1.1)), rng.uniform(0.085, 0.13), rng, True, 0.1)


def wrock(mb, M, n):
    rng = C.rng_for("wrock", n)
    for k in range([1, 2, 1, 3, 2][n]):
        a = k * 2.4 + n
        d = 0.0 if k == 0 else 0.34
        c = (math.cos(a) * d, math.sin(a) * d)
        r = [0.24, 0.17, 0.15, 0.2, 0.26][n] * (1.0 if k == 0 else 0.55)
        rock(mb, M["wet"], (*c, 0.0), r * 1.03, rng, 0.42, (0.9, 0.92, 0.95))
        rock(mb, M["stone"], (*c, r * 0.16), r * 0.93, rng, 0.62)
        if k == 0 and n in (0, 3):
            mb.ellipsoid((c[0] - r * 0.25, c[1] + r * 0.2, r * 0.66), (r * 0.5, r * 0.4, r * 0.14), M["moss"], (0.95, 1, 0.9), segs=11, rings=6)
        foam_ring(mb, M, c, r * 1.05, rng, 0.25)


def driftwood(mb, M, n):
    rng = C.rng_for("drift", n)
    L = 1.15 - 0.2 * n
    pts = [V((lerp(-L / 2, L / 2, i / 8), 0.09 * math.sin(i * 0.7 + n * 2), 0.07 + 0.012 * i)) for i in range(9)]
    mb.tube(pts, [lerp(0.075, 0.02, i / 8) for i in range(9)], M["pale"], (0.9, 0.92, 0.94), sides=10)
    for i, s in ((3, 1), (5, -1), (6, 1)):
        d = V((0.25, s * 0.24, 0.13)) * rng.uniform(0.7, 1.1)
        mb.tube([pts[i], pts[i] + d * 0.5 + V((0, 0, 0.02)), pts[i] + d], [0.036, 0.024, 0.009], M["pale"], (0.86, 0.88, 0.9), sides=8)
    for k in range(3):
        rock(mb, M["stone"], (rng.uniform(-0.4, 0.4), rng.uniform(-0.2, 0.2), 0.01), rng.uniform(0.04, 0.08), rng)


def turned(make, size, hd):
    def go(mb, M):
        make(mb, M, size)
        a = -math.radians(hd)       # clockwise on the screen
        c, s = math.cos(a), math.sin(a)
        mb.verts[:] = [(v[0] * c - v[1] * s, v[0] * s + v[1] * c, v[2]) for v in mb.verts]
    return go


THINGS = {}
for _hd in HEADINGS:
    for _s in "mb":
        THINGS["bridge_%s_%d" % (_s, int(_hd))] = turned(bridge, _s, _hd)
        THINGS["log_%s_%d" % (_s, int(_hd))] = turned(log, _s, _hd)
        THINGS["stones_%s_%d" % (_s, int(_hd))] = turned(stones, _s, _hd)
    THINGS["ford_m_%d" % int(_hd)] = turned(ford, "m", _hd)
for _n in range(5):
    THINGS["wrock_%d" % _n] = lambda mb, M, n=_n: wrock(mb, M, n)
for _n in range(2):
    THINGS["driftwood_%d" % _n] = lambda mb, M, n=_n: driftwood(mb, M, n)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    want = argv[argv.index("--only") + 1].split(",") if "--only" in argv else [""]
    out = argv[argv.index("--out") + 1] if "--out" in argv else OUT
    new = {}
    for key in THINGS:
        if not any(key == w or key.startswith(w) for w in want):
            continue
        C.reset()
        C.set_samples(64)
        mb = C.MB(key)
        THINGS[key](mb, mats())
        mb.build()
        C.shadow_plane(*SHADOW)
        w, h, an = C.frame(margin_px=6, shadow_rect=SHADOW, include_shadows=True)
        C.render(os.path.join(out, key + ".png"))
        C.soften_shadow(os.path.join(out, key + ".png"))
        new[key] = {"w": w, "h": h, "anchor": [round(an[0], 2), round(an[1], 2)]}
        print("rendered", key, w, h, flush=True)
    if out != OUT:
        return
    with open(META + ".lock", "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        d = json.load(open(META))
        d.update(new)
        json.dump(d, open(META, "w", newline="\r\n"), indent=1)


main()
