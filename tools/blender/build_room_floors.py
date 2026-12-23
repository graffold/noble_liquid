"""Floor tiles for the QA lab, the malt house and the hop pelletizer.

Each floor is one seamless 400 x 400 px tile = 12 x 12 ft (the game draws it at half
scale, so 1 ft = 50/3 game px, like the brewery's 3-ft tiles). The pattern is drawn here
as a colour map and a height map (both repeat exactly), then rendered top-down in Cycles
with the house light (warm sun from the front-left, cool grey-blue world) so grout lines,
bevels and chips pick up real shading. Floors stay quiet on purpose: low contrast, so the
machines in the room stand out.

Run (Blender 4.x/5.x, or `pip install bpy`):
  blender -b --factory-startup -P tools/blender/build_room_floors.py -- [outdir] [names...]
  python tools/blender/build_room_floors.py [outdir] [names...]           (with bpy)
With no names it writes the floors the game uses (PICKS) and hop_medallion.png, the round
hop inlay for the pelletizer's open floor; "all" also writes the options not picked.
"""
from __future__ import annotations

import math
import os
import sys

import numpy as np

import bpy

def _args() -> list:
    if "--" in sys.argv:
        return sys.argv[sys.argv.index("--") + 1:]
    return sys.argv[1:]

ARGS = _args()
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.abspath(ARGS[0]) if ARGS else os.path.join(HERE, "..", "..", "assets", "floors")
ONLY = ARGS[1:]
os.makedirs(OUT, exist_ok=True)

FT = 12.0              # one tile covers 12 x 12 ft
PX = 400               # final size
N = 800                # maps are drawn at 2x, then the render is 400
SAMPLES = 32
rng = np.random.default_rng(7)

# ─── map helpers (all periodic over the 12 ft tile) ──────────────────────────
Y, X = np.mgrid[0:N, 0:N] / N * FT          # feet, y down


def rgb(*c):
    return np.array(c, dtype=np.float32)


def noise(scale_ft: float, seed: int) -> np.ndarray:
    """Smooth noise that repeats every 12 ft (band-limited random field via FFT)."""
    r = np.random.default_rng(seed)
    f = np.fft.fftfreq(N)[:, None] ** 2 + np.fft.fftfreq(N)[None, :] ** 2
    k = (N / FT) * scale_ft
    spec = np.exp(-f * (k * math.pi) ** 2) * (r.normal(size=(N, N)) + 1j * r.normal(size=(N, N)))
    n = np.real(np.fft.ifft2(spec))
    return (n - n.mean()) / (n.std() + 1e-9)


def grid(size_ft: float, ox=0.0, oy=0.0, bond=0.0):
    """Cell index and position inside the cell (0..1) for a grid of size_ft tiles.
    bond = 0.5 for running bond (every other row shifted half a tile)."""
    gy = (Y - oy) / size_ft
    iy = np.floor(gy)
    gx = (X - ox) / size_ft + bond * (iy % 2)
    ix = np.floor(gx)
    return ix, iy, gx - ix, gy - iy


def edge_dist(u, v, w_ft, h_ft):
    """Distance in feet from a point inside a cell to the cell's nearest edge."""
    return np.minimum(np.minimum(u, 1 - u) * w_ft, np.minimum(v, 1 - v) * h_ft)


def cell_rand(ix, iy, seed, period):
    """A repeatable random value per tile (tiles that wrap round the 12 ft edge match)."""
    ix = np.mod(ix, period).astype(np.int64)
    iy = np.mod(iy, period).astype(np.int64)
    h = (ix * 73856093) ^ (iy * 19349663) ^ (seed * 83492791)
    return (h % 1000) / 1000.0


def bevel(d_ft, grout_ft, bevel_ft):
    """Height: 0 in the grout, rising over the bevel to 1 on the tile face."""
    return np.clip((d_ft - grout_ft / 2) / bevel_ft, 0, 1) ** 0.7


def mix(a, b, t):
    t = t[..., None]
    return a * (1 - t) + b * t


# ─── the floors ──────────────────────────────────────────────────────────────
def lab_white_square():
    """12-inch white ceramic squares, pale grey grout. Clean and plain."""
    s = 1.0
    ix, iy, u, v = grid(s)
    d = edge_dist(u, v, s, s)
    face = rgb(0.86, 0.87, 0.86) + (cell_rand(ix, iy, 1, 12) - 0.5)[..., None] * 0.025
    face = face + noise(0.08, 1)[..., None] * 0.006
    col = mix(rgb(0.74, 0.76, 0.76), face, (d > 0.025).astype(np.float32))
    return col, bevel(d, 0.05, 0.05)


def lab_checker():
    """12-inch checker, white and the palest cool grey: hospital-clean."""
    s = 1.0
    ix, iy, u, v = grid(s)
    d = edge_dist(u, v, s, s)
    pick = ((ix + iy) % 2).astype(np.float32)
    face = mix(rgb(0.87, 0.88, 0.87)[None, None], rgb(0.74, 0.78, 0.80)[None, None], pick)
    face = face + (cell_rand(ix, iy, 2, 12) - 0.5)[..., None] * 0.02
    col = mix(rgb(0.72, 0.74, 0.75), face, (d > 0.022).astype(np.float32))
    return col, bevel(d, 0.045, 0.05)


def lab_octagon_dot():
    """Octagon-and-dot: white octagons with small pale blue-grey square dots, the
    classic sanitary floor of old labs and dairies."""
    s = 1.0
    ix, iy, u, v = grid(s)
    px, py = (u - 0.5) * s, (v - 0.5) * s            # ft from the octagon centre
    c = 0.5 * s
    k = 0.30 * s                                      # corner cut
    oct_d = np.minimum(c - np.maximum(np.abs(px), np.abs(py)), (2 * c - k - np.abs(px) - np.abs(py)) / math.sqrt(2))
    # the dot sits on the corners, centred where four octagons meet
    gx, gy = np.abs(np.abs(px) - c), np.abs(np.abs(py) - c)
    dot_h = k / 2 * 0.98
    dot_d = dot_h - np.maximum(gx, gy) * 1.0
    # rotate the dot 45°: it fills the cut corners
    dot_d = (k / math.sqrt(2)) * 0.5 - (gx + gy) / math.sqrt(2) * 1.0
    grout = 0.022
    is_dot = dot_d > -grout * 0.5
    face_oct = rgb(0.86, 0.87, 0.86) + (cell_rand(ix, iy, 3, 12) - 0.5)[..., None] * 0.02
    col = np.broadcast_to(rgb(0.74, 0.75, 0.76), (N, N, 3)).copy()
    o = oct_d > grout
    col[o] = face_oct[o]
    dd = dot_d > grout * 0.6
    col[dd] = rgb(0.62, 0.71, 0.74)
    h = np.maximum(bevel(oct_d + grout / 2, grout, 0.04), bevel(dot_d + grout / 2, grout * 1.2, 0.03))
    return col, h


def pel_diag_checker():
    """Sage green and cream checker set on the diagonal."""
    n = 8                                             # diagonal tiles across 12 ft
    s = FT / n                                        # spacing along the axes
    a = (X + Y) / s
    b = (X - Y) / s
    ia, ib = np.floor(a), np.floor(b)
    u, v = a - ia, b - ib
    d = np.minimum(np.minimum(u, 1 - u), np.minimum(v, 1 - v)) * s / math.sqrt(2)
    pick = ((ia + ib) % 2).astype(np.float32)
    face = mix(rgb(0.36, 0.38, 0.26)[None, None], rgb(0.20, 0.27, 0.19)[None, None], pick)
    face = face + (cell_rand(ia, ib, 4, 2 * n) - 0.5)[..., None] * 0.03
    face = face + noise(0.12, 4)[..., None] * 0.008
    col = mix(rgb(0.15, 0.17, 0.13), face, (d > 0.02).astype(np.float32))
    return col, bevel(d, 0.04, 0.045)


def pel_encaustic():
    """12-inch cement tiles: cream with sage quarter circles, so every four tiles make a
    ring, and a small hop-green diamond where the rings cross. Hand-made, a bit uneven."""
    s = 1.0
    ix, iy, u, v = grid(s)
    d = edge_dist(u, v, s, s)
    cu, cv = np.minimum(u, 1 - u), np.minimum(v, 1 - v)
    rc = np.hypot(cu, cv) * s                          # ft to the nearest tile corner
    ring = (np.abs(rc - 0.42 * s) < 0.045 * s)
    centre = (np.abs(u - 0.5) + np.abs(v - 0.5)) * s < 0.07 * s
    blot = noise(0.05, 5)
    col = np.broadcast_to(rgb(0.22, 0.27, 0.21), (N, N, 3)).copy() + blot[..., None] * 0.012
    col[ring] = rgb(0.42, 0.40, 0.25) + blot[ring][..., None] * 0.015
    col[centre] = rgb(0.50, 0.46, 0.24)
    col = col + (cell_rand(ix, iy, 6, 12) - 0.5)[..., None] * 0.025
    col = mix(rgb(0.15, 0.17, 0.14), col, (d > 0.018).astype(np.float32))
    return col, bevel(d, 0.035, 0.05)


def pel_terrazzo():
    """Green terrazzo in 4-ft squares split by brass strips."""
    s = 4.0
    ix, iy, u, v = grid(s)
    d = edge_dist(u, v, s, s)
    col = np.broadcast_to(rgb(0.23, 0.28, 0.22), (N, N, 3)).copy() + noise(0.3, 7)[..., None] * 0.01
    # chips: three sizes, three colours
    for seed, size, colour, frac in [(8, 0.035, rgb(0.42, 0.44, 0.36), 0.09), (9, 0.05, rgb(0.30, 0.37, 0.27), 0.10),
                                     (10, 0.025, rgb(0.55, 0.47, 0.27), 0.03), (11, 0.02, rgb(0.15, 0.18, 0.14), 0.05)]:
        n = noise(size, seed)
        thr = np.quantile(n, 1 - frac)
        col[n > thr] = colour
    brass = d < 0.022
    col[brass] = rgb(0.62, 0.48, 0.24)
    h = np.where(brass, 0.98, 1.0).astype(np.float32)
    return col, h


def malt_concrete():
    """Sealed concrete in 6-ft slabs with saw-cut joints; faint trowel marks."""
    s = 6.0
    ix, iy, u, v = grid(s)
    d = edge_dist(u, v, s, s)
    m = noise(0.9, 12) * 0.5 + noise(0.25, 13) * 0.35 + noise(0.04, 14) * 0.15
    col = rgb(0.37, 0.35, 0.32) + m[..., None] * 0.022
    col = col + (cell_rand(ix, iy, 15, 2) - 0.5)[..., None] * 0.02
    joint = d < 0.03
    col[joint] = rgb(0.22, 0.21, 0.19)
    h = np.where(joint, 0.0, 1.0).astype(np.float32) + m * 0.04
    return col, h


def malt_quarry():
    """8-inch red-brown quarry tile: the hard-wearing floor of old malt houses."""
    s = 8 / 12
    ix, iy, u, v = grid(s)
    d = edge_dist(u, v, s, s)
    r = cell_rand(ix, iy, 16, 18)
    face = rgb(0.36, 0.25, 0.19) + (r - 0.5)[..., None] * rgb(0.05, 0.03, 0.02) + noise(0.06, 17)[..., None] * 0.01
    col = mix(rgb(0.24, 0.21, 0.18), face, (d > 0.03).astype(np.float32))
    return col, bevel(d, 0.06, 0.04)


def malt_brick():
    """Brick pavers in running bond, set on edge: dark and dependable."""
    w, hgt = 8 / 12, 4 / 12
    gy = Y / hgt
    iy = np.floor(gy)
    gx = X / w + 0.5 * (iy % 2)
    ix = np.floor(gx)
    u, v = gx - ix, gy - iy
    d = edge_dist(u, v, w, hgt)
    r = cell_rand(ix * 2 + (iy % 2), iy, 18, 36)
    face = rgb(0.32, 0.24, 0.20) + (r - 0.5)[..., None] * rgb(0.05, 0.03, 0.025) + noise(0.05, 19)[..., None] * 0.012
    col = mix(rgb(0.27, 0.25, 0.22), face, (d > 0.025).astype(np.float32))
    return col, bevel(d, 0.05, 0.04)


PICKS = ["lab_octagon_dot", "malt_quarry", "pel_terrazzo"]   # QA lab, malt house, pelletizer

FLOORS = {
    "lab_white_square": lab_white_square, "lab_checker": lab_checker, "lab_octagon_dot": lab_octagon_dot,
    "pel_diag_checker": pel_diag_checker, "pel_encaustic": pel_encaustic, "pel_terrazzo": pel_terrazzo,
    "malt_concrete": malt_concrete, "malt_quarry": malt_quarry, "malt_brick": malt_brick,
}


# ─── render ──────────────────────────────────────────────────────────────────
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    import addon_utils
    addon_utils.enable("cycles", default_set=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = False
    sc.render.film_transparent = False
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGB"
    sc.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("W")
    w.use_nodes = True
    bg = w.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (0.62, 0.64, 0.68, 1.0)
    bg.inputs["Strength"].default_value = 0.55
    sc.world = w
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 2.2
    sun.data.color = (1.0, 0.96, 0.90)
    sun.data.angle = math.radians(10)
    sun.rotation_euler = (math.radians(38), 0, math.radians(-35))   # warm key from the front-left
    sc.collection.objects.link(sun)
    return sc


def to_image(name, arr, colour=True):
    a = np.clip(arr, 0, 1).astype(np.float32)
    if a.ndim == 2:
        a = np.stack([a, a, a], -1)
    rgba = np.concatenate([a, np.ones((N, N, 1), np.float32)], -1)[::-1]   # Blender rows go bottom-up
    img = bpy.data.images.new(name, N, N, float_buffer=True)
    img.colorspace_settings.name = "Non-Color"   # values are already linear (colour maps go through srgb_to_linear)
    img.pixels.foreach_set(rgba.ravel())
    return img


def srgb_to_linear(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def render(name, col, height, size_px=PX, alpha=None):
    sc = reset()
    sc.render.resolution_x = sc.render.resolution_y = size_px
    sc.render.film_transparent = alpha is not None
    sc.render.image_settings.color_mode = "RGBA" if alpha is not None else "RGB"
    bpy.ops.mesh.primitive_plane_add(size=1.0)
    plane = bpy.context.object
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes.get("Principled BSDF")
    b.inputs["Roughness"].default_value = 0.42
    tc = nt.nodes.new("ShaderNodeTexImage")
    tc.image = to_image(name + "_c", srgb_to_linear(col))
    tc.extension = "REPEAT"
    th = nt.nodes.new("ShaderNodeTexImage")
    th.image = to_image(name + "_h", height, colour=False)
    th.extension = "REPEAT"
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.55
    bump.inputs["Distance"].default_value = 0.004
    nt.links.new(tc.outputs["Color"], b.inputs["Base Color"])
    nt.links.new(th.outputs["Color"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    if alpha is not None:
        ta = nt.nodes.new("ShaderNodeTexImage")
        ta.image = to_image(name + "_a", alpha, colour=False)
        ta.extension = "CLIP"
        nt.links.new(ta.outputs["Color"], b.inputs["Alpha"])
    plane.data.materials.append(m)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 1.0
    cam.location = (0, 0, 3)
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.filepath = os.path.join(OUT, name + ".png")
    bpy.ops.render.render(write_still=True)
    print("wrote", sc.render.filepath)


def hop_medallion():
    """A round hop-cone mosaic for the pelletizer's open floor: 9 ft across."""
    global N, Y, X
    keep = (N, Y, X)
    N = 1000
    Y, X = np.mgrid[0:N, 0:N] / N * 9.0
    cx = cy = 4.5
    r = np.hypot(X - cx, Y - cy)
    col = np.broadcast_to(rgb(0.27, 0.33, 0.25), (N, N, 3)).copy()
    # small square tesserae
    s = 0.12
    tx, ty = np.mod(X, s) / s, np.mod(Y, s) / s
    seam = (np.minimum(np.minimum(tx, 1 - tx), np.minimum(ty, 1 - ty)) * s) < 0.008
    ring = (r > 3.9) & (r < 4.3)
    col[ring] = rgb(0.50, 0.45, 0.25)
    band = (r > 4.3) & (r < 4.5)
    col[band] = rgb(0.62, 0.48, 0.24)
    # the hop: the game's hop shape, from the livery data
    import json
    vin = json.load(open(os.path.join(HERE, "..", "..", "data", "livery_vinyls.json")))
    inside = np.zeros((N, N), bool)
    for flat in vin["hop"]:
        inside ^= fill_polygon((np.array(flat).reshape(-1, 2) * 6.0 + [cx, cy]) / 9.0 * N, N)
    col[inside] = rgb(0.62, 0.68, 0.44)
    col = col + (noise_sq(N, 21)[..., None] * 0.02)
    col[seam & (r < 4.5)] *= 0.86
    alpha = (r < 4.5).astype(np.float32)
    h = np.where(seam, 0.0, 1.0).astype(np.float32)
    out = (col, h, alpha)
    N, Y, X = keep
    return out


def fill_polygon(poly, n):
    """Pixels inside a polygon (even-odd), one scanline at a time. No extra libraries."""
    out = np.zeros((n, n), bool)
    x0, y0 = poly[:, 0], poly[:, 1]
    x1, y1 = np.roll(x0, -1), np.roll(y0, -1)
    cols = np.arange(n) + 0.5
    for row in range(int(max(0, y0.min())), int(min(n, y0.max() + 1))):
        yc = row + 0.5
        hit = (y0 <= yc) != (y1 <= yc)
        xs = np.sort(x0[hit] + (yc - y0[hit]) * (x1[hit] - x0[hit]) / (y1[hit] - y0[hit]))
        for a, b in zip(xs[0::2], xs[1::2]):
            out[row] |= (cols >= a) & (cols < b)
    return out


def noise_sq(n, seed):
    return np.random.default_rng(seed).normal(size=(n, n)) * 0.5


if __name__ == "__main__":
    for name, fn in FLOORS.items():
        if (ONLY and name not in ONLY and "all" not in ONLY) or (not ONLY and name not in PICKS):
            continue
        col, h = fn()
        render(name, col, h)
    if not ONLY or "hop_medallion" in ONLY or "all" in ONLY:
        col, h, a = hop_medallion()
        keep_n, N = N, col.shape[0]
        render("hop_medallion", col, h, size_px=500, alpha=a)
        N = keep_n
