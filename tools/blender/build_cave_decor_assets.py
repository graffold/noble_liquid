"""Cave stone & copper taproom decor — Blender 3D models rendered as game sprites.

Builds every piece the Cave Stone Decor catalog sells (scripts/taproom/cave_taproom_decor.gd):

  * three BAR TOPS that replace the counter's top surface:
      hammered_copper_bar_top          hammered copper with a riveted brass front band
      slate_copper_inlay_bar_top       cleft slate slabs joined by kintsugi copper seams
      veined_cave_marble_flight_rail   polished veined marble with a recessed copper drip rail
    each rendered twice: "front" (the open taproom view, seen from the customer side at the
    same squashed angle as assets/taproom/bar/bar_<style>.png) and "side" (the closed view,
    straight down like bar_<style>_side.png).
  * cave_rock_mosaic                 a slate / marble / quartz / copper floor runner that runs
                                     under the bar stools (top-down, like the floor tiles)
  * raw_quartz_copper_accents        a hammered-copper draft tower for the bar top and backlit
                                     raw-quartz sconces for the bar front

Every long piece is a strip whose textures repeat exactly every PERIOD game px, so the game
cuts it into a left end, a repeatable middle and a right end and stretches it to ANY bar
length (CaveTaproomDecorView). Output (2 image px per game px, like the bar art):
assets/taproom/cave_decor/*.png + cave_decor_meta.json.

Run with Blender 4.2+ (or the `bpy` wheel from PyPI):
  blender -b --factory-startup -P tools/blender/build_cave_decor_assets.py -- [outdir]
  python  tools/blender/build_cave_decor_assets.py [outdir]          (bpy wheel)
"""
from __future__ import annotations

import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

# ── settings ──────────────────────────────────────────────────────────────────
PX = 2.0                 # image px per game px (the game draws these at 0.5 scale)
PERIOD = 60.0            # game px: every strip texture repeats exactly this often
REPEATS = 6              # periods rendered per strip (end, 4 middles, end)
TEX_PX = 4               # texture px per game px
TILT = 60.0              # front-view camera tilt from straight down (depth x cos, height x sin)
TOP_DEPTH = 31.0         # bar top depth (room px): front edge -> back edge
TOP_THICK = 4.0          # slab thickness (its front lip shows under the top in the front view)
MOSAIC_DEPTH = 40.0      # floor runner depth (room px)
SAMPLES = 96


def _argv_outdir() -> str:
    argv = sys.argv
    extra = argv[argv.index("--") + 1:] if "--" in argv else argv[1:]
    extra = [a for a in extra if not a.startswith("-") and not a.endswith(".py")]
    if extra:
        return extra[0]
    return os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "taproom", "cave_decor")


OUT = os.path.abspath(_argv_outdir())
os.makedirs(OUT, exist_ok=True)
META: dict = {}
RNG = np.random.default_rng(1729)


# ── tileable noise (periodic in u so the strips repeat seamlessly) ────────────
def value_noise(h: int, w: int, cy: int, cx: int, rng, wrap_y: bool = False) -> np.ndarray:
    """Smooth value noise on a cx x cy lattice, wrapping in x (and y if asked)."""
    grid = rng.random((cy + 1, cx))
    if wrap_y:
        grid[cy] = grid[0]
    ys = np.clip(np.arange(h) / h * cy, 0, cy - 1e-6)
    xs = np.arange(w) / w * cx
    y0 = np.floor(ys).astype(int)
    x0 = np.floor(xs).astype(int)
    fy = ys - y0
    fx = xs - x0
    sy = fy * fy * (3 - 2 * fy)
    sx = fx * fx * (3 - 2 * fx)
    x1 = (x0 + 1) % cx
    y1 = np.minimum(y0 + 1, cy)
    a = grid[y0][:, x0]
    b = grid[y0][:, x1]
    c = grid[y1][:, x0]
    d = grid[y1][:, x1]
    top = a + (b - a) * sx[None, :]
    bot = c + (d - c) * sx[None, :]
    return top + (bot - top) * sy[:, None]


def fbm(h: int, w: int, cx: int, cy: int, octaves: int, rng, gain: float = 0.5) -> np.ndarray:
    out = np.zeros((h, w))
    amp, total = 1.0, 0.0
    for o in range(octaves):
        out += amp * value_noise(h, w, max(1, cy * 2 ** o), cx * 2 ** o, rng)
        total += amp
        amp *= gain
    return out / total


def voronoi_f1(h: int, w: int, n: int, rng, aspect: float) -> np.ndarray:
    """Distance to the nearest of n random points, wrapping in x (u). aspect = w/h in world."""
    pts = rng.random((n, 2))
    u = (np.arange(w) + 0.5) / w
    v = (np.arange(h) + 0.5) / h
    uu, vv = np.meshgrid(u, v)
    best = np.full((h, w), 9.0)
    for px, py in pts:
        for shift in (-1.0, 0.0, 1.0):
            du = (uu - (px + shift)) * aspect
            dv = vv - py
            best = np.minimum(best, np.sqrt(du * du + dv * dv))
    return best


def smooth(e0: float, e1: float, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


# ── blender helpers ───────────────────────────────────────────────────────────
def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    try:
        import addon_utils
        addon_utils.enable("cycles", default_set=True)
    except Exception:
        pass
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = True
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.render.resolution_percentage = 100
    # Warm cellar sky: metal + polished stone reflect a soft gradient, not flat grey.
    world = bpy.data.worlds.new("World")
    sc.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    grad = nt.nodes.new("ShaderNodeTexGradient")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    mapping = nt.nodes.new("ShaderNodeMapping")
    coord = nt.nodes.new("ShaderNodeTexCoord")
    mapping.inputs["Rotation"].default_value = (0, math.radians(90), 0)   # gradient runs up z
    nt.links.new(coord.outputs["Generated"], mapping.inputs["Vector"])
    nt.links.new(mapping.outputs["Vector"], grad.inputs["Vector"])
    nt.links.new(grad.outputs["Fac"], ramp.inputs["Fac"])
    ramp.color_ramp.elements[0].color = (0.05, 0.04, 0.03, 1)
    ramp.color_ramp.elements[0].position = 0.35
    mid = ramp.color_ramp.elements.new(0.7)
    mid.color = (0.45, 0.36, 0.26, 1)
    ramp.color_ramp.elements[-1].color = (0.95, 0.86, 0.72, 1)
    nt.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 0.45
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])
    # Key light from the customer side, high and a little left (like the bar renders).
    sun = bpy.data.lights.new("Key", "SUN")
    sun.energy = 2.1
    sun.angle = math.radians(10)
    sun.color = (1.0, 0.94, 0.86)
    so = bpy.data.objects.new("Key", sun)
    so.rotation_euler = (math.radians(42), 0, math.radians(-32))
    sc.collection.objects.link(so)


def np_image(name: str, arr: np.ndarray, non_color: bool = False):
    """arr: (h, w, 3|4) or (h, w) floats 0..1, row 0 = v 0 (bottom in Blender)."""
    if arr.ndim == 2:
        arr = np.stack([arr, arr, arr], axis=-1)
    h, w = arr.shape[:2]
    if arr.shape[2] == 3:
        arr = np.concatenate([arr, np.ones((h, w, 1))], axis=-1)
    img = bpy.data.images.new(name, w, h, alpha=True, float_buffer=True)
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(np.clip(arr, 0, 1).astype(np.float32).ravel())
    img.pack()
    return img


def textured_material(name: str, color, rough, metal, height, bump_dist: float = 0.6,
                      coat: float = 0.0, emission=None, emission_strength: float = 0.0,
                      transmission: float = 0.0):
    """Principled BSDF fed by numpy maps (all (h, w) or (h, w, 3), periodic in u)."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    uv = nt.nodes.new("ShaderNodeTexCoord")

    def tex(arr, label, non_color):
        node = nt.nodes.new("ShaderNodeTexImage")
        node.image = np_image(f"{name}_{label}", arr, non_color)
        node.extension = "REPEAT"
        node.interpolation = "Cubic"
        nt.links.new(uv.outputs["UV"], node.inputs["Vector"])
        return node

    nt.links.new(tex(color, "col", False).outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex(rough, "rough", True).outputs["Color"], bsdf.inputs["Roughness"])
    nt.links.new(tex(metal, "metal", True).outputs["Color"], bsdf.inputs["Metallic"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Distance"].default_value = bump_dist
    bump.inputs["Strength"].default_value = 1.0
    nt.links.new(tex(height, "height", True).outputs["Color"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    if coat > 0 and "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = coat
        bsdf.inputs["Coat Roughness"].default_value = 0.08
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    if transmission > 0:
        bsdf.inputs["Transmission Weight"].default_value = transmission
    return m


def plain_material(name: str, color, rough: float = 0.5, metal: float = 0.0, emission=None,
                   emission_strength: float = 0.0, transmission: float = 0.0, ior: float = 1.45,
                   coat: float = 0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    if transmission > 0:
        bsdf.inputs["Transmission Weight"].default_value = transmission
        bsdf.inputs["IOR"].default_value = ior
    if coat > 0:
        bsdf.inputs["Coat Weight"].default_value = coat
    return m


def hammered_metal_material(name: str, base, dimple_n: int = 18, rough=(0.22, 0.42)):
    """Small hammered-copper/brass material for round parts (generated coords, not UV)."""
    h, w = 128, 256
    f1 = voronoi_f1(h, w, dimple_n * 3, RNG, 2.0)
    hgt = np.clip(f1 / f1.max(), 0, 1) ** 0.6
    col = np.ones((h, w, 3)) * np.array(base)[None, None, :]
    col *= (0.82 + 0.25 * hgt)[..., None]
    r = rough[0] + (rough[1] - rough[0]) * (1 - hgt)
    return textured_material(name, col, r, np.ones((h, w)), hgt, bump_dist=0.35)


def strip_uv(obj, period: float, depth: float) -> None:
    """Per-face planar UVs: u = x / period everywhere, v from the face's other axis."""
    me = obj.data
    if not me.uv_layers:
        me.uv_layers.new(name="UV")
    uv = me.uv_layers.active.data
    for poly in me.polygons:
        n = poly.normal
        for li in poly.loop_indices:
            co = obj.matrix_world @ me.vertices[me.loops[li].vertex_index].co
            if abs(n.z) > 0.6:
                uv[li].uv = (co.x / period, co.y / depth)
            elif abs(n.y) > 0.6:
                uv[li].uv = (co.x / period, 0.02 + (-co.z) / depth * 0.25)
            else:
                uv[li].uv = (co.y / period, 0.02 + (-co.z) / depth * 0.25)


def box(name: str, x0, x1, y0, y1, z0, z1, mat=None, bevel: float = 0.0, segs: int = 2):
    bpy.ops.mesh.primitive_cube_add(size=1)
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = ((x1 - x0), (y1 - y0), (z1 - z0))
    ob.location = ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=True)
    if bevel > 0:
        mod = ob.modifiers.new("Bevel", "BEVEL")
        mod.width = bevel
        mod.segments = segs
        mod.limit_method = "ANGLE"
        bpy.ops.object.modifier_apply(modifier=mod.name)
    if mat is not None:
        ob.data.materials.append(mat)
    return ob


def cylinder(name: str, r: float, depth: float, loc, rot=(0, 0, 0), mat=None, verts: int = 32,
             bevel: float = 0.0):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, vertices=verts, location=loc, rotation=rot)
    ob = bpy.context.active_object
    ob.name = name
    if bevel > 0:
        mod = ob.modifiers.new("Bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 2
        bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.ops.object.shade_smooth()
    if mat is not None:
        ob.data.materials.append(mat)
    return ob


def sphere(name: str, r: float, loc, mat=None, scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=loc, segments=16, ring_count=8)
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = scale
    bpy.ops.object.shade_smooth()
    if mat is not None:
        ob.data.materials.append(mat)
    return ob


def mesh_points(objs) -> list:
    pts = []
    for ob in objs:
        if ob.type != "MESH":
            continue
        for v in ob.data.vertices:
            pts.append(ob.matrix_world @ v.co)
    return pts


class OrthoShot:
    """An orthographic camera framed tight on some objects, PX image px per game px."""

    def __init__(self, tilt_deg: float, objs, margin: float = 2.0):
        sc = bpy.context.scene
        cam_data = bpy.data.cameras.new("Cam")
        cam_data.type = "ORTHO"
        self.cam = bpy.data.objects.new("Cam", cam_data)
        sc.collection.objects.link(self.cam)
        sc.camera = self.cam
        self.cam.rotation_euler = (math.radians(tilt_deg), 0, 0)
        bpy.context.view_layer.update()
        m = self.cam.matrix_world.to_3x3()
        self.right = m @ Vector((1, 0, 0))
        self.up = m @ Vector((0, 1, 0))
        self.fwd = m @ Vector((0, 0, -1))
        pts = mesh_points(objs)
        xs = [p.dot(self.right) for p in pts]
        ys = [p.dot(self.up) for p in pts]
        x0, x1 = min(xs) - margin, max(xs) + margin
        y0, y1 = min(ys) - margin, max(ys) + margin
        self.resx = int(math.ceil((x1 - x0) * PX))
        self.resy = int(math.ceil((y1 - y0) * PX))
        self.cx = x0 + self.resx / PX / 2
        self.cy = y0 + self.resy / PX / 2
        sc.render.resolution_x = self.resx
        sc.render.resolution_y = self.resy
        cam_data.ortho_scale = max(self.resx, self.resy) / PX
        cam_data.clip_start = 0.1
        cam_data.clip_end = 5000
        center = self.right * self.cx + self.up * self.cy
        self.cam.location = center - self.fwd * 1000

    def px(self, p) -> list:
        """World point -> image pixel (x right, y down)."""
        p = Vector(p)
        x = (p.dot(self.right) - self.cx) * PX + self.resx / 2
        y = self.resy / 2 - (p.dot(self.up) - self.cy) * PX
        return [round(x, 2), round(y, 2)]

    def render(self, filename: str) -> dict:
        sc = bpy.context.scene
        sc.render.filepath = os.path.join(OUT, filename)
        bpy.ops.render.render(write_still=True)
        print("rendered", filename, self.resx, "x", self.resy)
        return {"w": self.resx, "h": self.resy}


# ── bar-top textures (u: one PERIOD, v: front edge 0 -> back edge 1) ─────────
def tex_size(depth: float = TOP_DEPTH):
    return int(depth * TEX_PX), int(PERIOD * TEX_PX)


def maps_hammered_copper():
    h, w = tex_size()
    aspect = PERIOD / TOP_DEPTH
    f1 = voronoi_f1(h, w, 70, RNG, aspect)
    dimple = np.clip(f1 / np.percentile(f1, 98), 0, 1) ** 0.55
    tarnish = fbm(h, w, 3, 2, 4, RNG)
    v = (np.arange(h)[:, None] + 0.5) / h * np.ones((1, w))
    u = (np.arange(w)[None, :] + 0.5) / w * np.ones((h, 1))
    copper = np.array([0.86, 0.44, 0.22])
    deep = np.array([0.55, 0.24, 0.11])
    patina = np.array([0.32, 0.58, 0.48])
    col = copper[None, None, :] * (0.78 + 0.3 * dimple[..., None])
    col = col * (1 - 0.35 * smooth(0.55, 0.85, tarnish)[..., None]) + deep * 0.35 * smooth(0.55, 0.85, tarnish)[..., None]
    pat = smooth(0.25, 0.0, dimple) * smooth(0.45, 0.75, tarnish)
    col = col * (1 - 0.55 * pat[..., None]) + patina * 0.55 * pat[..., None]
    rough = 0.20 + 0.25 * (1 - dimple) + 0.35 * pat
    metal = 1.0 - 0.7 * pat
    height = dimple * 0.9
    # brass band along the front edge with a rolled groove + a rivet every quarter period
    band = v < 0.16
    brass = np.array([0.90, 0.70, 0.32])
    col[band] = brass * (0.9 + 0.12 * dimple[band][:, None])
    rough[band] = 0.22
    metal[band] = 1.0
    height[band] = 0.9
    groove = (v > 0.16) & (v < 0.20)
    col[groove] = deep * 0.7
    height[groove] = 0.1
    ru = (u * 4) % 1.0
    rivet = ((ru - 0.5) * PERIOD / 4) ** 2 + ((v - 0.08) * TOP_DEPTH) ** 2 < 0.85 ** 2
    col[rivet] = np.array([0.98, 0.82, 0.45])
    height[rivet] = 1.0
    rough[rivet] = 0.15
    return col, rough, metal, height


def maps_slate_copper():
    h, w = tex_size()
    v = (np.arange(h)[:, None] + 0.5) / h * np.ones((1, w))
    u = (np.arange(w)[None, :] + 0.5) / w * np.ones((h, 1))
    cleft = fbm(h, w, 6, 1, 5, RNG, 0.55)            # long cleft ripples run along the slab
    grain = fbm(h, w, 24, 6, 3, RNG)
    slate = np.array([0.075, 0.085, 0.10])
    blue = np.array([0.10, 0.13, 0.16])
    mix = smooth(0.35, 0.7, cleft)[..., None]
    col = slate * (1 - mix) + blue * mix
    col = col * (0.85 + 0.3 * grain[..., None])
    rough = 0.55 + 0.3 * grain
    metal = np.zeros((h, w))
    height = 0.45 + 0.4 * cleft + 0.1 * grain
    # Kintsugi seams: a wavy copper-filled crack where two slabs meet (twice a period),
    # with a hair-thin branch off each one.
    copper = np.array([0.88, 0.50, 0.24])
    for k, base in enumerate((0.25, 0.75)):
        wob = 0.035 * np.sin(v * math.pi * 3 + k * 1.7) + 0.02 * np.sin(v * math.pi * 7 + k)
        d = np.abs(((u - base - wob) + 0.5) % 1.0 - 0.5) * PERIOD
        seam = d < 0.75
        col[seam] = copper
        metal[seam] = 1.0
        rough[seam] = 0.25
        height[seam] = 0.95
        bu = base + 0.06 * (v - 0.3) + 0.03 * np.sin(v * 9 + k)
        bd = np.abs(((u - bu) + 0.5) % 1.0 - 0.5) * PERIOD
        branch = (bd < 0.4) & (v > 0.3) & (v < 0.62 + 0.1 * k)
        col[branch] = copper * 0.95
        metal[branch] = 1.0
        rough[branch] = 0.3
        height[branch] = 0.9
    # one straight inlaid copper channel just behind the front edge
    chan = (v > 0.13) & (v < 0.19)
    col[chan] = copper
    metal[chan] = 1.0
    rough[chan] = 0.22
    height[chan] = 0.85
    return col, rough, metal, height


def maps_marble_rail():
    h, w = tex_size()
    v = (np.arange(h)[:, None] + 0.5) / h * np.ones((1, w))
    u = (np.arange(w)[None, :] + 0.5) / w * np.ones((h, 1))
    turb = fbm(h, w, 4, 2, 5, RNG, 0.55)
    phase = 2 * math.pi * (1 * u) + v * 5.5 + turb * 7.0
    vein = np.abs(np.sin(phase)) ** 0.10
    fine = np.abs(np.sin(2 * math.pi * 3 * u + v * 11 + turb * 12)) ** 0.08
    cloud = fbm(h, w, 6, 3, 4, RNG)
    marble = np.array([0.93, 0.91, 0.87])
    grey = np.array([0.42, 0.42, 0.44])
    warm = np.array([0.78, 0.70, 0.60])
    col = marble[None, None, :] * (0.94 + 0.08 * cloud[..., None])
    vm = (1 - vein)[..., None]
    col = col * (1 - 0.9 * vm) + grey * 0.9 * vm
    fm = (1 - fine)[..., None] * 0.35
    col = col * (1 - fm) + warm * fm
    rough = np.full((h, w), 0.12)
    metal = np.zeros((h, w))
    height = np.full((h, w), 0.8)
    # recessed copper drip rail on the bartender's side, with a slotted grate
    tray = (v > 0.56) & (v < 0.84)
    lip = ((v > 0.53) & (v <= 0.56)) | ((v >= 0.84) & (v < 0.87))
    copper = np.array([0.84, 0.46, 0.23])
    col[lip] = copper * 1.1
    metal[lip] = 1.0
    rough[lip] = 0.2
    height[lip] = 0.85
    slot = ((u * 30) % 1.0) < 0.42
    col[tray] = copper * 0.85
    metal[tray] = 1.0
    rough[tray] = 0.3
    height[tray] = 0.35
    deep = tray & slot & (v > 0.6) & (v < 0.8)
    col[deep] = np.array([0.10, 0.06, 0.04])
    height[deep] = 0.0
    rough[deep] = 0.8
    return col, rough, metal, height


BAR_TOPS = {
    "hammered_copper_bar_top": (maps_hammered_copper, (0.90, 0.70, 0.32), 0.25, 1.0, 0.0),
    "slate_copper_inlay_bar_top": (maps_slate_copper, (0.13, 0.15, 0.17), 0.6, 0.0, 0.0),
    "veined_cave_marble_flight_rail": (maps_marble_rail, (0.88, 0.86, 0.82), 0.12, 0.0, 0.6),
}


def build_bar_top(item_id: str) -> None:
    maker, lip_col, lip_rough, lip_metal, coat = BAR_TOPS[item_id]
    col, rough, metal, height = maker()
    length = PERIOD * REPEATS
    for view in ("front", "side"):
        reset_scene()
        bump = 1.4 if item_id == "hammered_copper_bar_top" else 0.5
        top_mat = textured_material(item_id + "_top", col, rough, metal, height,
                                    bump_dist=bump, coat=coat)
        slab = box("Slab", 0, length, 0, TOP_DEPTH, -TOP_THICK, 0, None, bevel=0.7, segs=3)
        slab.data.materials.append(top_mat)
        strip_uv(slab, PERIOD, TOP_DEPTH)
        objs = [slab]
        if item_id == "hammered_copper_bar_top":
            # brass rivets along the front lip, one every quarter period
            brass = plain_material("Rivet", (0.95, 0.78, 0.40), 0.18, 1.0)
            for i in range(REPEATS * 4):
                x = (i + 0.5) * PERIOD / 4
                objs.append(sphere(f"Rivet{i}", 0.75, (x, -0.1, -TOP_THICK / 2), brass, (1, 0.5, 1)))
        if view == "front":
            shot = OrthoShot(TILT, objs)
            info = shot.render(f"top_{item_id}_front.png")
            a = shot.px((0, 0, 0))
            b = shot.px((length, 0, 0))
            back = shot.px((0, TOP_DEPTH, 0))
            lip = shot.px((0, 0, -TOP_THICK))
            info.update({"period": PERIOD * PX, "x0": a[0], "x1": b[0], "front_y": a[1],
                         "back_y": back[1], "lip_y": lip[1]})
        else:
            # closed view: the counter runs DOWN the screen, seen straight from above.
            # Rotate the slab so its length runs along image y (front edge on the left).
            rz = Matrix.Rotation(math.radians(90), 4, "Z")
            for ob in objs:
                ob.matrix_world = rz @ ob.matrix_world
            bpy.context.view_layer.update()
            shot = OrthoShot(0.0, objs)
            info = shot.render(f"top_{item_id}_side.png")
            # rotated +90 about Z: room x -> world +y, room front edge (y=0) -> world x=0,
            # back edge (y=TOP_DEPTH) -> world x=-TOP_DEPTH
            end0 = shot.px((0, 0, 0))
            end1 = shot.px((0, length, 0))
            back = shot.px((-TOP_DEPTH, 0, 0))
            info.update({"period": PERIOD * PX, "y0": min(end0[1], end1[1]), "y1": max(end0[1], end1[1]),
                         "front_x": end0[0], "back_x": back[0]})
        META[f"top_{item_id}_{view}"] = info


# ── cave rock mosaic floor runner (top-down, under the bar stools) ───────────
def build_mosaic() -> None:
    reset_scene()
    h, w = int(MOSAIC_DEPTH * TEX_PX), int(PERIOD * TEX_PX)
    v = (np.arange(h)[:, None] + 0.5) / h * np.ones((1, w))
    u = (np.arange(w)[None, :] + 0.5) / w * np.ones((h, 1))
    X = u * PERIOD
    Y = v * MOSAIC_DEPTH
    s = PERIOD / 6.0                                   # diamond size: 6 per period (periodic)
    a = (X + Y) / s
    b = (X - Y) / s
    ia = np.floor(a).astype(int)
    ib = np.floor(b).astype(int)
    fa = a - ia
    fb = b - ib
    edge = np.minimum(np.minimum(fa, 1 - fa), np.minimum(fb, 1 - fb)) * s
    kind = (ia % 2) * 2 + (ib % 2)                      # 0 slate, 1 marble, 2 quartz, 3 copper
    centre = (np.abs((ia + ib) % 6) == 0)               # a copper diamond every 6 tiles
    kind = np.where(centre, 3, np.where(kind == 3, 0, kind))
    noise = fbm(h, w, 12, 8, 3, RNG)
    pal = np.array([[0.08, 0.09, 0.11], [0.90, 0.88, 0.84], [0.80, 0.88, 0.95], [0.86, 0.48, 0.24]])
    col = pal[kind] * (0.88 + 0.22 * noise[..., None])
    rough = np.array([0.55, 0.18, 0.06, 0.25])[kind] + 0.1 * noise
    metal = np.array([0.0, 0.0, 0.0, 1.0])[kind]
    height = smooth(0.0, 0.9, edge) * (0.85 + 0.15 * noise)
    grout = edge < 0.35
    col[grout] = np.array([0.30, 0.27, 0.24])
    rough[grout] = 0.9
    metal[grout] = 0.0
    # slate border band along both long edges
    border = (Y < 4.0) | (Y > MOSAIC_DEPTH - 4.0)
    col[border] = np.array([0.07, 0.08, 0.09]) * (0.9 + 0.2 * noise[border][:, None])
    rough[border] = 0.6
    metal[border] = 0.0
    height[border] = 0.9
    mat = textured_material("Mosaic", col, rough, metal, height, bump_dist=0.5, coat=0.3)
    length = PERIOD * REPEATS
    tiles = box("Mosaic", 0, length, 0, MOSAIC_DEPTH, -0.6, 0, mat, bevel=0.2)
    strip_uv(tiles, PERIOD, MOSAIC_DEPTH)
    copper = plain_material("Rail", (0.90, 0.52, 0.26), 0.22, 1.0)
    rails = [
        box("RailF", -1.2, length + 1.2, -1.2, 0.0, -0.6, 0.35, copper, bevel=0.3),
        box("RailB", -1.2, length + 1.2, MOSAIC_DEPTH, MOSAIC_DEPTH + 1.2, -0.6, 0.35, copper, bevel=0.3),
        box("RailL", -1.2, 0.0, 0, MOSAIC_DEPTH, -0.6, 0.35, copper, bevel=0.3),
        box("RailR", length, length + 1.2, 0, MOSAIC_DEPTH, -0.6, 0.35, copper, bevel=0.3),
    ]
    shot = OrthoShot(0.0, [tiles] + rails, margin=1.0)
    info = shot.render("mosaic_floor.png")
    # top-down: image up = world +Y = room north (the bar side)
    left = shot.px((-1.2, 0, 0))
    right = shot.px((length + 1.2, 0, 0))
    north = shot.px((0, MOSAIC_DEPTH + 1.2, 0))
    south = shot.px((0, -1.2, 0))
    info.update({"period": PERIOD * PX, "x0": left[0], "x1": right[0], "north_y": north[1],
                 "south_y": south[1], "depth": MOSAIC_DEPTH + 2.4})
    META["mosaic_floor"] = info


# ── raw quartz & copper accents ──────────────────────────────────────────────
def crystal(name: str, r: float, length: float, base, tilt_x: float, tilt_y: float, mat):
    """A raw hexagonal quartz point: a 6-sided prism with a pointed tip."""
    bpy.ops.mesh.primitive_cone_add(vertices=6, radius1=r, radius2=r * 0.92, depth=length * 0.72,
                                    location=(0, 0, length * 0.36))
    prism = bpy.context.active_object
    bpy.ops.object.transform_apply(location=True)
    bpy.ops.mesh.primitive_cone_add(vertices=6, radius1=r * 0.92, radius2=0.0, depth=length * 0.28,
                                    location=(0, 0, length * 0.72 + length * 0.14))
    tip = bpy.context.active_object
    bpy.ops.object.transform_apply(location=True)
    prism.select_set(True)
    tip.select_set(True)
    bpy.context.view_layer.objects.active = prism
    bpy.ops.object.join()
    ob = bpy.context.active_object
    ob.name = name
    ob.rotation_euler = (math.radians(tilt_x), math.radians(tilt_y), RNG.random() * math.pi)
    ob.location = base
    ob.data.materials.append(mat)
    return ob


def build_tower() -> None:
    reset_scene()
    copper = hammered_metal_material("TowerCopper", (0.86, 0.45, 0.22))
    brass = plain_material("Brass", (0.93, 0.74, 0.36), 0.2, 1.0)
    chrome = plain_material("Chrome", (0.85, 0.86, 0.88), 0.08, 1.0)
    wood = plain_material("Handle", (0.16, 0.09, 0.05), 0.45, 0.0, coat=0.6)
    parts = [
        cylinder("Plate", 5.2, 1.0, (0, 0, 0.5), mat=brass, bevel=0.3),
        cylinder("Column", 2.6, 15.0, (0, 0, 8.5), mat=copper),
        cylinder("Collar", 3.0, 1.2, (0, 0, 15.6), mat=brass, bevel=0.2),
        cylinder("Bar", 2.2, 19.0, (0, 0, 17.8), rot=(0, math.radians(90), 0), mat=copper),
        sphere("CapL", 2.3, (-9.6, 0, 17.8), brass),
        sphere("CapR", 2.3, (9.6, 0, 17.8), brass),
    ]
    for i, x in enumerate((-6.0, 0.0, 6.0)):
        parts.append(cylinder(f"Shank{i}", 0.9, 3.2, (x, -2.6, 17.4), rot=(math.radians(90), 0, 0), mat=chrome))
        parts.append(cylinder(f"Spout{i}", 0.7, 2.4, (x, -4.0, 16.1), mat=chrome))
        parts.append(cylinder(f"Lever{i}", 0.75, 6.5, (x, -3.3, 21.0), rot=(math.radians(-12), 0, 0), mat=wood))
        parts.append(sphere(f"Knob{i}", 0.9, (x, -3.0, 24.2), brass))
    shot = OrthoShot(TILT, parts, margin=1.5)
    info = shot.render("tower_copper.png")
    info["anchor"] = shot.px((0, 0, 0))
    META["tower_copper"] = info


def build_sconce() -> None:
    reset_scene()
    copper = hammered_metal_material("SconceCopper", (0.86, 0.45, 0.22))
    quartz = plain_material("Quartz", (0.90, 0.95, 1.0), 0.04, 0.0, emission=(1.0, 0.86, 0.62),
                            emission_strength=0.15, transmission=0.45, ior=1.54)
    core = plain_material("Glow", (1, 0.9, 0.7), 0.5, 0.0, emission=(1.0, 0.82, 0.55), emission_strength=4.0)
    # wall plate on the bar front (faces the customers = -Y), a small cup and a crystal cluster
    parts = [
        box("Plate", -2.6, 2.6, 0.0, 0.8, -4.4, 1.2, copper, bevel=0.5),
        cylinder("Arm", 0.6, 2.6, (0, -1.4, -2.0), rot=(math.radians(90), 0, 0), mat=copper),
        cylinder("Cup", 2.3, 1.4, (0, -2.6, -2.0), mat=copper, bevel=0.3),
        sphere("Core", 1.2, (0, -2.6, 0.2), core),
    ]
    for i, (r, ln, bx, by, tx, ty) in enumerate([
            (1.05, 7.5, 0.0, -2.6, -6, 2), (0.8, 5.6, -1.2, -2.3, -8, -24), (0.85, 6.0, 1.3, -2.4, -10, 22),
            (0.6, 4.2, -0.4, -3.4, -32, -8), (0.55, 3.8, 0.8, -3.2, -28, 14)]):
        parts.append(crystal(f"Crystal{i}", r * 1.2, ln * 1.4, (bx, by, -1.6), tx, ty, quartz))
    glow = bpy.data.lights.new("Inner", "POINT")
    glow.energy = 5.0
    glow.color = (1.0, 0.85, 0.6)
    glow.shadow_soft_size = 1.0
    lo = bpy.data.objects.new("Inner", glow)
    lo.location = (0, -2.6, 0.5)
    bpy.context.scene.collection.objects.link(lo)
    big = Matrix.Scale(1.7, 4)
    for ob in parts + [lo]:
        ob.matrix_world = big @ ob.matrix_world
    bpy.context.view_layer.update()
    shot = OrthoShot(TILT, parts, margin=1.5)
    info = shot.render("sconce_quartz.png")
    info["anchor"] = shot.px((0, 0, 0))          # the plate's centre on the bar front
    META["sconce_quartz"] = info


def main() -> None:
    for item_id in BAR_TOPS:
        build_bar_top(item_id)
    build_mosaic()
    build_tower()
    build_sconce()
    META["_notes"] = ("2 image px per game px. Strips repeat every 'period' image px from x0 "
                      "(or y0); x0/x1 (y0/y1) are the strip's two ends. Built by "
                      "tools/blender/build_cave_decor_assets.py")
    with open(os.path.join(OUT, "cave_decor_meta.json"), "w") as f:
        json.dump(META, f, indent=1, sort_keys=True)
    print("wrote", os.path.join(OUT, "cave_decor_meta.json"))


main()
