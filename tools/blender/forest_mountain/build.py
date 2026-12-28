"""Render the mountain range and the rock round the hidden still as one picture.

rock_map.png (written by tools/forest_rock_map.gd from the game's own collision code)
says where there is rock, trail and ravine. This raises the rock into crags, cuts the
trails into it, and shoots it through the same camera and sun as every other forest
sprite. Rock never leans out over a trail or past its own foot, so what you see is
what you bump into.

  python tools/blender/forest_mountain/build.py [--scale 1.5]
  blender -b --factory-startup -P tools/blender/forest_mountain/build.py -- [--scale 1.5]
needs numpy (Blender has it). Writes assets/forest/mountain/range.webp.
forest_mountains.gd draws it at AREA; keep the two the same. (The map reaches further
south than the picture, so the range runs off its bottom edge instead of ending there.)
"""
from __future__ import annotations

import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "hop_nursery"))

import bpy  # noqa: E402
import numpy as np  # noqa: E402
import common as C  # noqa: E402
from mathutils import Vector as V  # noqa: E402

OUT = os.path.abspath(os.path.join(HERE, "..", "..", "..", "assets", "forest", "mountain", "range.webp"))
AREA = (640, 4260, 1760, 1880)       # game px: left, top, width, height (forest_rock_map.gd)
STILL = (1650, 5250)
CELL = 4                             # game px per map pixel
UP = 2                               # mesh points per map pixel
M = 1.0 / C.GAME_PXM                 # game px -> metres
rng = np.random.default_rng(20261228)


def load_map():
    im = bpy.data.images.load(os.path.join(HERE, "rock_map.png"))
    im.colorspace_settings.name = "Non-Color"
    w, h = im.size
    a = np.empty(w * h * 4, dtype=np.float32)
    im.pixels.foreach_get(a)
    return a.reshape(h, w, 4)[::-1, :, :3] > 0.5     # row 0 = north


def distance(mask):
    """Distance (cells) from each True cell to the nearest False one, two-pass chamfer."""
    d = np.where(mask, 1e6, 0.0)
    h, w = d.shape
    r2 = math.sqrt(2.0)
    for flip in (False, True):
        if flip:
            d = d[::-1, ::-1]
        for y in range(h):
            if y:
                up = d[y - 1]
                best = up + 1.0
                best[1:] = np.minimum(best[1:], up[:-1] + r2)
                best[:-1] = np.minimum(best[:-1], up[1:] + r2)
                d[y] = np.minimum(d[y], best)
            i = np.arange(w)                       # running minimum along the row
            d[y] = np.minimum.accumulate(d[y] - i) + i
        if flip:
            d = d[::-1, ::-1]
    return d


def upsample(a, k):
    """Bilinear, k times finer."""
    h, w = a.shape
    ys = (np.arange(h * k) + 0.5) / k - 0.5
    xs = (np.arange(w * k) + 0.5) / k - 0.5
    y0 = np.clip(np.floor(ys).astype(int), 0, h - 2)
    x0 = np.clip(np.floor(xs).astype(int), 0, w - 2)
    fy = np.clip(ys - y0, 0, 1)[:, None]
    fx = np.clip(xs - x0, 0, 1)[None, :]
    return (a[y0][:, x0] * (1 - fy) * (1 - fx) + a[y0][:, x0 + 1] * (1 - fy) * fx
            + a[y0 + 1][:, x0] * fy * (1 - fx) + a[y0 + 1][:, x0 + 1] * fy * fx)


def value_noise(X, Y, size, seed):
    r = np.random.default_rng(seed)
    g = r.random((int(Y.max() / size) + 3, int(X.max() / size) + 3))
    x, y = X / size, Y / size
    x0, y0 = x.astype(int), y.astype(int)
    fx, fy = x - x0, y - y0
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    return (g[y0, x0] * (1 - fx) + g[y0, x0 + 1] * fx) * (1 - fy) + (g[y0 + 1, x0] * (1 - fx) + g[y0 + 1, x0 + 1] * fx) * fy


def fbm(X, Y, size, seed, octaves=4):
    out, amp, tot = 0.0, 1.0, 0.0
    for o in range(octaves):
        out = out + amp * value_noise(X, Y, size / 2 ** o, seed + o)
        tot += amp
        amp *= 0.5
    return out / tot


def facets(X, Y, size, seed):
    """Broken rock: each patch is its own tilted plane. Returns (height 0..1, crack 0..1)."""
    r = np.random.default_rng(seed)
    gh, gw = int(Y.max() / size) + 4, int(X.max() / size) + 4
    px, py = r.random((gh, gw)), r.random((gh, gw))
    base, tx, ty = r.random((gh, gw)), r.normal(0, 0.5, (gh, gw)), r.normal(0, 0.5, (gh, gw))
    x, y = X / size + 1, Y / size + 1
    x0, y0 = x.astype(int), y.astype(int)
    f1 = np.full(X.shape, 9.0)
    f2 = np.full(X.shape, 9.0)
    val = np.zeros(X.shape)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            cx, cy = x0 + dx, y0 + dy
            ox, oy = x - (cx + px[cy, cx]), y - (cy + py[cy, cx])
            d = np.sqrt(ox * ox + oy * oy)
            near = d < f1
            f2 = np.where(near, f1, np.minimum(f2, d))
            val = np.where(near, base[cy, cx] + ox * tx[cy, cx] + oy * ty[cy, cx], val)
            f1 = np.where(near, d, f1)
    return val, np.clip((f2 - f1) * 6.0, 0, 1)


def smooth(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mixc(a, b, k):
    return a * (1 - k[..., None]) + b * k[..., None]


def col(h):
    return np.array(C.srgb(h))


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    scale = float(argv[argv.index("--scale") + 1]) if "--scale" in argv else 1.5
    mp = load_map()
    rock, trail, ravine = mp[..., 0], mp[..., 1], mp[..., 2]
    path = trail | ravine
    d_rock = np.maximum(upsample(distance(rock), UP) * CELL - 3.0, 0.0)         # px into the rock
    d_path = upsample(distance(path), UP) * CELL
    d_any = upsample(distance(rock | path), UP) * CELL
    is_ravine = upsample(ravine.astype(float), UP)
    is_path = upsample(path.astype(float), UP)
    n_y, n_x = d_rock.shape
    step = CELL / UP
    X, Y = np.meshgrid((np.arange(n_x) + 0.5) * step, (np.arange(n_y) + 0.5) * step)

    # crags: steep at the foot, easing off toward the top; big blocks, then small ones
    big, big_c = facets(X + 40 * fbm(X, Y, 90, 5), Y + 40 * fbm(X, Y, 90, 6), 105, 11)
    mid, mid_c = facets(X + 14 * fbm(X, Y, 40, 7), Y + 14 * fbm(X, Y, 40, 8), 44, 12)
    lit, lit_c = facets(X, Y, 19, 13)
    rise = 150.0 * (1.0 - np.exp(-d_rock / 78.0))
    ledge = 26.0
    broken = rise + (big - 0.5) * 58 * smooth(d_rock, 6, 80) + (fbm(X, Y, 260, 21) - 0.5) * 70 * smooth(d_rock, 20, 120)
    stepped = (np.floor(broken / ledge) + smooth(broken / ledge % 1.0, 0.55, 1.0)) * ledge     # ledges
    H = 0.35 * broken + 0.65 * stepped + (mid - 0.5) * 17 * smooth(d_rock, 3, 30) + (lit - 0.5) * 6 * smooth(d_rock, 2, 14)
    H -= (1 - big_c) * 9 * smooth(d_rock, 10, 50) + (1 - mid_c) * 4 * smooth(d_rock, 5, 25)
    H = np.clip(H, 0.0, d_rock * 1.38)          # never leans over a trail or past its foot
    # trail floors: a little uneven, dished where people walk
    H = np.where(d_rock > 0, H, (fbm(X, Y, 30, 31) - 0.35) * 5.0 * smooth(d_path, 0, 16))
    H = np.maximum(H, 0.0) + 0.6

    # colour
    gx, gy = np.gradient(H, step, axis=1), np.gradient(H, step, axis=0)
    slope = np.sqrt(gx * gx + gy * gy)
    n1, n2 = fbm(X, Y, 180, 41), fbm(X, Y, 28, 42)
    c = mixc(np.ones(H.shape + (3,)) * col("#77705f"), col("#a39a86"), smooth(H, 20, 165))
    c = mixc(c, col("#8c7a62"), smooth(n1, 0.45, 0.7) * 0.7)
    c = mixc(c, col("#c0b7a2"), smooth(H, 120, 190) * (1 - smooth(slope, 0.4, 1.0)) * 0.6)
    c = c * (0.80 + 0.34 * (mid * 0.5 + big * 0.5))[..., None] * (0.72 + 0.28 * mid_c)[..., None]
    band = 0.5 + 0.5 * np.sin(H * 0.42 + n1 * 9)
    c = c * (0.93 + 0.12 * band * smooth(slope, 0.5, 1.2))[..., None]
    moss = (1 - smooth(slope, 0.35, 0.95)) * smooth(n1 * 0.6 + n2 * 0.4, 0.44, 0.60) * (1 - smooth(H, 60, 160) * 0.75) * smooth(d_rock, 2, 12)
    c = mixc(c, col("#5b7434") * (0.75 + 0.5 * n2)[..., None], moss * 0.9)
    dirt = mixc(np.ones(c.shape) * col("#5f4a32"), col("#80684a"), smooth(d_path, 10, 40) * (0.5 + n2 * 0.5))
    grit = mixc(np.ones(c.shape) * col("#6f6757"), col("#8f8672"), n2)
    dirt = mixc(dirt, grit, smooth(is_ravine, 0.3, 0.7))
    c = mixc(c, dirt, (d_rock <= 0).astype(float))
    c = np.clip(c, 0, 1)

    # mesh: only where there is mountain
    C.reset()
    C.set_samples(28)
    C.PXM = C.GAME_PXM * scale
    keep = d_any > 0
    ids = np.arange(n_y * n_x).reshape(n_y, n_x)
    q = keep[:-1, :-1] & keep[1:, :-1] & keep[:-1, 1:] & keep[1:, 1:]
    quads = np.stack([ids[1:, :-1][q], ids[1:, 1:][q], ids[:-1, 1:][q], ids[:-1, :-1][q]], axis=1)
    used = np.unique(quads)
    remap = np.full(n_y * n_x, -1)
    remap[used] = np.arange(len(used))
    quads = remap[quads]
    co = np.stack([X.ravel() * M, -Y.ravel() * M, H.ravel() * M], axis=1)[used].astype(np.float32)
    me = bpy.data.meshes.new("Range")
    me.vertices.add(len(co))
    me.vertices.foreach_set("co", co.ravel())
    me.loops.add(len(quads) * 4)
    me.loops.foreach_set("vertex_index", quads.ravel().astype(np.int32))
    me.polygons.add(len(quads))
    me.polygons.foreach_set("loop_start", (np.arange(len(quads)) * 4).astype(np.int32))
    me.update(calc_edges=True)
    at = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    rgba = np.ones((len(used), 4), dtype=np.float32)
    rgba[:, :3] = c.reshape(-1, 3)[used]
    fade = np.where(d_rock > 0, 1.0, smooth(d_any + (n2 - 0.5) * 26, 3, 26))     # trails run out into the forest floor
    rgba[:, 3] = fade.ravel()[used]
    at.data.foreach_set("color", rgba.ravel())
    mat = C.mat_basic("Rock", "#ffffff", rough=0.95, vcol=True, noise=0.26, noise_scale=6.0, bump=0.6, bump_scale=8.0, spec=0.2)
    nt = mat.node_tree
    a = next(n for n in nt.nodes if n.type == "ATTRIBUTE")
    nt.links.new(a.outputs["Alpha"], nt.nodes["Principled BSDF"].inputs["Alpha"])
    me.materials.append(mat)
    ob = bpy.data.objects.new("Range", me)
    bpy.context.scene.collection.objects.link(ob)
    ob.parent = C.root()

    # loose stones: along the foot, on the ledges, at the sides of the trails
    stone = C.mat_basic("Stone", "#8d8472", rough=0.95, vcol=True, noise=0.3, noise_scale=6.0, bump=0.6, bump_scale=9.0, spec=0.2)
    mb = C.MB("Stones")
    r = C.rng_for("stones")
    made = 0
    while made < 1500:
        ix, iy = r.randrange(n_x), r.randrange(n_y)
        if not keep[iy, ix]:
            continue
        d, p = d_rock[iy, ix], d_path[iy, ix]
        foot = 0 < d < 26
        edge = d <= 0 and 0 < p < 13
        gravel = d <= 0 and p >= 13 and is_ravine[iy, ix] > 0.5 and d_any[iy, ix] > 22 and r.random() < 0.6
        pebble = d <= 0 and p >= 13 and is_ravine[iy, ix] <= 0.5 and d_any[iy, ix] > 22 and r.random() < 0.35
        if d <= 0 and d_any[iy, ix] < 16:
            continue
        if not (foot or edge or gravel or pebble or (d > 26 and slope[iy, ix] < 0.45 and r.random() < 0.25)):
            continue
        s = (2.5 + 9.5 * r.random() ** 2.4) * (0.55 if edge or gravel else 0.3 if pebble else 1.0) * M
        k = 0.75 + 0.45 * r.random()
        verts0 = len(mb.verts)
        mb.ellipsoid((X[iy, ix] * M, -Y[iy, ix] * M, H[iy, ix] * M + s * 0.25), (s * (0.9 + 0.5 * r.random()), s, s * 0.75), stone, (k, k * 0.98, k * 0.93), segs=7, rings=5, smooth=False)
        for i in range(verts0, len(mb.verts)):
            v = mb.verts[i]
            mb.verts[i] = tuple(a + r.uniform(-0.14, 0.14) * s for a in v)
        made += 1
    mb.build()
    w, h = AREA[2] * M, AREA[3] * M
    C.shadow_plane(-1, -h - 1, w + 1, 1)
    C.frame(fixed=(0.0, w, -h, 0.0))
    sc = bpy.context.scene
    sc.render.image_settings.file_format = "WEBP"
    sc.render.image_settings.color_mode = "RGBA"
    sc.render.image_settings.quality = 88
    C.render(OUT)
    print("range", sc.render.resolution_x, sc.render.resolution_y)


main()
