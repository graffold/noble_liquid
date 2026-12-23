"""Sour Warehouse coolships + foeders at real size, one set per brewhouse size.

A coolship batch fills one foeder, so both come in the brewhouse sizes
(5 / 15 / 30 / 50 / 100 / 250 BBL; SourVesselSpec in the game). Same house look
as the other sour-warehouse sprites (assets/sour_equipment/):
  · straight-on orthographic view; after a vertical stretch the FLOOR is 1:1
    and heights draw ×0.739 (camera elevation atan(1/0.739) ≈ 53.5°)
  · 1 ft = 50/3 game px (the brewery's 3-ft tiles), rendered at 2×
  · transparent, with a soft shadow; anchor = the footprint centre
Real sizes (ft), so they sit right next to the FVs and brewhouses:
  foeder   = oak, base diameter × height (≈15% headspace)
  coolship = open copper pan, length × depth, ~1 ft of wort, on a steel frame

Frames: foeder idle + run×8 (wild ferment: blow-off tube bubbling into a pail);
coolship idle (empty) + hot×8 (steaming wort, its first night) + run×8 (the
wild yeast woke overnight: foam islands + bubbles).

Run (Blender 4.x/5.x, or `pip install bpy`):
  blender -b --factory-startup -P tools/blender/build_sour_vessels.py -- [outdir] [sizes...]
  python tools/blender/build_sour_vessels.py [outdir] [sizes...]      (with bpy)
Writes <kind>_<bbl>_<state>[_<i>].png and sour_vessels_meta.json.
"""
from __future__ import annotations

import json
import math
import os
import random
import sys

import bpy
from mathutils import Vector

# ─── setup ────────────────────────────────────────────────────────────────────
def _args() -> list:
    if "--" in sys.argv:
        return sys.argv[sys.argv.index("--") + 1:]
    return sys.argv[1:]

ARGS = _args()
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.abspath(ARGS[0]) if ARGS else os.path.join(HERE, "..", "..", "assets", "sour_equipment")
SIZES = [int(a) for a in ARGS[1:]] or [5, 15, 30, 50, 100, 250]
os.makedirs(OUT, exist_ok=True)

PX_PER_FT = 50.0 / 3.0          # game px per foot (BrewhouseLayout.PX_PER_TILE / 3)
RENDER_SCALE = 2.0              # sprites are drawn at 0.5 in game
S = PX_PER_FT * RENDER_SCALE    # image px per ft (floor, after the stretch)
HEIGHT_K = 0.739                # heights on screen (floor = 1.0)
ELEV = math.atan(1.0 / HEIGHT_K)  # camera elevation above the floor
STRETCH = 1.0 / math.sin(ELEV)  # vertical stretch that makes the floor 1:1
MARGIN = 6                      # px of empty border
FRAMES = 8
STEAM_RISE = 1.4                # ft the coolship's steam climbs over a loop
SAMPLES = 24

## Keep in step with SourVesselSpec.FOEDER_FT / COOLSHIP_FT in the game.
FOEDER_FT = {5: (3.0, 4.0), 15: (4.2, 5.5), 30: (5.2, 7.0), 50: (6.0, 8.5), 100: (7.6, 10.5), 250: (10.2, 14.0)}
## The blending tank: stainless, the brewery's bright-tank sizes (VesselFactory._bbt_geo):
## diameter × overall height (ft). Keep in step with SourVesselSpec.BLEND_FT.
BLEND_FT = {15: (3.95, 9.7), 30: (4.6, 13.3), 50: (5.3, 16.2), 100: (6.4, 21.5), 250: (9.9, 23.2)}
COOLSHIP_FT = {5: (6.5, 3.2), 15: (11.3, 5.5), 30: (16.0, 7.8), 50: (20.6, 10.0), 100: (29.2, 14.2), 250: (46.2, 22.4)}

## Fittings are people-sized, so they don't grow with the foeder: an oval
## manway door ~18 × 13 in, a ~1 ft sight dome on top.
MANWAY_W = 1.5
MANWAY_H = 1.1
MANWAY_TOP_R = 0.5
SUN_DIR = Vector((0.7, 0.35, -0.9)).normalized()   # light from front-left: shadow falls back-right
## Foeders follow the original foeder sprite: a higher, softer sun (shorter shadow).
FOEDER_SUN = Vector((0.42, 0.28, -1.0)).normalized()

def reset(sun_dir: Vector = None) -> None:
    global SUN_DIR
    if sun_dir is not None:
        SUN_DIR = sun_dir
    bpy.ops.wm.read_factory_settings(use_empty=True)
    import addon_utils
    addon_utils.enable("cycles", default_set=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = True
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("W")
    w.use_nodes = True
    bg = w.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (0.62, 0.64, 0.68, 1.0)
    bg.inputs["Strength"].default_value = 0.35
    sc.world = w
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.4
    sun.data.angle = math.radians(10)
    sun.rotation_euler = SUN_DIR.to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(sun)
    MATS.clear()

MATS: dict = {}
def mat(name: str, color, rough=0.55, metal=0.0, alpha=1.0, emit=0.0):
    if name in MATS:
        return MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*color, 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if alpha < 1.0:
        b.inputs["Alpha"].default_value = alpha
    if emit > 0.0:
        b.inputs["Emission Color"].default_value = (*color, 1.0)
        b.inputs["Emission Strength"].default_value = emit
    MATS[name] = m
    return m

STAVES = [24]

def stave_mat(name: str, color):
    """Oak with a thin dark seam between staves: angle round the foeder → a
    line every 1/STAVES of a turn."""
    if name in MATS:
        return MATS[name]
    m = mat(name + "_b", color, 0.62)
    m.name = name
    nt = m.node_tree
    b = nt.nodes.get("Principled BSDF")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    at = nt.nodes.new("ShaderNodeMath"); at.operation = "ARCTAN2"
    mul = nt.nodes.new("ShaderNodeMath"); mul.operation = "MULTIPLY"
    mul.inputs[1].default_value = STAVES[0] / math.tau
    fr = nt.nodes.new("ShaderNodeMath"); fr.operation = "FRACT"
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    e = ramp.color_ramp.elements
    e[0].position = 0.0; e[0].color = (0.16, 0.10, 0.06, 1)
    e[1].position = 0.06; e[1].color = (*color, 1)
    ramp.color_ramp.interpolation = "CONSTANT"
    L = nt.links
    L.new(tc.outputs["Object"], sep.inputs["Vector"])
    L.new(sep.outputs["Y"], at.inputs[0])
    L.new(sep.outputs["X"], at.inputs[1])
    L.new(at.outputs["Value"], mul.inputs[0])
    L.new(mul.outputs["Value"], fr.inputs[0])
    L.new(fr.outputs["Value"], ramp.inputs["Fac"])
    L.new(ramp.outputs["Color"], b.inputs["Base Color"])
    MATS[name] = m
    return m

def M(key):
    return {
        "oak":      lambda: stave_mat("Oak", (0.58, 0.39, 0.21)),
        "oak2":     lambda: stave_mat("Oak2", (0.54, 0.36, 0.19)),
        "oak_top":  lambda: mat("OakTop", (0.60, 0.42, 0.24), 0.62),
        "hoop":     lambda: mat("Hoop", (0.09, 0.09, 0.10), 0.45, 0.8),
        "steel":    lambda: mat("Steel", (0.70, 0.72, 0.75), 0.28, 1.0),
        "black":    lambda: mat("Black", (0.05, 0.05, 0.06), 0.5, 0.6),
        "red":      lambda: mat("Red", (0.80, 0.08, 0.06), 0.4),
        "glass":    lambda: mat("Glass", (0.92, 0.93, 0.95), 0.12),
        "copper":   lambda: mat("Copper", (0.74, 0.42, 0.22), 0.3, 0.9),
        "wood":     lambda: mat("Wood", (0.42, 0.26, 0.15), 0.65),
        "wort_hot": lambda: mat("WortHot", (0.42, 0.19, 0.05), 0.12),
        "wort":     lambda: mat("Wort", (0.22, 0.12, 0.05), 0.1),
        "foam":     lambda: mat("Foam", (0.86, 0.77, 0.58), 0.75),
        "steam":    lambda: mat("Steam", (1.0, 1.0, 1.0), 0.9, alpha=0.08),
        "bucket":   lambda: mat("Bucket", (0.88, 0.88, 0.86), 0.5),
        "water":    lambda: mat("Water", (0.55, 0.62, 0.55), 0.1),
        "tube":     lambda: mat("Tube", (0.85, 0.88, 0.90), 0.25, alpha=0.6),
        "band":     lambda: mat("Band", (0.62, 0.36, 0.72), 0.35, 0.4),
        "grey":     lambda: mat("Grey", (0.22, 0.23, 0.25), 0.5, 0.5),
        "motor":    lambda: mat("Motor", (0.34, 0.52, 0.56), 0.45, 0.3),
        "lamp_off": lambda: mat("LampOff", (0.20, 0.32, 0.30), 0.3),
        "lamp_on":  lambda: mat("LampOn", (0.30, 1.0, 0.85), 0.3, emit=6.0),
    }[key]()

def put(obj, m=None):
    if m is not None:
        obj.data.materials.clear()
        obj.data.materials.append(m)
    return obj

def box(cx, cy, z0, sx, sy, sz, m):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(cx, cy, z0 + sz / 2.0))
    o = bpy.context.object
    o.scale = (sx, sy, sz)
    return put(o, m)

def cyl(cx, cy, z0, r, h, m, verts=32, r2=None, rot=None, fill="NGON"):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=r if r2 is None else r2, depth=h,
                                    location=(cx, cy, z0 + h / 2.0), end_fill_type=fill)
    o = bpy.context.object
    if rot is not None:
        o.rotation_euler = rot
    bpy.ops.object.shade_smooth()
    return put(o, m)

def sphere(cx, cy, cz, r, m, sz=1.0, segments=16, rings=8):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=rings, radius=r, location=(cx, cy, cz))
    o = bpy.context.object
    o.scale = (1.0, 1.0, sz)
    bpy.ops.object.shade_smooth()
    return put(o, m)

def shadow_floor(extent: float) -> None:
    bpy.ops.mesh.primitive_plane_add(size=extent * 4.0, location=(0, 0, 0))
    p = bpy.context.object
    p.is_shadow_catcher = True
    p.name = "Floor"

def steam_mat(frame: int, H: float):
    """White volume: Noise (rising with the frame) × a fade toward the top."""
    m = bpy.data.materials.new("Steam%d" % frame)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    vol = nt.nodes.new("ShaderNodeVolumePrincipled")
    vol.inputs["Color"].default_value = (1, 1, 1, 1)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Location"].default_value = (0.0, 0.0, -STEAM_RISE * frame / FRAMES)
    nz = nt.nodes.new("ShaderNodeTexNoise")
    nz.inputs["Scale"].default_value = 0.9
    nz.inputs["Detail"].default_value = 3.0
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.48
    ramp.color_ramp.elements[1].position = 0.72
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    fade = nt.nodes.new("ShaderNodeMapRange")
    fade.inputs["From Min"].default_value = -H / 2
    fade.inputs["From Max"].default_value = H / 2
    fade.inputs["To Min"].default_value = 1.0
    fade.inputs["To Max"].default_value = 0.0
    mul = nt.nodes.new("ShaderNodeMath"); mul.operation = "MULTIPLY"
    mul2 = nt.nodes.new("ShaderNodeMath"); mul2.operation = "MULTIPLY"
    mul2.inputs[1].default_value = 0.5
    L = nt.links
    L.new(tc.outputs["Object"], mp.inputs["Vector"])
    L.new(mp.outputs["Vector"], nz.inputs["Vector"])
    L.new(nz.outputs["Fac"], ramp.inputs["Fac"])
    L.new(tc.outputs["Object"], sep.inputs["Vector"])
    L.new(sep.outputs["Z"], fade.inputs["Value"])
    L.new(ramp.outputs["Color"], mul.inputs[0])
    L.new(fade.outputs["Result"], mul.inputs[1])
    L.new(mul.outputs["Value"], mul2.inputs[0])
    L.new(mul2.outputs["Value"], vol.inputs["Density"])
    L.new(vol.outputs["Volume"], out.inputs["Volume"])
    return m

# ─── framing (fixed per size, so frames line up) ──────────────────────────────
FWD = Vector((0.0, math.cos(ELEV), -math.sin(ELEV)))
RIGHT = Vector((1.0, 0.0, 0.0))
UP = Vector((0.0, math.sin(ELEV), math.cos(ELEV)))

def _points(objs) -> list:
    pts = []
    for o in objs:
        if o.type != "MESH" or o.name.startswith("Floor"):
            continue
        for c in o.bound_box:
            p = o.matrix_world @ Vector(c)
            pts.append(p)
            if p.z > 0.01:   # its shadow on the floor
                pts.append(p + SUN_DIR * (p.z / -SUN_DIR.z) * 0.9)
    return pts

def frame_camera(extra_pts=()) -> dict:
    sc = bpy.context.scene
    pts = _points(sc.objects) + list(extra_pts)
    us = [p.dot(RIGHT) for p in pts]
    vs = [p.dot(UP) for p in pts]
    u0, u1, v0, v1 = min(us), max(us), min(vs), max(vs)
    rx = int(math.ceil((u1 - u0) * S)) + 2 * MARGIN
    ry = int(math.ceil((v1 - v0) * S / STRETCH * STRETCH))   # raw vertical px (stretched later)
    ry = int(math.ceil((v1 - v0) * S)) + 2 * MARGIN
    cam = bpy.data.objects.get("Cam")
    if cam is None:
        cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
        sc.collection.objects.link(cam)
    cam.data.type = "ORTHO"
    cam.data.sensor_fit = "HORIZONTAL"
    cam.data.ortho_scale = rx / S
    cam.data.clip_end = 1000.0
    uc = (u0 + u1) / 2.0
    vc = (v0 + v1) / 2.0
    cam.location = RIGHT * uc + UP * vc - FWD * 200.0
    cam.rotation_euler = (math.pi / 2.0 - ELEV, 0.0, 0.0)
    sc.camera = cam
    sc.render.resolution_x = rx
    sc.render.resolution_y = ry
    sc.render.resolution_percentage = 100
    # the footprint centre (world origin) in the FINAL (stretched) image
    ax = (0.0 - u0) * S + MARGIN
    ay_raw = (v1 - 0.0) * S + MARGIN
    final_h = int(round(ry * STRETCH))
    return {"w": rx, "h": final_h, "anchor": [round(ax, 2), round(ay_raw * STRETCH, 2)], "raw_h": ry}

def render(path: str, fr: dict) -> None:
    sc = bpy.context.scene
    tmp = path + ".raw.png"
    sc.render.filepath = tmp
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(tmp)
    img.scale(fr["w"], fr["h"])
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    os.remove(tmp)
    print("  wrote", os.path.basename(path))

def clear_tag(tag: str) -> None:
    for o in list(bpy.data.objects):
        if o.get("tag") == tag:
            bpy.data.objects.remove(o, do_unlink=True)

def tagged(o, tag: str):
    o["tag"] = tag
    return o

# ─── foeder ──────────────────────────────────────────────────────────────────
def build_foeder(bbl: int):
    dia, h = FOEDER_FT[bbl]
    r0 = dia / 2.0
    r1 = r0 * 0.88                       # tapered: narrower at the top
    stand = 0.35 + 0.03 * dia
    # stand: black steel cradle
    for sx in (-1, 1):
        box(sx * r0 * 0.55, 0, 0, 0.18 + 0.02 * dia, dia * 0.95, stand, M("black"))
    box(0, -r0 * 0.6, stand - 0.12, dia * 1.0, 0.14, 0.12, M("black"))
    box(0, r0 * 0.6, stand - 0.12, dia * 1.0, 0.14, 0.12, M("black"))
    # staves: a tapered cylinder, alternating oak shades per stave
    # (open-ended + given wall thickness, so the staves stand up past the lid
    # as a rim — the "chime" — that throws its shadow across the top)
    n = max(18, int(dia * 6))
    STAVES[0] = n
    MATS.pop("Oak", None)
    body = cyl(0, 0, stand, r0, h, M("oak"), verts=64, r2=r1, fill="NOTHING")
    sol = body.modifiers.new("Wall", "SOLIDIFY")
    sol.thickness = 0.12 + 0.02 * dia     # a broad stave top, like the original
    sol.offset = -1.0                    # inward
    # lid, just below the stave tops (the original's shallow chime)
    chime = 0.1 + 0.02 * dia
    lid_z = stand + h - chime
    cyl(0, 0, lid_z - 0.08, r1 * 0.99, 0.08, M("oak_top"), verts=48)
    # hoops
    nh = 4 + int(h / 2.2)
    for i in range(nh):
        t = 0.06 + 0.86 * i / (nh - 1)
        r = r0 + (r1 - r0) * t
        cyl(0, 0, stand + h * t - 0.11, r + 0.035, 0.22, M("hoop"), verts=48, r2=r + 0.035 - (r0 - r1) * 0.22 / h, fill="NOTHING")
    # top: glass sight dome + a bung fitting (where the blow-off tube goes)
    # (fittings are people-sized: the same on every foeder, user 12-21)
    dome_r = min(MANWAY_TOP_R, r1 * 0.3)
    sphere(r1 * 0.32, r1 * 0.15, lid_z, dome_r, M("glass"), 0.45)
    box(-r1 * 0.35, -r1 * 0.2, lid_z, 0.18, 0.18, 0.2, M("steel"))
    # front: oval stainless door, sample valve, racking valve with a red handle
    front = -r0 * 0.985
    dw = min(MANWAY_W, dia * 0.45)          # the door: one size for every foeder
    dh = dw * (MANWAY_H / MANWAY_W)
    zd = stand + min(0.25 + dh / 2.0 + 0.35, h * 0.4)
    door = cyl(0, front - 0.02, zd - 0.05, dw / 2.0, 0.1, M("steel"), verts=40, rot=(math.pi / 2, 0, 0))
    door.location = (0, front - 0.03, zd)
    door.scale = (1.0, dh / dw, 1.0)
    cyl(0, front - 0.1, zd, 0.12, 0.14, M("black"), verts=16, rot=(math.pi / 2, 0, 0)).location = (0, front - 0.1, zd)
    vz = stand + 0.18
    cyl(0, front - 0.2, vz, 0.08, 0.35, M("steel"), verts=16, rot=(math.pi / 2, 0, 0)).location = (0, front - 0.18, vz)
    box(0.12, front - 0.38, vz - 0.03, 0.32, 0.06, 0.06, M("red"))
    sv = cyl(-r0 * 0.55, front, stand + h * 0.5, 0.05, 0.25, M("steel"), verts=12, rot=(math.pi / 2, 0, 0))
    sv.location = (-r0 * 0.58, -r0 * 0.83 - 0.1, stand + h * 0.5)
    shadow_floor(dia * 3.0)
    return {"dia": dia, "h": h, "stand": stand, "r1": r1, "lid_z": lid_z}

def foeder_blowoff(info: dict, frame: int):
    """A blow-off tube from the bung down into a pail of sanitiser, bubbling."""
    tag = "anim"
    clear_tag(tag)
    r1, h, st = info["r1"], info["h"], info["stand"]
    top = Vector((-r1 * 0.35, -r1 * 0.2, info["lid_z"] + 0.2))
    pail = Vector((-info["dia"] / 2.0 - 0.55, -info["dia"] * 0.15, 0.0))
    # tube: a few straight runs (up over the rim, over, down)
    up = Vector((top.x, top.y, st + h + 0.35))
    over = Vector((pail.x, top.y, up.z))
    for a, b in ((top, up), (up, over), (over, pail + Vector((0, 0, 0.7)))):
        d = b - a
        L = d.length
        bpy.ops.mesh.primitive_cylinder_add(vertices=10, radius=0.05, depth=L, location=(a + b) / 2.0)
        o = bpy.context.object
        o.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
        tagged(put(o, M("tube")), tag)
    tagged(cyl(pail.x, pail.y, 0, 0.42, 0.85, M("bucket"), verts=24, r2=0.48), tag)
    tagged(cyl(pail.x, pail.y, 0.74, 0.44, 0.02, M("water"), verts=24), tag)
    if frame >= 0:
        rnd = random.Random(1000 + frame)
        for i in range(7):
            ph = (frame / FRAMES + i / 7.0) % 1.0
            ang = rnd.random() * math.tau
            rr = 0.08 + 0.25 * ph
            tagged(sphere(pail.x + math.cos(ang) * rr, pail.y + math.sin(ang) * rr, 0.77 + 0.02 * ph,
                          0.05 + 0.07 * (1.0 - ph), M("foam"), 0.6), tag)

def do_foeder(bbl: int, meta: dict) -> None:
    print("foeder", bbl)
    reset(FOEDER_SUN)
    info = build_foeder(bbl)
    foeder_blowoff(info, 0)          # frame with the tube + pail in view
    fr = frame_camera()
    render(os.path.join(OUT, "foeder_%d_idle.png" % bbl), fr)    # idle: quietly souring (pail sits still)
    for i in range(FRAMES):
        foeder_blowoff(info, i)
        render(os.path.join(OUT, "foeder_%d_run_%d.png" % (bbl, i)), fr)
    meta["foeder_%d" % bbl] = {"w": fr["w"], "h": fr["h"], "anchor": fr["anchor"], "frames": FRAMES,
                               "foot_ft": [info["dia"], info["dia"]], "height_ft": info["h"]}

# ─── coolship ────────────────────────────────────────────────────────────────
def build_coolship(bbl: int):
    L, W = COOLSHIP_FT[bbl]
    leg_h = 2.2 + 0.02 * W
    depth = 1.15
    wall = 0.09
    z = leg_h
    # steel frame + legs (a leg every ~8 ft along)
    nl = max(2, int(math.ceil(L / 8.0)) + 1)
    for i in range(nl):
        x = -L / 2 + 0.25 + (L - 0.5) * i / (nl - 1)
        for y in (-W / 2 + 0.25, W / 2 - 0.25):
            box(x, y, 0, 0.22, 0.22, leg_h, M("black"))
    for y in (-W / 2 + 0.25, W / 2 - 0.25):
        box(0, y, 0.45, L - 0.4, 0.12, 0.12, M("black"))
    box(0, 0, leg_h - 0.18, L, W, 0.18, M("black"))      # the deck under the pan
    # pan: copper floor + walls (wood clad outside)
    box(0, 0, z, L, W, 0.06, M("copper"))
    for sy in (-1, 1):
        box(0, sy * (W / 2 - wall / 2), z, L, wall, depth, M("copper"))
        box(0, sy * (W / 2 + 0.03), z - 0.05, L + 0.12, 0.06, depth + 0.05, M("wood"))
    for sx in (-1, 1):
        box(sx * (L / 2 - wall / 2), 0, z, wall, W, depth, M("copper"))
        box(sx * (L / 2 + 0.03), 0, z - 0.05, 0.06, W + 0.12, depth + 0.05, M("wood"))
    # copper rim
    for sy in (-1, 1):
        box(0, sy * W / 2, z + depth, L + 0.16, 0.16, 0.05, M("copper"))
    for sx in (-1, 1):
        box(sx * L / 2, 0, z + depth, 0.16, W + 0.16, 0.05, M("copper"))
    # front: a brass name plate + the racking valve (red handle) at the centre
    box(-L * 0.32, -W / 2 - 0.07, z + depth * 0.35, min(1.6, L * 0.12), 0.03, 0.35, M("copper"))
    o = cyl(0, 0, 0, 0.09, 0.5, M("steel"), verts=16, rot=(math.pi / 2, 0, 0))
    o.location = (0, -W / 2 - 0.25, z + 0.12)
    box(0.18, -W / 2 - 0.5, z + 0.08, 0.42, 0.07, 0.07, M("red"))
    shadow_floor(max(L, W) * 2.0)
    return {"L": L, "W": W, "z": z, "depth": depth}

def coolship_fill(info: dict, state: str, frame: int) -> None:
    tag = "anim"
    clear_tag(tag)
    if state == "idle":
        return
    L, W, z = info["L"], info["W"], info["z"]
    lz = z + 0.06 + 0.9
    w = tagged(box(0, 0, lz - 0.02, L - 0.2, W - 0.2, 0.02, M("wort_hot" if state == "hot" else "wort")), tag)
    rnd = random.Random(7 + (frame if state == "hot" else 100))
    if state == "hot":
        # steam: a noise-driven volume over the pan, drifting up a loop's worth
        H = STEAM_RISE + 0.6
        o = box(0, 0, lz, L - 0.3, W - 0.3, H, steam_mat(frame, H))
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        o.visible_shadow = False
        tagged(o, tag)
        return
    # run: foam islands (fixed) + bubbles popping (per frame)
    islands = max(4, int(L * W / 5.0))
    base = random.Random(42)
    for i in range(min(islands, 90)):
        cx = base.uniform(-L / 2 + 0.6, L / 2 - 0.6)
        cy = base.uniform(-W / 2 + 0.5, W / 2 - 0.5)
        for k in range(base.randint(4, 9)):
            r = base.uniform(0.08, 0.2)
            drift = 0.04 * math.sin((frame / FRAMES) * math.tau + i)
            tagged(sphere(cx + base.uniform(-0.4, 0.4) + drift, cy + base.uniform(-0.28, 0.28), lz + 0.01, r, M("foam"), 0.22), tag)
    pr = random.Random(900 + frame)
    for i in range(min(int(L * W / 2.5), 120)):
        tagged(sphere(pr.uniform(-L / 2 + 0.3, L / 2 - 0.3), pr.uniform(-W / 2 + 0.3, W / 2 - 0.3), lz + 0.02,
                      pr.uniform(0.03, 0.08), M("foam"), 0.6), tag)

def do_coolship(bbl: int, meta: dict) -> None:
    print("coolship", bbl)
    reset()
    info = build_coolship(bbl)
    L, W, top = info["L"], info["W"], info["z"] + info["depth"] + STEAM_RISE + 0.8
    fr = frame_camera([Vector((x, y, top)) for x in (-L / 2, L / 2) for y in (-W / 2, W / 2)])   # room for the steam
    coolship_fill(info, "idle", 0)
    render(os.path.join(OUT, "coolship_%d_idle.png" % bbl), fr)
    for st in ("hot", "run"):
        for i in range(FRAMES):
            coolship_fill(info, st, i)
            render(os.path.join(OUT, "coolship_%d_%s_%d.png" % (bbl, st, i)), fr)
    meta["coolship_%d" % bbl] = {"w": fr["w"], "h": fr["h"], "anchor": fr["anchor"], "frames": FRAMES,
                                 "foot_ft": [info["L"], info["W"]], "height_ft": info["z"] + info["depth"]}

# ─── blending tank ───────────────────────────────────────────────────────────
def build_blend_tank(bbl: int):
    dia, H = BLEND_FT[bbl]
    r = dia / 2.0
    leg = 1.1 + 0.04 * dia
    dome = r * 0.42
    body_h = H - leg - dome
    for sx in (-1, 1):
        for sy in (-1, 1):
            box(sx * r * 0.62, sy * r * 0.62, 0, 0.16, 0.16, leg + 0.3, M("steel"))
    cyl(0, 0, leg - 0.25, r * 0.55, 0.3, M("steel"), verts=48, r2=r)       # short cone bottom
    cyl(0, 0, leg + 0.05, r, body_h, M("steel"), verts=64)
    z_top = leg + 0.05 + body_h
    top = sphere(0, 0, z_top, r, M("steel"), dome / r, segments=64, rings=24)   # dished top
    def dome_z(x, y):   # the dome's surface height above (x, y)
        rho = min(math.hypot(x, y) / r, 0.999)
        return z_top + dome * math.sqrt(1.0 - rho * rho)
    # jacket ribs + the purple band
    for i in range(6):
        z = leg + body_h * (0.28 + 0.09 * i)
        cyl(0, 0, z, r + 0.03, 0.07, M("steel"), verts=64, fill="NOTHING")
    cyl(0, 0, leg + body_h * 0.47, r + 0.035, 0.16, M("band"), verts=64, fill="NOTHING")
    # top: a people-sized manway + the agitator motor
    mx, my = -r * 0.35, -r * 0.1
    zt = dome_z(mx, my) + 0.1              # a raised collar, the same size on every tank
    cyl(mx, my, zt - 0.35, MANWAY_TOP_R * 1.15, 0.4, M("steel"), verts=40)
    cyl(mx, my, zt + 0.05, MANWAY_TOP_R * 1.0, 0.04, M("grey"), verts=40)
    box(mx, my, zt + 0.09, MANWAY_TOP_R * 1.3, 0.12, 0.06, M("steel"))
    mz = dome_z(r * 0.18, r * 0.25) + 0.15
    cyl(r * 0.18, r * 0.25, mz - 0.45, 0.42, 0.6, M("steel"), verts=24)
    cyl(r * 0.18, r * 0.25, mz + 0.2, 0.36, 0.9, M("motor"), verts=24)
    # side: sight tube, sample valve, outlet with the red handle
    cyl(r * 0.72, -r * 0.72, leg + body_h * 0.1, 0.05, body_h * 0.75, M("tube"), verts=10)
    for zz in (leg + body_h * 0.1, leg + body_h * 0.85):
        box(r * 0.72, -r * 0.72, zz - 0.05, 0.14, 0.14, 0.1, M("steel"))
    sv = cyl(0, 0, 0, 0.05, 0.25, M("steel"), verts=12, rot=(math.pi / 2, 0, 0))
    sv.location = (-r * 0.45, -r * 0.92, leg + body_h * 0.25)
    o = cyl(0, 0, 0, 0.08, 0.45, M("steel"), verts=16, rot=(math.pi / 2, 0, 0))
    o.location = (0, -r * 0.8, leg - 0.1)
    box(0.15, -r * 0.8 - 0.25, leg - 0.13, 0.36, 0.06, 0.06, M("red"))
    shadow_floor(dia * 4.0)
    return {"dia": dia, "H": H, "mz": mz, "r": r}

def blend_motor(info: dict, frame: int) -> None:
    """The fan cover turns while the agitator runs; its lamp glows."""
    tag = "anim"
    clear_tag(tag)
    r, mz = info["r"], info["mz"]
    x, y, z = r * 0.18, r * 0.25, mz + 1.1
    tagged(cyl(x, y, z, 0.32, 0.04, M("grey"), verts=24), tag)
    ang = (frame / FRAMES) * (math.pi / 2.0) if frame >= 0 else 0.0   # 4 blades → a quarter turn loops
    for k in range(2):
        b = tagged(box(x, y, z + 0.04, 0.58, 0.07, 0.03, M("steel")), tag)
        b.rotation_euler = (0, 0, ang + k * math.pi / 2.0)
    tagged(sphere(x + 0.3, y - 0.25, mz + 0.55, 0.06, M("lamp_on" if frame >= 0 else "lamp_off")), tag)

def do_blend_tank(bbl: int, meta: dict) -> None:
    print("blend_tank", bbl)
    reset(FOEDER_SUN)
    info = build_blend_tank(bbl)
    blend_motor(info, 0)
    fr = frame_camera()
    blend_motor(info, -1)
    render(os.path.join(OUT, "blend_tank_%d_idle.png" % bbl), fr)
    for i in range(FRAMES):
        blend_motor(info, i)
        render(os.path.join(OUT, "blend_tank_%d_run_%d.png" % (bbl, i)), fr)
    meta["blend_tank_%d" % bbl] = {"w": fr["w"], "h": fr["h"], "anchor": fr["anchor"], "frames": FRAMES,
                                   "foot_ft": [info["dia"], info["dia"]], "height_ft": info["H"]}

def main() -> None:
    mpath = os.path.join(OUT, "sour_vessels_meta.json")
    meta = {}
    if os.path.exists(mpath):
        with open(mpath) as f:
            meta = json.load(f)
    kinds = os.environ.get("SOUR_KINDS", "foeder,coolship").split(",")
    for b in SIZES:
        if "foeder" in kinds:
            do_foeder(b, meta)
        if "coolship" in kinds:
            do_coolship(b, meta)
        if "blend_tank" in kinds and b in BLEND_FT:
            do_blend_tank(b, meta)
        with open(mpath, "w") as f:
            json.dump(meta, f, indent=1, sort_keys=True)
    print("done:", mpath)

if __name__ == "__main__":   # build_mash_cover.py borrows the helpers above
    main()
