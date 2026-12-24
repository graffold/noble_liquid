"""Co-op: a little British-style hatch with barn doors at the back, held open at 90 degrees.

The roof is open behind the front seats (a full pallet is taller than the car). The pallet rides half in the
car and half on a slide-out deck, with an open barn door standing along each side of it.

    blender --background --factory-startup --python tools/blender/build_co_op.py -- assets/vehicles/co_op.glb

Axes: nose = +X, up = +Z, metres, tyres on z = 0. The game turns it to face -Z
(mesh_yaw_deg = 90 in delivery_vehicle_database.gd). FLOOR and PALLET_X below must match
bed_height_m / pallet_view_z there.

Names matter to scripts/logistics/delivery_van_3d.gd:
  * Wheel_* spin and steer, Caliper_* only steer. NO other object name may contain
    "wheel", "tire", "tyre" or "rim" (so no "Trim"!), or it starts spinning too.
  * materials with "tail", "brake" or "lens_red" light up under braking.
  * "paint" = satin paint, "outline"/"_ink" = flat ink, "glass" = see-through.
"""
import math
import sys

import bpy  # first: it makes bmesh and mathutils importable
import bmesh
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "assets/vehicles/co_op.glb"

# ── The numbers worth playing with ───────────────────────────────────────────
FRONT_AXLE, REAR_AXLE = 1.36, -1.10
TYRE_R, TRACK_Y = 0.31, 0.755
ARCH_Z, ARCH_R = 0.325, 0.345
FLOOR = 0.46           # pallet floor = bed_height_m
PALLET_X = -1.52       # pallet centre (1.22 m long: about half in the car, half between the doors)
TAIL = -1.60           # back of the body
HINGE_X, HINGE_Y = TAIL - .015, .70     # barn door hinges; the open doors run straight back from here
DOOR_W, DOOR_T = .67, .055              # each door is half the opening wide
DECK_END = -2.17       # end of the slide-out deck
ROOF_END = -.42        # the roof is open behind this
OUTLINE = 0.008

COLORS = {   # name: (r, g, b, metallic, roughness)
    "paint_green": (.006, .115, .055, 0, .5), "roof_cream": (.70, .57, .36, 0, .5),
    "vinyl_cream": (.70, .57, .36, 0, .4), "vinyl_green": (.006, .115, .055, 0, .4),
    "plastic_black": (.045, .045, .05, 0, .75), "gloss_black": (.02, .02, .025, 0, .3),
    "bed_floor": (.10, .10, .11, 0, .8), "interior": (.10, .10, .11, 0, .7),
    "wood": (.50, .25, .09, 0, .6), "wood_dark": (.34, .15, .05, 0, .65),
    "leather": (.33, .13, .045, 0, .6), "seat_black": (.08, .08, .09, 0, .8),
    "canvas": (.045, .045, .055, 0, .9), "canvas_strap": (.33, .13, .045, 0, .8),
    "glass": (.02, .03, .035, 0, .03), "glass_shine": (.8, .9, 1, 0, 1),
    "headlight": (1, .97, .85, 0, 1), "lens_line": (.55, .6, .68, 0, .3), "lamp_glint": (1, 1, 1, 0, 1),
    "amber": (1, .55, .05, 0, 1), "taillight": (.9, .02, .02, 0, 1), "plate": (.95, .95, .92, 0, .5),
    "chrome": (.85, .87, .90, 1, .08), "alu": (.66, .67, .70, .6, .35),
    "rubber": (.05, .05, .06, 0, .9), "rotor": (.40, .41, .44, .5, .4),
    "wheel_cream": (.70, .57, .36, 0, .35), "wheel_lip": (.86, .87, .90, .3, .25),
    "caliper_red": (.75, .03, .03, 0, .4), "outline": (.005, .005, .012, 0, 1), "ink": (.005, .005, .012, 0, 1),
}
MATS = {}


def mat(name):
    if name not in MATS:
        r, g, b, met, rough = COLORS[name]
        m = bpy.data.materials.new("cop_" + name)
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
    return .805 - max(0.0, z - .93) * .20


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


TOP = [(TAIL, .935), (-1.2, .95), (.80, .95), (1.20, .925), (1.52, .885), (1.74, .845), (1.86, .805), (1.94, .745), (1.975, .70), (1.99, .66)]
WIDE = [(TAIL, .955), (TAIL + .12, .985), (-1.1, 1.0), (1.36, 1.0), (1.62, .985), (1.80, .950), (1.90, .905), (1.96, .855), (1.99, .81)]


def section(x):
    k, t = lerp_table(WIDE, x), lerp_table(TOP, x)
    half = [(.72, .17), (.80, .21), (.835, .31), (.853, .46), (.853, t - .27), (.842, t - .13), (.818, t - .045), (.785, t - .010), (.735, t)]
    crown = [(.50, t + .022), (.25, t + .034)]
    right = [(x, -y * k, z) for y, z in half + crown]
    left = [(x, y * k, z) for y, z in half + crown][::-1]
    return right + [(x, 0, t + .038)] + left


stations = sorted({round(TAIL + i * .08, 3) for i in range(42)} | {.80, 1.52, 1.74, 1.80, 1.86, 1.90, 1.94, 1.96, 1.975, 1.99})
shell = Part("_shell")
shell.rings([section(x) for x in stations], "paint_green")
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
                                 "plastic_black", 48, at=(ax, 0, ARCH_Z)))
cutter(lambda p: p.box((TAIL - .2, -.665, FLOOR - .012), (-.80, .665, 1.4), "bed_floor"))
cutter(lambda p: p.box((-.74, -.73, .25), (.74, .73, 1.4), "interior"))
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
        if hit is None or (not top and abs(hit.y) < .6):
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



# Plain one-line letters, (across, up) in units of the letter height.
LETTERS = {
    "C": [[(.60, .80), (.46, .97), (.16, .97), (0, .80), (0, .20), (.16, .03), (.46, .03), (.60, .20)]],
    "O": [[(.30, .97), (.16, .97), (0, .80), (0, .20), (.16, .03), (.46, .03), (.62, .20), (.62, .80), (.46, .97), (.30, .97)]],
    "P": [[(.04, 0), (.04, .97), (.46, .97), (.60, .84), (.60, .56), (.46, .43), (.04, .43)]],
    "-": [[(0, .48), (.32, .48)]],
}


def word(text, a0, b0, height, weight, way=1, gap=.26):
    """Quads for `text` centred on a0 with its foot at b0. way = -1 reads towards minus."""
    widths = [max(p[0] for line in LETTERS[c] for p in line) for c in text]
    pen, out = -(sum(widths) + gap * (len(text) - 1)) / 2, []
    for c, w in zip(text, widths):
        for line in LETTERS[c]:
            out += stroke([(a0 + way * (pen + x) * height, b0 + y * height) for x, y in line], weight * height)
        pen += w + gap
    return out


def aimed(part, profile, material, at, facing, seg=32):
    """Spin (radius, out) points round an axis at `at` that points along `facing`."""
    p = Part("_aim")
    PARTS.remove(p)
    p.lathe(profile, material, seg)
    q = Vector((0, 1, 0)).rotation_difference(Vector(facing).normalized())
    part.add([q @ v + Vector(at) for v in p.verts], p.faces, p.mats)


art = Part("SideGraphics", outline=False)
lines = Part("PanelLines", outline=False)
DOOR = [(.74, .30), (.76, .60), (.72, .92), (-.38, .92), (-.40, .80), (-.40, .30)]
for side in (-1, 1):
    way = 1 if side < 0 else -1                            # reading direction along x
    cx, cz = .18, .640
    for q in word("CO-OP", cx, cz - .105, .21, .20, way):
        lay(art, q, "vinyl_cream", side, .004)
    for z, w in ((cz + .152, .020), (cz - .150, .020)):                                              # sign-painter's lines
        for q in stroke([(cx - .44, z), (cx + .44, z)], w * .5):
            lay(art, q, "vinyl_cream", side, .004)
    for q in stroke(DOOR, .008, closed=True):
        lay(lines, q, "ink", side, .004)
    for q in stroke([(-1.40, .74), (-1.40, .87), (-1.25, .87), (-1.25, .74)], .006, closed=True):    # fuel flap
        if side < 0:
            lay(lines, q, "ink", side, .004)
    for q in stroke([(.80, .79), (1.10, .775), (1.50, .745), (1.75, .69)], .007):                    # clamshell bonnet edge
        lay(lines, q, "ink", side, .004)
for s in (1, -1):                                          # bonnet stripes, cream with a pinstripe
    for y0, y1 in ((.20, .40), (.425, .440)):
        n = 12
        for i in range(n):
            a, b = .84 + (1.86 - .84) * i / n, .84 + (1.86 - .84) * (i + 1) / n
            taper = lambda x: 1 - .12 * max(0, x - 1.4) / .5
            lay(art, [(a, s * y0 * taper(a)), (b, s * y0 * taper(b)), (b, s * y1 * taper(b)), (a, s * y1 * taper(a))], "vinyl_cream", top=True, lift=.004)

# ── Cab: black pillars under a floating cream roof; open behind the front seats ──
roof = Part("Roof")
def cross(x0, x1, z0, z1, y, crown, material, part, n=10):
    """A gently crowned beam from one side of the cab to the other."""
    rings = []
    for i in range(n + 1):
        t = -1 + 2 * i / n
        up = crown * (1 - t * t)
        rings.append([(x0, t * y, z0 + up), (x1, t * y, z0 + up), (x1, t * y, z1 + up), (x0, t * y, z1 + up)])
    part.rings(rings, material)




ROOF_Z = 1.40
cross(ROOF_END, .36, ROOF_Z - .035, ROOF_Z, .712, .030, "roof_cream", roof)
roof.box((.33, -.60, ROOF_Z - .032), (.40, .60, ROOF_Z - .004), "roof_cream", .010)
RAIL = [(.37, 1.345), (.40, 1.365), (.34, 1.402), (TAIL + .08, 1.402), (TAIL + .015, 1.375), (TAIL + .005, 1.335)]
roof.slab(RAIL, "roof_cream", .065)                       # the roof edge carries on to the back corners
posts = Part("Posts")
posts.slab([(.83, .93), (.755, .93), (.345, 1.35), (.40, 1.36)], "gloss_black", .05)
posts.slab([(-.345, .93), (-.44, .93), (-.44, 1.35), (-.345, 1.35)], "gloss_black", .05)
posts.slab([(TAIL + .115, .92), (TAIL + .005, .92), (TAIL + .005, 1.345), (TAIL + .15, 1.345)], "gloss_black", .06)
seals = Part("WindowSeals")
FRONT_WIN = [(.745, .950), (.350, 1.348), (-.345, 1.348), (-.345, .950)]
REAR_WIN = [(-.440, .950), (-.440, 1.348), (TAIL + .150, 1.348), (TAIL + .115, .950)]
glass = Part("SideGlass", outline=False)
shine = Part("GlassShine", outline=False)
for win in (FRONT_WIN, REAR_WIN):
    glass.slab(win, "glass", .006, inset=.020)
    for s in (1, -1):
        seals.tube([(x, s * (cab_y(z) - .012), z) for x, z in win], .010, "plastic_black", 6, closed=True)
for s in (1, -1):
    for x0, w in ((.12, .14), (.32, .04), (-.86, .14), (-.66, .04)):
        shine.add([(x, s * (cab_y(z) - .034), z) for x, z in [(x0, .97), (x0 + w, .97), (x0 + w - .24, 1.33), (x0 - .24, 1.33)]], [[0, 1, 2, 3]], "glass_shine")
# the fabric sunroof, rolled forward out of the pallet's way
roll = Part("RolledSunroof")
roll.tube([(ROOF_END + .07, y, ROOF_Z + .052 + .030 * (1 - (y / .70) ** 2)) for y in [-.62 + i * .124 for i in range(11)]], .052, "canvas", 14)
for y in (-.40, 0, .40):
    z = ROOF_Z + .052 + .030 * (1 - (y / .70) ** 2)
    roll.tube([(ROOF_END + .07, y - .022, z), (ROOF_END + .07, y + .022, z)], .058, "canvas_strap", 14)


def screen(u, v, out=0.0):
    """A point on the windscreen: u -1..1 across, v 0..1 up."""
    z = .955 + v * .415
    return Vector((.830 - v * .455 + .045 * (1 - u * u) + out, u * (cab_y(z) - .045), z + out * .6))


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
screen_patch(shine, [(-.62, .06), (-.34, .06), (.02, .90), (-.26, .90)], "glass_shine", -.012)
screen_patch(shine, [(-.24, .06), (-.15, .06), (.21, .90), (.12, .90)], "glass_shine", -.012)
seals.tube([screen(u / 6, 0, .004) for u in range(-6, 7)] + [screen(1, v / 4, .004) for v in range(1, 5)]
           + [screen(u / 6, 1, .004) for u in range(5, -7, -1)] + [screen(-1, v / 4, .004) for v in range(3, 0, -1)],
           .012, "plastic_black", 6, closed=True)

# ── Inside: two leather seats, dash with the big round clock, and a beer-stopper rack ──
inside = Part("Interior")
for y in (.34, -.34):
    inside.box((-.36, y - .23, .36), (.14, y + .23, .54), "seat_black", .04)
    inside.box((-.30, y - .15, .52), (.12, y + .15, .555), "leather", .012)
    lean = Matrix.Rotation(math.radians(-13), 3, "Y")
    inside.box((-.46, y - .22, .48), (-.32, y + .22, 1.06), "seat_black", .045, lean)
    inside.box((-.365, y - .14, .58), (-.305, y + .14, .98), "leather", .012, lean)
    inside.box((-.54, y - .12, 1.07), (-.44, y + .12, 1.22), "seat_black", .035, lean)
inside.box((.50, -.72, .68), (.78, .72, .92), "interior", .03)
inside.box((.488, -.70, .76), (.51, .70, .84), "wood", .006)
aimed(inside, [(0, .012), (.095, .012), (.095, .030), (.115, .030), (.120, -.03)], "chrome", (.50, 0, .85), (-1, 0, .1))
aimed(inside, [(0, .016), (.092, .016)], "plate", (.50, 0, .85), (-1, 0, .1))
inside.box((-.30, -.07, .30), (.52, .07, .46), "interior", .02)
wheel_mid, tilt = Vector((.38, .34, .88)), Matrix.Rotation(math.radians(-24), 3, "Y")
ring = [wheel_mid + tilt @ Vector((0, math.cos(a) * .165, math.sin(a) * .165)) for a in [k * math.tau / 20 for k in range(20)]]
inside.tube(ring, .013, "wood_dark", 6, closed=True)
for a in (0, math.pi, -math.pi / 2):
    inside.tube([wheel_mid, wheel_mid + tilt @ Vector((0, math.cos(a) * .16, math.sin(a) * .16))], .012, "alu", 6)
inside.tube([wheel_mid, (.56, .34, .82)], .02, "plastic_black", 6)
rack = Part("CabRack")
for y in (-.56, -.19, .19, .56):
    rack.tube([(-.77, y, .92), (-.77, y, 1.34)], .013, "chrome", 8)
for z in (1.06, 1.20, 1.34):
    rack.tube([(-.77, -.70, z), (-.77, .70, z)], .016, "chrome", 8)

# ── Load bay: wooden boards that carry on over a slide-out deck ───────────────
bay = Part("LoadFloor")
deck = Part("SlideDeck")
for i in range(9):
    y = -.484 + i * .121
    shade = "wood" if i % 2 else "wood_dark"
    bay.box((TAIL - .005, y - .056, FLOOR - .020), (-.81, y + .056, FLOOR - .002), shade, .003)
    deck.box((DECK_END, y - .056, FLOOR - .020), (TAIL - .012, y + .056, FLOOR - .002), shade, .003)
deck.box((DECK_END - .018, -.555, FLOOR - .055), (DECK_END + .004, .555, FLOOR - .004), "alu", .005)
for s in (1, -1):
    lo, hi = sorted((s * .542, s * .562))
    deck.box((DECK_END, lo, FLOOR - .055), (TAIL - .012, hi, FLOOR - .004), "alu", .004)
    deck.box((DECK_END + .01, s * .30 - .025, FLOOR - .075), (TAIL + .05, s * .30 + .025, FLOOR - .022), "alu", .006)
    deck.tube([(DECK_END + .16, s * .30, FLOOR - .07), (TAIL + .03, s * .30, .27)], .016, "alu", 8)
    lo = math.asin((FLOOR - ARCH_Z) / (ARCH_R + .02))      # boxes over the back wheels, clear of the pallet
    at = (REAR_AXLE, 0, ARCH_Z)
    bay.lathe([(ARCH_R + .004, s * .548), (ARCH_R + .022, s * .548), (ARCH_R + .022, s * .69), (ARCH_R + .004, s * .69)], "plastic_black", 20,
              closed=True, arc=(lo, math.pi - lo), at=at)
    n = 16
    arc = [(at[0] + (ARCH_R + .01) * math.cos(lo + (math.pi - 2 * lo) * i / n), ARCH_Z + (ARCH_R + .01) * math.sin(lo + (math.pi - 2 * lo) * i / n)) for i in range(n + 1)]
    bay.add([(x, s * .550, z) for x, z in arc] + [(x, s * .562, z) for x, z in arc],
            [list(range(n + 1)), list(range(n + 1, 2 * n + 2))[::-1]] + [[i, i + 1, n + 2 + i, n + 1 + i] for i in range(n)] + [[n, 0, n + 1, 2 * n + 1]], "plastic_black")


# ── Barn doors, standing open at 90 degrees ──────────────────────────────────
def round_box(a0, a1, b0, b1, r, n=5):
    """Rounded rectangle; r = corner radii from (a0, b0) round by (a1, b0), (a1, b1), (a0, b1)."""
    out = []
    for (a, b, sa, sb, start), rad in zip(((a0, b0, 1, 1, 180), (a1, b0, -1, 1, 270), (a1, b1, -1, -1, 0), (a0, b1, 1, -1, 90)), r):
        for k in range(n + 1):
            t = math.radians(start + 90 * k / n)
            out.append((a + sa * rad + rad * math.cos(t), b + sb * rad + rad * math.sin(t)))
    return out


Z0, Z1 = FLOOR + .005, 1.385
right = Part("BarnDoorR", (HINGE_X, -HINGE_Y, 0))            # local: back along -X; outer skin at y = 0, inside at y = +DOOR_T
pane = Part("BarnGlassR", (HINGE_X, -HINGE_Y, 0), outline=False)
edge = lambda grow: round_box(0 - grow, DOOR_W + grow, Z0 - grow, Z1 + grow, [.03, .03, .04, .10])
hole = lambda grow: round_box(.095 - grow, DOOR_W - .085 + grow, .985 - grow, 1.315 + grow, [.035, .035, .045, .075])
loops = [(hole(0), DOOR_T), (hole(0), .010), (hole(.010), 0), (edge(-.014), 0), (edge(0), .012), (edge(0), DOOR_T - .008), (edge(-.010), DOOR_T)]
right.rings([[(-d, y, z) for d, z in loop] for loop, y in loops], "paint_green", closed=True)
right.box((-DOOR_W + .05, DOOR_T - .004, Z0 + .06), (-.06, DOOR_T + .010, .90), "interior", .006)       # inside panel
for i in range(4):
    z = Z0 + .12 + i * .085
    right.box((-DOOR_W + .09, DOOR_T + .006, z), (-.10, DOOR_T + .016, z + .045), "wood" if i % 2 else "wood_dark", .004)
right.tube([(-d, .008, z) for d, z in hole(.004)], .011, "plastic_black", 6, closed=True)
right.box((-DOOR_W + .004, -.010, .935), (-.004, .006, .957), "alu", .004)                           # belt line carries on
right.box((-DOOR_W + .03, -.030, .80), (-DOOR_W + .075, .004, .895), "chrome", .010)                    # handle
right.tube([(-DOOR_W + .10, -.010, .965), (-DOOR_W + .13, -.016, 1.00), (-.20, -.012, 1.09)], .007, "plastic_black", 6)     # wiper
for z in (.60, .87, 1.22):                                                                             # hinges
    right.tube([(.004, .012, z - .035), (.004, .012, z + .035)], .015, "chrome", 10)
pane.add([(-d, y, z) for y in (.022, .028) for d, z in hole(.004)], [list(range(24)), list(range(24, 48))[::-1]], "glass")
for d, w in ((.20, .10), (.34, .03)):
    pane.add([(-d, .018, 1.00), (-d - w, .018, 1.00), (-d - w - .15, .018, 1.30), (-d - .15, .018, 1.30)], [[0, 1, 2, 3]], "glass_shine")
right.mirrored("BarnDoorL", (HINGE_X, HINGE_Y, 0))
pane.mirrored("BarnGlassL", (HINGE_X, HINGE_Y, 0))


# ── Bonnet scoop ─────────────────────────────────────────────────────────────
def hood_z(x, y=0.0):
    """Height of the bonnet under (x, y)."""
    return SKIN.ray_cast(Vector((x, y, 2)), Vector((0, 0, -1)))[0].z


hood = Part("BonnetScoop")
rings = []
for x, w, h in ((1.50, .155, .052), (1.485, .165, .060), (1.40, .165, .058), (1.28, .155, .036), (1.16, .135, .006)):
    z = hood_z(x)
    rings.append([(x, -w, z - .03), (x, -w + .010, z + h * .6), (x, -w + .035, z + h), (x, w - .035, z + h), (x, w - .010, z + h * .6), (x, w, z - .03)])
hood.rings(rings, "paint_green")
z = hood_z(1.50)
hood.box((1.47, -.130, z + .004), (1.506, .130, z + .040), "gloss_black", .008)
hood.box((1.50, -.120, z + .019), (1.509, .120, z + .025), "chrome", .002)

# ── Nose: big round lamps, chrome hexagon grille ─────────────────────────────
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


nose = Part("FrontDetails")
detail = Part("LampDetail", outline=False)


def nose_x(y, z):
    return SKIN.ray_cast(Vector((3, y, z)), Vector((-1, 0, 0)))[0].x


for s in (1, -1):
    y, z = s * .545, .690
    aim = Vector((1, s * .22, .24)).normalized()
    at = Vector((nose_x(y, z) + .006, y, z))
    aimed(nose, [(.140, -.10), (.142, .012), (.136, .024), (.124, .028), (.114, .014)], "chrome", at, aim, 36)
    aimed(nose, [(0, .036), (.050, .033), (.090, .024), (.118, .008)], "headlight", at, aim, 36)
    up = Vector((0, 0, 1)) - aim * aim.z
    up.normalize()
    across = up.cross(aim)
    for i in range(-3, 4):
        c = at + aim * .037 + across * (i * .026)
        h = .085 - abs(i) * .008
        detail.add([c - across * .0022 - up * h, c + across * .0022 - up * h, c + across * .0022 + up * h, c - across * .0022 + up * h], [[0, 1, 2, 3]], "lens_line")
    c = at + aim * .040 - across * .035 + up * .055
    detail.add([c, c + across * .05, c + across * .05 + up * .02, c + up * .02], [[0, 1, 2, 3]], "lamp_glint")
    aimed(nose, [(0, .012), (.026, .010), (.034, 0), (.034, -.03)], "amber", (nose_x(s * .60, .530) + .012, s * .60, .530), (1, s * .20, 0), 20)

HEX = [(-.375, .610), (-.300, .690), (.300, .690), (.375, .610), (.330, .505), (-.330, .505)]
nose.rings([[(x, y, z) for y, z in HEX] for x in (1.94, 1.998)], "gloss_black")
nose.tube([(2.000, y, z) for y, z in HEX], .015, "alu", 8, closed=True)
for z, w in ((.545, .335), (.585, .350), (.625, .345), (.662, .315)):
    nose.box((1.995, -w, z - .006), (2.008, w, z + .006), "chrome", .003)
bump = Part("Bumpers")
bumper(bump, 2.035, 1.72, .375, .490, .846, "paint_green", .16, .17)
bumper(bump, 2.015, 1.72, .195, .385, .842, "gloss_black", .15, .17)
bumper(bump, 2.045, 1.72, .165, .205, .850, "plastic_black", .18, .17)
for s in (1, -1):                                          # brake ducts with fog lamps
    aimed(bump, [(.066, -.04), (.066, .012), (.052, .014), (.050, 0)], "chrome", (2.010, s * .50, .290), (1, 0, 0), 24)
    aimed(bump, [(0, .010), (.048, .004)], "headlight", (2.010, s * .50, .290), (1, 0, 0), 24)
for z in (.255, .300, .345):
    bump.box((2.005, -.36, z - .006), (2.020, .36, z + .006), "plastic_black", .002)
nose.box((2.034, -.26, .380), (2.046, .26, .482), "plate", .004)
for q in word("CO-OP", 0, .403, .056, .20):
    detail.add([(2.048, a, b) for a, b in q], [[0, 1, 2, 3]], "vinyl_green")

# ── Sides: black arches and sills, chrome belt line ──────────────────────────
side = Part("SideDetails")
for s in (1, -1):
    side.box((REAR_AXLE + .33, s * .80 - .06, .165), (FRONT_AXLE - .33, s * .80 + .068, .285), "plastic_black", .016)
    for ax in (FRONT_AXLE, REAR_AXLE):
        side.lathe([(ARCH_R - .004, s * .78), (ARCH_R - .004, s * .868), (ARCH_R + .012, s * .874), (ARCH_R + .052, s * .862), (ARCH_R + .058, s * .78)],
                   "plastic_black", 30, closed=True, arc=(math.radians(-22), math.radians(202)), at=(ax, 0, ARCH_Z))
    side.tube([(x, s * (cab_y(.945) + .004), .945) for x in (.80, .2, -.4, -1.0, TAIL + .01)], .015, "alu", 8)
    side.box((-.31, s * .846 - .012, .800), (-.16, s * .846 + .016, .835), "chrome", .010)                    # door handle
    side.box((.86, s * .848 - .010, .690), (1.00, s * .848 + .012, .755), "chrome", .010)                     # side vent with repeater
    side.box((.885, s * .860 - .006, .706), (.975, s * .860 + .006, .739), "amber", .005)
    side.box((.575, s * .885 - .08, .990), (.660, s * .885 + .070, 1.085), "roof_cream", .032)                   # mirrors
    side.box((.566, s * .885 - .060, 1.004), (.578, s * .885 + .050, 1.072), "alu", .004)
    side.box((.590, s * .79 - .04, .945), (.650, s * .79 + .08, 1.005), "gloss_black", .012)
for y0, y1 in ((.50, .02), (-.04, -.52)):                                                                    # wipers
    side.tube([screen(y0, 0, .02) + Vector((.02, 0, -.01)), screen(y1, .10, .016)], .007, "plastic_black", 5)

# ── Tail: lamps on the corners, so they still show with the doors open ───────
rear = Part("RearDetails")
lamps = Part("RearLamps")
for s in (1, -1):
    lo, hi = sorted((s * .716, s * .806))
    lamps.box((TAIL - .020, lo, .555), (TAIL + .01, hi, .875), "chrome", .010)
    lamps.box((TAIL - .032, lo + .010, .715), (TAIL - .012, hi - .010, .863), "taillight", .006)
    lamps.box((TAIL - .032, lo + .010, .640), (TAIL - .012, hi - .010, .708), "amber", .006)
    lamps.box((TAIL - .032, lo + .010, .568), (TAIL - .012, hi - .010, .633), "headlight", .006)
bumper(bump, TAIL - .075, -1.40, .260, .400, .815, "paint_green", .09, .12)
bumper(bump, TAIL - .055, -1.40, .165, .265, .805, "plastic_black", .08, .12)
bumper(bump, TAIL - .082, -1.44, .388, .404, .818, "chrome", .03, .12)
rear.box((TAIL - .090, -.70, .280), (TAIL - .072, -.36, .372), "plate", .004)
for q in word("CO-OP", -.53, .306, .038, .20, -1):
    detail.add([(TAIL - .092, a, b) for a, b in q], [[0, 1, 2, 3]], "vinyl_green")
for s in (1, -1):                                           # twin pipes in the middle
    aimed(rear, [(0, -.06), (.034, -.06), (.036, .02), (.046, .02), (.050, .006), (.050, -.18)], "chrome", (TAIL - .125, s * .062, .215), (-1, 0, 0), 24)


# ── Wheels: chunky eight-spoke rally wheels ──────────────────────────────────
def build_wheel(part):
    """Outer face towards -Y (the car's right)."""
    part.lathe([(.215, -.088), (.228, -.098), (.268, -.098), (.298, -.086), (TYRE_R, -.070), (TYRE_R, .070), (.298, .086), (.268, .098), (.228, .098), (.215, .088)], "rubber", 44)
    part.lathe([(.215, -.090), (.224, -.101), (.216, -.106), (.205, -.100), (.198, -.050), (.170, -.040), (.170, -.022), (.200, -.022), (.200, .088), (.215, .088)], "wheel_lip", 44)
    for i in range(8):
        a = i * math.tau / 8
        out, across = Vector((math.cos(a), 0, math.sin(a))), Vector((-math.sin(a), 0, math.cos(a)))
        spoke = []
        for r, w, y in ((.040, .028, -.078), (.110, .019, -.070), (.160, .021, -.060), (.200, .036, -.056)):
            spoke.append([out * r - across * w + Vector((0, y + .012, 0)), out * r - across * w * .55 + Vector((0, y, 0)), out * r + across * w * .55 + Vector((0, y, 0)),
                          out * r + across * w + Vector((0, y + .012, 0)), out * r + across * w + Vector((0, y + .034, 0)), out * r - across * w + Vector((0, y + .034, 0))])
        part.rings(spoke, "wheel_cream")
    part.lathe([(0, -.082), (.050, -.082), (.062, -.074), (.066, -.040)], "wheel_cream", 24)
    part.lathe([(0, -.098), (.022, -.096), (.030, -.088), (.032, -.074)], "chrome", 18)
    for i in range(4):
        a = (i + .5) * math.tau / 4
        part.lathe([(0, -.092), (.008, -.092), (.008, -.078)], "chrome", 6, at=(.045 * math.cos(a), 0, .045 * math.sin(a)))
    part.lathe([(.05, .010), (.150, .010), (.150, .028), (.05, .028)], "rotor", 32, closed=True)
    return part


for tag, ax in (("F", FRONT_AXLE), ("R", REAR_AXLE)):
    w = build_wheel(Part("Wheel_%sR" % tag, (ax, -TRACK_Y, TYRE_R)))
    w.mirrored("Wheel_%sL" % tag, (ax, TRACK_Y, TYRE_R))
    cal = Part("Caliper_%sR" % tag, (ax, -TRACK_Y, TYRE_R))
    cal.lathe([(.105, -.006), (.162, -.006), (.162, .046), (.105, .046)], "caliper_red", 8, closed=True, arc=(math.radians(140), math.radians(200)))
    cal.mirrored("Caliper_%sL" % tag, (ax, TRACK_Y, TYRE_R))


# ── Assemble ─────────────────────────────────────────────────────────────────
objects = {}
for p in PARTS:
    flat_art = p.name in ("SideGraphics", "PanelLines")
    ob = make_object(p.name, p.verts, p.faces, p.mats, tidy=not flat_art)
    smooth(ob.data)
    if p.outline:
        add_outline(ob)
    ob.location = p.origin
    objects[p.name] = ob
add_outline(body)

bpy.context.view_layer.update()
pts = [ob.matrix_world @ v.co for ob in [body, *objects.values()] for v in ob.data.vertices]
size = [(min(p[i] for p in pts), max(p[i] for p in pts)) for i in range(3)]
print("CO-OP x %.3f..%.3f (length_m = %.3f)  width %.3f  z %.3f..%.3f  tris %d" % (
    *size[0], size[0][1] - size[0][0], size[1][1] - size[1][0], *size[2],
    sum(len(p.vertices) - 2 for ob in [body, *objects.values()] for p in ob.data.polygons)))
bpy.ops.object.select_all(action="DESELECT")
for ob in [body, *objects.values()]:
    ob.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
