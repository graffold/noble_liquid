"""The driving sky's clouds: eight puffy, flat-bottomed clouds on one see-through sheet.

    blender --background --factory-startup --python tools/blender/build_clouds.py -- assets/maps/clouds.png [samples]

The sheet is 2 across and 4 down, each cloud in a 2:1 box standing on the bottom of it. scripts/logistics/cozy_clouds.gd
hangs them round the sky. The sun is on the LEFT of every cloud; the game mirrors the ones that need it on the right.
"""
import math
import os
import random
import sys
import tempfile

import bpy  # first: it makes mathutils importable
import numpy as np

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = os.path.abspath(ARGS[0] if ARGS else "assets/maps/clouds.png")
SAMPLES = int(ARGS[1]) if len(ARGS) > 1 else 48
CELL = (1024, 512)
WIDE = 4.0               # metres across one box

# each cloud: seed, half its length, then its heaps [where along it, how tall]
CLOUDS = [
    (1, 1.55, [(-.55, .75), (.1, 1.25), (.75, .8)]),
    (2, 1.6, [(-.8, .6), (-.1, .95), (.55, 1.15)]),
    (13, 1.35, [(-.35, 1.2), (.45, .85)]),
    (4, 1.7, [(-1.0, .5), (-.3, .75), (.4, .6), (1.0, .42)]),
    (5, 1.2, [(-.3, .7), (.35, .95)]),
    (6, 1.65, [(-.7, .38), (.1, .55), (.9, .36)]),
    (7, 1.0, [(0, .75), (.5, .45)]),
    (8, .95, [(-.4, .4), (.25, .55)]),
]


def cloud(seed, half, heaps):
    """Lots of soft balls melted together, with smaller ones round the top for the cauliflower edge."""
    r = random.Random(seed)
    mb = bpy.data.metaballs.new("cloud")
    mb.resolution = mb.render_resolution = .035
    mb.threshold = .35

    def ball(x, y, z, size):
        e = mb.elements.new()
        e.co, e.radius = (x, y, z), size * 1.45

    def top(x):
        edge = max(0.0, 1 - (x / half) ** 4)
        return edge * max(.2, max(h * math.exp(-((x - at) / (.32 + h * .22)) ** 2) for at, h in heaps))

    for i in range(26):                                       # the long body along the bottom
        x = r.uniform(-half, half) * .88
        ball(x, r.uniform(-.3, .3), .14, r.uniform(.15, .22))
    for i in range(110):                                      # the heaps
        x = r.uniform(-half, half) * .85
        t = top(x)
        size = r.uniform(.13, .25) * (.6 + .5 * min(t, 1))
        z = max(.1, r.uniform(.15, 1) ** .6 * (t - size))
        ball(x, r.uniform(-.42, .42) * (1 - .4 * z), z, size)
    for i in range(90):                                       # small ones on the front of them
        x = r.uniform(-half, half) * .9
        t = top(x)
        size = r.uniform(.07, .13)
        ball(x, -.42 + .3 * r.random(), max(.12, r.random() * (t - size)), size)
    ob = bpy.data.objects.new("cloud", mb)
    bpy.context.collection.objects.link(ob)
    bpy.context.view_layer.update()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bpy.data.objects.remove(ob)
    for v in me.vertices:                                     # a soft flat bottom
        if v.co.z < .1:
            v.co.z = .1 + (v.co.z - .1) * .3
    me.shade_smooth()
    ob = bpy.data.objects.new("cloud", me)
    bpy.context.collection.objects.link(ob)
    m = ob.modifiers.new("melt", "SMOOTH")                       # fill in the pits between the balls
    m.factor, m.iterations = .5, 14
    for scale, amount in ((.3, .04), (.11, .02)):            # little billows
        tex = bpy.data.textures.new("billow", "CLOUDS")
        tex.noise_scale = scale
        m = ob.modifiers.new("billow", "DISPLACE")
        m.texture, m.strength, m.texture_coords = tex, amount, "GLOBAL"
    me.materials.append(MAT)
    return ob


def material():
    m = bpy.data.materials.new("cloud")
    m.use_nodes = True
    soft = m.node_tree.nodes["Principled BSDF"]
    soft.inputs["Base Color"].default_value = (.95, .94, .94, 1)
    soft.inputs["Roughness"].default_value = 1
    return m


def blurred(a, r):
    """Three box blurs, which is as good as a proper soft one."""
    for _ in range(3):
        for ax in (0, 1):
            pad = [(r + 1, r) if i == ax else (0, 0) for i in (0, 1)]
            c = np.cumsum(np.pad(a, pad), axis=ax)
            n = a.shape[ax]
            a = (np.take(c, range(2 * r + 1, n + 2 * r + 1), ax) - np.take(c, range(n), ax)) / (2 * r + 1)
    return a


def feathered(px):
    """Thin the cloud out to nothing at its edge: a little round the top, more along the bottom."""
    a = px[..., 3]
    crisp, misty = (np.clip(blurred(a, r) * 2 - 1, 0, 1) for r in (3, 13))
    up = np.clip((np.arange(CELL[1])[:, None] / CELL[1] - .10) / .22, 0, 1)
    px[..., 3] = np.minimum(a, misty + (crisp - misty) * up)
    return px


def sun(name, rot, energy, color, angle):
    d = bpy.data.lights.new(name, "SUN")
    d.energy, d.color, d.angle = energy, color, math.radians(angle)
    ob = bpy.data.objects.new(name, d)
    ob.rotation_euler = [math.radians(a) for a in rot]
    bpy.context.collection.objects.link(ob)


bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.samples, sc.cycles.use_denoising = SAMPLES, True
sc.render.film_transparent = True
sc.view_settings.view_transform = "Standard"
sc.render.resolution_x, sc.render.resolution_y = CELL
sc.render.image_settings.color_mode = "RGBA"
sc.world = bpy.data.worlds.new("sky")
sc.world.use_nodes = True
sc.world.node_tree.nodes["Background"].inputs[0].default_value = (.42, .52, .80, 1)
sc.world.node_tree.nodes["Background"].inputs[1].default_value = .72
sun("key", (52, 0, -62), 3.1, (1, .86, .66), 10)
sun("fill", (70, 0, 50), .35, (.75, .85, 1), 40)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
cam.data.type, cam.data.ortho_scale = "ORTHO", WIDE
cam.location, cam.rotation_euler = (0, -10, .93), (math.radians(90), 0, 0)
sc.collection.objects.link(cam)
sc.camera = cam
MAT = material()

sheet = np.zeros((CELL[1] * 4, CELL[0] * 2, 4), np.float32)
for i, what in enumerate(CLOUDS):
    ob = cloud(*what)
    sc.render.filepath = os.path.join(tempfile.gettempdir(), "cloud_%d.png" % i)
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(ob)
    im = bpy.data.images.load(sc.render.filepath)
    px = np.array(im.pixels[:], np.float32).reshape(CELL[1], CELL[0], 4)      # bottom row first
    row, col = 3 - i // 2, i % 2
    sheet[row * CELL[1]:(row + 1) * CELL[1], col * CELL[0]:(col + 1) * CELL[0]] = feathered(px)
# see-through pixels keep a cloud colour, so no dark line shows round the edges when the picture is shrunk
sheet[..., :3] = np.where(sheet[..., 3:] > .02, sheet[..., :3], (.86, .88, .93))
out = bpy.data.images.new("clouds", CELL[0] * 2, CELL[1] * 4, alpha=True)
out.alpha_mode = "CHANNEL_PACKED"
out.pixels = sheet.ravel()
out.filepath_raw, out.file_format = OUT, "PNG"
out.save()
print("saved", OUT)
