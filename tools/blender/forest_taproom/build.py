"""Render the secret taproom art: the willow + pine trees that hide the clearings,
and what the player sets up inside one (solar glass-door fridge, trash can, empties).

Trees come out like the rest of the forest's: a trunk sprite (with the whole tree's
ground shadow) and a crown sprite on the same canvas, so TreeArt can fade the crown.
  tree_willow_<n>_trunk / _leaves / _fall / _bare     tree_pine_<n>_trunk / _leaves
Props: fridge_empty (+ fridge_og_empty, the one with the bird stickers) and its beer in white
layers for the game to colour: fridge_can / _can_lid / _bottle / _bottle_label / _bottle_cap;
trash_can / trash_can_full, empty_can, empty_bottle
Once it's legal: permit_sign, solar_array, tap_bar, table, string_lights, stone_floor

Run with Blender (4.2+ / 5.x):
  blender -b --factory-startup -P tools/blender/forest_taproom/build.py -- [--only name,name]
or with the `bpy` module from PyPI:
  python tools/blender/forest_taproom/build.py [--only name,name]

Trees land in assets/forest/trees/ (forest_trees_meta.json, read by tree_art.gd),
props in assets/forest/taproom/ (taproom_meta.json, read by taproom_props.gd).
"""
from __future__ import annotations

import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "hop_nursery"))

import bpy  # noqa: E402
import common as C  # noqa: E402
from mathutils import Matrix, Vector as V  # noqa: E402

ASSETS = os.path.abspath(os.path.join(HERE, "..", "..", "..", "assets", "forest"))
TREES = os.path.join(ASSETS, "trees")
PROPS = os.path.join(ASSETS, "taproom")
VARIANTS = 3
DEEP = 0.62          # crowns are flattened front to back, or the camera stretches them


def blade(mb, a, b, half, mat, col, face=V((0, -0.8, 0.6))):
    """One leaf / needle tuft: a thin diamond from a to b, turned to the camera."""
    t = b - a
    s = t.cross(face)
    if s.length < 1e-6:
        return
    s = s.normalized() * half
    m = a + t * 0.45
    mb.add([a, m + s, b, m - s], [(0, 1, 2, 3)], mat, col, False)


def shade(rng, lo, hi):
    k = rng.uniform(lo, hi)
    return (k, k * rng.uniform(0.96, 1.05), k * rng.uniform(0.85, 1.0))


# ── willow: a leaning trunk, arching boughs, long curtains of leaves ─────────
def willow(n):
    rng = C.rng_for("willow", n)
    bark = C.mat_basic("WillowBark", "#7d6a50", rough=0.85, vcol=True, noise=0.35, noise_scale=9, bump=0.5, bump_scale=14)
    wood, crown = C.MB("Trunk"), C.MB("Crown")
    lean = rng.uniform(-0.18, 0.18)
    top = V((lean, 0, 1.75))
    wood.tube([V((0, 0, -0.05)), V((0, 0, 0.12)), V((lean * 0.3, 0, 0.6)), V((lean * 0.7, 0, 1.2)), top],
              [0.4, 0.27, 0.2, 0.18, 0.16], bark, sides=12)
    for i in range(6):      # root flare
        a = math.tau * i / 6 + rng.uniform(-0.3, 0.3)
        d = V((math.cos(a), math.sin(a) * DEEP, 0))
        wood.tube([V((0, 0, 0.3)) + d * 0.1, d * 0.3 + V((0, 0, 0.08)), d * 0.52 + V((0, 0, -0.03))], [0.13, 0.09, 0.03], bark, sides=7)
    boughs = []
    count = 13
    for i in range(count):
        a = math.tau * i / count + rng.uniform(-0.15, 0.15)
        reach = rng.uniform(0.75, 1.1) if i % 2 else rng.uniform(0.35, 0.62)
        rise = rng.uniform(2.95, 3.3) if i % 2 == 0 else rng.uniform(2.55, 2.95)
        d = V((math.cos(a), math.sin(a) * DEEP, 0))
        p = [top - V((0, 0, 0.15)), top + d * reach * 0.35 + V((0, 0, (rise - 1.75) * 0.72)),
             V((lean, 0, rise)) + d * reach * 0.75, V((lean, 0, rise - 0.28)) + d * reach * 1.12]
        wood.tube(p, [0.09, 0.06, 0.035, 0.012], bark, sides=7)
        boughs.append(p)
    leaf = C.mat_leaf("WillowLeaf", "#7fa548", rough=0.5, trans=0.3)
    # a soft dome under the strands so no sky shows through the top
    for i in range(16):
        a = i * 2.39996
        r = 0.72 * math.sqrt(i / 15.0)
        crown.ellipsoid((lean + math.cos(a) * r, math.sin(a) * r * DEEP, 2.84 - r * 0.45), (0.36, 0.24, 0.22), leaf, shade(rng, 0.42, 0.52))
    for i in range(1500):   # sprigs lying over the crown
        a = rng.uniform(0, math.tau)
        r = 1.0 * math.sqrt(rng.random())
        out = V((math.cos(a), math.sin(a) * DEEP, 0))
        p = V((lean, 0, 3.24 - 0.5 * r * r + rng.uniform(-0.04, 0.06))) + out * r
        k = rng.uniform(0.72, 1.18)
        blade(crown, p, p + out * rng.uniform(0.08, 0.17) + V((rng.uniform(-0.05, 0.05), 0, -rng.uniform(0.05, 0.13))), 0.032,
              leaf, (k, k, k * 0.9))
    for i in range(330):    # the curtains
        a = rng.uniform(0, math.tau)
        r = 1.14 * math.sqrt(rng.uniform(0.02, 1.0))
        x, y = lean + math.cos(a) * r, math.sin(a) * r * DEEP
        z = 3.22 - 0.62 * (r / 1.14) ** 2 + rng.uniform(-0.05, 0.1)
        drop = (0.55 + 1.35 * (r / 1.14)) * rng.uniform(0.72, 1.12)
        out = V((math.cos(a), math.sin(a) * DEEP, 0))
        light = rng.uniform(0.7, 1.15) * (0.82 + 0.18 * (z - 2.4))
        steps = max(4, int(drop / 0.085))
        for s in range(steps):
            t = s / steps
            sway = 0.16 * math.sin(t * 2.2) * (r / 1.14)
            p = V((x, y, z)) + out * sway + V((0, 0, -drop * t))
            side = 1 if s % 2 else -1
            tip = p + V((side * rng.uniform(0.03, 0.07), -0.01, -rng.uniform(0.13, 0.19)))
            k = light * (1.0 - 0.22 * t) * rng.uniform(0.9, 1.1)
            blade(crown, p, tip, 0.026, leaf, (k, k, k * 0.9))
    return wood, crown


# ── pine: a straight trunk and tiers of drooping needle boughs ───────────────
def pine(n):
    rng = C.rng_for("pine", n)
    bark = C.mat_basic("PineBark", "#7a4f35", rough=0.9, vcol=True, noise=0.4, noise_scale=11, bump=0.6, bump_scale=18)
    needle = C.mat_basic("PineNeedle", "#33663f", rough=0.62, vcol=True, spec=0.35)
    wood, crown = C.MB("Trunk"), C.MB("Crown")
    height = rng.uniform(3.75, 4.05)
    wood.tube([V((0, 0, -0.05)), V((0, 0, 0.15)), V((0, 0, 1.2)), V((0, 0, height - 0.25))], [0.3, 0.19, 0.15, 0.03], bark, sides=11)
    for i in range(5):
        a = math.tau * i / 5 + rng.uniform(-0.3, 0.3)
        d = V((math.cos(a), math.sin(a) * DEEP, 0))
        wood.tube([V((0, 0, 0.22)) + d * 0.08, d * 0.24 + V((0, 0, 0.06)), d * 0.38 + V((0, 0, -0.03))], [0.1, 0.07, 0.02], bark, sides=6)
    tiers = 9
    for t in range(tiers):
        f = t / (tiers - 1)
        z = 0.95 + (height - 1.2) * f ** 0.92
        r = (1.02 * (1.0 - f) ** 0.85 + 0.14) * rng.uniform(0.94, 1.06)
        crown.ellipsoid((0, 0, z + 0.05), (r * 0.62, r * 0.62 * DEEP, 0.2), needle, (0.42, 0.44, 0.42))
        arms = max(6, int(15 - 8 * f))
        for i in range(arms):
            a = math.tau * (i + 0.5 * (t % 2)) / arms + rng.uniform(-0.12, 0.12)
            d = V((math.cos(a), math.sin(a) * DEEP, 0))
            across = V((-math.sin(a), math.cos(a) * DEEP, 0))
            ln = r * rng.uniform(0.88, 1.1)
            base = rng.uniform(0.75, 1.1)
            for s in range(11):
                u = (s + 1) / 11.0
                p = d * ln * u + V((0, 0, z + 0.12 - 0.3 * u * u * (0.6 + r * 0.5)))
                w = 0.2 * (1.0 - u * 0.62) * (0.55 + 0.5 * r)
                k = base * (0.62 + 0.55 * u)
                for side in (-1, 1):
                    tip = p + across * side * w + d * 0.12 + V((0, 0, -0.07))
                    blade(crown, p, tip, 0.034, needle, (k, k, k), V((0, -0.5, 0.86)))
                    blade(crown, p + V((0, 0, 0.03)), p + d * 0.13 + across * side * w * 0.45 + V((0, 0, 0.03)), 0.03, needle,
                          (k * 1.14, k * 1.12, k), V((0, -0.5, 0.86)))
    crown.ellipsoid((0, 0, height - 0.05), (0.06, 0.04, 0.24), needle, (0.95, 1.0, 0.9), taper=0.8)
    return wood, crown


def recolour(hexcol):
    """Turn the willow for autumn: new base + translucent tint on the leaf material."""
    c = C.srgb(hexcol)
    for nd in bpy.data.materials["WillowLeaf"].node_tree.nodes:
        if nd.type == "RGB":
            nd.outputs[0].default_value = (*c, 1.0)


def tree(kind, n):
    C.reset()
    C.set_samples(48)
    wood, crown = (willow if kind == "willow" else pine)(n)
    wo, co = wood.build(), crown.build()
    shadow = (-1.5, -1.0, 2.7, 2.1)
    ground = C.shadow_plane(*shadow) or [o for o in bpy.data.objects if o.is_shadow_catcher][0]
    w, h, a = C.frame(shadow_rect=shadow, margin_px=6)
    key = "tree_%s_%d" % (kind, n)

    def shot(suffix, trunk, leaves, shade_on, leaf_shadow=True):
        wo.visible_camera = trunk
        co.visible_camera = leaves
        co.hide_render = not (leaves or leaf_shadow)
        ground.hide_render = not shade_on
        C.render(os.path.join(TREES, key + suffix + ".png"))
        meta(TREES, "forest_trees_meta.json", key + suffix, {"w": w, "h": h, "anchor": [round(a[0], 2), round(a[1], 2)]})

    shot("_trunk", True, False, True)
    shot("_leaves", False, True, False)
    if kind == "willow":
        shot("_bare", True, False, True, leaf_shadow=False)
        recolour("#c9a23a")
        shot("_fall", False, True, False)
    # crown centre + radius in game px, for the "you're behind it" fade
    meta(TREES, "forest_trees_meta.json", key, {"canopy": [0.0, -68.0, 60.0] if kind == "willow" else [0.0, -78.0, 56.0]})


# ── props ────────────────────────────────────────────────────────────────────
CANS = ["#c8452e", "#e0a030", "#2f7d8c", "#efe6cf", "#5b8a3c", "#8a4fa0"]


def bird(mb, x, y, z, s, body, wing, flip=False, tilt=0.0):
    """A die-cut bird sticker, flat on the fridge front (faces the camera): white edge, round
    body, head, tail, wing, beak, eye. `s` = body length in metres."""
    m = C.mat_basic("Sticker", "#ffffff", rough=0.4, vcol=True, coat=0.3)
    ct, st = math.cos(tilt), math.sin(tilt)
    k = -1 if flip else 1

    def flat(pts, depth, col):
        out = [V((x + k * s * (px * ct - pz * st), y - depth * 0.003, z + s * (px * st + pz * ct))) for px, pz in pts]
        mb.add(out[::k], [tuple(range(len(out)))], m, C.srgb(col), False)

    def oval(cx, cz, rx, rz, a=0.0):
        return [(cx + rx * math.cos(t) * math.cos(a) - rz * math.sin(t) * math.sin(a),
                 cz + rx * math.cos(t) * math.sin(a) + rz * math.sin(t) * math.cos(a))
                for t in (math.tau * i / 20 for i in range(20))]

    e = 0.075
    flat(oval(0, 0, 0.36 + e, 0.27 + e, 0.25), 1, "#fffdf4")
    flat(oval(0.27, 0.25, 0.19 + e, 0.18 + e), 1.3, "#fffdf4")
    flat([(-0.72, -0.14), (-0.2, -0.3), (-0.2, 0.2), (-0.7, 0.14)], 1.6, "#fffdf4")
    flat([(0.36, 0.1), (0.72, 0.24), (0.36, 0.42)], 1.6, "#fffdf4")
    flat([(-0.64, -0.07), (-0.22, -0.17), (-0.22, 0.1), (-0.62, 0.08)], 2, wing)
    flat([(0.42, 0.17), (0.62, 0.24), (0.42, 0.33)], 2, "#f0a020")
    flat(oval(0, 0, 0.36, 0.27, 0.25), 3, body)
    flat(oval(0.27, 0.25, 0.19, 0.18), 3.5, body)
    flat(oval(-0.08, 0.02, 0.23, 0.13, -0.2), 5, wing)
    flat(oval(0.33, 0.29, 0.045, 0.045), 5, "#1d1a18")


SHELVES, PER_SHELF, SHELF_GAP = 3, 6, 0.39      # roomy enough that the lids show


def shelf_z(s):
    """Where the beer stands on shelf s (0 = the bottom one)."""
    return 0.296 + SHELF_GAP * s


def beer_spots():
    """Every place a can or bottle stands, top shelf first: the game fills them in this order."""
    return [(-0.3 + i * 0.12, -0.09, shelf_z(s)) for s in reversed(range(SHELVES)) for i in range(PER_SHELF)]


def beer_layers(kind):
    """A fridge full of white cans / bottles, one mesh per part the game colours."""
    white = C.mat_basic("Paint", "#ffffff", rough=0.4, vcol=True, coat=0.3)
    parts = {k: C.MB(k) for k in (["can", "can_lid"] if kind == "can" else ["bottle", "bottle_label", "bottle_cap"])}

    def ring(part, x, y, zs, rs):
        parts[part].tube([V((x, y, z)) for z in zs], rs, white, sides=16)

    for x, y, z in beer_spots():
        if kind == "can":
            ring("can", x, y, (z, z + 0.01, z + 0.138, z + 0.15), (0.042, 0.05, 0.05, 0.047))
            ring("can_lid", x, y, (z + 0.15, z + 0.17), (0.049, 0.046))
        else:
            ring("bottle", x, y, (z, z + 0.1, z + 0.145, z + 0.185), (0.046, 0.046, 0.022, 0.02))
            ring("bottle_label", x, y, (z + 0.02, z + 0.09), (0.048, 0.048))
            ring("bottle_cap", x, y, (z + 0.185, z + 0.205), (0.03, 0.027))
    return parts


def fridge_beer(og):
    """The beer inside the fridge, a sprite per part on the fridge's own canvas. What stands in
    front (door, handle, stickers) is cut out, so the game just draws these over the empty one."""
    pre = "fridge_og_" if og else "fridge_"
    for kind in ("can", "bottle"):
        C.reset()
        C.set_samples(64)
        rect = PROP_JOBS[pre + "empty"][1]
        box = fridge(og).build()
        obs = {k: mb.build() for k, mb in beer_layers(kind).items()}
        w, h, a = C.frame(shadow_rect=rect, margin_px=6)
        box.is_holdout = True
        for k in obs:
            for other in obs:
                obs[other].is_holdout = other != k
            C.render(os.path.join(PROPS, pre + k + ".png"))
            meta(PROPS, "taproom_meta.json", pre + k, {"w": w, "h": h, "anchor": [round(a[0], 2), round(a[1], 2)]})
        ox, oy = C.world_to_screen(0, 0, 0)

        def px(x, y, z):
            sx, sy = C.world_to_screen(x, y, z)
            return a[0] + (sx - ox) * C.PXM, a[1] - (sy - oy) * C.PXM

        cells = []      # the piece of canvas each spot has to itself: [x, y, w, h]
        for x, y, z in beer_spots():
            x0, y1 = px(x - 0.06, y - 0.055, z - 0.004)
            x1, y0 = px(x + 0.06, y - 0.055, z - 0.004 + SHELF_GAP)
            cells.append([round(v, 1) for v in (x0, y0, x1 - x0, y1 - y0)])
        meta(PROPS, "taproom_meta.json", "beer_cells", cells)


def fridge(og=False):
    """An empty solar fridge: a salvaged glass-door cooler with a panel on the roof. `og` = the OG's
    old one, covered in bird stickers (why its guests say they've "gone birding")."""
    mb = C.MB("Fridge")
    shell = C.mat_basic("Shell", "#e9e1cd", rough=0.45, vcol=True, noise=0.08, noise_scale=6, coat=0.25)
    dark = C.mat_basic("Inside", "#31424a", rough=0.7, vcol=True)
    lit = C.mat_basic("Lit", "#a9d3d8", rough=0.6, vcol=True)
    brass = C.mat_basic("Brass", "#c79a45", rough=0.35, metal=0.5, vcol=True)
    wood = C.mat_basic("Oak", "#9a6b3e", rough=0.7, vcol=True, noise=0.25, noise_scale=8)
    pv = C.mat_basic("Cells", "#1d3d78", rough=0.22, vcol=True, coat=0.7)
    w, d, h = 0.86, 0.34, 1.62
    for sx in (-1, 1):      # sits on two oak blocks
        mb.box((sx * 0.28, 0, 0.05), (0.18, d, 0.1), wood)
    z0 = 0.1
    mb.box((0, d * 0.42, z0 + h / 2), (w, 0.05, h), shell)
    mb.box((0, d * 0.34, z0 + h / 2), (w - 0.1, 0.02, h - 0.16), lit)
    for sx in (-1, 1):
        mb.box((sx * (w / 2 - 0.03), 0, z0 + h / 2), (0.06, d, h), shell)
    mb.box((0, 0, z0 + 0.09), (w, d, 0.18), shell)
    mb.box((0, 0, z0 + h - 0.09), (w, d, 0.18), shell)
    if og:
        f = -d / 2 - 0.03
        mb.box((0, -d / 2 - 0.01, z0 + h - 0.13), (w - 0.02, 0.02, 0.26), C.mat_basic("Sign", "#3f7f86", rough=0.5, vcol=True))
        bird(mb, -0.26, f, z0 + h - 0.15, 0.19, "#d23a2c", "#8e1f1c")
        bird(mb, 0.0, f, z0 + h - 0.15, 0.19, "#f2c230", "#4a4438", tilt=0.12)
        bird(mb, 0.26, f, z0 + h - 0.15, 0.19, "#4d8fd6", "#27549c", flip=True)
        bird(mb, -0.14, f - 0.01, z0 + 0.27, 0.36, "#3c86d8", "#1f4c96", tilt=0.1)
        bird(mb, 0.22, f - 0.01, z0 + 0.11, 0.25, "#ee7b2e", "#7a4426", flip=True, tilt=-0.1)
        bird(mb, 0.23, f - 0.05, z0 + 0.98, 0.24, "#d23a2c", "#8e1f1c", flip=True, tilt=0.15)
    else:
        mb.box((0, -d / 2 - 0.006, z0 + h - 0.09), (w * 0.62, 0.012, 0.1), brass)
    for i in range(4):      # vent slots
        mb.box((-0.18 + i * 0.12, -d / 2 - 0.006, z0 + 0.09), (0.07, 0.01, 0.035), dark)
    for s in range(SHELVES):
        mb.box((0, 0.0, shelf_z(s) - 0.008), (w - 0.12, d - 0.08, 0.016), C.mat_basic("Rack", "#b9c2c4", rough=0.4, metal=0.4, vcol=True))
    for sx in (-1, 1):      # the door frame + handle; glass is left clear so the beer reads
        mb.box((sx * (w / 2 - 0.035), -d / 2 - 0.012, z0 + h / 2), (0.05, 0.024, h - 0.36), wood)
    mb.box((w / 2 - 0.13, -d / 2 - 0.05, z0 + h / 2), (0.025, 0.03, 0.42), brass)
    # solar panel, tipped to the south on a little stand
    R = Matrix.Rotation(math.radians(24), 3, "X")
    c = V((0, 0.02, z0 + h + 0.24))

    def panel(center, size, mat, col=(1, 1, 1)):
        pts = []
        for z in (-0.5, 0.5):
            for x, y in ((-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)):
                pts.append(c + R @ (V(center) + V((x * size[0], y * size[1], z * size[2]))))
        mb.add(pts, [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], mat, col, False)

    for sx in (-1, 1):
        mb.tube([V((sx * 0.3, 0.06, z0 + h - 0.02)), c + V((sx * 0.3, 0.06, 0.0))], [0.022, 0.022], brass, sides=6)
    panel((0, 0, 0), (1.14, 0.56, 0.05), C.mat_basic("Frame", "#d9dcdc", rough=0.35, metal=0.4, vcol=True))
    for ix in range(4):
        for iy in range(2):
            panel((-0.405 + ix * 0.27, -0.125 + iy * 0.25, 0.03), (0.25, 0.23, 0.012), pv, (1, 1, 1) if (ix + iy) % 2 else (1.25, 1.2, 1.15))
    # the honesty jar on a stump of its own
    mb.tube([V((0.66, -0.1, 0)), V((0.66, -0.1, 0.36))], [0.17, 0.14], C.mat_basic("Bark", "#6b4a30", rough=0.9, vcol=True, noise=0.3), sides=12)
    mb.tube([V((0.66, -0.1, 0.36)), V((0.66, -0.1, 0.375))], [0.14, 0.135], C.mat_basic("Cut", "#d3a566", rough=0.7, vcol=True), sides=12)
    mb.tube([V((0.66, -0.1, 0.375)), V((0.66, -0.1, 0.6))], [0.085, 0.085], C.mat_basic("Jar", "#bcd9d2", rough=0.12, vcol=True, coat=0.6), sides=12)
    mb.tube([V((0.66, -0.1, 0.38)), V((0.66, -0.1, 0.47))], [0.088, 0.088], C.mat_basic("Bills", "#6f9a5a", rough=0.8, vcol=True), sides=12)
    mb.tube([V((0.66, -0.1, 0.6)), V((0.66, -0.1, 0.645))], [0.09, 0.09], brass, sides=12)
    return mb


def trash(full):
    mb = C.MB("Trash")
    green = C.mat_basic("Barrel", "#3f7350", rough=0.5, vcol=True, noise=0.12, noise_scale=7, coat=0.2)
    rim = C.mat_basic("Rim", "#a8b0ac", rough=0.35, metal=0.5, vcol=True)
    mb.tube([V((0, 0, 0)), V((0, 0, 0.3)), V((0, 0, 0.8))], [0.21, 0.235, 0.25], green, sides=18, cap=False)
    for z, r in ((0.03, 0.222), (0.3, 0.245), (0.56, 0.252), (0.8, 0.262)):
        mb.tube([V((0, 0, z - 0.018)), V((0, 0, z + 0.018))], [r, r], rim, sides=18, cap=False)
    mb.tube([V((0, 0, 0.6)), V((0, 0, 0.62))], [0.235, 0.235], C.mat_basic("Hollow", "#1d2420", rough=0.9, vcol=True), sides=18)
    if full:
        rng = C.rng_for("trash", 2)
        m = C.mat_basic("CanPaint", "#ffffff", rough=0.35, vcol=True, coat=0.4)
        for i in range(17):
            a, r = i * 2.4, 0.19 * math.sqrt(i / 16.0)
            p = V((math.cos(a) * r, math.sin(a) * r, 0.98 - r * 0.9))
            q = V((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.3, 0.6))).normalized() * 0.09
            mb.tube([p - q, p + q], [0.055, 0.055], m, C.srgb(CANS[i % len(CANS)]), sides=9)
    return mb


def litter(bottle):
    mb = C.MB("Litter")
    if bottle:
        g = C.mat_basic("Amber", "#8a4a1c", rough=0.15, vcol=True, coat=0.6)
        mb.tube([V((-0.17, 0, 0.055)), V((0.04, 0.02, 0.055)), V((0.1, 0.025, 0.05)), V((0.2, 0.03, 0.045))], [0.055, 0.055, 0.025, 0.022], g, sides=10)
        mb.tube([V((-0.12, 0.004, 0.055)), V((0.0, 0.016, 0.055))], [0.058, 0.058], C.mat_basic("Label", "#efe0bd", rough=0.7, vcol=True), sides=10)
    else:
        m = C.mat_basic("CanPaint", "#ffffff", rough=0.35, vcol=True, coat=0.4)
        mb.tube([V((-0.1, -0.02, 0.055)), V((0.0, 0, 0.048)), V((0.1, 0.03, 0.055))], [0.055, 0.044, 0.055], m, C.srgb("#c8452e"), sides=10)
        mb.tube([V((0.1, 0.03, 0.055)), V((0.112, 0.034, 0.055))], [0.047, 0.044], C.mat_basic("Tin", "#cfd4d8", rough=0.3, metal=0.6, vcol=True), sides=10)
    return mb


# ── once it's legal ──────────────────────────────────────────────────────────
def solar_array():
    """A big panel on a post: enough sun for taps and lights."""
    mb = C.MB("Array")
    steel = C.mat_basic("Post", "#8f979a", rough=0.4, metal=0.5, vcol=True)
    pv = C.mat_basic("Cells", "#1d3d78", rough=0.22, vcol=True, coat=0.7)
    frame = C.mat_basic("Frame", "#d9dcdc", rough=0.35, metal=0.4, vcol=True)
    mb.tube([V((0, 0, -0.02)), V((0, 0, 0.1))], [0.2, 0.17], C.mat_basic("Footing", "#9b978c", rough=0.9, vcol=True, noise=0.2), sides=14)
    mb.tube([V((0, 0, 0.1)), V((0, 0, 2.35))], [0.05, 0.045], steel, sides=10)
    R = Matrix.Rotation(math.radians(38), 3, "X")
    c = V((0, -0.05, 2.45))

    def panel(center, size, mat, col=(1, 1, 1)):
        pts = [c + R @ (V(center) + V((x * size[0], y * size[1], z * size[2]))) for z in (-0.5, 0.5)
               for x, y in ((-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5))]
        mb.add(pts, [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], mat, col, False)

    panel((0, 0, 0), (2.0, 1.16, 0.06), frame)
    for ix in range(6):
        for iy in range(3):
            panel((-0.8 + ix * 0.32, -0.36 + iy * 0.36, 0.036), (0.295, 0.335, 0.014), pv, (1, 1, 1) if (ix + iy) % 2 else (1.25, 1.2, 1.15))
    return mb


def tap_bar():
    """An oak slab on two barrels with a brass tap tower, seen from the guests' side."""
    mb = C.MB("Bar")
    stave = C.mat_basic("Stave", "#8f5c33", rough=0.6, vcol=True, noise=0.3, noise_scale=9)
    hoop = C.mat_basic("Hoop", "#55595b", rough=0.4, metal=0.5, vcol=True)
    slab = C.mat_basic("Slab", "#c08a4e", rough=0.45, vcol=True, noise=0.3, noise_scale=5, coat=0.3)
    brass = C.mat_basic("Brass", "#c79a45", rough=0.3, metal=0.5, vcol=True)
    paint = C.mat_basic("Handle", "#ffffff", rough=0.4, vcol=True, coat=0.4)
    for sx in (-1, 1):
        x = sx * 0.56
        mb.tube([V((x, 0, 0)), V((x, 0, 0.2)), V((x, 0, 0.42)), V((x, 0, 0.64)), V((x, 0, 0.84))], [0.2, 0.245, 0.26, 0.245, 0.2], stave, sides=18)
        for z, r in ((0.05, 0.215), (0.24, 0.255), (0.6, 0.255), (0.79, 0.215)):
            mb.tube([V((x, 0, z - 0.025)), V((x, 0, z + 0.025))], [r, r], hoop, sides=18, cap=False)
    mb.box((0, 0, 0.89), (1.7, 0.46, 0.09), slab)
    mb.box((0, 0.1, 0.3), (0.62, 0.05, 0.5), stave)
    for sx in (-1, 1):
        mb.tube([V((sx * 0.3, 0.02, 0.93)), V((sx * 0.3, 0.02, 1.2))], [0.035, 0.035], brass, sides=10)
    mb.tube([V((-0.4, 0.02, 1.22)), V((0.4, 0.02, 1.22))], [0.055, 0.055], brass, sides=12)
    for i, col in enumerate(("#c8452e", "#e0a030", "#2f7d8c")):
        x = -0.24 + i * 0.24
        mb.tube([V((x, -0.02, 1.22)), V((x, -0.12, 1.2)), V((x, -0.13, 1.12))], [0.02, 0.02, 0.016], brass, sides=8)
        mb.tube([V((x, -0.05, 1.24)), V((x, -0.06, 1.33)), V((x, -0.07, 1.5))], [0.018, 0.034, 0.045], paint, C.srgb(col), sides=10)
    glass = C.mat_basic("Beer", "#e2a02c", rough=0.15, vcol=True, coat=0.6)
    foam = C.mat_basic("Foam", "#fff6e0", rough=0.8, vcol=True)
    for x, y in ((-0.62, -0.08), (0.6, -0.1), (0.72, 0.04)):
        mb.tube([V((x, y, 0.935)), V((x, y, 1.09))], [0.042, 0.054], glass, sides=12)
        mb.tube([V((x, y, 1.09)), V((x, y, 1.125))], [0.056, 0.05], foam, sides=12)
    return mb


def table():
    """A barrel with a round oak top."""
    mb = C.MB("Table")
    stave = C.mat_basic("Stave", "#8f5c33", rough=0.6, vcol=True, noise=0.3, noise_scale=9)
    hoop = C.mat_basic("Hoop", "#55595b", rough=0.4, metal=0.5, vcol=True)
    slab = C.mat_basic("Slab", "#c08a4e", rough=0.45, vcol=True, noise=0.3, noise_scale=5, coat=0.3)
    mb.tube([V((0, 0, 0)), V((0, 0, 0.18)), V((0, 0, 0.36)), V((0, 0, 0.54)), V((0, 0, 0.7))], [0.17, 0.21, 0.225, 0.21, 0.17], stave, sides=18)
    for z, r in ((0.05, 0.185), (0.22, 0.222), (0.5, 0.222), (0.66, 0.185)):
        mb.tube([V((0, 0, z - 0.022)), V((0, 0, z + 0.022))], [r, r], hoop, sides=18, cap=False)
    mb.tube([V((0, 0, 0.7)), V((0, 0, 0.77))], [0.37, 0.37], slab, sides=26)
    can(mb, -0.12, -0.06, 0.77, "#c8452e", 0.045, 0.14)
    can(mb, 0.13, 0.05, 0.77, "#efe6cf", 0.045, 0.14)
    return mb


def permit_sign():
    """The ranger's sign: a post, a green board, a little brass badge."""
    mb = C.MB("Sign")
    wood = C.mat_basic("Oak", "#8a5f37", rough=0.75, vcol=True, noise=0.25, noise_scale=8)
    green = C.mat_basic("Board", "#3c6b48", rough=0.55, vcol=True, coat=0.2)
    cream = C.mat_basic("Cream", "#f1e6c8", rough=0.6, vcol=True)
    brass = C.mat_basic("Brass", "#d3a544", rough=0.3, metal=0.4, vcol=True)
    mb.box((0, 0, 0.5), (0.09, 0.09, 1.0), wood)
    mb.box((0, -0.06, 0.86), (0.62, 0.04, 0.44), cream)
    mb.box((0, -0.085, 0.86), (0.56, 0.03, 0.38), green)
    mb.box((0, -0.05, 1.12), (0.7, 0.14, 0.05), wood)
    # a pint: cream mug with a brass fill
    mb.box((-0.13, -0.105, 0.85), (0.14, 0.012, 0.2), brass)
    mb.box((-0.13, -0.108, 0.965), (0.17, 0.014, 0.05), cream)
    mb.box((-0.045, -0.105, 0.86), (0.025, 0.012, 0.11), cream)
    # the badge: a five-point star
    pts = []
    for i in range(10):
        a, r = math.pi / 2 + i * math.pi / 5, 0.105 if i % 2 == 0 else 0.045
        pts.append(V((0.14 + r * math.cos(a), -0.106, 0.86 + r * math.sin(a))))
    mb.add([V((0.14, -0.106, 0.86))] + pts[::-1], [(0, i + 1, (i + 1) % 10 + 1) for i in range(10)], brass, (1.15, 1.1, 1), False)
    return mb


LIGHTS_Z = 2.35


def string_lights():
    """A long swag of warm bulbs between two slim posts."""
    mb = C.MB("Lights")
    wood = C.mat_basic("Oak", "#7a5230", rough=0.8, vcol=True, noise=0.25, noise_scale=8)
    wire = C.mat_basic("Wire", "#26221d", rough=0.7, vcol=True)
    bulb = C.mat_basic("Bulb", "#ffd98a", rough=0.3, vcol=True)
    bsdf = [n for n in bulb.node_tree.nodes if n.type == "BSDF_PRINCIPLED"][0]
    bsdf.inputs["Emission Color"].default_value = (1.0, 0.62, 0.2, 1.0)
    bsdf.inputs["Emission Strength"].default_value = 1.6
    posts = (-2.2, 2.2)
    for x in posts:
        mb.tube([V((x, 0, -0.02)), V((x, 0, LIGHTS_Z + 0.06))], [0.045, 0.035], wood, sides=9)
    for a, b in zip(posts, posts[1:]):
        def at(t):
            return V((a + (b - a) * t, -0.02, LIGHTS_Z - 0.5 * 4 * t * (1 - t)))
        mb.tube([at(i / 30) for i in range(31)], [0.011] * 31, wire, sides=5)
        for i in range(1, 15):
            p = at(i / 15)
            mb.tube([p, p - V((0, 0, 0.055))], [0.02, 0.022], wire, sides=7)
            mb.ellipsoid(p - V((0, 0, 0.1)), (0.05, 0.05, 0.06), bulb, (1, 1, 1))
    return mb


def stone_floor():
    """Flagstones for the middle of the clearing, thinning out at the edge."""
    mb = C.MB("Floor")
    stone = C.mat_basic("Flag", "#a39c8c", rough=0.85, vcol=True, noise=0.22, noise_scale=5, bump=0.35, bump_scale=9)
    rng = C.rng_for("flagstones", 3)
    rx, ry, step = 1.95, 1.62, 0.44
    for iy in range(-4, 5):
        for ix in range(-5, 6):
            cx = (ix + (0.5 if iy % 2 else 0.0)) * step
            cy = iy * step * 0.88
            d = math.hypot(cx / rx, cy / ry)
            if d > 1.0 or (d > 0.86 and rng.random() < 0.3):
                continue
            n = rng.choice((5, 6, 6, 7))
            turn = rng.uniform(0, math.tau)
            top, low = [], []
            for i in range(n):
                a = turn + math.tau * i / n
                r = step * 0.53 * rng.uniform(0.86, 1.03)
                x, y = cx + math.cos(a) * r, cy + math.sin(a) * r * 0.9
                low.append(V((x, y, 0.0)))
                top.append(V((cx + (x - cx) * 0.93, cy + (y - cy) * 0.93, 0.035)))
            k = rng.uniform(0.78, 1.14)
            col = (k * rng.uniform(0.97, 1.06), k, k * rng.uniform(0.92, 1.05))
            faces = [tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
            mb.add(low + top, faces, stone, col, False)
    return mb


PROP_JOBS = {
    "fridge_empty": (lambda: fridge(), (-0.8, -0.5, 1.7, 1.3)),
    "fridge_og_empty": (lambda: fridge(True), (-0.8, -0.5, 1.7, 1.3)),
    "trash_can": (lambda: trash(False), (-0.4, -0.35, 0.9, 0.7)),
    "trash_can_full": (lambda: trash(True), (-0.4, -0.35, 0.9, 0.7)),
    "empty_can": (lambda: litter(False), (-0.25, -0.15, 0.3, 0.2)),
    "empty_bottle": (lambda: litter(True), (-0.3, -0.15, 0.35, 0.2)),
    "solar_array": (solar_array, (-1.1, -0.7, 2.4, 1.6)),
    "tap_bar": (tap_bar, (-1.0, -0.4, 1.6, 0.9)),
    "table": (table, (-0.5, -0.4, 1.0, 0.8)),
    "permit_sign": (permit_sign, (-0.4, -0.2, 0.9, 0.6)),
    "string_lights": (string_lights, (-2.4, -0.2, 3.5, 0.9)),
    "stone_floor": (stone_floor, (-2.15, -1.8, 2.25, 1.85)),
}


def prop(name):
    C.reset()
    C.set_samples(64)
    build, rect = PROP_JOBS[name]
    build().build()
    C.shadow_plane(*rect)
    w, h, a = C.frame(shadow_rect=rect, margin_px=6)
    C.render(os.path.join(PROPS, name + ".png"))
    meta(PROPS, "taproom_meta.json", name, {"w": w, "h": h, "anchor": [round(a[0], 2), round(a[1], 2)]})


def meta(folder, fname, key, val):
    """Several copies of this script can run side by side: lock, merge, write."""
    path = os.path.join(folder, fname)
    lock = open(os.path.join(HERE, "." + fname + ".lock"), "w")
    try:
        import fcntl
        fcntl.flock(lock, fcntl.LOCK_EX)
    except ImportError:
        pass
    d = {}
    if os.path.exists(path):
        with open(path) as f:
            d = json.load(f)
    d[key] = val
    with open(path, "w", newline="\n") as f:
        json.dump(d, f, indent=1)
    lock.close()


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    only = set(argv[argv.index("--only") + 1].split(",")) if "--only" in argv else None
    os.makedirs(PROPS, exist_ok=True)
    for kind in ("willow", "pine"):
        for n in range(VARIANTS):
            if only is None or "%s_%d" % (kind, n) in only:
                tree(kind, n)
    for name in PROP_JOBS:
        if only is None or name in only:
            prop(name)
    for name, og in (("fridge_beer", False), ("fridge_og_beer", True)):
        if only is None or name in only:
            fridge_beer(og)


if __name__ == "__main__":
    main()
