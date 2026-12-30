# build_filler_kit.py - the filler close up, in 3D: heads, gates, sensors, bottles and cans.
#
#   python tools/blender/build_filler_kit.py        (needs: pip install bpy pillow)
#
# Writes assets/brewery/filler3d/filler_kit.glb. FillerCloseUp puts the pieces where the player's
# own filler has them. 1 unit = 100 mm. In the game x runs along the line, y is up, and the
# front (where the player looks from) is +z. Origins:
#   bed, rail, back_<purge|fill|cap>   the middle of one unit of length; the bed's top is y = 0
#   head_<purge|fill|cap|seam>, bell   the middle of a mouth, level with it
#   gate, blade                        the line the row stops at (blade = the part that moves)
#   eye                                the middle of the bed; the sensor stands at the front
#   bottle, beer_bottle, crown, can, beer_can, lid     the middle of the bottom
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g
from build_cellar_gear import box, cyl, mat, tor

bpy = g.bpy
OUT = g.ROOT / "assets/brewery/filler3d"
OUT.mkdir(parents=True, exist_ok=True)


def steel(): return mat("k_steel", (.80, .83, .86), .25, .35)
def dark(): return mat("k_dark", (.36, .39, .43), .2, .45)
def black(): return mat("k_black", (.13, .14, .15), 0, .6)
def yellow(): return mat("k_yellow", (.95, .74, .12), 0, .4)
def tint(k): return mat("k_" + k, {"purge": (.30, .62, .38), "fill": (.86, .58, .16), "cap": (.26, .50, .78)}[k], 0, .4)


def lathe(pts, m, n=48):
    """Turned round the z axis from [(radius, height), ...]."""
    vs, fs = [], []
    for r, z in pts:
        vs += [(r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n), z) for i in range(n)]
    for k in range(len(pts) - 1):
        for i in range(n):
            j = (i + 1) % n
            fs.append((k * n + i, k * n + j, k * n + n + j, k * n + n + i))
    me = bpy.data.meshes.new("l")
    me.from_pydata(vs, [], fs)
    o = bpy.data.objects.new("l", me)
    bpy.context.collection.objects.link(o)
    return g.fin(o, m)


def bed():
    box((0, 0, -.10), (1, 1.7, .16), steel(), 0)
    box((0, 0, -.012), (1, .74, .03), black(), 0)
    box((0, -.80, -.55), (1, .06, .80), dark(), 0)


def rail():
    cyl((-.5, 0, 0), (.5, 0, 0), .035, steel())


def back(k):
    box((0, 1.25, 1.9), (1, .06, 4.2), mat("k_back_" + k, {"purge": (.56, .68, .60), "fill": (.76, .68, .52), "cap": (.55, .64, .76)}[k], 0, .6), 0)
    cyl((-.5, .95, 3.75), (.5, .95, 3.75), .16, tint(k))
    cyl((-.5, 1.08, 3.35), (.5, 1.08, 3.35), .05, steel())


def head_purge():
    cyl((0, 0, -.55), (0, 0, .30), .05, steel())
    cyl((0, 0, .28), (0, 0, .85), .15, tint("purge"), bev=.03)
    cyl((0, 0, .85), (0, 0, 1.05), .09, steel())
    g.tube([(0, 0, 1.0), (0, .35, 1.25), (0, .85, 1.15)], .045, black())


def head_fill():
    cyl((0, 0, -1.95), (0, 0, .30), .06, steel())
    cyl((0, 0, .28), (0, 0, 1.05), .19, steel(), bev=.03)
    tor((0, 0, .62), .19, .035, tint("fill"))
    cyl((0, 0, 1.05), (0, 0, 1.22), .10, tint("fill"))
    g.tube([(0, 0, 1.18), (0, .35, 1.42), (0, .85, 1.30)], .07, tint("fill"))


def head_cap():
    cyl((0, 0, .02), (0, 0, .30), .17, dark(), .20, bev=.015)
    cyl((0, 0, .30), (0, 0, .95), .20, tint("cap"), bev=.03)
    cyl((0, 0, .95), (0, 0, 1.5), .09, steel())
    box((0, .42, 1.25), (.40, .90, .22), steel(), .03)


def head_seam():
    cyl((0, 0, -.02), (0, 0, .16), .25, steel(), bev=.015)
    cyl((0, 0, .16), (0, 0, .95), .22, tint("cap"), bev=.03)
    for s in (-1, 1):
        cyl((s * .42, 0, -.04), (s * .42, 0, .12), .11, dark(), bev=.01)
        cyl((s * .42, 0, .12), (s * .30, 0, .55), .045, steel())
    box((0, .42, 1.05), (.44, .90, .22), steel(), .03)


def bell():
    lathe([(.30, -.02), (.27, .08), (.17, .24), (.12, .34), (.09, .34), (.13, .22), (.23, .07), (.26, -.02), (.30, -.02)], mat("k_bell", (.90, .35, .25), 0, .5))


def gate():
    box((.10, -1.15, .55), (.24, .55, .26), tint("cap"), .03)
    box((.10, -1.15, .12), (.16, .20, .62), dark(), .015)
    cyl((.10, -1.36, .72), (.10, -1.36, .86), .035, black())


def blade():
    cyl((.10, -.95, .55), (.10, -.35, .55), .045, steel())
    box((.05, .0, .55), (.08, .72, .40), yellow(), .015)


def eye():
    cyl((0, -.98, -.1), (0, -.98, .95), .035, steel())
    box((0, -.90, 1.02), (.20, .26, .22), yellow(), .03)
    cyl((0, -.77, 1.02), (0, -.74, 1.02), .06, black())


def bottle():
    lathe([(0, .03), (.26, 0), (.30, .05), (.305, .12), (.305, 1.32), (.27, 1.48), (.17, 1.74), (.135, 1.88), (.125, 2.16), (.15, 2.18), (.15, 2.24), (.128, 2.30), (.105, 2.30), (.10, 1.9)], mat("k_glass", (.48, .25, .09), 0, .15))


def beer_bottle():
    lathe([(0, .06), (.27, .06), (.28, .12), (.28, 1.32), (.245, 1.48), (.145, 1.74), (.11, 1.88), (.10, 1.98), (0, 1.98)], mat("k_beer", (.95, .62, .12), 0, .3))


def crown():
    lathe([(0, 2.35), (.11, 2.345), (.145, 2.31), (.165, 2.22), (.15, 2.22), (.13, 2.30), (0, 2.31)], mat("k_crown", (.86, .68, .24), .2, .35))


def can():
    lathe([(0, .05), (.20, .05), (.24, 0), (.33, .12), (.33, 1.08), (.285, 1.19), (.30, 1.22), (.275, 1.21), (.315, 1.06), (.315, .12), (0, .10)], mat("k_can", (.86, .88, .90), .3, .3))


def beer_can():
    lathe([(.31, .12), (.31, 1.06), (.29, 1.10), (0, 1.10)], mat("k_beer", (.95, .62, .12), 0, .3))


def lid():
    lathe([(0, 1.19), (.24, 1.19), (.25, 1.24), (.30, 1.24), (.31, 1.20)], steel())
    box((0, .02, 1.205), (.09, .20, .015), dark(), .004)


bpy.ops.wm.read_factory_settings(use_empty=True)
made = []
pics = {f.__name__: f for f in (bed, rail, head_purge, head_fill, head_cap, head_seam, bell, gate, blade, eye, bottle, beer_bottle, crown, can, beer_can, lid)}
pics |= {f"back_{k}": (lambda k=k: back(k)) for k in ("purge", "fill", "cap")}
for name, make in pics.items():
    was = set(bpy.data.objects)
    make()
    new = [o for o in bpy.data.objects if o not in was]
    bpy.ops.object.select_all(action="DESELECT")
    for o in new:
        o.select_set(True)
    bpy.context.view_layer.objects.active = new[0]
    bpy.ops.object.convert(target="MESH")
    if len(new) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    o.name = o.data.name = name
    made.append(name)
bpy.ops.export_scene.gltf(filepath=str(OUT / "filler_kit.glb"), export_format="GLB", export_apply=True, export_animations=False)
print("DONE", len(made))
