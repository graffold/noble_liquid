"""Pictures for exploring the cave (assets/cave_explore), 128 px each:

  pick_old / pick_iron / pick_steel   a pickaxe standing on its grip, side-on
  echo_fork / echo_fork_fine          the big tuning fork that sounds out the rock
  yeast_bloom_1..3   pale wild yeast dusting a square, a few specks → thick
  rock_crack_1..3    cracks over a square of rock, a hairline → nearly broken

Run:  python tools/blender/build_cave_tools.py [outdir] [only=name,name]
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cave_kit import *  # noqa: E402,F403


def pick(kind):
    # side-on: the screen's up is z. 2 units across the 128 px picture
    reset(2, 2, 90, 64, (0, 0, 1), shadow=False, sun=(0.55, 0.9, -0.8))
    head = {"old": mat("old", (0.50, 0.30, 0.20), 0.85, 0.2, vary=0.45, scale=7),
            "iron": mat("ir", (0.30, 0.31, 0.34), 0.5, 0.5, vary=0.15, scale=8),
            "steel": mat("st", (0.80, 0.84, 0.89), 0.25, 0.7, vary=0.06)}[kind]
    shaft = mat("shaft", {"old": (0.46, 0.33, 0.21), "iron": (0.60, 0.42, 0.25), "steel": (0.70, 0.50, 0.30)}[kind],
                0.65, vary=0.25, scale=5, grain=(9, 9, 1.2))
    rod(shaft, (0, 0, 0.08), (0, 0, 1.78), 0.075, 0.062)
    ball(shaft, (0, 0, 0.09), 0.085, (1, 1, 0.6))
    if kind == "old":      # taped where it split
        tape = mat("tape", (0.80, 0.77, 0.68), 0.9)
        for i in range(5):
            rod(tape, (0, 0, 0.42 + i * 0.075), (0, 0, 0.485 + i * 0.075), 0.092)
    else:
        grip = mat("grip", (0.16, 0.15, 0.16) if kind == "iron" else (0.13, 0.27, 0.42), 0.8)
        rod(grip, (0, 0, 0.12), (0, 0, 0.52), 0.088)
    # the head: two tapering arms curving down from the eye
    n = 24
    for side in (-1, 1):
        fs = [i / n for i in range(n + 1)]
        tube(head, [(side * f * 0.88, 0, 1.62 - 0.36 * f ** 1.9) for f in fs], 0.13,
             taper=[(1 - f) ** 0.7 * 0.92 + 0.08 for f in fs])
    box(head, (0, 0, 1.62), (0.27, 0.24, 0.30), bevel=0.05)
    box(shaft, (0, 0, 1.79), (0.10, 0.10, 0.08), bevel=0.02)


def fork(fine):
    reset(2, 2, 90, 64, (0, 0, 1), shadow=False, sun=(0.55, 0.9, -0.8))
    m = mat("m", (0.80, 0.86, 0.92), 0.2, 0.75) if fine else mat("m", (0.83, 0.47, 0.27), 0.35, 0.6, vary=0.12, scale=5)
    w = mat("grip", (0.42, 0.25, 0.15) if fine else (0.58, 0.40, 0.24), 0.6, vary=0.25, scale=5, grain=(9, 9, 1.2))
    rod(w, (0, 0, 0.10), (0, 0, 0.58), 0.115, 0.095)
    ball(w, (0, 0, 0.12), 0.125, (1, 1, 0.75))
    brass = mat("brass", (0.86, 0.66, 0.30), 0.3, 0.7)
    rod(brass, (0, 0, 0.56), (0, 0, 0.64), 0.115)
    rod(m, (0, 0, 0.62), (0, 0, 0.88), 0.075)
    R = 0.30
    pts = [(-R, 0, 1.88), (-R, 0, 1.16)] + [(-R * math.cos(a), 0, 1.16 - R * math.sin(a))
           for a in [math.pi * k / 16 for k in range(1, 16)]] + [(R, 0, 1.16), (R, 0, 1.88)]
    tube(m, pts, 0.088)
    for s in (-1, 1):
        ball(m, (s * R, 0, 1.88), 0.088)
    if fine:
        rod(brass, (0, 0.0, 0.76), (0, -0.18, 0.76), 0.17)
        rod(mat("face", (0.96, 0.94, 0.86), 0.5), (0, -0.17, 0.76), (0, -0.195, 0.76), 0.13)
        beam(mat("hand", (0.75, 0.15, 0.10), 0.5), (0, -0.21, 0.76), (0.06, -0.21, 0.86), 0.028, bevel=0)


def bloom(n):
    # specks and little domes of yeast, thinning out well before the edge
    reset(1, 1, 0, 128, shadow=False)
    rnd = random.Random(40 + n)
    cols = [mat("y%d" % i, c, 0.95, vary=0.06, scale=20) for i, c in enumerate(
        [(0.96, 0.90, 0.72), (0.93, 0.84, 0.60), (0.98, 0.95, 0.84)])]
    seeds = [(rnd.gauss(0, 0.13), rnd.gauss(0, 0.13)) for _ in range([3, 5, 7][n - 1])]
    for _ in range([60, 260, 900][n - 1]):
        sx, sy = rnd.choice(seeds)
        spread = [0.09, 0.10, 0.12][n - 1]
        x, y = sx + rnd.gauss(0, spread), sy + rnd.gauss(0, spread)
        d = math.hypot(x, y)
        if d > 0.46:
            continue
        r = rnd.uniform(0.006, [0.013, 0.018, 0.024][n - 1]) * (1.15 - d * 1.9)
        ball(rnd.choice(cols), (x, y, 0), r, (1, 1, 0.6))


def crack(n):
    reset(1, 1, 0, 128, shadow=False)
    m = mat("crack", (0.045, 0.035, 0.04), 1.0)
    lip = mat("lip", (0.74, 0.70, 0.66), 0.9)
    rnd = random.Random(7)       # same crack each time, only longer and wider

    def run(x, y, a, length, w, depth):
        pts = [(x, y)]
        steps = max(2, int(length / 0.055))
        for _ in range(steps):
            a += rnd.uniform(-0.55, 0.55)
            x, y = x + math.cos(a) * 0.055, y + math.sin(a) * 0.055
            if max(abs(x), abs(y)) > 0.47:
                break
            pts.append((x, y))
            if depth and rnd.random() < 0.38:
                kids.append((x, y, a + rnd.choice([-1, 1]) * rnd.uniform(0.6, 1.1), length * 0.45, w * 0.6, depth - 1))
        for i in range(len(pts) - 1):
            f0, f1 = 1 - i / len(pts), 1 - (i + 1) / len(pts)
            p, q = pts[i], pts[i + 1]
            rod(lip, (p[0] + 0.007, p[1] - 0.007, -0.1), (q[0] + 0.007, q[1] - 0.007, -0.1), w * f0 + 0.002, w * f1 + 0.002, verts=10)
            rod(m, (*p, 0), (*q, 0), w * f0 + 0.002, w * f1 + 0.002, verts=10)
            ball(m, (*q, 0), w * f1 + 0.002)

    arms, length, w, depth = [(2, 0.26, 0.008, 0), (4, 0.40, 0.014, 1), (6, 0.52, 0.022, 2)][n - 1]
    for i in range(arms):
        kids = []
        run(0, 0, i * math.tau / 6 * (3 if arms == 2 else 1.5 if arms == 4 else 1) + rnd.uniform(-0.25, 0.25), length, w, depth)
        while kids:
            run(*kids.pop())


JOBS = {"pick_old": lambda: pick("old"), "pick_iron": lambda: pick("iron"), "pick_steel": lambda: pick("steel"),
        "echo_fork": lambda: fork(False), "echo_fork_fine": lambda: fork(True)}
for _i in (1, 2, 3):
    JOBS["yeast_bloom_%d" % _i] = lambda i=_i: bloom(i)
    JOBS["rock_crack_%d" % _i] = lambda i=_i: crack(i)

if __name__ == "__main__":
    out, only = out_dir("assets/cave_explore")
    for name, fn in JOBS.items():
        if not only or name in only:
            fn()
            shoot(os.path.join(out, name + ".png"))
