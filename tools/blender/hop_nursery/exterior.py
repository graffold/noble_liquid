"""The hop nursery from outside: a Victorian glasshouse on the outside.tscn
footprint (200 x 160 game px), front gable + double doors facing south.

Two sprites share one frame and anchor (the footprint centre):
  greenhouse_ext        the building, drawn over the player (z like the brewery)
  greenhouse_ext_ground the flagstone path + every ground shadow, under the player
"""
from __future__ import annotations

import math
import os

import bpy
from mathutils import Matrix, Vector

import common as C
import plants as P

V = Vector
W = 200 / C.GAME_PXM          # 3.66 m east-west
D = 160 / C.GAME_PXM          # 2.93 m north-south
KNEE = 0.55
EAVE = 2.0
RIDGE = 2.95
POST = 0.055
SOUTH = -D / 2
NORTH = D / 2


def mats():
    brick = bpy.data.materials.new("Brick")
    brick.use_nodes = True
    nt = brick.node_tree
    b = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexBrick")
    tex.inputs["Color1"].default_value = (*C.srgb("#9c4a32"), 1)
    tex.inputs["Color2"].default_value = (*C.srgb("#b5644a"), 1)
    tex.inputs["Mortar"].default_value = (*C.srgb("#cdbfae"), 1)
    tex.inputs["Scale"].default_value = 9.0
    tex.inputs["Mortar Size"].default_value = 0.018
    tex.inputs["Brick Width"].default_value = 0.5
    tex.inputs["Row Height"].default_value = 0.22
    coord = nt.nodes.new("ShaderNodeTexCoord")
    mapping = nt.nodes.new("ShaderNodeMapping")
    # world-ish coords: object space, bricks run along x and y
    nt.links.new(coord.outputs["Object"], mapping.inputs["Vector"])
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    comb = nt.nodes.new("ShaderNodeCombineXYZ")
    add = nt.nodes.new("ShaderNodeMath")
    add.operation = "ADD"
    nt.links.new(mapping.outputs["Vector"], sep.inputs["Vector"])
    nt.links.new(sep.outputs["X"], add.inputs[0])
    nt.links.new(sep.outputs["Y"], add.inputs[1])
    nt.links.new(add.outputs[0], comb.inputs["X"])
    nt.links.new(sep.outputs["Z"], comb.inputs["Y"])
    nt.links.new(comb.outputs["Vector"], tex.inputs["Vector"])
    nt.links.new(tex.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.85
    return {
        "brick": brick,
        "paint": C.mat_basic("WhitePaint", "#f1efe8", rough=0.45, vcol=True),
        "sill": C.mat_basic("Sill", "#e6e2d8", rough=0.5, vcol=True),
        "glass": C.mat_glass("WallGlass", "#e9f4f2", rough=0.03, alpha=0.12),
        "roofglass": C.mat_glass("RoofGlass", "#eef6f4", rough=0.05, alpha=0.2),
        "iron": C.mat_basic("Cresting", "#2a2f2c", rough=0.4, metal=0.6),
        "brass": C.mat_basic("Brass", "#c9a24a", rough=0.3, metal=1.0),
        "floor": C.mat_basic("GHFloor", "#8a7a66", rough=0.9, noise=0.25, noise_scale=40),
        "bench": C.mat_basic("GHBench", "#8a6444", rough=0.8, vcol=True, noise=0.2, noise_scale=6),
        "terracotta": C.mat_basic("Terracotta", "#b8643c", rough=0.8, vcol=True, noise=0.15),
        "soil": C.mat_basic("PotSoil", "#3b2a1d", rough=0.95),
        "barrel": C.mat_basic("Barrel", "#6e4a30", rough=0.7, vcol=True, noise=0.2, noise_scale=4),
        "hoop": C.mat_basic("Hoop", "#3a3a3a", rough=0.4, metal=0.8),
        "water": C.mat_basic("Water", "#2f4a52", rough=0.05),
        "stone": C.mat_basic("Flagstone", "#a39d92", rough=0.85, vcol=True, noise=0.25, noise_scale=8,
                             bump=0.3, bump_scale=30),
        "mat": C.mat_basic("Doormat", "#6b5a3c", rough=0.95, noise=0.2, noise_scale=80),
        "leaf": C.mat_leaf("PotLeaf", "#3f7a2c"),
    }


def beam(mb, p0, p1, t, mat, col=(1, 1, 1), up=V((0, 0, 1))):
    """Square timber from p0 to p1, t thick."""
    p0, p1 = V(p0), V(p1)
    ax = p1 - p0
    tg, sd, nm = C.frame_from(ax, up if abs(ax.normalized().dot(up)) < 0.95 else V((0, 1, 0)))
    h = t / 2
    corners = [(-h, -h), (h, -h), (h, h), (-h, h)]
    verts = []
    for p in (p0, p1):
        for (a, b) in corners:
            verts.append(p + sd * a + nm * b)
    faces = [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]
    mb.add(verts, faces, mat, col, False)


def quad(mb, a, b, c, d, mat, col=(1, 1, 1)):
    mb.add([V(a), V(b), V(c), V(d)], [(0, 1, 2, 3)], mat, col, False)


def roof_z(x):
    return EAVE + (RIDGE - EAVE) * (1.0 - abs(x) / (W / 2))


def build_house(M):
    rng = C.rng_for("greenhouse")
    mb = C.MB("Greenhouse")
    glass = C.MB("GreenhouseGlass")
    # brick knee wall (a hollow ring, the door opening in the south)
    t = 0.2
    door_w = 1.05
    mb.box((0, NORTH - t / 2, KNEE / 2), (W, t, KNEE), M["brick"])
    for sx in (-1, 1):
        mb.box((sx * (W / 2 - t / 2), 0, KNEE / 2), (t, D - 2 * t, KNEE), M["brick"])
        seg = (W - door_w) / 2
        mb.box((sx * (door_w / 2 + seg / 2), SOUTH + t / 2, KNEE / 2), (seg, t, KNEE), M["brick"])
    # painted sill on the knee wall
    for sx in (-1, 1):
        mb.box((sx * (W / 2 - t / 2), 0, KNEE + 0.02), (t + 0.05, D + 0.05, 0.04), M["sill"], (1, 1, 1))
        seg = (W - door_w) / 2
        mb.box((sx * (door_w / 2 + seg / 2), SOUTH + t / 2, KNEE + 0.02), (seg + 0.05, t + 0.05, 0.04), M["sill"])
    mb.box((0, NORTH - t / 2, KNEE + 0.02), (W + 0.05, t + 0.05, 0.04), M["sill"])
    # floor inside (seen through the glass)
    mb.box((0, 0, 0.01), (W - 2 * t, D - 2 * t, 0.02), M["floor"])

    wx = W / 2 - t / 2
    wy_s = SOUTH + t / 2
    wy_n = NORTH - t / 2
    z0 = KNEE + 0.04
    # side walls: posts + glass (east / west)
    n_side = 5
    for sx in (-1, 1):
        ys = [wy_s + (wy_n - wy_s) * i / n_side for i in range(n_side + 1)]
        for y in ys:
            beam(mb, (sx * wx, y, z0), (sx * wx, y, EAVE), POST, M["paint"])
        beam(mb, (sx * wx, wy_s, EAVE), (sx * wx, wy_n, EAVE), POST * 1.3, M["paint"])
        beam(mb, (sx * wx, wy_s, (z0 + EAVE) / 2 + 0.15), (sx * wx, wy_n, (z0 + EAVE) / 2 + 0.15), POST * 0.7,
             M["paint"])
        quad(glass, (sx * wx, wy_s, z0), (sx * wx, wy_n, z0), (sx * wx, wy_n, EAVE), (sx * wx, wy_s, EAVE), M["glass"])
    # north + south walls with gables
    for wy, south in ((wy_n, False), (wy_s, True)):
        xs = [-wx + 2 * wx * i / 6 for i in range(7)]
        for x in xs:
            if south and abs(x) < door_w / 2 + 0.01:
                continue
            beam(mb, (x, wy, z0), (x, wy, roof_z(x)), POST, M["paint"])
        beam(mb, (-wx, wy, EAVE), (wx, wy, EAVE), POST * 1.1, M["paint"])
        # gable rafters
        beam(mb, (-wx - 0.05, wy, EAVE - 0.02), (0, wy, RIDGE + 0.03), POST * 1.4, M["paint"])
        beam(mb, (wx + 0.05, wy, EAVE - 0.02), (0, wy, RIDGE + 0.03), POST * 1.4, M["paint"])
        # gable glass
        glass.add([V((-wx, wy, EAVE)), V((wx, wy, EAVE)), V((0, wy, RIDGE))], [(0, 1, 2)], M["glass"])
        if not south:
            quad(glass, (-wx, wy, z0), (wx, wy, z0), (wx, wy, EAVE), (-wx, wy, EAVE), M["glass"])
        else:
            for sx in (-1, 1):
                x0, x1 = sx * door_w / 2, sx * wx
                quad(glass, (x0, wy, z0), (x1, wy, z0), (x1, wy, EAVE), (x0, wy, EAVE), M["glass"])
    # door: frame + two glazed leaves, a fanlight above
    dz = EAVE - 0.05
    for sx in (-1, 1):
        beam(mb, (sx * door_w / 2, wy_s, 0.0), (sx * door_w / 2, wy_s, roof_z(sx * door_w / 2)), POST * 1.4,
             M["paint"])
    beam(mb, (-door_w / 2, wy_s, dz), (door_w / 2, wy_s, dz), POST * 1.3, M["paint"])
    for sx in (-1, 1):
        # each leaf: stiles, rails, a kick panel, glass, a brass handle
        x0 = sx * 0.02
        x1 = sx * (door_w / 2 - 0.03)
        yy = wy_s - 0.02
        for x in (x0, x1):
            beam(mb, (x, yy, 0.02), (x, yy, dz - 0.03), 0.045, M["paint"])
        for z in (0.04, 0.5, dz - 0.04):
            beam(mb, (x0, yy, z), (x1, yy, z), 0.05, M["paint"])
        mb.box(((x0 + x1) / 2, yy, 0.27), (abs(x1 - x0), 0.03, 0.42), M["paint"], (0.95, 0.95, 0.93))
        quad(glass, (x0, yy, 0.5), (x1, yy, 0.5), (x1, yy, dz - 0.04), (x0, yy, dz - 0.04), M["glass"])
        mb.box((sx * 0.07, yy - 0.03, 0.95), (0.02, 0.03, 0.12), M["brass"])
    # step
    mb.box((0, SOUTH - 0.12, 0.05), (door_w + 0.2, 0.3, 0.1), M["stone"], (0.95, 0.95, 0.92))
    # roof: rafters, ridge, glazing (east + west slopes)
    n_raf = 6
    for i in range(n_raf + 1):
        y = wy_s + (wy_n - wy_s) * i / n_raf
        for sx in (-1, 1):
            beam(mb, (sx * (wx + 0.05), y, EAVE - 0.02), (0, y, RIDGE + 0.02), POST, M["paint"])
    beam(mb, (0, wy_s - 0.08, RIDGE + 0.03), (0, wy_n + 0.08, RIDGE + 0.03), POST * 1.6, M["paint"])
    for sx in (-1, 1):
        quad(glass, (sx * (wx + 0.05), wy_s, EAVE), (sx * (wx + 0.05), wy_n, EAVE), (0, wy_n, RIDGE),
             (0, wy_s, RIDGE), M["roofglass"])
        # gutter
        mb.tube([V((sx * (wx + 0.09), wy_s - 0.06, EAVE - 0.03)), V((sx * (wx + 0.09), wy_n + 0.06, EAVE - 0.03))],
                [0.04, 0.04], M["paint"], sides=8)
    # an open roof vent on the east slope
    vy0, vy1 = -0.2, 0.45
    hinge_x = 0.15
    vx = wx * 0.55
    vz = roof_z(vx)
    lift = V((0, 0, 0.18))
    a = V((hinge_x, vy0, roof_z(hinge_x) + 0.03))
    b = V((hinge_x, vy1, roof_z(hinge_x) + 0.03))
    c = V((vx, vy1, vz + 0.03)) + lift
    d = V((vx, vy0, vz + 0.03)) + lift
    for p, q in ((a, b), (b, c), (c, d), (d, a)):
        beam(mb, p, q, 0.04, M["paint"])
    quad(glass, a, b, c, d, M["roofglass"])
    beam(mb, (vx, (vy0 + vy1) / 2, vz), (vx, (vy0 + vy1) / 2, vz + 0.2), 0.015, M["iron"])
    # ridge cresting + finials
    n_c = 22
    for i in range(n_c + 1):
        y = wy_s + (wy_n - wy_s) * i / n_c
        h = 0.08 if i % 2 else 0.12
        beam(mb, (0, y, RIDGE + 0.06), (0, y, RIDGE + 0.06 + h), 0.012, M["iron"])
        if i % 2 == 0:
            mb.ellipsoid((0, y, RIDGE + 0.06 + h + 0.015), (0.018, 0.018, 0.018), M["iron"], segs=6, rings=4)
    beam(mb, (0, wy_s, RIDGE + 0.15), (0, wy_n, RIDGE + 0.15), 0.012, M["iron"])
    for y in (wy_s - 0.06, wy_n + 0.06):
        mb.tube([V((0, y, RIDGE)), V((0, y, RIDGE + 0.3))], [0.025, 0.012], M["paint"], sides=8)
        mb.ellipsoid((0, y, RIDGE + 0.33), (0.04, 0.04, 0.05), M["paint"], segs=10, rings=6)
        mb.tube([V((0, y, RIDGE + 0.36)), V((0, y, RIDGE + 0.5))], [0.012, 0.002], M["paint"], sides=6)
    house = mb.build()
    gl = glass.build()
    return [house, gl]


def build_inside(M):
    """What you see through the glass: staging benches with pots, a citrus tree,
    hop bines on strings."""
    rng = C.rng_for("inside")
    mb = C.MB("Inside")
    t = 0.2
    for sx in (-1, 1):
        x = sx * (W / 2 - t - 0.3)
        mb.box((x, 0.1, 0.72), (0.55, D - 1.2, 0.04), M["bench"], (1, 1, 1))
        for yy in (-0.8, 0.95):
            for dx in (-0.22, 0.22):
                mb.box((x + dx, yy, 0.36), (0.04, 0.04, 0.72), M["bench"], (0.8, 0.8, 0.8))
        for k in range(8):
            y = -0.85 + k * 0.25
            px = x + (rng.random() - 0.5) * 0.25
            mb.tube([V((px, y, 0.74)), V((px, y, 0.86))], [0.05, 0.065], M["terracotta"], C.jitter_col(rng, 1, 0.1, 0.03),
                    sides=10)
            mb.ellipsoid((px, y, 0.86), (0.06, 0.06, 0.01), M["soil"], segs=8, rings=3)
            for j in range(7):
                d = V((math.cos(j * 0.9 + k), math.sin(j * 0.9 + k), 0.8))
                C.add_leaf(mb, V((px, y, 0.86)), d, 0.08 + rng.random() * 0.05, 0.03, M["leaf"], C.jitter_col(rng),
                           "ovate", droop=0.3, nu=2, nv=4)
    # hop bines up strings along the north glass
    for i, x in enumerate((-0.9, -0.3, 0.3, 0.9)):
        P.gen_hop(mb, P._m(), "mature" if i % 2 == 0 else "flowering", V((x, NORTH - 0.45, 0.0)),
                  V((x, NORTH - 0.45, EAVE + 0.4)), C.rng_for("exthop", i), M["leaf"],
                  C.mat_basic("HopCone", "#b8d46a", rough=0.6, vcol=True, sheen=0.3))
    # a potted citrus in the middle
    mb.tube([V((0.0, 0.1, 0.0)), V((0.0, 0.1, 0.42))], [0.2, 0.25], M["terracotta"], (1, 1, 1), sides=14)
    spec = dict(P.SPECIES["orange"], h=1.55, crown=0.48)
    P.gen_tree(mb, P._m(), spec, "ripe", V((0.0, 0.1, 0.42)), C.rng_for("ext_orange"))
    return [mb.build()]


def build_outside_props(M):
    rng = C.rng_for("props")
    mb = C.MB("Props")
    # rain barrel at the south-east corner, fed by a downpipe from the gutter
    bx, by = W / 2 + 0.12, SOUTH + 0.42
    mb.tube([V((bx, by, 0.0)), V((bx, by, 0.35)), V((bx, by, 0.7))], [0.26, 0.29, 0.26], M["barrel"],
            (1, 1, 1), sides=16)
    for z in (0.12, 0.58):
        mb.tube([V((bx, by, z - 0.02)), V((bx, by, z + 0.02))], [0.285, 0.285], M["hoop"], sides=16)
    mb.ellipsoid((bx, by, 0.69), (0.24, 0.24, 0.01), M["water"], segs=16, rings=3)
    mb.tube([V((W / 2 + 0.09, by + 0.05, EAVE - 0.05)), V((W / 2 + 0.09, by + 0.05, 0.85)),
             V((bx - 0.05, by, 0.75))], [0.03, 0.03, 0.03], M["paint"], sides=8)
    # stacked terracotta pots + a planted pot by the door
    px, py = -0.78, SOUTH - 0.22
    for k in range(4):
        mb.tube([V((px, py, 0.06 * k)), V((px, py, 0.06 * k + 0.2))], [0.11, 0.14], M["terracotta"],
                C.jitter_col(rng, 1, 0.08, 0.02), sides=12)
    qx, qy = 0.78, SOUTH - 0.22
    mb.tube([V((qx, qy, 0.0)), V((qx, qy, 0.3))], [0.14, 0.18], M["terracotta"], (1, 1, 1), sides=12)
    P.gen_shrub(mb, P._m(), dict(P.SPECIES["rose_hip"], h=0.55, w=0.22, n=1), "growing", V((qx, qy, 0.28)),
                C.rng_for("doorrose"))
    return [mb.build()]


def build_ground(M):
    """Flagstones from the door down to the path (z = 0, under the player)."""
    rng = C.rng_for("path")
    mb = C.MB("Path")
    y = SOUTH - 0.33
    while y > SOUTH - 1.2:
        for x in (-0.28, 0.28):
            s = 0.42 + rng.random() * 0.08
            mb.box((x + (rng.random() - 0.5) * 0.05, y, 0.008), (s, 0.3 + rng.random() * 0.06, 0.016), M["stone"],
                   C.jitter_col(rng, 1, 0.1, 0.02), rot_z=(rng.random() - 0.5) * 0.12)
        y -= 0.36
    mb.box((0, SOUTH - 0.33, 0.02), (0.7, 0.3, 0.012), M["mat"])
    return [mb.build()]


def build(meta, out_dir):
    C.reset()
    C.set_samples(96)
    M = mats()
    house = build_house(M) + build_inside(M) + build_outside_props(M)
    ground = build_ground(M)
    catcher = C.shadow_plane(-W - 2, -D - 2, W + 4, D + 4)
    # one frame for both passes, big enough for the long shadows
    fr = None
    w, h, a = C.frame(margin_px=6, shadow_rect=(-W - 2, -D - 2, W + 4, D + 4))
    sc = bpy.context.scene
    fixed_cam = (sc.camera.location.copy(), sc.camera.data.ortho_scale, sc.render.resolution_x, sc.render.resolution_y)
    # pass 1: the building (no ground, no catcher)
    for ob in ground + [catcher]:
        ob.hide_render = True
    C.render(os.path.join(out_dir, "exterior", "greenhouse_ext.png"))
    meta.put("greenhouse_ext", w, h, a)
    # pass 2: ground + shadows; the building only casts
    for ob in ground + [catcher]:
        ob.hide_render = False
    for ob in house:
        ob.visible_camera = False
        ob.visible_glossy = False
        ob.visible_diffuse = False
        ob.visible_transmission = False
    C.render(os.path.join(out_dir, "exterior", "greenhouse_ext_ground.png"))
    meta.put("greenhouse_ext_ground", w, h, a)
