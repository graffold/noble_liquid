# build_malt_storage.py - malt bags, their pallets, the grain scale, and the weighing close-up.
#
#   python tools/blender/build_malt_storage.py [name ...]        (needs: pip install bpy pillow)
#
# Helpers, light and floor view come from build_cellar_gear.py: 109.4 px per metre across and into
# the room, 70 px per metre up, drawn at half size. Writes assets/brewery/malt_storage/:
#   pallet_<n>      an empty pallet, with the shadow that a stack of <n> layers throws (0-8)
#   bag_wide/_deep  one 50 lb bag lying across / into the pallet, and <bag>_band: only its label
#                   stripe, in white, so the game can tint it with the malt's colour
#   grain_scale     the floor scale with its bucket and an open bag
#   weigh_back / weigh_grain / weigh_front / weigh_bag   the close-up for weighing: the scale, the
#                   grain in the bucket (it slides up as the bucket fills), the see-through bucket
#   weigh_bag (+ _band, _grain)   the bag being poured; its printed band and its grain get the malt's colour
#   rack_floor / rack_shelf   the specialty rack, one shelf at a time (the game stacks three, with sacks between)
#   rack_sack, bin + their _band   a small sack on the rack, a sealed bin; the stripe is tinted like the bags'
#   silo_small/_medium/_large      the silos outside; "gauge" in meta.json is the slot the game fills with grain
# and, for Build Mode, malt_pallet / malt_rack / malt_bins into assets/brewery/cellar_gear/.
# and sack_a / sack_b (+ _band), the malt house's own bags, into assets/malting/.
# All malt bags are white woven polypropylene.
# meta.json has each picture's size and the pixel of its anchor (floor centre; for weigh_bag, the lip).
import json
import math
import random
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import build_cellar_gear as g
from build_cellar_gear import box, cyl, mat, sph, tor, tube
from mathutils import Vector
from PIL import Image, ImageChops

OUT = g.ROOT / "assets/brewery/malt_storage"
BAG_L, BAG_W, BAG_H = .60, .40, .13      # five make a layer: three deep ones, then two wide ones
PALLET_W, PALLET_D, DECK = 1.20, 1.00, .14
CLOSE_PXM, CLOSE_ELEV = 400, math.radians(12)

FLOOR_TAPE, CLOSE_TAPE = .045, .012       # metres; far wider than real tapes, or they'd blur away at game size
# the brewery's daytime light brightens everything on the floor, so floor bags are painted a little darker
poly = lambda tape=FLOOR_TAPE: woven("poly", *(((.75, .76, .77), (.52, .55, .59)) if tape == FLOOR_TAPE else ((.85, .85, .84), (.70, .72, .74))), tape)
hem = lambda: mat("hem", (.70, .73, .76), 0, .5)
label = lambda tape=FLOOR_TAPE: woven("label", (.95, .94, .90), (.84, .83, .79), tape)
printed = lambda tape=FLOOR_TAPE: woven("print", (.84, .60, .22), (.68, .46, .15), tape)
stitch = lambda: mat("stitch", (.24, .42, .62), 0, .7)
wood = lambda i=0: mat("pw%d" % (i % 3), [(.70, .52, .33), (.64, .46, .28), (.74, .57, .38)][i % 3], 0, .75)
grain = lambda i=0: mat("gr%d" % (i % 3), [(.86, .72, .46), (.78, .62, .36), (.92, .80, .56)][i % 3], 0, .7)


def woven(n, over, gap, tape):
    """Woven polypropylene: flat plastic tapes going over and under each other, with a slight shine."""
    m = bpy.data.materials.get(n)
    if m:
        return m
    m = mat(n, over, 0, .42)
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]

    def math_node(op, a, b=None):
        nd = nt.nodes.new("ShaderNodeMath")
        nd.operation = op
        for i, v in enumerate((a, b)):
            if isinstance(v, (int, float)):
                nd.inputs[i].default_value = v
            elif v is not None:
                nt.links.new(v, nd.inputs[i])
        return nd.outputs[0]
    xyz = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(nt.nodes.new("ShaderNodeTexCoord").outputs["Object"], xyz.inputs[0])
    # x one way; y and z together the other way, so the weave runs on down the bag's front
    a = math_node("SINE", math_node("MULTIPLY", xyz.outputs[0], math.pi / tape))
    b = math_node("SINE", math_node("MULTIPLY", math_node("ADD", xyz.outputs[1], xyz.outputs[2]), math.pi / tape))
    first = math_node("GREATER_THAN", math_node("MULTIPLY", a, b), 0.)
    height = math_node("ADD", math_node("MULTIPLY", first, math_node("ABSOLUTE", a)),
                       math_node("MULTIPLY", math_node("SUBTRACT", 1., first), math_node("ABSOLUTE", b)))
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (*[c ** 2.2 for c in gap], 1)
    ramp.color_ramp.elements[1].color = (*[c ** 2.2 for c in over], 1)
    ramp.color_ramp.elements[1].position = .75
    nt.links.new(height, ramp.inputs[0])
    nt.links.new(ramp.outputs[0], bsdf.inputs["Base Color"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = .35
    bump.inputs["Distance"].default_value = tape * .12
    nt.links.new(height, bump.inputs["Height"])
    nt.links.new(bump.outputs[0], bsdf.inputs["Normal"])
    return m


def holdout():
    m = bpy.data.materials.get("holdout")
    if not m:
        m = bpy.data.materials.new("holdout")
        m.use_nodes = True
        nt = m.node_tree
        h = nt.nodes.new("ShaderNodeHoldout")
        nt.links.new(h.outputs[0], nt.nodes["Material Output"].inputs[0])
    return m


def pillow(c, size, m, puff=.5, seed=1, rot=(0, 0, 0)):
    """A stuffed bag: a rounded box whose faces belly out, with a few soft creases."""
    bpy.ops.mesh.primitive_cube_add(size=2, location=c, rotation=rot)
    o = bpy.context.object
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.subdivide(number_cuts=23)
    bpy.ops.object.mode_set(mode="OBJECT")
    rnd = random.Random(seed)
    waves = [(rnd.uniform(3, 8), rnd.uniform(3, 8), rnd.uniform(0, 6)) for _ in range(4)]
    for v in o.data.vertices:
        x, y, z = v.co
        k = (abs(x) ** 7 + abs(y) ** 7 + abs(z) ** 4) ** (1 / 7) if max(abs(x), abs(y), abs(z)) else 1
        k = max(k, 1)
        x, y, z = x / k, y / k, z / k
        thin = 1 - puff * abs(x) ** 5 * .75 - puff * abs(y) ** 6 * .35
        crease = sum(math.sin(a * x + b * y + p) for a, b, p in waves) * .018
        v.co = (x * size[0] / 2, y * size[1] / 2, z * size[2] / 2 * thin * (1 + crease))
    return g.fin(o, m, 0.0001)


def stripe_of(body, m, cuts, grow=(1, 1.012, 1.03)):
    """A printed panel: the bag's own skin a hair bigger, cut straight at cuts = {axis: (from, to)}."""
    import bmesh
    skin = body.copy()
    skin.data = body.data.copy()
    bpy.context.collection.objects.link(skin)
    skin.data.materials.clear()
    skin.data.materials.append(m)
    bm = bmesh.new()
    bm.from_mesh(skin.data)
    for axis, ends in cuts.items():
        for at, side in zip(ends, (-1, 1)):
            n = [0, 0, 0]
            n[axis] = side
            co = [0, 0, 0]
            co[axis] = at
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=co, plane_no=n, clear_outer=True)
    bm.to_mesh(skin.data)
    bm.free()
    skin.scale = grow
    return skin


def bag(deep, band_only=False, length=BAG_L, width=BAG_W, stripe=(.055, .20)):
    """Lying flat, its label stripe across the middle. Stitched shut at both ends."""
    body = pillow((0, 0, BAG_H / 2), (length - .015, width - .012, BAG_H), poly(), seed=3 + deep)
    # the label is the same skin a hair bigger, kept only where the stripe runs
    skin = stripe_of(body, label(), {0: stripe})
    for s in (-1, 1):
        box((s * (length / 2 - .016), 0, BAG_H * .42), (.022, width * .86, .022), hem(), .004)
        for i in range(9):
            box((s * (length / 2 - .016), (i - 4) * width * .0925, BAG_H * .42 + .012), (.006, .02, .004), stitch(), .001)
    if band_only:
        for o in bpy.data.objects:
            if o.type == "MESH" and o != skin:
                o.data.materials.clear()
                o.data.materials.append(holdout())
    if deep:
        from mathutils import Matrix
        turn = Matrix.Rotation(math.pi / 2, 4, "Z")
        for o in list(bpy.data.objects):
            o.matrix_world = turn @ o.matrix_world
    return (width + .22, length + .26) if deep else (length + .22, width + .26)


def pallet(layers):
    for i in range(3):
        for x in (-.55, 0, .55):
            box((x, (i - 1) * .43, .055), (.10, .13, .07), wood(i + 1), .004)
        box((0, (i - 1) * .43, .01), (PALLET_W, .12, .02), wood(i), .003)
    for x in (-.55, 0, .55):
        box((x, 0, .10), (.10, PALLET_D, .02), wood(1), .003)
    for i in range(7):
        box((0, -.445 + i * .1483, .125), (PALLET_W, .115, .022), wood(i * 2 + 1), .004)
    if layers:
        h = layers * BAG_H
        o = box((0, 0, DECK + h / 2), (PALLET_W - .06, PALLET_D - .06, h), poly(), .05)
        o.visible_camera = False
    return 3.0, 2.9


def kernels(c, r, n, seed, z=0., size=.012):
    """Loose grain lying in a round heap."""
    rnd = random.Random(seed)
    for i in range(n):
        a, d = rnd.uniform(0, 2 * math.pi), r * math.sqrt(rnd.random())
        lift = z * (1 - (d / r) ** 2)
        bpy.ops.mesh.primitive_uv_sphere_add(segments=10, ring_count=6, radius=size, location=(c[0] + math.cos(a) * d, c[1] + math.sin(a) * d, c[2] + lift),
                                             rotation=(rnd.uniform(0, 3), rnd.uniform(0, 3), rnd.uniform(0, 3)))
        o = bpy.context.object
        o.scale = (1.9, .85, .8)
        g.fin(o, grain(i))


def standing_bag(c, h=.52, seed=6):
    """An open bag stood on end, its top rolled down over the grain."""
    x, y, z = c
    body = pillow((x, y, z + h / 2), (.34, .24, h), poly(), .25, seed)
    stripe_of(body, printed(), {2: (-h * .12, h * .10)}, (1.02, 1.03, 1))
    for i in range(3):
        t = tor((x, y, z + h - .01 + i * .016), .150 - i * .004, .017, hem() if i % 2 else poly())
        t.scale.y = .74
    e = cyl((x, y, z + h - .02), (x, y, z + h + .012), .14, grain())
    e.scale.y = .72
    rnd = random.Random(seed)
    for i in range(150):
        a, d = rnd.uniform(0, 6.283), math.sqrt(rnd.random())
        sph((x + math.cos(a) * d * .135, y + math.sin(a) * d * .096, z + h + .012 + .025 * (1 - d * d)), .011, grain(i), (1.7, .9, .8))


def scale_body(w, d, h, x0=0., col_h=.92):
    """Platform scale: steel plate on a frame, a post at the back and the read-out on it."""
    s, ds = g.steel(), g.dsteel()
    frame = mat("frame", (.20, .33, .30), .2, .5)
    box((x0, 0, h * .55), (w, d, h * .5), frame, .012)
    box((x0, 0, h * .92), (w * .97, d * .97, h * .16), s, .008)
    for x in (-1, 1):
        for y in (-1, 1):
            cyl((x0 + x * w * .42, y * d * .42, 0), (x0 + x * w * .42, y * d * .42, h * .35), .03, g.rubber())


def grain_scale():
    scale_body(.82, .66, .13)
    s = g.steel()
    cyl((-.33, .30, .10), (-.33, .30, 1.10), .026, s)
    box((-.33, .285, 1.14), (.34, .09, .21), mat("case", (.93, .90, .82), 0, .45), .02, (-.30, 0, 0))
    box((-.33, .236, 1.165), (.24, .012, .085), mat("lcd", (.45, .85, .62), 0, .3), .003, (-.30, 0, 0))
    for i in range(3):
        cyl((-.41 + i * .08, .245, 1.08), (-.41 + i * .08, .225, 1.075), .016, [g.green(), g.yellow(), mat("red", (.80, .16, .12), 0, .4)][i])
    # white grain bucket, half full, scoop stuck in it
    x, y = .06, -.04
    cyl((x, y, .14), (x, y, .50), .145, g.white(), .172)
    tor((x, y, .50), .172, .012, g.white())
    tor((x, y, .42), .170, .007, mat("rim2", (.80, .81, .80), 0, .5))
    cyl((x, y, .46), (x, y, .478), .163, grain())
    kernels((x, y, .478), .155, 170, 4, .035)
    cyl((x + .05, y + .02, .50), (x + .20, y + .09, .70), .016, mat("handle", (.50, .30, .16), 0, .6))
    box((x + .02, y + .005, .505), (.12, .09, .05), s, .02, (0, .5, .4))
    standing_bag((.62, .04, 0))
    kernels((.40, -.42, .004), .10, 26, 9)
    return 2.6, 2.8


# ── the close-up. x across, z up; every layer is the same 1.6 x 1.2 m window
BX, BR, BZ, BH = -.12, .165, .105, .37     # bucket: middle, radius, bottom, height


def weigh_back():
    scale_body(.62, .46, .10, BX)
    s = g.steel()
    cyl((-.52, .10, .0), (-.52, .10, .62), .022, s)
    box((-.52, .10, .012), (.20, .20, .024), g.dsteel(), .006)
    box((-.46, .10, .03), (.16, .06, .03), g.dsteel(), .006)
    box((-.56, .05, .74), (.40, .08, .25), mat("case", (.93, .90, .82), 0, .45), .022)
    box((-.56, .005, .775), (.33, .012, .12), mat("lcdback", (.07, .10, .08), 0, .35), .006)
    for i in range(3):
        cyl((-.66 + i * .10, .01, .665), (-.66 + i * .10, -.005, .665), .02, [g.green(), g.yellow(), mat("red", (.80, .16, .12), 0, .4)][i], bev=.004)
    # the far half of the bucket
    bpy.ops.mesh.primitive_cylinder_add(vertices=96, radius=BR, depth=BH, end_fill_type="NOTHING", location=(BX, 0, BZ + BH / 2))
    o = bpy.context.object
    g.fin(o, mat("inside", (.72, .75, .74), 0, .6))
    cyl((BX, 0, BZ), (BX, 0, BZ + .01), BR, mat("inside", (.72, .75, .74), 0, .6))
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_center_median().y < 0], context="FACES")
    bm.to_mesh(o.data)


def weigh_grain():
    """Grain to the bucket's rim. Greyish-white, so the game can tint it with the malt's colour."""
    cols = [mat("wg%d" % i, (k, k * .985, k * .95), 0, .75) for i, k in enumerate((.94, .80, .70))]
    r = BR - .008
    cyl((BX, 0, BZ - .05), (BX, 0, BZ + BH - .02), r - .008, cols[1])
    rnd = random.Random(8)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=10, ring_count=6, radius=.0105)
    seed = bpy.context.object
    g.fin(seed, cols[0])
    meshes = []
    for c in cols:
        me = seed.data.copy()
        me.materials.clear()
        me.materials.append(c)
        meshes.append(me)
    bpy.data.objects.remove(seed)
    for i in range(5200):
        if i < 4200:
            a = rnd.uniform(math.pi, 2 * math.pi)
            p = (math.cos(a) * (r - .008), math.sin(a) * (r - .008), rnd.uniform(BZ - .04, BZ + BH - .02))
        else:
            a, d = rnd.uniform(0, 2 * math.pi), r * math.sqrt(rnd.random())
            p = (math.cos(a) * d, math.sin(a) * d, BZ + BH - .02 + .02 * (1 - (d / r) ** 2))
        o = bpy.data.objects.new("k", rnd.choice(meshes))
        o.location = (BX + p[0], p[1], p[2])
        o.rotation_euler = [rnd.uniform(0, 3) for _ in range(3)]
        o.scale = (1.8, .85, .8)
        bpy.context.collection.objects.link(o)


def weigh_front():
    m = mat("clear", (.93, .96, .96), 0, .25)
    m.node_tree.nodes["Principled BSDF"].inputs["Alpha"].default_value = .20
    bpy.ops.mesh.primitive_cylinder_add(vertices=96, radius=BR, depth=BH, end_fill_type="NOTHING", location=(BX, 0, BZ + BH / 2))
    o = bpy.context.object
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_center_median().y > 0], context="FACES")
    bm.to_mesh(o.data)
    g.fin(o, m)
    w = g.white()
    tor((BX, 0, BZ + BH), BR + .003, .010, w)
    # an opaque foot: the grain slides up from behind it
    cyl((BX, 0, BZ), (BX, 0, BZ + .035), BR + .004, w)
    for i in range(1, 6):                 # marks every 5 lb on a 30 lb bucket
        z = BZ + .035 + (BH - .035 - .02) * i / 6
        for a in range(-18, (19 if i % 2 == 0 else 4), 2):
            t = math.radians(-90 + a - 30)
            box((BX + math.cos(t) * (BR + .002), math.sin(t) * (BR + .002), z), (.008, .004, .005), mat("ink", (.20, .30, .36), 0, .5), 0, (0, 0, t + math.pi / 2))
    for s in (-1, 1):
        cyl((BX + s * BR, 0, BZ + BH - .06), (BX + s * (BR + .02), 0, BZ + BH - .06), .018, w)
    tube([(BX - BR - .015, 0, BZ + BH - .06), (BX - BR * .75, -BR * .9, BZ + BH - .15), (BX, -BR - .02, BZ + BH - .19), (BX + BR * .75, -BR * .9, BZ + BH - .15), (BX + BR + .015, 0, BZ + BH - .06)], .005, g.dsteel())


def weigh_bag(part="bag"):
    """Its wide printed front to the player, the open mouth to the left; origin = the bottom lip.
    The grain and the printed band are pictures of their own, tinted with the malt's colour."""
    import bmesh
    h = .40
    body = pillow((.36, 0, h / 2), (.68, h, .18), poly(CLOSE_TAPE), .45, 5, (math.pi / 2, 0, 0))
    band = stripe_of(body, label(CLOSE_TAPE), {0: (-.21, .29), 1: (-.125, -.015), 2: (0, 1)}, (1, 1, 1.015))
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(-.305, 0, 0), plane_no=(-1, 0, 0), clear_outer=True)
    bm.to_mesh(body.data)
    # an ear of barley printed over the band
    ink = mat("ear", (.42, .30, .16), 0, .6)
    y, x = -.097, .40
    cyl((x, y, .205), (x, y, .35), .004, ink)
    for i in range(6):
        for sd in (-1, 1):
            e = sph((x + sd * .015, y, .245 + i * .019), .013, ink, (.55, .3, 1.1))
            e.rotation_euler = (0, sd * .5, 0)
    # rolled-back mouth, and the grain in it
    for i in range(3):
        t = tor((.045 + i * .014, 0, h / 2), .176 + i * .004, .012, hem() if i % 2 else poly(CLOSE_TAPE), (0, math.pi / 2, 0))
        t.scale = (1, .42, 1)
    cols = [mat("wg%d" % i, (k, k * .985, k * .95), 0, .75) for i, k in enumerate((.94, .80, .70))]
    heap = [sph((.045, 0, h / 2), .16, cols[2], (.16, .40, 1))]
    rnd = random.Random(3)
    for i in range(800):
        a, d = rnd.uniform(0, 6.283), math.sqrt(rnd.random())
        k = sph((.040 - .032 * math.sqrt(1 - d * d), math.cos(a) * d * .066, h / 2 + math.sin(a) * d * .162), .0085, cols[i % 3], (1.7, .9, .8))
        k.rotation_euler = [rnd.uniform(0, 3) for _ in range(3)]
        heap.append(k)
    if part == "bag":
        for o in heap + [band]:
            bpy.data.objects.remove(o)
    else:
        only(heap if part == "grain" else [band])


RACK_W, RACK_D, PITCH = 2.30, .46, .40
SACK_X = [(-4.5 + i) * .215 for i in range(10)]
RACK_LEVELS, SACK_SIZE = 3, .7            # as in malt_storage_art.gd


def only(keep):
    """Everything but `keep` becomes a hole in the picture."""
    for o in bpy.data.objects:
        if o.type == "MESH" and o not in keep:
            o.data.materials.clear()
            o.data.materials.append(holdout())


def rack_floor():
    paint = mat("rackgreen", (.17, .33, .28), .2, .45)
    for x in (-1, 1):
        for y in (-1, 1):
            box((x * (RACK_W / 2 - .03), y * (RACK_D / 2 - .03), .06), (.05, .05, .12), paint, .004)
    o = box((0, 0, .72), (RACK_W, RACK_D, 1.24), paint, .02)
    o.visible_camera = False
    return 5.2, 4.4


def rack_shelf(z=0.):
    paint = mat("rackgreen", (.17, .33, .28), .2, .45)
    for i in range(3):
        box((0, (i - 1) * RACK_D * .31, z), (RACK_W - .06, RACK_D * .29, .025), wood(i), .003)
    for y in (-1, 1):
        box((0, y * (RACK_D / 2 - .012), z - .005), (RACK_W, .024, .06), paint, .004)
        for x in (-1, 1):
            box((x * (RACK_W / 2 - .03), y * (RACK_D / 2 - .03), z + PITCH / 2), (.045, .045, PITCH), paint, .004)
    return 2.8, 1.8


def rack_sack(at=(0, 0, 0), band_only=False, m=None):
    x, y, z = at
    pillow((x, y, z + .12), (.29, .30, .24), poly(), .4, 11)
    pillow((x, y, z + .245), (.13, .07, .06), hem(), .2, 4)
    t = tor((x, y, z + .225), .045, .010, stitch())
    b = box((x, y - .149, z + .115), (.17, .012, .10), m or label(), .004, (-.05, 0, 0))
    c = box((x, y - .05, z + .278), (.12, .10, .012), m or label(), .004, (.12, 0, 0))
    if band_only:
        only([b, c])
    return .8, .9


def one_bin(at=(0, 0), band_only=False, m=None):
    x, y = at
    w = mat("tub", (.86, .88, .87), 0, .4)
    cyl((x, y, 0), (x, y, .44), .165, w, .19)
    cyl((x, y, .43), (x, y, .475), .205, mat("lid", (.23, .42, .38), 0, .4), bev=.012)
    tor((x, y, .485), .10, .010, mat("lid2", (.17, .33, .29), 0, .45))
    box((x + .195, y, .43), (.03, .06, .08), g.dsteel(), .006)
    ring = cyl((x, y, .15), (x, y, .29), .1765, m or label(), .1835)
    dot = cyl((x, y, .474), (x, y, .481), .075, m or label())
    if band_only:
        only([ring, dot])
    return 1.0, 1.1


BIN_AT = ((-.24, .22), (.24, .22), (-.24, -.22), (.24, -.22))
SHOW = ((.86, .70, .40), (.70, .36, .14), (.32, .16, .09), (.92, .80, .52), (.55, .24, .10))


def stock_rack():
    """Build Mode's picture of a full rack, put together from its pieces the way the game does it."""
    meta = json.loads((OUT / "meta.json").read_text())
    im = Image.new("RGBA", (round(5.2 * g.PXM), round(4.4 * g.PXM)))

    def put(n, x, y, z, tint=None, size=1.):
        p = Image.open(OUT / f"{n}.png").convert("RGBA")
        if tint:
            p = ImageChops.multiply(p, Image.new("RGBA", p.size, (*[round(c * 255) for c in tint], 255)))
        ax, ay = [v * size for v in meta[n]["anchor"]]
        p = p.resize((round(p.width * size), round(p.height * size)), Image.LANCZOS)
        im.alpha_composite(p, (round(im.width / 2 + x * g.PXM - ax), round(im.height / 2 - y * g.PXM - z * g.UPM - ay)))
    put("rack_floor", 0, 0, 0)
    for lv in range(RACK_LEVELS):
        put("rack_shelf", 0, 0, .14 + lv * PITCH)
        for i, x in enumerate(SACK_X):
            put("rack_sack", x, -.08, .155 + lv * PITCH, None, SACK_SIZE)
            put("rack_sack_band", x, -.08, .155 + lv * PITCH, SHOW[(lv * 2 + i) % 5], SACK_SIZE)
    im.save(g.GEAR / "malt_rack.png")


def malt_bins():
    for i, at in enumerate(BIN_AT):
        one_bin(at, m=mat("show%d" % i, SHOW[i], 0, .6))
    return 2.2, 2.2


def bin_floor():
    for x, y in BIN_AT:
        o = cyl((x, y, 0), (x, y, .47), .17, label(), .20)
        o.visible_camera = False
    return 2.2, 2.2


SILOS = {"small": (.60, 2.3), "medium": (.68, 3.1), "large": (.78, 4.0)}       # radius, height of the straight wall
SILO_Z = .85                                                                # where the wall starts, over the hopper


def silo(size):
    """A corrugated grain bin on legs, with a sight glass slot down its front."""
    r, h = SILOS[size]
    s = mat("zinc", (.80, .83, .85), .75, .42)
    ds = mat("zinc2", (.60, .64, .67), .75, .45)
    red = mat("barnred", (.60, .17, .13), .1, .5)
    cyl((0, 0, .30), (0, 0, SILO_Z), .11, ds, r)
    cyl((0, 0, .16), (0, 0, .32), .10, red)
    cyl((0, 0, SILO_Z), (0, 0, SILO_Z + h), r - .01, s)
    n = round(h / .095)
    for i in range(n + 1):
        tor((0, 0, SILO_Z + h * i / n), r - .008, .020, s)
    for i in range(1, 4):
        tor((0, 0, SILO_Z + h * i / 4), r, .026, ds)
    for i in range(6):
        a = i * math.pi / 3               # none in front of the sight glass
        x, y = math.cos(a) * (r + .015), math.sin(a) * (r + .015)
        box((x, y, (SILO_Z + h) / 2), (.07, .07, SILO_Z + h), ds, .008, (0, 0, a))
        cyl((x, y, 0), (x, y, .05), .09, ds)
    top = SILO_Z + h
    cyl((0, 0, top), (0, 0, top + r * .55), r + .06, red, .13)
    for i in range(12):
        a = i * math.pi / 6
        cyl((math.cos(a) * (r + .05), math.sin(a) * (r + .05), top + .01), (math.cos(a) * .13, math.sin(a) * .13, top + r * .55 + .01), .012, mat("barnred2", (.46, .12, .09), .1, .5))
    cyl((0, 0, top + r * .55), (0, 0, top + r * .55 + .10), .15, ds, bev=.02)
    # ladder up the right side
    a = -.55
    for o in (-.10, .10):
        x, y = math.cos(a) * (r + .07) - math.sin(a) * o, math.sin(a) * (r + .07) + math.cos(a) * o
        cyl((x, y, .3), (x, y, top + .1), .014, g.yellow())
    for i in range(int((top - .4) / .2)):
        z = .45 + i * .2
        p = [(math.cos(a) * (r + .07) - math.sin(a) * o, math.sin(a) * (r + .07) + math.cos(a) * o, z) for o in (-.10, .10)]
        cyl(p[0], p[1], .010, g.yellow())
    box((0, -r - .012, SILO_Z + h / 2), (.27, .05, h * .86), ds, .02)
    box((0, -r - .035, SILO_Z + h / 2), (.19, .02, h * .80), mat("slot", (.10, .11, .12), 0, .5), .004)
    return 4.2, (top + r) * .64 * 2 + 1.6


def gauge(size):
    """The sight glass in picture pixels from the anchor: left, top, width, height."""
    r, h = SILOS[size]
    x, top = -.095 * g.PXM, (r + .045) * g.PXM - (SILO_Z + h * .9) * g.UPM
    return [round(v, 1) for v in (x, top, .19 * g.PXM, h * .80 * g.UPM)]


def light(k=1.):
    sc = bpy.context.scene
    wd = bpy.data.worlds.new("w")
    sc.world = wd
    wd.use_nodes = True
    bg = wd.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (.62, .68, .76, 1)
    bg.inputs[1].default_value = .75 * k
    for e, c, rot, ang in ((3.1, (1, .94, .84), (38, 0, -38), .12), (.9, (.75, .85, 1), (50, 0, 60), .6)):
        li = bpy.data.lights.new("s", "SUN")
        li.energy, li.color, li.angle = e * k, c, ang
        o = bpy.data.objects.new("s", li)
        o.rotation_euler = [math.radians(a) for a in rot]
        bpy.context.collection.objects.link(o)
        if ang > .3:
            li.use_shadow = False


def close_up(n, make, size, centre, elev, shadow):
    """An eye-level picture: `size` metres of the x/z plane around `centre`, no stretching."""
    g.reset()
    make()
    if shadow:
        bpy.ops.mesh.primitive_plane_add(size=30)
        bpy.context.object.is_shadow_catcher = True
    light()
    sc = bpy.context.scene
    cam = bpy.data.cameras.new("c")
    cam.type = "ORTHO"
    cam.ortho_scale = max(size)
    o = bpy.data.objects.new("c", cam)
    bpy.context.collection.objects.link(o)
    sc.camera = o
    up = Vector((0, math.sin(elev), math.cos(elev)))
    o.location = Vector((centre[0], 0, 0)) + up * centre[1] + Vector((0, -math.cos(elev), math.sin(elev))) * 20
    o.rotation_euler = (math.pi / 2 - elev, 0, 0)
    r = sc.render
    r.engine = "CYCLES"
    sc.cycles.samples, sc.cycles.use_denoising = 64, False
    r.threads_mode, r.threads = "FIXED", 1
    r.film_transparent = True
    r.resolution_x, r.resolution_y = [round(v * CLOSE_PXM) for v in size]
    sc.view_settings.view_transform = "Standard"
    r.image_settings.file_format, r.image_settings.color_mode = "PNG", "RGBA"
    r.filepath = str(OUT / f"{n}.png")
    bpy.ops.render.render(write_still=True)


def no_catcher(n, make):
    """Bags lie on each other, so they bring no floor shadow of their own."""
    g.render("drain_" + n, OUT, make)     # build_cellar_gear leaves the shadow floor out for "drain*"
    (OUT / f"drain_{n}.png").replace(OUT / f"{n}.png")


JOBS = {f"pallet_{i}": lambda i=i: g.render(f"pallet_{i}", OUT, lambda: pallet(i)) for i in range(9)}
for deep in (False, True):
    b = "bag_deep" if deep else "bag_wide"
    JOBS[b] = lambda b=b, deep=deep: no_catcher(b, lambda: bag(deep))
    JOBS[b + "_band"] = lambda b=b, deep=deep: no_catcher(b + "_band", lambda: bag(deep, True))
for k, size, band in (("rack_sack", (0, 0, 0), rack_sack), ("bin", (0, 0), one_bin)):
    JOBS[k] = lambda k=k, at=size, f=band: no_catcher(k, lambda: f(at))
    JOBS[k + "_band"] = lambda k=k, at=size, f=band: no_catcher(k + "_band", lambda: f(at, True))
JOBS["rack_shelf"] = lambda: no_catcher("rack_shelf", rack_shelf)
JOBS["rack_floor"] = lambda: g.render("rack_floor", OUT, rack_floor)
JOBS["bin_floor"] = lambda: g.render("bin_floor", OUT, bin_floor)
for size in SILOS:
    JOBS["silo_" + size] = lambda size=size: g.render("silo_" + size, OUT, lambda: silo(size))
# the malt house's own finished-malt pallets (malt_machine_art.gd): two across, three deep
MALTING = g.ROOT / "assets/malting"
SACKS = {"sack_a": (True, .54, .57), "sack_b": (False, .57, .54)}
for k, (deep, ln, wd) in SACKS.items():
    for band in (False, True):
        n = k + "_band" * band
        JOBS[n] = lambda n=n, a=(deep, band, ln, wd, (.11, .22)): no_catcher(n, lambda: bag(*a))
GEAR = {"malt_pallet": lambda: pallet(0), "malt_bins": malt_bins}
for n in GEAR:
    JOBS[n] = lambda n=n: g.render(n, g.GEAR, GEAR[n])
JOBS["grain_scale"] = lambda: g.render("grain_scale", OUT, grain_scale)
WINDOW = ((1.6, 1.2), (0, .52))
JOBS["weigh_back"] = lambda: close_up("weigh_back", weigh_back, *WINDOW, CLOSE_ELEV, True)
JOBS["weigh_grain"] = lambda: close_up("weigh_grain", weigh_grain, *WINDOW, CLOSE_ELEV, False)
JOBS["weigh_front"] = lambda: close_up("weigh_front", weigh_front, *WINDOW, CLOSE_ELEV, False)
BAG_WINDOW = ((.84, .52), (.34, .20))
for n, part in (("weigh_bag", "bag"), ("weigh_bag_band", "band"), ("weigh_bag_grain", "grain")):
    JOBS[n] = lambda n=n, part=part: close_up(n, lambda: weigh_bag(part), *BAG_WINDOW, 0., False)


def trim(n):
    """Cut the empty edge off, and note where the anchor went."""
    p = OUT / f"{n}.png"
    im = Image.open(p).convert("RGBA")
    ax, ay = im.width / 2, im.height / 2
    if n.startswith("weigh_bag"):
        (w, h), (cx, cz) = BAG_WINDOW
        ax, ay = (w / 2 - cx + .035) * CLOSE_PXM, (h / 2 + cz - .03) * CLOSE_PXM
    if not n.startswith("weigh_"):
        x0, y0, x1, y1 = im.getchannel("A").point(lambda a: 255 if a > 3 else 0).getbbox()
        im = im.crop((x0, y0, x1, y1))
        im.save(p)
        ax, ay = ax - x0, ay - y0
    out = {"w": im.width, "h": im.height, "anchor": [round(ax, 2), round(ay, 2)]}
    if n.startswith("silo_"):
        out["gauge"] = gauge(n[5:])
    return out


def ship_sacks():
    """Cut each malt house sack and its stripe to the same frame, and note the anchor there."""
    path = MALTING / "malt_equipment_meta.json"
    meta = json.loads(path.read_text())
    for k in SACKS:
        im = Image.open(OUT / f"{k}.png")
        box_ = im.getchannel("A").point(lambda a: 255 if a > 3 else 0).getbbox()
        for n in (k, k + "_band"):
            Image.open(OUT / f"{n}.png").crop(box_).save(MALTING / f"{n}.png")
            (OUT / f"{n}.png").unlink()
        meta[k] = {"w": box_[2] - box_[0], "h": box_[3] - box_[1],
                   "anchor": [round(im.width / 2 - box_[0], 2), round(im.height / 2 - box_[1], 2)]}
    path.write_text(json.dumps(meta, indent=1) + "\n" * path.read_text().endswith("\n"))


def job(n):
    """Each picture gets its own Blender: a forked one hangs."""
    subprocess.run([sys.executable, __file__, "--one", n], check=True, stdout=subprocess.DEVNULL)
    return n, None if n in GEAR or n.startswith("sack_") else trim(n)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    if sys.argv[1:2] == ["--one"]:
        JOBS[sys.argv[2]]()
        sys.exit()
    path = OUT / "meta.json"
    meta = json.loads(path.read_text()) if path.exists() else {}
    with ThreadPoolExecutor(4) as pool:
        meta.update((n, m) for n, m in pool.map(job, sys.argv[1:] or list(JOBS)) if m)
    path.write_text(json.dumps(dict(sorted(meta.items())), indent=1) + "\n")
    if not sys.argv[1:] or any(n.startswith("rack") for n in sys.argv[1:]):
        stock_rack()
    if not sys.argv[1:] or any(n.startswith("sack_") for n in sys.argv[1:]):
        ship_sacks()                      # give all four sack_* names together
