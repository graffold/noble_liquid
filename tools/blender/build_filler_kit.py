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
#   star, star_post                    the middle of the wheel (a pocket points to the back), radius 1
#   jet, froth_<bottle|can>            the middle of a mouth; foam_<bottle|can>: its own bottom
#   motor_*, cam                       the middle of the shaft, which leaves the motor to the left
#   ring_table, ring_bowl, turret, star6   radius 1, made as big as the ring needs (RingCloseUp)
#   valve, small_head                  the middle of a mouth; lift: the bottom of the bottle on it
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


def star():
    """Ten pockets on a circle of radius 1; the game makes it as big as the bottles need."""
    pts = []
    for i in range(360):
        a = math.radians(i)
        f = (i + 18) % 36 - 18
        r = math.cos(math.radians(f)) - math.sqrt(max(.325 ** 2 - math.sin(math.radians(f)) ** 2, 0))
        pts.append((r * math.sin(a), r * math.cos(a)))
    for z, h in ((-.20, .09), (.12, .09)):
        me = bpy.data.meshes.new("s")
        n = len(pts)
        me.from_pydata([(x, y, z) for x, y in pts] + [(x, y, z + h) for x, y in pts], [],
                       [tuple(range(n))[::-1], tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)])
        o = bpy.data.objects.new("s", me)
        bpy.context.collection.objects.link(o)
        g.fin(o, mat("k_star", (.93, .93, .88), 0, .45))
        for p in o.data.polygons:
            p.use_smooth = False
    cyl((0, 0, -.25), (0, 0, .30), .20, tint("cap"), bev=.02)


def star_post():
    cyl((0, 0, -.60), (0, 0, .50), .09, steel())
    cyl((0, 0, -.62), (0, 0, -.35), .24, dark(), bev=.02)


def jet():
    cyl((0, .62, .45), (0, .10, .22), .035, steel())
    cyl((0, .75, .50), (0, .60, .44), .08, tint("cap"))
    cyl((0, .10, .22), (0, .06, .20), .05, black())


def motor_air():
    cyl((0, 0, -.42), (0, 0, .42), .20, steel(), bev=.03)
    for z in (-.42, .42):
        box((0, 0, z), (.46, .46, .10), dark(), .02)
    cyl((-.42, 0, 0), (0, 0, 0), .07, steel())
    g.tube([(0, -.18, .30), (.10, -.42, .40), (.10, -.42, .85)], .04, black())


def motor_electric():
    cyl((0, 0, 0), (.95, 0, 0), .34, tint("cap"), bev=.05)
    for i in range(5):
        cyl((.20 + i * .14, 0, 0), (.25 + i * .14, 0, 0), .375, tint("cap"))
    cyl((.95, 0, 0), (1.05, 0, 0), .30, dark(), bev=.03)
    cyl((-.35, 0, 0), (0, 0, 0), .08, steel())
    box((.45, -.30, .22), (.34, .20, .24), dark(), .03)


def motor_press():
    cyl((.10, 0, 0), (1.45, 0, 0), .52, mat("k_press", (.72, .26, .18), 0, .4), bev=.07)
    for i in range(7):
        cyl((.35 + i * .15, 0, 0), (.41 + i * .15, 0, 0), .56, mat("k_press", (.72, .26, .18), 0, .4))
    cyl((1.45, 0, 0), (1.58, 0, 0), .44, dark(), bev=.04)
    cyl((-.45, 0, 0), (.10, 0, 0), .12, steel())
    box((-.02, 0, 0), (.36, .74, .84), dark(), .05)
    box((.80, -.46, .34), (.50, .26, .34), yellow(), .04)


def cam():
    """An egg-shaped disc on the shaft: turning it pushes the bar down."""
    cyl((-.05, 0, 0), (.05, 0, 0), .19, steel(), bev=.01)
    cyl((-.05, 0, .13), (.05, 0, .13), .13, steel(), bev=.01)
    cyl((-.07, 0, 0), (.07, 0, 0), .07, dark())


def star6():
    """A star wheel with six pockets, radius 1: hands bottles from one ring to the next."""
    pts = []
    for i in range(360):
        a = math.radians(i)
        f = math.radians((i + 30) % 60 - 30)
        s = .47 ** 2 - math.sin(f) ** 2
        r = math.cos(f) - math.sqrt(s) if s > 0 else 1.0
        pts.append((min(r, 1.0) * math.sin(a), min(r, 1.0) * math.cos(a)))
    n = len(pts)
    for z in (-.05, .75):
        me = bpy.data.meshes.new("s")
        me.from_pydata([(x, y, z) for x, y in pts] + [(x, y, z + .09) for x, y in pts], [],
                       [tuple(range(n))[::-1], tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)])
        o = bpy.data.objects.new("s", me)
        bpy.context.collection.objects.link(o)
        g.fin(o, mat("k_star", (.93, .93, .88), 0, .45))
        for p in o.data.polygons:
            p.use_smooth = False
    cyl((0, 0, -.6), (0, 0, .95), .22, tint("cap"), bev=.03)


def ring_table():
    """What they ride on: a round plate of radius 1 with a toothed edge."""
    cyl((0, 0, -.16), (0, 0, 0), 1.0, steel())
    cyl((0, 0, -.42), (0, 0, -.17), .93, dark())


def ring_bowl():
    """The beer waits in a ring-shaped tank over the valves."""
    lathe([(.80, .05), (.80, .72), (.86, .78), (1.10, .78), (1.16, .72), (1.16, .05), (1.10, 0), (.86, 0), (.80, .05)], steel(), 96)
    lathe([(1.165, .26), (1.18, .28), (1.18, .48), (1.165, .50)], tint("fill"), 96)
    lathe([(0, .52), (.12, .60), (.80, .50), (.80, .40), (0, .40)], steel(), 96)


def ring_post():
    """The column in the middle, one unit high."""
    cyl((0, 0, 0), (0, 0, 1), .30, steel())


def turret():
    """What the cappers hang from, radius 1."""
    cyl((0, 0, 0), (0, 0, .34), 1.0, tint("cap"), bev=.03)
    cyl((0, 0, .34), (0, 0, .62), .55, steel(), bev=.03)


def valve():
    cyl((0, 0, -.42), (0, 0, .10), .055, steel())
    cyl((0, 0, .02), (0, 0, .16), .17, black(), .14, bev=.01)
    cyl((0, 0, .16), (0, 0, .62), .16, steel(), bev=.02)
    cyl((0, 0, .62), (0, 0, .90), .11, tint("fill"))
    box((0, -.19, .42), (.14, .12, .18), dark(), .02)


def lift():
    """A bottle's own little table; it goes up and down on its rod."""
    cyl((0, 0, -.06), (0, 0, 0), .27, black(), bev=.01)
    cyl((0, 0, -.80), (0, 0, -.06), .08, steel())


def small_head():
    cyl((0, 0, .02), (0, 0, .24), .17, dark(), .19, bev=.015)
    cyl((0, 0, .24), (0, 0, .70), .17, tint("cap"), bev=.03)
    cyl((0, 0, .70), (0, 0, 1.6), .08, steel())


def white(): return mat("k_foam", (.97, .95, .88), 0, .8)


def foam_bottle(): lathe([(0, 0), (.099, 0), (.099, .325), (0, .325)], white())
def foam_can(): lathe([(0, 0), (.295, 0), (.285, .14), (0, .14)], white())


def froth(r, drips):
    """It stands over the mouth in lumps and runs down the outside."""
    def ball(x, y, z, s, k=1.0):
        bpy.ops.mesh.primitive_uv_sphere_add(radius=s, location=(x, y, z), segments=20, ring_count=12)
        o = bpy.context.active_object
        o.scale.z = k
        g.fin(o, white())
    ball(0, 0, .02, r, .75)
    for i in range(7):
        a = i * 2 * math.pi / 7
        ball(r * .72 * math.cos(a), r * .72 * math.sin(a), .01 + .02 * (i % 3), r * (.42 + .07 * (i % 2)))
    for a, d in drips:
        for j in range(6):
            ball((r * .98) * math.cos(a), (r * .98) * math.sin(a), -d * j / 5, .035 + (.012 if j == 5 else 0))


def froth_bottle(): froth(.155, [(-1.2, .34), (-2.3, .20), (.3, .26)])
def froth_can(): froth(.29, [(-1.3, .30), (-2.2, .18), (-.4, .22)])


bpy.ops.wm.read_factory_settings(use_empty=True)
made = []
pics = {f.__name__: f for f in (bed, rail, head_purge, head_fill, head_cap, head_seam, bell, gate, blade, eye, bottle, beer_bottle, crown, can, beer_can, lid, star, star_post, jet, foam_bottle, foam_can, froth_bottle, froth_can, motor_air, motor_electric, motor_press, cam, star6, ring_table, ring_bowl, ring_post, turret, valve, lift, small_head)}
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
