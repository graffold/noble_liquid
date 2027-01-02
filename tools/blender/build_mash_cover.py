"""The kettle-sour mash cover: a cloth tied over the mash tun while it sours.

Oat linen with navy stripes, roped on like the cloth on a jam jar. One cloth fits every
size: the game scales it to the tun's lid (scripts/brewing/mash_cover_art.gd). It comes in
two views: mash_cover_* from 30 degrees up (the old one-picture rig), and mash_cover_top_*
as the tanks are seen, where a round lid is round (run with MASH_COVER_VIEW=top).

  mash_cover_<0-4>.png   the cloth, slack → puffed up by the working mash
  mash_cover_tag.png     the paper tag hanging off the rope
  mash_cover_ink.png     its pH-paper patch, near white: the game tints it
  sour_bubble.png        one bubble

In each cover picture the lid's middle is at ANCHOR and its radius is R_PX.

Run (Blender 4.x/5.x, or `pip install bpy`):
  blender -b --factory-startup -P tools/blender/build_mash_cover.py -- [outdir]
  python tools/blender/build_mash_cover.py [outdir]
"""
from __future__ import annotations

import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
if not (sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]):
    sys.argv += ([] if "--" in sys.argv else ["--"]) + [os.path.join(HERE, "..", "..", "assets", "brewhouse")]

import bpy
from mathutils import Vector

import build_sour_vessels as sv

ELEV = math.radians(30.0)
FWD = Vector((0.0, math.cos(ELEV), -math.sin(ELEV)))
UP = Vector((0.0, math.sin(ELEV), math.cos(ELEV)))
W, H_PX = 440, 400              # picture size; keep in step with MashCoverArt
ANCHOR = (220.0, 165.0)
R_PX = 145.0
VIEW_TOP = os.environ.get("MASH_COVER_VIEW") == "top"
STRETCH = 1.0
if VIEW_TOP:                    # the tanks' view (build_cellar_gear.py): 109.4 px a metre across, 70 up
    ELEV = math.atan2(109.4, 70.0)
    FWD = Vector((0.0, math.cos(ELEV), -math.sin(ELEV)))
    UP = Vector((0.0, math.sin(ELEV), math.cos(ELEV)))
    STRETCH = 1.0 / math.sin(ELEV)
    H_PX = 371                  # 440 once stretched
    ANCHOR = (220.0, 190.0 / STRETCH)
R = 2.0                         # the lid in the model (ft); it only sets the proportions
H = 4.0                         # its height off the floor
SKIRT = 1.15
PUFFS = 5
LINEN = (0.70, 0.56, 0.36)
NAVY = (0.05, 0.11, 0.24)
ROPE = (0.42, 0.26, 0.12)
CARD = (0.93, 0.87, 0.74)
RINGS_TOP = 26
RINGS_SKIRT = 30
SEG = 192


def camera() -> dict:
    """An orthographic camera that puts the lid's middle on ANCHOR."""
    sc = bpy.context.scene
    px = R_PX / R
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    sc.collection.objects.link(cam)
    cam.data.type = "ORTHO"
    cam.data.sensor_fit = "HORIZONTAL"
    cam.data.ortho_scale = W / px
    cam.location = Vector((0, 0, H)) + sv.RIGHT * ((W / 2.0 - ANCHOR[0]) / px) \
        + UP * ((ANCHOR[1] - H_PX / 2.0) / px) - FWD * 50.0
    cam.rotation_euler = (math.pi / 2.0 - ELEV, 0.0, 0.0)
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = W, H_PX
    sc.render.resolution_percentage = 200   # drawn at 2x, scaled down by sv.render
    return {"w": W, "h": H_PX}


def folds(a: float, n: int) -> float:
    """Hanging folds round the skirt, -1..1; uneven so it doesn't look machined."""
    return 0.62 * math.sin(n * a + 0.7 * math.sin(3.0 * a)) + 0.38 * math.sin((n * 0.5 + 1.5) // 1 * a + 1.1)


def cloth(puff: float):
    """Lid (with the rake motor's bump) → over the rim → a skirt pinched by the rope."""
    n = 15
    bump = 0.36 * R
    verts, faces, stripe = [], [], []
    rows = RINGS_TOP + RINGS_SKIRT
    for i in range(rows + 1):
        for j in range(SEG):
            a = math.tau * j / SEG
            if i <= RINGS_TOP:
                q = (i + 0.02) / (RINGS_TOP + 0.02)
                r = R * 1.03 * q
                x, y = r * math.cos(a), r * math.sin(a)
                d = math.hypot((x - 0.18 * R) / (0.62 * R), (y - 0.12 * R) / (0.60 * R))
                z = H + 0.05 + bump * math.exp(-(d ** 3.0) * 1.4)
                z += puff * 0.30 * R * (1.0 - q * q)                  # gas lifts the middle
                z += 0.022 * R * q ** 3 * folds(a, n)                 # creases run up from the rim
                z -= 0.05 * R * max(0.0, q - 0.86) ** 2 / 0.0196
            else:
                t = (i - RINGS_TOP) / RINGS_SKIRT
                pinch = math.exp(-((t - 0.24) / 0.09) ** 2)
                open_ = max(0.0, t - 0.24) / 0.76
                f = folds(a, n)
                r = R * (1.045 + 0.035 * math.sin(min(t / 0.24, 1.0) * math.pi) * (1.0 + 1.1 * puff))
                r += R * (0.02 * min(t / 0.2, 1.0) + 0.085 * open_ ** 0.8) * f + 0.10 * R * open_
                r -= R * 0.02 * pinch
                x, y = r * math.cos(a), r * math.sin(a)
                z = H - 0.05 * R - SKIRT * t * (1.0 + 0.05 * math.sin(2.0 * a + 0.6)) + 0.03 * R * open_ * f
            verts.append((x, y, z))
    for i in range(rows):
        t = (i - RINGS_TOP + 0.5) / RINGS_SKIRT
        for j in range(SEG):
            k = (j + 1) % SEG
            faces.append((i * SEG + j, (i + 1) * SEG + j, (i + 1) * SEG + k, i * SEG + k))
            stripe.append(1 if 0.66 < t < 0.76 or 0.81 < t < 0.86 else 0)
    me = bpy.data.meshes.new("Cloth")
    me.from_pydata(verts, [], faces)
    o = bpy.data.objects.new("Cloth", me)
    bpy.context.scene.collection.objects.link(o)
    me.materials.append(sv.mat("Linen", LINEN, 0.85))
    me.materials.append(sv.mat("Navy", NAVY, 0.8))
    for p, s in zip(me.polygons, stripe):
        p.material_index = s
        p.use_smooth = True
    return sv.tagged(o, "cloth")


def rope() -> None:
    z = H - 0.05 * R - SKIRT * 0.24
    th = 0.055 + 0.018 * R
    for lift in (-0.8, 0.8):
        bpy.ops.mesh.primitive_torus_add(location=(0, 0, z + lift * th), major_radius=R * 1.065, minor_radius=th,
                                         major_segments=96, minor_segments=10)
        bpy.ops.object.shade_smooth()
        sv.tagged(sv.put(bpy.context.object, sv.mat("Rope", ROPE, 0.8)), "cloth")
    # the bow, front left
    a = math.radians(-128)
    c = Vector((math.cos(a), math.sin(a), 0)) * R * 1.11 + Vector((0, 0, z))
    side = Vector((-math.sin(a), math.cos(a), 0))
    for s in (-1, 1):
        bpy.ops.mesh.primitive_torus_add(location=c + side * s * th * 3.4 + Vector((0, 0, th)), major_radius=th * 2.9,
                                         minor_radius=th * 0.75, rotation=(math.radians(62), 0, a + math.pi / 2 + s * 0.35))
        bpy.ops.object.shade_smooth()
        sv.tagged(sv.put(bpy.context.object, sv.mat("Rope", ROPE, 0.8)), "cloth")
        tail = sv.cyl(0, 0, 0, th * 0.8, th * 9, sv.mat("Rope", ROPE, 0.8), verts=10)
        tail.location = c + side * s * th * 2.2 + Vector((0, 0, -th * 4.6))
        tail.rotation_euler = (0, s * 0.35, a + math.pi / 2)
        sv.tagged(tail, "cloth")


def tag() -> None:
    """A paper tag on the rope, front right; its lower part is the pH paper."""
    w, h = 0.54 * R, 0.66 * R
    top = Vector((0.24 * R, -R * 1.20, H - 0.05 * R - SKIRT * 0.30))
    lean = math.radians(-12)      # its foot kicks out, so the camera sees its face
    def plate(cx, cz, pw, ph, depth, m, name):
        o = sv.box(0, 0, 0, pw, 0.05, ph, m)
        o.rotation_euler = (lean, 0.0, math.radians(-4))
        o.location = top + Vector((cx, -math.sin(-lean) * -cz - depth, cz * math.cos(lean)))
        b = o.modifiers.new("B", "BEVEL"); b.width = 0.02; b.segments = 2
        return sv.tagged(o, name)
    plate(0, -h / 2, w, h, 0.0, sv.mat("Card", CARD, 0.8), "tag")
    plate(0, -h * 0.58, w * 0.74, h * 0.62, 0.05, sv.mat("Ink", (0.92, 0.92, 0.92), 0.7), "ink")
    s = sv.sphere(top.x, top.y - 0.02, top.z - h * 0.13, 0.07 + 0.012 * R, sv.mat("Brass", (0.78, 0.55, 0.20), 0.3, 0.9))
    sv.tagged(s, "tag")


def show(*tags) -> None:
    for o in bpy.data.objects:
        if o.get("tag"):
            o.hide_render = o["tag"] not in tags


def build() -> None:
    sv.reset()
    fr = camera()
    # the tun itself only catches the cloth's shadow: the game draws the real one
    body = sv.tagged(sv.cyl(0, 0, 0.6, R * 0.98, H - 0.6 - 0.13 * R, sv.mat("Body", (0.7, 0.7, 0.7)), verts=96), "cloth")
    body.is_shadow_catcher = True
    name = os.path.join(sv.OUT, "mash_cover_top_" if VIEW_TOP else "mash_cover_")
    rope()
    tag()
    for i in range(PUFFS):
        c = cloth(i / (PUFFS - 1.0))
        show("cloth")
        sv.render(name + "%d.png" % i, fr)
        bpy.data.objects.remove(c, do_unlink=True)
    show("tag")
    sv.render(name + "tag.png", fr)
    show("ink")
    sv.render(name + "ink.png", fr)


def build_bubble() -> None:
    sv.reset()
    sc = bpy.context.scene
    m = sv.mat("Bubble", (1.0, 0.97, 0.86), 0.1)
    nt = m.node_tree
    lw = nt.nodes.new("ShaderNodeLayerWeight")
    lw.inputs["Blend"].default_value = 0.35
    rng = nt.nodes.new("ShaderNodeMapRange")
    rng.inputs["To Min"].default_value = 0.22
    rng.inputs["To Max"].default_value = 0.95
    nt.links.new(lw.outputs["Facing"], rng.inputs["Value"])
    nt.links.new(rng.outputs["Result"], nt.nodes["Principled BSDF"].inputs["Alpha"])
    sv.sphere(0, 0, 0, 0.44, m, segments=48, rings=24)
    sv.sphere(-0.15, -0.30, 0.22, 0.08, sv.mat("Glint", (1, 1, 1), 0.2, emit=2.0))
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    sc.collection.objects.link(cam)
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 1.0
    cam.location = -FWD * 20.0
    cam.rotation_euler = (math.pi / 2.0 - ELEV, 0.0, 0.0)
    sc.camera = cam
    sc.render.resolution_x = sc.render.resolution_y = 64
    sv.render(os.path.join(sv.OUT, "sour_bubble.png"), {"w": 32, "h": 32})


def stretch() -> None:
    from PIL import Image
    for n in [str(i) for i in range(PUFFS)] + ["tag", "ink"]:
        f = os.path.join(sv.OUT, "mash_cover_top_%s.png" % n)
        im = Image.open(f).convert("RGBa")
        im.resize((W, round(H_PX * STRETCH)), Image.LANCZOS).convert("RGBA").save(f)


if __name__ == "__main__":
    build()
    if VIEW_TOP:
        stretch()
    else:
        build_bubble()
