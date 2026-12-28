"""Vector Aero: gives the car a real cabin, so its windows can be see-through like the rest of the fleet's.

Reads the car as it was exported from nsx.blend, cuts the cabin out of the solid body, lines the hole, builds the
seats, dash and the rest of the inside, and tucks the white shine behind the glass. Outside it only opens the
back window and the air intakes behind the doors.
It must start from the car WITHOUT a cabin (it refuses to run twice):

    git show a570e13:assets/vehicles/vector_aero.glb > solid.glb
    blender --background --factory-startup --python tools/blender/build_vector_cabin.py -- solid.glb assets/vehicles/vector_aero.glb

Axes: nose = +X, left = +Y, up = +Z, metres. Shapes are drawn for the left side and mirrored where it says so.
The game reads the material names (delivery_van_3d.gd): "glass" is see-through, "chrome" is mirror, "outline" is
flat black, and nothing here may be called "paint". No object name may contain "wheel", "tire", "tyre" or "rim".
"""
import math
import sys

import bpy  # first: it makes bmesh and mathutils importable
import bmesh
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

SRC, OUT = sys.argv[sys.argv.index("--") + 1:][:2]

# ── The numbers worth playing with ───────────────────────────────────────────
HOLE = [(-.585, .700), (.450, .700), (.545, .690), (.585, .500), (.605, .250)]    # left half, seen from above (x, y)
FLOOR = .20
SEAT_Y, SEAT_HALF = .355, .225
LEAN = -8                                            # degrees the seat backs tip rearward
SHINE_BEHIND = .012
WALL_LEAN = .19                                      # the wall behind the seats: metres forward per metre up
INK = .007
VENT = [(.816, .884), (.816, 1.128), (.648, 1.128), (.780, .884)]                # left air intake behind the door glass (y, z)
VENT_DEPTH, SLATS = .045, 6
NEW = {                                              # colour, metallic, roughness
    "nsx_carpet": ((.030, .030, .036), 0, .95), "nsx_seat_black": ((.055, .055, .065), 0, .8),
    "nsx_seat_teal": ((.0, .36, .38), 0, .8), "nsx_seat_purple": ((.24, .07, .44), 0, .8),
    "nsx_radio": ((.02, .30, .32), 0, .5)}

bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete()
bpy.ops.import_scene.gltf(filepath=SRC)
if "CabinTub" in bpy.data.objects:
    raise SystemExit("this car already has its cabin: start from the solid one (see the top of this file)")
MAT = {m.name: m for m in bpy.data.materials}
for name, (rgb, metal, rough) in NEW.items():
    m = MAT[name] = bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*rgb, 1)
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
p = MAT["nsx_glass"].node_tree.nodes["Principled BSDF"]          # the fleet's glass
p.inputs["Base Color"].default_value = (.02, .03, .035, 1)
p.inputs["Alpha"].default_value = .3
MAT["nsx_glass"].surface_render_method = "BLENDED"


def world_tree(ob):
    return BVHTree.FromPolygons([ob.matrix_world @ v.co for v in ob.data.vertices], [list(p.vertices) for p in ob.data.polygons])


def inside(poly, x, y):
    hit = False
    for (x0, y0), (x1, y1) in zip(poly, poly[1:] + poly[:1]):
        if (y0 > y) != (y1 > y) and x < x0 + (y - y0) * (x1 - x0) / (y1 - y0):
            hit = not hit
    return hit


hole = HOLE + [(.612, 0)] + [(x, -y) for x, y in HOLE][::-1]

# ── The body: slice round the hole, then lift the middle out ─────────────────
body = bpy.data.objects["Body"]
me = body.data
painted = [list(p.vertices) for p in me.polygons if me.materials[p.material_index].name == "nsx_paint_white"]
skin = BVHTree.FromPolygons([body.matrix_world @ v.co for v in me.vertices], painted)


def deck(x, y):
    """Height of the painted body at a spot, before the cut."""
    return skin.ray_cast(Vector((x, y, 2)), Vector((0, 0, -1)))[0].z


def cut(ob, pick, planes, drop):
    """Slice the faces `pick` chooses along `planes` (point, normal), then remove the ones `drop` chooses."""
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    keep = bm.loops.layers.float_vector.new("old_normal")        # the exported shading, put back afterwards
    bm.transform(ob.matrix_world)                                # (undone below)
    bm.normal_update()
    bm.faces.ensure_lookup_table()
    for f in bm.faces:
        for l, i in zip(f.loops, me.polygons[f.index].loop_indices):
            l[keep] = me.corner_normals[i].vector
    for point, normal in planes:
        fs = [f for f in bm.faces if pick(f)]
        geom = fs + list({e for f in fs for e in f.edges}) + list({v for f in fs for v in f.verts})
        bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=point, plane_no=normal)
    gone = [f for f in bm.faces if pick(f) and drop(f.calc_center_median())]
    print(ob.name, "faces cut out:", len(gone))
    bmesh.ops.delete(bm, geom=gone, context="FACES")
    normals = [l[keep].normalized() for f in bm.faces for l in f.loops]
    bm.loops.layers.float_vector.remove(keep)
    bm.transform(ob.matrix_world.inverted())
    bm.to_mesh(me)
    bm.free()
    me.normals_split_custom_set(normals)


def over_cabin(f):
    """Paint, and its ink shell, lying where the cabin goes."""
    return (min(v.co.z for v in f.verts) > .70 and abs(f.normal.z) > .6
            and min(v.co.x for v in f.verts) < .75 and max(v.co.x for v in f.verts) > -.65)


hole3 = [Vector((x, y, deck(x, y))) for x, y in hole]
cut(body, over_cabin, [((x0, y0, 0), (y1 - y0, x0 - x1, 0)) for (x0, y0), (x1, y1) in zip(hole, hole[1:] + hole[:1])],
    lambda c: inside(hole, c.x, c.y))

# ── The back window: the old pane was stuck on a solid wall ──────────────────
wall = bpy.data.objects["CabBackWall"]
wall_tree = world_tree(wall)
pane = [(.46, .94), (.40, 1.10), (-.40, 1.10), (-.46, .94)]      # (y, z), as the old pane
cut(wall, lambda f: abs(f.normal.x) > .5, [((0, y0, z0), (0, z1 - z0, y0 - y1)) for (y0, z0), (y1, z1) in zip(pane, pane[1:] + pane[:1])],
    lambda c: inside(pane, c.y, c.z))


def wall_x(z, front):
    side = 1 if front else -1
    return wall_tree.ray_cast(Vector((side * 3, .7, .90)), Vector((-side, 0, 0)))[0].x + (z - .90) * WALL_LEAN


def on_wall(y, z, t):
    """t = 0 on the engine side of the wall, 1 on the cabin side."""
    return Vector((wall_x(z, False) * (1 - t) + wall_x(z, True) * t, y, z))


for v in bpy.data.objects["BackGlass"].data.vertices:            # now it leans with the wall, inside the opening
    v.co = on_wall(v.co.y, v.co.z, .5)
bpy.data.objects.remove(bpy.data.objects["Interior"])            # two blocks that hid behind the solid glass


# ── Shapes ───────────────────────────────────────────────────────────────────
class Part:
    def __init__(self, name):
        self.name, self.verts, self.faces, self.mats = name, [], [], []

    def add(self, vs, fs, material):
        n = len(self.verts)
        self.verts += [Vector(v) for v in vs]
        self.faces += [[n + i for i in f] for f in fs]
        self.mats += [material] * len(fs)

    def box(self, lo, hi, material, bevel=.0, turn=0.0, about=None):
        """A box from corner to corner, tipped `turn` degrees about a sideways axis through `about`."""
        lo, hi = Vector(lo), Vector(hi)
        mid = (lo + hi) / 2
        b = bmesh.new()
        bmesh.ops.create_cube(b, size=1)
        bmesh.ops.transform(b, matrix=Matrix.Diagonal((*(hi - lo), 1)), verts=b.verts)
        if bevel:
            bmesh.ops.bevel(b, geom=b.edges[:], offset=bevel, segments=2, affect="EDGES", profile=.5)
        about = Vector(about) if about else mid
        spin = Matrix.Rotation(math.radians(turn), 3, "Y")
        b.verts.index_update()
        self.add([about + spin @ (v.co + mid - about) for v in b.verts], [[v.index for v in f.verts] for f in b.faces], material)
        b.free()

    def rings(self, rs, material, closed=False, caps=True):
        s, n = len(rs[0]), len(rs)
        fs = [[i * s + k, i * s + (k + 1) % s, (i + 1) % n * s + (k + 1) % s, (i + 1) % n * s + k]
              for i in range(n if closed else n - 1) for k in range(s)]
        if caps and not closed:
            fs += [list(range(s))[::-1], [(n - 1) * s + k for k in range(s)]]
        self.add([v for r in rs for v in r], fs, material)

    def tube(self, pts, r, material, closed=False, seg=8):
        pts, n, rs = [Vector(p) for p in pts], len(pts), []
        for i in range(n):
            a = pts[i - 1] if closed or i else pts[i]
            b = pts[(i + 1) % n] if closed or i < n - 1 else pts[i]
            t = (b - a).normalized()
            u = t.cross(Vector((0, 0, 1)) if abs(t.z) < .95 else Vector((1, 0, 0))).normalized()
            w = u.cross(t)
            rs.append([pts[i] + (u * math.cos(k * math.tau / seg) + w * math.sin(k * math.tau / seg)) * r for k in range(seg)])
        self.rings(rs, material, closed)

    def disc(self, at, r, thick, axis, material, seg=16):
        """A round thing facing along `axis`."""
        axis = Vector(axis).normalized()
        u = axis.cross(Vector((0, 1, 0))).normalized()
        w = axis.cross(u)
        self.rings([[Vector(at) + axis * d + (u * math.cos(k * math.tau / seg) + w * math.sin(k * math.tau / seg)) * r
                     for k in range(seg)] for d in (0, thick)], material)

    def ball(self, at, r, material):
        b = bmesh.new()
        bmesh.ops.create_uvsphere(b, u_segments=12, v_segments=8, radius=r)
        b.verts.index_update()
        self.add([v.co + Vector(at) for v in b.verts], [[v.index for v in f.verts] for f in b.faces], material)
        b.free()

    def build(self, outline=False, tidy=True):
        m = bpy.data.meshes.new(self.name)
        m.from_pydata(self.verts, [], self.faces)
        used = list(dict.fromkeys(self.mats))
        for u in used:
            m.materials.append(MAT[u])
        for p, u in zip(m.polygons, self.mats):
            p.material_index = used.index(u)
        b = bmesh.new()
        b.from_mesh(m)
        if tidy:
            bmesh.ops.recalc_face_normals(b, faces=b.faces)
        if outline:                                  # the house ink line: a fatter copy, turned inside out
            m.materials.append(MAT["nsx_outline"])
            b.normal_update()
            faces = list(b.faces)
            shell = {v: b.verts.new(v.co + v.normal * INK * min(v.calc_shell_factor(), 1.6)) for v in list(b.verts)}
            for f in faces:
                b.faces.new([shell[v] for v in f.verts][::-1]).material_index = len(used)
        b.to_mesh(m)
        b.free()
        m.shade_smooth()
        m.set_sharp_from_angle(angle=math.radians(38))
        ob = bpy.data.objects.new(self.name, m)
        bpy.context.collection.objects.link(ob)
        return ob


# ── The tub: walls and floor under the hole, and a black lip that hides the cut edge ─
tub = Part("CabinTub")
low = [Vector((p.x * .97, p.y * .97, FLOOR)) for p in hole3]
n = len(hole3)
tub.add(hole3 + low, [[(i + 1) % n, i, n + i, n + (i + 1) % n] for i in range(n)], "nsx_interior")
tub.add(low, [list(range(n))[::-1]], "nsx_carpet")
lip = []
for p in hole3:
    out = Vector((p.x, p.y, 0)).normalized() * .012
    lip.append([p + out + Vector((0, 0, .001)), p + out + Vector((0, 0, .007)), p - out + Vector((0, 0, .007)), p - out - Vector((0, 0, .02))])
tub.rings(lip, "nsx_trim_black", closed=True)

tub.rings([[on_wall(y, z, t) for y, z in pane] for t in (0, 1)], "nsx_roof_black", caps=False)       # the sides of the opening
tub.tube([on_wall(y, z, -.05) for y, z in pane], .006, "nsx_ink", closed=True)

# ── Dash: one long shape from door to door that reaches the foot of the windscreen ─
inner = Part("Interior")
FOOT = [(-.69, .552), (-.50, .606), (-.25, .630), (0, .637), (.25, .630), (.50, .606), (.69, .552)]    # (y, x) just behind the glass
inner.rings([[(x, y, .778), (.47, y, .800), (.39, y, .796), (.345, y, .765), (.335, y, .690), (.375, y, .600), (.50, y, .580), (x, y, .60)]
             for y, x in FOOT], "nsx_interior")
inner.box((.325, -.60, .700), (.345, -.16, .712), "nsx_seat_teal")                    # a stripe over the glovebox
for y in (-.62, -.17, .13, .62):                                                      # air vents
    inner.box((.322, y - .045, .722), (.350, y + .045, .758), "nsx_trim_black", .006)

# Gauges under a hood, in front of the driver
inner.box((.285, SEAT_Y - .165, .765), (.45, SEAT_Y + .165, .842), "nsx_trim_black", .022)
for dy, r in ((-.062, .030), (.062, .030), (0, .016), (-.122, .014), (.122, .014)):
    inner.disc((.286, SEAT_Y + dy, .803), r, .006, (-1, 0, 0), "nsx_plate")
    inner.box((.276, SEAT_Y + dy - .002, .803), (.281, SEAT_Y + dy + .002, .803 + r * .8), "nsx_seat_purple")

# Centre stack running down into the console between the seats
stack = [((.36, .775), .105), ((.27, .690), .100), ((.17, .530), .090), ((.10, .455), .085), ((-.20, .430), .080), ((-.52, .440), .080)]
inner.rings([[(x, -w, z), (x, w, z), (x + (.05 if x > .1 else 0), w, FLOOR), (x + (.05 if x > .1 else 0), -w, FLOOR)] for (x, z), w in stack], "nsx_interior")
slope = math.degrees(math.atan2(.160, .10))
for up, h, material in ((.045, .020, "nsx_radio"), (.005, .014, "nsx_trim_black"), (-.030, .014, "nsx_trim_black")):
    at = Vector((.217, 0, .612)) + Vector((.10, 0, .160)).normalized() * up
    inner.box(at - Vector((h, .070, .006)), at + Vector((h, .070, .006)), material, turn=-slope)
inner.box((-.06, -.045, .435), (.05, .045, .452), "nsx_trim_black", .008)             # shifter: boot, stick, white ball
inner.tube([(0, 0, .45), (-.012, 0, .555)], .008, "nsx_chrome")
inner.ball((-.014, 0, .570), .024, "nsx_plate")
inner.box((-.33, .012, .43), (-.10, .038, .462), "nsx_seat_black", .008, turn=6)      # handbrake
inner.box((-.52, -.075, .435), (-.34, .075, .475), "nsx_seat_black", .014)            # armrest

# ── Steering ring (its axis tips up toward the driver) ───────────────────────
hub, tip = Vector((.200, SEAT_Y, .735)), Matrix.Rotation(math.radians(-22), 3, "Y")
R = .165
inner.tube([hub + tip @ Vector((0, math.cos(k * math.tau / 24) * R, math.sin(k * math.tau / 24) * R)) for k in range(24)],
           .0135, "nsx_seat_black", closed=True)
for a in (0, math.pi, -math.pi / 2):
    inner.tube([hub, hub + tip @ Vector((0, math.cos(a) * R, math.sin(a) * R))], .011, "nsx_engine_alu")
inner.disc(hub + tip @ Vector((.012, 0, 0)), .045, .030, tip @ Vector((-1, 0, 0)), "nsx_seat_black")
inner.disc(hub + tip @ Vector((-.018, 0, 0)), .016, .004, tip @ Vector((-1, 0, 0)), "nsx_seat_purple")
inner.tube([hub, (.36, SEAT_Y, .67)], .026, "nsx_trim_black")

# ── Two bucket seats, black with teal and purple inserts like the stripe outside ─
for y in (SEAT_Y, -SEAT_Y):
    pivot = (-.36, y, .36)
    w = SEAT_HALF
    inner.box((-.42, y - w, .22), (.09, y + w, .375), "nsx_seat_black", .035)
    for s in (1, -1):                                # raised sides hold you in
        inner.box((-.38, y + s * (w - .035) - .035, .33), (.08, y + s * (w - .035) + .035, .425), "nsx_seat_black", .028, turn=-4)
        inner.box((-.42, y + s * (w - .040) - .038, .40), (-.27, y + s * (w - .040) + .038, .84), "nsx_seat_black", .032, LEAN, pivot)
    inner.box((-.34, y - .140, .36), (.075, y + .140, .392), "nsx_seat_teal", .012)
    inner.box((-.46, y - w + .015, .34), (-.34, y + w - .015, .90), "nsx_seat_black", .045, LEAN, pivot)
    inner.box((-.36, y - .140, .42), (-.322, y + .140, .82), "nsx_seat_teal", .012, LEAN, pivot)
    for dy in (-.05, .05):
        inner.box((-.33, y + dy - .012, .37), (.078, y + dy + .012, .397), "nsx_seat_purple", .003)
        inner.box((-.35, y + dy - .012, .43), (-.317, y + dy + .012, .81), "nsx_seat_purple", .003, LEAN, pivot)
    inner.box((-.45, y - .115, .87), (-.355, y + .115, 1.045), "nsx_seat_black", .035, LEAN, pivot)
    inner.box((-.37, y - .070, .915), (-.348, y + .070, 1.005), "nsx_seat_teal", .010, LEAN, pivot)

# ── Doors and mirror ─────────────────────────────────────────────────────────
for s in (1, -1):
    def door(x0, x1, y0, y1, z0, z1, material, bevel):
        inner.box((x0, min(s * y0, s * y1), z0), (x1, max(s * y0, s * y1), z1), material, bevel)
    door(-.34, .30, .635, .705, .545, .610, "nsx_seat_black", .018)                   # armrest
    door(-.30, .26, .672, .702, .640, .720, "nsx_seat_teal", .008)                    # cloth panel
    door(.12, .22, .650, .690, .735, .750, "nsx_chrome", .005)                        # handle
inner.box((.045, -.105, 1.055), (.070, .105, 1.105), "nsx_trim_black", .010)
inner.tube([(.065, 0, 1.09), (.120, 0, 1.098)], .007, "nsx_trim_black")

tub.build(tidy=False)
inner.build(outline=True)

# ── Air intakes: slatted openings in the front of each buttress, feeding the engine ─
def vent_x(z):
    return -.58 + (z - .80) * .05 / .36              # the panel leans forward


vents = Part("AirIntakes")
for s in (1, -1):
    poly = [(s * y, z) for y, z in VENT]
    cut(bpy.data.objects["RearDetails"], lambda f: abs(f.normal.x) > .9 and all(-.60 < v.co.x < -.51 and v.co.y * s > 0 for v in f.verts),
        [((0, y0, z0), (0, z1 - z0, y0 - y1)) for (y0, z0), (y1, z1) in zip(poly, poly[1:] + poly[:1])],
        lambda c: inside(poly, c.y, c.z))
    edge = [Vector((vent_x(z), y, z)) for y, z in poly]
    deep = [p - Vector((VENT_DEPTH, 0, 0)) for p in edge]
    vents.rings([edge, deep], "nsx_ink", caps=False)
    vents.add(deep, [[0, 1, 2, 3]], "nsx_ink")
    vents.tube([p + Vector((.002, 0, 0)) for p in edge], .008, "nsx_trim_black", closed=True)
    (y_out, z0), z1 = VENT[0], VENT[1][1]
    for i in range(SLATS):
        z = z0 + (z1 - z0) * (i + .5) / SLATS
        y_in = VENT[3][0] + (VENT[2][0] - VENT[3][0]) * (z - z0) / (z1 - z0)
        x = vent_x(z)
        vents.rings([[(x, s * y, z - .009), (x, s * y, z - .002), (x - .032, s * y, z + .017), (x - .032, s * y, z + .010)]
                     for y in (y_in, y_out)], "nsx_mesh_grey")
vents.build()

# ── The shine: from just in front of the glass to just behind it ─────────────
shine = bpy.data.objects["GlassShine"]
panes = [world_tree(bpy.data.objects[k]) for k in ("Windshield", "SideGlass_L", "SideGlass_R", "BackGlass")]
cabin = Vector((0, 0, .80))
for v in shine.data.vertices:
    at, normal = min((t.find_nearest(shine.matrix_world @ v.co) for t in panes), key=lambda h: h[3])[:2]
    if normal.dot(cabin - at) < 0:
        normal = -normal
    v.co = shine.matrix_world.inverted() @ (at + normal * SHINE_BEHIND)

bpy.context.view_layer.update()
for name in ("CabinTub", "Interior"):
    pts = [v.co for v in bpy.data.objects[name].data.vertices]
    print(name, [(round(min(p[i] for p in pts), 3), round(max(p[i] for p in pts), 3)) for i in range(3)], len(bpy.data.objects[name].data.polygons))
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True)
