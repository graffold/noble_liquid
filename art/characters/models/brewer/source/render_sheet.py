"""Render a front / side / back sheet plus a 3/4 view of the 'Brewer' object in an opened .blend.
Run: blender -b file.blend -P render_sheet.py -- <outdir>"""
import bpy, sys, os, math
from mathutils import Vector

OUT = sys.argv[sys.argv.index("--") + 1]
sc = bpy.context.scene
obj = bpy.data.objects["Brewer"]
for eng in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
    try:
        sc.render.engine = eng; break
    except TypeError:
        pass
sc.world = bpy.data.worlds.new("W"); sc.world.use_nodes = True
bg = next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs[0].default_value = (0.25, 0.25, 0.25, 1); bg.inputs[1].default_value = 1.0
try:
    sc.view_settings.view_transform = "Standard"
except TypeError:
    pass
def light(name, rot, energy, angle=0.3):
    l = bpy.data.lights.new(name, "SUN"); l.energy = energy; l.angle = angle
    o = bpy.data.objects.new(name, l); o.rotation_euler = [math.radians(a) for a in rot]
    sc.collection.objects.link(o)
light("Key", (45, 0, -30), 2.6)
light("Fill", (70, 0, 150), 0.9, 1.0)
h = obj.dimensions.z
cd = bpy.data.cameras.new("Cam"); cd.type = "ORTHO"
cam = bpy.data.objects.new("Cam", cd); sc.collection.objects.link(cam); sc.camera = cam

def shoot(name, loc, look, scale, rx, ry):
    sc.render.resolution_x, sc.render.resolution_y = rx, ry
    cd.ortho_scale = scale; cam.location = loc
    cam.rotation_euler = (Vector(look) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = os.path.join(OUT, name); bpy.ops.render.render(write_still=True)

if sys.argv[-1] == "closeups":
    shoot("legs_R.png", (6, 0, h * 0.25), (0, 0, h * 0.25), 1.0, 600, 600)
    shoot("legs_L.png", (-6, 0, h * 0.25), (0, 0, h * 0.25), 1.0, 600, 600)
    shoot("legs_back34.png", (3, 5, h * 0.3 + 1), (0, 0, h * 0.25), 1.0, 600, 600)
    shoot("head_back.png", (0, 8, h * 0.8), (0, 0, h * 0.8), 0.9, 600, 600)
    shoot("head_back34.png", (-5, 5, h * 0.8 + 1), (0, 0, h * 0.8), 0.9, 600, 600)
    shoot("head_R.png", (8, 0, h * 0.8), (0, 0, h * 0.8), 0.9, 600, 600)
    sys.exit(0)

for name, d in (("front", (0, -1, 0)), ("side", (-1, 0, 0)), ("back", (0, 1, 0))):
    shoot(name + ".png", (d[0] * 8, d[1] * 8, h * 0.5), (0, 0, h * 0.5), h * 1.12, 700, 900)
shoot("three_q.png", (5, -6.5, h * 0.75 + 2.2), (0, 0, h * 0.5), h * 1.15, 700, 900)
shoot("face.png", (0, -8, h * 0.78), (0, 0, h * 0.78), 0.75, 600, 600)
