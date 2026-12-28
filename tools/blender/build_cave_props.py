"""Things inside the cave (assets/cave/props), 128 px to one 64 px square, so the
game draws them at half size. The camera leans back a little from overhead,
except ore and things that lie flat.

  ladder_down / ladder_up / ladder_both   the ways between floors
  beam            timbers holding a dug square up
  rail            one square of the haulage way's track (repeats up and down)
  lantern         an old miner's lantern (lit)
  lift            the mine lift's cage
  camp            the OG's bedroll, pack and lantern
  ore_metal / ore_crystal / ore_lump / ore_salt   ore showing in the rock, pale
                  grey: the game tints them by mineral
  stalagmite_0..2, stones_0..2, mushroom_0..1   dressing
  pool            the underground pool, flecks of gold in it
  spring_pool     the limestone spring's pool
  cellar          the flagged corner where barrels will go
  waterfall / icefall   the drop between two floors, running / frozen
  mouth_frame     the timber frame round daylight at the way out
  pantry_door     plank door in the crawlway's west wall
  back_exit       the ladder up to the forest

Run:  python tools/blender/build_cave_props.py [outdir] [only=name,name]
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cave_kit import *  # noqa: E402,F403


def stone(shade=1.0, tint=(0.46, 0.42, 0.39)):
    return mat("stone%.2f%.2f" % (shade, tint[0]), tuple(x * shade for x in tint), 0.85, vary=0.2, scale=4)


def black():
    return mat("black", (0.015, 0.013, 0.02), 1.0)


def ladder(kind):
    down, up = kind in ("down", "both"), kind in ("up", "both")
    reset(1, 1.5, 32, 128, (0, 0.18, 0.1))
    if down:      # a hole hacked through the floor: a ring of broken stone round the dark
        box(black(), (0, 0, 0.004), (0.66, 0.66, 0.006), bevel=0)
        rnd = random.Random(3)
        for i in range(17):
            a = i / 17 * math.tau
            r = 0.40 / max(abs(math.cos(a)), abs(math.sin(a))) ** 0.75
            rock(stone(rnd.uniform(0.75, 1.1)), (math.cos(a) * r, math.sin(a) * r, 0.02),
                 (rnd.uniform(0.08, 0.12), rnd.uniform(0.07, 0.10), 0.08), i, detail=3)
    w, d = wood(1.0), wood(0.8)
    if up:
        a, b = Vector((0, -0.12, 0.0)), Vector((0, 0.32, 1.05))
    else:
        a, b = Vector((0, -0.18, 0.02)), Vector((0, 0.20, 0.42))
    for s in (-1, 1):
        beam(d, a + Vector((s * 0.21, 0, 0)), b + Vector((s * 0.21, 0, 0)), 0.065, 0.065)
    n = 7 if up else 4
    for i in range(n):
        p = a.lerp(b, (i + 0.55) / n)
        rod(w, p + Vector((-0.24, -0.02, 0.02)), p + Vector((0.24, -0.02, 0.02)), 0.03)


def t_beam():
    reset(1, 1, 0, 128)
    for y in (0.36, -0.36):
        beam(wood(0.95), (-0.46, y, 0.75), (0.46, y, 0.75), 0.13, 0.12)
    for x in (-0.38, 0.38):
        for y in (0.36, -0.36):
            rod(wood(0.7), (x, y, 0), (x, y, 0.69), 0.085)
            rod(iron(), (x, y, 0.80), (x, y, 0.83), 0.028)
        beam(wood(0.8), (x, -0.30, 0.68), (x, 0.30, 0.68), 0.05, 0.05)


def t_rail():
    reset(1, 1, 0, 128, shadow=True)
    for k in range(-5, 6):       # ties, three to a square, wrapping
        i = k % 3
        r2 = random.Random(i)
        beam(wood(r2.uniform(0.55, 0.75)), (-0.43 + r2.uniform(-0.03, 0.03), k / 3 + 1 / 6, 0.02),
             (0.43 + r2.uniform(-0.03, 0.03), k / 3 + 1 / 6 + r2.uniform(-0.012, 0.012), 0.02), 0.13, 0.06)
    rust = mat("rust", (0.47, 0.35, 0.28), 0.6, 0.35, vary=0.2, scale=9)
    shine = mat("shine", (0.70, 0.69, 0.68), 0.35, 0.6)
    for x in (-0.23, 0.23):
        box(rust, (x, 0, 0.08), (0.075, 4, 0.06), bevel=0.01)
        box(shine, (x, 0, 0.115), (0.036, 4, 0.02), bevel=0.005)
        for k in range(-5, 6):
            for s in (-1, 1):
                rod(rust, (x + s * 0.055, k / 3 + 1 / 6, 0.05), (x + s * 0.055, k / 3 + 1 / 6, 0.075), 0.018)


def lantern_at(x, y, z=0.0, s=1.0):
    brass = mat("brass", (0.72, 0.52, 0.24), 0.4, 0.6)
    glow = mat("glow", (1.0, 0.78, 0.36), 0.5, emit=2.2)
    rod(brass, (x, y, z), (x, y, z + 0.09 * s), 0.125 * s, 0.10 * s)
    rod(glow, (x, y, z + 0.09 * s), (x, y, z + 0.33 * s), 0.085 * s)
    for a in range(4):
        q = a * math.pi / 2 + 0.6
        rod(brass, (x + math.cos(q) * 0.10 * s, y + math.sin(q) * 0.10 * s, z + 0.08 * s),
            (x + math.cos(q) * 0.10 * s, y + math.sin(q) * 0.10 * s, z + 0.34 * s), 0.012 * s)
    rod(brass, (x, y, z + 0.33 * s), (x, y, z + 0.43 * s), 0.12 * s, 0.045 * s)
    tube(brass, [(x + math.cos(t) * 0.12 * s, y, z + (0.36 + math.sin(t) * 0.24) * s) for t in [math.pi * k / 14 for k in range(15)]], 0.012 * s)


def t_lantern():
    reset(0.5, 0.75, 60, 128, (0, 0, 0.27))
    lantern_at(0, 0)


def t_lift():
    reset(1.25, 1.75, 32, 128, (0, 0.25, 0.25))
    for i in range(5):
        beam(wood([0.85, 0.75, 0.9, 0.8, 0.7][i]), (-0.42, -0.34 + i * 0.17, 0.05), (0.42, -0.34 + i * 0.17, 0.05), 0.16, 0.05)
    m = iron()
    for x in (-0.44, 0.44):
        for y in (-0.42, 0.42):
            beam(m, (x, y, 0), (x, y, 1.05), 0.06)
        for z in (0.05, 0.42, 1.05):
            beam(m, (x, -0.42, z), (x, 0.42, z), 0.045)
        beam(m, (x, -0.42, 0.05), (x, 0.42, 1.02), 0.025)
    for z in (0.05, 0.42, 1.05):
        beam(m, (-0.44, 0.42, z), (0.44, 0.42, z), 0.045)
    beam(m, (-0.44, -0.42, 1.05), (0.44, -0.42, 1.05), 0.045)
    beam(m, (-0.44, 0, 1.08), (0.44, 0, 1.08), 0.07)
    rod(iron(), (0, 0, 1.10), (0, 0, 1.6), 0.022)
    rod(mat("sheave", (0.74, 0.55, 0.22), 0.5, 0.3), (-0.04, 0, 1.16), (0.04, 0, 1.16), 0.10)
    box(mat("ctl", (0.70, 0.20, 0.14), 0.5), (0.44, -0.42, 0.62), (0.10, 0.08, 0.16))


def t_camp():
    reset(1.9, 1.1, 45, 128, (0, 0.05, 0.1))
    roll = mat("roll", (0.33, 0.38, 0.30), 0.95, vary=0.15, scale=8)
    box(roll, (-0.25, -0.05, 0.05), (1.05, 0.46, 0.09), (0, 0, 0.06), 0.045)
    box(mat("blanket", (0.55, 0.25, 0.20), 0.95, vary=0.12, scale=9), (-0.05, -0.05, 0.085), (0.62, 0.49, 0.09), (0, 0, 0.06), 0.045)
    ball(mat("pillow", (0.78, 0.72, 0.60), 0.95), (-0.66, -0.07, 0.13), 0.17, (0.8, 1.15, 0.42))
    pack = mat("pack", (0.48, 0.36, 0.22), 0.9, vary=0.12)
    box(pack, (0.52, 0.18, 0.18), (0.30, 0.22, 0.36), (0, 0, -0.3), 0.07)
    rod(roll, (0.36, 0.23, 0.40), (0.68, 0.13, 0.40), 0.075)
    box(mat("strap", (0.25, 0.17, 0.10), 0.8), (0.49, 0.06, 0.18), (0.05, 0.02, 0.34), (0, 0, -0.3), 0.005)
    lantern_at(0.72, -0.25, 0, 0.8)


def ore(kind):
    reset(0.5, 0.5, 0, 160, shadow=True)
    rnd = random.Random({"metal": 4, "crystal": 6, "lump": 8, "salt": 9}[kind])
    if kind == "metal":
        m = mat("m", (0.86, 0.86, 0.86), 0.32, 0.45, vary=0.12, scale=9)
        for x, y, s in [(-0.03, 0.03, 0.115), (0.10, -0.05, 0.075), (-0.10, -0.09, 0.065), (0.09, 0.11, 0.05), (-0.15, 0.10, 0.035), (0.03, -0.15, 0.035)]:
            rock(m, (x, y, 0.02), (s, s * 0.85, s), rnd.randrange(99), 0.45)
    elif kind == "crystal":
        m = mat("m", (0.93, 0.93, 0.95), 0.15, vary=0.08, scale=5)
        for i in range(9):
            a = i / 9 * math.tau + rnd.uniform(-0.3, 0.3)
            L = rnd.uniform(0.10, 0.19)
            crystal(m, (math.cos(a) * 0.02, math.sin(a) * 0.02, 0), (math.cos(a) * L, math.sin(a) * L, rnd.uniform(0.09, 0.2)), rnd.uniform(0.026, 0.045))
    elif kind == "lump":
        m = mat("m", (0.84, 0.84, 0.84), 0.85, vary=0.12, scale=7)
        for x, y, s in [(-0.05, 0.02, 0.12), (0.09, 0.05, 0.09), (0.03, -0.10, 0.08), (-0.14, -0.09, 0.05)]:
            rock(m, (x, y, 0.02), (s, s, s * 0.8), rnd.randrange(99), 0.3)
    else:
        m = mat("m", (0.93, 0.93, 0.93), 0.6, vary=0.05)
        for _ in range(26):
            r, a = abs(rnd.gauss(0, 0.09)), rnd.uniform(0, math.tau)
            s = rnd.uniform(0.03, 0.075) * (1 - r * 2)
            box(m, (math.cos(a) * r, math.sin(a) * r, 0.02), (s, s, s), [rnd.uniform(0, 3) for _ in range(3)], 0.006)


def stalagmite(i):
    reset(1, 1.25, 50, 128, (0, 0.02, 0.28))
    rnd = random.Random(20 + i)
    m = mat("m", (0.60, 0.54, 0.47), 0.6, vary=0.18, scale=5, grain=(1, 1, 3))
    for k in range([3, 2, 4][i]):
        x, y = [(0, 0), (0.22, -0.08), (-0.20, -0.10), (0.05, -0.22)][k]
        H = [0.80, 0.42, 0.34, 0.22][k] * rnd.uniform(0.85, 1.1) * [1, 0.75, 0.9][i]
        R = 0.05 + H * 0.17
        n = 14
        pts, tp = [], []
        for j in range(n + 1):
            f = j / n
            pts.append((x + math.sin(f * 5 + k) * 0.012, y, f * H))
            tp.append(((1 - f) ** 0.8 * (1 + 0.10 * math.sin(f * 24 + k)) + 0.10) * (1 + 0.5 * max(0, 0.12 - f) / 0.12))
        tube(m, pts, R, taper=tp)
    for _ in range(6):
        a = rnd.uniform(0, math.tau)
        s = rnd.uniform(0.03, 0.06)
        rock(stone(), (math.cos(a) * 0.33, math.sin(a) * 0.24 - 0.05, 0.01), (s, s, s * 0.8), rnd.randrange(99), detail=3)


def stones(i):
    reset(0.75, 0.75, 25, 128)
    rnd = random.Random(33 + i)
    for k in range([5, 7, 4][i]):
        s = rnd.uniform(0.05, 0.13) if k else 0.15
        rock(stone(rnd.uniform(0.8, 1.15)), (rnd.gauss(0, 0.11), rnd.gauss(0, 0.10), s * 0.4), (s, s * 0.85, s * 0.75), rnd.randrange(99))


def mushroom(i):
    reset(0.75, 0.75, 45, 128, (0, 0, 0.1))
    rnd = random.Random(50 + i)
    stem = mat("stem", (0.85, 0.83, 0.74), 0.8)
    cap = mat("cap", [(0.40, 0.66, 0.60), (0.72, 0.60, 0.46)][i], 0.55, emit=[0.25, 0.0][i], vary=0.12, scale=9)
    for k in range(6):
        x, y, H = rnd.uniform(-0.22, 0.22), rnd.uniform(-0.18, 0.18), rnd.uniform(0.09, 0.26)
        r = 0.035 + H * 0.33
        rod(stem, (x, y, 0), (x + 0.01, y, H), 0.024, 0.017)
        ball(cap, (x + 0.01, y, H), r, (1, 1, 0.55))


def pool(gold_in_it):
    reset(3, 2.25, 20, 128)
    rnd = random.Random(71)
    edge = lambda a: 1 + 0.10 * math.sin(3 * a + 1) + 0.06 * math.sin(5 * a)
    for z, k, c in [(0.006, 1.0, (0.13, 0.33, 0.40)), (0.010, 0.82, (0.08, 0.25, 0.33)), (0.014, 0.58, (0.045, 0.17, 0.25))]:
        me = bpy.data.meshes.new("w")
        pts = [(math.cos(a) * 1.05 * k * edge(a), math.sin(a) * 0.74 * k * edge(a), z) for a in [math.tau * i / 90 for i in range(90)]]
        me.from_pydata(pts, [], [list(range(90))])
        me.materials.append(mat("w%.2f" % k, c, 0.22))
        bpy.context.scene.collection.objects.link(bpy.data.objects.new("w", me))
    for i in range(46):
        a = i / 46 * math.tau + rnd.uniform(-0.04, 0.04)
        s = rnd.uniform(0.09, 0.19)
        r = edge(a) * rnd.uniform(1.0, 1.10)
        rock(stone(rnd.uniform(0.75, 1.15)), (math.cos(a) * 1.08 * r, math.sin(a) * 0.77 * r, 0.03), (s, s * 0.85, s * 0.75), i, detail=3)
    if not gold_in_it:
        return
    gold = mat("gold", (0.98, 0.78, 0.28), 0.3, 0.4, emit=0.3)
    for _ in range(26):
        a, r = rnd.uniform(0, math.tau), rnd.uniform(0.6, 0.93)
        ball(gold, (math.cos(a) * 1.05 * r, math.sin(a) * 0.74 * r, 0.018), rnd.uniform(0.010, 0.019))


def t_cellar():
    reset(2.4, 1.9, 25, 128, (0, 0, 0.1))
    rnd = random.Random(80)
    for r in range(4):
        x = -1.08 + (0.18 if r % 2 else 0)
        while x < 0.95:
            w = rnd.uniform(0.36, 0.56)
            w = min(w, 1.10 - x)
            box(stone(rnd.uniform(0.85, 1.12), (0.44, 0.41, 0.39)), (x + w / 2, -0.62 + r * 0.38, 0.02), (w - 0.03, 0.35, 0.05), bevel=0.02)
            x += w
    for x0 in (-0.52, 0.52):      # two empty barrel cradles
        for y in (-0.28, 0.30):
            beam(wood(0.85), (x0 - 0.42, y, 0.10), (x0 + 0.42, y, 0.10), 0.10, 0.12)
            for s in (-1, 1):
                for q in (0.36, 0.0):
                    box(wood(1.0), (x0 + s * q + (0 if q else s * 0.05), y, 0.20), (0.11, 0.10, 0.10), (0, s * 0.5, 0), 0.015)
        for x in (x0 - 0.3, x0 + 0.3):
            beam(wood(0.7), (x, -0.36, 0.05), (x, 0.38, 0.05), 0.08, 0.07)
    lantern_at(0, 0.62, 0.04, 0.8)


def fall(ice):
    reset(1, 1.35, 40, 128, (0, 0.06, 0.2))
    rnd = random.Random(90)
    if ice:
        ms = [mat("i%d" % i, c, 0.12, emit=0.10) for i, c in enumerate([(0.74, 0.88, 0.97), (0.62, 0.80, 0.94), (0.86, 0.95, 1.0)])]
    else:
        ms = [mat("i%d" % i, c, 0.3, emit=0.10) for i, c in enumerate([(0.42, 0.66, 0.86), (0.30, 0.55, 0.78), (0.80, 0.92, 1.0)])]
    box(black(), (0, 0.34, 0.35), (0.80, 0.02, 0.7), bevel=0)
    for i in range(15):
        x = -0.37 + i * 0.053
        H = rnd.uniform(0.62, 0.78)
        if ice:
            rod(ms[i % 3], (x, 0.26 - rnd.uniform(0, 0.08), H), (x, 0.16, rnd.uniform(0.0, 0.32)), 0.062, 0.008)
        else:
            y = rnd.uniform(-0.02, 0.05)
            tube(ms[i % 3], [(x, 0.36, H), (x, 0.24 + y, H - 0.04), (x, 0.13 + y, H * 0.6), (x, 0.08 + y, 0.02)], 0.035)
    ball(ms[1], (0, -0.10, 0.0), 0.42, (1, 0.72, 0.05))
    if ice:
        for i in range(7):
            crystal(ms[2], (rnd.uniform(-0.3, 0.3), rnd.uniform(-0.1, 0.1), 0), (rnd.uniform(-0.3, 0.3), 0.0, rnd.uniform(0.08, 0.2)), 0.04)
    else:
        for i in range(24):
            ball(ms[2], (rnd.uniform(-0.34, 0.34), 0.03 + rnd.gauss(0, 0.05), 0.03), rnd.uniform(0.02, 0.05), (1, 1, 0.6))
    for s in (-1, 1):
        for k in range(5):
            r = rnd.uniform(0.09, 0.15)
            rock(stone(rnd.uniform(0.75, 1.05)), (s * (0.42 + rnd.uniform(-0.02, 0.03)), 0.34 - k * 0.16, 0.42 - k * 0.10), (r, r, r * 1.2), k + 10 * s, detail=3)


def t_mouth_frame():
    # the way out, on the west wall of the 4-square entrance pocket: posts and
    # stone either side, a lintel along the top of the wall, daylight between
    reset(0.75, 4.75, 0, 128, shadow=False)
    day = mat("day", (1.0, 0.95, 0.76), 1.0, emit=1.0)
    box(day, (-0.20, 0, 0.0), (0.26, 3.7, 0.02), bevel=0)
    for y in (-1.82, 1.82):
        box(wood(0.8), (-0.10, y, 0.5), (0.34, 0.24, 1.0), bevel=0.03)
        box(iron(), (-0.10, y, 0.99), (0.36, 0.06, 0.04), bevel=0.01)
    beam(wood(0.95), (-0.30, -2.05, 0.95), (-0.30, 2.05, 0.95), 0.17, 0.2)
    rnd = random.Random(12)
    for s in (-1, 1):
        for k in range(5):
            r = rnd.uniform(0.09, 0.16)
            rock(stone(rnd.uniform(0.8, 1.1), (0.52, 0.47, 0.41)), (-0.22 + k * 0.10, s * (2.02 + rnd.uniform(0, 0.12)), 0.05), (r, r, r), k * 3 + s, detail=3)


def t_pantry_door():
    reset(0.75, 1.25, 55, 128, (0, 0, 0.42))
    for s in (-1, 1):
        beam(wood(0.62), (s * 0.27, 0, 0), (s * 0.27, 0, 0.90), 0.09)
    beam(wood(0.68), (-0.34, 0, 0.92), (0.34, 0, 0.92), 0.12, 0.11)
    for i in range(4):
        box(wood([1.0, 0.92, 1.05, 0.95][i]), (-0.17 + i * 0.113, 0.02, 0.43), (0.108, 0.05, 0.86), bevel=0.01)
    for z in (0.2, 0.68):
        box(iron(), (0, -0.015, z), (0.42, 0.02, 0.05), bevel=0.005)
    ball(mat("knob", (0.80, 0.62, 0.28), 0.3, 0.6), (0.14, -0.04, 0.44), 0.03)


def t_back_exit():
    reset(1, 1.75, 40, 128, (0, 0.10, 0.5))
    a, b = Vector((0, -0.05, 0)), Vector((0, 0.28, 1.25))
    for s in (-1, 1):
        beam(wood(0.72), a + Vector((s * 0.2, 0, 0)), b + Vector((s * 0.2, 0, 0)), 0.06)
    for i in range(8):
        p = a.lerp(b, (i + 0.5) / 8)
        rod(wood(0.95), p + Vector((-0.23, -0.02, 0)), p + Vector((0.23, -0.02, 0)), 0.026)
    ball(mat("sky", (0.88, 0.97, 0.80), 1.0, emit=1.0), (0, 0.36, 1.25), 0.30, (1, 0.3, 0.55))
    rnd = random.Random(33)
    leaf = [mat("l%d" % i, c, 0.8) for i, c in enumerate([(0.36, 0.55, 0.25), (0.28, 0.45, 0.20), (0.47, 0.64, 0.30)])]
    for i in range(16):
        t = i / 16 * math.tau
        r = rnd.uniform(0.07, 0.12)
        rock(stone(rnd.uniform(0.7, 1.0)), (math.cos(t) * 0.36, 0.34, 1.25 + math.sin(t) * 0.24), (r, r * 0.7, r), i, detail=3)
    for i in range(26):
        t = rnd.uniform(0, math.tau)
        ball(rnd.choice(leaf), (math.cos(t) * 0.31, 0.22, 1.25 + math.sin(t) * 0.20), rnd.uniform(0.03, 0.055), (1, 0.5, 0.6))


JOBS = {"ladder_" + k: (lambda k=k: ladder(k)) for k in ("down", "up", "both")}
JOBS.update({"ore_" + k: (lambda k=k: ore(k)) for k in ("metal", "crystal", "lump", "salt")})
for _f, _n in ((stalagmite, 3), (stones, 3), (mushroom, 2)):
    for _i in range(_n):
        JOBS["%s_%d" % (_f.__name__, _i)] = lambda f=_f, i=_i: f(i)
JOBS.update({"pool": lambda: pool(True), "spring_pool": lambda: pool(False), "waterfall": lambda: fall(False), "icefall": lambda: fall(True)})
JOBS.update({k[2:]: f for k, f in list(globals().items()) if k.startswith("t_")})

if __name__ == "__main__":
    out, only = out_dir("assets/cave/props")
    for name, fn in JOBS.items():
        if not only or name in only:
            fn()
            shoot(os.path.join(out, name + ".png"), name != "rail")
