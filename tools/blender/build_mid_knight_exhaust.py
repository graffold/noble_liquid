"""Mid-Knight Hauler: real headers and a big rig-style exhaust stack.

Reads the truck as it was exported from f150_satin.blend, takes off the thin header tubes and the turbo pipe that
ended in the bed floor, and adds: six fat heat-tinted headers into the turbo, a pipe from the turbo round behind the
cab, and a tall chrome stack standing right behind the driver. It must start from the OLD truck (it refuses to run twice):

    git show b557d0d:assets/vehicles/mid_knight_hauler.glb > old.glb
    blender --background --factory-startup --python tools/blender/build_mid_knight_exhaust.py -- old.glb assets/vehicles/mid_knight_hauler.glb

Axes: nose = +X, driver's side = +Y, up = +Z, metres. The game reads the material names (delivery_van_3d.gd):
"chrome" is mirror, "ti_chrome" takes its colours from the mesh, "outline" is flat black.
No object name may contain "wheel", "tire", "tyre" or "rim".
"""
import math
import sys

import bpy  # first: it makes bmesh and mathutils importable
import bmesh
from mathutils import Vector

SRC, OUT = sys.argv[sys.argv.index("--") + 1:][:2]

# ── The numbers worth playing with ───────────────────────────────────────────
STACK_X, STACK_Y = -.95, .72      # right behind the driver, between the cab and the bed hump
STACK_R, STACK_TOP = .096, 2.55   # the roof is at 2.0
SHIELD_R, SHIELD = .126, (1.50, 2.08)      # the slotted heat shield round it
PIPE_R, PIPE_Z = .060, 1.33       # the pipe from the turbo to the stack
HEADER_R = .027
PORTS = [-1.87, -1.766, -1.662, -1.558, -1.454, -1.35]     # one per cylinder, along the engine
TURBO = Vector((-1.62, -.42, 1.13))
OUTLINE = .006
HEAT = [(0, (.86, .62, .28)), (.22, (.69, .37, .33)), (.42, (.45, .22, .61)), (.62, (.22, .35, .84)),
        (.82, (.36, .60, .92)), (1, (.72, .72, .74))]      # titanium: gold by the engine, then purple, blue, silver

bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete()
bpy.ops.import_scene.gltf(filepath=SRC)
if "ExhaustStack" in bpy.data.objects:
    raise SystemExit("this truck already has its stack: start from the old one (see the top of this file)")

# ── Take off the old header tubes and the pipe that went nowhere ─────────────
engine = bpy.data.objects["Engine"]
bm = bmesh.new()
bm.from_mesh(engine.data)
at = {}
for v in bm.verts:                                   # the exporter split shared corners: join them by position
    at.setdefault(tuple(round(c, 5) for c in v.co), []).append(v)
left, drop, count = set(bm.verts), [], 0
while left:
    stack, part = [left.pop()], []
    while stack:
        v = stack.pop()
        part.append(v)
        for o in [e.other_vert(v) for e in v.link_edges] + at[tuple(round(c, 5) for c in v.co)]:
            if o in left:
                left.remove(o)
                stack.append(o)
    co = [engine.matrix_world @ v.co for v in part]
    lo, hi = ([f(c[i] for c in co) for i in range(3)] for f in (min, max))
    header = abs(lo[1] + .376) < .014 and abs(hi[1] + .147) < .014 and abs(lo[2] - 1.085) < .014 and abs(hi[2] - 1.217) < .014
    pipe = abs(lo[0] + 1.932) < .014 and abs(hi[0] + 1.661) < .014 and abs(lo[2] - .81) < .014
    if header or pipe:
        drop += part
        count += 1
print("old parts removed:", count, "(6 headers + 1 pipe, each with its outline = 14)")
assert count == 14
bmesh.ops.delete(bm, geom=drop, context="VERTS")
bm.to_mesh(engine.data)
bm.free()


# ── Shapes ───────────────────────────────────────────────────────────────────
class Part:
    def __init__(self, name):
        self.name, self.v, self.f, self.m, self.c = name, [], [], [], []

    def rings(self, rs, material, cap=True, colors=None):
        n, s, k0 = len(self.v), len(rs[0]), len(rs)
        self.v += [Vector(p) for r in rs for p in r]
        fs = [([i * s + k, i * s + (k + 1) % s, (i + 1) * s + (k + 1) % s, (i + 1) * s + k], (i, i, i + 1, i + 1))
              for i in range(k0 - 1) for k in range(s)]
        if cap:
            fs += [(list(range(s))[::-1], (0,) * s), ([(k0 - 1) * s + k for k in range(s)], (k0 - 1,) * s)]
        for f, ring in fs:
            self.f.append([n + i for i in f])
            self.m.append(material)
            self.c.append([colors[i] if colors else (1, 1, 1) for i in ring])

    def box(self, lo, hi, material):
        (a, b, c), (d, e, f) = lo, hi
        self.rings([[(a, b, z), (d, b, z), (d, e, z), (a, e, z)] for z in (c, f)], material)

    def tube(self, pts, r, material, seg=20, heat=False, cap=True):
        """Round pipe along points; r may be a list. Rings are carried along so the pipe never twists."""
        pts = [Vector(p) for p in pts]
        rad = r if isinstance(r, (list, tuple)) else [r] * len(pts)
        u, rs, lens = None, [], [0]
        for a, b in zip(pts, pts[1:]):
            lens.append(lens[-1] + (b - a).length)
        for i, p in enumerate(pts):
            t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            u = t.orthogonal() if u is None else u - t * u.dot(t)
            u.normalize()
            w = t.cross(u)
            rs.append([p + (u * math.cos(k * math.tau / seg) + w * math.sin(k * math.tau / seg)) * rad[i] for k in range(seg)])
        self.rings(rs, material, cap, [tint(x / lens[-1]) for x in lens] if heat else None)

    def ring_on(self, a, b, r0, r1, material, seg=24):
        """A clamp or flange: a short fat cylinder from a to b, r0 at its edges, r1 in the middle."""
        a, b = Vector(a), Vector(b)
        self.tube([a, a.lerp(b, .15), a.lerp(b, .85), b], [r0, r1, r1, r0], material, seg)


def tint(t):
    for (a, ca), (b, cb) in zip(HEAT, HEAT[1:]):
        if t <= b:
            k = (t - a) / (b - a)
            return tuple(x + (y - x) * k for x, y in zip(ca, cb))
    return HEAT[-1][1]


def rounded(pts, radius, step=8):
    """Straight runs with bent corners, like bent pipe."""
    pts = [Vector(p) for p in pts]
    out = [pts[0]]
    for a, b, c in zip(pts, pts[1:], pts[2:]):
        r = min(radius, (a - b).length * .48, (c - b).length * .48)
        p, q = b + (a - b).normalized() * r, b + (c - b).normalized() * r
        out += [p.lerp(b, k / step).lerp(b.lerp(q, k / step), k / step) for k in range(step + 1)]
    return out + [pts[-1]]


CHROME, TI, BLACK = "f15_chrome", "f15_ti_chrome_heat", "f15_trim_black"

# Headers: a flange on the engine, six arched tubes, one collector up into the turbo
head = Part("ExhaustHeaders")
head.box((-1.915, -.176, 1.150), (-1.305, -.152, 1.236), BLACK)
merge = Vector((TURBO.x, -.345, 1.010))
for i, x in enumerate(PORTS):
    a = (i - 2.5) * math.tau / 6                     # the six ends sit in a ring in the mouth of the collector
    end = merge + Vector((.034 * math.sin(a), -.004, .034 * math.cos(a)))
    top = 1.268 if i % 2 else 1.262
    path = [(x, -.165, 1.196), (x, -.225, 1.215), (x + (end.x - x) * .15, -.262, top - .035), (x + (end.x - x) * .42, -.284, 1.175),
            (x + (end.x - x) * .78, -.292, 1.075), (end.x, -.305, end.z + .012), tuple(end)]
    # smooth the path (Catmull-Rom)
    p = [Vector(q) for q in [path[0]] + path + [path[-1]]]
    line = []
    for k in range(1, len(p) - 2):
        for s in range(5):
            t = s / 5
            line.append(.5 * ((2 * p[k]) + (p[k + 1] - p[k - 1]) * t + (2 * p[k - 1] - 5 * p[k] + 4 * p[k + 1] - p[k + 2]) * t ** 2
                              + (3 * p[k] - p[k - 1] - 3 * p[k + 1] + p[k + 2]) * t ** 3))
    head.tube(line + [p[-1]], HEADER_R, TI, 14, heat=True)
    head.ring_on((x, -.174, 1.198), (x, -.188, 1.203), HEADER_R + .006, HEADER_R + .010, CHROME, 16)
head.tube([merge + Vector((0, .022, -.004)), merge + Vector((0, -.012, .004)), merge.lerp(TURBO, .55), merge.lerp(TURBO, .9)],
          [.066, .066, .050, .050], CHROME, 24)

# From the turbo: back, out over the hump, forward along the bed, across behind the cab, into the stack
pipe = Part("ExhaustPipe")
run = rounded([(-1.655, -.42, 1.13), (-1.885, -.42, 1.13), (-1.885, -.70, PIPE_Z), (STACK_X, -.70, PIPE_Z), (STACK_X, STACK_Y, PIPE_Z)], .15)
pipe.tube(run, PIPE_R, CHROME, 24)
pipe.ring_on((-1.672, -.42, 1.13), (-1.70, -.42, 1.13), PIPE_R + .010, PIPE_R + .022, BLACK)
for a, b in (((-1.62, -.70, PIPE_Z), (-1.53, -.70, PIPE_Z)), ((STACK_X, -.40, PIPE_Z), (STACK_X, -.31, PIPE_Z))):
    a, b = Vector(a), Vector(b)                      # heat-tinted sleeves where the pipe is joined, like the intake's
    n = 12
    pts = [a.lerp(b, k / n) for k in range(n + 1)]
    r = [PIPE_R + .004] + [PIPE_R + .009] * (n - 1) + [PIPE_R + .004]
    pipe.tube(pts, r, TI, 24, heat=True)
    for e, d in ((a, -.010), (b, .010)):
        w = (b - a).normalized() * d
        pipe.ring_on(e, e + w, PIPE_R + .008, PIPE_R + .015, BLACK)
for x in (-1.25, -1.72):                             # feet on the bed hump
    pipe.box((x - .018, -.722, 1.19), (x + .018, -.678, PIPE_Z - .05), BLACK)
    pipe.ring_on((x - .016, -.70, PIPE_Z), (x + .016, -.70, PIPE_Z), PIPE_R + .003, PIPE_R + .010, BLACK)
pipe.ring_on((STACK_X, STACK_Y - STACK_R - .040, PIPE_Z), (STACK_X, STACK_Y - STACK_R + .012, PIPE_Z), PIPE_R + .010, PIPE_R + .020, BLACK)

# The stack: straight up, cut at a slant, open and black inside
stk = Part("ExhaustStack")
seg = 32


def circle(r, z, slant=0.0):
    return [(STACK_X + r * math.cos(k * math.tau / seg), STACK_Y + r * math.sin(k * math.tau / seg),
             z + slant * math.cos(k * math.tau / seg)) for k in range(seg)]


CUT = .075                                           # the front edge of the mouth stands this much higher than the middle
stk.rings([circle(STACK_R, 1.06), circle(STACK_R, STACK_TOP - .20), circle(STACK_R + .004, STACK_TOP - CUT - .02, CUT * .9),
           circle(STACK_R + .010, STACK_TOP - CUT, CUT), circle(STACK_R - .006, STACK_TOP - CUT + .002, CUT)], CHROME, cap=False)
stk.rings([circle(STACK_R - .006, STACK_TOP - CUT + .002, CUT), circle(STACK_R - .010, STACK_TOP - .42)], BLACK, cap=False)
stk.rings([circle(STACK_R - .010, STACK_TOP - .42), circle(.004, STACK_TOP - .42)], BLACK, cap=False)
stk.rings([circle(STACK_R + .035, 1.05), circle(STACK_R + .035, 1.205), circle(STACK_R + .020, 1.222), circle(STACK_R, 1.222)], BLACK, cap=False)
z0, z1 = SHIELD
stk.rings([circle(STACK_R, z0 - .012), circle(SHIELD_R - .006, z0 - .012), circle(SHIELD_R, z0), circle(SHIELD_R, z1),
           circle(SHIELD_R - .006, z1 + .012), circle(STACK_R, z1 + .012)], CHROME, cap=False)
for row in range(5):                                 # slots all the way round the shield, rows staggered
    zc = z0 + (z1 - z0) * (row + .5) / 5
    for k in range(10):
        a = (k + .5 * (row % 2)) * math.tau / 10
        d, side = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
        c = Vector((STACK_X, STACK_Y, zc)) + d * (SHIELD_R + .0015)
        shape = [(side.x * sy * .011, side.y * sy * .011, sz) for sy, sz in
                 ((1, -.030), (.6, -.040), (-.6, -.040), (-1, -.030), (-1, .030), (-.6, .040), (.6, .040), (1, .030))]
        stk.rings([[c - d * .006 + Vector(s) for s in shape], [c + Vector(s) for s in shape]], BLACK)
for z, wall in ((1.42, -.80), (2.13, None)):
    stk.ring_on((STACK_X, STACK_Y, z - .018), (STACK_X, STACK_Y, z + .018), STACK_R + .004, STACK_R + .012, BLACK, 32)
    if wall:                                         # bracket to the back of the cab
        stk.box((STACK_X + STACK_R - .01, STACK_Y - .022, z - .012), (wall + .012, STACK_Y + .022, z + .012), BLACK)
for z in (1.57, 1.90):                               # and two through the shield
    stk.box((STACK_X + SHIELD_R - .01, STACK_Y - .022, z - .012), (-.752, STACK_Y + .022, z + .012), BLACK)


# ── Build ────────────────────────────────────────────────────────────────────
def build(part):
    me = bpy.data.meshes.new(part.name)
    names = sorted(set(part.m))
    n = len(part.v)
    me.from_pydata(part.v, [], part.f)
    for m in names:
        me.materials.append(bpy.data.materials[m])
    for p, m in zip(me.polygons, part.m):
        p.material_index = names.index(m)
    col = me.color_attributes.new("Color", "BYTE_COLOR", "CORNER")
    for p, cs in zip(me.polygons, part.c):
        for i, c in zip(p.loop_indices, cs):
            col.data[i].color = (*c, 1)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    if part.name == "ExhaustStack":                  # the open mouth: its lining must face the middle
        for f in bm.faces:
            c = f.calc_center_median()
            out = Vector((c.x - STACK_X, c.y - STACK_Y, 0))
            if out.length < STACK_R - .003 and c.z > STACK_TOP - .5 and f.normal.dot(out) > 0:
                f.normal_flip()
    # the ink outline: the same shape, a little bigger, inside out
    hull = bmesh.ops.duplicate(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:])["geom"]
    faces = [g for g in hull if isinstance(g, bmesh.types.BMFace)]
    verts = [g for g in hull if isinstance(g, bmesh.types.BMVert)]
    bm.normal_update()
    normal = {v: v.normal.copy() for v in verts}
    for v in verts:
        v.co += normal[v] * OUTLINE
    me.materials.append(bpy.data.materials["f15_outline"])
    for f in faces:
        f.normal_flip()
        f.material_index = len(names)
    bm.to_mesh(me)
    bm.free()
    me.shade_smooth()
    me.set_sharp_from_angle(angle=math.radians(40))
    ob = bpy.data.objects.new(part.name, me)
    bpy.context.collection.objects.link(ob)
    print(part.name, "tris", sum(len(p.vertices) - 2 for p in me.polygons))


for part in (head, pipe, stk):
    build(part)
bpy.context.view_layer.update()
pts = [o.matrix_world @ v.co for o in bpy.data.objects if o.type == "MESH" for v in o.data.vertices]
print("MID-KNIGHT x %.3f..%.3f  top %.3f" % (min(p.x for p in pts), max(p.x for p in pts), max(p.z for p in pts)))
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True)
