"""SLIV: a slammed two-seat '90s mini-4x4 with the soft top folded back and the tailgate down.

Builds the whole car from code and writes the GLB the game loads:

    blender --background --factory-startup --python tools/blender/build_sliv.py -- assets/vehicles/sliv.glb

Axes: nose = +X, up = +Z, metres, tyres on z = 0. The game turns it to face -Z
(mesh_yaw_deg = 90 in delivery_vehicle_database.gd). FLOOR and PALLET_X below must match
bed_height_m / pallet_view_z there.

Names matter to scripts/logistics/delivery_van_3d.gd:
  * Wheel_* spin and steer, Caliper_* only steer. NO other object name may contain
    "wheel", "tire", "tyre" or "rim", or it starts spinning too.
  * materials with "tail", "brake" or "lens_red" light up under braking.
  * "paint" = satin paint, "outline"/"_ink" = flat ink, "glass" = see-through.
"""
import math
import sys

import bpy  # first: it makes bmesh and mathutils importable
import bmesh
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "assets/vehicles/sliv.glb"

# ── The numbers worth playing with ───────────────────────────────────────────
CAMBER = 16.0          # degrees the wheels lean in at the top
FRONT_AXLE, REAR_AXLE = 1.27, -1.08
TYRE_R, TRACK_Y = 0.29, 0.775
WHEEL_Z = 0.311        # wheel centre: the tilted tyre's low edge touches the road
ARCH_Z, ARCH_R = 0.295, 0.318   # tight arches = slammed
FLOOR = 0.48           # pallet floor (bed_height_m is 1 cm more, see the note there)
PALLET_X = -1.34       # pallet centre (1.22 m long: it fills the bay and the tailgate, and pokes out 8 cm)
TAIL = -1.52           # back of the body: just 12 cm behind the arch, that stubby Geo rump
HINGE_X, GATE_END = TAIL - .02, -1.87
OUTLINE = 0.008

COLORS = {   # name: (r, g, b, metallic, roughness)
    "paint_purple": (.125, .022, .36, 0, .55), "trim_black": (.03, .03, .04, 0, .6),
    "plastic_black": (.06, .06, .065, 0, .75), "bed_floor": (.10, .10, .11, 0, .8),
    "interior": (.10, .10, .11, 0, .7), "canvas_black": (.045, .045, .055, 0, .9),
    "canvas_edge": (.13, .13, .15, 0, .9), "seat_black": (.08, .08, .09, 0, .8),
    "seat_teal": (.0, .42, .45, 0, .8), "glass": (.02, .03, .035, 0, .03),
    "glass_shine": (.8, .9, 1, 0, 1), "headlight": (1, .97, .85, 0, 1),
    "lens_line": (.55, .6, .68, 0, .3), "lamp_glint": (1, 1, 1, 0, 1),
    "amber": (1, .55, .05, 0, 1), "marker_red": (.8, .03, .03, 0, .5),
    "taillight": (.9, .02, .02, 0, 1), "plate": (.95, .95, .92, 0, .5),
    "chrome": (.85, .87, .90, 1, .08), "alu": (.66, .67, .70, .6, .35),
    "rubber": (.05, .05, .06, 0, .9), "rotor": (.40, .41, .44, .5, .4),
    "wheel_lip": (.86, .87, .90, .3, .25), "wheel_teal": (.0, .50, .52, .3, .3),
    "bolt_gold": (.90, .58, .14, .3, .3), "caliper_pink": (.95, .04, .33, 0, .4),
    "vinyl_pink": (.95, .04, .33, 0, .35), "vinyl_purple": (.16, .04, .48, 0, .35),
    "vinyl_teal": (.0, .50, .52, 0, .35), "vinyl_white": (.88, .89, .92, 0, .35),
    "vinyl_yellow": (1, .66, .03, 0, .35), "outline": (.005, .005, .012, 0, 1),
    "ink": (.005, .005, .012, 0, 1),
}
MATS = {}


def mat(name):
    if name not in MATS:
        r, g, b, met, rough = COLORS[name]
        m = bpy.data.materials.new("slv_" + name)
        m.use_nodes = True
        p = m.node_tree.nodes["Principled BSDF"]
        p.inputs["Base Color"].default_value = (r, g, b, 1)
        p.inputs["Metallic"].default_value = met
        p.inputs["Roughness"].default_value = rough
        if name == "glass":
            p.inputs["Alpha"].default_value = .3
            m.surface_render_method = "BLENDED"
        m.use_backface_culling = name == "outline"
        MATS[name] = m
    return MATS[name]


# ── Mesh helpers ─────────────────────────────────────────────────────────────
class Part:
    """One named object, gathered from many simple shapes."""

    def __init__(self, name, origin=(0, 0, 0), outline=True, parent=None):
        self.name, self.origin, self.outline, self.parent = name, Vector(origin), outline, parent
        self.verts, self.faces, self.mats = [], [], []
        PARTS.append(self)

    def add(self, verts, faces, material):
        n = len(self.verts)
        self.verts += [Vector(v) for v in verts]
        for i, f in enumerate(faces):
            self.faces.append([n + k for k in f])
            self.mats.append(material if isinstance(material, str) else material[i])
        return self

    def box(self, lo, hi, material, bevel=0.0, turn=None):
        """Axis-aligned box from corner lo to corner hi; `turn` = a Matrix about its centre."""
        lo, hi = Vector(lo), Vector(hi)
        c, s = (lo + hi) / 2, hi - lo
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        bmesh.ops.transform(bm, matrix=Matrix.Diagonal((abs(s.x), abs(s.y), abs(s.z), 1)), verts=bm.verts)
        if bevel:
            bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=2, affect="EDGES", profile=.5)
        if turn:
            bmesh.ops.transform(bm, matrix=turn.to_4x4(), verts=bm.verts)
        bmesh.ops.translate(bm, vec=c, verts=bm.verts)
        return self.take(bm, material)

    def take(self, bm, material):
        bm.verts.index_update()
        self.add([v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], material)
        bm.free()
        return self

    def tube(self, pts, r, material, seg=8, closed=False, flat=1.0):
        """Round bar along a list of points. flat < 1 squashes it vertically."""
        pts = [Vector(p) for p in pts]
        n, rings = len(pts), []
        for i, p in enumerate(pts):
            a = pts[(i - 1) % n] if closed or i else p
            b = pts[(i + 1) % n] if closed or i < n - 1 else p
            t = (b - a).normalized()
            side = t.cross(Vector((0, 0, 1)))
            side = side.normalized() if side.length > .05 else Vector((0, 1, 0))
            up = side.cross(t).normalized()
            rings.append([p + side * math.cos(k * math.tau / seg) * r + up * math.sin(k * math.tau / seg) * r * flat
                          for k in range(seg)])
        return self.rings(rings, material, closed)

    def rings(self, rings, material, closed=False, caps=True):
        s, n = len(rings[0]), len(rings)
        faces = [[i * s + k, i * s + (k + 1) % s, (i + 1) % n * s + (k + 1) % s, (i + 1) % n * s + k]
                 for i in range(n if closed else n - 1) for k in range(s)]
        if caps and not closed:
            faces += [list(range(s))[::-1], [(n - 1) * s + k for k in range(s)]]
        return self.add([v for r in rings for v in r], faces, material)

    def slab(self, poly, material, thick=.05, y_of=None, inset=0.0, sides=(1, -1)):
        """A side panel: an (x, z) outline that follows the cab's inward lean, `thick` deep, on both sides."""
        y_of = y_of or cab_y
        for s in sides:
            n = len(poly)
            v = [(x, s * (y_of(z) - inset), z) for x, z in poly] + [(x, s * (y_of(z) - inset - thick), z) for x, z in poly]
            f = [list(range(n)), list(range(n, 2 * n))[::-1]] + [[i, (i + 1) % n, n + (i + 1) % n, n + i] for i in range(n)]
            self.add(v, f, material)
        return self

    def lathe(self, profile, material, seg=40, closed=False, arc=(0, math.tau), at=(0, 0, 0)):
        """Spin (radius, y) points round the Y axis. closed = the profile is a loop."""
        full = arc[1] - arc[0] > 6.28
        steps = seg if full else seg + 1
        n = len(profile)
        v = []
        for i in range(steps):
            a = arc[0] + (arc[1] - arc[0]) * i / seg
            v += [(at[0] + r * math.cos(a), at[1] + y, at[2] + r * math.sin(a)) for r, y in profile]
        f = [[i * n + k, i * n + (k + 1) % n, (i + 1) % steps * n + (k + 1) % n, (i + 1) % steps * n + k]
             for i in range(seg) for k in range(n if closed else n - 1)]
        if not full:
            f += [list(range(n)), list(range((steps - 1) * n, steps * n))]
        return self.add(v, f, material)

    def mirrored(self, name, origin):
        """A left/right twin of this part."""
        p = Part(name, origin, self.outline, self.parent)
        p.verts = [Vector((v.x, -v.y, v.z)) for v in self.verts]
        p.faces, p.mats = [f[::-1] for f in self.faces], list(self.mats)
        return p


PARTS = []


def cab_y(z):
    """Outer half-width of the cab at height z (it leans in towards the roof)."""
    return .79 - max(0.0, z - .89) * .17


def make_object(name, verts, faces, mats, tidy=True):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    names = list(dict.fromkeys(mats))
    for n in names:
        me.materials.append(mat(n))
    for p, m in zip(me.polygons, mats):
        p.material_index = names.index(m)
    if tidy:
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(me)
        bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def smooth(me, angle=38):
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.set_sharp_from_angle(angle=math.radians(angle))


def add_outline(ob):
    """The house ink outline: a slightly fatter copy, turned inside out."""
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    hull = bm.copy()
    bmesh.ops.remove_doubles(hull, verts=hull.verts, dist=.0004)
    hull.normal_update()
    moved = [(v, v.co + v.normal * OUTLINE * min(v.calc_shell_factor(), 1.6)) for v in hull.verts]
    for v, co in moved:
        v.co = co
    bmesh.ops.reverse_faces(hull, faces=hull.faces)
    me.materials.append(mat("outline"))
    slot = len(me.materials) - 1
    hull.verts.index_update()
    vs = [bm.verts.new(v.co) for v in hull.verts]
    for f in hull.faces:
        try:
            nf = bm.faces.new([vs[v.index] for v in f.verts])
            nf.material_index = slot
            nf.smooth = True
        except ValueError:
            pass
    bm.to_mesh(me)
    bm.free()
    hull.free()


# ── Body shell: a loft, with the arches, cab and load bay cut out ────────────
def lerp_table(table, x):
    for (x0, a), (x1, b) in zip(table, table[1:]):
        if x0 <= x <= x1:
            t = (x - x0) / (x1 - x0)
            return a + (b - a) * t
    return table[0][1] if x < table[0][0] else table[-1][1]


TOP = [(TAIL, .885), (-1.2, .90), (.80, .90), (1.27, .845), (1.70, .785), (1.82, .755), (1.88, .725)]
WIDE = [(TAIL, .965), (TAIL + .10, .985), (-1.2, 1.0), (1.2, 1.0), (1.65, .975), (1.82, .935), (1.88, .90)]


def section(x):
    k, t = lerp_table(WIDE, x), lerp_table(TOP, x)
    half = [(.72, .16), (.79, .20), (.815, .30), (.828, .50), (.822, .62), (.805, t - .07), (.79, t - .03), (.765, t - .008), (.72, t)]
    crown = [(.50, t + .012), (.25, t + .018)]
    right = [(x, -y * k, z) for y, z in half + crown]
    left = [(x, y * k, z) for y, z in half + crown][::-1]
    return right + [(x, 0, t + .02)] + left


stations = sorted({round(TAIL + i * .08, 3) for i in range(45)} | {1.82, 1.86, 1.88, .80, 1.70})
stations = [x for x in stations if x <= 1.88]
shell = Part("_shell")
shell.rings([section(x) for x in stations], "paint_purple")
PARTS.remove(shell)
body = make_object("Body", shell.verts, shell.faces, shell.mats)

cutters = []


def cutter(build):
    p = Part("_cut")
    PARTS.remove(p)
    build(p)
    cutters.append(make_object("_cut", p.verts, p.faces, p.mats))


for ax in (FRONT_AXLE, REAR_AXLE):
    for s in (1, -1):
        cutter(lambda p: p.lathe([(0, s * .50), (ARCH_R, s * .50), (ARCH_R, s * 1.0), (0, s * 1.0)],
                                               "trim_black", 48, at=(ax, 0, ARCH_Z)))
cutter(lambda p: p.box((TAIL - .2, -.70, FLOOR), (-.66, .70, 1.4), "bed_floor"))
cutter(lambda p: p.box((-.60, -.72, .24), (.76, .72, 1.4), "interior"))
for c in cutters:
    m = body.modifiers.new("cut", "BOOLEAN")
    m.operation, m.object, m.solver, m.material_mode = "DIFFERENCE", c, "EXACT", "TRANSFER"
dg = bpy.context.evaluated_depsgraph_get()
cut = bpy.data.meshes.new_from_object(body.evaluated_get(dg))
body.modifiers.clear()
body.data = cut
for c in cutters:
    bpy.data.objects.remove(c)
smooth(body.data, 32)
bvh_bm = bmesh.new()
bvh_bm.from_mesh(body.data)
SKIN = BVHTree.FromBMesh(bvh_bm)
bvh_bm.free()


# ── Flat artwork laid on the bodywork (vinyls and panel gaps) ────────────────
def lay(part, poly, material, side=-1, lift=.003, top=False, grid=.05):
    """Press a flat 2D shape onto the body: (x, z) from the side, or (x, y) from above."""
    bm = bmesh.new()
    face = bm.faces.new([bm.verts.new((a, b, 0)) for a, b in poly])
    face.normal_update()
    if face.normal.z < 0:
        face.normal_flip()
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    for axis in (0, 1):
        vals = [p[axis] for p in poly]
        k = math.ceil(min(vals) / grid)
        while k * grid < max(vals):
            co = [0, 0, 0]
            no = [0, 0, 0]
            co[axis], no[axis] = k * grid, 1
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=co, plane_no=no)
            k += 1
    for v in bm.verts:
        a, b = v.co.x, v.co.y
        start, way = ((a, b, 2), (0, 0, -1)) if top else ((a, side * 2, b), (0, -side, 0))
        hit, normal, _, _ = SKIN.ray_cast(Vector(start), Vector(way))
        if hit is None or (not top and abs(hit.y) < .7):
            hit, normal = Vector((a, side * .82, b)), Vector((0, side, 0))
        if normal.dot(Vector(way)) > 0:
            normal = -normal
        v.co = hit + normal * lift
    part.take(bm, material)


def stroke(pts, width, shift=0.0, taper=(1, 1), closed=False):
    """A line with width as a list of quads, corners mitred; `shift` slides it sideways."""
    pts = [Vector(p) for p in pts]
    n = len(pts)
    left, right = [], []
    for i, p in enumerate(pts):
        a = (p - pts[i - 1]).normalized() if i or closed else None
        b = (pts[(i + 1) % n] - p).normalized() if i < n - 1 or closed else None
        a, b = a or b, b or a
        na, nb = Vector((-a.y, a.x)), Vector((-b.y, b.x))
        m = (na + nb).normalized()
        m /= max(m.dot(na), .35)
        w = width * (taper[0] + (taper[1] - taper[0]) * i / max(n - 1, 1)) / 2
        left.append(p + m * (shift + w))
        right.append(p + m * (shift - w))
    return [[left[i], left[(i + 1) % n], right[(i + 1) % n], right[i]] for i in range(n if closed else n - 1)]


def curve(pts, steps=6):
    """Smooth line through the points (Catmull-Rom)."""
    p = [Vector(q) for q in pts]
    p = [p[0] * 2 - p[1]] + p + [p[-1] * 2 - p[-2]]
    out = []
    for i in range(1, len(p) - 2):
        for k in range(steps):
            t = k / steps
            out.append(.5 * (2 * p[i] + (p[i + 1] - p[i - 1]) * t + (2 * p[i - 1] - 5 * p[i] + 4 * p[i + 1] - p[i + 2]) * t * t
                             + (3 * p[i] - p[i - 1] - 3 * p[i + 1] + p[i + 2]) * t ** 3))
    return out + [p[-2]]


# Chunky slanted letters, (across, up) in units of the letter height, each with a speed cut.
LETTERS = {
    "S": (.72, [[(.10, 1), (.72, 1), (.72, .76), (.30, .76), (.26, .70), (.26, .62), (.60, .62), (.72, .48), (.72, .43), (0, .43), (0, .86)],
                [(0, .36), (.72, .36), (.72, .14), (.62, 0), (0, 0), (0, .24), (.42, .24), (.46, .28), (.46, .36)]]),
    "L": (.62, [[(0, 1), (.27, 1), (.27, .43), (0, .43)], [(0, .36), (.27, .36), (.27, .25), (.62, .25), (.55, 0), (0, 0)]]),
    "I": (.27, [[(0, 1), (.27, 1), (.27, .43), (0, .43)], [(0, .36), (.27, .36), (.27, 0), (0, 0)]]),
    "V": (.86, [[(0, 1), (.28, 1), (.40, .43), (.13, .43)], [(.145, .36), (.415, .36), (.44, .27), (.70, 1), (1.02, 1), (.58, 0), (.23, 0)]]),
}


def word(text, x, z, height, flip, slant=.24, gap=.11):
    """Polygons for `text` centred on x with its foot at z. flip = read towards -X (the left side)."""
    total = sum(LETTERS[c][0] for c in text) + gap * (len(text) - 1)
    out, pen = [], -total / 2 - slant / 2
    for c in text:
        for poly in LETTERS[c][1]:
            out.append([(x + (-1 if flip else 1) * (pen + a + b * slant) * height, z + b * height) for a, b in poly])
        pen += LETTERS[c][0] + gap
    return out


art = Part("SideGraphics", outline=False)
lines = Part("PanelLines", outline=False)
DOOR = [(.70, .24), (.70, .80), (.66, .885), (-.34, .885), (-.36, .80), (-.36, .24)]
for side in (-1, 1):
    d = 1 if side < 0 else -1      # reading direction along x
    cx = .17
    # paint-splash swoosh behind the name, then a thin squiggle: pure 1992
    splash = curve([(cx - d * .49, .44), (cx - d * .30, .73), (cx - d * .20, .45), (cx + d * .05, .75), (cx + d * .16, .43), (cx + d * .50, .76)], 6)
    for q in stroke(splash, .085, taper=(.4, 1)):
        lay(art, q, "vinyl_teal", side, .003)
    squig = curve([(cx + d * (-.48 + i * .098), .335 + (.030 if i % 2 else -.022)) for i in range(11)], 5)
    for q in stroke(squig, .016, taper=(.5, 1)):
        lay(art, q, "vinyl_yellow", side, .0055)
    letters = word("SLIV", cx - d * .012, .425, .295, side > 0, gap=.17)
    for poly in letters:                             # white border, then a drop shadow
        for q in stroke(poly, .030, closed=True):
            lay(art, q, "vinyl_white", side, .008)
        lay(art, [(a + d * .026, b - .026) for a, b in poly], "vinyl_white", side, .008)
    for poly in letters:
        lay(art, poly, "vinyl_pink", side, .0115)
    # three stripes: along the front wing, then a big V behind the door and away to the tail
    for i, colour in enumerate(("vinyl_pink", "vinyl_white", "vinyl_teal")):
        off = .034 * (1 - i)
        for q in stroke([(1.74, .690), (1.40, .705), (.735, .735)], .027, -off, (.25, 1)):
            lay(art, q, colour, side, .003)
        for q in stroke([(-.385, .70), (-.45, .70), (-.60, .33), (-.80, .765), (-1.16, .765), (TAIL + .05, .757)], .027, -off, (1, .8)):
            lay(art, q, colour, side, .003)
    # panel gaps
    for q in stroke(DOOR, .008, closed=True):
        lay(lines, q, "ink", side, .004)
    for q in stroke([(1.66, .47), (1.86, .47)], .007):
        lay(lines, q, "ink", side, .004)
for q in stroke([(.80, -.71), (1.30, -.70), (1.72, -.665), (1.83, -.60), (1.85, 0), (1.83, .60), (1.72, .665), (1.30, .70), (.80, .71)], .008):
    lay(lines, q, "ink", top=True, lift=.004)

# ── Cab: screen frame, roof, the fat hoop with sloping sails ─────────────────
frame = Part("CabFrame")
SAIL = [(-.35, .87), (-.335, 1.385), (-.36, 1.43), (-.58, 1.435), (-.63, 1.405), (-.70, 1.28), (-.80, 1.12), (-.90, 1.02),
        (-1.02, .955), (-1.20, .927), (TAIL + .005, .905), (TAIL + .005, .87)]
frame.slab(SAIL, "paint_purple", .075)
frame.slab([(.87, .87), (.775, .87), (.40, 1.385), (.36, 1.43), (.47, 1.415)], "paint_purple", .05)
frame.slab([(.42, 1.385), (.36, 1.43), (-.40, 1.435), (-.40, 1.39)], "paint_purple", .05)


def cross(x0, x1, z0, z1, y, crown, material, part, n=10):
    """A gently crowned beam from one side of the cab to the other."""
    rings = []
    for i in range(n + 1):
        t = -1 + 2 * i / n
        up = crown * (1 - t * t)
        rings.append([(x0, t * y, z0 + up), (x1, t * y, z0 + up), (x1, t * y, z1 + up), (x0, t * y, z1 + up)])
    part.rings(rings, material)


cross(-.59, -.36, 1.375, 1.432, .68, .022, "paint_purple", frame)
cross(.36, .455, 1.375, 1.418, .68, .022, "paint_purple", frame)
roof = Part("Roof")
cross(-.38, .40, 1.40, 1.434, .69, .024, "paint_purple", roof)
for x in (-.22, -.02, .18):
    cross(x - .035, x + .035, 1.43, 1.442, .52, .024, "paint_purple", roof)

trims = Part("WindowSeals")
WINDOW = [(.755, .905), (.385, 1.375), (-.325, 1.38), (-.335, .905)]
for s in (1, -1):
    trims.tube([(x, s * (cab_y(z) - .012), z) for x, z in WINDOW], .013, "trim_black", 6, closed=True)
glass = Part("SideGlass", outline=False)
glass.slab([(.735, .915), (.38, 1.365), (-.315, 1.37), (-.325, .915)], "glass", .006, inset=.022)


def screen(u, v, out=0.0):
    """A point on the windscreen: u -1..1 across, v 0..1 up."""
    z = .895 + v * .495
    return Vector((.835 - v * .40 + .035 * (1 - u * u) + out, u * (cab_y(z) - .045), z + out * .6))


def screen_patch(part, corners, material, out, n=8, m=1):
    """corners = (u, v) quad: bottom-left, bottom-right, top-right, top-left."""
    a, b, c, d_ = [Vector(q) for q in corners]
    v = []
    for j in range(m + 1):
        for i in range(n + 1):
            p = a.lerp(b, i / n).lerp(d_.lerp(c, i / n), j / m)
            v.append(screen(p.x, p.y, out))
    part.add(v, [[j * (n + 1) + i, j * (n + 1) + i + 1, (j + 1) * (n + 1) + i + 1, (j + 1) * (n + 1) + i] for j in range(m) for i in range(n)], material)


wind = Part("Windshield", outline=False)
screen_patch(wind, [(-1, 0), (1, 0), (1, 1), (-1, 1)], "glass", 0, 14, 3)
strip = Part("SunStrip", outline=False)
screen_patch(strip, [(-1, .83), (1, .83), (1, 1), (-1, 1)], "vinyl_teal", .004, 14)
screen_patch(strip, [(-1, .80), (1, .80), (1, .83), (-1, .83)], "vinyl_pink", .004, 14)
shine = Part("GlassShine", outline=False)
screen_patch(shine, [(-.62, .06), (-.34, .06), (.02, .78), (-.26, .78)], "glass_shine", -.012)
screen_patch(shine, [(-.24, .06), (-.15, .06), (.21, .78), (.12, .78)], "glass_shine", -.012)
for s in (1, -1):
    shine.add([(x, s * (cab_y(z) - .036), z) for x, z in [(.10, .93), (.24, .93), (-.02, 1.35), (-.16, 1.35)]], [[0, 1, 2, 3]], "glass_shine")
    shine.add([(x, s * (cab_y(z) - .036), z) for x, z in [(.30, .93), (.34, .93), (.08, 1.35), (.04, 1.35)]], [[0, 1, 2, 3]], "glass_shine")
trims.tube([screen(u / 6, 0, .004) for u in range(-6, 7)] + [screen(1, v / 4, .004) for v in range(1, 5)]
           + [screen(u / 6, 1, .004) for u in range(5, -7, -1)] + [screen(-1, v / 4, .004) for v in range(3, 0, -1)],
           .012, "trim_black", 6, closed=True)

# ── Soft top: the canvas starts at the roof seam, wraps the hoop and is folded back in a stack ──
top = Part("SoftTop")
hood_cloth = []
for i in range(25):                                   # fabric over the hoop, hanging down each side
    t = -1 + i / 12
    if abs(t) > .92:
        y, z = math.copysign(cab_y(1.30) + .012, t), 1.30 - (abs(t) - 1) * .25
    else:
        y, z = t / .92 * (cab_y(1.43) + .004), 1.446 + .024 * (1 - (t / .92) ** 2)
    hood_cloth.append([(-.300, y, z), (-.300, y * .985, z - .022), (-.655, y * .985, z - .040), (-.655, y, z - .010), (-.60, y, z)])
top.rings(hood_cloth, "canvas_black")
FOLDS = ((-.545, 1.478, .105, .690), (-.560, 1.508, .100, .680), (-.550, 1.537, .092, .668), (-.565, 1.563, .078, .650))
for k, (x, z, r, y) in enumerate(FOLDS):
    pts = [(x + .005 * math.sin(i * 1.3 + k * 2), -y + 2 * y * i / 18, z + .024 * (1 - (i / 9 - 1) ** 2) + .003 * math.sin(i * 1.9 + k)) for i in range(19)]
    top.tube(pts, r, "canvas_edge" if k == 1 else "canvas_black", 12, flat=.17)
for s in (1, -1):                                     # the folded roof bows
    top.tube([(-.60, s * .715, 1.33), (-.66, s * .722, 1.37), (-.665, s * .705, 1.49), (-.60, s * .69, 1.555)], .011, "alu", 6)
for y in (-.40, 0, .40):
    lift = .024 * (1 - (y / .66) ** 2)
    loop = [(-.425, 1.445), (-.430, 1.50), (-.470, 1.570), (-.560, 1.583), (-.650, 1.568), (-.675, 1.50), (-.668, 1.405), (-.60, 1.400)]
    top.rings([[(x, y - .022, z + lift), (x, y + .022, z + lift), (x + .008, y + .022, z + lift - .006), (x + .008, y - .022, z + lift - .006)]
               for x, z in loop], "canvas_edge")
    top.box((-.585, y - .03, 1.578 + lift), (-.535, y + .03, 1.592 + lift), "chrome", .003)
studs = Part("CanvasSnaps", outline=False)       # poppers down the sails and along the bed rails
for s in (1, -1):
    for x, z in ((-.70, 1.24), (-.79, 1.10), (-.92, .985), (-1.07, .925), (-1.25, .902), (-1.43, .892)):
        studs.lathe([(0, s * .004), (.007, s * .003), (.009, 0)], "chrome", 8, at=(x, s * (cab_y(z) + .001), z))

# ── Inside: two seats, dash, wheel, and a beer-stopper rack ──────────────────
inside = Part("Interior")
for y in (.33, -.33):
    inside.box((-.36, y - .23, .34), (.14, y + .23, .52), "seat_black", .04)
    inside.box((-.30, y - .13, .50), (.12, y + .13, .535), "seat_teal", .012)
    lean = Matrix.Rotation(math.radians(-13), 3, "Y")
    inside.box((-.46, y - .22, .46), (-.32, y + .22, 1.06), "seat_black", .045, lean)
    inside.box((-.365, y - .12, .56), (-.305, y + .12, .98), "seat_teal", .012, lean)
    inside.box((-.54, y - .12, 1.07), (-.44, y + .12, 1.23), "seat_black", .035, lean)
inside.box((.50, -.71, .66), (.80, .71, .88), "interior", .03)
inside.box((.46, .16, .84), (.66, .52, .93), "trim_black", .03)
inside.box((-.30, -.07, .30), (.52, .07, .44), "interior", .02)
wheel_mid, tilt = Vector((.38, .34, .86)), Matrix.Rotation(math.radians(-24), 3, "Y")
ring = [wheel_mid + tilt @ Vector((0, math.cos(a) * .165, math.sin(a) * .165)) for a in [k * math.tau / 20 for k in range(20)]]
inside.tube(ring, .013, "trim_black", 6, closed=True)
for a in (0, math.pi, -math.pi / 2):
    inside.tube([wheel_mid, wheel_mid + tilt @ Vector((0, math.cos(a) * .16, math.sin(a) * .16))], .012, "trim_black", 6)
inside.tube([wheel_mid, (.56, .34, .80)], .02, "trim_black", 6)
rack = Part("CabRack")
for y in (-.60, -.2, .2, .60):
    rack.tube([(-.63, y, .88), (-.63, y, 1.20)], .014, "trim_black", 8)
for z in (1.04, 1.20):
    rack.tube([(-.63, -.655, z), (-.63, .655, z)], .018, "trim_black", 8)

# ── Load bay ─────────────────────────────────────────────────────────────────
bay = Part("LoadFloor")
for i in range(9):
    y = -.46 + i * .115
    bay.box((TAIL + .02, y - .018, FLOOR - .008), (-.70, y + .018, FLOOR - .001 + .004), "trim_black")
for s in (1, -1):     # wheel tubs, clear of the pallet
    lo = math.asin((FLOOR - ARCH_Z) / (ARCH_R + .02))
    bay.lathe([(ARCH_R + .004, s * .545), (ARCH_R + .022, s * .545), (ARCH_R + .022, s * .70), (ARCH_R + .004, s * .70)], "plastic_black", 20,
              closed=True, arc=(lo, math.pi - lo), at=(REAR_AXLE, 0, ARCH_Z))
    n = 16                                             # ...and the flat face of each tub
    arc = [(REAR_AXLE + (ARCH_R + .01) * math.cos(lo + (math.pi - 2 * lo) * i / n), ARCH_Z + (ARCH_R + .01) * math.sin(lo + (math.pi - 2 * lo) * i / n)) for i in range(n + 1)]
    bay.add([(x, s * .548, z) for x, z in arc] + [(x, s * .56, z) for x, z in arc],
            [list(range(n + 1)), list(range(n + 1, 2 * n + 2))[::-1]] + [[i, i + 1, n + 2 + i, n + 1 + i] for i in range(n)] + [[n, 0, n + 1, 2 * n + 1]], "plastic_black")

# ── Tailgate, folded flat; the spare is bolted to it so it folds too ─────────
gate = Part("Tailgate", (HINGE_X, 0, FLOOR))
L = GATE_END - HINGE_X
gate.box((L, -.685, -.055), (0, .685, -.012), "paint_purple", .012)
gate.box((L + .02, -.66, -.02), (-.012, .66, -.004), "bed_floor", .004)
for i in range(9):
    y = -.46 + i * .115
    gate.box((L + .05, y - .018, -.006), (-.03, y + .018, .003), "trim_black")
for s in (1, -1):
    gate.tube([(.03, s * .70, .33), (L * .45, s * .688, .155), (L + .07, s * .675, -.004)], .007, "alu", 6)
    gate.box((-.05, s * .60 - .05, -.045), (.03, s * .60 + .05, -.01), "alu", .006)
gate.box((L - .12, -.05, -.100), (L + .16, .05, -.050), "alu", .010)      # spare carrier: arm + hub plate
gate.tube([(-.37, 0, -.135), (-.37, 0, -.045)], .062, "alu", 14)

# ── Custom hood: a twin-nostril power bulge, louvres either side, hood pins, stripes ──
def hood_z(x, y=0.0):
    """Height of the plain hood under (x, y)."""
    hit = SKIN.ray_cast(Vector((x, y, 2)), Vector((0, 0, -1)))[0]
    return hit.z


hood = Part("CustomHood")
BULGE = [(1.56, .225, .050), (1.545, .235, .066), (1.45, .250, .074), (1.25, .268, .070), (1.05, .285, .050), (.90, .300, .012)]
bulge_rings = []
for x, w, h in BULGE:                                  # (x, half-width, height)
    z = hood_z(x)
    bulge_rings.append([(x, -w, z - .03), (x, -w + .012, z + h * .55), (x, -w + .045, z + h * .93), (x, -w * .4, z + h), (x, 0, z + h + .003),
                        (x, w * .4, z + h), (x, w - .045, z + h * .93), (x, w - .012, z + h * .55), (x, w, z - .03)])
hood.rings(bulge_rings, "paint_purple")
for s in (1, -1):
    z = hood_z(1.56)
    lo, hi = sorted((s * .025, s * .185))
    hood.box((1.52, lo, z - .004), (1.566, hi, z + .043), "trim_black", .010)          # nostrils
    hood.box((1.555, lo + .02, z + .014), (1.569, hi - .02, z + .022), "alu", .002)
    for i in range(6):                                                               # louvres
        x = 1.00 + i * .085
        z = hood_z(x, s * .46)
        lo, hi = sorted((s * .37, s * .56))
        hood.box((x - .034, lo, z - .010), (x - .004, hi, z + .003), "trim_black")
        hood.box((x - .012, lo - .006, z - .004), (x + .040, hi + .006, z + .010), "paint_purple", .003, Matrix.Rotation(math.radians(14), 3, "Y"))
    z = hood_z(1.70, s * .50)                                                         # hood pins
    hood.tube([(1.70, s * .50, z - .004), (1.70, s * .50, z + .006)], .026, "chrome", 14)
    hood.tube([(1.70, s * .50, z + .004), (1.70, s * .50, z + .026)], .008, "chrome", 8)
hood_art = Part("HoodStripes", outline=False)
for y0, y1, colour in ((-.052, .052, "vinyl_pink"), (.066, .084, "vinyl_white"), (-.084, -.066, "vinyl_white")):
    v = [(x, y, hood_z(x) + h + .0065) for x, w, h in BULGE[1:] for y in (y0, y1)]
    hood_art.add(v, [[i, i + 1, i + 3, i + 2] for i in range(0, len(v) - 2, 2)], colour)

# ── Nose ─────────────────────────────────────────────────────────────────────
nose = Part("FrontDetails")
nose.box((1.86, -.37, .50), (1.888, .37, .672), "trim_black")
for i in range(6):
    z = .512 + i * .0285
    nose.box((1.88, -.36, z), (1.905, .36, z + .014), "paint_purple", .003)
nose.box((1.88, -.012, .505), (1.903, .012, .668), "paint_purple")
for s in (1, -1):
    nose.box((1.85, s * .54 - .155, .495), (1.893, s * .54 + .155, .677), "trim_black", .008)
    nose.box((1.88, s * .54 - .14, .512), (1.905, s * .54 + .14, .660), "headlight", .008)
    nose.box((1.765, s * .775 - .022, .60), (1.84, s * .775 + .012, .665), "amber", .006)
nose.box((1.955, -.16, .325), (1.968, .16, .415), "plate", .004)
detail = Part("LampDetail", outline=False)
for s in (1, -1):
    for i in range(7):
        y = s * .54 - .115 + i * .038
        detail.box((1.904, y - .0025, .520), (1.9075, y + .0025, .652), "lens_line")
    detail.box((1.906, s * .54 - .115, .628), (1.909, s * .54 - .03, .645), "lamp_glint")
for poly in word("SLIV", 0, .338, .062, False, gap=.16):
    detail.add([(1.970, a, b) for a, b in poly], [list(range(len(poly)))], "vinyl_purple")


def bumper(part, x_face, x_back, z0, z1, y, material, depth=.07, corner=.10):
    """A wrap-round bumper; x_face is its outermost point, x_back where the ends stop on the side."""
    way = 1 if x_face > x_back else -1
    path = [(x_back, y)] + [(x_face - way * corner + way * corner * math.sin(a), y - corner + corner * math.cos(a)) for a in [k * math.pi / 12 for k in range(7)]]
    path += [(x, -yy) for x, yy in path[::-1]]
    rings = []
    for i, (x, yy) in enumerate(path):
        a, b = Vector(path[max(i - 1, 0)]), Vector(path[min(i + 1, len(path) - 1)])
        t = (b - a).normalized()
        n = Vector((t.y, -t.x))
        if n.dot(Vector((x, yy))) > 0:
            n = -n
        o, inner = Vector((x, yy)), Vector((x, yy)) + n * depth
        mid = o + n * .014
        rings.append([(inner.x, inner.y, z0), (mid.x, mid.y, z0), (o.x, o.y, z0 + .018), (o.x, o.y, z1 - .018), (mid.x, mid.y, z1), (inner.x, inner.y, z1)])
    part.rings(rings, material)


bump = Part("Bumpers")
bumper(bump, 1.955, 1.64, .275, .455, .805, "plastic_black", .12, .17)
bumper(bump, 1.915, 1.64, .150, .270, .740, "paint_purple", .10, .17)      # painted chin
bumper(bump, 1.975, 1.66, .105, .135, .760, "trim_black", .16, .17)       # splitter
bumper(bump, TAIL - .085, -1.42, .240, .405, .815, "plastic_black", .09, .10)
bumper(bump, TAIL - .05, -1.42, .135, .235, .730, "paint_purple", .06, .09)
for y in (.44, -.44):
    bump.box((1.90, y - .10, .180), (1.925, y + .10, .240), "trim_black", .006)

# ── Sides ────────────────────────────────────────────────────────────────────
side = Part("SideDetails")
for s in (1, -1):
    side.box((-.72, s * .775 - .05, .105), (.92, s * .775 + .062, .185), "trim_black", .014)      # skirt
    for ax in (FRONT_AXLE, REAR_AXLE):                                                          # rolled arch lips
        side.lathe([(ARCH_R - .002, s * .79), (ARCH_R - .002, s * .848), (ARCH_R + .012, s * .848), (ARCH_R + .036, s * .826), (ARCH_R + .036, s * .79)],
                   "paint_purple", 28, closed=True, arc=(math.radians(-14), math.radians(194)), at=(ax, 0, ARCH_Z))
    side.box((-.29, s * .812 - .012, .795), (-.16, s * .812 + .012, .835), "trim_black", .006)     # door handle
    side.box((.57, s * .86 - .10, .925), (.66, s * .86 + .09, 1.045), "plastic_black", .022)        # mirror
    side.box((.59, s * .77 - .04, .905), (.66, s * .77 + .06, .945), "plastic_black", .010)
    side.box((TAIL + .05, s * .795 - .014, .83), (TAIL + .14, s * .795 + .012, .862), "marker_red", .005)
side.tube([(.88, -.70, .87), (.72, -.78, 1.30), (.60, -.83, 1.60)], .005, "trim_black", 5)      # whip aerial
for y0, y1 in ((.52, .02), (-.02, -.50)):                                                       # wipers
    side.tube([screen(y0, 0, .02) + Vector((.02, 0, -.01)), screen(y1, .10, .016)], .007, "trim_black", 5)

# ── Tail ─────────────────────────────────────────────────────────────────────
rear = Part("RearDetails")
lamps = Part("RearLamps")
for s in (1, -1):
    y0, y1 = .704, .785
    lo, hi = sorted((s * y0, s * y1))
    lamps.box((TAIL - .018, lo, .505), (TAIL + .005, hi, .815), "trim_black", .004)
    lamps.box((TAIL - .026, lo + .008, .640), (TAIL - .012, hi - .008, .805), "taillight", .003)
    lamps.box((TAIL - .026, lo + .008, .575), (TAIL - .012, hi - .008, .632), "amber", .003)
    lamps.box((TAIL - .026, lo + .008, .515), (TAIL - .012, hi - .008, .567), "headlight", .003)
rear.box((TAIL - .096, -.60, .280), (TAIL - .082, -.30, .372), "plate", .004)
for poly in word("SLIV", -.45, .294, .062, True, gap=.16):
    detail.add([(TAIL - .099, a, b) for a, b in poly], [list(range(len(poly)))], "vinyl_purple")
can = Part("_can")      # one fat cannon exhaust
PARTS.remove(can)
can.lathe([(.0, .10), (.036, .10), (.040, 0), (.052, 0), (.056, .012), (.056, .26)], "chrome", 24)
rear.add([Matrix.Translation((TAIL - .16, .46, .165)) @ Matrix.Rotation(math.radians(-90), 4, "Z") @ v for v in can.verts], can.faces, can.mats)

# ── Wheels: stretched tyres on deep-dish turbines, tops leaning in ───────────
def build_wheel(part):
    """Outer face towards -Y (the car's right)."""
    part.lathe([(.222, -.106), (.236, -.117), (.262, -.112), (.281, -.099), (TYRE_R, -.086), (TYRE_R, .086), (.281, .099), (.262, .112), (.236, .117), (.222, .106)], "rubber", 44)
    part.lathe([(.222, -.108), (.229, -.119), (.224, -.126), (.214, -.123), (.207, -.110), (.200, -.030), (.170, -.024), (.170, -.012), (.205, -.012), (.205, .106), (.222, .106)], "wheel_lip", 44)
    blades = 9
    for i in range(blades):
        a0 = i * math.tau / blades
        loop = []
        for r, a, w in ((.040, 0, .30), (.09, .10, .21), (.14, .26, .175), (.186, .46, .165)):
            loop.append((r, a0 + a - w, a0 + a + w))
        front = [(r * math.cos(a), -.052 + .20 * (r - .04), r * math.sin(a)) for r, a, _ in loop] + [(r * math.cos(a), -.034 + .06 * (r - .04), r * math.sin(a)) for r, _, a in loop[::-1]]
        back = [(x, y + .022, z) for x, y, z in front]
        n = len(front)
        f = []
        for k in range(3):
            f += [[k, k + 1, n - 2 - k, n - 1 - k], [n + k, n + n - 1 - k, n + n - 2 - k, n + k + 1]]
        f += [[k, (k + 1) % n, n + (k + 1) % n, n + k] for k in range(n)]
        part.add(front + back, f, "wheel_teal")
    for i in range(18):                                    # split-ring bolts
        a = (i + .5) * math.tau / 18
        part.lathe([(0, -.032), (.0065, -.032), (.0065, -.020)], "bolt_gold", 6, at=(.186 * math.cos(a), 0, .186 * math.sin(a)))
    part.lathe([(0, -.074), (.030, -.072), (.040, -.062), (.044, -.030)], "vinyl_pink", 20)
    return part


def build_brake(part):
    part.lathe([(.05, .020), (.150, .020), (.150, .038), (.05, .038)], "rotor", 32, closed=True)
    return part


for tag, ax in (("F", FRONT_AXLE), ("R", REAR_AXLE)):
    right = build_brake(build_wheel(Part("Wheel_%sR" % tag, (ax, -TRACK_Y, WHEEL_Z))))
    right.mirrored("Wheel_%sL" % tag, (ax, TRACK_Y, WHEEL_Z))
    cal = Part("Caliper_%sR" % tag, (ax, -TRACK_Y, WHEEL_Z))
    cal.lathe([(.105, .004), (.162, .004), (.162, .056), (.105, .056)], "caliper_pink", 8, closed=True, arc=(math.radians(140), math.radians(200)))
    cal.mirrored("Caliper_%sL" % tag, (ax, TRACK_Y, WHEEL_Z))
spare = build_wheel(Part("Spare", (HINGE_X, 0, FLOOR), parent="Tailgate"))
lay_flat = Matrix.Translation((-.37, 0, -.172)) @ Matrix.Rotation(math.radians(90), 4, "X")
spare.verts = [lay_flat @ (v * .93) for v in spare.verts]


# ── Assemble ─────────────────────────────────────────────────────────────────
objects = {}
for p in PARTS:
    flat_art = p.name in ("SideGraphics", "PanelLines")
    ob = make_object(p.name, p.verts, p.faces, p.mats, tidy=not flat_art)
    smooth(ob.data)
    if p.outline:
        add_outline(ob)
    ob.location = p.origin
    if p.name.startswith(("Wheel_", "Caliper_")):
        ob.rotation_euler.x = math.radians(CAMBER if p.name.endswith("L") else -CAMBER)
    objects[p.name] = ob
add_outline(body)
for p in PARTS:
    if p.parent:
        objects[p.name].parent = objects[p.parent]
        objects[p.name].location = p.origin - objects[p.parent].location

bpy.context.view_layer.update()
pts = [ob.matrix_world @ v.co for ob in [body, *objects.values()] for v in ob.data.vertices]
size = [(min(p[i] for p in pts), max(p[i] for p in pts)) for i in range(3)]
print("SLIV x %.3f..%.3f (length_m = %.3f)  width %.3f  z %.3f..%.3f  tris %d" % (
    *size[0], size[0][1] - size[0][0], size[1][1] - size[1][0], *size[2],
    sum(len(p.vertices) - 2 for ob in [body, *objects.values()] for p in ob.data.polygons)))
bpy.ops.object.select_all(action="DESELECT")
for ob in [body, *objects.values()]:
    ob.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
