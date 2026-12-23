"""The OG's yeast vents in the cave: big galvanized air duct + the blower.

User 12-22: "make vents look like airvents (bigger then pipes) with good
texure, would also need the blower in the cave." The cave view is a top-down
plan of 64 px squares, so these are straight-down orthographic renders, lit from
the top-left like the rest of the cave, with a soft shadow. Every piece is one
square (128 px, drawn at half size); a square's duct is put together in the
game from these, so any shape the pipe builder makes (straight, elbow, T,
cross, valve, up/down the shaft) draws right:

  duct_stub_<e|w|n|s>   a half length of duct, centre to that edge
  duct_elbow_<ne|nw|se|sw>  a gored 90° elbow joining those two edges
  duct_cap_<ew|ns>      the blanked-off end of a run (one connection)
  duct_tee / duct_cross the fitting box where three / four runs meet
  duct_damper_<ew|ns>   the % valve: a damper collar + its red lever
  duct_riser_up / _down the duct turning up (ceiling) / down (floor grille)
  vent_blower_idle, vent_blower_run_0..7   the Cave Entrance Manifold: a
                        blower feeding a galvanized header with three flanged
                        outlets (the middle one drops into the duct, the
                        others blanked off for later) and a pressure gauge.
                        2 × 2 squares; its fan turns and the gauge reads
                        while the vents run

Duct: 0.34 of a square across (≈22 px), noticeably bigger than the 10 px
air pipe, with room in a square for an air pipe and a water pipe beside it, spiral
lock seam, bead rings, zinc spangle.

The AIR PIPES (user 12-23: "the player will also add air pipes ... smaller
and much like the brewing pipes", and "easy for the player to know which
pipe is which") are rendered here too, prefix air_: a 10 px brewery-style
pipe with tri-clamp rings, in a light paint the game tints by the pipe's job
(sky blue = air / ventilation). They draw in their own lane of the square,
so one square holds an air pipe, a yeast vent and a water pipe at once:
  air_stub_<e|w|n|s>, air_joint (bend), air_hub (T / cross), air_cap,
  air_valve_<ew|ns> (+ air_valve_handle_<ew|ns>, never tinted), air_riser_up/_down

Run:  python tools/blender/build_cave_vents.py [outdir]   (with bpy)
      blender -b --factory-startup -P tools/blender/build_cave_vents.py -- [outdir]
Writes the PNGs + cave_vents_meta.json into outdir (default assets/cave_vents).
"""
from __future__ import annotations

import json
import math
import os
import sys

import bpy
from mathutils import Vector

PX_PER_CELL = 128          # rendered at 2× the game's 64 px squares
SAMPLES = 48
R = 0.17                   # duct radius (squares): ~22 px. A square's lanes (user 12-23:
                           # "room for all the vents and pipes"): air pipe 10 px by the
                           # left wall, this vent in the middle, water pipe 7 px by the right
SUN_DIR = Vector((0.55, -0.6, -1.0)).normalized()   # from the top-left → shadow down-right
FRAMES = 8

def _args() -> list:
    a = sys.argv
    return a[a.index("--") + 1:] if "--" in a else a[1:]

# ─── scene ────────────────────────────────────────────────────────────────────
MATS: dict = {}

def reset(extent_x: float = 1.0, extent_y: float = 1.0) -> None:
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
    sc.render.resolution_x = int(PX_PER_CELL * extent_x)
    sc.render.resolution_y = int(PX_PER_CELL * extent_y)
    w = bpy.data.worlds.new("W")
    w.use_nodes = True
    bg = w.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (0.55, 0.56, 0.6, 1.0)
    bg.inputs["Strength"].default_value = 0.45
    sc.world = w
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.2
    sun.data.angle = math.radians(14)
    sun.rotation_euler = SUN_DIR.to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = max(extent_x, extent_y)
    cam.location = (0, 0, 20)
    sc.collection.objects.link(cam)
    sc.camera = cam
    bpy.ops.mesh.primitive_plane_add(size=40.0, location=(0, 0, 0))
    bpy.context.object.is_shadow_catcher = True
    MATS.clear()

def mat(name, color, rough=0.5, metal=0.0, emit=0.0):
    if name in MATS:
        return MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*color, 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit > 0.0:
        b.inputs["Emission Color"].default_value = (*color, 1.0)
        b.inputs["Emission Strength"].default_value = emit
    MATS[name] = m
    return m

def galv(name="Galv", seam=True):
    """Galvanized steel: zinc spangle (noise between two greys) and, on duct,
    a spiral lock seam (a thin dark line winding round the duct's length)."""
    if name in MATS:
        return MATS[name]
    m = mat(name + "_b", (0.66, 0.68, 0.7), 0.46, 0.7)
    m.name = name
    nt, L = m.node_tree, m.node_tree.links
    b = nt.nodes.get("Principled BSDF")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 26.0
    noise.inputs["Detail"].default_value = 3.0
    spr = nt.nodes.new("ShaderNodeValToRGB")
    e = spr.color_ramp.elements
    e[0].position = 0.38; e[0].color = (0.55, 0.57, 0.6, 1)
    e[1].position = 0.62; e[1].color = (0.78, 0.8, 0.82, 1)
    L.new(tc.outputs["Object"], noise.inputs["Vector"])
    L.new(noise.outputs["Fac"], spr.inputs["Fac"])
    out_col = spr.outputs["Color"]
    if seam:
        sep = nt.nodes.new("ShaderNodeSeparateXYZ")
        at = nt.nodes.new("ShaderNodeMath"); at.operation = "ARCTAN2"
        turn = nt.nodes.new("ShaderNodeMath"); turn.operation = "DIVIDE"; turn.inputs[1].default_value = math.tau
        pitch = nt.nodes.new("ShaderNodeMath"); pitch.operation = "MULTIPLY"; pitch.inputs[1].default_value = 4.0
        add = nt.nodes.new("ShaderNodeMath"); add.operation = "ADD"
        fr = nt.nodes.new("ShaderNodeMath"); fr.operation = "FRACT"
        line = nt.nodes.new("ShaderNodeValToRGB")
        le = line.color_ramp.elements
        le[0].position = 0.0; le[0].color = (0.25, 0.26, 0.28, 1)
        le[1].position = 0.07; le[1].color = (1, 1, 1, 1)
        line.color_ramp.interpolation = "CONSTANT"
        mix = nt.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"; mix.blend_type = "MULTIPLY"
        mix.inputs["Factor"].default_value = 1.0
        L.new(tc.outputs["Object"], sep.inputs["Vector"])
        L.new(sep.outputs["Y"], at.inputs[0]); L.new(sep.outputs["X"], at.inputs[1])
        L.new(at.outputs["Value"], turn.inputs[0])
        L.new(sep.outputs["Z"], pitch.inputs[0])
        L.new(turn.outputs["Value"], add.inputs[0]); L.new(pitch.outputs["Value"], add.inputs[1])
        L.new(add.outputs["Value"], fr.inputs[0])
        L.new(fr.outputs["Value"], line.inputs["Fac"])
        L.new(spr.outputs["Color"], mix.inputs["A"])
        L.new(line.outputs["Color"], mix.inputs["B"])
        out_col = mix.outputs["Result"]
        bump = nt.nodes.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.35
        L.new(line.outputs["Color"], bump.inputs["Height"])
        L.new(bump.outputs["Normal"], b.inputs["Normal"])
    L.new(out_col, b.inputs["Base Color"])
    MATS[name] = m
    return m

def put(o, m):
    o.data.materials.clear()
    o.data.materials.append(m)
    return o

def cyl(loc, r, h, m, rot=(0, 0, 0), verts=48):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=h, location=loc, rotation=rot)
    o = bpy.context.object
    bpy.ops.object.shade_smooth()
    return put(o, m)

def box(loc, size, m, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rot)
    o = bpy.context.object
    o.scale = size
    return put(o, m)

def ball(loc, r, m):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, radius=r, location=loc)
    bpy.ops.object.shade_smooth()
    return put(bpy.context.object, m)

DIRS = {"e": Vector((1, 0, 0)), "w": Vector((-1, 0, 0)), "n": Vector((0, 1, 0)), "s": Vector((0, -1, 0))}

def axis_rot(d: Vector):
    """Rotation that lays a Z-axis cylinder along d (in the floor plane)."""
    return (0, math.pi / 2, 0) if abs(d.x) > 0 else (math.pi / 2, 0, 0)

def stub(d: Vector) -> None:
    """A half length of duct from the centre to the square's edge, with two
    bead rings — so neighbouring squares join seamlessly."""
    mid = d * 0.25
    rot = axis_rot(d)
    cyl((mid.x, mid.y, R), R, 0.5, galv(), rot)
    for t in (0.18, 0.42):
        p = d * t
        cyl((p.x, p.y, R), R * 1.06, 0.035, galv("GalvRing", seam=False), rot)

def elbow(a: Vector, b: Vector, gores: int = 4) -> None:
    """A gored elbow from edge a to edge b: short straight gores round a
    quarter circle about the square's corner (a + b) / 2, with a seam ring at
    each joint — the way real round duct turns a corner."""
    corner = (a + b) * 0.5
    r_bend = 0.5
    a0 = math.atan2(a.y * 0.5 - corner.y, a.x * 0.5 - corner.x)
    a1 = math.atan2(b.y * 0.5 - corner.y, b.x * 0.5 - corner.x)
    da = a1 - a0
    if da > math.pi: da -= math.tau
    if da < -math.pi: da += math.tau
    pts = [corner + Vector((math.cos(a0 + da * i / gores), math.sin(a0 + da * i / gores), 0)) * r_bend
           for i in range(gores + 1)]
    for i in range(gores):
        p, q = pts[i], pts[i + 1]
        mid = (p + q) * 0.5
        d = q - p
        o = cyl((mid.x, mid.y, R), R, d.length + 0.02, galv("GalvElbow", seam=False))
        o.rotation_euler = (0, math.pi / 2, math.atan2(d.y, d.x))
        o.rotation_mode = "ZYX"
        o.rotation_euler = (0, math.pi / 2, math.atan2(d.y, d.x))
    for i, p in enumerate(pts):
        ball((p.x, p.y, R), R * (1.0 if 0 < i < gores else 0.98), galv("GalvElbow", seam=False))
        if 0 < i < gores:
            t = pts[i + 1] - pts[i - 1]
            ring = cyl((p.x, p.y, R), R * 1.05, 0.03, galv("GalvRing", seam=False))
            ring.rotation_mode = "ZYX"
            ring.rotation_euler = (0, math.pi / 2, math.atan2(t.y, t.x))

def render(path: str) -> None:
    sc = bpy.context.scene
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print("  wrote", os.path.basename(path))

# ─── pieces ───────────────────────────────────────────────────────────────────
def build_pieces(out: str, meta: dict) -> None:
    for k, d in DIRS.items():
        reset(); stub(d); render(os.path.join(out, "duct_stub_%s.png" % k))
    for k in ("ne", "nw", "se", "sw"):
        reset(); elbow(DIRS[k[0]], DIRS[k[1]]); render(os.path.join(out, "duct_elbow_%s.png" % k))
    for k in ("ew", "ns"):   # an end cap: the duct stops at the centre, blanked off
        reset()
        cyl((0, 0, R), R * 1.08, 0.06, galv("GalvRing", seam=False), axis_rot(DIRS["e" if k == "ew" else "n"]))
        render(os.path.join(out, "duct_cap_%s.png" % k))
    # T: a square fitting box with a round lid
    reset()
    box((0, 0, R), (0.44, 0.44, 2 * R + 0.02), galv("GalvBox", seam=False))
    box((0, 0, 2 * R + 0.025), (0.28, 0.28, 0.02), mat("Steel", (0.32, 0.33, 0.35), 0.45, 0.7))   # bolted access panel
    for sx in (-1, 1):
        for sy in (-1, 1):
            cyl((sx * 0.11, sy * 0.11, 2 * R + 0.04), 0.022, 0.02, mat("Bolt", (0.2, 0.2, 0.22), 0.5, 0.6))
    render(os.path.join(out, "duct_tee.png"))
    # cross: a bigger plenum box with corner bolts
    reset()
    box((0, 0, R + 0.02), (0.5, 0.5, 2 * R + 0.06), galv("GalvBox", seam=False))
    for sx in (-1, 1):
        for sy in (-1, 1):
            cyl((sx * 0.2, sy * 0.2, 2 * R + 0.07), 0.03, 0.03, mat("Bolt", (0.2, 0.2, 0.22), 0.5, 0.6))
    render(os.path.join(out, "duct_cross.png"))
    # damper (the % valve): a collar across the duct + a red lever on top
    for k, d in (("ew", DIRS["e"]), ("ns", DIRS["n"])):
        reset()
        rot = axis_rot(d)
        cyl((0, 0, R), R * 1.16, 0.2, galv("GalvBox", seam=False), rot)
        q = Vector((-d.y, d.x, 0))                  # the lever lies across the duct
        box((0, 0, 2.2 * R + 0.03), (0.045 + abs(q.x) * 0.32, 0.045 + abs(q.y) * 0.32, 0.045), mat("Lever", (0.25, 0.25, 0.27), 0.45, 0.7))
        hp = q * 0.17
        box((hp.x, hp.y, 2.2 * R + 0.06), (0.1 + abs(q.x) * 0.1, 0.1 + abs(q.y) * 0.1, 0.07), mat("Red", (0.72, 0.1, 0.08), 0.45))
        cyl((0, 0, 2.2 * R + 0.06), 0.05, 0.06, mat("Bolt", (0.2, 0.2, 0.22), 0.5, 0.6))
        render(os.path.join(out, "duct_damper_%s.png" % k))
    # up the shaft: the duct rises to the ceiling (a flanged riser)
    reset()
    cyl((0, 0, 0.9), R, 1.8, galv(), (0, 0, 0))
    cyl((0, 0, 1.82), R * 1.2, 0.05, galv("GalvRing", seam=False))
    cyl((0, 0, 1.86), R * 0.82, 0.02, mat("Dark", (0.06, 0.06, 0.07), 0.8))
    render(os.path.join(out, "duct_riser_up.png"))
    # down the shaft: a round floor grille
    reset()
    cyl((0, 0, 0.02), R * 1.2, 0.04, galv("GalvRing", seam=False))
    cyl((0, 0, 0.045), R * 0.95, 0.01, mat("Dark", (0.06, 0.06, 0.07), 0.8))
    for i in range(-3, 4):
        box((0, i * 0.075, 0.06), (R * 1.8 * math.sqrt(max(0.0, 1 - (i * 0.075 / (R * 0.95)) ** 2)), 0.02, 0.02), galv("GalvRing", seam=False))
    render(os.path.join(out, "duct_riser_down.png"))
    meta["piece_px"] = PX_PER_CELL
    meta["duct_width_px"] = round(2 * R * 64)

# ─── the air pipes ─────────────────────────────────────────────────────────────
RA = 0.078                 # air pipe radius (squares): ~10 px

def air_paint():
    # a light satin paint over steel: the game tints it by the pipe's job
    return mat("AirPaint", (0.9, 0.91, 0.92), 0.32, 0.25)

def air_clamp():
    return mat("AirClamp", (0.55, 0.57, 0.6), 0.3, 0.9)

def air_stub(d: Vector) -> None:
    mid = d * 0.25
    rot = axis_rot(d)
    cyl((mid.x, mid.y, RA), RA, 0.5, air_paint(), rot, verts=32)
    p = d * 0.44                                   # a tri-clamp at the joint
    cyl((p.x, p.y, RA), RA * 1.45, 0.05, air_clamp(), rot, verts=32)
    q = d * 0.44 + Vector((0, 0, RA * 1.5))
    ball((q.x, q.y, q.z), RA * 0.35, air_clamp())  # its wing nut

def build_air_pieces(out: str, meta: dict) -> None:
    for k, d in DIRS.items():
        reset(); air_stub(d); render(os.path.join(out, "air_stub_%s.png" % k))
    reset(); ball((0, 0, RA), RA * 1.12, air_paint()); render(os.path.join(out, "air_joint.png"))
    reset()
    ball((0, 0, RA), RA * 1.55, air_paint())
    cyl((0, 0, RA * 2.4), RA * 0.9, 0.04, air_clamp())
    render(os.path.join(out, "air_hub.png"))
    reset()
    cyl((0, 0, RA), RA * 1.25, 0.04, air_clamp(), axis_rot(DIRS["e"]))
    render(os.path.join(out, "air_cap_ew.png"))
    reset()
    cyl((0, 0, RA), RA * 1.25, 0.04, air_clamp(), axis_rot(DIRS["n"]))
    render(os.path.join(out, "air_cap_ns.png"))
    for k, d in (("ew", DIRS["e"]), ("ns", DIRS["n"])):
        reset()                                     # a ball valve body, tinted with the pipe
        rot = axis_rot(d)
        ball((0, 0, RA), RA * 1.9, air_paint())
        cyl((0, 0, RA), RA * 1.5, 0.26, air_paint(), rot, verts=32)
        render(os.path.join(out, "air_valve_%s.png" % k))
        reset()                                     # its handle: red, never tinted
        q = Vector((-d.y, d.x, 0))
        cyl((0, 0, RA * 3.0), RA * 0.45, RA * 1.6, air_clamp())
        box((q.x * 0.1, q.y * 0.1, RA * 3.8), (0.04 + abs(q.x) * 0.2, 0.04 + abs(q.y) * 0.2, 0.035), mat("Red", (0.72, 0.1, 0.08), 0.45))
        render(os.path.join(out, "air_valve_handle_%s.png" % k))
    reset()
    cyl((0, 0, 0.9), RA, 1.8, air_paint(), (0, 0, 0), verts=32)
    cyl((0, 0, 1.82), RA * 1.45, 0.05, air_clamp(), verts=32)
    render(os.path.join(out, "air_riser_up.png"))
    reset()
    cyl((0, 0, 0.02), RA * 1.6, 0.04, air_clamp(), verts=32)
    cyl((0, 0, 0.045), RA * 1.1, 0.01, mat("Dark", (0.06, 0.06, 0.07), 0.8), verts=32)
    render(os.path.join(out, "air_riser_down.png"))
    meta["air_width_px"] = round(2 * RA * 64)

# ─── the Cave Entrance Manifold: blower + header ─────────────────────────────
def build_blower(frame: int):
    """The blower (top half) pushes cave air down its throat into the
    manifold header (bottom half): a galvanized box with three flanged
    outlets. The middle one drops out of the bottom edge of the 2 × 2 squares
    into the duct run; the two outer ones are blanked off with bolted blind
    flanges, for later branches. A pressure gauge sits on the header."""
    reset(2.0, 2.0)
    running = frame >= 0
    paint = mat("Green", (0.18, 0.36, 0.3), 0.45, 0.35)
    steel = mat("Steel", (0.32, 0.33, 0.35), 0.45, 0.7)
    bolt = mat("Bolt", (0.2, 0.2, 0.22), 0.5, 0.6)
    box((0.0, 0.42, 0.05), (1.75, 1.05, 0.1), mat("Skid", (0.16, 0.16, 0.17), 0.6, 0.5))
    # ── the blower: scroll housing, guarded inlet with the fan inside
    bx, by = -0.3, 0.5
    cyl((bx, by, 0.5), 0.42, 0.7, paint)
    cyl((bx + 0.08, by + 0.07, 0.5), 0.4, 0.68, paint)
    box((bx, by - 0.38, 0.45), (0.5, 0.36, 0.6), paint)                       # throat down to the header
    top = 0.86
    cyl((bx, by, top), 0.33, 0.04, galv("GalvRing", seam=False))
    cyl((bx, by, top - 0.1), 0.3, 0.02, mat("Dark", (0.05, 0.05, 0.06), 0.8))
    ang = (frame / FRAMES) * (math.tau / 6.0) if running else 0.0           # 6 blades: 1/6 turn loops
    for k in range(6):
        a = ang + k * math.tau / 6.0
        bl = box((bx + math.cos(a) * 0.15, by + math.sin(a) * 0.15, top - 0.06), (0.25, 0.06, 0.02),
                 mat("Blade", (0.7, 0.72, 0.74), 0.35, 0.8))
        bl.rotation_euler = (0, 0, a + 0.35)
    cyl((bx, by, top - 0.04), 0.06, 0.05, bolt)
    for i in range(-3, 4):                                                    # the inlet guard
        y = by + i * 0.08
        half = math.sqrt(max(0.0, 0.31 ** 2 - (i * 0.08) ** 2))
        box((bx, y, top + 0.04), (2 * half, 0.012, 0.012), mat("Wire", (0.12, 0.12, 0.13), 0.5, 0.6))
    # ── the motor beside it, belt guard between, starter box + run lamp
    mx = 0.5
    cyl((mx, by, 0.3), 0.22, 0.56, mat("Motor", (0.22, 0.3, 0.42), 0.45, 0.4), (math.pi / 2, 0, 0))
    for t in range(-3, 4):
        cyl((mx, by + t * 0.065, 0.3), 0.235, 0.018, mat("Motor", (0.22, 0.3, 0.42), 0.45, 0.4), (math.pi / 2, 0, 0))
    box((0.16, by, 0.45), (0.16, 0.44, 0.16), mat("Guard", (0.85, 0.65, 0.1), 0.5, 0.2))
    box((0.78, 0.86, 0.22), (0.24, 0.2, 0.28), mat("Box", (0.3, 0.3, 0.32), 0.5, 0.4))
    lamp = mat("LampOn", (0.3, 1.0, 0.45), 0.3, emit=6.0) if running else mat("LampOff", (0.15, 0.3, 0.18), 0.4)
    ball((0.78, 0.86, 0.38), 0.045, lamp)
    # ── the manifold header
    hy = -0.38
    box((0.0, hy, R + 0.05), (1.6, 0.4, 2 * R + 0.1), galv("GalvBox", seam=False))
    for sx in (-0.8, 0.8):                                                    # end plates
        box((sx, hy, R + 0.05), (0.04, 0.46, 2 * R + 0.16), steel)
    for x in (-0.55, 0.0, 0.55):                                              # three flanged outlets
        cyl((x, hy - 0.24, R), R * 0.95, 0.1, galv(), (math.pi / 2, 0, 0))
        cyl((x, hy - 0.3, R), R * 1.3, 0.04, steel, (math.pi / 2, 0, 0))      # the flange
        for k in range(6):
            a = k * math.tau / 6.0
            cyl((x + math.cos(a) * R * 1.15, hy - 0.33, R + math.sin(a) * R * 1.15), 0.025, 0.03, bolt, (math.pi / 2, 0, 0))
        if x != 0.0:                                                          # blind flange: blanked off
            cyl((x, hy - 0.335, R), R * 1.3, 0.03, steel, (math.pi / 2, 0, 0))
    # the middle outlet drops out of the bottom edge into the duct
    cyl((0.0, -0.86, R), R, 0.28, galv(), (math.pi / 2, 0, 0))
    cyl((0.0, -0.78, R), R * 1.06, 0.03, galv("GalvRing", seam=False), (math.pi / 2, 0, 0))
    # pressure gauge on the header: chrome rim, white face, needle
    gx, gy, gz = 0.42, hy + 0.04, 2 * R + 0.16
    cyl((gx, gy, gz - 0.06), 0.03, 0.12, steel)
    cyl((gx, gy, gz), 0.13, 0.05, mat("Chrome", (0.8, 0.8, 0.82), 0.2, 1.0))
    cyl((gx, gy, gz + 0.026), 0.11, 0.004, mat("Face", (0.95, 0.94, 0.9), 0.4, emit=0.4))
    for k in range(9):                                                        # scale ticks over 270°
        a = math.radians(225 - k * 33.75)
        box((gx + math.cos(a) * 0.09, gy + math.sin(a) * 0.09, gz + 0.03), (0.012, 0.012, 0.004), mat("Ink", (0.08, 0.08, 0.08), 0.5))
    box((gx + math.cos(math.radians(60)) * 0.07, gy + math.sin(math.radians(60)) * 0.07, gz + 0.03), (0.04, 0.02, 0.004), mat("Red", (0.72, 0.1, 0.08), 0.45))
    na = math.radians(225 - (190 if running else 4) + (frame % 2) * 3)        # reads ~2/3 while running
    nd = box((gx + math.cos(na) * 0.045, gy + math.sin(na) * 0.045, gz + 0.035), (0.09, 0.012, 0.004), mat("Ink", (0.08, 0.08, 0.08), 0.5))
    nd.rotation_euler = (0, 0, na)
    cyl((gx, gy, gz + 0.034), 0.015, 0.008, mat("Ink", (0.08, 0.08, 0.08), 0.5))

def build_blower_set(out: str, meta: dict) -> None:
    build_blower(-1); render(os.path.join(out, "vent_blower_idle.png"))
    for i in range(FRAMES):
        build_blower(i); render(os.path.join(out, "vent_blower_run_%d.png" % i))
    meta["blower"] = {"cells": [2, 2], "frames": FRAMES,
                      "outlet_x": 0.0}            # the duct leaves the bottom edge at the centre

def main() -> None:
    a = _args()
    out = os.path.abspath(a[0] if a else "assets/cave_vents")
    os.makedirs(out, exist_ok=True)
    meta: dict = {}
    which = os.environ.get("VENT_PARTS", "pieces,air,blower").split(",")
    if "pieces" in which:
        build_pieces(out, meta)
    if "air" in which:
        build_air_pieces(out, meta)
    if "blower" in which:
        build_blower_set(out, meta)
    mp = os.path.join(out, "cave_vents_meta.json")
    old = json.load(open(mp)) if os.path.exists(mp) else {}
    old.update(meta)
    json.dump(old, open(mp, "w"), indent=1)
    print("done:", mp)

if __name__ == "__main__":
    main()
