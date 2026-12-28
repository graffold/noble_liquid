"""The bridge over the creek beside the brewery (assets/cave/outside), seen like
the cave mouth it leads to:

  bridge_wood    the old plank bridge
  bridge_steel   the same bridge after the Manganese Steel upgrade
  culvert        where the creek comes back out from under Bottom Street

The bridges' decks are the walkable rectangle in outside.tscn (World/Bridge).

Run:  python tools/blender/build_yard_bridge.py [outdir] [only=name,name]
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cave_kit import *  # noqa: E402,F403
from build_cave_mouth import SUN, stone, tuft  # noqa: E402
from build_cave_props import black  # noqa: E402

TILT = 40
PX = 100                 # drawn at 0.8 in the game: 80 px a unit
WATER = -0.26            # the creek lies this far under the deck
HX = 0.94                # half the deck, along the way you walk
HY = 75 / 80 / math.cos(math.radians(TILT))      # and across: 150 px in the game


def water_shadow():
    bpy.ops.mesh.primitive_plane_add(size=60, location=(0, 0, WATER))
    bpy.context.object.is_shadow_catcher = True


def abutments(rnd):
    """Stones at the four corners, holding the banks."""
    for sx in (-1, 1):
        for sy in (-1, 1):
            for dx, dy, r in ((0.0, 0.10, 0.17), (-0.20, 0.16, 0.12), (0.17, 0.05, 0.11)):
                rock(stone(rnd), (sx * (HX - 0.02 + dx), sy * (HY + dy), -0.12), (r, r * 0.9, r * 0.85), rnd.randrange(999), 0.3, 4)
    tuft(rnd, -HX - 0.14, -HY - 0.12, 0.0, 0.10)
    tuft(rnd, HX + 0.02, HY + 0.22, 0.0, 0.10)


def bridge_wood():
    reset(2.7, 3.1, TILT, PX, (0, 0, 0.1), shadow=False, sun=SUN)
    water_shadow()
    rnd = random.Random(4)
    abutments(rnd)
    for y in (-HY + 0.10, -HY / 3, HY / 3, HY - 0.10):          # the beams it rests on
        beam(wood(0.62), (-HX - 0.04, y, -0.15), (HX + 0.04, y, -0.15), 0.16)
    n = 13
    w = 2 * HX / n
    for i in range(n):                                          # planks, none quite like the next
        x = -HX + w * (i + 0.5)
        a, b = rnd.uniform(-0.03, 0.03), rnd.uniform(-0.03, 0.03)
        beam(wood(rnd.choice([0.80, 0.88, 0.96, 1.04])), (x + a * 0.2, -HY + a, -0.035), (x + b * 0.2, HY + b, -0.035 + rnd.uniform(0, 0.012)), w * 0.93, 0.07, 0.012)
        for s in (-1, 1):
            ball(iron(), (x, s * (HY - 0.12), 0.004), 0.016)
    for s in (-1, 1):                                           # posts and rails
        for x in (-HX + 0.02, 0.0, HX - 0.02):
            beam(wood(0.80), (x, s * HY, -0.24), (x, s * HY, 0.50), 0.11)
        beam(wood(1.02), (-HX - 0.10, s * HY, 0.52), (HX + 0.10, s * HY, 0.52), 0.13, 0.07)
        beam(wood(0.90), (-HX, s * HY, 0.25), (HX, s * HY, 0.25), 0.05, 0.08)


def bridge_steel():
    reset(2.7, 3.1, TILT, PX, (0, 0, 0.1), shadow=False, sun=SUN)
    water_shadow()
    rnd = random.Random(4)
    abutments(rnd)
    plate = mat("plate", (0.50, 0.52, 0.55), 0.5, 0.4, vary=0.14, scale=3)
    tread = mat("tread", (0.62, 0.64, 0.67), 0.45, 0.4)
    paint = mat("paint", (0.58, 0.31, 0.34), 0.5, 0.15, vary=0.12, scale=5)      # manganese red
    rivet = mat("rivet", (0.74, 0.60, 0.58), 0.45, 0.4)
    n = 5
    w = 2 * HX / n
    for i in range(n):
        for j in range(2):
            box(plate, (-HX + w * (i + 0.5), HY * (j - 0.5), -0.05), (w * 0.975, HY * 0.985, 0.10), bevel=0.012)
    k = 0
    for i in range(16):                                         # raised treads, so wheels grip
        for j in range(21):
            k += 1
            x, y = -HX + 0.09 + i * 0.1175, -HY + 0.22 + j * (2 * HY - 0.44) / 20
            box(tread, (x, y, 0.004), (0.062, 0.017, 0.012), (0, 0, math.radians(45 if k % 2 else -45)), 0)
    for s in (-1, 1):                                           # the girders are the sides
        y = s * HY
        box(paint, (0, y, 0.10), (2 * HX + 0.20, 0.045, 0.52), bevel=0.01)
        for z in (-0.17, 0.38):
            box(paint, (0, y, z), (2 * HX + 0.24, 0.17, 0.05), bevel=0.012)
        for x in (-HX - 0.02, -HX / 2, 0, HX / 2, HX + 0.02):
            box(paint, (x, y, 0.10), (0.05, 0.14, 0.50), bevel=0.01)
        for i in range(19):
            x = -HX - 0.04 + i * (2 * HX + 0.08) / 18
            for z in (-0.10, 0.30):
                ball(rivet, (x, y - 0.026, z), 0.020)
            ball(rivet, (x, y, 0.408), 0.020)


def culvert():
    reset(2.6, 1.5, TILT, PX, (0, 0, 0.0), shadow=False, sun=SUN)
    water_shadow()
    rnd = random.Random(12)
    box(black(), (0, 0.10, -0.06), (1.06, 0.06, 0.38), bevel=0)
    for i in range(9):                                          # the arch
        a = math.pi * i / 8
        rock(stone(rnd), (math.cos(a) * 0.60, 0.02, -0.18 + math.sin(a) * 0.36), (0.13, 0.13, 0.12), rnd.randrange(999), 0.18, 4)
    for s in (-1, 1):
        for x, z, r in ((0.80, -0.12, 0.17), (0.78, 0.10, 0.15), (1.02, 0.02, 0.17), (1.05, -0.18, 0.15)):
            rock(stone(rnd), (s * x, 0.04, z), (r, 0.14, r * 0.85), rnd.randrange(999), 0.2, 4)
    for i in range(8):                                          # coping along the street
        rock(stone(rnd), (-1.02 + i * 0.29, 0.08, 0.27), (0.17, 0.15, 0.09), rnd.randrange(999), 0.16, 4)
    tuft(rnd, -0.95, -0.12, -0.12, 0.10)
    tuft(rnd, 0.72, 0.02, 0.33, 0.07)


JOBS = {"bridge_wood": bridge_wood, "bridge_steel": bridge_steel, "culvert": culvert}

if __name__ == "__main__":
    out, only = out_dir("assets/cave/outside")
    for name, fn in JOBS.items():
        if not only or name in only:
            fn()
            shoot(os.path.join(out, name + ".png"))
