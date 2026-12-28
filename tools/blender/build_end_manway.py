# build_end_manway.py — the round manway on the END CAP of a horizontal lager tank.
#
#   blender --background --factory-startup --python tools/blender/build_end_manway.py
#   (or, with `pip install bpy`:  python tools/blender/build_end_manway.py)
#
# Renders just the manway (neck, clamp ring, dished lid, hinge, hand wheel), with the
# tank's own end cap cut out of it, in the same view + scale as assets/fermentors/fvh_*:
# 109.4 px per metre across and into the room, 70 px per metre up (meta "cip3d").
# Passes match the tank paint shader: idle, lit (diffuse / soft / gloss), metal (G/B =
# view normal) and mask (B = pipes + manway). tools/tank_back_art.py puts them on.
import json
import math
from pathlib import Path

import bpy
import numpy as np

ROOT = Path(__file__).resolve().parent.parent.parent
OUT = Path(__file__).resolve().parent / "end_manway"
META = json.loads((ROOT / "assets/fermentors/fermentor_meta.json").read_bytes())
PXM, UPM = 109.4, 70.0
ELEV = math.atan2(PXM, UPM)                 # camera looks down this much
STRETCH = PXM / math.sin(ELEV) / PXM        # render → art, picture height
SS = 2
W_M, H_M = 1.0, 2.0                         # picture size, metres in view


def mat(name, metal=1.0, rough=0.25, col=(0.80, 0.81, 0.83)):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*col, 1)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    return m


def normal_mat():
    m = bpy.data.materials.new("nrm")
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    geo = t.nodes.new("ShaderNodeNewGeometry")
    vt = t.nodes.new("ShaderNodeVectorTransform")
    vt.vector_type = "NORMAL"
    vt.convert_from, vt.convert_to = "WORLD", "CAMERA"
    ma = t.nodes.new("ShaderNodeVectorMath")
    ma.operation = "MULTIPLY_ADD"
    ma.inputs[1].default_value = (0.5, 0.5, 0.5)
    ma.inputs[2].default_value = (0.5, 0.5, 0.5)
    em = t.nodes.new("ShaderNodeEmission")
    out = t.nodes.new("ShaderNodeOutputMaterial")
    t.links.new(geo.outputs["Normal"], vt.inputs[0])
    t.links.new(vt.outputs[0], ma.inputs[0])
    t.links.new(ma.outputs[0], em.inputs[0])
    t.links.new(em.outputs[0], out.inputs[0])
    return m


def cyl(x0, x1, r, z, y=0.0, bevel=0.008):
    """A round part lying along x."""
    bpy.ops.mesh.primitive_cylinder_add(vertices=72, radius=r, depth=x1 - x0,
                                        location=((x0 + x1) / 2, y, z), rotation=(0, math.pi / 2, 0))
    o = bpy.context.object
    mod = o.modifiers.new("b", "BEVEL")
    mod.width = bevel
    mod.segments = 3
    for p in o.data.polygons:
        p.use_smooth = len(p.vertices) == 4
    return o


def bar(a, b, r):
    import mathutils
    a, b = mathutils.Vector(a), mathutils.Vector(b)
    bpy.ops.mesh.primitive_cylinder_add(vertices=20, radius=r, depth=(b - a).length, location=(a + b) / 2)
    o = bpy.context.object
    o.rotation_mode = "QUATERNION"
    o.rotation_quaternion = (b - a).to_track_quat("Z", "Y")
    bpy.ops.object.shade_smooth()
    return o


def build(c):
    """Manway on the +x end. Returns the parts."""
    zc, end = c["zc"], c["xe"] + c["hd"]
    r = min(0.23, c["R"] * 0.52)
    p = [cyl(end - c["hd"] * 0.6, end + 0.085, r * 0.90, zc),          # neck
         cyl(end + 0.055, end + 0.085, r * 1.04, zc),                  # flange
         cyl(end + 0.092, end + 0.122, r * 1.04, zc)]                  # lid rim
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=1, location=(end + 0.118, 0, zc))
    d = bpy.context.object                                             # dished lid
    d.scale = (0.045, r * 0.93, r * 0.93)
    bpy.ops.object.shade_smooth()
    p.append(d)
    p.append(cyl(end + 0.15, end + 0.215, 0.018, zc))                  # wheel stem
    bpy.ops.mesh.primitive_torus_add(major_radius=0.085, minor_radius=0.011, location=(end + 0.21, 0, zc),
                                     rotation=(0, math.pi / 2, 0), major_segments=48)
    bpy.ops.object.shade_smooth()
    p.append(bpy.context.object)
    for k in range(3):
        a = k * math.pi / 3 + 0.3
        dy, dz = 0.085 * math.cos(a), 0.085 * math.sin(a)
        p.append(bar((end + 0.21, -dy, zc - dz), (end + 0.21, dy, zc + dz), 0.007))
    p.append(bar((end + 0.03, r * 1.12, zc - 0.09), (end + 0.03, r * 1.12, zc + 0.09), 0.02))   # hinge
    p.append(bar((end + 0.03, r * 1.12, zc), (end + 0.11, r * 0.95, zc), 0.014))
    for sy in (-1, 1):                                                 # swing bolts
        for a in (0.45, -0.45):
            y, z = sy * r * 1.06 * math.cos(a), zc + r * 1.06 * math.sin(a)
            p.append(bar((end + 0.045, y, z), (end + 0.15, y, z), 0.011))
    return p


def cap(c):
    """The tank itself, cut out of the picture so it hides what's behind it."""
    bpy.ops.mesh.primitive_uv_sphere_add(segments=96, ring_count=48, radius=1, location=(c["xe"], 0, c["zc"]))
    s = bpy.context.object
    s.scale = (c["hd"], c["R"], c["R"])
    s.is_holdout = True
    b = cyl(-c["xe"], c["xe"], c["R"], c["zc"])
    b.is_holdout = True


def shoot(path):
    sc = bpy.context.scene
    sc.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    im = bpy.data.images.load(str(path))
    a = np.array(im.pixels[:], np.float32).reshape(im.size[1], im.size[0], 4)
    bpy.data.images.remove(im)
    path.unlink()
    return a                                                            # bottom row first


def main():
    OUT.mkdir(exist_ok=True)
    anchors = {}
    for key in [k for k in META if k.startswith("fvh") and not k.endswith("_back")]:
        c = META[key]["cip3d"]
        bpy.ops.wm.read_factory_settings(use_empty=True)
        sc = bpy.context.scene
        sc.render.engine = "CYCLES"
        sc.cycles.samples = 64
        sc.cycles.use_denoising = False
        sc.render.film_transparent = True
        sc.view_settings.view_transform = "Standard"
        sc.world = bpy.data.worlds.new("w")
        sc.world.use_nodes = True
        bg = sc.world.node_tree.nodes["Background"]
        bg.inputs[0].default_value = (0.50, 0.55, 0.63, 1)
        bg.inputs[1].default_value = 0.75
        for rot, e, col in (((0.75, 0, -0.75), 3.2, (1, 0.95, 0.88)), ((0.9, 0, 1.0), 0.9, (0.82, 0.9, 1))):
            l = bpy.data.lights.new("sun", "SUN")
            l.energy, l.color, l.angle = e, col, 0.15
            o = bpy.data.objects.new("sun", l)
            o.rotation_euler = rot
            sc.collection.objects.link(o)
        parts = build(c)
        cap(c)
        tx = c["xe"] + c["hd"] + 0.05                                   # picture centre
        cam = bpy.data.cameras.new("cam")
        cam.type = "ORTHO"
        cam.sensor_fit = "HORIZONTAL"
        cam.ortho_scale = W_M
        co = bpy.data.objects.new("cam", cam)
        co.location = (tx, -10 * math.cos(ELEV), c["zc"] + 10 * math.sin(ELEV))
        co.rotation_euler = (math.pi / 2 - ELEV, 0, 0)
        sc.collection.objects.link(co)
        sc.camera = co
        pw = int(round(W_M * PXM))
        ph = int(round(H_M * PXM))                                      # final picture, art px
        sc.render.resolution_x = pw * SS
        sc.render.resolution_y = int(round(ph * SS / STRETCH))
        tmp = OUT / "_tmp.png"
        looks = {"idle": mat("steel", 1.0, 0.28), "diff": mat("d", 0.0, 1.0, (0.8, 0.8, 0.8)),
                 "soft": mat("s", 1.0, 0.45, (0.9, 0.9, 0.9)), "gloss": mat("g", 1.0, 0.08, (0.9, 0.9, 0.9)),
                 "nrm": normal_mat()}
        got = {}
        for name, m in looks.items():
            for o in parts:
                o.data.materials.clear()
                o.data.materials.append(m)
            sc.cycles.samples = 16 if name == "nrm" else 64
            got[name] = shoot(tmp)
        import cv2                                                      # resize to art px, top row first

        def fit(a):
            return cv2.resize(a[::-1], (pw, ph), interpolation=cv2.INTER_AREA)

        g = {k: fit(v) for k, v in got.items()}
        al = g["idle"][..., 3:4]
        lum = lambda a: a[..., :3].mean(axis=2, keepdims=True)
        zero = np.zeros_like(al)
        layers = {                                                      # BGRA
            "idle": np.dstack([g["idle"][..., 2::-1], al]),
            "lit": np.dstack([lum(g["gloss"]) * 0.6, lum(g["soft"]) * 0.6, lum(g["diff"]), al]),
            "metal": np.dstack([g["nrm"][..., 1:2], g["nrm"][..., 0:1], zero + 0.5, al]),
            "mask": np.dstack([(al > 0.5).astype(np.float32), zero, zero, (al > 0.5).astype(np.float32)]),
        }
        for l, a in layers.items():
            cv2.imwrite(str(OUT / f"{key}_{l}.png"), (a * 255).round().clip(0, 255).astype(np.uint8))
        # where the tank's floor centre falls in this picture
        anchors[key] = {"anchor": [round(pw / 2 - tx * PXM, 2), round(ph / 2 + c["zc"] * UPM, 2)]}
        print("made", key)
    (OUT / "end_manway.json").write_text(json.dumps(anchors, indent=1) + "\n", newline="\n")


main()
