"""Scoobaru STu: gives the flat nose real depth.

Reads the car as it was exported from wrx.blend, pushes the bumper and the middle of the nose forward, cuts real
holes for the headlights, grille, lower intake and fog lamps, and builds the parts that sit inside them.
Everything behind the nose is left alone. It must start from the FLAT car (it refuses to run twice):

    git show b557d0d:assets/vehicles/scoobaru_stu.glb > flat.glb
    blender --background --factory-startup --python tools/blender/build_scoobaru_nose.py -- flat.glb assets/vehicles/scoobaru_stu.glb

Axes: nose = +X, up = +Z, metres. Shapes below are (y, z) outlines seen from the front, left side only (mirrored).
The game reads the material names (delivery_van_3d.gd): "paint" can be repainted, "headlight"/"foglight" glow,
"chrome" is mirror, "outline"/"_ink" flat black. No object name may contain "wheel", "tire", "tyre" or "rim".
"""
import math
import sys

import bpy  # first: it makes bmesh and mathutils importable
import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree

SRC, OUT = sys.argv[sys.argv.index("--") + 1:][:2]

# ── The numbers worth playing with ───────────────────────────────────────────
# How far the nose is pushed forward at each height: (z, metres)
BUMPER = [(.25, .02), (.36, .06), (.40, .095), (.60, .10), (.655, .085), (.70, 0), (1.1, 0)]    # a shelf under the lamps
SNOUT = [(.25, .02), (.36, .06), (.40, .095), (.55, .10), (.75, .06), (.90, .015), (.95, 0), (1.1, 0)]  # leans, round the grille
SNOUT_Y, SNOUT_EDGE = .40, .46                       # the snout blends into the bumper shelf between these
LAMP = [(.425, .800), (.47, .850), (.62, .897), (.81, .905), (.835, .85), (.80, .770), (.53, .760)]
POD = [(.625, .580), (.79, .580), (.832, .50), (.79, .410), (.655, .400)]     # fog lamp pods in the corners
GRILLE = [(.30, .912), (.385, .775), (.255, .562)]                            # right half is mirrored
INTAKE = [(.50, .520), (.565, .385)]
LAMP_DEPTH, POD_DEPTH, GRILLE_DEPTH, INTAKE_DEPTH = .10, .15, .075, .13
LIP_FORWARD, STRAP_FORWARD = .05, .07                # the black lip and the tow strap follow the bumper out
INK = .0085


def lerp(table, z):
    for (z0, a), (z1, b) in zip(table, table[1:]):
        if z <= z1:
            return a + (b - a) * max(0, min(1, (z - z0) / (z1 - z0)))
    return table[-1][1]


def push(p):
    """How far a point of the old nose moves forward."""
    facing = max(0, min(1, (p.x - 2.08) / .15))      # nothing behind the corner of the nose moves
    if facing == 0:
        return 0
    side = max(0, min(1, (abs(p.y) - SNOUT_Y) / (SNOUT_EDGE - SNOUT_Y)))
    d = lerp(SNOUT, p.z) * (1 - side) + lerp(BUMPER, p.z) * side
    return d * facing * (1 - .35 * min(1, abs(p.y) / .8) ** 2)      # bowed, seen from above


def both(poly):
    return [poly, [(-y, z) for y, z in poly][::-1]]


def across(half):
    return half + [(-y, z) for y, z in half][::-1]


def inside(poly, y, z):
    hit = False
    for (y0, z0), (y1, z1) in zip(poly, poly[1:] + poly[:1]):
        if (z0 > z) != (z1 > z) and y < y0 + (z - z0) * (y1 - y0) / (z1 - z0):
            hit = not hit
    return hit


def dense(poly, step=.02, closed=True):
    out = []
    for a, b in zip(poly, poly[1:] + poly[:1] if closed else poly[1:]):
        n = max(1, round(math.dist(a, b) / step))
        out += [(a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n) for i in range(n)]
    return out if closed else out + [poly[-1]]


def scaled(poly, k):
    cy, cz = sum(p[0] for p in poly) / len(poly), sum(p[1] for p in poly) / len(poly)
    return [(cy + (y - cy) * k, cz + (z - cz) * k) for y, z in poly]


OPENINGS = ([(p, LAMP_DEPTH) for p in both(LAMP)] + [(p, POD_DEPTH) for p in both(POD)]
            + [(across(GRILLE), GRILLE_DEPTH), (across(INTAKE), INTAKE_DEPTH)])

bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete()
bpy.ops.import_scene.gltf(filepath=SRC)
if "NoseParts" in bpy.data.objects:
    raise SystemExit("this car already has the new nose: start from the flat one (see the top of this file)")
MAT = {m.name: m for m in bpy.data.materials}

# ── The body: slice, push, cut ───────────────────────────────────────────────
body = bpy.data.objects["Body"]
me = body.data
slot = {m.name: i for i, m in enumerate(me.materials)}
bm = bmesh.new()
bm.from_mesh(me)
bm.transform(body.matrix_world)                      # (undone below)
keep = bm.loops.layers.float_vector.new("old_normal")
bm.faces.ensure_lookup_table()
for f in bm.faces:
    for l, i in zip(f.loops, me.polygons[f.index].loop_indices):
        l[keep] = me.corner_normals[i].vector


def nose_faces(y0=-9, y1=9, z0=-9, z1=9):
    out = []
    for f in bm.faces:
        if f.calc_center_median().x > 1.95 and max(v.co.x for v in f.verts) > 2.08:
            ys, zs = [v.co.y for v in f.verts], [v.co.z for v in f.verts]
            if max(ys) > y0 and min(ys) < y1 and max(zs) > z0 and min(zs) < z1:
                out.append(f)
    return out


def slice_nose(point, normal, box=()):
    fs = nose_faces(*box)
    geom = fs + list({e for f in fs for e in f.edges}) + list({v for f in fs for v in f.verts})
    bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=point, plane_no=normal)


for y in [SNOUT_Y, SNOUT_EDGE] + [.08 * i for i in range(12) if abs(.08 * i - .43) > .05]:
    for s in {y, -y}:
        slice_nose((0, s, 0), (0, 1, 0))
for z in sorted({round(z, 3) for z, _ in BUMPER + SNOUT if .25 < z < 1} | {.30, .50, .80, .85}):
    slice_nose((0, 0, z), (0, 0, 1))
for poly, _ in OPENINGS:
    ys, zs = [p[0] for p in poly], [p[1] for p in poly]
    for (y0, z0), (y1, z1) in zip(poly, poly[1:] + poly[:1]):
        slice_nose((0, y0, z0), (0, z1 - z0, y0 - y1), (min(ys), max(ys), min(zs), max(zs)))

moved = set()
for v in bm.verts:
    d = push(v.co)
    if d > 1e-6:
        v.co.x += d
        moved.add(v)

skin = [f for f in nose_faces() if f.material_index == slot["wrx_paint_blue"] and f.normal.x > -.2]
tree = BVHTree.FromPolygons([v.co.copy() for f in skin for v in f.verts],
                            [list(range(n, n + len(f.verts))) for n, f in
                             zip([sum(len(g.verts) for g in skin[:i]) for i in range(len(skin))], skin)])


def surf(y, z):
    hit = tree.ray_cast(Vector((4, y, z)), Vector((-1, 0, 0)))[0]
    return hit.x if hit else tree.find_nearest(Vector((2.2, y, z)))[0].x


floors, gone = [], []
for f in nose_faces():
    c = f.calc_center_median()
    for poly, depth in OPENINGS:
        if inside(poly, c.y, c.z):
            gone.append(f)
            if f.material_index == slot["wrx_paint_blue"]:
                floors.append([v.co - Vector((depth, 0, 0)) for v in f.verts])
            break
bmesh.ops.delete(bm, geom=gone, context="FACES")

changed = {f for f in bm.faces if any(v in moved for v in f.verts)}
bm.normal_update()
normals = []
for f in bm.faces:
    for l in f.loops:
        if f in changed:                             # new shape: smooth across soft bends, crisp on creases
            near = [g.normal * g.calc_area() for g in l.vert.link_faces
                    if g.material_index == f.material_index and g.normal.dot(f.normal) > .85]
            normals.append(sum(near, Vector()).normalized() if near else f.normal.copy())
        else:
            normals.append(l[keep].normalized())
    f.smooth = True
bm.loops.layers.float_vector.remove(keep)
bm.transform(body.matrix_world.inverted())
bm.to_mesh(me)
bm.free()
me.normals_split_custom_set(normals)


# ── Parts ────────────────────────────────────────────────────────────────────
verts, faces, mats = {}, {}, {}


def add(ob, vs, fs, material):
    n = len(verts.setdefault(ob, []))
    verts[ob] += [Vector(v) for v in vs]
    for f in fs:
        faces.setdefault(ob, []).append([n + i for i in f])
        mats.setdefault(ob, []).append(material)


def rings(ob, rs, material, closed=False, cap=False):
    s, n = len(rs[0]), len(rs)
    fs = [[i * s + k, i * s + (k + 1) % s, (i + 1) % n * s + (k + 1) % s, (i + 1) % n * s + k]
          for i in range(n if closed else n - 1) for k in range(s)]
    if cap:
        fs += [list(range(s))[::-1], [(n - 1) * s + k for k in range(s)]]
    add(ob, [v for r in rs for v in r], fs, material)


def tube(ob, pts, r, material, closed=False, seg=6):
    pts, n, rs = [Vector(p) for p in pts], len(pts), []
    for i in range(n):
        a = pts[i - 1] if closed or i else pts[i]
        b = pts[(i + 1) % n] if closed or i < n - 1 else pts[i]
        t = (b - a).normalized()
        u = t.cross(Vector((1, 0, 0))).normalized()
        w = u.cross(t)
        rs.append([pts[i] + (u * math.cos(k * math.tau / seg) + w * math.sin(k * math.tau / seg)) * r for k in range(seg)])
    rings(ob, rs, material, closed, not closed)


def lathe(ob, x, y, z, profile, material, seg=20):
    """(forward, radius) points spun round a lamp's axis; ends are capped."""
    rings(ob, [[(x + dx, y + r * math.cos(k * math.tau / seg), z + r * math.sin(k * math.tau / seg)) for k in range(seg)]
               for dx, r in profile], material, cap=True)


def on_nose(poly, dx=0.0, **kw):
    return [(surf(y, z) + dx, y, z) for y, z in dense(poly, **kw)]


for vs in floors:
    add("NoseParts", vs, [list(range(len(vs)))], "wrx_grille")
for poly, depth in OPENINGS:                         # the sides of each hole
    rings("NoseParts", [on_nose(poly), on_nose(poly, -depth)], "wrx_trim_black")
    tube("PanelLines", on_nose(poly), INK, "wrx_ink", closed=True)


def honeycomb(poly, depth, size=.030, bar=.0055, thick=.014):
    """Open six-sided cells standing in front of the black back wall. Cells run on behind the edge of the hole."""
    h, side = size * math.sqrt(3) / 2, max(p[0] for p in poly)
    for row in range(-14, 15):
        for col in range(-14, 15):
            y, z = col * size * 1.5, (sum(p[1] for p in poly) / len(poly)) + row * 2 * h + (h if col % 2 else 0)
            corners = [(y + size * math.cos(k * math.pi / 3), z + size * math.sin(k * math.pi / 3)) for k in range(6)]
            if not any(inside(poly, *c) for c in corners):
                continue
            xs = [surf(max(-side, min(side, cy)), cz) - depth for cy, cz in corners]      # follows the bend of the nose
            ring = lambda r, dx: [(xs[k] + dx, y + r * math.cos(k * math.pi / 3), z + r * math.sin(k * math.pi / 3)) for k in range(6)]
            r0, r1 = size - bar, size
            rings("NoseParts", [ring(r0, -thick), ring(r0, 0)], "wrx_grille")          # dark sides, so it reads as holes
            rings("NoseParts", [ring(r0, 0), ring(r1, 0)], "wrx_grille_mesh")


# Grille: a thick chrome frame standing proud, honeycomb set back inside it, the badge on the honeycomb
frame = across(GRILLE)
hole = scaled(frame, .87)
n_side = 14


def loop(poly, dx):
    pts = [(a[0] + (b[0] - a[0]) * i / n_side, a[1] + (b[1] - a[1]) * i / n_side)
           for a, b in zip(poly, poly[1:] + poly[:1]) for i in range(n_side)]
    return [(surf(y, z) + dx, y, z) for y, z in pts]


rings("NoseParts", [loop(frame, -.01), loop(scaled(frame, .985), .026), loop(scaled(frame, .90), .030), loop(hole, .016),
                    loop(hole, -.06)], "wrx_chrome")
tube("PanelLines", loop(hole, .016), .005, "wrx_ink", closed=True)
honeycomb(hole, .030)

# Lower intake: two blades in front, honeycomb deep behind them
mouth = across(INTAKE)
honeycomb(mouth, .085)
for z in (.430, .476):
    half = .565 - (z - .385) * .48 + .01
    rows = [(surf(half * k / 8, z) - .02, half * k / 8, z) for k in range(-8, 9)]
    rings("NoseParts", [[(x, y, z - .006), (x, y, z + .006), (x - .05, y, z + .010), (x - .05, y, z - .002)] for x, y, z in rows],
          "wrx_trim_black", cap=True)

for s in (1, -1):
    # Headlights: two projectors and a hooked light bar, deep in a black housing
    for y, z, r in ((.575, .815, .034), (.695, .828, .037)):
        x = surf(s * y, z) - .035
        lathe("NoseParts", x, s * y, z, [(-.08, r + .008), (0, r + .008), (.006, r + .003), (.002, r - .004)], "wrx_chrome")
        lathe("NoseParts", x, s * y, z, [(-.02, r - .004), (.004, r - .005), (.014, r * .6), (.018, r * .2)], "wrx_headlight")
    bar = [(s * y, z) for y, z in ((.475, .828), (.525, .853), (.63, .879), (.795, .886), (.812, .848), (.785, .793))]
    tube("NoseParts", [(surf(y, z) - .020, y, z) for y, z in dense(bar, closed=False)], .0105, "wrx_headlight", seg=8)
    # Fog lamps: round, on a stalk inside the corner pods, with a fin under them
    y, z = .715, .505
    x = surf(s * y, z) - .045
    lathe("NoseParts", x, s * y, z, [(-.10, .050), (0, .056), (.010, .052), (.004, .044)], "wrx_chrome")
    lathe("NoseParts", x, s * y, z, [(-.02, .044), (.004, .043), (.016, .028), (.020, .008)], "wrx_foglight")
    fin = [(s * (.63 + .185 * k / 6), .437) for k in range(7)]
    rings("NoseParts", [[(surf(y, z) - .015, y, z - .006), (surf(y, z) - .015, y, z + .006), (surf(y, z) - .09, y, z + .012),
                         (surf(y, z) - .09, y, z)] for y, z in fin], "wrx_trim_black", cap=True)
    # the bumper's top seam, from the grille round the corner to the wing
    seam = [(s * y, .703) for y in (.375, .60, .79, .905)]
    line = []
    for y, z in dense(seam, step=.006, closed=False):
        at, normal = tree.ray_cast(Vector((4, y, z)), Vector((-1, 0, 0)))[:2]
        if at and at.x > 1.84:                       # stops where it meets the crease on the wing
            line.append(at + normal * .003)
    tube("PanelLines", line, .006, "wrx_ink")


# ── Old parts: drop the stickers, move what follows the bumper ───────────────
def loose_parts(ob):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.index_update()
    at, group = {}, {}
    for v in bm.verts:                               # the exporter split shared corners: join them by position
        at.setdefault(tuple(round(c, 5) for c in v.co), []).append(v)
    left = set(bm.verts)
    out = []
    while left:
        stack, part = [left.pop()], set()
        while stack:
            v = stack.pop()
            part.add(v)
            for o in [e.other_vert(v) for e in v.link_edges] + at[tuple(round(c, 5) for c in v.co)]:
                if o in left:
                    left.remove(o)
                    stack.append(o)
        out.append((part, [ob.matrix_world @ v.co for v in part]))
    return bm, out


def save(ob, bm):
    bm.to_mesh(ob.data)
    bm.free()


ob = bpy.data.objects["PanelLines"]                  # the ink round the old stickers (the hood and door lines stay)
bm, parts = loose_parts(ob)
bmesh.ops.delete(bm, geom=[v for part, co in parts if max(c.x for c in co) > 2.2 for v in part], context="VERTS")
save(ob, bm)

ob = bpy.data.objects["FrontDetails"]                # only the badge stays, moved onto the new honeycomb
badge_x = surf(0, .79) - .034 + .012
bm, parts = loose_parts(ob)
drop = []
for part, co in parts:
    lo = [min(c[i] for c in co) for i in range(3)]
    hi = [max(c[i] for c in co) for i in range(3)]
    if hi[1] - lo[1] > .14 and hi[1] < .11 and lo[1] > -.11:
        bmesh.ops.translate(bm, verts=list(part), vec=ob.matrix_world.to_3x3().inverted() @ Vector((badge_x - 2.275, 0, 0)))
    else:
        drop += list(part)
bmesh.ops.delete(bm, geom=drop, context="VERTS")
print("badge faces kept:", len(bm.faces))
save(ob, bm)

for name, forward, is_it in (
        ("BodyKit", LIP_FORWARD, lambda lo, hi: hi.x > 2.40 and lo.x > 2.2 and hi.y > .6 and lo.y < -.6),
        ("HoodVents", STRAP_FORWARD, lambda lo, hi: hi.x > 2.3)):
    ob = bpy.data.objects[name]
    bm, parts = loose_parts(ob)
    n = 0
    for part, co in parts:
        lo, hi = (Vector([f(c[i] for c in co) for i in range(3)]) for f in (min, max))
        if is_it(lo, hi):
            bmesh.ops.translate(bm, verts=list(part), vec=ob.matrix_world.to_3x3().inverted() @ Vector((forward, 0, 0)))
            n += 1
    print(name, "parts moved:", n)
    save(ob, bm)


# ── Assemble ─────────────────────────────────────────────────────────────────
def build(name):
    m = bpy.data.meshes.new(name)
    m.from_pydata(verts[name], [], faces[name])
    used = sorted(set(mats[name]))
    for u in used:
        m.materials.append(MAT[u])
    for p, u in zip(m.polygons, mats[name]):
        p.material_index = used.index(u)
    bm = bmesh.new()
    bm.from_mesh(m)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.to_mesh(m)
    bm.free()
    m.shade_smooth()
    m.set_sharp_from_angle(angle=math.radians(35))
    ob = bpy.data.objects.new(name if name not in bpy.data.objects else name + "New", m)
    bpy.context.collection.objects.link(ob)
    return ob


build("NoseParts")
build("PanelLines").name = "NoseLines"
bpy.context.view_layer.update()
pts = [o.matrix_world @ v.co for o in bpy.data.objects if o.type == "MESH" for v in o.data.vertices]
print("STU x %.3f..%.3f (length must stay 4.997)" % (min(p.x for p in pts), max(p.x for p in pts)))
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True)
