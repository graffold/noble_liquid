"""The cave's ground, seen from straight above: 4 × 4 square tiles that repeat
without a seam (512 px, drawn at half size on the game's 64 px squares).

  rock_soft / rock_medium / rock_hard / rock_solid / rock_tough
        the five kinds of rock, light → dark = easy → impossible to dig
        (tough = the veined rock that needs a Steel Pickaxe)
  rubble        a cave-in, still to clear
  floor         dug-out floor          floor_worn    floor under a pipe run
  floor_cavern  a yeast cavern: soft green mats
  bed_dry       a stream bed with no water in it
  mud_wet / mud_dry   a mud seam in a rainy spring / the rest of the year
  hill_top      mossy rock, for the top of the cave hill outside
  water         the still surface; cave_ground.gdshader makes it move

Each tile is a height map that wraps round at the edges (numpy), turned into a
mesh and lit by Cycles with the same top-left sun as the cave's pipes and vents.

Run:  python tools/blender/build_cave_ground.py [outdir] [only=name,name]   (bpy + numpy + scipy)
Default outdir: assets/cave/ground
"""
from __future__ import annotations

import math
import os
import sys

import bpy
import numpy as np
from mathutils import Vector
from scipy.spatial import cKDTree

N = 512            # height map samples across the tile
CELLS = 4.0        # squares across the tile
MARGIN = 48        # extra samples round it, so shadows at the edge wrap too
SAMPLES = 40
SUN_DIR = Vector((0.55, -0.6, -1.0)).normalized()

AX = np.arange(N) / N
U, V = np.meshgrid(AX, AX)        # 0..1, wraps


def lin(c):
    c = np.asarray(c, dtype=np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def noise(seed, lo, hi, power=1.0):
    """Smooth noise that wraps: random waves between lo and hi per tile. 0..1."""
    rng = np.random.default_rng(seed)
    f = np.fft.fftfreq(N, 1 / N)
    r = np.hypot(*np.meshgrid(f, f))
    amp = np.where((r >= lo) & (r <= hi), 1.0 / np.maximum(r, 1) ** power, 0.0)
    h = np.fft.ifft2(np.fft.fft2(rng.standard_normal((N, N))) * amp).real
    h = h / (h.std() * 2.2)
    return np.clip(h * 0.5 + 0.5, 0, 1)


def cells(seed, count, warp=0.02, stretch=1.0):
    """Broken stone: which stone each sample is in, how far it is from the crack
    beside it, and its offset from the stone's middle. Wraps round."""
    rng = np.random.default_rng(seed)
    pts = rng.random((count, 2))
    for _ in range(3):      # push the middles apart, so no slivers
        d, i = cKDTree(pts, boxsize=1.0).query(pts, k=2)
        off = (pts - pts[i[:, 1]] + 0.5) % 1.0 - 0.5
        pts = (pts + off * 0.18) % 1.0
    u = (U + (noise(seed + 1, 2, 14) - 0.5) * warp * 2) % 1.0
    v = (V + (noise(seed + 2, 2, 14) - 0.5) * warp * 2) % 1.0
    q = np.stack([u.ravel(), v.ravel()], 1) % 1.0
    d, i = cKDTree(pts, boxsize=1.0).query(q, k=2)
    a, b = pts[i[:, 0]], pts[i[:, 1]]
    ab = (b - a + 0.5) % 1.0 - 0.5
    qa = (q - a + 0.5) % 1.0 - 0.5
    edge = np.linalg.norm(ab, axis=1) / 2 - (qa * ab).sum(1) / np.linalg.norm(ab, axis=1)
    return i[:, 0].reshape(N, N), edge.reshape(N, N) * CELLS, qa.reshape(N, N, 2) * CELLS


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def stones(seed, count, tall, bevel, tilt=0.25, warp=0.02):
    """Height of a bed of stones: each a little higher or lower, leaning its own
    way, with rounded edges. Returns height, stone id and distance to the crack."""
    idx, e, q = cells(seed, count, warp)
    rng = np.random.default_rng(seed + 9)
    base = rng.random(count)[idx]
    lean = (rng.random((count, 2)) - 0.5)[idx]
    h = tall * (0.55 + 0.45 * base) * ss(0, bevel, e) + tilt * (q * lean).sum(2) * ss(0, bevel, e)
    return h, idx, e


def pebbles(seed, count, rmin, rmax):
    """Loose round stones lying on the ground: height and which stone (-1 = none)."""
    rng = np.random.default_rng(seed)
    h = np.zeros((N, N))
    who = np.full((N, N), -1)
    for k in range(count):
        cx, cy = rng.random(2)
        r = rng.uniform(rmin, rmax) / CELLS
        a = rng.uniform(0, math.pi)
        sq = rng.uniform(0.65, 1.0)
        dx = (U - cx + 0.5) % 1.0 - 0.5
        dy = (V - cy + 0.5) % 1.0 - 0.5
        x, y = dx * math.cos(a) + dy * math.sin(a), (dy * math.cos(a) - dx * math.sin(a)) / sq
        d = np.sqrt(x * x + y * y) / r
        p = np.sqrt(np.clip(1 - d * d, 0, 1)) * r * CELLS * 0.8
        who = np.where(p > h, k, who)
        h = np.maximum(h, p)
    return h, who


def paint(base, *layers):
    """Flat colour + (mask, colour) layers, as a linear RGB image."""
    c = np.broadcast_to(lin(base), (N, N, 3)).copy()
    for m, col in layers:
        m = np.clip(m, 0, 1)[..., None]
        c = c * (1 - m) + lin(col) * m
    return c


def per_stone(idx, seed, amount):
    n = int(idx.max()) + 1
    return (1 + (np.random.default_rng(seed).random(n + 1)[idx] - 0.5) * 2 * amount)[..., None]


# ─── the tiles: each gives height (in squares), colour, roughness ─────────────
def rock(seed, base, dark, light, big=26, small=120, tall=0.24, crack=0.05):
    h1, i1, e1 = stones(seed, big, tall, 0.16, 0.34, 0.03)
    h2, i2, e2 = stones(seed + 50, small, 0.07, 0.07, 0.22, 0.02)
    n = noise(seed + 70, 3, 40, 1.1)
    h = h1 + h2 * ss(0.0, 0.2, e1) + n * 0.05
    c = paint(base, (ss(0.55, 0.95, n) * 0.55, light), (ss(0.45, 0.05, n) * 0.5, dark),
              (ss(crack, 0.0, e1) * 0.85, dark))
    return h, c * per_stone(i1, seed + 3, 0.16) * per_stone(i2, seed + 4, 0.09), 0.72


def t_rock_soft():
    h, c, r = rock(11, (0.60, 0.53, 0.44), (0.40, 0.33, 0.27), (0.74, 0.67, 0.56), tall=0.20)
    return h, c, r


def t_rock_medium():
    return rock(21, (0.43, 0.39, 0.36), (0.26, 0.22, 0.21), (0.55, 0.51, 0.47))


def t_rock_hard():
    return rock(31, (0.27, 0.27, 0.30), (0.13, 0.13, 0.16), (0.38, 0.39, 0.43), big=20, tall=0.30)


def t_rock_solid():
    h, c, r = rock(41, (0.115, 0.11, 0.13), (0.05, 0.05, 0.065), (0.17, 0.17, 0.20), big=13, small=60, tall=0.34)
    return h, c, 0.6


def t_rock_tough():
    h, c, r = rock(51, (0.21, 0.21, 0.25), (0.10, 0.10, 0.13), (0.29, 0.30, 0.35), big=18, tall=0.26)
    _, e1, _ = cells(58, 11, 0.05)          # quartz filling long, jagged cracks
    _, e2, _ = cells(59, 40, 0.03)
    vein = np.maximum(ss(0.060, 0.030, e1 + noise(56, 4, 30, 0.8) * 0.045) * ss(0.25, 0.45, noise(57, 1, 6)),
                      ss(0.030, 0.012, e2) * ss(0.55, 0.7, noise(55, 1, 6)) * 0.8)
    m = vein[..., None]
    c = c * (1 - m) + lin((0.60, 0.72, 0.86)) * m
    return h + vein * 0.05, c, 0.72 - vein * 0.5


def t_rubble():
    h1, w1 = pebbles(61, 210, 0.12, 0.34)
    h2, w2 = pebbles(62, 700, 0.04, 0.10)
    n = noise(63, 3, 40, 1.0)
    top = h2 > h1
    h = np.maximum(h1, h2) + n * 0.05
    c = paint((0.30, 0.21, 0.17), (ss(0.5, 0.9, n) * 0.5, (0.42, 0.31, 0.24)))
    st = paint((0.47, 0.36, 0.29), (ss(0.4, 0.8, n) * 0.5, (0.36, 0.26, 0.21)))
    on = (np.maximum(h1, h2) > 0.02)[..., None]
    k = np.where(top, w2, w1) + 1
    return h, np.where(on, st * per_stone(k, 64, 0.32), c), 0.85


def floor_like(seed, base, dark, light, bumps=0.05, peb=70, pcol=(0.42, 0.38, 0.35)):
    n = noise(seed, 1, 10, 1.2)
    f = noise(seed + 1, 12, 90, 0.7)
    ph, who = pebbles(seed + 2, peb, 0.025, 0.075)
    h = n * bumps * 2.2 + f * bumps * 0.35 + ph * 0.7
    c = paint(base, (ss(0.55, 1.0, n) * 0.55, light), (ss(0.45, 0.0, n) * 0.6, dark), (ss(0.75, 1.0, f) * 0.2, light))
    on = (ph > 0.004)[..., None]
    return h, np.where(on, lin(pcol) * per_stone(who + 1, seed + 3, 0.35), c), 0.9


def t_floor():
    return floor_like(71, (0.335, 0.285, 0.245), (0.255, 0.215, 0.19), (0.41, 0.35, 0.30))


def t_floor_worn():
    return floor_like(81, (0.50, 0.42, 0.31), (0.41, 0.34, 0.25), (0.58, 0.50, 0.38), 0.03, 24, (0.55, 0.49, 0.40))


def t_floor_cavern():
    h, c, r = floor_like(91, (0.25, 0.30, 0.26), (0.18, 0.23, 0.21), (0.31, 0.37, 0.31), 0.05, 40, (0.40, 0.44, 0.38))
    n = noise(94, 1, 9, 1.0)
    f = noise(95, 20, 70, 0.4)
    mat = ss(0.40, 0.58, n + (f - 0.5) * 0.12)        # velvety mats of growth
    m = mat[..., None]
    g = paint((0.24, 0.41, 0.33), (ss(0.45, 0.9, f) * 0.5, (0.33, 0.50, 0.38)), (ss(0.75, 1.0, n) * 0.4, (0.42, 0.54, 0.38)))
    return h * (1 - mat * 0.6) + mat * (0.05 + f * 0.05), c * (1 - m) + g * m, 0.95


def t_bed_dry():
    h1, w1 = pebbles(101, 420, 0.05, 0.15)
    n = noise(103, 2, 30, 1.0)
    c = paint((0.42, 0.42, 0.40), (ss(0.5, 0.9, n) * 0.5, (0.52, 0.51, 0.47)))
    on = (h1 > 0.01)[..., None]
    return h1 + n * 0.05, np.where(on, lin((0.56, 0.58, 0.58)) * per_stone(w1 + 1, 104, 0.35), c), 0.8


def t_mud_wet():
    n = noise(111, 1, 9, 1.0)
    r = np.abs(noise(112, 2, 12, 0.8) - 0.5) * 2
    c = paint((0.36, 0.25, 0.16), (ss(0.5, 0.95, n) * 0.6, (0.46, 0.33, 0.21)), (ss(0.45, 0.1, n) * 0.6, (0.25, 0.17, 0.11)))
    return n * 0.16 + r * 0.05, c, 0.28


def t_mud_dry():
    h, i, e = stones(121, 190, 0.05, 0.05, 0.10, 0.012)
    n = noise(122, 2, 40, 1.0)
    c = paint((0.50, 0.38, 0.27), (ss(0.5, 0.95, n) * 0.5, (0.59, 0.47, 0.34)), (ss(0.035, 0.0, e) * 0.9, (0.22, 0.15, 0.10)))
    return h + n * 0.02, c * per_stone(i, 123, 0.10), 0.92


def t_hill_top():
    h, c, r = rock(141, (0.45, 0.42, 0.38), (0.29, 0.26, 0.23), (0.57, 0.54, 0.49), big=14, small=80, tall=0.26)
    n = noise(142, 1, 9, 1.0)
    f = noise(143, 24, 100, 0.3)
    m = ss(0.34, 0.50, n + (f - 0.5) * 0.2)[..., None]
    g = paint((0.33, 0.41, 0.22), (ss(0.45, 0.9, f) * 0.7, (0.45, 0.53, 0.28)), (ss(0.5, 0.1, f) * 0.5, (0.22, 0.29, 0.15)),
              (ss(0.7, 1.0, n) * 0.4, (0.40, 0.43, 0.22)))
    return h * (1 - m[..., 0] * 0.55) + m[..., 0] * (0.08 + f * 0.07), c * (1 - m) + g * m, 0.95


def t_water():
    n = noise(131, 1, 6, 1.0)
    c = paint((0.10, 0.27, 0.40), (ss(0.5, 1.0, n) * 0.6, (0.16, 0.38, 0.50)), (ss(0.5, 0.0, n) * 0.6, (0.06, 0.18, 0.30)))
    return n * 0.10 + noise(132, 4, 12, 0.8) * 0.02, c, 0.5


TILES = {k[2:]: f for k, f in list(globals().items()) if k.startswith("t_")}


def render(name, h, col, rough, out):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    import addon_utils
    addon_utils.enable("cycles", default_set=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 3
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGB"
    sc.render.resolution_x = sc.render.resolution_y = N
    w = bpy.data.worlds.new("W")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.56, 0.6, 1)
    w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6
    sc.world = w
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 2.9
    sun.data.angle = math.radians(14)
    sun.data.color = (1.0, 0.96, 0.9)
    sun.rotation_euler = SUN_DIR.to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = CELLS
    cam.location = (0, 0, 10)
    sc.collection.objects.link(cam)
    sc.camera = cam

    M = N + MARGIN * 2
    k = np.arange(-MARGIN, N + MARGIN)
    hh = h[np.ix_(k % N, k % N)]
    cc = col[np.ix_(k % N, k % N)]
    rr = np.broadcast_to(np.asarray(rough, dtype=np.float64), (N, N))[np.ix_(k % N, k % N)]
    xs = (k + 0.5) / N * CELLS - CELLS / 2
    X, Y = np.meshgrid(xs, -xs)      # image row 0 = top of the tile
    co = np.stack([X, Y, hh], -1).reshape(-1, 3).astype(np.float32)
    ii = np.arange(M * M).reshape(M, M)
    quads = np.stack([ii[1:, :-1], ii[1:, 1:], ii[:-1, 1:], ii[:-1, :-1]], -1).reshape(-1, 4)
    me = bpy.data.meshes.new(name)
    me.vertices.add(len(co))
    me.vertices.foreach_set("co", co.ravel())
    me.loops.add(quads.size)
    me.loops.foreach_set("vertex_index", quads.ravel().astype(np.int32))
    me.polygons.add(len(quads))
    me.polygons.foreach_set("loop_start", np.arange(0, quads.size, 4, dtype=np.int32))
    me.update(calc_edges=True)
    a = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    a.data.foreach_set("color", np.concatenate([cc, rr[..., None]], -1).reshape(-1).astype(np.float32))
    me.shade_smooth()
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    at = nt.nodes.new("ShaderNodeVertexColor")
    at.layer_name = "Col"
    nt.links.new(at.outputs["Color"], b.inputs["Base Color"])
    nt.links.new(at.outputs["Alpha"], b.inputs["Roughness"])
    b.inputs["Specular IOR Level"].default_value = 0.3
    me.materials.append(m)
    sc.collection.objects.link(bpy.data.objects.new(name, me))
    sc.render.filepath = os.path.join(out, name + ".png")
    bpy.ops.render.render(write_still=True)


def main():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    only = [x[5:].split(",") for x in a if x.startswith("only=")]
    rest = [x for x in a if not x.startswith("only=")]
    out = os.path.abspath(rest[0] if rest else os.path.join(os.path.dirname(__file__), "../../assets/cave/ground"))
    os.makedirs(out, exist_ok=True)
    for name, fn in TILES.items():
        if not only or name in only[0]:
            render(name, *fn(), out)
            print("rendered", name, flush=True)


if __name__ == "__main__":
    main()
