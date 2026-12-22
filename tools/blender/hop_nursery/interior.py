"""Inside the hop nursery (scenes/hop_nursery.tscn).

World origin = game point (390, 280), the centre of the 660 x 440 px room.
  greenhouse_int    the room backdrop: brick aisles + pea gravel, the glass walls
                    (south wall cut down to its brick knee so it doesn't hide the
                    room), a staging shelf along the north glass, corner props,
                    the garden beyond the glass, and the roof's shadow grid.
  breeding_bench    the breeding bench (its own sprite so it y-sorts with the player)
"""
from __future__ import annotations

import math
import os

import bpy
from mathutils import Vector

import common as C
import plants as P
from exterior import beam, quad

V = Vector
PX = C.GAME_PXM
ORIGIN = (390.0, 280.0)


def gx(x):
    return (x - ORIGIN[0]) / PX


def gy(y):
    return -(y - ORIGIN[1]) / PX


X0, X1 = gx(60), gx(720)
YN, YS = gy(60), gy(500)
WALL_T = 16 / PX
KNEE = 0.6
EAVE = 2.5
RIDGE = 4.2
DOOR_W = 80 / PX
BENCH_C = V((gx(390), gy(215), 0))
SHELF_D = 0.46


def mats():
    from exterior import mats as ext_mats
    M = ext_mats()
    gravel = bpy.data.materials.new("Gravel")
    gravel.use_nodes = True
    nt = gravel.node_tree
    b = nt.nodes["Principled BSDF"]
    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.inputs["Scale"].default_value = 70.0
    nt.links.new(C._obj_coords(nt), vor.inputs["Vector"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (*C.srgb("#9a9082"), 1)
    ramp.color_ramp.elements[1].color = (*C.srgb("#c4baa8"), 1)
    nt.links.new(vor.outputs["Color"], ramp.inputs["Fac"])
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 1.2
    nt.links.new(C._obj_coords(nt), noise.inputs["Vector"])
    mixc = nt.nodes.new("ShaderNodeMix")
    mixc.data_type = "RGBA"
    mixc.blend_type = "MULTIPLY"
    mixc.inputs["Factor"].default_value = 0.15
    nt.links.new(ramp.outputs["Color"], mixc.inputs[6])
    nt.links.new(noise.outputs["Color"], mixc.inputs[7])
    nt.links.new(mixc.outputs[2], b.inputs["Base Color"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.7
    nt.links.new(vor.outputs["Distance"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    b.inputs["Roughness"].default_value = 0.9
    M["gravel"] = gravel
    M["paver"] = C.mat_basic("Paver", "#a5583c", rough=0.85, vcol=True, noise=0.15, noise_scale=25, bump=0.15,
                             bump_scale=60)
    M["grass"] = C.mat_basic("Grass", "#5d7d36", rough=0.9, noise=0.3, noise_scale=14, bump=0.4, bump_scale=200)
    M["hedge"] = C.mat_leaf("Hedge", "#3c6a2a")
    M["galv"] = C.mat_basic("Galvanised", "#a9b0b2", rough=0.35, metal=0.8, vcol=True)
    M["green_paint"] = C.mat_basic("GreenPaint", "#3d6b4a", rough=0.4, vcol=True)
    M["hose"] = C.mat_basic("Hose", "#2f7a3a", rough=0.4)
    M["sack"] = C.mat_basic("Sack", "#b9a27a", rough=0.95, vcol=True, noise=0.2, noise_scale=30)
    M["tray"] = C.mat_basic("SeedTray", "#1f1f1f", rough=0.6)
    M["copper"] = C.mat_basic("Copper", "#c27a48", rough=0.3, metal=1.0, vcol=True)
    M["paper"] = C.mat_basic("Paper", "#f2efe6", rough=0.8, vcol=True)
    M["oak"] = C.mat_basic("BenchOak", "#a87e52", rough=0.55, vcol=True, noise=0.22, noise_scale=9, bump=0.1, bump_scale=80)
    M["oak_dark"] = C.mat_basic("BenchOakDark", "#6d4c30", rough=0.7, vcol=True, noise=0.2, noise_scale=4)
    M["blackmetal"] = C.mat_basic("BlackMetal", "#262626", rough=0.45, metal=0.7)
    M["lens"] = C.mat_glass("Lens", "#dff0ff", rough=0.0, alpha=0.25)
    return M


# ── floor ────────────────────────────────────────────────────────────────────
def _in_paving(x, y):
    spine = abs(x) <= 0.85 and y <= BENCH_C.y
    plaza = abs(x) <= 2.05 and (BENCH_C.y - 1.55) <= y <= (BENCH_C.y + 1.45)
    return spine or plaza


def build_floor(M):
    rng = C.rng_for("floor")
    mb = C.MB("Floor")
    # gravel under everything
    mb.add([(X0, YS, 0), (X1, YS, 0), (X1, YN, 0), (X0, YN, 0)], [(0, 1, 2, 3)], M["gravel"])
    # basket-weave brick paving: 0.22 m cells, two bricks per cell, turning each cell
    cell = 0.22
    nx = int((X1 - X0) / cell) + 1
    ny = int((YN - YS) / cell) + 1
    for j in range(ny):
        for i in range(nx):
            cx = X0 + (i + 0.5) * cell
            cy = YS + (j + 0.5) * cell
            if not _in_paving(cx, cy):
                continue
            edge = not (_in_paving(cx + cell, cy) and _in_paving(cx - cell, cy) and _in_paving(cx, cy + cell)
                        and _in_paving(cx, cy - cell))
            horiz = (i + j) % 2 == 0
            for k in (-1, 1):
                col = C.jitter_col(rng, 1.0, 0.16, 0.06)
                if edge:
                    col = tuple(c * 0.82 for c in col)
                if horiz:
                    mb.box((cx, cy + k * cell / 4, 0.012), (cell - 0.012, cell / 2 - 0.012, 0.024), M["paver"], col)
                else:
                    mb.box((cx + k * cell / 4, cy, 0.012), (cell / 2 - 0.012, cell - 0.012, 0.024), M["paver"], col)
    return mb.build()


# ── walls ────────────────────────────────────────────────────────────────────
def build_walls(M):
    mb = C.MB("Walls")
    glass = C.MB("WallGlass")
    t = WALL_T
    z0 = KNEE + 0.04
    # brick knee wall all round (door gap in the south)
    mb.box((0, YN, KNEE / 2), (X1 - X0 + t, t, KNEE), M["brick"])
    for x in (X0, X1):
        mb.box((x, 0, KNEE / 2), (t, YN - YS + t, KNEE), M["brick"])
    seg = ((X1 - X0) - DOOR_W) / 2
    for sx in (-1, 1):
        mb.box((sx * (DOOR_W / 2 + seg / 2), YS, KNEE / 2), (seg + t, t, KNEE), M["brick"])
        mb.box((sx * (DOOR_W / 2 + seg / 2), YS, KNEE + 0.02), (seg + t + 0.04, t + 0.05, 0.04), M["sill"])
    mb.box((0, YN, KNEE + 0.02), (X1 - X0 + t + 0.04, t + 0.05, 0.04), M["sill"])
    for x in (X0, X1):
        mb.box((x, 0, KNEE + 0.02), (t + 0.05, YN - YS + t + 0.04, 0.04), M["sill"])
    # door posts + threshold
    for sx in (-1, 1):
        beam(mb, (sx * DOOR_W / 2, YS, 0), (sx * DOOR_W / 2, YS, KNEE + 0.25), 0.08, M["paint"])
    mb.box((0, YS, 0.015), (DOOR_W, t, 0.03), M["stone"], (0.9, 0.9, 0.88))
    # north glass: posts, transoms, panes
    n = 16
    for i in range(n + 1):
        x = X0 + (X1 - X0) * i / n
        beam(mb, (x, YN, z0), (x, YN, EAVE), 0.06, M["paint"])
    for z in (EAVE, (z0 + EAVE) / 2 + 0.2):
        beam(mb, (X0, YN, z), (X1, YN, z), 0.07 if z == EAVE else 0.045, M["paint"])
    quad(glass, (X0, YN, z0), (X1, YN, z0), (X1, YN, EAVE), (X0, YN, EAVE), M["glass"])
    # side glass (seen edge-on): posts + a pane
    for x in (X0, X1):
        for i in range(11):
            y = YS + (YN - YS) * i / 10
            beam(mb, (x, y, z0), (x, y, EAVE), 0.06, M["paint"])
        beam(mb, (x, YS, EAVE), (x, YN, EAVE), 0.07, M["paint"])
        quad(glass, (x, YS, z0), (x, YN, z0), (x, YN, EAVE), (x, YS, EAVE), M["glass"])
    return [mb.build(), glass.build()]


def build_roof_shadow(M):
    """The roof isn't drawn (the room is seen from above) but its glazing bars
    still throw their grid of shadows across the floor."""
    mb = C.MB("RoofBars")
    for i in range(25):
        y = YS + (YN - YS) * i / 24
        for sx in (-1, 1):
            beam(mb, (sx * X1, y, EAVE), (0, y, RIDGE), 0.06, M["paint"])
    for k in range(1, 4):
        for sx in (-1, 1):
            x = sx * X1 * k / 4
            z = RIDGE - (RIDGE - EAVE) * k / 4
            beam(mb, (x, YS, z), (x, YN, z), 0.05, M["paint"])
    beam(mb, (0, YS, RIDGE), (0, YN, RIDGE), 0.1, M["paint"])
    ob = mb.build()
    ob.visible_camera = False
    ob.visible_glossy = False
    ob["no_frame"] = True
    return ob


# ── furnishings ──────────────────────────────────────────────────────────────
def _pot(mb, M, rng, p, r=0.07, h=0.1, plant=True, leaf=None):
    p = V(p)
    mb.tube([p, p + V((0, 0, h))], [r * 0.75, r], M["terracotta"], C.jitter_col(rng, 1, 0.1, 0.04), sides=10)
    mb.ellipsoid(p + V((0, 0, h - 0.008)), (r * 0.92, r * 0.92, 0.01), M["soil"], segs=10, rings=3)
    if plant:
        for j in range(6 + int(rng.random() * 5)):
            a = j * 2.39996 + rng.random()
            d = V((math.cos(a), math.sin(a), 0.6 + rng.random() * 0.8))
            C.add_leaf(mb, p + V((0, 0, h)), d, r * (1.1 + rng.random() * 0.8), r * 0.45, leaf or M["leaf"],
                       C.jitter_col(rng), "ovate", droop=0.3, nu=2, nv=4)


def _seed_tray(mb, M, rng, c, w=0.36, d=0.22, rows=4, cols=6, leaf=None):
    c = V(c)
    mb.box(c + V((0, 0, 0.025)), (w, d, 0.05), M["tray"])
    mb.box(c + V((0, 0, 0.049)), (w - 0.02, d - 0.02, 0.004), M["soil"])
    for j in range(rows):
        for i in range(cols):
            p = c + V(((i + 0.5) / cols * w - w / 2, (j + 0.5) / rows * d - d / 2, 0.05))
            if rng.random() < 0.12:
                continue
            for k in range(2):
                a = rng.random() * math.tau
                C.add_leaf(mb, p, V((math.cos(a), math.sin(a), 0.9)), 0.022 + rng.random() * 0.012, 0.012,
                           leaf or M["leaf"], C.jitter_col(rng, 1.05, 0.1), "round", droop=0.1, nu=1, nv=3)


def build_shelf(M):
    """Staging shelf along the north glass: pots, seed trays, a watering can."""
    rng = C.rng_for("shelf")
    mb = C.MB("Shelf")
    y = YN - WALL_T / 2 - SHELF_D / 2 - 0.02
    top = 0.78
    mb.box((0, y, top), (X1 - X0 - 0.5, SHELF_D, 0.04), M["bench"], (1, 1, 1))
    mb.box((0, y, 0.22), (X1 - X0 - 0.5, SHELF_D, 0.03), M["bench"], (0.85, 0.85, 0.85))
    for i in range(9):
        x = X0 + 0.3 + (X1 - X0 - 0.6) * i / 8
        for dy in (-SHELF_D / 2 + 0.03, SHELF_D / 2 - 0.03):
            mb.box((x, y + dy, top / 2), (0.04, 0.04, top), M["bench"], (0.8, 0.8, 0.8))
    x = X0 + 0.45
    while x < X1 - 0.45:
        r = rng.random()
        if r < 0.32:
            _seed_tray(mb, M, rng, (x + 0.18, y, top + 0.02))
            x += 0.42
        elif r < 0.85:
            n = 2 + int(rng.random() * 3)
            for k in range(n):
                _pot(mb, M, rng, (x + 0.08, y + (rng.random() - 0.5) * 0.18, top + 0.02), r=0.06 + rng.random() * 0.03,
                     h=0.09 + rng.random() * 0.05, plant=rng.random() < 0.85)
                x += 0.15
            x += 0.08
        else:
            # watering can
            c = V((x + 0.15, y, top + 0.02))
            mb.tube([c, c + V((0, 0, 0.2))], [0.09, 0.085], M["galv"], (1, 1, 1), sides=12)
            mb.tube([c + V((0.06, 0, 0.05)), c + V((0.25, -0.02, 0.24))], [0.015, 0.012], M["galv"], (1, 1, 1), sides=6)
            mb.tube([c + V((-0.06, 0, 0.18)), c + V((0, 0, 0.28)), c + V((0.06, 0, 0.18))], [0.008] * 3, M["galv"],
                    (1, 1, 1), sides=5)
            x += 0.4
    # lower shelf: stacked pots + a sack of compost
    for k in range(7):
        x = X0 + 0.6 + k * 1.6
        for j in range(3):
            mb.tube([V((x, y, 0.24 + 0.05 * j)), V((x, y, 0.24 + 0.05 * j + 0.14))], [0.08, 0.1], M["terracotta"],
                    C.jitter_col(rng, 1, 0.08, 0.03), sides=10)
        mb.ellipsoid((x + 0.55, y, 0.36), (0.25, 0.16, 0.13), M["sack"], C.jitter_col(rng, 1, 0.1, 0.02))
    return mb.build()


def build_corner_props(M):
    rng = C.rng_for("corners")
    mb = C.MB("Corners")
    # SW: hose reel + galvanised watering cans
    c = V((X0 + 0.55, YS + 0.6, 0))
    for sx in (-1, 1):
        mb.box(c + V((sx * 0.2, 0, 0.25)), (0.03, 0.4, 0.5), M["green_paint"], (1, 1, 1))
    for k in range(6):
        r = 0.16 - k * 0.006
        pts = [c + V((math.cos(a) * 0 + (-0.17 + k * 0.06), math.cos(a) * r, 0.3 + math.sin(a) * r))
               for a in [i * math.tau / 16 for i in range(17)]]
        mb.tube(pts, [0.017] * len(pts), M["hose"], sides=6, cap=False)
    for k, (dx, dy) in enumerate(((0.75, -0.05), (1.05, 0.15))):
        p = c + V((dx, dy, 0))
        mb.tube([p, p + V((0, 0, 0.28))], [0.11, 0.1], M["galv"], C.jitter_col(rng, 1, 0.06, 0.01), sides=14)
        mb.tube([p + V((0.08, 0, 0.06)), p + V((0.32, -0.03, 0.3))], [0.018, 0.014], M["galv"], sides=6)
        mb.ellipsoid(p + V((0.33, -0.03, 0.31)), (0.035, 0.035, 0.02), M["galv"], segs=8, rings=4)
        mb.tube([p + V((-0.08, 0, 0.24)), p + V((0, 0, 0.36)), p + V((0.08, 0, 0.24))], [0.01] * 3, M["galv"], sides=5)
    # SE: compost sacks + stacked crates + a wheelbarrow
    c = V((X1 - 0.6, YS + 0.55, 0))
    for k, (dx, dy) in enumerate(((0, 0), (-0.45, 0.1), (-0.2, 0.35))):
        mb.ellipsoid(c + V((dx, dy, 0.13 + (0.2 if k == 2 else 0))), (0.24, 0.16, 0.13), M["sack"],
                     C.jitter_col(rng, 1, 0.12, 0.03))
    w = V((X1 - 1.75, YS + 0.5, 0))
    mb.box(w + V((0, 0, 0.36)), (0.55, 0.65, 0.22), M["green_paint"], (1, 1, 1))
    mb.box(w + V((0, 0, 0.47)), (0.5, 0.6, 0.02), M["soil"])
    mb.tube([w + V((0, -0.4, 0.2)), w + V((0, -0.4, 0.2)) + V((0.0, 0.0, 0.001))], [0.13, 0.13], M["blackmetal"], sides=14)
    for sx in (-1, 1):
        mb.tube([w + V((sx * 0.22, 0.2, 0.3)), w + V((sx * 0.24, 0.75, 0.45))], [0.015, 0.015], M["oak_dark"], sides=5)
        mb.box(w + V((sx * 0.2, 0.25, 0.12)), (0.03, 0.03, 0.24), M["blackmetal"])
    return mb.build()


def build_outside(M):
    """The garden beyond the glass: lawn, a clipped hedge, the path out of the door."""
    rng = C.rng_for("outside")
    mb = C.MB("Outside")
    # lawn everywhere around the room
    mb.add([(X0 - 1.5, YN + WALL_T / 2, -0.01), (X1 + 1.5, YN + WALL_T / 2, -0.01), (X1 + 1.5, YN + 4, -0.01),
            (X0 - 1.5, YN + 4, -0.01)], [(0, 1, 2, 3)], M["grass"])
    for sx in (-1, 1):
        x0 = (X1 + WALL_T / 2) * sx
        x1 = (X1 + 1.5) * sx
        mb.add([(min(x0, x1), YS - 1.5, -0.01), (max(x0, x1), YS - 1.5, -0.01), (max(x0, x1), YN + 0.1, -0.01),
                (min(x0, x1), YN + 0.1, -0.01)], [(0, 1, 2, 3)], M["grass"])
    mb.add([(X0 - 1.5, YS - 1.5, -0.01), (X1 + 1.5, YS - 1.5, -0.01), (X1 + 1.5, YS - WALL_T / 2, -0.01),
            (X0 - 1.5, YS - WALL_T / 2, -0.01)], [(0, 1, 2, 3)], M["grass"])
    # flagstones out of the door
    y = YS - 0.2
    while y > YS - 1.4:
        for x in (-0.24, 0.24):
            mb.box((x + (rng.random() - 0.5) * 0.04, y, 0.005), (0.4, 0.28, 0.012), M["stone"],
                   C.jitter_col(rng, 1, 0.1, 0.02), rot_z=(rng.random() - 0.5) * 0.1)
        y -= 0.34
    # a hedge beyond the north glass
    hy = YN + 1.1
    for k in range(int((X1 - X0 + 2) / 0.09)):
        x = X0 - 1.0 + k * 0.09
        for j in range(5):
            d = V(((rng.random() - 0.5), (rng.random() - 0.5), rng.random() * 0.8 + 0.2)).normalized()
            p = V((x + (rng.random() - 0.5) * 0.08, hy + (rng.random() - 0.5) * 0.5, 0.2 + rng.random() * 0.95))
            C.add_leaf(mb, p, d, 0.12, 0.06, M["hedge"], C.jitter_col(rng, 1.0, 0.15, 0.05), "ovate", droop=0.2,
                       nu=1, nv=3)
    return mb.build()


def build_backdrop(M):
    objs = [build_floor(M)] + build_walls(M) + [build_shelf(M), build_corner_props(M), build_outside(M)]
    build_roof_shadow(M)
    return objs


# ── the breeding bench ───────────────────────────────────────────────────────
def build_bench(M, at_origin=True):
    rng = C.rng_for("bench")
    mb = C.MB("Bench")
    o = V((0, 0, 0)) if at_origin else BENCH_C
    bw, bd, top = 2.7, 1.45, 0.9
    leaf = C.mat_leaf("SeedlingLeaf", "#4f8a34")
    # thick oak top, aprons, turned legs, a slatted under-shelf
    mb.box(o + V((0, 0, top - 0.03)), (bw, bd, 0.06), M["oak"], (1, 1, 1))
    for sy in (-1, 1):
        mb.box(o + V((0, sy * (bd / 2 - 0.06), top - 0.12)), (bw - 0.16, 0.04, 0.14), M["oak_dark"], (1, 1, 1))
    for sx in (-1, 1):
        mb.box(o + V((sx * (bw / 2 - 0.08), 0, top - 0.12)), (0.04, bd - 0.16, 0.14), M["oak_dark"], (1, 1, 1))
        for sy in (-1, 1):
            p = o + V((sx * (bw / 2 - 0.1), sy * (bd / 2 - 0.1), 0))
            mb.tube([p, p + V((0, 0, 0.3)), p + V((0, 0, 0.34)), p + V((0, 0, top - 0.06))], [0.05, 0.045, 0.055, 0.045],
                    M["oak_dark"], (1, 1, 1), sides=10)
    for k in range(8):
        x = -bw / 2 + 0.2 + (bw - 0.4) * k / 7
        mb.box(o + V((x, 0, 0.18)), (0.12, bd - 0.2, 0.025), M["oak"], (0.9, 0.9, 0.9))
    # under-shelf: stacked pots, a crate, a sack
    for k in range(3):
        _pot(mb, M, rng, o + V((-0.8 + k * 0.05, 0.1, 0.19 + k * 0.04)), r=0.1, h=0.13, plant=False)
    mb.ellipsoid(o + V((0.55, 0.05, 0.33)), (0.3, 0.22, 0.15), M["sack"], (1, 1, 1))
    t = o + V((0, 0, top))
    # seed trays of breeding seedlings (back left)
    for i in range(2):
        _seed_tray(mb, M, rng, t + V((-0.9 + i * 0.4, 0.38, 0.0)), leaf=leaf)
    # potted hop seedlings with tags (front left)
    for i in range(4):
        p = t + V((-1.05 + i * 0.2, -0.38 + (i % 2) * 0.12, 0))
        _pot(mb, M, rng, p, r=0.065, h=0.11, plant=False)
        P.gen_hop(mb, P._m(), "seedling", p + V((0, 0, 0.11)), p + V((0, 0, 1)), C.rng_for("benchhop", i), leaf, leaf)
        mb.box(p + V((0.03, -0.04, 0.16)), (0.03, 0.004, 0.09), M["paper"], (1, 1, 1))
    # copper pollen pots + a jar of brushes (middle)
    for k, (dx, dy, r) in enumerate(((-0.1, 0.25, 0.1), (0.18, 0.32, 0.08))):
        p = t + V((dx, dy, 0))
        mb.tube([p, p + V((0, 0, 0.14 - k * 0.03))], [r, r * 0.95], M["copper"], C.jitter_col(rng, 1, 0.05, 0.02), sides=16)
        mb.ellipsoid(p + V((0, 0, 0.13 - k * 0.03)), (r * 0.85, r * 0.85, 0.01), M["flower"] if "flower" in M else M["paper"],
                     C.srgb("#e8d86a"), segs=12, rings=3)
    j = t + V((0.1, -0.05, 0))
    mb.tube([j, j + V((0, 0, 0.14))], [0.045, 0.045], M["lens"], (1, 1, 1), sides=12)
    for k in range(5):
        a = k * 1.3
        mb.tube([j + V((math.cos(a) * 0.02, math.sin(a) * 0.02, 0.02)),
                 j + V((math.cos(a) * 0.05, math.sin(a) * 0.05, 0.24))], [0.006, 0.006], M["oak_dark"], (1, 1, 1),
                sides=5)
        mb.ellipsoid(j + V((math.cos(a) * 0.052, math.sin(a) * 0.052, 0.25)), (0.008, 0.008, 0.015), M["paper"],
                     C.srgb("#d8c9a0"), segs=6, rings=3)
    # glassine pollen bags and an open field notebook (front middle)
    for k in range(5):
        mb.box(t + V((0.05 + k * 0.1, -0.42 + (k % 2) * 0.05, 0.004)), (0.08, 0.13, 0.008), M["paper"],
               C.jitter_col(rng, 1, 0.05, 0.02), rot_z=(rng.random() - 0.5) * 0.4)
    nb = t + V((0.72, -0.25, 0.008))
    for sx in (-1, 1):
        mb.box(nb + V((sx * 0.11, 0, 0.004 * (sx + 1))), (0.21, 0.28, 0.012), M["paper"], (1, 1, 0.94), rot_z=0.08)
    mb.box(nb + V((0, -0.02, 0.02)), (0.16, 0.012, 0.012), M["oak"], C.srgb("#e0b84a"), rot_z=0.7)
    # magnifier lamp on an arm (right)
    base = t + V((1.05, 0.35, 0))
    mb.tube([base, base + V((0, 0, 0.03))], [0.09, 0.09], M["blackmetal"], sides=14)
    a1 = base + V((-0.05, -0.05, 0.42))
    a2 = a1 + V((-0.25, -0.22, -0.05))
    mb.tube([base + V((0, 0, 0.03)), a1], [0.012, 0.012], M["blackmetal"], sides=6)
    mb.tube([a1, a2], [0.012, 0.012], M["blackmetal"], sides=6)
    mb.tube([a2 + V((0, 0, -0.02)), a2 + V((0, 0, 0.02))], [0.1, 0.1], M["blackmetal"], sides=18)
    mb.ellipsoid(a2, (0.085, 0.085, 0.012), M["lens"], segs=16, rings=4)
    # a brass hand scale + a tray of picked cones (right front)
    tr = t + V((1.0, -0.3, 0))
    mb.box(tr + V((0, 0, 0.02)), (0.32, 0.22, 0.04), M["oak_dark"], (1, 1, 1))
    cone = C.mat_basic("HopCone", "#b8d46a", rough=0.6, vcol=True, sheen=0.3)
    for k in range(9):
        P._hop_cone(mb, tr + V(((k % 3 - 1) * 0.08, (k // 3 - 1) * 0.055, 0.075)), cone, rng)
    return mb.build()


def build(meta, out_dir):
    # backdrop
    C.reset()
    C.set_samples(96)
    M = mats()
    build_backdrop(M)
    left, right = X0 - 0.45, X1 + 0.45
    bottom = C.world_to_screen(0, YS - 0.95, 0)[1]
    top = C.world_to_screen(0, YN + 1.6, 1.3)[1]
    w, h, a = C.frame(fixed=(left, right, bottom, top))
    C.render(os.path.join(out_dir, "interior", "greenhouse_int.png"))
    meta.put("greenhouse_int", w, h, a, origin=list(ORIGIN))
    print("[nursery] interior", w, h, flush=True)
    # bench
    C.reset()
    M = mats()
    build_bench(M)
    C.shadow_plane(-3, -2, 3.5, 2.5)
    w, h, a = C.frame(shadow_rect=(-3, -2, 3.5, 2.5))
    C.render(os.path.join(out_dir, "interior", "breeding_bench.png"))
    meta.put("breeding_bench", w, h, a)
    print("[nursery] bench", w, h, flush=True)
