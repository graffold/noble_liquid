"""Render the forest's places and small ground things:

  giant oak           (that one is a tree: tools/blender/forest_trees/build.py)
  fire_tower          the fire lookout up on the crag
  ruin                the settlers' brewhouse, a chimney and a copper kettle (ruin_nokettle once it's hauled off)
  dock                the boards out over Reed pond
  char_pit_cold / _burning / _ready     the charring pit
  cairn               the stone stack on a lookout
  flower_<colour>_<n>, lily_0..2, mushrooms_0..1      ground cover

Uses the hop nursery's rig (same camera, sun and scale). Run with Blender or the
`bpy` module from PyPI:
  blender -b --factory-startup -P tools/blender/forest_places/build.py -- [--only ruin,dock]
  python tools/blender/forest_places/build.py [--only ruin,dock]
Sprites land in assets/forest/ground/ and their anchors in forest_ground_meta.json
(ForestGround.art_load / _sprite).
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
from mathutils import Matrix, Vector as V  # noqa: E402

OUT = os.path.abspath(os.path.join(HERE, "..", "..", "..", "assets", "forest", "ground"))
META = os.path.join(OUT, "forest_ground_meta.json")
SHADOW = (-5.0, -3.0, 9.0, 7.0)


def mats():
    return {
        "wood": C.mat_basic("Wood", "#8a6440", rough=0.85, vcol=True, noise=0.35, noise_scale=7.0, bump=0.35, bump_scale=14.0),
        "grey": C.mat_basic("GreyWood", "#8f8372", rough=0.9, vcol=True, noise=0.35, noise_scale=7.0, bump=0.35, bump_scale=14.0),
        "stone": C.mat_basic("Stone", "#968c7a", rough=0.95, vcol=True, noise=0.3, noise_scale=6.0, bump=0.6, bump_scale=9.0),
        "moss": C.mat_basic("Moss", "#64803a", rough=1.0, vcol=True, noise=0.4, noise_scale=12.0, bump=0.8, bump_scale=30.0),
        "roof": C.mat_basic("Roof", "#7c4a36", rough=0.8, vcol=True, noise=0.25, noise_scale=8.0),
        "copper": C.mat_basic("Copper", "#b8693c", rough=0.36, metal=0.75, noise=0.35, noise_scale=6.0),
        "verd": C.mat_basic("Verdigris", "#6fa28c", rough=0.8, noise=0.3, noise_scale=10.0),
        "iron": C.mat_basic("Iron", "#4a4745", rough=0.6, metal=0.4, noise=0.3),
        "dark": C.mat_basic("Dark", "#1d1916", rough=1.0),
        "glass": C.mat_basic("Pane", "#cfe3e6", rough=0.15, spec=0.8),
        "soil": C.mat_basic("Soil", "#4a3624", rough=1.0, vcol=True, noise=0.45, noise_scale=12.0, bump=0.9, bump_scale=20.0),
        "ash": C.mat_basic("Ash", "#8a857d", rough=1.0, vcol=True, noise=0.45, noise_scale=16.0, bump=0.7, bump_scale=30.0),
        "char": C.mat_basic("Char", "#26211e", rough=0.7, vcol=True, noise=0.5, noise_scale=18.0, bump=0.8, bump_scale=26.0),
        "leaf": C.mat_leaf("Leaf", "#5c8a38"),
        "petal": C.mat_basic("Petal", "#ffffff", rough=0.6, vcol=True),
        "pad": C.mat_basic("Pad", "#5a8f3f", rough=0.45, vcol=True, noise=0.15, noise_scale=8.0),
    }


def glow(name, col, strength):
    m = C.mat_basic(name, col, rough=1.0)
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Emission Color"].default_value = (*C.srgb(col), 1.0)
    b.inputs["Emission Strength"].default_value = strength
    return m


def shade(rng, lo=0.8, hi=1.15):
    k = rng.uniform(lo, hi)
    return (k, k * rng.uniform(0.96, 1.02), k * rng.uniform(0.92, 1.0))


def rock(mb, mat, c, s, rng, squash=0.75):
    n = len(mb.verts)
    mb.ellipsoid(c, (s * rng.uniform(0.9, 1.35), s * rng.uniform(0.85, 1.15), s * squash), mat, shade(rng), segs=9, rings=6, smooth=False)
    for i in range(n, len(mb.verts)):
        mb.verts[i] = tuple(a + rng.uniform(-0.09, 0.09) * s for a in mb.verts[i])


def beam(mb, mat, p, q, w, rng):
    p, q = V(p), V(q)
    mb.tube([p, p.lerp(q, 0.001), p.lerp(q, 0.5), q], [w * 0.02, w, w * 0.97, w * 0.94], mat, shade(rng), sides=10)


# ── the places ───────────────────────────────────────────────────────────────
def fire_tower(mb, M):
    rng = C.rng_for("tower")
    H = 5.4
    foot, top = 1.05, 0.72
    legs = [(sx, sy) for sy in (1, -1) for sx in (-1, 1)]
    for sx, sy in legs:
        rock(mb, M["stone"], (sx * foot, sy * foot * 0.8, 0.05), 0.2, rng)
        beam(mb, M["wood"], (sx * foot, sy * foot * 0.8, 0), (sx * top, sy * top * 0.8, H), 0.085, rng)
    levels = [0.25, 1.9, 3.5, H - 0.1]
    at = lambda sx, sy, z: V((sx * C_lerp(foot, top, z / H), sy * 0.8 * C_lerp(foot, top, z / H), z))
    for a, b in ((0, 1), (1, 3), (3, 2), (2, 0)):
        (ax, ay), (bx, by) = legs[a], legs[b]
        for i, z in enumerate(levels):
            beam(mb, M["wood"], at(ax, ay, z), at(bx, by, z), 0.05, rng)
            if i + 1 < len(levels):
                z2 = levels[i + 1]
                beam(mb, M["wood"], at(ax, ay, z), at(bx, by, z2), 0.035, rng)
                beam(mb, M["wood"], at(bx, by, z), at(ax, ay, z2), 0.035, rng)
    # deck with a rail, then the cabin
    for i in range(12):
        mb.box((-1.16 + i * 0.211, 0, H), (0.2, 2.0, 0.07), M["wood"], shade(rng))
    for sx in (-1.18, -0.4, 0.4, 1.18):
        for sy in (-0.96, 0.96):
            beam(mb, M["wood"], (sx, sy, H), (sx, sy, H + 0.55), 0.03, rng)
    for sy in (-0.96, 0.96):
        for z in (0.3, 0.55):
            beam(mb, M["wood"], (-1.2, sy, H + z), (1.2, sy, H + z), 0.026, rng)
    for sx in (-1.18, 1.18):
        for z in (0.3, 0.55):
            beam(mb, M["wood"], (sx, -0.96, H + z), (sx, 0.96, H + z), 0.026, rng)
    mb.box((0, 0.05, H + 0.36), (1.5, 1.2, 0.68), M["roof"], (0.95, 0.95, 0.95))
    mb.box((0, 0.05, H + 0.95), (1.46, 1.16, 0.56), M["glass"])
    for x in (-0.74, -0.37, 0.0, 0.37, 0.74):
        mb.box((x, -0.55, H + 0.95), (0.05, 0.05, 0.56), M["wood"], (1.2, 1.2, 1.15))
    for x in (-0.74, 0.74):
        mb.box((x, 0.64, H + 0.95), (0.05, 0.05, 0.56), M["wood"], (1.2, 1.2, 1.15))
    e, z0, z1 = 1.02, H + 1.22, H + 1.85
    pts = [(-e, -0.82, z0), (e, -0.82, z0), (e, 0.92, z0), (-e, 0.92, z0), (0, 0.05, z1)]
    mb.add(pts, [(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4), (3, 2, 1, 0)], M["roof"], (0.8, 0.8, 0.8), False)
    mb.tube([V((0, 0.05, z1 - 0.05)), V((0, 0.05, z1 + 0.5))], [0.018, 0.01], M["iron"], sides=6)
    # the ladder up the front
    for sx in (-0.17, 0.17):
        beam(mb, M["grey"], (sx, -1.35, 0), (sx, -0.98, H + 0.1), 0.03, rng)
    for i in range(22):
        t = (i + 0.7) / 22
        y = C_lerp(-1.35, -0.98, t)
        beam(mb, M["grey"], (-0.17, y, t * H), (0.17, y, t * H), 0.02, rng)


def C_lerp(a, b, t):
    return a + (b - a) * t


def wall(mb, M, a, b, height, rng, thick=0.3):
    """Dry-laid courses from a to b; height(t) = how much of it still stands."""
    a, b = V((*a, 0)), V((*b, 0))
    d = b - a
    ang = math.atan2(d.y, d.x)
    z, course = 0.0, 0
    while z < 3.2:
        h = rng.uniform(0.15, 0.2)
        x = -rng.uniform(0, 0.15)
        while x < d.length:
            w = rng.uniform(0.2, 0.42)
            t = min(max((x + w * 0.5) / d.length, 0), 1)
            if z + h * 0.6 < height(t) + rng.uniform(-0.1, 0.1):
                p = a + d * t
                mb.box((p.x, p.y, z + h * 0.5), (w * 0.95, thick * rng.uniform(0.9, 1.08), h * 0.94), M["stone"], shade(rng, 0.72, 1.2), rot_z=ang + rng.uniform(-0.03, 0.03))
                if z + h > height(t) - 0.14 and rng.random() < 0.55:
                    mb.ellipsoid((p.x, p.y, z + h), (w * 0.5, thick * 0.5, 0.045), M["moss"], shade(rng))
            x += w
        z += h
        course += 1


def ruin(mb, M, kettle=True):
    rng = C.rng_for("ruin")
    # flagstones with grass between
    for i in range(46):
        x, y = rng.uniform(-1.9, 1.9), rng.uniform(-1.15, 1.2)
        mb.box((x, y, 0.008 + 0.0009 * i), (rng.uniform(0.3, 0.55), rng.uniform(0.25, 0.42), 0.03), M["stone"], shade(rng, 0.62, 0.92), rot_z=rng.uniform(-0.2, 0.2))
    wall(mb, M, (-2.1, 1.35), (0.55, 1.35), lambda t: 1.5 - 0.7 * t + 0.25 * math.sin(t * 9), rng)
    wall(mb, M, (-2.1, -1.2), (-2.1, 1.35), lambda t: 0.45 + 1.1 * t ** 1.6, rng)
    wall(mb, M, (-2.1, -1.35), (-0.75, -1.35), lambda t: 0.55 - 0.3 * t, rng)
    wall(mb, M, (0.9, -1.35), (2.1, -1.35), lambda t: 0.2 + 0.35 * t, rng)
    wall(mb, M, (2.1, -1.3), (2.1, 0.5), lambda t: 0.6 + 0.25 * math.sin(t * 7), rng)
    # the chimney and its hearth
    for side, x in ((0, 0.72), (1, 1.72)):
        wall(mb, M, (x, 0.95), (x, 1.5), lambda t: 1.05, rng, 0.28)
    wall(mb, M, (0.6, 1.5), (1.85, 1.5), lambda t: 1.6, rng, 0.3)
    mb.box((1.22, 1.15, 1.12), (1.34, 0.7, 0.16), M["stone"], (1.05, 1.0, 0.95))
    for k in range(9):
        z = 1.28 + k * 0.17
        w = 1.05 - 0.05 * k
        for j in range(4):
            for y in (0.95, 1.4):
                mb.box((1.22 - w / 2 + (j + 0.5) * w / 4, y, z), (w / 4 * 0.95, 0.24, 0.16), M["stone"], shade(rng, 0.72, 1.2))
        for x in (1.22 - w / 2, 1.22 + w / 2 - 0.12):
            mb.box((x + 0.06, 1.18, z), (0.2, 0.3, 0.16), M["stone"], shade(rng, 0.72, 1.2))
    mb.box((1.22, 1.3, 0.5), (0.72, 0.3, 1.0), M["dark"])
    # what's left of the roof: two fallen rafters
    beam(mb, M["grey"], (-1.95, 1.2, 1.35), (-0.5, -0.45, 0.06), 0.065, rng)
    beam(mb, M["grey"], (-0.9, 1.3, 1.05), (0.2, 0.0, 0.05), 0.055, rng)
    # a split barrel by the wall
    for i in range(11):
        a = i * math.tau / 14 + 2.0
        x, y = -1.45 + math.cos(a) * 0.24, -0.72 + math.sin(a) * 0.24
        mb.box((x, y, 0.27), (0.1, 0.03, 0.54 * rng.uniform(0.7, 1.0)), M["wood"], shade(rng, 0.7, 1.0), rot_z=a + math.pi / 2)
    if kettle:
        c = V((0.35, -0.25, 0))
        prof = [(0.0, 0.10), (0.04, 0.3), (0.16, 0.44), (0.34, 0.5), (0.52, 0.46), (0.62, 0.38), (0.66, 0.42), (0.68, 0.42)]
        mb.tube([c + V((0, 0, z + 0.05)) for z, _ in prof], [r for _, r in prof], M["copper"], sides=28, cap=False)
        mb.tube([c + V((0, 0, 0.70)), c + V((0, 0, 0.715))], [0.45, 0.45], M["verd"], sides=28, cap=False)
        mb.ellipsoid(c + V((0, 0, 0.62)), (0.37, 0.37, 0.03), M["dark"])
        for s in (-1, 1):
            mb.tube([c + V((s * 0.45, 0, 0.55)), c + V((s * 0.6, 0, 0.6)), c + V((s * 0.6, 0, 0.42)), c + V((s * 0.47, 0, 0.36))], [0.025] * 4, M["iron"], sides=7)
    # ivy up the back wall and out of the cracks
    for k in range(260):
        t = rng.random()
        x = C_lerp(-2.05, 0.2, t ** 1.4)
        z = rng.random() * (1.35 - 0.6 * t)
        if rng.random() < z * 0.35:
            continue
        g = rng.uniform(0.7, 1.25)
        C.add_leaf(mb, V((x, 1.17, z)), V((rng.uniform(-1, 1), -0.6, rng.uniform(-0.8, 0.4))), 0.13, 0.055, M["leaf"], (g, g, g * 0.9), "ovate", nu=1, nv=3, up=V((0, -1, 0.3)))
    for k in range(60):
        x, y = rng.uniform(-2.3, 2.3), rng.choice([rng.uniform(-1.7, -1.45), rng.uniform(-0.9, 1.0)])
        for j in range(5):
            g = rng.uniform(0.8, 1.3)
            C.add_leaf(mb, V((x, y, 0)), V((rng.uniform(-0.5, 0.5), rng.uniform(-0.4, 0.3), 1)), rng.uniform(0.12, 0.26), 0.012, M["leaf"], (g, g, g * 0.8), "lance", nu=1, nv=2)
    for k in range(14):
        rock(mb, M["stone"], (rng.uniform(-2.5, 2.6), rng.choice([-1.75, 0.8]) + rng.uniform(-0.2, 0.2), 0.05), rng.uniform(0.07, 0.17), rng)


def dock(mb, M):
    """Runs north from the origin (the shore) out over the water."""
    rng = C.rng_for("dock")
    L, W = 2.5, 1.15
    for y in (0.12, 0.95, 1.75, 2.42):
        for sx in (-1, 1):
            z = 0.62 if y > 2 else 0.42
            mb.tube([V((sx * W * 0.52, y, -0.25)), V((sx * W * 0.52, y, z))], [0.075, 0.07], M["grey"], shade(rng, 0.7, 0.9), sides=10)
            mb.ellipsoid((sx * W * 0.52, y, z), (0.07, 0.07, 0.02), M["grey"], (1.2, 1.2, 1.15))
    for sx in (-1, 1):
        mb.box((sx * W * 0.4, L * 0.5, 0.09), (0.1, L, 0.12), M["grey"], (0.6, 0.6, 0.6))
    n = 15
    for i in range(n):
        y = (i + 0.5) * L / n
        mb.box((rng.uniform(-0.02, 0.02), y, 0.18), (W * rng.uniform(0.97, 1.05), L / n * 0.9, 0.05), M["grey"], shade(rng, 0.85, 1.3), rot_z=rng.uniform(-0.015, 0.015))
    # a stool, and a lantern on the end post
    c = V((-0.24, 1.98, 0.2))
    for i in range(3):
        a = i * math.tau / 3
        beam(mb, M["wood"], c + V((math.cos(a) * 0.15, math.sin(a) * 0.12, 0)), c + V((math.cos(a) * 0.09, math.sin(a) * 0.07, 0.24)), 0.018, rng)
    mb.tube([c + V((0, 0, 0.24)), c + V((0, 0, 0.29))], [0.17, 0.17], M["wood"], (1.1, 1.1, 1.05), sides=18)
    p = V((W * 0.52, 2.42, 0.62))
    mb.tube([p, p + V((0, 0, 0.05))], [0.07, 0.07], M["iron"], sides=10)
    mb.tube([p + V((0, 0, 0.05)), p + V((0, 0, 0.21))], [0.055, 0.055], glow("Lamp", "#ffd58a", 0.9), sides=10)
    mb.tube([p + V((0, 0, 0.21)), p + V((0, 0, 0.3))], [0.08, 0.015], M["iron"], sides=10)
    for k in range(26):       # reeds at the landing
        sx = rng.choice([-1, 1])
        b = V((sx * rng.uniform(0.75, 1.15), rng.uniform(-0.15, 0.35), 0))
        g = rng.uniform(0.8, 1.2)
        C.add_leaf(mb, b, V((rng.uniform(-0.25, 0.25), rng.uniform(-0.2, 0.1), 1)), rng.uniform(0.4, 0.75), 0.02, M["leaf"], (g, g, g * 0.8), "strap", nu=1, nv=4)


def char_pit(mb, M, state):
    """A ring of stones round a pit of logs: cold, burning, or charred and ready."""
    rng = C.rng_for("pit")
    for i in range(5):        # trampled earth round it, then the ash bed
        k = 1.0 - i * 0.05
        mb.ellipsoid((rng.uniform(-0.05, 0.05), rng.uniform(-0.04, 0.04), 0.0), (1.12 * k, 0.88 * k, 0.03 + 0.006 * i), M["soil"], shade(rng, 0.85, 1.05), segs=26, rings=6)
    mb.ellipsoid((0, 0, 0.03), (0.66, 0.5, 0.05), M["ash"], (0.75, 0.72, 0.7), segs=24, rings=6)
    n = 17
    for i in range(n):
        a = i * math.tau / n
        rock(mb, M["stone"], (math.cos(a) * 0.8, math.sin(a) * 0.62, 0.08), rng.uniform(0.13, 0.17), rng, 0.8)
    if state == "cold":
        for a, w in ((0.4, 0.05), (2.3, 0.045), (1.4, 0.04)):
            d = V((math.cos(a), math.sin(a) * 0.7, 0)) * 0.38
            beam(mb, M["char"], -d + V((0, 0, 0.1)), d + V((0, 0, 0.13)), w, rng)
        return
    mat = M["wood"] if state == "burning" else M["char"]
    for j in range(3):
        for i in range(4 - j):
            x = (i - (3 - j) / 2) * 0.24
            z = 0.16 + j * 0.18
            if j % 2 == 0:
                beam(mb, mat, (x, -0.36, z), (x, 0.36, z), 0.1, rng)
            else:
                beam(mb, mat, (-0.42, x * 0.75, z), (0.42, x * 0.75, z), 0.095, rng)
    if state == "burning":
        for k in range(110):
            x, y = rng.gauss(0, 0.19), rng.gauss(0, 0.15)
            h = rng.uniform(0.16, 0.5) * (1.15 - min(abs(x) * 2, 0.85))
            hot = rng.random()
            m = glow("Fire%d" % int(hot * 3), ["#ff7a1e", "#ffab35", "#ffd970"][int(hot * 3)], 1.3)
            C.add_leaf(mb, V((x, y - 0.05, 0.3 + rng.random() * 0.25)), V((rng.uniform(-0.25, 0.25), rng.uniform(-0.2, 0.1), 1)), h, h * 0.13, m, (1, 1, 1), "lance", fold=0.1, droop=0.0, nu=1, nv=5, up=V((0, -1, 0)))
        for k in range(40):
            mb.ellipsoid((rng.gauss(0, 0.28), rng.gauss(0, 0.2), 0.1), (0.035, 0.03, 0.025), glow("Ember", "#ff5a1c", 1.4), segs=6, rings=4)


def cairn(mb, M):
    rng = C.rng_for("cairn")
    z = 0.0
    for i, r in enumerate((0.42, 0.36, 0.3, 0.25, 0.19, 0.14, 0.09)):
        h = r * 0.55
        rock(mb, M["stone"], (rng.uniform(-0.03, 0.03), rng.uniform(-0.03, 0.03), z + h * 0.8), r * 0.85, rng, 0.52)
        z += h * 1.45
    for k in range(8):
        a = k * 0.8
        rock(mb, M["stone"], (math.cos(a) * 0.55, math.sin(a) * 0.4, 0.03), rng.uniform(0.06, 0.12), rng)


FLOWERS = {"white": ("#fbf7ec", "#f0c23a"), "yellow": ("#f8cf35", "#c98a1c"), "violet": ("#a07be0", "#f3e08a"), "pink": ("#f08aa8", "#f6e3a0")}


def flowers(mb, M, colour, n):
    rng = C.rng_for("flower", colour, n)
    pc, cc = C.srgb(FLOWERS[colour][0]), C.srgb(FLOWERS[colour][1])
    for k in range(7 + 2 * n):
        a, r = k * 2.39996 + n, 0.36 * math.sqrt((k + 0.3) / 9)
        b = V((math.cos(a) * r, math.sin(a) * r * 0.8, 0))
        h = rng.uniform(0.16, 0.34)
        top = b + V((rng.uniform(-0.05, 0.05), rng.uniform(-0.05, 0.02), h))
        g = rng.uniform(0.8, 1.2)
        mb.tube([b, b.lerp(top, 0.5), top], [0.008, 0.007, 0.006], M["leaf"], (g, g, g), sides=4)
        for j in range(3):
            C.add_leaf(mb, b, V((rng.uniform(-0.8, 0.8), rng.uniform(-0.8, 0.4), 0.8)), rng.uniform(0.1, 0.18), 0.02, M["leaf"], (g, g, g * 0.85), "lance", nu=1, nv=3)
        s = rng.uniform(0.85, 1.15)
        k2 = rng.uniform(0.85, 1.05)
        face = V((rng.uniform(-0.3, 0.3), -0.55, 1)).normalized()
        sx, sy, nn = C.frame_from(face.orthogonal(), face)
        for j in range(7):
            t = j * math.tau / 7
            d = sx * math.cos(t) + sy * math.sin(t) + face * 0.2
            C.add_leaf(mb, top, d, 0.075 * s, 0.024 * s, M["petal"], tuple(v * k2 for v in pc), "obovate", fold=0.05, droop=0.1, nu=1, nv=3, up=face)
        mb.ellipsoid(top + face * 0.012, (0.024 * s,) * 3, M["petal"], cc, segs=8, rings=5)


def lily(mb, M, n):
    rng = C.rng_for("lily", n)
    for k in range(3 + n):
        a, r = k * 2.39996 + n * 1.3, 0.34 * math.sqrt(k / 2.5)
        c = V((math.cos(a) * r, math.sin(a) * r, 0.012 + 0.004 * k))
        R, cut, segs = rng.uniform(0.16, 0.25), rng.uniform(0, math.tau), 22
        g = rng.uniform(0.8, 1.25)
        verts = [c]
        for i in range(segs + 1):
            t = cut + 0.28 + (math.tau - 0.56) * i / segs
            verts.append(c + V((math.cos(t) * R, math.sin(t) * R, 0.012)))
        mb.add(verts, [(0, i + 1, i + 2) for i in range(segs)], M["pad"], (g, g, g * 0.9), False)
    if n != 1:
        c = V((0.02, -0.02, 0.05))
        for ring, (cnt, ln, up) in enumerate(((9, 0.13, 0.35), (7, 0.11, 0.9), (5, 0.08, 1.8))):
            for j in range(cnt):
                t = j * math.tau / cnt + ring * 0.35
                C.add_leaf(mb, c, V((math.cos(t), math.sin(t), up)), ln, 0.032, M["petal"], C.srgb(["#f6b7cb", "#fbd9e3", "#fff3f5"][ring]), "lance", fold=0.3, droop=-0.1, nu=1, nv=4)
        mb.ellipsoid(c + V((0, 0, 0.05)), (0.025, 0.025, 0.025), M["petal"], C.srgb("#f4c53c"), segs=8, rings=5)


def mushrooms(mb, M, n):
    rng = C.rng_for("mush", n)
    cap = C.srgb("#c2452e" if n == 0 else "#c99a5c")
    for k in range(6):
        a, r = k * 2.39996, 0.22 * math.sqrt(k / 4)
        c, s = V((math.cos(a) * r, math.sin(a) * r, 0)), rng.uniform(0.6, 1.2)
        mb.tube([c, c + V((0, 0, 0.13 * s))], [0.028 * s, 0.02 * s], M["petal"], C.srgb("#efe5cf"), sides=9)
        mb.ellipsoid(c + V((0, 0, 0.13 * s)), (0.085 * s, 0.085 * s, 0.05 * s), M["petal"], cap, segs=14, rings=8)
        if n == 0:
            for j in range(7):
                t, e = j * 2.4, 0.25 + 0.1 * j
                d = V((math.cos(t) * math.sin(e), math.sin(t) * math.sin(e), math.cos(e)))
                mb.ellipsoid(c + V((0, 0, 0.13 * s)) + V((d.x * 0.083, d.y * 0.083, d.z * 0.05)) * s, (0.011 * s,) * 3, M["petal"], C.srgb("#fff6e6"), segs=6, rings=4)


THINGS = {
    "fire_tower": fire_tower, "ruin": ruin, "ruin_nokettle": lambda mb, M: ruin(mb, M, False), "dock": dock, "cairn": cairn,
    "char_pit_cold": lambda mb, M: char_pit(mb, M, "cold"), "char_pit_burning": lambda mb, M: char_pit(mb, M, "burning"),
    "char_pit_ready": lambda mb, M: char_pit(mb, M, "ready"),
}
for _c in FLOWERS:
    for _n in range(2):
        THINGS["flower_%s_%d" % (_c, _n)] = lambda mb, M, c=_c, n=_n: flowers(mb, M, c, n)
for _n in range(3):
    THINGS["lily_%d" % _n] = lambda mb, M, n=_n: lily(mb, M, n)
for _n in range(2):
    THINGS["mushrooms_%d" % _n] = lambda mb, M, n=_n: mushrooms(mb, M, n)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(THINGS)
    new = {}
    for key in only:
        C.reset()
        C.set_samples(64)
        mb = C.MB(key)
        THINGS[key](mb, mats())
        mb.build()
        if not key.startswith("lily"):
            C.shadow_plane(*SHADOW)
        w, h, an = C.frame(margin_px=6, shadow_rect=SHADOW, include_shadows=not key.startswith("lily"))
        C.render(os.path.join(OUT, key + ".png"))
        if not key.startswith("lily"):
            C.soften_shadow(os.path.join(OUT, key + ".png"))
        new[key] = {"w": w, "h": h, "anchor": [round(an[0], 2), round(an[1], 2)]}
        print("rendered", key, w, h, flush=True)
    with open(META + ".lock", "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        d = json.load(open(META))
        d.update(new)
        json.dump(d, open(META, "w", newline="\r\n"), indent=1)
    os.remove(META + ".lock")


main()
