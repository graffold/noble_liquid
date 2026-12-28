"""Render the forest's trees: every trunk, crown and sapling TreeArt draws.

Each tree is two sprites on one canvas, so the crown can fade when you walk behind it
and change with the season:
  tree_<sp>_<n>_trunk   the wood, with the whole tree's shadow on the ground
  tree_<sp>_<n>_bare    the same in winter: twigs, and a thin shadow
  tree_<sp>_<n>_leaves / _fall / _bloom   the crown on its own
  sapling_<sp>[_bare|_fall]               a young tree, one sprite
Crowns are thousands of single leaves laid over a few soft clumps, not solid blobs.

Species: oak, cherry, cork, rubber (the ones you use), pine, willow, birch (scenery),
and one old giant (tree_giant_0) for the old growth.

Uses the hop nursery's rig (same camera, sun and scale). Run with Blender or the
`bpy` module from PyPI:
  blender -b --factory-startup -P tools/blender/forest_trees/build.py -- [--only oak,pine]
  python tools/blender/forest_trees/build.py [--only oak,pine]
Sprites + forest_trees_meta.json land in assets/forest/trees/ (tree_art.gd).
"""
from __future__ import annotations

import fcntl
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "hop_nursery"))

import bpy  # noqa: E402
import common as C  # noqa: E402
from mathutils import Matrix, Vector as V  # noqa: E402

OUT = os.path.abspath(os.path.join(HERE, "..", "..", "..", "assets", "forest", "trees"))
META = os.path.join(OUT, "forest_trees_meta.json")
SHADOW = (-4.0, -2.5, 8.0, 6.0)
UPZ = V((0, 0, 1))

# r / z = crown radius and centre height (m); lobes = leaf clumps; leaf = (length, width)
SPECIES = {
    "oak":    dict(r=1.12, z=2.35, flat=0.80, lobes=13, lobe=0.50, leaves=9500, leaf=(0.110, 0.038), shape="obovate",
                   col="#4c7a2c", fall="#c9641f", bark="#6d5138", trunk=0.17),
    "cherry": dict(r=0.92, z=2.2, flat=0.86, lobes=10, lobe=0.44, leaves=8200, leaf=(0.100, 0.031), shape="ovate",
                   col="#5b9034", fall="#d8872a", bloom="#f6c9d6", bark="#7b4238", trunk=0.12),
    "cork":   dict(r=1.05, z=2.05, flat=0.62, lobes=11, lobe=0.40, leaves=7000, leaf=(0.085, 0.030), shape="ovate",
                   col="#75844a", bark="#a58a64", trunk=0.21),
    "rubber": dict(r=0.95, z=2.75, flat=0.80, lobes=9, lobe=0.40, leaves=1900, leaf=(0.30, 0.074), shape="elliptic",
                   col="#256b3a", bark="#8d8273", trunk=0.13),
    "birch":  dict(r=0.80, z=2.6, flat=1.25, lobes=11, lobe=0.36, leaves=7000, leaf=(0.085, 0.034), shape="ovate",
                   col="#86a83e", fall="#e6b52c", bark="#e9e4d8", trunk=0.085),
    "willow": dict(r=1.25, z=2.3, flat=0.62, lobes=12, lobe=0.46, leaves=4200, leaf=(0.13, 0.022), shape="lance",
                   col="#7f9c40", fall="#d9b43a", bark="#6f5c42", trunk=0.17),
    "pine":   dict(z=2.0, r=0.95, col="#3f6b3c", bark="#6a4a35", trunk=0.11),
    "giant":  dict(r=2.35, z=4.1, flat=0.66, lobes=26, lobe=0.78, leaves=42000, leaf=(0.135, 0.047), shape="obovate",
                   col="#456f2a", fall="#bd5a1e", bark="#5f4934", trunk=0.55),
}
TURNS = ("oak", "cherry", "willow", "birch", "giant")     # colour in fall, bare in winter
SAPLINGS = ("oak", "cherry", "cork", "rubber")


def mix(a, b, k):
    return tuple(x + (y - x) * k for x, y in zip(a, b))


def lerp(a, b, k):
    return a + (b - a) * k


def bark_mat(sp):
    s = SPECIES[sp]
    m = C.mat_basic("Bark_" + sp, s["bark"], rough=0.9, vcol=True, noise=0.42 if sp != "birch" else 0.12, noise_scale=9.0,
                    bump=0.75 if sp != "birch" else 0.2, bump_scale=16.0)
    return m


def crown_lobes(s, rng):
    """Leaf clumps spread over a squashed ball: [(centre, radius)]."""
    out = []
    n = s["lobes"]
    for i in range(n):
        t = (i + 0.5) / n
        up = 1.0 - 1.62 * t                          # top to a little under the middle
        a = i * 2.39996 + rng.random() * 0.7
        flat = math.sqrt(max(0.0, 1.0 - up * up))
        k = (s["r"] - s["lobe"] * 0.72) * (0.88 + 0.24 * rng.random())
        c = V((math.cos(a) * flat * k, math.sin(a) * flat * k, s["z"] + up * k * s["flat"]))
        out.append((c, s["lobe"] * (0.82 + 0.36 * rng.random())))
    out.append((V((0, 0, s["z"])), s["r"] * 0.62))
    return out


def limb(mb, mat, p, q, r0, r1, rng, sides=9, wob=0.10, col=(1, 1, 1)):
    n = 6
    d = (q - p)
    side = d.cross(V((0.3, 0.8, 0.2)))
    side = side.normalized() if side.length > 1e-6 else V((1, 0, 0))
    a, b = (rng.random() - 0.5) * wob * d.length * 2, (rng.random() - 0.5) * wob * d.length * 2
    pts = [p.lerp(q, i / n) + side * (a * math.sin(math.pi * i / n) + b * math.sin(math.tau * i / n)) for i in range(n + 1)]
    mb.tube(pts, [lerp(r0, r1, (i / n) ** 0.85) for i in range(n + 1)], mat, col, sides=sides)
    return pts


def wood(mb, sp, s, lobes, rng, twigs=None):
    mat = bark_mat(sp)
    r = s["trunk"]
    fork_z = s["z"] * (0.42 if sp != "birch" else 0.66)
    top = V(((rng.random() - 0.5) * 0.22, (rng.random() - 0.5) * 0.1, fork_z))
    # trunk with a flared foot and roots gripping the ground
    prof = [(0.0, 1.55), (0.06, 1.28), (0.16, 1.08), (0.4, 0.96), (0.75, 0.88), (1.0, 0.84)]
    mb.tube([V((top.x * t * t, top.y * t * t, fork_z * t - 0.02)) for t, _ in prof], [r * k for _, k in prof], mat, sides=16)
    for i in range(6 if sp != "birch" else 4):
        a = i * math.tau / 6 + rng.random() * 0.6
        d = V((math.cos(a), math.sin(a) * 0.8, 0))
        ln = 1.75 + 0.7 * rng.random()
        mb.tube([V((0, 0, r * 1.7)), d * r * 0.9 + V((0, 0, r * 0.8)), d * r * 1.4 + V((0, 0, r * 0.25)), d * r * ln + V((0, 0, -r * 0.18))],
                [r * 0.55, r * 0.46, r * 0.36, r * 0.24], mat, sides=9)
    if sp == "birch":        # black ticks on white bark
        dark = C.mat_basic("BirchTick", "#33302c", rough=0.9)
        for i in range(16):
            z = 0.12 + i * fork_z * 0.95 / 16
            a = -math.pi / 2 + (rng.random() - 0.5) * 2.0
            t = z / fork_z
            c = V((top.x * t * t, top.y * t * t, z)) + V((math.cos(a), math.sin(a), 0)) * r * 0.93
            mb.box(c, (0.06 + 0.05 * rng.random(), 0.03, 0.016), dark, rot_z=a + math.pi / 2)
    if sp == "rubber":       # the tapping cut and its cup
        cut = C.mat_basic("TapCut", "#efe6cf", rough=0.6)
        cup = C.mat_basic("TapCup", "#9aa3ab", rough=0.35, metal=0.5)
        mb.tube([V((-r * 0.75, -r * 0.62, 0.72)), V((0, -r * 1.0, 0.64)), V((r * 0.75, -r * 0.62, 0.56))], [0.018] * 3, cut, sides=6)
        mb.tube([V((r * 0.8, -r * 0.95, 0.38)), V((r * 0.8, -r * 0.95, 0.381)), V((r * 0.8, -r * 0.95, 0.62))], [0.002, 0.045, 0.062], cup, sides=14)
    # a limb out to each clump, forking into twigs inside it
    for c, lr in lobes[:-1]:
        start = top.lerp(V((0, 0, fork_z * 0.72)), rng.random() * 0.6)
        rr = r * (0.42 + 0.16 * rng.random())
        limb(mb, mat, start, c, rr, r * 0.13, rng)
        if twigs is None:
            continue
        for k in range(9):
            d = V((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0.35, 0.8))).normalized()
            q = c + d * lr * (0.75 + 0.35 * rng.random())
            limb(twigs, mat, c.lerp(start, 0.25 * rng.random()), q, r * 0.10, 0.007, rng, sides=5, wob=0.16)
            for j in range(2):
                e = q + (d + V((rng.gauss(0, 0.6), rng.gauss(0, 0.6), 0.2))).normalized() * lr * 0.42
                twigs.tube([q.lerp(c, 0.3), e], [0.009, 0.004], mat, sides=4)


def leaf_cols(sp, s, look, rng, k_up, lobe_tint):
    """Colour multiplier for one leaf: sunlit on top, deep green below."""
    v = lerp(0.5, 1.5, k_up ** 1.2) * lobe_tint * (0.82 + 0.36 * rng.random())
    if look == "fall":
        h = rng.random()
        return (v * (1.0 + 0.10 * h), v * (0.72 + 0.62 * h), v * 0.8)
    if look == "bloom":
        w = 0.92 + 0.16 * rng.random()
        return (w, w * (0.90 + 0.14 * rng.random()), w * 0.98)
    y = rng.random()
    return (v * (0.88 + 0.5 * y * k_up), v, v * (0.95 - 0.3 * y))


def crown(mb, sp, s, lobes, rng, look):
    base = s["col"] if look == "leaves" else s[look]
    leaf = C.mat_leaf("Leaf_%s_%s" % (sp, look), base, rough=0.55 if sp != "rubber" else 0.28, trans=0.3, gloss=0.35)
    core = C.mat_basic("Core_%s_%s" % (sp, look), base, rough=1.0, vcol=True, spec=0.1)
    dim = 0.34 if look != "bloom" else 0.62
    zs = [c.z for c, _ in lobes]
    z0, z1 = min(zs) - s["lobe"], max(zs) + s["lobe"]
    tints = [0.9 + 0.2 * rng.random() for _ in lobes]
    if sp == "cork":                    # an open crown: gaps between the clumps
        dim = 0.42
    for (c, r), t in zip(lobes, tints):
        mb.ellipsoid(c, (r * 0.80, r * 0.80, r * 0.72), core, (dim * t,) * 3, segs=14, rings=9)
    total = sum(r * r for _, r in lobes)
    n = s["leaves"]
    if look == "fall":
        n = int(n * 0.86)
    for (c, r), t in zip(lobes, tints):
        for _ in range(int(n * r * r / total)):
            while True:
                d = V((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0.25, 1))).normalized()
                if d.y < 0.55 or rng.random() < 0.35:      # most of them where the camera looks
                    break
            p = c + V((d.x, d.y, d.z * 0.9)) * r * (0.80 + 0.26 * rng.random() ** 1.5)
            inside = False
            for c2, r2 in lobes:
                if c2 is not c and (p - c2).length < r2 * 0.70:
                    inside = True
                    break
            if inside:
                continue
            k_up = min(max((p.z - z0) / (z1 - z0) * 0.65 + 0.35 * (d.z * 0.5 + 0.5), 0), 1)
            hang = V((rng.gauss(0, 0.8), rng.gauss(0, 0.8), rng.gauss(-0.25, 0.5)))
            point = (d.cross(V((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 1)))).normalized() + d * 0.35 + hang * 0.35).normalized()
            ln, wd = s["leaf"]
            q = 0.75 + 0.5 * rng.random()
            col = leaf_cols(sp, s, look, rng, k_up, t)
            if look == "bloom":
                for a in range(3):
                    e = V((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 1))) * 0.02
                    C.add_leaf(mb, p + e, (point + e * 20).normalized(), 0.055 * q, 0.026 * q, leaf, col, "round", fold=0.2, droop=0.1, nu=1, nv=2, up=d)
            else:
                C.add_leaf(mb, p, point, ln * q, wd * q, leaf, col, s["shape"], fold=0.3, droop=0.3, nu=1, nv=3, up=d)


def willow_strands(mb, sp, s, lobes, rng, look):
    """Long hanging curtains of narrow leaves."""
    base = s["col"] if look == "leaves" else s[look]
    leaf = C.mat_leaf("Leaf_%s_%s" % (sp, look), base, rough=0.55, trans=0.3, gloss=0.35)
    for i in range(150):
        a = i * 2.39996
        rr = s["r"] * (0.62 + 0.42 * rng.random())
        top = V((math.cos(a) * rr, math.sin(a) * rr, s["z"] + 0.12 + 0.35 * (1.2 - rr / s["r"])))
        if top.y > 0.5 and rng.random() < 0.6:
            continue
        ln = top.z - (0.35 + 0.65 * rng.random())
        sway = V((math.cos(a) * 0.10, math.sin(a) * 0.10, 0))
        t = 0.8 + 0.4 * rng.random()
        for k in range(int(ln / 0.055)):
            f = k * 0.055 / ln
            p = top + sway * math.sin(f * 2.4) + V((0, 0, -f * ln))
            for sgn in (-1, 1):
                d = V((sgn * 0.5 + rng.gauss(0, 0.25), rng.gauss(-0.1, 0.3), -1)).normalized()
                C.add_leaf(mb, p, d, 0.13, 0.017, leaf, leaf_cols(sp, s, look, rng, 1.0 - f * 0.75, t), "lance", droop=0.05, nu=1, nv=2, up=V((0, -1, 0.3)))


def pine_boughs(mb, s, rng, h, tiers, r0):
    """Whorls of drooping boughs, each fringed with needles."""
    leaf = C.mat_leaf("Leaf_pine", s["col"], rough=0.6, trans=0.12, gloss=0.3)
    wood_m = bark_mat("pine")
    core = C.mat_basic("Core_pine", s["col"], rough=1.0, vcol=True, spec=0.1)
    for t in range(tiers):
        f = t / (tiers - 1)
        z = lerp(0.80, h * 0.95, f)
        R = r0 * (1.0 - f) ** 0.82 + 0.10
        mb.ellipsoid((0, 0, z), (R * 0.42, R * 0.42, h / tiers * 0.72), core, (0.3, 0.3, 0.3), segs=10, rings=6)
        n = max(6, int(15 - 7 * f))
        for i in range(n):
            a = i * math.tau / n + t * 0.9 + rng.random() * 0.25
            if math.sin(a) > 0.75 and f < 0.6:
                continue
            ln = R * (0.86 + 0.28 * rng.random()) * (1.0 + 0.30 * min(math.sin(a), 0.0))
            out = V((math.cos(a), math.sin(a), 0))
            pts = [V((0, 0, z)) + out * ln * u + V((0, 0, (0.16 * u - 0.36 * u * u + 0.10 * u ** 4) * ln * 0.9)) for u in (0, 0.25, 0.5, 0.75, 1.0)]
            mb.tube(pts, [0.018, 0.014, 0.011, 0.008, 0.004], wood_m, (0.7, 0.7, 0.7), sides=5)
            tint = 0.85 + 0.3 * rng.random()
            m = int(ln / 0.024)
            for k in range(1, m + 1):
                u = k / m
                j = min(int(u * 4), 3)
                p = pts[j].lerp(pts[j + 1], u * 4 - j)
                side = out.cross(UPZ)
                w = 0.17 * (1.0 - 0.55 * u) * (0.8 + 0.4 * rng.random()) + 0.03
                v = lerp(0.62, 1.35, u) * lerp(0.82, 1.18, f) * tint
                for sg in (-1, 1, 0):
                    d = (side * sg * 0.9 + out * (0.75 + 0.3 * rng.random()) + V((0, 0, -0.12 + 0.22 * rng.random()))).normalized()
                    C.add_leaf(mb, p, d, w, 0.013, leaf, (v * 0.95, v, v * 0.95), "lance", fold=0.0, droop=0.12, nu=1, nv=2)
    for i in range(16):     # the leader
        a = i * 2.4
        C.add_leaf(mb, V((0, 0, h * 0.95 + i * 0.012)), V((math.cos(a) * 0.5, math.sin(a) * 0.5, 0.9)), 0.12, 0.012, leaf, (1.2, 1.25, 1.1), "lance", nu=1, nv=2)


# ── output ───────────────────────────────────────────────────────────────────
def put_meta(new):
    with open(META + ".lock", "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        d = json.load(open(META)) if os.path.exists(META) else {}
        d.update(new)
        json.dump(d, open(META, "w"), indent=1)
    if os.path.exists(META + ".lock"):
        os.remove(META + ".lock")


def shoot(key, meta, dims, trunk=False):
    w, h, an = dims
    path = os.path.join(OUT, key + ".png")
    C.render(path)
    if trunk:
        C.soften_shadow(path)
    meta[key] = {"w": w, "h": h, "anchor": [round(an[0], 2), round(an[1], 2)]}
    print("rendered", key, w, h, flush=True)


def tree(sp, n):
    s = SPECIES[sp]
    C.reset()
    C.set_samples(48)
    key = "tree_%s_%d" % (sp, n)
    meta = {}
    rng = C.rng_for("tree", sp, n)
    looks = ["leaves"] + (["fall"] if sp in TURNS else []) + (["bloom"] if sp == "cherry" else [])
    W = C.MB("Wood")
    crowns = {}
    tw = None               # the twigs: only seen in winter
    if sp == "pine":
        h = 3.5 + 0.35 * n
        W.tube([V((0, 0, -0.02)), V((0, 0, 0.12)), V((0.02, 0, h * 0.5)), V((0, 0, h))], [0.17, 0.12, 0.08, 0.01], bark_mat("pine"), sides=12)
        mb = C.MB("Crown")
        pine_boughs(mb, s, rng, h, 10 + n, 1.02 + 0.06 * n)
        crowns["leaves"] = mb.build()
        centre, rad = V((0, 0, h * 0.5)), 0.95
    else:
        lobes = crown_lobes(s, rng)
        TW = C.MB("Twigs")
        wood(W, sp, s, lobes, rng, TW)
        tw = TW.build()
        for look in looks:
            mb = C.MB("Crown_" + look)
            crown(mb, sp, s, lobes, C.rng_for("crown", sp, n), look)
            if sp == "willow":
                willow_strands(mb, sp, s, lobes, C.rng_for("strands", n), look)
            crowns[look] = mb.build()
        centre, rad = V((0, 0, s["z"])), s["r"] * 0.93
    wo = W.build()
    C.shadow_plane(*SHADOW)
    sc = bpy.data.objects["ShadowCatcher"]
    for o in crowns.values():
        o.hide_render = True
    crowns["leaves"].hide_render = False
    if tw:
        tw.hide_render = True
    dims = C.frame(margin_px=14, shadow_rect=SHADOW)
    crowns["leaves"].visible_camera = False
    shoot(key + "_trunk", meta, dims, trunk=True)
    crowns["leaves"].hide_render = True
    if sp in TURNS:
        tw.hide_render = False
        shoot(key + "_bare", meta, dims, trunk=True)
        tw.hide_render = True
    sc.hide_render = True
    wo.visible_camera = False
    for look, o in crowns.items():
        o.hide_render = False
        o.visible_camera = True
        shoot(key + "_" + look, meta, dims)
        o.hide_render = True
    sx, sy = C.world_to_screen(*centre)
    meta[key] = {"canopy": [round(sx * C.GAME_PXM, 1), round(-sy * C.GAME_PXM, 1), round(rad * C.GAME_PXM, 1)]}
    put_meta(meta)


def sapling(sp):
    s = dict(SPECIES[sp], r=0.24, z=0.52, lobes=5, lobe=0.13, leaves=330 if sp != "rubber" else 70, trunk=0.017)
    s["leaf"] = tuple(v * 0.72 for v in s["leaf"])
    for look in ["leaves"] + (["fall", "bare"] if sp in TURNS else []):
        C.reset()
        C.set_samples(64)
        rng = C.rng_for("sapling", sp)
        lobes = crown_lobes(s, rng)
        W = C.MB("Wood")
        wood(W, "oak" if sp == "rubber" else sp, s, lobes, rng)
        if look != "bare":
            crown(W, sp, s, lobes, C.rng_for("sapcrown", sp), look)
        W.build()
        C.shadow_plane(*SHADOW)
        meta = {}
        shoot("sapling_" + sp + ("" if look == "leaves" else "_" + look), meta, C.frame(margin_px=8, shadow_rect=SHADOW), trunk=True)
        put_meta(meta)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(SPECIES) + ["saplings"]
    count = int(argv[argv.index("--count") + 1]) if "--count" in argv else 3
    for sp in only:
        if sp == "saplings":
            for k in SAPLINGS:
                sapling(k)
            continue
        for n in range(1 if sp == "giant" else count):
            tree(sp, n)


main()
