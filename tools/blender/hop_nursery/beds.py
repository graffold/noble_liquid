"""Raised beds for the hop nursery: the cedar greenhouse bed and the hop bed
(with its trellis posts, top wire and twine).

Each builder makes the bed around the world origin (the bed's centre on the
floor). With catcher=True every part becomes an invisible shadow catcher; the
plant renders use that so stems are hidden behind the front board and their
shadows land on the soil and boards, matching the separately rendered bed.
"""
from __future__ import annotations

import math

from mathutils import Vector

import common as C

# Greenhouse bed: the 116 x 60 game-px rect greenhouse_bed.gd used to draw.
GH_W = 2.10
GH_D = 1.04
GH_H = 0.40
GH_SOIL = 0.33
# Hop bed: the 108 x 36 rect hop_breeding_art.gd used to draw, + its trellis.
HOP_W = 1.96
HOP_D = 0.62
HOP_H = 0.36
HOP_SOIL = 0.30
HOP_POST_X = 0.86
HOP_WIRE_Z = 2.55
HOP_SLOTS_X = (-0.55, 0.0, 0.55)
BOARD = 0.045


def _mats():
    return {
        "cedar": C.mat_basic("Cedar", "#a8673f", rough=0.72, vcol=True, noise=0.18, noise_scale=3.0,
                             bump=0.15, bump_scale=60.0),
        "cedar_end": C.mat_basic("CedarEnd", "#8a5233", rough=0.8, vcol=True, noise=0.2),
        "cap": C.mat_basic("CedarCap", "#b97a4e", rough=0.6, vcol=True, noise=0.15, noise_scale=4.0),
        "soil": C.mat_basic("Soil", "#3b2a1d", rough=0.95, noise=0.35, noise_scale=26.0, bump=0.6,
                            bump_scale=90.0, vcol=True),
        "mulch": C.mat_basic("Mulch", "#5a3e27", rough=0.9, vcol=True, noise=0.25),
        "pebble": C.mat_basic("Pebble", "#7d776e", rough=0.7, vcol=True),
        "drip": C.mat_basic("DripLine", "#1c1c1c", rough=0.4),
        "post": C.mat_basic("Post", "#7b5636", rough=0.75, vcol=True, noise=0.2, noise_scale=5.0),
        "wire": C.mat_basic("Wire", "#9aa0a4", rough=0.3, metal=0.9),
        "twine": C.mat_basic("Twine", "#c8b48a", rough=0.85),
        "stake": C.mat_basic("Stake", "#d9c7a0", rough=0.7),
        "catch": C.mat_basic("Catcher", "#808080"),
    }


def _plank_col(rng):
    v = 0.85 + rng.random() * 0.3
    return (v, v * (0.95 + rng.random() * 0.08), v * (0.9 + rng.random() * 0.1))


def _walls(mb, M, rng, w, d, h, soil_z):
    """Two stacked boards per side, corner posts, a top cap rail."""
    t = BOARD
    rows = 2
    bh = h / rows
    for r in range(rows):
        z = bh * (r + 0.5)
        hh = bh - 0.008
        for side in (-1, 1):
            mb.box((0, side * (d / 2 - t / 2), z), (w - 2 * t, t, hh), M["cedar"], _plank_col(rng))
            mb.box((side * (w / 2 - t / 2), 0, z), (t, d - 2 * t, hh), M["cedar"], _plank_col(rng))
    # corner posts (slightly proud)
    for sx in (-1, 1):
        for sy in (-1, 1):
            mb.box((sx * (w / 2 - 0.035), sy * (d / 2 - 0.035), h * 0.5 + 0.01), (0.075, 0.075, h + 0.02),
                   M["cedar_end"], _plank_col(rng))
    # cap rail
    cap_w = 0.075
    for side in (-1, 1):
        mb.box((0, side * (d / 2 - t / 2), h + 0.012), (w + 0.03, cap_w, 0.024), M["cap"], _plank_col(rng))
        mb.box((side * (w / 2 - t / 2), 0, h + 0.012), (cap_w, d + 0.03, 0.024), M["cap"], _plank_col(rng))


def _soil(mb, M, rng, w, d, soil_z, n=18):
    """Lumpy soil surface: a displaced grid."""
    nx, ny = 28, 14
    verts = []
    x0, y0 = -w / 2 + BOARD, -d / 2 + BOARD
    sx, sy = (w - 2 * BOARD) / nx, (d - 2 * BOARD) / ny
    for j in range(ny + 1):
        for i in range(nx + 1):
            x = x0 + i * sx
            y = y0 + j * sy
            edge = min(i, nx - i, j, ny - j)
            hump = 0.02 * min(edge, 3) / 3.0          # mounded in the middle
            z = soil_z + hump + (rng.random() - 0.5) * 0.012
            verts.append((x, y, z))
    faces = []
    for j in range(ny):
        for i in range(nx):
            a = j * (nx + 1) + i
            faces.append((a, a + 1, a + nx + 2, a + nx + 1))
    mb.add(verts, faces, M["soil"], (1, 1, 1), True)
    return verts


def _soil_detail(mb, M, rng, w, d, soil_z, drip=True):
    # mulch flakes + a few pebbles
    for _ in range(int(w * d * 260)):
        x = (rng.random() - 0.5) * (w - 0.14)
        y = (rng.random() - 0.5) * (d - 0.14)
        s = 0.005 + rng.random() * 0.009
        mb.box((x, y, soil_z + 0.021), (s * 2.2, s, 0.003), M["mulch"], C.jitter_col(rng, 0.7, 0.3, 0.05),
               rot_z=rng.random() * math.pi)
    for _ in range(int(w * d * 4)):
        x = (rng.random() - 0.5) * (w - 0.16)
        y = (rng.random() - 0.5) * (d - 0.16)
        r = 0.008 + rng.random() * 0.014
        mb.ellipsoid((x, y, soil_z + 0.02), (r * 1.3, r, r * 0.7), M["pebble"], C.jitter_col(rng, 1.0, 0.2, 0.05),
                     segs=7, rings=4)
    if drip:
        # a drip line snaking along the bed
        pts = []
        for i in range(25):
            t = i / 24
            x = -w / 2 + 0.1 + t * (w - 0.2)
            y = -d * 0.18 + math.sin(t * 6.0) * 0.015
            pts.append(Vector((x, y, soil_z + 0.03)))
        mb.tube(pts, [0.008] * len(pts), M["drip"], sides=6)


def build_gh_bed(catcher=False, seed="gh"):
    rng = C.rng_for("bed", seed)
    M = _mats()
    mb = C.MB("GreenhouseBed")
    _walls(mb, M, rng, GH_W, GH_D, GH_H, GH_SOIL)
    if catcher:
        # catcher soil: a flat-ish plane just at the soil height
        _soil(mb, M, rng, GH_W, GH_D, GH_SOIL)
        ob = mb.build(shadow_catcher=True)
        return [ob]
    _soil(mb, M, rng, GH_W, GH_D, GH_SOIL)
    _soil_detail(mb, M, rng, GH_W, GH_D, GH_SOIL)
    # a plant marker stake at the front-left corner
    mb.box((-GH_W / 2 + 0.22, -GH_D / 2 + 0.14, GH_SOIL + 0.11), (0.05, 0.008, 0.2), M["stake"], (1, 1, 1))
    return [mb.build()]


def hop_twine_pts(x):
    """Twine from the soil at slot x up to the top wire (slight lean)."""
    return [Vector((x, 0.0, HOP_SOIL + 0.02)), Vector((x * 0.96, 0.02, HOP_WIRE_Z - 0.02))]


def build_hop_bed(catcher=False, seed="hop"):
    rng = C.rng_for("bed", seed)
    M = _mats()
    mb = C.MB("HopBed")
    _walls(mb, M, rng, HOP_W, HOP_D, HOP_H, HOP_SOIL)
    _soil(mb, M, rng, HOP_W, HOP_D, HOP_SOIL)
    if not catcher:
        _soil_detail(mb, M, rng, HOP_W, HOP_D, HOP_SOIL, drip=False)
    # trellis: two posts with a cross-arm and a top wire
    for sx in (-1, 1):
        mb.box((sx * HOP_POST_X, 0.0, (HOP_WIRE_Z + 0.12) / 2), (0.07, 0.07, HOP_WIRE_Z + 0.12), M["post"],
               _plank_col(rng))
        mb.box((sx * HOP_POST_X, 0.0, HOP_WIRE_Z - 0.02), (0.06, 0.24, 0.05), M["post"], _plank_col(rng))
    for yy in (-0.08, 0.08):
        mb.tube([Vector((-HOP_POST_X, yy, HOP_WIRE_Z)), Vector((HOP_POST_X, yy, HOP_WIRE_Z))], [0.006, 0.006],
                M["wire"], sides=5)
    for x in HOP_SLOTS_X:
        p = hop_twine_pts(x)
        mb.tube([p[0], p[1]], [0.005, 0.005], M["twine"], sides=5)
        # a ground peg holding the twine
        mb.box((x, 0.0, HOP_SOIL + 0.02), (0.02, 0.02, 0.07), M["stake"], (1, 1, 1))
    if catcher:
        return [mb.build(shadow_catcher=True)]
    return [mb.build()]


def floor_catcher(x0, y0, x1, y1):
    return C.shadow_plane(x0, y0, x1, y1, 0.0, "FloorCatcher")
