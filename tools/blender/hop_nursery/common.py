"""Shared Blender rig for the hop nursery art.

Everything renders through the game's sprite projection, the same one
scripts/exterior/brewery_exterior.gd uses for the outbuildings:

  * 30 deg orthographic camera looking north,
  * the scene scaled (x 1, north 2, up 0.739), so the floor maps 1:1 onto the
    2D world and heights show at 0.64,
  * 54.7 game px per metre (sprites here are rendered at 2x = 109.4 px/m and
    drawn at scale 0.5),
  * warm sun from the south-west (shadows fall north-east), cool fill, sky ambient.

World coordinates in these scripts are metres: x east, y NORTH, z up. A sprite's
anchor is the pixel where the world origin (0, 0, 0) lands, so Godot draws it with
`offset = -anchor` at the matching game point.
"""
from __future__ import annotations

import json
import math
import os
import random

import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector

GAME_PXM = 54.7
RENDER_SCALE = 2.0
PXM = GAME_PXM * RENDER_SCALE          # render px per metre
ZSQ = 0.739
NORTH_SQ = 2.0
EL = math.radians(30.0)
# Godot SUN_DIR (40, -60, -60) in (x east, y up, z south) -> Blender (x, north, up)
SUN_DIR = Vector((40.0, 60.0, -60.0)).normalized()
FILL_DIR = Vector((-40.0, 60.0, -30.0)).normalized()

ROOT_NAME = "SpriteRoot"


# ── scene ────────────────────────────────────────────────────────────────────
def reset() -> bpy.types.Object:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for m in list(bpy.data.materials):
        bpy.data.materials.remove(m)
    root = bpy.data.objects.new(ROOT_NAME, None)
    bpy.context.scene.collection.objects.link(root)
    root.scale = (1.0, NORTH_SQ, ZSQ)
    _setup_render()
    _setup_lights()
    return root


def root() -> bpy.types.Object:
    return bpy.data.objects[ROOT_NAME]


def _setup_render(samples: int = 64) -> None:
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_adaptive_sampling = True
    sc.cycles.adaptive_threshold = 0.02
    sc.cycles.use_denoising = True
    try:
        sc.cycles.denoiser = "OPENIMAGEDENOISE"
    except TypeError:
        pass
    sc.cycles.max_bounces = 6
    sc.cycles.transparent_max_bounces = 8
    sc.render.filter_size = 1.2
    sc.render.film_transparent = True
    sc.cycles.film_transparent_glass = False
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.render.image_settings.compression = 90
    sc.render.resolution_percentage = 100
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.view_settings.exposure = 0.0
    sc.render.threads_mode = "AUTO"


def set_samples(n: int) -> None:
    bpy.context.scene.cycles.samples = n


def _setup_lights() -> None:
    sc = bpy.context.scene
    world = bpy.data.worlds.new("NurseryWorld")
    sc.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.74, 0.82, 0.91, 1.0)   # #dfeaf5 in linear
    bg.inputs["Strength"].default_value = 0.42
    # camera rays see transparent film anyway; this only lights
    sun = bpy.data.lights.new("Sun", "SUN")
    sun.energy = 2.6
    sun.color = (1.0, 0.94, 0.86)
    sun.angle = math.radians(4.0)
    so = bpy.data.objects.new("Sun", sun)
    so.rotation_euler = SUN_DIR.to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(so)
    fill = bpy.data.lights.new("Fill", "SUN")
    fill.energy = 0.45
    fill.color = (0.81, 0.86, 0.92)
    fill.angle = math.radians(20.0)
    fill.use_shadow = False
    fo = bpy.data.objects.new("Fill", fill)
    fo.rotation_euler = FILL_DIR.to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(fo)


# ── materials ────────────────────────────────────────────────────────────────
def srgb(c):
    """sRGB 0..1 tuple (or #hex) -> linear rgb tuple."""
    if isinstance(c, str):
        c = c.lstrip("#")
        c = tuple(int(c[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
    def f(v):
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return tuple(f(v) for v in c[:3])


def _obj_coords(nt):
    """Object-space coordinates = world metres for the meshes built here, so a
    texture scale means the same size on every object."""
    for n in nt.nodes:
        if n.type == "TEX_COORD":
            return n.outputs["Object"]
    return nt.nodes.new("ShaderNodeTexCoord").outputs["Object"]


def _bsdf(m):
    return m.node_tree.nodes.get("Principled BSDF")


def mat_basic(name, color, rough=0.6, metal=0.0, spec=0.5, vcol=False, noise=0.0,
              noise_scale=12.0, bump=0.0, bump_scale=40.0, sheen=0.0, coat=0.0):
    """Principled material. color is sRGB. vcol multiplies the 'Col' attribute in.
    noise darkens/lightens with a procedural noise (0..1 strength)."""
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = _bsdf(m)
    b.inputs["Base Color"].default_value = (*srgb(color), 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if "Specular IOR Level" in b.inputs:
        b.inputs["Specular IOR Level"].default_value = spec
    if coat > 0 and "Coat Weight" in b.inputs:
        b.inputs["Coat Weight"].default_value = coat
    if sheen > 0 and "Sheen Weight" in b.inputs:
        b.inputs["Sheen Weight"].default_value = sheen
    col_socket = None
    if vcol or noise > 0:
        rgb = nt.nodes.new("ShaderNodeRGB")
        rgb.outputs[0].default_value = (*srgb(color), 1.0)
        col_socket = rgb.outputs[0]
        if vcol:
            attr = nt.nodes.new("ShaderNodeAttribute")
            attr.attribute_name = "Col"
            mul = nt.nodes.new("ShaderNodeMix")
            mul.data_type = "RGBA"
            mul.blend_type = "MULTIPLY"
            mul.inputs["Factor"].default_value = 1.0
            nt.links.new(col_socket, mul.inputs[6])
            nt.links.new(attr.outputs["Color"], mul.inputs[7])
            col_socket = mul.outputs[2]
        if noise > 0:
            tex = nt.nodes.new("ShaderNodeTexNoise")
            nt.links.new(_obj_coords(nt), tex.inputs["Vector"])
            tex.inputs["Scale"].default_value = noise_scale
            tex.inputs["Detail"].default_value = 6.0
            ramp = nt.nodes.new("ShaderNodeMapRange")
            ramp.inputs["To Min"].default_value = 1.0 - noise
            ramp.inputs["To Max"].default_value = 1.0 + noise * 0.6
            nt.links.new(tex.outputs["Fac"], ramp.inputs["Value"])
            mul2 = nt.nodes.new("ShaderNodeMix")
            mul2.data_type = "RGBA"
            mul2.blend_type = "MULTIPLY"
            mul2.inputs["Factor"].default_value = 1.0
            nt.links.new(col_socket, mul2.inputs[6])
            val = nt.nodes.new("ShaderNodeCombineColor")
            for i in range(3):
                nt.links.new(ramp.outputs[0], val.inputs[i])
            nt.links.new(val.outputs[0], mul2.inputs[7])
            col_socket = mul2.outputs[2]
        nt.links.new(col_socket, b.inputs["Base Color"])
    if bump > 0:
        tex = nt.nodes.new("ShaderNodeTexNoise")
        nt.links.new(_obj_coords(nt), tex.inputs["Vector"])
        tex.inputs["Scale"].default_value = bump_scale
        tex.inputs["Detail"].default_value = 8.0
        bn = nt.nodes.new("ShaderNodeBump")
        bn.inputs["Strength"].default_value = bump
        nt.links.new(tex.outputs["Fac"], bn.inputs["Height"])
        nt.links.new(bn.outputs["Normal"], b.inputs["Normal"])
    return m


def mat_leaf(name, color, rough=0.45, trans=0.28, gloss=0.5):
    """Leaf: per-leaf colour from the 'Col' attribute, a little translucency."""
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = mat_basic(name, color, rough=rough, vcol=True, spec=gloss)
    nt = m.node_tree
    b = _bsdf(m)
    out = nt.nodes["Material Output"]
    tr = nt.nodes.new("ShaderNodeBsdfTranslucent")
    # translucent tint = the leaf colour, brightened toward yellow-green
    attr = nt.nodes.new("ShaderNodeAttribute")
    attr.attribute_name = "Col"
    rgb = nt.nodes.new("ShaderNodeRGB")
    c = srgb(color)
    rgb.outputs[0].default_value = (min(c[0] * 1.5, 1), min(c[1] * 1.4, 1), c[2] * 0.7, 1.0)
    mul = nt.nodes.new("ShaderNodeMix")
    mul.data_type = "RGBA"
    mul.blend_type = "MULTIPLY"
    mul.inputs["Factor"].default_value = 1.0
    nt.links.new(rgb.outputs[0], mul.inputs[6])
    nt.links.new(attr.outputs["Color"], mul.inputs[7])
    nt.links.new(mul.outputs[2], tr.inputs["Color"])
    mix = nt.nodes.new("ShaderNodeMixShader")
    mix.inputs["Fac"].default_value = trans
    nt.links.new(b.outputs[0], mix.inputs[1])
    nt.links.new(tr.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    return m


def mat_glass(name="Glass", tint="#e8f2f0", rough=0.04, alpha=0.18):
    """Thin greenhouse glazing: mostly see-through with a sky reflection."""
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = _bsdf(m)
    b.inputs["Base Color"].default_value = (*srgb(tint), 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Alpha"].default_value = alpha
    if "Specular IOR Level" in b.inputs:
        b.inputs["Specular IOR Level"].default_value = 1.0
    return m


def mat_holdout(name="Holdout"):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        if n.type != "OUTPUT_MATERIAL":
            nt.nodes.remove(n)
    h = nt.nodes.new("ShaderNodeHoldout")
    nt.links.new(h.outputs[0], nt.nodes["Material Output"].inputs["Surface"])
    return m


# ── mesh builder ─────────────────────────────────────────────────────────────
class MB:
    """Accumulates many small parts into one mesh (fast for thousands of leaves).
    Each face gets a material slot and a per-part colour (the 'Col' attribute)."""

    def __init__(self, name):
        self.name = name
        self.verts: list = []
        self.faces: list = []
        self.fmat: list = []
        self.fcol: list = []
        self.smooth: list = []
        self.mats: list = []

    def _mi(self, mat):
        if mat not in self.mats:
            self.mats.append(mat)
        return self.mats.index(mat)

    def add(self, verts, faces, mat, col=(1, 1, 1), smooth=True):
        base = len(self.verts)
        self.verts.extend([tuple(v) for v in verts])
        mi = self._mi(mat)
        for f in faces:
            self.faces.append(tuple(base + i for i in f))
            self.fmat.append(mi)
            self.fcol.append(col)
            self.smooth.append(smooth)

    def build(self, parent=None, holdout=False, shadow_catcher=False, camera_visible=True):
        me = bpy.data.meshes.new(self.name)
        me.from_pydata(self.verts, [], self.faces)
        for m in self.mats:
            me.materials.append(m)
        me.polygons.foreach_set("material_index", self.fmat)
        me.polygons.foreach_set("use_smooth", self.smooth)
        attr = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        cols = []
        for p, c in zip(me.polygons, self.fcol):
            lc = (*c[:3], 1.0)
            cols.extend([lc] * p.loop_total)
        flat = [v for c in cols for v in c]
        attr.data.foreach_set("color", flat)
        me.validate()
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        ob.parent = parent if parent is not None else root()
        ob.is_holdout = holdout
        ob.is_shadow_catcher = shadow_catcher
        ob.visible_camera = camera_visible
        return ob

    # primitives ---------------------------------------------------------------
    def box(self, center, size, mat, col=(1, 1, 1), rot_z=0.0, smooth=False):
        cx, cy, cz = center
        sx, sy, sz = (s * 0.5 for s in size)
        R = Matrix.Rotation(rot_z, 3, "Z")
        pts = []
        for z in (-sz, sz):
            for (x, y) in ((-sx, -sy), (sx, -sy), (sx, sy), (-sx, sy)):
                v = R @ Vector((x, y, z))
                pts.append((cx + v.x, cy + v.y, cz + v.z))
        faces = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        self.add(pts, faces, mat, col, smooth)

    def tube(self, pts, radii, mat, col=(1, 1, 1), sides=7, cap=True):
        """Tube through pts (list of Vector) with per-point radius."""
        if len(pts) < 2:
            return
        pts = [Vector(p) for p in pts]
        rings = []
        prev_n = None
        for i, p in enumerate(pts):
            if i == 0:
                t = pts[1] - pts[0]
            elif i == len(pts) - 1:
                t = pts[-1] - pts[-2]
            else:
                t = pts[i + 1] - pts[i - 1]
            t = t.normalized() if t.length > 1e-9 else Vector((0, 0, 1))
            if prev_n is None:
                ref = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))
                n = t.cross(ref).normalized()
            else:
                n = (prev_n - t * prev_n.dot(t))
                n = n.normalized() if n.length > 1e-6 else t.orthogonal().normalized()
            prev_n = n
            bnorm = t.cross(n)
            r = radii[i]
            ring = []
            for k in range(sides):
                a = 2 * math.pi * k / sides
                ring.append(p + (n * math.cos(a) + bnorm * math.sin(a)) * r)
            rings.append(ring)
        verts = [v for ring in rings for v in ring]
        faces = []
        for i in range(len(rings) - 1):
            for k in range(sides):
                a = i * sides + k
                b = i * sides + (k + 1) % sides
                faces.append((a, b, b + sides, a + sides))
        if cap:
            last = (len(rings) - 1) * sides
            faces.append(tuple(last + k for k in range(sides)))
        self.add(verts, faces, mat, col, True)

    def ellipsoid(self, center, radii, mat, col=(1, 1, 1), segs=10, rings=7, rot=None,
                  taper=0.0, smooth=True):
        """Ellipsoid; taper > 0 narrows the top (pear / fig / mango shapes)."""
        c = Vector(center)
        R = rot if rot is not None else Matrix.Identity(3)
        verts = []
        for j in range(rings + 1):
            th = math.pi * j / rings            # 0 = bottom
            z = -math.cos(th)
            rr = math.sin(th)
            k = 1.0 - taper * (z + 1.0) * 0.5
            for i in range(segs):
                ph = 2 * math.pi * i / segs
                v = Vector((math.cos(ph) * rr * radii[0] * k, math.sin(ph) * rr * radii[1] * k, z * radii[2]))
                verts.append(c + R @ v)
        faces = []
        for j in range(rings):
            for i in range(segs):
                a = j * segs + i
                b = j * segs + (i + 1) % segs
                faces.append((a, b, b + segs, a + segs))
        self.add(verts, faces, mat, col, smooth)


def frame_from(direction: Vector, up_hint=Vector((0, 0, 1))):
    """Orthonormal (tangent, side, normal) with tangent along direction."""
    t = direction.normalized()
    s = t.cross(up_hint)
    if s.length < 1e-4:
        s = t.cross(Vector((1, 0, 0)))
    s.normalize()
    n = s.cross(t).normalized()
    return t, s, n


# ── leaves ───────────────────────────────────────────────────────────────────
def leaf_width(shape: str, t: float) -> float:
    """Half-width profile 0..1 along a pinnate leaf (t = 0 at the stalk)."""
    s = math.sin(math.pi * min(max(t, 0.0), 1.0))
    if shape == "lance":
        return s ** 1.3 * (1.0 - 0.35 * t)
    if shape == "ovate":
        return s ** 0.8 * (1.0 - 0.25 * t)
    if shape == "obovate":
        return s ** 0.9 * (0.65 + 0.35 * t)
    if shape == "strap":
        return min(1.0, 4.0 * t) * (1.0 - t ** 4) * 0.95
    if shape == "paddle":
        return min(1.0, 5.0 * t) * max(0.0, 1.0 - t ** 5) ** 0.5
    if shape == "needle":
        return 1.0 - t
    if shape == "round":
        return s ** 0.6
    return s ** 0.9  # elliptic


def add_leaf(mb: MB, base, direction, length, width, mat, col, shape="elliptic",
             fold=0.25, droop=0.25, twist=0.0, nu=3, nv=7, up=Vector((0, 0, 1)), serr=0.0, rng=None,
             tears=()):
    """A pinnate leaf as a curved strip. direction = where the tip points."""
    base = Vector(base)
    t_ax, s_ax, n_ax = frame_from(Vector(direction), up)
    if twist:
        R = Matrix.Rotation(twist, 3, t_ax)
        s_ax = R @ s_ax
        n_ax = R @ n_ax
    verts = []
    for j in range(nv + 1):
        t = j / nv
        w = leaf_width(shape, t) * width
        if serr and rng and 0 < j < nv:
            w *= 1.0 + serr * (rng.random() - 0.5)
        # droop: the blade bends down toward the tip
        along = t * length
        drop = droop * length * t * t
        for i in range(-nu, nu + 1):
            u = i / nu
            x = u * w
            z = -fold * abs(u) * w * 0.8 + (abs(u) ** 2) * w * 0.12
            p = base + t_ax * along + s_ax * x + n_ax * (z - drop)
            verts.append(p)
    faces = []
    row = 2 * nu + 1
    for j in range(nv):
        for i in range(row - 1):
            if j in tears and (i < nu - 1 or i > nu):
                continue          # a tear from the edge toward the midrib
            a = j * row + i
            faces.append((a, a + 1, a + 1 + row, a + row))
    mb.add(verts, faces, mat, col, True)


def add_palmate(mb: MB, base, direction, size, mat, col, lobes=3, lobe_depth=0.35,
                cup=0.15, droop=0.2, up=Vector((0, 0, 1)), sinus=0.25, rings=3, segs=28,
                elong=1.0, teeth_amt=0.035, rng=None):
    """A lobed leaf (hop, grape, fig, maple-like) as a polar fan from the stalk.
    lobes = number of points; lobe_depth = how deep the cuts are."""
    base = Vector(base)
    t_ax, s_ax, n_ax = frame_from(Vector(direction), up)
    centre = base + t_ax * size * 0.45
    _r = rng or random.Random(hash((round(base.x, 4), round(base.y, 4), round(base.z, 4))))
    irr = [1.0 + (_r.random() - 0.5) * 0.12 for _ in range(segs)]
    verts = [centre - n_ax * droop * size * 0.1]
    for r in range(1, rings + 1):
        f = r / rings
        for i in range(segs):
            ph = -math.pi + 2 * math.pi * (i + 0.5) / segs   # 0 = toward the tip
            # lobed outline: peaks at the lobe centres, spread over +-150 deg
            span = math.radians(150)
            q = (ph + span) / (2 * span)
            lob = 0.0
            if 0.0 <= q <= 1.0 and lobes > 1:
                lob = abs(math.cos(math.pi * q * (lobes - 1) * 0.5 * 2 / 2))
                lob = abs(math.cos(math.pi * q * (lobes - 1) / 2.0)) if False else lob
                cq = abs(math.cos(math.pi * q * (lobes - 1)))
                lob = 1.0 - lobe_depth * (1.0 - cq ** 0.35)
                # outer lobes a little shorter, like a real hand-shaped leaf
                lob *= 1.0 - 0.25 * abs(q - 0.5) * 2.0 * (lobes > 3)
            elif lobes <= 1:
                lob = 1.0
            else:
                lob = 1.0 - lobe_depth
            # sinus where the stalk joins
            back = max(0.0, math.cos(ph - math.pi))   # 1 at the stalk side
            teeth = 1.0 + teeth_amt * math.sin(ph * segs * 0.5)
            rad = size * 0.55 * lob * teeth * irr[i] * (1.0 - sinus * back ** 6)
            x = math.sin(ph) * rad * f
            y = math.cos(ph) * rad * f * elong
            z = cup * size * (f ** 2) - droop * size * max(0.0, y / size) ** 2
            verts.append(centre + s_ax * x + t_ax * y + n_ax * z)
    faces = []
    for i in range(segs):
        faces.append((0, 1 + i, 1 + (i + 1) % segs))
    for r in range(rings - 1):
        a0 = 1 + r * segs
        a1 = 1 + (r + 1) * segs
        for i in range(segs):
            faces.append((a0 + i, a1 + i, a1 + (i + 1) % segs, a0 + (i + 1) % segs))
    mb.add(verts, faces, mat, col, True)


def jitter_col(rng, base=1.0, amt=0.12, hue=0.06):
    """Per-leaf colour multiplier around white."""
    v = base * (1.0 + (rng.random() - 0.5) * amt * 2)
    h = (rng.random() - 0.5) * hue * 2
    return (v * (1.0 - h), v, v * (1.0 + h * 0.5))


# ── framing + render ─────────────────────────────────────────────────────────
VIEW = Vector((0.0, math.cos(EL), -math.sin(EL)))
UP = Vector((0.0, math.sin(EL), math.cos(EL)))


def to_screen(p_scaled: Vector):
    """Scaled-space point -> (x metres right, y metres up) on screen."""
    return p_scaled.x, p_scaled.dot(UP)


def world_to_screen(x, y, z):
    return to_screen(Vector((x, y * NORTH_SQ, z * ZSQ)))


def _bounds(include_shadows=True, shadow_rect=None):
    xs, ys = [], []
    dg = bpy.context.evaluated_depsgraph_get()
    for ob in bpy.context.scene.objects:
        if ob.type != "MESH" or not ob.visible_camera and not ob.is_shadow_catcher:
            continue
        if ob.is_shadow_catcher or ob.is_holdout or ob.get("no_frame"):
            continue
        ev = ob.evaluated_get(dg)
        mw = ev.matrix_world
        me = ev.to_mesh()
        for v in me.vertices:
            p = mw @ v.co
            sx, sy = to_screen(p)
            xs.append(sx)
            ys.append(sy)
            if include_shadows and p.z > 0.01:
                t = -p.z / SUN_DIR.z
                g = p + SUN_DIR * t
                if shadow_rect:
                    # clamp to the shadow catcher (world metres, unscaled)
                    gx = min(max(g.x, shadow_rect[0]), shadow_rect[2])
                    gy = min(max(g.y / NORTH_SQ, shadow_rect[1]), shadow_rect[3]) * NORTH_SQ
                    g = Vector((gx, gy, 0.0))
                sx, sy = to_screen(g)
                xs.append(sx)
                ys.append(sy)
        ev.to_mesh_clear()
    return min(xs), max(xs), min(ys), max(ys)


def frame(margin_px=4, include_shadows=True, shadow_rect=None, fixed=None):
    """Fit the ortho camera around everything at exactly PXM px per metre.
    fixed = (left, right, bottom, top) in screen metres to force a frame.
    Returns (width_px, height_px, anchor_px) — anchor = where world origin lands."""
    if fixed:
        x0, x1, y0, y1 = fixed
    else:
        x0, x1, y0, y1 = _bounds(include_shadows, shadow_rect)
        m = margin_px / PXM
        x0 -= m; x1 += m; y0 -= m; y1 += m
    w = max(1, int(math.ceil((x1 - x0) * PXM)))
    h = max(1, int(math.ceil((y1 - y0) * PXM)))
    x1 = x0 + w / PXM
    y0 = y1 - h / PXM
    sc = bpy.context.scene
    cam = sc.camera
    if cam is None:
        cd = bpy.data.cameras.new("Cam")
        cd.type = "ORTHO"
        cam = bpy.data.objects.new("Cam", cd)
        sc.collection.objects.link(cam)
        sc.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = max(w, h) / PXM
    cam.data.clip_start = 0.1
    cam.data.clip_end = 1000.0
    cam.rotation_euler = (math.pi / 2 - EL, 0.0, 0.0)
    cx = (x0 + x1) * 0.5
    cy = (y0 + y1) * 0.5
    cam.location = Vector((cx, 0, 0)) + UP * cy - VIEW * 300.0
    sc.render.resolution_x = w
    sc.render.resolution_y = h
    ox, oy = to_screen(Vector((0, 0, 0)))
    anchor = ((ox - x0) * PXM, (y1 - oy) * PXM)
    return w, h, anchor


def render(path: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def load_px(path):
    im = bpy.data.images.load(path)
    im.colorspace_settings.name = "Non-Color"
    w, h = im.size
    a = np.empty(w * h * 4, dtype=np.float32)
    im.pixels.foreach_get(a)
    bpy.data.images.remove(im)
    return a.reshape(h, w, 4)


def save_px(a, path):
    h, w, _ = a.shape
    im = bpy.data.images.new("out", w, h, alpha=True)
    im.colorspace_settings.name = "Non-Color"
    im.pixels.foreach_set(a.astype(np.float32).ravel())
    im.file_format = "PNG"
    im.filepath_raw = path
    im.save()
    bpy.data.images.remove(im)


def soften_shadow(path, strength=0.62):
    """Thin the ground shadow (black, no colour) and let it die out before the canvas edge,
    so it reads as soft forest light you can still see the ground through."""
    a = load_px(path)
    lum = a[..., :3].max(axis=2)
    shade = np.clip(1.0 - lum * 9.0, 0.0, 1.0)
    h, w = lum.shape
    x = np.minimum(np.arange(w), np.arange(w)[::-1])[None, :]
    y = np.minimum(np.arange(h), np.arange(h)[::-1])[:, None]
    edge = np.clip(np.minimum(x, y) / 10.0, 0.0, 1.0)
    al = a[..., 3]
    a[..., 3] = al * (1.0 - shade) + np.clip((al - 0.07) / 0.93, 0.0, 1.0) * shade * strength * edge
    a[..., :3][a[..., 3] <= 0.002] = 0.0
    save_px(a, path)


class Meta:
    """Collects anchors into a JSON file next to the sprites."""

    def __init__(self, path):
        self.path = path
        self.data = {}
        if os.path.exists(path):
            with open(path) as f:
                self.data = json.load(f)
        self.data["game_px_per_m"] = GAME_PXM
        self.data["render_scale"] = RENDER_SCALE

    def put(self, key, w, h, anchor, **extra):
        d = {"w": w, "h": h, "anchor": [round(anchor[0], 2), round(anchor[1], 2)]}
        d.update(extra)
        self.data.setdefault("sprites", {})[key] = d

    def save(self):
        os.makedirs(os.path.dirname(self.path), exist_ok=True)
        with open(self.path, "w") as f:
            json.dump(self.data, f, indent=1, sort_keys=True)


def shadow_plane(x0, y0, x1, y1, z=0.0, name="ShadowCatcher"):
    """Invisible ground that keeps only the shadows cast on it (world metres)."""
    mb = MB(name)
    mb.add([(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], [(0, 1, 2, 3)],
           mat_basic("Catcher", "#808080"))
    return mb.build(shadow_catcher=True)


def rng_for(*keys) -> random.Random:
    return random.Random("|".join(str(k) for k in keys))
