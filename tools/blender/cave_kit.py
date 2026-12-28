"""Shared bits for the cave's rendered sprites (build_cave_props.py,
build_cave_tools.py, build_cave_mouth.py): the scene, the materials and a few
shapes. 1 Blender unit = one 64 px cave square. x = right, y = away (up the
screen), z = towards the ceiling. Light comes from the top-left, like the
ground tiles and the pipes.
"""
from __future__ import annotations

import math
import os
import random

import bpy
import numpy as np
from mathutils import Vector, noise as mnoise

SAMPLES = 48
MATS: dict = {}


def lin(c):
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


def reset(w, h, tilt=25.0, px=128, center=(0, 0, 0), shadow=True, sun=(0.55, -0.6, -1.0), samples=SAMPLES):
    """A fresh scene, w × h squares in view. tilt = how far the camera leans back
    from straight overhead (0 = a plan, 90 = side-on)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MATS.clear()
    import addon_utils
    addon_utils.enable("cycles", default_set=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 4
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "Standard"
    sc.render.resolution_x, sc.render.resolution_y = round(w * px), round(h * px)
    wd = bpy.data.worlds.new("W")
    wd.use_nodes = True
    wd.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.56, 0.6, 1)
    wd.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6
    sc.world = wd
    s = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    s.data.energy = 2.9
    s.data.angle = math.radians(14)
    s.data.color = (1.0, 0.96, 0.9)
    s.rotation_euler = Vector(sun).to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(s)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = max(w, h)
    cam.data.clip_end = 200
    t = math.radians(tilt)
    cam.location = Vector(center) + Vector((0, -math.sin(t), math.cos(t))) * 40
    cam.rotation_euler = (t, 0, 0)
    sc.collection.objects.link(cam)
    sc.camera = cam
    if shadow:
        bpy.ops.mesh.primitive_plane_add(size=60)
        bpy.context.object.is_shadow_catcher = True


def shoot(path, soft_ends=True):
    """Render to path. A shadow that runs off the picture is faded out over the
    last few pixels, so it never ends in a straight line (soft_ends = False
    leaves the top and bottom alone, for pieces that repeat up and down)."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    im = bpy.data.images.load(path)
    im.alpha_mode = "STRAIGHT"
    w, h = im.size
    px = np.empty(w * h * 4, dtype=np.float32)
    im.pixels.foreach_get(px)
    px = px.reshape(h, w, 4)
    ramp = lambda n: np.clip(np.minimum(np.arange(n), np.arange(n)[::-1]) / 14.0, 0, 1)
    f = np.minimum.outer(ramp(h) if soft_ends else np.ones(h), ramp(w))
    shade = px[..., :3].max(-1) < 0.02
    px[..., 3] = np.where(shade & (px[..., 3] < 0.97), px[..., 3] * f, px[..., 3])
    im.pixels.foreach_set(px.ravel())
    im.save()
    print("rendered", os.path.basename(path), flush=True)


def mat(name, col, rough=0.6, metal=0.0, emit=0.0, vary=0.0, scale=6.0, grain=None, alpha=1.0):
    """Flat satin colour; vary = how much noise lightens / darkens it, grain =
    stretch of that noise per axis (wood)."""
    if name in MATS:
        return MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    c = lin(col)
    b.inputs["Base Color"].default_value = (*c, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    b.inputs["Specular IOR Level"].default_value = 0.35
    b.inputs["Alpha"].default_value = alpha
    if emit:
        b.inputs["Emission Color"].default_value = (*c, 1)
        b.inputs["Emission Strength"].default_value = emit
    if vary:
        tc = nt.nodes.new("ShaderNodeTexCoord")
        mp = nt.nodes.new("ShaderNodeMapping")
        mp.inputs["Scale"].default_value = grain or (1, 1, 1)
        n = nt.nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = 4
        r = nt.nodes.new("ShaderNodeValToRGB")
        e = r.color_ramp.elements
        e[0].position, e[1].position = 0.32, 0.68
        e[0].color = (*lin([x * (1 - vary) for x in col]), 1)
        e[1].color = (*lin([min(1, x * (1 + vary)) for x in col]), 1)
        nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
        nt.links.new(mp.outputs["Vector"], n.inputs["Vector"])
        nt.links.new(n.outputs[0], r.inputs["Fac"])
        nt.links.new(r.outputs["Color"], b.inputs["Base Color"])
    MATS[name] = m
    return m


def wood(shade=1.0):
    return mat("wood%.2f" % shade, tuple(x * shade for x in (0.60, 0.42, 0.25)), 0.7, vary=0.28, scale=5, grain=(1.2, 9, 9))


def iron():
    return mat("iron", (0.40, 0.41, 0.44), 0.45, 0.6, vary=0.15, scale=9)


def _done(o, m, bevel=0.0, smooth=False):
    if m:
        o.data.materials.append(m)
    if smooth:
        o.data.shade_smooth()
    if bevel:
        mod = o.modifiers.new("b", "BEVEL")
        mod.width = bevel
        mod.segments = 2
    return o


def box(m, c, size, rot=(0, 0, 0), bevel=0.02):
    bpy.ops.mesh.primitive_cube_add(size=1, location=c, rotation=rot)
    o = bpy.context.object
    o.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return _done(o, m, bevel)


def rod(m, a, b, r, r2=None, bevel=0.0, verts=24):
    """A round bar from a to b."""
    a, b = Vector(a), Vector(b)
    d = b - a
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=r if r2 is None else r2, depth=d.length, location=(a + b) / 2)
    o = bpy.context.object
    o.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    return _done(o, m, bevel, True) if verts > 8 else _done(o, m, bevel)


def beam(m, a, b, w, h=None, bevel=0.025):
    """A squared timber from a to b; its grain runs along it."""
    a, b = Vector(a), Vector(b)
    d = b - a
    o = box(m, (0, 0, 0), (d.length, w, h or w), bevel=bevel)
    o.location = (a + b) / 2
    o.rotation_euler = d.to_track_quat("X", "Z").to_euler()
    return o


def ball(m, c, r, squash=(1, 1, 1)):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=1, segments=28, ring_count=16, location=c)
    o = bpy.context.object
    o.scale = [r * s for s in squash]
    return _done(o, m, 0, True)


def tube(m, pts, r, closed=False, taper=None):
    """A round bar through pts; taper = its thickness at each point (× r)."""
    cu = bpy.data.curves.new("t", "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = r
    cu.bevel_resolution = 6
    cu.use_fill_caps = True
    sp = cu.splines.new("POLY")
    sp.points.add(len(pts) - 1)
    for i, p in enumerate(pts):
        sp.points[i].co = (*p, 1)
        if taper:
            sp.points[i].radius = taper[i]
    sp.use_cyclic_u = closed
    sp.use_smooth = True
    o = bpy.data.objects.new("t", cu)
    bpy.context.scene.collection.objects.link(o)
    cu.materials.append(m)
    return o


def rock(m, c, size, seed=0, rough=0.28, detail=4):
    """A broken stone: a ball pushed into flat faces and chips."""
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=detail, radius=1, location=c)
    o = bpy.context.object
    rnd = random.Random(seed)
    off = Vector((rnd.random() * 50, rnd.random() * 50, rnd.random() * 50))
    cuts = []
    for _ in range(9):
        v = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-0.5, 1))).normalized()
        cuts.append((v, rnd.uniform(0.62, 0.9)))
    for v in o.data.vertices:
        p = v.co.copy()
        for n, d in cuts:
            over = p.dot(n) - d
            if over > 0:
                p -= n * over * 0.92
        p *= 1 + rough * 0.5 * (mnoise.noise(p * 2.2 + off)) + rough * 0.18 * mnoise.noise(p * 7 + off)
        v.co = Vector((p.x * size[0], p.y * size[1], p.z * size[2]))
    return _done(o, m, 0, True)


def crystal(m, base, tip, r, sides=6):
    base, tip = Vector(base), Vector(tip)
    k = base.lerp(tip, 0.72)
    rod(m, base, k, r, r * 0.92, 0.006, sides)
    rod(m, k, tip, r * 0.92, 0.0, 0.0, sides)


def out_dir(default):
    import sys
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    only = [x[5:].split(",") for x in a if x.startswith("only=")]
    rest = [x for x in a if not x.startswith("only=")]
    d = rest[0] if rest else os.path.join(os.path.dirname(os.path.abspath(__file__)), "../..", default)
    return os.path.abspath(d), (only[0] if only else None)
