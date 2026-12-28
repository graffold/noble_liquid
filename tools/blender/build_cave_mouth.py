"""The way into the cave from outside (assets/cave/outside):

  cave_mouth     the timbered mouth in the cave hill, seen from the yard: it opens
                 to the south-west, towards the bridge, with rails, a lamp, an ore
                 cart and the sign
  spring_falls   where the creek comes out of the hill
  back_exit      the hole in a mossy outcrop beside the hidden still

Run:  python tools/blender/build_cave_mouth.py [outdir] [only=name,name]
Rock is the same grey-brown as the forest's mountains; light from the bottom-left,
like the forest's (inside the cave it's the top-left).
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cave_kit import *  # noqa: E402,F403
from build_cave_props import black, lantern_at  # noqa: E402


SUN = (0.55, 0.6, -1.0)


def stone(rnd):
    k = rnd.choice([0.86, 0.95, 1.04, 1.14])
    return mat("st%.2f" % k, (0.47 * k, 0.43 * k, 0.385 * k), 0.85, vary=0.2, scale=2.5)


def moss(rnd):
    k = rnd.choice([0.85, 1.0, 1.15])
    return mat("moss%.2f" % k, (0.35 * k, 0.43 * k, 0.21 * k), 0.95, vary=0.25, scale=7)


def tuft(rnd, x, y, z, r):
    for _ in range(9):
        a, q = rnd.uniform(0, math.tau), rnd.uniform(0, 1) ** 0.5
        ball(moss(rnd), (x + math.cos(a) * r * q, y + math.sin(a) * r * q * 0.8, z), r * rnd.uniform(0.28, 0.5), (1, 1, 0.45))


def cave_mouth():
    # x, y here are along / out of the mouth; T turns that to face the south-west
    reset(5.6, 5.6, 40, 100, (0.95, 0.35, 0.6), sun=SUN)
    ang = math.radians(-52)              # out of the mouth = this far round from straight down the screen
    ca, sa = math.cos(ang), math.sin(ang)

    def T(along, out, z):                # along: right-hand side as you look at the mouth
        return (along * ca - (-out) * sa, along * sa + (-out) * ca, z)
    rnd = random.Random(8)
    # the dark inside
    box(black(), T(0, -0.55, 0.85), (1.75, 1.0, 1.7), (0, 0, ang), 0)
    # rock heaped round and over it
    for a, o, z, r in [(-1.55, -0.45, 0.45, 0.80), (1.55, -0.45, 0.45, 0.82), (-1.25, -0.60, 1.35, 0.70), (1.20, -0.65, 1.35, 0.72),
                       (0.0, -0.80, 2.10, 0.92), (-0.80, -1.10, 1.95, 0.80), (0.85, -1.15, 2.00, 0.82), (-2.05, -1.0, 0.45, 0.78),
                       (2.05, -1.0, 0.50, 0.85), (0.0, -1.75, 1.75, 1.10), (1.35, -1.75, 1.20, 1.0), (-1.35, -1.75, 1.15, 1.0),
                       (-1.75, 0.10, 0.18, 0.42), (1.85, 0.05, 0.20, 0.45), (0.2, -2.6, 0.9, 1.1), (2.2, -1.9, 0.4, 0.9), (-2.2, -1.9, 0.4, 0.8)]:
        rock(stone(rnd), T(a, o, z), (r, r * 0.92, r * 0.88), rnd.randrange(999), 0.34, 5)
    for a, o, z, r in [(0.05, -1.0, 2.86, 0.42), (-0.9, -1.35, 2.62, 0.30), (0.95, -1.5, 2.68, 0.34), (1.4, -1.9, 2.10, 0.30),
                       (-1.4, -0.8, 1.98, 0.22), (2.1, -1.1, 1.22, 0.25), (-2.1, -1.1, 1.14, 0.22)]:
        tuft(rnd, *T(a, o, z), r)
    # the timber set: two posts, a lintel, a second set further in
    for d, sh in ((0.10, 0.95), (-0.45, 0.6)):
        for s in (-1, 1):
            beam(wood(sh), T(s * 0.88, d, 0), T(s * 0.80, d, 1.62), 0.23)
        beam(wood(sh * 0.95), T(-1.12, d, 1.72), T(1.12, d, 1.72), 0.25, 0.25)
    for s in (-1, 1):
        beam(wood(0.8), T(s * 0.80, 0.12, 1.20), T(s * 0.42, 0.12, 1.62), 0.12)
    # the sign on the lintel
    box(wood(1.12), T(0, 0.27, 1.76), (1.35, 0.07, 0.40), (0, 0, ang), 0.02)
    cu = bpy.data.curves.new("sign", "FONT")
    cu.body = "THE CAVE"
    cu.size = 0.27
    cu.align_x, cu.align_y = "CENTER", "CENTER"
    cu.extrude = 0.012
    t = bpy.data.objects.new("sign", cu)
    t.location = T(0, 0.32, 1.755)
    t.rotation_euler = (math.radians(90), 0, ang)
    cu.materials.append(mat("ink", (0.98, 0.90, 0.68), 0.6, emit=0.15))
    bpy.context.scene.collection.objects.link(t)
    # rails out of the dark
    rust, shine = mat("rust", (0.45, 0.33, 0.27), 0.6, 0.35), mat("shine", (0.70, 0.69, 0.68), 0.35, 0.6)
    for i in range(7):
        o = -0.35 + i * 0.27
        beam(wood(0.62), T(-0.46, o, 0.025), T(0.46, o, 0.025), 0.12, 0.05)
    for s in (-1, 1):
        beam(rust, T(s * 0.27, -0.6, 0.075), T(s * 0.27, 1.42, 0.075), 0.06, 0.05)
        beam(shine, T(s * 0.27, -0.6, 0.105), T(s * 0.27, 1.42, 0.105), 0.028, 0.02)
    # lamp on the post, and its light in the mouth
    x, y, z = T(-1.02, 0.34, 1.05)
    lantern_at(x, y, z, 0.85)
    beam(iron(), T(-0.9, 0.18, 1.48), T(-1.04, 0.38, 1.48), 0.03)
    lp = bpy.data.objects.new("lamp", bpy.data.lights.new("lamp", "POINT"))
    lp.data.energy, lp.data.color, lp.data.shadow_soft_size = 14, (1.0, 0.72, 0.36), 0.15
    lp.location = T(-0.95, 0.62, 1.15)
    bpy.context.scene.collection.objects.link(lp)
    # an ore cart off to the side
    cx, cy, _ = T(1.62, 0.72, 0)
    a2 = ang + 0.5
    tub = mat("tub", (0.33, 0.40, 0.44), 0.5, 0.45, vary=0.2, scale=5)
    box(tub, (cx, cy, 0.36), (0.72, 0.50, 0.40), (0, 0, a2), 0.05)
    box(black(), (cx, cy, 0.557), (0.62, 0.40, 0.01), (0, 0, a2), 0)
    for i in range(12):
        u, v = rnd.uniform(-0.24, 0.24), rnd.uniform(-0.14, 0.14)
        r = rnd.uniform(0.08, 0.13)
        m = [stone(rnd), mat("cu", (0.80, 0.45, 0.25), 0.5, 0.3, vary=0.15)][i % 3 == 0]
        rock(m, (cx + u * math.cos(a2) - v * math.sin(a2), cy + u * math.sin(a2) + v * math.cos(a2), 0.58), (r, r, r), i, detail=3)
    for u in (-0.22, 0.22):
        for v in (-0.27, 0.27):
            p = lambda w: (cx + u * math.cos(a2) - w * math.sin(a2), cy + u * math.sin(a2) + w * math.cos(a2), 0.12)
            rod(iron(), p(v - 0.03), p(v + 0.03), 0.12)
    for i in range(16):
        a, o = rnd.uniform(-1.9, 1.9), rnd.uniform(0.25, 1.2)
        if abs(a) > 0.75:
            r = rnd.uniform(0.04, 0.11)
            rock(stone(rnd), T(a, o, r * 0.4), (r, r, r * 0.8), i + 60, detail=3)


def spring_falls():
    reset(3.0, 2.9, 40, 100, (0, 0.35, 0.45), sun=SUN)
    rnd = random.Random(21)
    ws = [mat("w%d" % i, c, 0.3, emit=0.08) for i, c in enumerate([(0.20, 0.45, 0.70), (0.30, 0.56, 0.80), (0.75, 0.88, 0.97)])]
    box(black(), (0, 0.52, 0.55), (1.2, 0.05, 0.7), bevel=0)
    for i in range(26):
        x = -0.55 + i * 0.044
        y = rnd.uniform(-0.04, 0.06)
        H = rnd.uniform(0.72, 0.84)
        tube(ws[i % 3], [(x, 0.6, H), (x, 0.38 + y, H - 0.05), (x, 0.20 + y, H * 0.55), (x, 0.10 + y, 0.0)], 0.036)
    for i in range(40):
        ball(ws[2], (rnd.uniform(-0.6, 0.6), 0.02 + rnd.gauss(0, 0.07), 0.02), rnd.uniform(0.03, 0.075), (1, 1, 0.5))
    for s in (-1, 1):
        for x, y, z, r in [(0.88, 0.45, 0.35, 0.46), (0.95, 0.02, 0.12, 0.32), (1.12, -0.40, 0.05, 0.22), (0.62, 0.72, 0.9, 0.34)]:
            rock(stone(rnd), (s * x, y, z), (r, r, r), rnd.randrange(999), 0.34, 5)
    rock(stone(rnd), (0, 0.86, 1.08), (0.62, 0.40, 0.34), 5, 0.34, 5)
    tuft(rnd, 0.1, 0.8, 1.42, 0.22)
    tuft(rnd, -0.9, 0.5, 0.80, 0.18)


def back_exit():
    # 1 unit = 32 px here (rendered at 128 px a unit, drawn at a quarter)
    reset(4.4, 3.8, 40, 100, (0, 0.45, 0.55), sun=SUN)
    rnd = random.Random(31)
    box(black(), (0, 0.05, 0.62), (1.35, 0.3, 1.25), bevel=0.25)
    for x, y, z, r in [(-1.15, 0.25, 0.45, 0.72), (1.15, 0.25, 0.45, 0.74), (-0.72, 0.42, 1.28, 0.60), (0.75, 0.42, 1.30, 0.62), (0.0, 0.55, 1.60, 0.70),
                       (-0.55, 1.0, 1.1, 0.8), (0.65, 1.0, 1.1, 0.85), (-1.45, 0.75, 0.4, 0.6), (1.5, 0.8, 0.4, 0.62), (-1.35, -0.32, 0.1, 0.27), (1.05, -0.42, 0.08, 0.22)]:
        rock(stone(rnd), (x, y, z), (r, r * 0.9, r * 0.9), rnd.randrange(999), 0.34, 5)
    for x, y, z, r in [(0.0, 0.62, 2.16, 0.36), (-0.72, 0.50, 1.80, 0.25), (0.85, 0.55, 1.84, 0.28), (-1.2, 0.35, 1.06, 0.22), (1.35, 0.55, 1.02, 0.24)]:
        tuft(rnd, x, y, z, r)
    for s in (-1, 1):       # the top of the ladder
        beam(wood(0.72), (s * 0.27, -0.12, -0.1), (s * 0.27, -0.24, 0.72), 0.09)
    for z in (0.12, 0.36, 0.60):
        rod(wood(0.95), (-0.32, -0.16 - z * 0.12, z), (0.32, -0.16 - z * 0.12, z), 0.04)
    pipe = mat("pipe", (0.58, 0.38, 0.26), 0.55, 0.4, vary=0.2)
    rod(pipe, (0.60, 0.0, 0.34), (0.62, -0.55, 0.10), 0.085)
    ball(pipe, (0.62, -0.55, 0.10), 0.10)
    rod(pipe, (0.62, -0.55, 0.09), (0.64, -1.05, 0.09), 0.085)
    rod(pipe, (0.638, -1.0, 0.09), (0.64, -1.07, 0.09), 0.11)
    leaf = [mat("lf%d" % i, c, 0.8) for i, c in enumerate([(0.33, 0.50, 0.24), (0.26, 0.42, 0.19), (0.45, 0.60, 0.30)])]
    for x0, n, drop in ((-0.60, 11, 0.62), (-0.42, 7, 0.30), (0.10, 5, 0.20), (0.44, 8, 0.36), (0.60, 12, 0.70)):
        for i in range(n):      # ivy trailing over the hole
            ball(rnd.choice(leaf), (x0 + rnd.uniform(-0.05, 0.05), -0.20, 1.30 - drop * i / n), rnd.uniform(0.045, 0.08), (1, 0.4, 0.8))


JOBS = {"cave_mouth": cave_mouth, "spring_falls": spring_falls, "back_exit": back_exit}

if __name__ == "__main__":
    out, only = out_dir("assets/cave/outside")
    for name, fn in JOBS.items():
        if not only or name in only:
            fn()
            shoot(os.path.join(out, name + ".png"))
