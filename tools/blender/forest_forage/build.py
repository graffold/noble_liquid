"""Render the wild plants you pick in the forest (everything the still can use):
fruit trees, bushes, vines and low plants, wild herbs, potatoes, wild yeast and
the wild saplings of greenhouse fruit.

The plants are the hop nursery's (tools/blender/hop_nursery/plants.py), standing
on the ground on their own instead of in a greenhouse bed, one sprite per look:
  ripe   a full crop on it          some   part picked
  leaf   nothing on it              bloom  in blossom (the season before it fruits)
  fall   nothing on it, turning     bare   winter
garden_plot is the hidden garden's bed; icon_pick / icon_dig float over what you can use.
Saplings: sapling_<fruit>_leaf / _ripe / _dead, and one shared sapling_dug.

Run with Blender (4.2+ / 5.x):
  blender -b --factory-startup -P tools/blender/forest_forage/build.py -- [--only key,key]
or with the `bpy` module from PyPI:
  python tools/blender/forest_forage/build.py [--only key,key]

Sprites + forage_meta.json land in assets/forest/forage/ (read by forage_sprites.gd).
"""
from __future__ import annotations

import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "hop_nursery"))

import common as C  # noqa: E402
import plants as P  # noqa: E402

V = P.V
OUT = os.path.abspath(os.path.join(HERE, "..", "..", "..", "assets", "forest", "forage"))
META = os.path.join(OUT, "forage_meta.json")
SHADOW = (-2.0, -1.2, 3.0, 2.6)
BASE_PXM = C.PXM

# the tables in plants.py use these stage names; here every look is a full-size plant
for _s in ("growing", "fruiting", "ripe", "leaf"):
    P.SIZE[_s] = 1.0

FALL_LEAF = {"cherry": "#c8642a", "serviceberry": "#c9552a", "blueberry": "#b03a2a", "strawberry": "#8f5a30",
             "peach": "#d09a35", "plum": "#a8502e", "mulberry": "#d8b23c"}
FALL_DEFAULT = "#c99335"
# how many plants stand together, and how far apart (metres)
PATCH = {"strawberry": (5, 0.24), "dandelion": (5, 0.2), "violet": (6, 0.17), "rhubarb": (1, 0.0)}
# low plants are drawn up from real size so they read at forest zoom
ZOOM = {"strawberry": 1.9, "dandelion": 1.9, "violet": 2.1, "rhubarb": 1.2, "wild_herbs": 1.7, "potatoes": 1.35,
        "wild_yeast_culture": 1.5, "blueberry": 1.15, "sapling_dug": 1.3}
# bigger fruit than life on the trees, so you can tell an apple from a pear
FRUIT_ZOOM = {"tree": 1.7, "shrub": 1.55, "bramble": 1.8, "vine": 1.4, "herb": 1.3}
WOODY = ("tree", "shrub", "bramble", "vine")
SAPLINGS = ["apricot", "fig", "passion_fruit", "papaya", "banana"]
FOREST = ["strawberry", "serviceberry", "mulberry", "rhubarb", "elderflower", "dandelion", "spruce_tip", "honeysuckle",
          "violet", "cherry", "blackberry", "black_raspberry", "plum", "blueberry", "apple", "pear", "wild_grape",
          "elderberry", "pawpaw", "crabapple", "persimmon", "rose_hip", "peach"]


FULLER = {"rose_hip": 2.6, "serviceberry": 2.6, "elderflower": 1.5, "elderberry": 1.5, "blueberry": 1.5}

# dark berries a little lighter than life, so they show against the leaves
BRIGHTER = {"mulberry": "#8a2464", "serviceberry": "#8a4694", "elderberry": "#59307c", "blackberry": "#47285a",
            "black_raspberry": "#5c2560", "wild_grape": "#6b3480"}

_any_dir = P._rand_dir


def camera_dir(rng, up_bias=0.3):
    """Fruit and blossom go where you can see them: the south side and the top."""
    while True:
        d = _any_dir(rng, up_bias)
        if d.y * -0.8 + d.z * 0.6 > 0.12:
            return d


def spec_for(key):
    spec = dict(P.SPECIES[key])
    spec["fruit_out"] = 1.12
    spec["leaves"] = int(spec.get("leaves", 200 if spec["gen"] != "herb" else 10) * FULLER.get(key, 1.0))
    spec["fruit_r"] = spec.get("fruit_r", 0.04) * FRUIT_ZOOM.get(spec["gen"], 1.0)
    if key in BRIGHTER:
        spec["fruit_col"] = BRIGHTER[key]
        spec["fruit_r"] *= 1.25
    if "cluster_spread" in spec or spec.get("fruit_cluster"):
        spec["cluster_spread"] = spec.get("cluster_spread", 0.03) * 1.5
    return spec


def look(key, state):
    """(spec, generator stage) for one look."""
    spec = spec_for(key)
    flower_crop = spec.get("harvest") == "flower"
    if state == "ripe":
        return spec, "ripe"
    if state == "some":
        for k, n in (("fruits", 10), ("flowers", 8)):
            if k in spec or k == "fruits":
                spec[k] = max(2, int(spec.get(k, n) * 0.35))
        if key == "rhubarb":
            spec["leaves"] = 5
        spec["tips"] = 0.35
        return spec, "ripe"
    if state == "bloom":
        return spec, "growing"
    if state == "fall":
        spec["leaf_col"] = FALL_LEAF.get(key, FALL_DEFAULT)
        spec["leaves"] = int(spec.get("leaves", 200) * 0.75)
    elif state == "bare":
        spec["leaf_col"] = "#7a5c38"
        spec["leaves"] = 0 if spec["gen"] in WOODY else 4
        spec["leaf_per"] = 0
        spec["compound"] = 0
    if key == "rhubarb" and state != "bare":
        spec["leaves"] = 3
    return spec, "leaf"


def support(mb, M, rng):
    """What a wild vine climbs: two leaning dead saplings and a fallen branch."""
    for sx in (-1, 1):
        mb.tube([V((sx * 0.5, 0.0, 0)), V((sx * 0.46, 0.0, 0.6)), V((sx * 0.4, 0.02, 1.22))], [0.04, 0.032, 0.022],
                M["bark"], (1, 1, 1), sides=7)
    mb.tube([V((-0.66, 0, 1.06)), V((0, 0.0, 1.14)), V((0.64, 0, 1.0))], [0.02, 0.032, 0.022], M["bark"], (1, 1, 1), sides=7)
    mb.tube([V((-0.56, 0, 0.55)), V((0, 0.0, 0.62)), V((0.56, 0, 0.7))], [0.016, 0.022, 0.014], M["bark"], (1, 1, 1), sides=6)


def fruit_plant(mb, M, key, state):
    spec, stage = look(key, state)
    n, spread = PATCH.get(key, (1, 0.0))
    if state == "bare" and spec["gen"] == "bramble":
        return bare_bramble(mb, M, spec)
    if state == "bare" and spec["gen"] in ("tree", "shrub"):
        return bare_wood(mb, M, key, spec)
    P._rand_dir = _any_dir if spec["gen"] == "bramble" else camera_dir     # (bramble leaves use it too)
    if key == "strawberry" and stage == "ripe":
        strawberries(mb, M, 13 if state == "ripe" else 5)
        stage = "leaf"
    for i in range(n):
        a = i * 2.39996 + 0.5
        r = spread * math.sqrt(i / max(n - 1, 1)) * 1.25
        p = V((math.cos(a) * r, math.sin(a) * r * 0.6, 0))
        rng = C.rng_for("forage", key, i)       # same seed for every look: the same plant
        if spec["gen"] == "vine":
            support(mb, M, rng)
            for sx in (-0.42, 0.42):
                P.gen_vine(mb, M, spec, stage, V((sx, -0.03, 0)), C.rng_for("forage", key, sx), trellis=(0.85, 1.2, 0.0))
        else:
            P.GENERATORS[spec["gen"]](mb, M, spec, stage, p, rng)


def strawberries(mb, M, n):
    rng = C.rng_for("strawberries")
    for k in range(n):
        x = -0.36 + 0.72 * ((k * 0.618) % 1.0)
        y = -0.12 - 0.2 * rng.random()
        z = 0.13 + 0.05 * rng.random()
        r = 0.03 + 0.006 * rng.random()
        q = 0.85 + 0.3 * rng.random()
        mb.ellipsoid((x, y, z), (r, r, r * 1.3), M["fruit_bumpy"], tuple(v * q for v in P.lin("#e01f2b")), taper=-0.4)
        for j in range(5):
            C.add_leaf(mb, V((x, y, z + r * 1.2)), V((math.cos(j * 1.26), math.sin(j * 1.26), 0.2)), 0.026, 0.01, M["stem"],
                       (1, 1.1, 0.9), "lance", droop=0.1, nu=1, nv=2)


def bare_wood(mb, M, key, spec):
    """A tree / bush in winter: branches forking down to twigs."""
    rng = C.rng_for("bare", key)
    tree = spec["gen"] == "tree"

    def fork(p, d, length, r, depth):
        bend = V((rng.random() - 0.5, rng.random() - 0.5, 0.25)) * length * 0.22
        q = p + d * length
        mb.tube([p, p.lerp(q, 0.5) + bend * 0.5, q + bend], [r, r * 0.82, r * 0.62], M["bark"], (1, 1, 1), sides=6 if r > 0.012 else 4)
        if depth == 0:
            return
        for k in range(3 if depth > 1 else 2):
            a = rng.random() * math.tau
            nd = (d + V((math.cos(a) * 0.75, math.sin(a) * 0.75, 0.22))).normalized()
            fork(q + bend, nd, length * (0.62 + 0.2 * rng.random()), r * 0.6, depth - 1)

    if tree:
        fork(V((0, 0, -0.02)), V((0.04, 0, 1)).normalized(), spec.get("h", 1.8) * 0.36, 0.055, 4)
    else:
        for k in range(8):
            a = k * 2.39996
            fork(V((math.cos(a) * 0.05, math.sin(a) * 0.04, 0)), V((math.cos(a) * 0.42, math.sin(a) * 0.42, 1)).normalized(),
                 spec.get("h", 1.0) * 0.36, 0.014, 2)


def bare_bramble(mb, M, spec):
    rng = C.rng_for("bare", spec["leaf_col"], spec.get("red_cane", False))
    mat = M["petiole_red"] if spec.get("red_cane") else M["bark"]
    for k in range(9):
        a = k * 2.39996
        out = V((math.cos(a), math.sin(a), 0))
        h = spec["h"] * (0.8 + 0.4 * rng.random())
        pts = [out * 0.55 * s / 7 + V((0, 0, max(h * math.sin(min(s / 7 * 1.6, math.pi * 0.95)), 0.04))) for s in range(8)]
        mb.tube(pts, [0.01] * 8, mat, (0.75, 0.6, 0.65), sides=5)


# ── not in the fruit table ───────────────────────────────────────────────────
def herbs(mb, M):
    """A clump of mint, sage and thyme: soft leaves on square stems, violet flower spikes."""
    leaf = C.mat_leaf("HerbLeaf", "#6f9a4a", rough=0.6, gloss=0.3)
    sage = C.mat_leaf("SageLeaf", "#9db58c", rough=0.8, gloss=0.2)
    rng = C.rng_for("herbs")
    for k in range(26):
        a = k * 2.39996
        r = 0.2 * math.sqrt(k / 26)
        base = V((math.cos(a) * r, math.sin(a) * r * 0.7, 0))
        lean = V((math.cos(a) * 0.09, math.sin(a) * 0.09, 0))
        h = 0.3 * (0.75 + 0.5 * rng.random()) * (1.15 - r)
        top = base + lean + V((0, 0, h))
        mb.tube([base, base.lerp(top, 0.5), top], [0.005, 0.004, 0.003], M["stem"], (1, 1, 1), sides=4)
        mat = sage if k % 3 == 0 else leaf
        for j in range(6):
            p = base.lerp(top, 0.2 + 0.14 * j)
            aa = j * 1.57 + k
            for s in (0, math.pi):
                d = V((math.cos(aa + s), math.sin(aa + s), 0.35))
                C.add_leaf(mb, p, d, 0.075 * (1.1 - j * 0.09), 0.026, mat, C.jitter_col(rng), "ovate", droop=0.2, nu=2, nv=4)
        if k % 2 == 0:
            for j in range(9):
                mb.ellipsoid(top + V((math.cos(j * 2.4) * 0.011, math.sin(j * 2.4) * 0.011, 0.01 + j * 0.011)), (0.011, 0.011, 0.009),
                             M["flower"], P.lin("#8a62c8" if j < 6 else "#b79be0"), segs=6, rings=4)


def potatoes(mb, M):
    """A potato plant on its own little hill, a few tubers showing where the soil has slipped."""
    leaf = C.mat_leaf("PotatoLeaf", "#4a7a34", rough=0.6, gloss=0.3)
    soil = C.mat_basic("Soil", "#5a3f28", rough=1.0, vcol=True, noise=0.5, noise_scale=22, bump=0.9, bump_scale=26)
    skin = C.mat_basic("Tuber", "#c79a5e", rough=0.7, vcol=True, noise=0.25, noise_scale=26, bump=0.2)
    rng = C.rng_for("potatoes")
    mb.ellipsoid((0, 0, -0.02), (0.42, 0.24, 0.14), soil, segs=22, rings=10)
    for x, y, r in ((-0.26, -0.17, 0.07), (-0.12, -0.21, 0.058), (0.05, -0.215, 0.072), (0.2, -0.18, 0.062), (0.33, -0.1, 0.05)):
        k = 0.9 + rng.random() * 0.2
        mb.ellipsoid((x, y, 0.045), (r * 1.25, r * 0.85, r * 0.8), skin, (k, k, k), rot=P.Matrix.Rotation(rng.random() * 3, 3, "Z"))
    for k in range(9):
        a = k * 2.39996
        base = V((math.cos(a) * 0.08, math.sin(a) * 0.05 + 0.03, 0.1))
        top = base + V((math.cos(a) * 0.19, math.sin(a) * 0.13, 0.32 + rng.random() * 0.12))
        mb.tube([base, base.lerp(top, 0.5) + V((0, 0, 0.04)), top], [0.011, 0.009, 0.005], M["stem"], (1, 1, 1), sides=5)
        for j in range(5):
            p = base.lerp(top, 0.3 + 0.17 * j)
            for s in (-1, 1):
                d = V((math.cos(a + s * 1.2), math.sin(a + s * 1.2), 0.3))
                C.add_leaf(mb, p, d, 0.13, 0.045, leaf, C.jitter_col(rng), "ovate", droop=0.25, nu=2, nv=5)
        if k % 3 == 0:
            for j in range(3):
                P.add_flower(mb, M, top + V((j * 0.03 - 0.03, -0.02, 0.05 + j * 0.012)), "#efe6ff", rng, r=0.03)


def yeast(mb, M):
    """Wild yeast: creamy foam and bloom working out of a split, mossy log."""
    bark = C.mat_basic("LogBark", "#6a4c34", rough=0.95, vcol=True, noise=0.45, noise_scale=20, bump=0.8, bump_scale=30)
    cut = C.mat_basic("LogCut", "#c9a06a", rough=0.8, vcol=True, noise=0.2, noise_scale=30)
    moss = C.mat_basic("Moss", "#6f8f34", rough=1.0, vcol=True, noise=0.4, noise_scale=60, bump=0.6, bump_scale=90, sheen=0.5)
    foam = C.mat_basic("YeastFoam", "#f3e7c4", rough=0.45, vcol=True, coat=0.3)
    rng = C.rng_for("yeast")
    mb.tube([V((-0.36, 0.03, 0.12)), V((0, 0, 0.13)), V((0.36, -0.03, 0.12))], [0.125, 0.135, 0.12], bark, sides=16)
    mb.tube([V((0.358, -0.03, 0.12)), V((0.368, -0.031, 0.12))], [0.1, 0.1], cut, sides=16)
    for k in range(16):
        x = -0.34 + 0.62 * rng.random()
        mb.ellipsoid((x, 0.06 + 0.07 * rng.random(), 0.215 + 0.025 * rng.random()), (0.055, 0.045, 0.025), moss, C.jitter_col(rng))
    for k in range(46):
        x = (rng.random() + rng.random() - 1.0) * 0.27
        t = rng.random()
        r = 0.018 + 0.034 * rng.random() * (1 - abs(x) * 2)
        p = V((x, -0.05 - 0.095 * t, 0.25 - 0.13 * t * t))
        q = 0.92 + rng.random() * 0.12
        mb.ellipsoid(p, (r, r, r * 0.85), foam, (q, q, q * 0.97), segs=10, rings=7)


def dug_hole(mb, M):
    soil = C.mat_basic("Soil", "#5a3f28", rough=1.0, vcol=True, noise=0.5, noise_scale=22, bump=0.9, bump_scale=26)
    rng = C.rng_for("dug")
    mb.ellipsoid((0, 0, 0.0), (0.17, 0.09, 0.012), soil, (0.28, 0.25, 0.22), segs=18, rings=6)
    for k in range(34):
        a = math.tau * k / 34
        r = 0.028 + 0.03 * rng.random()
        mb.ellipsoid((math.cos(a) * 0.2, math.sin(a) * 0.115, r * 0.4), (r, r, r * 0.8), soil, C.jitter_col(rng), segs=7, rings=5)


def garden_plot(mb, M):
    """The hidden garden: a dug bed with three ridges."""
    soil = C.mat_basic("Soil", "#5a3f28", rough=1.0, vcol=True, noise=0.5, noise_scale=22, bump=0.9, bump_scale=26)
    rng = C.rng_for("plot")
    mb.box((0, 0, 0.0), (1.2, 0.8, 0.05), soil, (0.6, 0.58, 0.55))
    for row in (-0.26, 0.0, 0.26):
        for k in range(30):
            r = 0.055 + 0.035 * rng.random()
            mb.ellipsoid((-0.55 + 1.1 * k / 29, row + (rng.random() - 0.5) * 0.05, 0.04), (r, r, r * 0.9), soil, C.jitter_col(rng),
                         segs=8, rings=5)


def icon_pick(mb, M):
    """A wicker basket of apples: floats over what you can pick."""
    wicker = C.mat_basic("Wicker", "#c98f45", rough=0.6, vcol=True)
    for j in range(6):
        r = 0.2 + 0.016 * j
        pts = [V((math.cos(t * math.tau / 20) * r, math.sin(t * math.tau / 20) * r * 0.6, 0.03 + j * 0.034)) for t in range(21)]
        k = 1.0 if j % 2 else 0.72
        mb.tube(pts, [0.021] * 21, wicker, (k, k, k), sides=6)
    hoop = [V((math.cos(math.pi * t / 14) * 0.27, 0, 0.2 + math.sin(math.pi * t / 14) * 0.36)) for t in range(15)]
    mb.tube(hoop, [0.024] * 15, wicker, (0.85, 0.85, 0.85), sides=7)
    for x, y, c in ((-0.13, -0.02, "#cf2a1e"), (0.02, -0.06, "#d6452a"), (0.15, 0.0, "#b8121f"), (-0.03, 0.05, "#e0982a")):
        mb.ellipsoid((x, y, 0.24), (0.09, 0.09, 0.085), M["fruit"], P.lin(c))


def icon_dig(mb, M):
    """A garden trowel: floats over what you can dig up."""
    steel = C.mat_basic("Trowel", "#c3ccd2", rough=0.3, metal=0.4, vcol=True)
    grip = C.mat_basic("Grip", "#b5652e", rough=0.5, vcol=True, coat=0.3)
    axis = V((0.55, 0, 1.0)).normalized()
    p = lambda t: axis * t + V((-0.16, 0, 0.0))
    mb.tube([p(0.0), p(0.05), p(0.14), p(0.24), p(0.29)], [0.004, 0.05, 0.088, 0.088, 0.03], steel, sides=10)
    mb.tube([p(0.28), p(0.4)], [0.02, 0.02], steel, (0.8, 0.8, 0.8), sides=8)
    mb.tube([p(0.38), p(0.42), p(0.54), p(0.64), p(0.67)], [0.03, 0.045, 0.04, 0.046, 0.03], grip, sides=10)


def sapling(mb, M, key, state):
    for s in ("leaf", "ripe"):
        P.SIZE[s] = 0.62
    spec = spec_for(key)
    if key in ("papaya", "banana"):
        spec["fruit_r"] = P.SPECIES[key].get("fruit_r", 0.04)
    spec["fruits"] = 5
    spec["leaves"] = int(spec.get("leaves", 200) * 0.7)
    stage = "ripe" if state == "ripe" else "leaf"
    if state == "dead":
        spec["leaf_col"] = "#86643c"
        spec["leaves"] = int(spec["leaves"] * 0.22)
        spec["leaf_per"] = 1
    rng = C.rng_for("sapling", key)
    if spec["gen"] == "vine":
        mb.tube([V((0, 0.03, 0)), V((0.01, 0.03, 0.85))], [0.014, 0.01], M["bark"], (1, 1, 1), sides=6)
        P.gen_vine(mb, M, spec, stage, V((0, 0, 0)), rng, trellis=(0.6, 0.85, 0.0))
    else:
        P.GENERATORS[spec["gen"]](mb, M, spec, stage, V((0, 0, 0)), rng)


def jobs():
    out = []
    for k in FOREST:
        seasons = ["ripe", "some", "leaf"]
        if P.SPECIES[k].get("harvest") != "flower" and k not in ("spruce_tip", "rhubarb", "mulberry"):
            seasons.append("bloom")
        if k != "spruce_tip":
            seasons += ["fall", "bare"]
        out += [(k, s) for s in seasons]
    out += [("wild_herbs", "ripe"), ("potatoes", "ripe"), ("wild_yeast_culture", "ripe")]
    for k in SAPLINGS:
        out += [("sapling_" + k, s) for s in ("leaf", "ripe", "dead")]
    out += [(k, "ripe") for k in ("sapling_dug", "garden_plot", "icon_pick", "icon_dig")]
    return out


def save_meta(name, w, h, a):
    """Several copies of this script can run side by side: lock, merge, write."""
    lock = open(META + ".lock", "w")
    try:
        import fcntl
        fcntl.flock(lock, fcntl.LOCK_EX)
    except ImportError:
        pass
    d = {}
    if os.path.exists(META):
        with open(META) as f:
            d = json.load(f)
    d[name] = {"w": w, "h": h, "anchor": [round(a[0], 2), round(a[1], 2)]}
    with open(META, "w", newline="\n") as f:
        json.dump(d, f, indent=1, sort_keys=True)
        f.write("\n")
    lock.close()


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    only = set(argv[argv.index("--only") + 1].split(",")) if "--only" in argv else None
    os.makedirs(OUT, exist_ok=True)
    for key, state in jobs():
        if only and key not in only:
            continue
        for s in ("leaf", "ripe"):
            P.SIZE[s] = 1.0
        C.PXM = BASE_PXM * ZOOM.get(key, 1.0)
        C.reset()
        C.set_samples(36)
        M = P._m()
        mb = C.MB("Forage")
        if key == "sapling_dug":
            dug_hole(mb, M)
        elif key in ("garden_plot", "icon_pick", "icon_dig"):
            globals()[key](mb, M)
        elif key.startswith("sapling_"):
            sapling(mb, M, key[8:], state)
        elif key == "wild_herbs":
            herbs(mb, M)
        elif key == "potatoes":
            potatoes(mb, M)
        elif key == "wild_yeast_culture":
            yeast(mb, M)
        else:
            fruit_plant(mb, M, key, state)
        mb.build()
        if not key.startswith("icon_"):
            C.shadow_plane(*SHADOW)
        w, h, a = C.frame(shadow_rect=SHADOW, margin_px=8)
        name = "%s_%s" % (key, state)
        C.render(os.path.join(OUT, name + ".png"))
        save_meta(name, w, h, a)
        print("[forage]", name, w, h, flush=True)


if __name__ == "__main__":
    main()
