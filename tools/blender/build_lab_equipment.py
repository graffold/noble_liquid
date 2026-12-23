"""QA lab equipment, rendered in the house look (same as the malt house machines and the
sour warehouse): straight-on orthographic view, after a vertical stretch the FLOOR is 1:1
and heights draw x0.739; 1 ft = 50/3 game px; rendered at 2x; transparent with a soft
shadow; anchor = the footprint centre. Real sizes, so they sit right next to the player.

  yeast_bank   lab fridge (glass door, racks of slant tubes) + a -80 freezer
  wort_<0..8>  the starter-wort carboy on its dolly, empty (0) to full (8)
  stir_bench   black-top lab bench: three stir plates with flasks (250 mL, 2 L, 5 L)
  microscope   black-top bench: microscope, cell counter, petri dishes, laptop

Run (Blender 4.x/5.x, or `pip install bpy`):
  blender -b --factory-startup -P tools/blender/build_lab_equipment.py -- [outdir] [names...]
  python tools/blender/build_lab_equipment.py [outdir] [names...]       (with bpy)
Writes <name>.png and qa_lab_meta.json ({name: {w, h, anchor[, frames]}}).
"""
from __future__ import annotations

import json
import math
import os
import sys

import bpy
from mathutils import Vector

def _args() -> list:
    if "--" in sys.argv:
        return sys.argv[sys.argv.index("--") + 1:]
    return sys.argv[1:]

ARGS = _args()
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.abspath(ARGS[0]) if ARGS else os.path.join(HERE, "..", "..", "assets", "qa_lab")
ONLY = ARGS[1:]
os.makedirs(OUT, exist_ok=True)

PX_PER_FT = 50.0 / 3.0
RENDER_SCALE = 2.0
S = PX_PER_FT * RENDER_SCALE
HEIGHT_K = 0.739
ELEV = math.atan(1.0 / HEIGHT_K)
STRETCH = 1.0 / math.sin(ELEV)
MARGIN = 6
SAMPLES = 32
WORT_LEVELS = 8
SUN_DIR = Vector((0.42, 0.28, -1.0)).normalized()  # warm key from the front-left, high (short shadows indoors)

# ─── scene ───────────────────────────────────────────────────────────────────
def reset() -> None:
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
    sun.data.color = (1.0, 0.96, 0.9)
    sun.data.angle = math.radians(10)
    sun.rotation_euler = SUN_DIR.to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(sun)
    fill = bpy.data.objects.new("Fill", bpy.data.lights.new("Fill", "SUN"))
    fill.data.energy = 0.6
    fill.data.color = (0.8, 0.88, 1.0)
    fill.rotation_euler = Vector((-0.6, -0.5, -0.7)).normalized().to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(fill)
    MATS.clear()
    bpy.ops.mesh.primitive_plane_add(size=60.0, location=(0, 0, 0))
    p = bpy.context.object
    p.is_shadow_catcher = True
    p.name = "Floor"

MATS: dict = {}
def mat(name, color, rough=0.5, metal=0.0, alpha=1.0, emit=0.0, trans=0.0):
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
    if trans > 0.0:
        b.inputs["Transmission Weight"].default_value = trans
    if emit > 0.0:
        b.inputs["Emission Color"].default_value = (*color, 1.0)
        b.inputs["Emission Strength"].default_value = emit
    MATS[name] = m
    return m

def M(key):
    return {
        "enamel":   lambda: mat("Enamel", (0.86, 0.88, 0.88), 0.4),
        "enamel2":  lambda: mat("Enamel2", (0.78, 0.81, 0.82), 0.45),
        "steel":    lambda: mat("Steel", (0.72, 0.74, 0.76), 0.28, 1.0),
        "dark":     lambda: mat("Dark", (0.12, 0.13, 0.14), 0.5, 0.3),
        "epoxy":    lambda: mat("Epoxy", (0.07, 0.08, 0.09), 0.35),
        "cab":      lambda: mat("Cab", (0.80, 0.83, 0.84), 0.5),
        "cab_seam": lambda: mat("CabSeam", (0.55, 0.58, 0.60), 0.5),
        "glass":    lambda: mat("Glass", (0.85, 0.93, 0.96), 0.08, alpha=0.32),
        "glass_d":  lambda: mat("GlassD", (0.80, 0.90, 0.94), 0.1, alpha=0.5),
        "wort":     lambda: mat("Wort", (0.55, 0.28, 0.06), 0.15, alpha=0.96),
        "starter":  lambda: mat("Starter", (0.82, 0.64, 0.30), 0.3, alpha=0.92),
        "yeast":    lambda: mat("Yeast", (0.90, 0.84, 0.66), 0.6),
        "cap_r":    lambda: mat("CapR", (0.80, 0.25, 0.20), 0.4),
        "cap_b":    lambda: mat("CapB", (0.22, 0.45, 0.78), 0.4),
        "cap_y":    lambda: mat("CapY", (0.92, 0.75, 0.22), 0.4),
        "cap_g":    lambda: mat("CapG", (0.32, 0.62, 0.36), 0.4),
        "blue":     lambda: mat("Blue", (0.30, 0.52, 0.80), 0.5),
        "teal":     lambda: mat("Teal", (0.34, 0.60, 0.62), 0.45),
        "screen":   lambda: mat("Screen", (0.45, 0.85, 0.90), 0.3, emit=1.6),
        "led":      lambda: mat("Led", (0.40, 1.0, 0.75), 0.3, emit=5.0),
        "frost":    lambda: mat("Frost", (0.92, 0.96, 1.0), 0.8),
        "rubber":   lambda: mat("Rubber", (0.15, 0.15, 0.16), 0.7),
        "paper":    lambda: mat("Paper", (0.95, 0.94, 0.88), 0.8),
        "agar":     lambda: mat("Agar", (0.90, 0.80, 0.58), 0.35, alpha=0.85),
        "brass":    lambda: mat("Brass", (0.75, 0.58, 0.30), 0.35, 0.8),
        "flame":    lambda: mat("Flame", (0.35, 0.55, 1.0), 0.3, emit=3.0, alpha=0.7),
    }[key]()

def put(o, m):
    o.data.materials.clear()
    o.data.materials.append(m)
    return o

def box(cx, cy, z0, sx, sy, sz, m, bev=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(cx, cy, z0 + sz / 2.0))
    o = bpy.context.object
    o.scale = (sx, sy, sz)
    if bev > 0:
        bpy.ops.object.transform_apply(scale=True)
        mod = o.modifiers.new("b", "BEVEL")
        mod.width = bev
        mod.segments = 3
        bpy.ops.object.shade_smooth()
    return put(o, m)

def cyl(cx, cy, z0, r, h, m, verts=32, r2=None, rot=None):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=r if r2 is None else r2, depth=h,
                                    location=(cx, cy, z0 + h / 2.0))
    o = bpy.context.object
    if rot is not None:
        o.rotation_euler = rot
    bpy.ops.object.shade_smooth()
    return put(o, m)

def sphere(cx, cy, cz, r, m, sz=1.0):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=r, location=(cx, cy, cz))
    o = bpy.context.object
    o.scale = (1.0, 1.0, sz)
    bpy.ops.object.shade_smooth()
    return put(o, m)

# ─── framing (the house camera) ──────────────────────────────────────────────
FWD = Vector((0.0, math.cos(ELEV), -math.sin(ELEV)))
RIGHT = Vector((1.0, 0.0, 0.0))
UP = Vector((0.0, math.sin(ELEV), math.cos(ELEV)))

def frame_camera() -> dict:
    sc = bpy.context.scene
    pts = []
    for o in sc.objects:
        if o.type != "MESH" or o.name.startswith("Floor"):
            continue
        for c in o.bound_box:
            p = o.matrix_world @ Vector(c)
            pts.append(p)
            if p.z > 0.01:
                pts.append(p + SUN_DIR * (p.z / -SUN_DIR.z) * 0.9)
    us = [p.dot(RIGHT) for p in pts]
    vs = [p.dot(UP) for p in pts]
    u0, u1, v0, v1 = min(us), max(us), min(vs), max(vs)
    rx = int(math.ceil((u1 - u0) * S)) + 2 * MARGIN
    ry = int(math.ceil((v1 - v0) * S)) + 2 * MARGIN
    cam = bpy.data.objects.get("Cam") or bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    if cam.name not in sc.collection.objects:
        sc.collection.objects.link(cam)
    cam.data.type = "ORTHO"
    cam.data.sensor_fit = "HORIZONTAL"
    cam.data.ortho_scale = rx / S
    cam.data.clip_end = 1000.0
    cam.location = RIGHT * ((u0 + u1) / 2.0) + UP * ((v0 + v1) / 2.0) - FWD * 200.0
    cam.rotation_euler = (math.pi / 2.0 - ELEV, 0.0, 0.0)
    sc.camera = cam
    sc.render.resolution_x = rx
    sc.render.resolution_y = ry
    sc.render.resolution_percentage = 100
    ax = (0.0 - u0) * S + MARGIN
    ay_raw = (v1 - 0.0) * S + MARGIN
    return {"w": rx, "h": int(round(ry * STRETCH)), "anchor": [round(ax, 2), round(ay_raw * STRETCH, 2)]}

def render(name: str, fr: dict) -> None:
    sc = bpy.context.scene
    path = os.path.join(OUT, name + ".png")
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
    print("  wrote", name)

# ─── pieces ──────────────────────────────────────────────────────────────────
def cabinet_run(x0, x1, y, depth, h, doors):
    """Base cabinets: white doors with thin seams and small steel pulls."""
    box((x0 + x1) / 2, y, 0.0, x1 - x0, depth, 0.33, M("dark"))                 # toe kick
    box((x0 + x1) / 2, y + 0.04, 0.33, x1 - x0, depth - 0.08, h - 0.33, M("cab"), bev=0.02)
    w = (x1 - x0) / doors
    for i in range(1, doors):
        box(x0 + i * w, y - depth / 2 + 0.02, 0.4, 0.03, 0.04, h - 0.5, M("cab_seam"))
    for i in range(doors):
        cx = x0 + (i + 0.5) * w
        box(cx, y - depth / 2 - 0.0, h - 0.45, w * 0.35, 0.06, 0.05, M("steel"))

def bench(x0, x1, depth=2.5, h=3.0, doors=4):
    cabinet_run(x0, x1, 0.0, depth, h - 0.1, doors)
    box((x0 + x1) / 2, 0.0, h - 0.1, (x1 - x0) + 0.12, depth + 0.12, 0.1, M("epoxy"), bev=0.015)
    return h

def flask(cx, cy, z, size, liquid=0.6, m_liq="starter"):
    """Erlenmeyer flask: wide cone, short neck, foil cap."""
    r = 0.16 * size
    hgt = 0.34 * size
    cyl(cx, cy, z, r, hgt * 0.78, M("glass"), r2=r * 0.32)
    cyl(cx, cy, z + hgt * 0.78, r * 0.3, hgt * 0.22, M("glass"))
    cyl(cx, cy, z + hgt, r * 0.34, 0.05 * size, M("steel"))                     # foil cap
    if liquid > 0:
        lh = hgt * 0.78 * liquid
        cyl(cx, cy, z + 0.01, r * 0.93, lh, M(m_liq), r2=r * 0.93 - (r * 0.68) * liquid * 0.98)

def stir_plate(cx, cy, z, w=0.62):
    box(cx, cy, z, w, w, 0.16, M("enamel"), bev=0.03)
    box(cx, cy - w / 2 + 0.03, z + 0.03, w * 0.7, 0.03, 0.08, M("dark"))
    cyl(cx + w * 0.25, cy - w / 2 - 0.01, z + 0.05, 0.035, 0.03, M("dark"), rot=(math.pi / 2, 0, 0))
    box(cx - w * 0.22, cy - w / 2 - 0.005, z + 0.06, 0.08, 0.02, 0.04, M("led"))
    return z + 0.16

# ─── the four stations ───────────────────────────────────────────────────────
def build_yeast_bank():
    # left: lab fridge with a glass door, racks of slants inside
    w, d, h = 2.4, 2.4, 6.4
    x = -1.35
    box(x, 0, 0, w, d, 0.25, M("dark"))
    cav = 0.7                                                      # open cabinet depth behind the glass
    box(x, 0.06 + cav / 2, 0.25, w, d - 0.12 - cav, h - 0.25, M("enamel"), bev=0.04)
    yf = -d / 2 + 0.06                                             # front face
    for sx in (-1, 1):
        box(x + sx * (w / 2 - 0.1), yf + cav / 2, 0.25, 0.2, cav, h - 0.25, M("enamel"))
    box(x, yf + cav / 2, 0.25, w, cav, 0.35, M("enamel"))
    box(x, yf + cav / 2, h - 0.7, w, cav, 0.7, M("enamel"))
    box(x, yf + cav - 0.02, 0.6, w - 0.4, 0.04, h - 1.3, M("enamel2"))   # back wall of the cabinet
    # glass door frame
    for sx in (-1, 1):
        box(x + sx * (w / 2 - 0.12), yf - 0.03, 0.55, 0.1, 0.06, h - 1.25, M("enamel2"))
    box(x, yf - 0.03, 0.5, w - 0.14, 0.06, 0.1, M("enamel2"))
    box(x, yf - 0.03, h - 0.8, w - 0.14, 0.06, 0.1, M("enamel2"))
    box(x, yf - 0.02, 0.6, w - 0.34, 0.02, h - 1.4, M("glass"))
    # shelves with tube racks behind the glass
    caps = ["cap_r", "cap_b", "cap_y", "cap_g"]
    for k, z in enumerate([0.75, 2.0, 3.25, 4.5]):
        box(x, yf + cav / 2, z, w - 0.45, cav - 0.05, 0.05, M("steel"))
        for row in range(2):
            for j in range(7):
                cx = x - (w - 0.7) / 2 + j * (w - 0.7) / 6
                cy = yf + 0.18 + row * 0.28
                cyl(cx, cy, z + 0.05, 0.06, 0.5, M("glass"))
                cyl(cx, cy, z + 0.05, 0.055, 0.2, M("agar"))
                cyl(cx, cy, z + 0.55, 0.07, 0.1, M(caps[(j + k + row) % 4]))
    box(x + w / 2 - 0.25, yf - 0.1, 2.3, 0.07, 0.1, 1.6, M("steel"))             # handle
    box(x, yf - 0.02, h - 0.55, w * 0.5, 0.05, 0.2, M("dark"))
    box(x + 0.3, yf - 0.05, h - 0.52, 0.28, 0.03, 0.12, M("screen"))
    # right: -80 freezer, solid door, frost on the gasket, a display
    w2, x2 = 2.6, 1.4
    box(x2, 0, 0, w2, d, 0.25, M("dark"))
    box(x2, 0.06, 0.25, w2, d - 0.12, h - 0.25, M("enamel"), bev=0.04)
    box(x2, -d / 2 + 0.0, 0.4, w2 - 0.12, 0.08, h - 0.95, M("enamel2"), bev=0.02)
    box(x2, -d / 2 - 0.05, 0.42, w2 - 0.2, 0.03, 0.06, M("frost"))
    box(x2, -d / 2 - 0.05, h - 0.6, w2 - 0.2, 0.03, 0.06, M("frost"))
    box(x2 - w2 / 2 + 0.3, -d / 2 - 0.08, 2.0, 0.08, 0.12, 2.0, M("steel"))       # latch handle
    box(x2 + 0.3, -d / 2 - 0.02, h - 0.45, 0.9, 0.05, 0.3, M("dark"))
    box(x2 + 0.15, -d / 2 - 0.05, h - 0.4, 0.45, 0.03, 0.18, M("screen"))
    box(x2 + 0.6, -d / 2 - 0.05, h - 0.38, 0.08, 0.03, 0.08, M("led"))
    box(x2 - 0.5, -d / 2 - 0.05, 3.3, 0.5, 0.02, 0.35, M("blue"))                  # a biohazard-blue sticker
    # a few slant racks waiting on top of the fridge
    for j in range(5):
        cyl(x - 0.6 + j * 0.3, 0.3, h, 0.06, 0.5, M("glass"))
        cyl(x - 0.6 + j * 0.3, 0.3, h + 0.5, 0.07, 0.08, M(caps[j % 4]))

def build_wort(level: int):
    # dolly
    box(0, 0, 0.1, 1.5, 1.5, 0.1, M("steel"))
    for sx in (-0.6, 0.6):
        for sy in (-0.6, 0.6):
            cyl(sx, sy, 0.0, 0.09, 0.1, M("rubber"))
    # carboy: rounded shoulder, short neck, airlock
    r, H = 0.62, 1.75
    z0 = 0.2
    cyl(0, 0, z0, r, H * 0.72, M("glass"))
    sphere(0, 0, z0 + H * 0.72, r, M("glass"), sz=0.55)
    cyl(0, 0, z0 + H * 0.72 + r * 0.45, 0.18, 0.35, M("glass"))
    cyl(0, 0, z0 + H * 0.72 + r * 0.45 + 0.35, 0.2, 0.08, M("rubber"))
    cyl(0, 0, z0 + H * 0.72 + r * 0.45 + 0.43, 0.05, 0.3, M("glass"))
    if level > 0:
        lh = (H * 0.72 - 0.06) * level / WORT_LEVELS
        cyl(0, 0, z0 + 0.03, r - 0.04, lh, M("wort"))
    # a strip of tape with gallon marks
    box(-r * 0.55, -r * 0.84, z0 + 0.1, 0.09, 0.02, H * 0.6, M("paper"))
    for k in range(5):
        box(-r * 0.55, -r * 0.85 - 0.01, z0 + 0.15 + k * H * 0.13, 0.12, 0.01, 0.02, M("dark"))

def build_stir_bench():
    x0, x1 = -4.0, 4.0
    top = bench(x0, x1, doors=5)
    # backsplash shelf
    box(0, 1.15, top, 8.0, 0.25, 1.4, M("enamel2"))
    box(0, 1.05, top + 1.4, 8.0, 0.5, 0.08, M("steel"))
    # three stir plates with flasks: 250 mL, 2 L, 5 L
    for cx, size, liq in [(-2.7, 0.65, 0.55), (-0.9, 1.2, 0.6), (1.3, 1.75, 0.62)]:
        z = stir_plate(cx, -0.3, top, w=0.45 + 0.22 * size)
        flask(cx, -0.3, z, size, liq)
    # pipette stand, glove box, burner, spare flasks on the shelf
    box(3.1, -0.4, top, 0.5, 0.35, 0.08, M("dark"))
    for j in range(4):
        cyl(2.95 + j * 0.1, -0.4, top + 0.08, 0.02, 0.9, M("glass"))
    box(3.3, 0.5, top, 0.8, 0.45, 0.35, M("blue"), bev=0.02)
    cyl(2.4, 0.4, top, 0.14, 0.12, M("dark"))
    cyl(2.4, 0.4, top + 0.12, 0.05, 0.4, M("brass"))
    cyl(2.4, 0.4, top + 0.52, 0.04, 0.18, M("flame"), r2=0.0)
    for j, sz in enumerate([0.6, 0.8, 0.6, 1.0, 0.6]):
        flask(-3.2 + j * 0.9, 1.05, top + 1.48, sz, 0.0)

def build_microscope():
    x0, x1 = -2.8, 2.8
    top = bench(x0, x1, doors=3)
    # microscope: base, arm, stage, eyepieces
    mx, my = -0.9, -0.1
    box(mx, my + 0.1, top, 0.6, 0.75, 0.12, M("dark"), bev=0.03)
    box(mx, my + 0.35, top + 0.12, 0.22, 0.22, 0.95, M("enamel"), bev=0.03)
    box(mx, my - 0.05, top + 0.45, 0.55, 0.5, 0.07, M("dark"))
    box(mx, my - 0.05, top + 0.52, 0.35, 0.22, 0.012, M("glass_d"))
    box(mx, my + 0.12, top + 1.05, 0.3, 0.45, 0.22, M("enamel"), bev=0.04)
    cyl(mx, my - 0.05, top + 0.6, 0.06, 0.45, M("dark"))
    for sx in (-0.07, 0.07):
        cyl(mx + sx, my + 0.3, top + 1.2, 0.04, 0.3, M("dark"), rot=(-0.6, 0, 0))
    cyl(mx + 0.18, my + 0.35, top + 0.3, 0.09, 0.06, M("dark"), rot=(0, math.pi / 2, 0))
    # cell counter (hemocytometer) and slides
    box(-0.1, -0.5, top, 0.5, 0.2, 0.02, M("glass_d"))
    box(0.1, -0.1, top, 0.5, 0.18, 0.02, M("glass_d"))
    # petri dishes, a stack and two open
    for k in range(3):
        cyl(0.75, 0.45, top + k * 0.05, 0.25, 0.045, M("glass_d"))
        cyl(0.75, 0.45, top + k * 0.05 + 0.005, 0.235, 0.02, M("agar"))
    for cx in (0.5, 1.05):
        cyl(cx, -0.45, top, 0.25, 0.035, M("glass_d"))
        cyl(cx, -0.45, top + 0.005, 0.235, 0.018, M("agar"))
        for j in range(6):
            cyl(cx - 0.13 + 0.05 * j, -0.45 + 0.07 * ((j * 7) % 3 - 1), top + 0.02, 0.025, 0.012, M("yeast"))
    # laptop
    lx = 1.95
    box(lx, -0.15, top, 0.95, 0.65, 0.04, M("dark"))
    o = box(lx, 0.17, top + 0.02, 0.95, 0.04, 0.62, M("dark"))
    o.rotation_euler = (-0.25, 0, 0)
    s = box(lx, 0.14, top + 0.07, 0.85, 0.01, 0.52, M("screen"))
    s.rotation_euler = (-0.25, 0, 0)
    # notebook
    box(-2.1, -0.2, top, 0.6, 0.8, 0.05, M("paper"))
    box(-2.1, -0.2, top + 0.05, 0.05, 0.8, 0.01, M("dark"))


def do(name, builder, meta, **kw):
    reset()
    builder(**kw)
    fr = frame_camera()
    render(name, fr)
    meta[name] = {"w": fr["w"], "h": fr["h"], "anchor": fr["anchor"]}
    return fr


def main() -> None:
    meta_path = os.path.join(OUT, "qa_lab_meta.json")
    meta = json.load(open(meta_path)) if os.path.exists(meta_path) else {}
    jobs = {
        "yeast_bank": lambda: do("yeast_bank", build_yeast_bank, meta),
        "stir_bench": lambda: do("stir_bench", build_stir_bench, meta),
        "microscope": lambda: do("microscope", build_microscope, meta),
    }
    for name, job in jobs.items():
        if not ONLY or name in ONLY:
            job()
    if not ONLY or "wort" in ONLY:
        # every fill level shares one frame, so the carboy never jumps
        frames = None
        for lv in range(WORT_LEVELS + 1):
            reset()
            build_wort(WORT_LEVELS)          # frame on the full carboy
            if frames is None:
                frames = frame_camera()
            reset()
            build_wort(lv)
            fr = frame_camera()
            fr.update(frames)
            # same framing as the full one
            render("wort_%d" % lv, frames)
        meta["wort"] = {"w": frames["w"], "h": frames["h"], "anchor": frames["anchor"], "levels": WORT_LEVELS}
    json.dump(meta, open(meta_path, "w"), indent=1, sort_keys=True)
    print("meta ->", meta_path)


if __name__ == "__main__":
    main()
