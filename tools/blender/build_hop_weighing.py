# build_hop_weighing.py - the close-up for weighing hops: table scale, tub, hop bags, pellets and whole cones.
#
#   python tools/blender/build_hop_weighing.py [name ...]        (needs: pip install bpy pillow)
#
# Up to 20 lb is weighed on the table scale drawn here; more goes on the malt's floor scale
# (weigh_back / weigh_front from build_malt_storage.py), so for that one only the hops in its bucket
# are drawn. Writes assets/brewery/hop_weighing/:
#   table_back / table_front           the scale on its steel table, the see-through tub's front
#   table_pellet / _whole_cone / _extract     the tub full; it slides up as the tub fills
#   floor_pellet / _whole_cone         the same for the floor scale's bucket
#   bag_pellet / bag_whole_cone / bag_extract   foil bag, burlap hop sack, tin of extract: mouth to the
#                                      left, printed front to the player
#   mouth_<form>                       only the hops in that mouth (own layer: old hops are tinted browner)
#   bit_pellet / bit_whole_cone        one of each, for the falling stream
#   syrup_strand / syrup_fold          extract is a thick syrup: the ribbon it pours in, and where that piles up
# meta.json says where things are, in pixels of the 320 x 240 the game shows (bags: in their own pixels).
import json
import math
import random
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import bmesh
import build_cellar_gear as g
import build_malt_storage as malt
from build_cellar_gear import box, cyl, mat, sph, tor, tube

OUT = g.ROOT / "assets/brewery/hop_weighing"
malt.OUT = OUT
ELEV = malt.CLOSE_ELEV
WIN, MID = (1.12, .84), .37             # the table picture: metres shown, and the height of its middle
PXM = 640 / WIN[0]
SHOWN = 320 / WIN[0]
TX, TR, TZ, TH = -.10, .155, .085, .25  # tub: middle, radius, bottom, height
FOOT = .025
FULL_LBS = 23                           # pellets to the brim, as HopScaleView.TUBS has it
BAG_PXM = 640
BAGS = {"pellet": (.42, .27, .11, .19), "whole_cone": (.50, .32, .17, .24)}   # long, tall, thick, tall at the mouth
BAG_WIN, BAG_MID = (.66, .44), (.27, .15)

leaf = lambda i=0: mat("leaf%d" % (i % 3), [(.60, .72, .30), (.68, .78, .38), (.52, .65, .25)][i % 3], 0, .6)
pel = lambda i=0: mat("pel%d" % (i % 3), [(.44, .53, .22), (.50, .59, .27), (.37, .46, .18)][i % 3], 0, .75)
paper = lambda: mat("paper", (.95, .94, .90), 0, .6)
amber = lambda: mat("amber", (.70, .43, .07), 0, .10)


def cone_mesh(i, size=.038):
    """A hop cone standing on its stem end: rows of papery bracts, overlapping, tips a little out."""
    rnd = random.Random(i)
    bm = bmesh.new()
    rows = 8
    for r in range(rows):
        t = r / (rows - 1)
        wide = size * .25 * (math.sin(math.pi * min(1, .22 + t * .74)) ** .7)
        n = 5 if r < rows - 1 else 3
        for k in range(n):
            a = 2 * math.pi * (k + (r % 2) * .5) / n + rnd.uniform(-.1, .1)
            ln, w = size * (.34 - .10 * t), size * (.24 - .09 * t)
            grid = []
            for u in range(5):
                uu = u / 4
                half = w * math.sin(math.pi * min(.97, .25 + uu * .72)) ** .8
                rad = wide * (1.02 + .22 * math.sin(uu * 2.4)) + size * .03 * uu ** 3
                z = size * (.02 + .74 * t) + ln * uu
                grid.append([bm.verts.new((math.cos(a) * rad * (1 - .12 * s * s) - math.sin(a) * half * s,
                                           math.sin(a) * rad * (1 - .12 * s * s) + math.cos(a) * half * s, z)) for s in (-1, 0, 1)])
            for u in range(4):
                for s in range(2):
                    bm.faces.new((grid[u][s], grid[u][s + 1], grid[u + 1][s + 1], grid[u + 1][s])).material_index = (r + k) % 3
    me = bpy.data.meshes.new("cone")
    bm.to_mesh(me)
    for j in range(3):
        me.materials.append(leaf(j))
    for p in me.polygons:
        p.use_smooth = True
    return me


def pellet_mesh(i, r=.0040, ln=.013):
    o = cyl((0, 0, -ln / 2), (0, 0, ln / 2), r, pel(i), bev=.0008)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
    bpy.data.objects.remove(o)
    return me


def bits(form):
    return [cone_mesh(i) if form == "whole_cone" else pellet_mesh(i) for i in range(5 if form == "whole_cone" else 3)]


def put(meshes, rnd, p, k=1.):
    o = bpy.data.objects.new("bit", rnd.choice(meshes))
    o.location = p
    o.rotation_euler = [rnd.uniform(0, 6.28) for _ in range(3)]
    o.scale = (k,) * 3
    bpy.context.collection.objects.link(o)
    return o


def fill(form, x, r, z, h):
    """A tub or bucket full to just under the rim."""
    rnd = random.Random(8)
    r -= .008
    top = z + h - .02
    if form == "extract":
        cyl((x, 0, z - .05), (x, 0, top), r - .002, amber(), bev=.004)
        return
    whole = form == "whole_cone"
    deep = .024 if whole else .006
    cyl((x, 0, z - .05), (x, 0, top - deep), r - deep * 1.3, mat("deep", (.30, .38, .13) if whole else (.27, .33, .12), 0, .9))
    m = bits(form)
    area = 2.2 if whole else 2.6           # how many times over the wall is covered
    each = .036 * .020 if whole else .013 * .008
    for i in range(int(math.pi * r * h / each * area)):
        a = rnd.uniform(math.pi, 2 * math.pi)
        put(m, rnd, (x + math.cos(a) * (r - deep), math.sin(a) * (r - deep), rnd.uniform(z - .04, top - deep)))
    for i in range(int(math.pi * r * r / each * area)):
        a, d = rnd.uniform(0, 6.283), r * math.sqrt(rnd.random()) * (.93 if whole else .98)
        put(m, rnd, (x + math.cos(a) * d, math.sin(a) * d, top - deep + (.03 if whole else .016) * (1 - (d / r) ** 2)))


def half(o, back):
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if (f.calc_center_median().y < 0) == back], context="FACES")
    bm.to_mesh(o.data)


def wall(m, back):
    bpy.ops.mesh.primitive_cylinder_add(vertices=96, radius=TR, depth=TH, end_fill_type="NOTHING", location=(TX, 0, TZ + TH / 2))
    o = bpy.context.object
    g.fin(o, m)
    half(o, back)


LCD = (-.44, .105, .26, .15, .075)         # read-out: middle x, z, box width, glass width, glass height


def table_back():
    s, ds = g.steel(), g.dsteel()
    box((0, .05, -.03), (3, .80, .06), mat("top", (.74, .77, .79), .85, .38), .012)
    # bench scale: a cast body with the pan on top, the read-out on a short neck beside it
    body = mat("frame", (.20, .33, .30), .2, .5)
    box((TX, 0, .032), (.44, .34, .042), body, .012)
    box((TX, 0, .068), (.40, .31, .018), s, .007)
    for x in (-1, 1):
        for y in (-1, 1):
            cyl((TX + x * .18, y * .13, 0), (TX + x * .18, y * .13, .014), .018, g.rubber())
    x = LCD[0]
    case = mat("case", (.93, .90, .82), 0, .45)
    box((x, .10, .012), (.15, .13, .024), ds, .008)
    cyl((x, .11, .02), (x, .11, .22), .014, s)
    box((x, .10, .235), (.205, .05, .155), case, .016)
    box((x, .072, .26), (LCD[3] + .012, .008, LCD[4] + .010), mat("lcdback", (.07, .10, .08), 0, .35), .004)
    for i in range(3):
        cyl((x - .05 + i * .05, .078, .185), (x - .05 + i * .05, .068, .185), .011, [g.green(), g.yellow(), mat("red", (.80, .16, .12), 0, .4)][i], bev=.002)
    tube([(x + .06, .11, .05), (x + .12, .13, .012), (TX - .24, .12, .012), (TX - .20, .10, .03)], .005, g.rubber())
    inside = mat("inside", (.72, .75, .74), 0, .6)
    wall(inside, True)
    cyl((TX, 0, TZ), (TX, 0, TZ + .008), TR, inside)


def table_front():
    m = mat("clear", (.93, .96, .96), 0, .25)
    m.node_tree.nodes["Principled BSDF"].inputs["Alpha"].default_value = .18
    wall(m, False)
    w = g.white()
    tor((TX, 0, TZ + TH), TR + .003, .008, w)
    cyl((TX, 0, TZ), (TX, 0, TZ + FOOT), TR + .004, w)
    ink = mat("ink", (.20, .30, .36), 0, .5)
    for i in range(1, 5):                  # a mark every 5 lb of pellets
        z = TZ + FOOT + (TH - FOOT - .02) * i * 5 / FULL_LBS
        for a in range(-18, (19 if i % 2 == 0 else 4), 2):
            t = math.radians(-120 + a)
            box((TX + math.cos(t) * (TR + .002), math.sin(t) * (TR + .002), z), (.006, .003, .004), ink, 0, (0, 0, t + math.pi / 2))
    for s in (-1, 1):                      # moulded grips
        box((TX + s * (TR + .014), 0, TZ + TH - .03), (.034, .10, .014), w, .005)


def cloth(form):
    """Crinkled foil, or burlap."""
    if form == "pellet":
        m = mat("foil", (.80, .82, .85), .85, .30)
    else:
        m = mat("burlap", (.72, .57, .36), 0, .95)
    nt = m.node_tree
    if "Bump" in nt.nodes:
        return m
    b, bump, pos = nt.nodes["Principled BSDF"], nt.nodes.new("ShaderNodeBump"), nt.nodes.new("ShaderNodeTexCoord")
    nt.links.new(bump.outputs[0], b.inputs["Normal"])
    if form == "pellet":
        n = nt.nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value, n.inputs["Distortion"].default_value = 14, 1.6
        nt.links.new(pos.outputs["Object"], n.inputs["Vector"])
        nt.links.new(n.outputs[0], bump.inputs["Height"])
        bump.inputs["Strength"].default_value, bump.inputs["Distance"].default_value = .5, .012
        return m
    waves = []
    for d in "XZ":
        n = nt.nodes.new("ShaderNodeTexWave")
        n.bands_direction = d
        n.inputs["Scale"].default_value, n.inputs["Distortion"].default_value, n.inputs["Detail Scale"].default_value = 42, .8, 3
        nt.links.new(pos.outputs["Object"], n.inputs["Vector"])
        waves.append(n)
    mul = nt.nodes.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (*[c ** 2.2 for c in (.54, .40, .24)], 1)
    ramp.color_ramp.elements[1].color = (*[c ** 2.2 for c in (.80, .66, .44)], 1)
    ramp.color_ramp.elements[1].position = .6
    for i, n in enumerate(waves):
        nt.links.new(n.outputs[1], mul.inputs[i])
    nt.links.new(mul.outputs[0], ramp.inputs[0])
    nt.links.new(ramp.outputs[0], b.inputs["Base Color"])
    nt.links.new(mul.outputs[0], bump.inputs["Height"])
    bump.inputs["Strength"].default_value, bump.inputs["Distance"].default_value = .5, .004
    return m


def bag(form, mouth_only=False):
    """On its side, mouth left, the wide printed front to the player; origin = the mouth's lower corner."""
    if form == "extract":
        return tin(mouth_only)
    ln, tall, thick, mouth = BAGS[form]
    m = cloth(form)
    o = malt.pillow((0, 0, 0), (ln, tall, thick), m, .42 if form == "pellet" else .30, 5)
    keep = -ln / 2 + ln * .05
    for v in o.data.vertices:              # lay the wide side to the front, narrow to the mouth, lip level with x = 0
        x, a, b = v.co
        k = max(0, 1 - (x + ln / 2) / (ln * .62))
        a *= 1 - (1 - mouth / tall) * k ** 1.3
        if form == "whole_cone":           # lumpy with cones
            b += .006 * math.sin(x * 60 + a * 25) * math.cos(a * 55) * (1 if b > 0 else -1)
        v.co = (x + ln / 2, -b, a + mouth / 2)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_center_median().x < keep + ln / 2], context="FACES")
    bm.to_mesh(o.data)
    so = o.modifiers.new("s", "SOLIDIFY")
    so.thickness, so.offset = .004, -1
    x0 = ln * .05
    front = min(v.co.y for v in o.data.vertices)
    if form == "pellet":                   # the heat seal at the far end, a green stripe down the bag
        box((ln - .004, 0, mouth / 2), (.026, .006, tall * .90), m, .002)
    else:                                  # rolled mouth, sewn end with two ears
        e = tor((x0 + .004, 0, mouth / 2), .5, .06, m, (0, math.pi / 2, 0))
        e.scale = (mouth * .97, thick * .72, .16)
        for s in (-1, 1):
            sph((ln - .012, 0, mouth / 2 + s * tall * .44), .026, m, (1.1, .7, .9))
    skin = o.copy()
    skin.data = o.data.copy()
    bpy.context.collection.objects.link(skin)

    def panel(src, ax, bx, az, bz, m2, lift):
        """A print on the front: that part of the bag's own skin, a hair prouder."""
        me = src.data.copy()
        q = bpy.data.objects.new("panel", me)
        bpy.context.collection.objects.link(q)
        b2 = bmesh.new()
        b2.from_mesh(me)
        for co, no in (((ax, 0, 0), (-1, 0, 0)), ((bx, 0, 0), (1, 0, 0)), ((0, 0, az), (0, 0, -1)), ((0, 0, bz), (0, 0, 1))):
            bmesh.ops.bisect_plane(b2, geom=b2.verts[:] + b2.edges[:] + b2.faces[:], plane_co=co, plane_no=no, clear_outer=True)
        bmesh.ops.delete(b2, geom=[f for f in b2.faces if f.calc_center_median().y > 0], context="FACES")
        for v in b2.verts:
            v.co.y -= lift
        b2.to_mesh(me)
        me.materials.clear()
        me.materials.append(m2)
    cz = mouth / 2
    if form == "pellet":
        panel(skin, x0 + .05, x0 + .075, -1, 1, mat("stripe", (.25, .47, .24), 0, .5), .001)
    (ax, bx, az, bz) = label_box(form)
    panel(skin, ax, bx, az, bz, paper(), .002)
    bpy.data.objects.remove(skin)
    # the hop on the label's top edge
    cm = bpy.data.objects.new("print", cone_mesh(2, .056))
    cm.scale = (1, .25, 1)
    cm.rotation_euler = (0, math.pi, 0)
    cm.location = ((ax + bx) / 2, front - .004, bz + .066)
    bpy.context.collection.objects.link(cm)
    before = set(bpy.data.objects)
    rnd = random.Random(3)
    ms = bits(form)
    whole = form == "whole_cone"
    for i in range(170 if whole else 1500):
        a, d = rnd.uniform(0, 6.283), math.sqrt(rnd.random())
        z = cz + math.sin(a) * d * mouth * (.40 if whole else .44)
        low = 1 - (z / mouth)              # they slide to the lower corner
        put(ms, rnd, (x0 + .02 - low * rnd.uniform(.0, .055 if whole else .05), math.cos(a) * d * thick * .30, z - .004))
    if mouth_only:
        malt.only([q for q in bpy.data.objects if q not in before])


def label_box(form):
    ln, tall, _t, mouth = BAGS[form]
    return (ln * .36, ln * .86, mouth / 2 - tall * .27, mouth / 2 + tall * .12)


def tin(mouth_only):
    """A small can of extract."""
    s = g.steel()
    r = .055
    cyl((0, 0, r), (.17, 0, r), r, s)
    for x in (.004, .166):
        tor((x, 0, r), r, .004, s, (0, math.pi / 2, 0))
    cyl((.03, 0, r), (.14, 0, r), r + .001, paper())
    before = set(bpy.data.objects)
    cyl((-.002, 0, r * .8), (.02, 0, r * .8), r * .76, amber())
    sph((-.004, 0, .010), .013, amber(), (1.3, 1.6, .8))
    if mouth_only:
        malt.only([q for q in bpy.data.objects if q not in before])


def strand():
    """A ribbon of syrup hanging .30 m down from the tin's lip: fat at the top, drawn thin by its own weight."""
    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=1, depth=1, end_fill_type="NOTHING")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.subdivide(number_cuts=40)
    bpy.ops.object.mode_set(mode="OBJECT")
    o = bpy.context.object
    for v in o.data.vertices:
        t = .5 - v.co.z
        a = math.atan2(v.co.y, v.co.x)
        r = .0065 + .0085 * math.exp(-t * 9) + .0004 * math.sin(t * 40)
        v.co = (math.cos(a) * r, math.sin(a) * r, .15 - t * .30)
    g.fin(o, amber())


def fold():
    """The ribbon coiling up on the syrup before it sinks in."""
    m = amber()
    s = sph((0, 0, 0), .034, m, (1, 1, .16))
    for i, (r, z) in enumerate(((.021, .006), (.015, .013), (.008, .019))):
        tor((.002 * (-1) ** i, 0, z), r, .0062, m)


def one(form):
    o = bpy.data.objects.new("b", cone_mesh(1) if form == "whole_cone" else pellet_mesh(1))
    o.location, o.rotation_euler = ((0, 0, -.021), (0, 0, .4)) if form == "whole_cone" else ((0, 0, 0), (0, .5, 0))
    bpy.context.collection.objects.link(o)


def shot(n, make, size, centre, elev, shadow, pxm):
    malt.CLOSE_PXM = pxm
    malt.close_up(n, make, size, centre, elev, shadow)


FORMS = ("pellet", "whole_cone")
JOBS = {}
TABLE = (WIN, (0, MID), ELEV)
JOBS["table_back"] = lambda: shot("table_back", table_back, *TABLE, False, PXM)
JOBS["table_front"] = lambda: shot("table_front", table_front, *TABLE, False, PXM)
for f in FORMS + ("extract",):
    JOBS["table_" + f] = lambda f=f: shot("table_" + f, lambda: fill(f, TX, TR, TZ, TH), *TABLE, False, PXM)
    for part, only_mouth in (("bag_", False), ("mouth_", True)):
        JOBS[part + f] = lambda f=f, part=part, o=only_mouth: shot(part + f, lambda: bag(f, o), BAG_WIN, BAG_MID, 0., False, BAG_PXM)
for f in FORMS:
    JOBS["floor_" + f] = lambda f=f: shot("floor_" + f, lambda: fill(f, malt.BX, malt.BR, malt.BZ, malt.BH), *malt.WINDOW, malt.CLOSE_ELEV, False, 400)
    JOBS["bit_" + f] = lambda f=f: shot("bit_" + f, lambda: one(f), (.060, .060) if f == "whole_cone" else (.016, .016), (0, 0), 0., False, 1000)


JOBS["syrup_strand"] = lambda: shot("syrup_strand", strand, (.04, .30), (0, 0), 0., False, 1000)
JOBS["syrup_fold"] = lambda: shot("syrup_fold", fold, (.08, .05), (0, .008), ELEV, False, 1000)


def seen(x, y, z):
    """Where a point of the table picture is, in the 320 x 240 the game shows."""
    up = y * math.sin(ELEV) + z * math.cos(ELEV) - MID
    return [round(160 + x * SHOWN, 1), round(120 - up * SHOWN, 1)]


def meta():
    x, lz, _w, gw, gh = LCD[0], LCD[2], 0, LCD[3], LCD[4]
    a, b = seen(x - gw / 2, .068, lz + gh / 2), seen(x + gw / 2, .068, lz - gh / 2)
    out = {"table": {
        "foot_y": seen(0, -TR, TZ + FOOT)[1],
        "rise": round((TH - .02 - FOOT) * math.cos(ELEV) * SHOWN, 1),
        "top": seen(0, 0, TZ + TH - .02)[1],
        "lip": seen(TX + .035, 0, TZ + TH + .035),
        "px_per_m": round(SHOWN, 2),
        "readout": a + [round(b[0] - a[0], 1), round(b[1] - a[1], 1)]},
        "bag_px_per_m": BAG_PXM,
        "bag_lip": [round((BAG_WIN[0] / 2 - BAG_MID[0] + .02) * BAG_PXM, 1), round((BAG_WIN[1] / 2 + BAG_MID[1]) * BAG_PXM, 1)],
        "labels": {}}
    for f in FORMS:
        ax, bx, az, bz = label_box(f)
        out["labels"][f] = [round((ax + BAG_WIN[0] / 2 - BAG_MID[0]) * BAG_PXM, 1), round((BAG_WIN[1] / 2 + BAG_MID[1] - bz) * BAG_PXM, 1),
                            round((bx - ax) * BAG_PXM, 1), round((bz - az) * BAG_PXM, 1)]
    return out


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    if sys.argv[1:2] == ["--one"]:
        JOBS[sys.argv[2]]()
        sys.exit()
    with ThreadPoolExecutor(4) as pool:    # each picture gets its own Blender: a forked one hangs
        list(pool.map(lambda n: subprocess.run([sys.executable, __file__, "--one", n], check=True, stdout=subprocess.DEVNULL), sys.argv[1:] or list(JOBS)))
    (OUT / "meta.json").write_text(json.dumps(meta(), indent=1) + "\n")
