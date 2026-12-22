# livery_wax_top.py: the dipped wax top for the 22oz bottle in the livery editor.
#
# Renders two layers that line up pixel for pixel with bottle22_glass_*.png:
#   bottle22_wax_tint.png   white wax, multiplied by the player's wax colour
#   bottle22_wax_glare.png  the shine only, added on top
# Run:  blender --background --factory-startup --python tools/blender/livery_wax_top.py
# (or with the `bpy` Python module installed: python tools/blender/livery_wax_top.py)
import json
import math
import os

import bpy

DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "livery", "containers")
META = json.load(open(os.path.join(DIR, "containers_meta.json")))["bottle22"]
W, H, CX = META["w"], META["h"], META["cx"]
TILT = math.asin(META["sag"] / META["radius"])
PX = 0.01                       # one image pixel in Blender units

# Outside of the wax: (row in the image, radius in px). Over the crown, then down the neck.
PROFILE = [(30, 0), (30, 42), (31.5, 52), (35, 58), (42, 61), (62, 61.5), (71, 59), (80, 55.5), (100, 54), (120, 54.5),
           (140, 56.5), (160, 58.5), (180, 61), (200, 63.5), (240, 67.5), (280, 71.5), (320, 76.5), (360, 82)]
# Runs: (angle from the front, how far down, half width). Hand-placed so the front reads well.
RUNS = [(-70, 62, 10), (-36, 30, 10), (-8, 92, 10), (22, 44, 9), (52, 78, 10), (84, 34, 10),
        (120, 60, 10), (160, 40, 10), (-155, 70, 10), (-112, 36, 10)]
EDGE = 205.0


def radius(y):
    for (y0, r0), (y1, r1) in zip(PROFILE[3:], PROFILE[4:]):
        if y <= y1:
            return r0 + (r1 - r0) * (y - y0) / (y1 - y0)
    return PROFILE[-1][1]


def run_at(deg):
    """(extra length, how much it's part of a run 0..1) at this angle."""
    best = (0.0, 0.0)
    for a, length, half in RUNS:
        d = abs((deg - a + 180) % 360 - 180) / half
        # A finger with a round tip, and a little web where it leaves the edge.
        finger = length * (1 - d ** 3.0) ** 0.5 if d < 1 else 0.0
        web = 16 * math.exp(-max(0.0, d - 0.8) * 2.2)
        long = math.log(math.exp(finger / 6) + math.exp(web / 6)) * 6
        if d < 4 and long > best[0]:
            best = (long, max(0.0, 1 - d * d) ** 0.5 if d < 1 else 0.0)
    return best


def build():
    n_a, n_y = 720, 260
    verts, faces = [], []
    for i in range(n_a):
        deg = i * 360.0 / n_a
        th = math.radians(deg)
        length, k = run_at(deg)
        end = EDGE + 6 * math.sin(th * 3 + 1) + length
        for j in range(n_y):
            t = j / (n_y - 1)
            if t < 0.12:                                    # the flat top and its rounded rim
                s = t / 0.12 * 3
                m = min(int(s), 2)
                y = PROFILE[m][0] + (PROFILE[m + 1][0] - PROFILE[m][0]) * (s - m)
                r = PROFILE[m][1] + (PROFILE[m + 1][1] - PROFILE[m][1]) * (s - m)
            else:
                y = 35 + (end - 35) * (t - 0.12) / 0.88
                left = end - y
                lip = math.sqrt(max(0.0, 1 - (1 - min(left / 9.0, 1.0)) ** 2))       # rounded edge
                bead = 2.6 * math.exp(-((left - 8) / 9.0) ** 2)                      # wax gathers at the bottom
                ridge = 2.4 * k * max(0.0, min(1.0, (y - 150) / 60.0))
                r = radius(y) - 4.0 * (1 - lip) + bead * lip + ridge * lip
                r += 0.5 * math.sin(th * 5 + y * 0.045) + 0.35 * math.sin(th * 11 - y * 0.08)
            z = -y / math.cos(TILT)
            verts.append((r * math.sin(th) * PX, -r * math.cos(th) * PX, z * PX))
    for i in range(n_a):
        for j in range(n_y - 1):
            a, b = i * n_y + j, ((i + 1) % n_a) * n_y + j
            faces.append((a, a + 1, b + 1, b))
    me = bpy.data.meshes.new("wax")
    me.from_pydata(verts, [], faces)
    me.shade_smooth()
    ob = bpy.data.objects.new("wax", me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def sun(rot, energy, col, angle):
    li = bpy.data.lights.new("sun", "SUN")
    li.energy, li.color, li.angle = energy, col, math.radians(angle)
    ob = bpy.data.objects.new("sun", li)
    ob.rotation_euler = [math.radians(a) for a in rot]
    bpy.context.scene.collection.objects.link(ob)
    return ob


def softbox(x, z, w, h, energy):
    li = bpy.data.lights.new("box", "AREA")
    li.shape, li.size, li.size_y, li.energy = "RECTANGLE", w, h, energy
    ob = bpy.data.objects.new("box", li)
    ob.location = (x, -4.0, z)
    ob.rotation_euler = (math.radians(90), 0, math.atan2(x, 4.0))
    bpy.context.scene.collection.objects.link(ob)
    return ob


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    ob = build()
    mat = bpy.data.materials.new("wax")
    mat.use_nodes = True
    b = mat.node_tree.nodes["Principled BSDF"]
    b.inputs["Roughness"].default_value = 0.28
    ob.data.materials.append(mat)

    cam = bpy.data.cameras.new("cam")
    cam.type = "ORTHO"
    cam.ortho_scale = max(W, H) * PX
    co = bpy.data.objects.new("cam", cam)
    # Looking down by TILT, centred on the middle of the image.
    mid = -(H * 0.5) * PX / math.cos(TILT)
    co.location = ((W * 0.5 - CX) * PX, -20 * math.cos(TILT), mid + 20 * math.sin(TILT))
    co.rotation_euler = (math.radians(90) - TILT, 0, 0)
    sc.collection.objects.link(co)
    sc.camera = co

    world = bpy.data.worlds.new("w")
    sc.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]

    sc.render.engine = "CYCLES"
    sc.cycles.samples = 96
    sc.cycles.use_denoising = False
    sc.render.film_transparent = True
    sc.render.resolution_x, sc.render.resolution_y = W, H
    sc.render.resolution_percentage = 100
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"

    # 1) White wax: shape and shade only, no shine.
    b.inputs["Base Color"].default_value = (0.86, 0.86, 0.86, 1)
    b.inputs["Specular IOR Level"].default_value = 0.0
    bg.inputs["Color"].default_value = (0.80, 0.85, 0.95, 1)
    bg.inputs["Strength"].default_value = 0.38
    key = sun((58, 0, -38), 2.5, (1.0, 0.97, 0.92), 12)
    fill = sun((70, 0, 55), 0.7, (0.88, 0.93, 1.0), 20)
    sc.render.filepath = os.path.join(DIR, "bottle22_wax_tint.png")
    bpy.ops.render.render(write_still=True)

    # 2) The shine: black wax under two softboxes (as on the glass).
    for li in (key, fill):
        bpy.data.objects.remove(li)
    b.inputs["Base Color"].default_value = (0, 0, 0, 1)
    b.inputs["Specular IOR Level"].default_value = 0.5
    bg.inputs["Strength"].default_value = 0.0
    softbox(-2.6, -1.0, 0.9, 5.0, 260)
    softbox(2.4, -1.4, 0.35, 5.0, 60)
    sc.render.filepath = os.path.join(DIR, "bottle22_wax_glare.png")
    bpy.ops.render.render(write_still=True)


main()
