"""Maple Meadows' farm kit: every barn, tree and corn row the 3D map is planted with, in one file.

    blender --background --factory-startup --python tools/blender/build_farm_kit.py -- assets/maple_meadows/farm_kit.glb

Each thing is ONE object standing on z = 0 with its front to -Y (south in the game), in metres. scripts/logistics/
maple_meadows.gd and dirt_lesson.gd place them by name. The look is "Storybook Red Barn": red boards, cream trim, dark roofs, a quilt
square on every barn. Your own brewery keeps the look it has in the yard. Plants are kept to a few dozen triangles, because there are thousands of them.
"""
import math
import random
import sys

import bpy  # first: it makes bmesh and mathutils importable
import bmesh
from mathutils import Matrix, Vector

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "assets/maple_meadows/farm_kit.glb"

COLORS = {"barn_red": "a83c2c", "barn_dark": "7d2d20", "trim": "f3ead8", "roof": "4e4a4c", "roof_blue": "5f7686", "wood": "a9744a", "wood_dark": "6b4a32",
          "steel": "c3cacc", "steel_dark": "8b979b", "stone": "9a9283", "window": "f2cf7e", "door": "3a5a48", "cream": "efe0c0", "hay": "e0b548", "hay_dark": "bd8f33",
          "corn": "6f9a3a", "corn_dark": "517a2c", "tassel": "e3bf62", "wheat": "dcb352", "wheat_top": "efd083", "maple": "d8702c", "maple_red": "b8432a", "maple_gold": "e6a63a",
          "oak": "5f8a3c", "oak_dark": "4b7332", "bark": "6a4c36", "pumpkin": "e07a28", "stem": "5a6b33", "sign_red": "c23b2a", "sign_white": "fbf5f0", "navy": "1b3342",
          "gold": "f2cf7e", "rubber": "2c2a2a", "denim": "4a6d8c", "straw": "e8cf86", "rock": "8a8d90", "rock_dark": "6c7276", "snow": "f6f8fa", "hill": "7f9a55", "copper": "d98a4a", "woods": "5d7a45", "pine": "41643c",
          "board2": "93301f", "quilt1": "f2cf7e", "quilt2": "3a5a78", "quilt3": "fbf5f0", "seam": "3c393b", "bunt1": "a83c2c", "bunt2": "f2cf7e", "bunt3": "3a8b95",
          "home": "cfc6b4", "home_black": "34383a", "home_roof": "46494b", "glass": "a9d0e0", "sour": "7a4a9a", "verdigris": "6fb79c", "dark": "17191c",
          "path": "7d8387", "leaf": "4f8a3c", "awning": "2f6b58"}
MATS = {}
random.seed(5)


def mat(name):
    if name not in MATS:
        m = bpy.data.materials.new("fk_" + name)
        rgb = [int(COLORS[name][i:i + 2], 16) / 255 for i in (0, 2, 4)]
        lin = [c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4 for c in rgb]
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = (*lin, 1)
        b.inputs["Roughness"].default_value = .45 if "steel" in name else .85
        b.inputs["Metallic"].default_value = .3 if "steel" in name else 0
        m.use_backface_culling = False
        MATS[name] = m
    return MATS[name]


class Thing:
    """One object, built up from simple solids."""

    def __init__(self, name):
        self.name, self.bm, self.used = name, bmesh.new(), []

    def slot(self, col):
        if col not in self.used:
            self.used.append(col)
        return self.used.index(col)

    def _add(self, make, col, at, rot=(0, 0, 0), smooth=False, bevel=0.0):
        t = bmesh.new()
        make(t)
        if bevel:
            bmesh.ops.bevel(t, geom=t.edges[:], offset=bevel, segments=1, affect="EDGES")
        spin = Matrix.Rotation(rot[2], 4, "Z") @ Matrix.Rotation(rot[1], 4, "Y") @ Matrix.Rotation(rot[0], 4, "X")
        t.transform(Matrix.Translation(at) @ spin)
        s = self.slot(col)
        for f in t.faces:
            f.material_index, f.smooth = s, smooth
        me = bpy.data.meshes.new("t")
        t.to_mesh(me)
        t.free()
        self.bm.from_mesh(me)
        bpy.data.meshes.remove(me)

    def box(self, col, at, size, rot=(0, 0, 0), bevel=0.0):
        """at = middle of the bottom face"""
        def make(t):
            bmesh.ops.create_cube(t, size=1)
            t.transform(Matrix.Translation((0, 0, size[2] / 2)) @ Matrix.Diagonal((*size, 1)))
        self._add(make, col, at, rot, bevel=bevel)

    def cone(self, col, at, r0, r1, h, n=16, rot=(0, 0, 0), smooth=True):
        def make(t):
            bmesh.ops.create_cone(t, cap_ends=True, segments=n, radius1=r0, radius2=r1, depth=h)
            t.transform(Matrix.Translation((0, 0, h / 2)))
        self._add(make, col, at, rot, smooth and n > 8)

    def ball(self, col, at, size, bumps=.12, detail=2, seed=0):
        def make(t):
            bmesh.ops.create_icosphere(t, subdivisions=detail, radius=1)
            r = random.Random(seed)
            for v in t.verts:
                v.co *= 1 + r.uniform(-bumps, bumps)
            t.transform(Matrix.Diagonal((*size, 1)))
        self._add(make, col, at, smooth=bumps == 0)

    def prism(self, col, outline, y0, y1, smooth=False):
        """An outline of (x, z) points, pushed from y0 to y1."""
        def make(t):
            a = [t.verts.new((x, y0, z)) for x, z in outline]
            b = [t.verts.new((x, y1, z)) for x, z in outline]
            t.faces.new(a)
            t.faces.new(b[::-1])
            for i in range(len(a)):
                j = (i + 1) % len(a)
                t.faces.new((a[j], a[i], b[i], b[j]))
            bmesh.ops.recalc_face_normals(t, faces=t.faces)
        self._add(make, col, (0, 0, 0))

    def leaf(self, col, pts):
        def make(t):
            t.faces.new([t.verts.new(p) for p in pts])
        self._add(make, col, (0, 0, 0))

    def window(self, x, y, z, w, h, side="y"):
        d = (w + .3, .16, h + .3) if side == "y" else (.16, w + .3, h + .3)
        g = (w, .24, h) if side == "y" else (.24, w, h)
        self.box("trim", (x, y, z - .15), d)
        self.box("window", (x, y, z), g)
        bar = (.1, .3, h) if side == "y" else (.3, .1, h)
        self.box("trim", (x, y, z), bar)

    def done(self):
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for c in self.used:
            me.materials.append(mat(c))
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)


def quilt(t, x, y, z, s):
    """A barn quilt: the painted square on a farm's gable."""
    t.box("trim", (x, y + .03, z), (s + .3, .12, s + .3))
    t.box("quilt3", (x, y - .04, z + .15), (s, .1, s))
    q = s / 4
    for i in range(4):
        for j in range(4):
            cx, cz = x + (i - 1.5) * q, z + .15 + (j + .5) * q
            col = "quilt2" if (i in (1, 2)) == (j in (1, 2)) else "quilt1"
            k = 1 if (i < 2) == (j < 2) else -1
            h = q / 2
            t.leaf(col, [(cx - h, y - .11, cz - h * k), (cx + h, y - .11, cz + h * k), (cx + h, y - .11, cz - h * k)])
            if i in (1, 2) and j in (1, 2):
                t.leaf("quilt1", [(cx - h, y - .11, cz - h * k), (cx + h, y - .11, cz + h * k), (cx - h, y - .11, cz + h * k)])


def vane(t, x, y, z):
    t.cone("navy", (x, y, z), .05, .04, 1.7, 6)
    t.box("navy", (x, y, z + 1.0), (1.3, .05, .06))
    t.leaf("gold", [(x - .55, y, z + 1.7), (x - .1, y, z + 1.45), (x + .35, y, z + 1.6), (x + .55, y, z + 2.2), (x + .25, y, z + 1.95), (x - .3, y, z + 2.15)])


def bunting(t, x0, x1, y, z):
    n = int((x1 - x0) / .55)
    for i in range(n):
        a = x0 + (x1 - x0) * i / n
        b = a + (x1 - x0) / n
        sag = lambda q: z - .5 * (1 - (2 * (q - x0) / (x1 - x0) - 1) ** 2)
        t.leaf("bunt%d" % (i % 3 + 1), [(a + .04, y, sag(a)), (b - .04, y, sag(b)), ((a + b) / 2, y, sag((a + b) / 2) - .6)])


def barn(name, wall, dark, roof, tanks=False):
    t = Thing(name)
    w, d = 6.5, 9.0                                   # half width, half depth
    body = [(-w, 0), (w, 0), (w, 5), (w * .62, 8.6), (0, 10.4), (-w * .62, 8.6), (-w, 5)]
    t.prism("stone", [(-w - .15, 0), (w + .15, 0), (w + .15, .7), (-w - .15, .7)], -d - .15, d + .15)
    t.prism(wall, body, -d, d)
    for s in (-1, 1):                                # the gambrel roof, in thick slabs
        lo, mid, top = (w * 1.09 * s, 4.65), (w * .64 * s, 8.85), (0, 10.75)
        t.prism(roof, [lo, mid, (mid[0], mid[1] - .35), (lo[0] - .3 * s, lo[1] - .2)][::s], -d - .8, d + .8)
        t.prism(roof, [mid, top, (0, 10.4), (mid[0], mid[1] - .35)][::s], -d - .8, d + .8)
    for s in (-1, 1):                                # seams down the roof
        for i in range(12):
            y = -d - .4 + i * (2 * d + .8) / 11
            for (x0, z0), (x1, z1) in (((w * 1.09, 4.65), (w * .64, 8.85)), ((w * .64, 8.85), (0, 10.75))):
                n = math.hypot(x1 - x0, z1 - z0)
                t.box("seam", (s * (x0 + x1) / 2, y, (z0 + z1) / 2 - .02), (n, .09, .14), (0, s * math.atan2(z1 - z0, x0 - x1), 0))
    for y in (-d, d):                                # boards, corner trim and the big X doors
        s = -1 if y < 0 else 1
        for i in range(-8, 9):
            x = i * w / 8.5
            tall = min(8.6, 4.1 + (w - abs(x)) * .98)
            t.box(dark, (x, y, .7), (.07, .1, tall))
            if i < 8 and i % 3 != 1 and wall == "barn_red":
                t.box("board2", (x + w / 17, y, .7), (w / 8.6, .06, min(tall, 4.1 + (w - abs(x + w / 8.5)) * .98)))
        for x in (-w, w):
            t.box("trim", (x, y, 0), (.35, .3, 5))
        for x in (-1.75, 1.75):
            t.box("trim", (x, y + .06 * s, 0), (3.5, .2, 4.4))
            t.box(wall, (x, y + .12 * s, .3), (2.9, .2, 3.8))
            for r in (-1, 1):
                n = 4.35
                t.box("trim", (x - math.sin(r * .82) * n / 2, y + .2 * s, 2.2 - math.cos(r * .82) * n / 2 + .3), (.28, .12, n - .5), (0, r * .82, 0))
        if y < 0:
            quilt(t, 0, y - .1, 5.5, 2.6)
        else:
            t.box("trim", (0, y + .05 * s, 5.7), (2.4, .2, 2.3))
            t.box("hay_dark", (0, y + .12 * s, 5.95), (1.9, .2, 1.8))
        t.box("wood_dark", (0, y + 1.0 * s, 8.9), (.3, 2.2, .3))
    for x in (-w, w):
        for y in (-5.5, 0, 5.5):
            t.window(x, y, 2.2, 1.4, 1.4, "x")
    t.box("trim", (0, 0, 10.4), (1.8, 1.8, 1.3))
    t.cone(roof, (0, 0, 11.7), 1.6, 0, 1.3, 4, (0, 0, math.pi / 4))
    vane(t, 0, 0, 12.8)
    if tanks:                                        # a brewery's shining tanks down the east side
        for i in range(3):
            y = -5.5 + i * 4.6
            t.cone("steel", (w + 2.6, y, 1.2), 1.6, 1.6, 5.2, 20)
            t.cone("steel_dark", (w + 2.6, y, .2), .5, 1.6, 1.0, 20)
            t.cone("steel", (w + 2.6, y, 6.4), 1.6, .3, .8, 20)
            t.cone("copper", (w + 2.6, y, 4.0), 1.65, 1.65, .35, 20)
    t.done()


barn("Barn", "barn_red", "barn_dark", "roof")
barn("BarnBrewery", "barn_red", "barn_dark", "roof", True)

t = Thing("Silo")
t.cone("stone", (0, 0, 0), 2.7, 2.7, .6, 20)
t.cone("steel", (0, 0, .6), 2.4, 2.4, 11, 20)
for i in range(6):
    t.cone("steel_dark", (0, 0, 1.6 + i * 1.8), 2.45, 2.45, .16, 20)
t.cone("steel_dark", (0, 0, 11.6), 2.55, .5, 1.9, 20)
t.cone("barn_red", (0, 0, 13.5), .5, .3, .5, 12)
t.box("steel_dark", (0, -2.5, .6), (.6, .12, 11))
t.done()


def house(name, w, d, h, wall, roof, porch=True, door="door"):
    """A gabled building with its long side to the road."""
    t = Thing(name)
    t.box("stone", (0, 0, 0), (w + .3, d + .3, .5))
    t.box(wall, (0, 0, .5), (w, d, h))
    top = h + .5
    rise = d * .42
    for x in (-w / 2, w / 2):
        def make(b, x=x):
            b.faces.new([b.verts.new(p) for p in ((x, -d / 2, top), (x, d / 2, top), (x, 0, top + rise))])
        t._add(make, wall, (0, 0, 0))
    ang = math.atan2(rise, d / 2)
    run = math.hypot(rise, d / 2) + .7
    for s in (-1, 1):
        t.box(roof, (0, s * run / 2 * math.cos(ang), top + rise - run / 2 * math.sin(ang)), (w + 1.2, run, .28), (-s * ang, 0, 0))
    t.box("trim", (0, 0, top + rise + .1), (w + 1.3, .35, .25))
    for s in (-1, 1):
        for i in range(int(w / 1.3)):
            x = -w / 2 - .3 + i * (w + .6) / (int(w / 1.3) - 1)
            t.box("seam" if roof == "roof" else "steel_dark", (x, s * run / 2 * math.cos(ang), top + rise - run / 2 * math.sin(ang) + .2), (.08, run, .14), (-s * ang, 0, 0))
    n = max(2, int(w // 3.6))
    for i in range(n):
        x = (i - (n - 1) / 2) * (w / n)
        for y in (-d / 2, d / 2):
            if abs(x) < 1.2 and y < 0:
                continue
            t.window(x, y, 1.7, 1.2, 1.5)
    for x in (-w / 2, w / 2):
        t.window(x, 0, 1.7, 1.2, 1.5, "x")
        t.window(x, 0, top + .2, .9, .9, "x")
    t.box("trim", (0, -d / 2 - .02, .5), (1.9, .2, 2.7))
    t.box(door, (0, -d / 2 - .08, .5), (1.4, .2, 2.4))
    if porch:
        t.box("wood", (0, -d / 2 - 1.3, .15), (w, 2.6, .35))
        t.box(roof, (0, -d / 2 - 1.35, 3.25), (w + .5, 3.0, .2), (.16, 0, 0))
        for i in range(5):
            t.box("trim", ((i - 2) * (w - .5) / 4, -d / 2 - 2.45, .5), (.22, .22, 2.6))
    return t


t = house("Farmhouse", 11, 8, 5.4, "sign_white", "roof_blue")
for i in (-1, 0, 1):
    t.window(i * 3.4, -4, 4.1, 1.1, 1.3)
t.box("barn_red", (4, 1.5, 6), (1.1, 1.1, 5))
t.done()

t = house("GrangeHall", 17, 11, 4.6, "sign_white", "roof", False, "barn_red")
t.prism("trim", [(-3.4, 4.6), (3.4, 4.6), (0, 7.4)], -7.4, -5.4)
for x in (-3, -1.4, 1.4, 3):
    t.cone("trim", (x, -7.1, .4), .24, .2, 4.2, 12)
t.box("stone", (0, -6.5, 0), (7.4, 2.4, .42))
t.box("trim", (0, 0, 9.5), (2.2, 2.2, 2))
t.box("window", (0, 0, 9.9), (1.2, 2.3, 1.1))
t.cone("roof", (0, 0, 11.5), 1.9, 0, 2.2, 4, (0, 0, math.pi / 4))
t.done()

t = house("FeedCoop", 18, 10, 5, "barn_red", "roof")
for i in range(8):                                    # feed sacks on the porch
    t.box("cream", (-8 + (i % 4) * 1.0, -5.9 - (i // 4) * .7, .5), (.85, .6, .45 + (i % 3) * .25), bevel=.1)
t.box("sign_white", (0, -7.9, 3.9), (9, .25, 1.5))
t.box("door", (0, -8.0, 4.05), (8.5, .2, 1.2))
t.cone("steel", (11.6, 1, 0), 1.9, 1.9, 9, 18)
t.cone("steel_dark", (11.6, 1, 9), 2.0, .3, 1.6, 18)
t.done()

t = house("Roadhouse", 16, 10, 3.6, "wood_dark", "roof")
t.box("sign_white", (0, -7.7, 3.7), (7, .25, 1.6))
t.box("barn_dark", (0, -7.8, 3.85), (6.5, .2, 1.3))
for x in (-6.5, 6.5):                                 # barrels by the door
    t.cone("wood", (x, -7.6, .1), .42, .42, 1.1, 12)
    t.cone("steel_dark", (x, -7.6, .35), .44, .44, .1, 12)
    t.cone("steel_dark", (x, -7.6, .85), .44, .44, .1, 12)
t.done()

t = Thing("HayWagon")
t.box("wood", (0, 0, 1.0), (2.6, 5.6, .22))
for x in (-1.25, 1.25):
    for y in (-1.9, 1.9):
        t.cone("barn_red", (x - .12, y, .55), .55, .55, .24, 16, (0, math.pi / 2, 0))
        t.cone("wood_dark", (x - .16, y, .55), .2, .2, .32, 10, (0, math.pi / 2, 0))
for y in (-2.7, 2.7):
    for x in (-1.2, 0, 1.2):
        t.box("wood_dark", (x, y, 1.2), (.14, .14, 2.0))
    t.box("wood_dark", (0, y, 2.8), (2.6, .12, .16))
for z in range(3):
    for y in range(5 - z):
        for x in (-.62, .62):
            t.box("hay" if (y + z) % 2 else "hay_dark", (x, (y - (4 - z) / 2) * 1.0, 1.22 + z * .56), (1.18, .94, .54), bevel=.06)
t.box("wood_dark", (0, -3.7, .8), (.16, 2.2, .16))
t.done()

t = Thing("RoundBale")
t.cone("hay", (-.75, 0, .8), .8, .8, 1.5, 16, (0, math.pi / 2, 0))
t.cone("hay_dark", (-.77, 0, .8), .5, .5, 1.54, 14, (0, math.pi / 2, 0))
t.done()
t = Thing("SquareBale")
t.box("hay", (0, 0, 0), (1.3, .75, .62), bevel=.06)
for x in (-.35, .35):
    t.box("hay_dark", (x, 0, -.01), (.06, .79, .65))
t.done()

t = Thing("CornRow")                                  # 3 m of a corn row
for i in range(5):
    x, y = -1.2 + i * .6 + random.uniform(-.1, .1), random.uniform(-.12, .12)
    h, turn = random.uniform(2.3, 2.8), random.uniform(0, 3)
    c, s = math.cos(turn), math.sin(turn)
    t.cone("corn_dark", (x, y, 0), .05, .03, h, 3)
    for k in range(5):
        z, dr, out = .4 + k * .42, 1 if k % 2 else -1, .62 - k * .05
        ex, ey = x + c * out * dr, y + s * out * dr
        px, py = -s * .08, c * .08
        t.leaf("corn" if k % 2 else "corn_dark", [(x, y, z), (x + (ex - x) * .5 + px, y + (ey - y) * .5 + py, z + .42), (ex, ey, z + .18), (x + (ex - x) * .5 - px, y + (ey - y) * .5 - py, z + .36)])
    t.cone("tassel", (x, y, h), .09, .01, .4, 3)
t.done()

t = Thing("WheatRow")                                 # 3 m of wheat, two rough hedges of it
for y in (-.5, .5):
    pts = [(-1.5 + i * .3, .78 + random.uniform(-.1, .1)) for i in range(11)]
    for (x0, h0), (x1, h1) in zip(pts, pts[1:]):
        t.leaf("wheat", [(x0, y + .12, 0), (x1, y + .12, 0), (x1, y, h1 * .72), (x0, y, h0 * .72)])
        t.leaf("wheat_top", [(x0, y, h0 * .72), (x1, y, h1 * .72), ((x0 + x1) / 2, y - .1, max(h0, h1) + .18)])
t.done()

t = Thing("Pumpkins")
for x, y, r in ((-.9, .2, .34), (.1, -.2, .45), (1.0, .25, .3)):
    t.ball("pumpkin", (x, y, r * .75), (r, r, r * .8), 0, 1)
    t.cone("stem", (x, y, r * 1.4), .06, .03, .18, 4)
for i in range(6):
    a = i * 1.05
    x, y = math.cos(a) * .9, math.sin(a) * .45
    t.leaf("corn_dark", [(x - .25, y, .12), (x, y - .22, .2), (x + .25, y, .12), (x, y + .22, .22)])
t.done()


def tree(name, cols, seed, tall, detail=2):
    t = Thing(name)
    r = random.Random(seed)
    t.cone("bark", (0, 0, 0), .38, .2, tall * .5, 7)
    for a in (.6, 2.8, 4.7):
        t.cone("bark", (0, 0, tall * .32), .14, .06, tall * .3, 5, (.75, 0, a))
    for i, (x, y, z, s) in enumerate(((0, 0, .72, .30), (.24, .06, .56, .23), (-.22, .12, .58, .24), (.02, -.24, .55, .23), (-.05, .24, .6, .2), (.1, -.05, .86, .19))):
        t.ball(cols[i % len(cols)], (x * tall, y * tall, z * tall), (s * tall, s * tall, s * tall * .82), .11, detail, seed + i)
    t.done()


tree("Maple", ["maple", "maple_red", "maple_gold"], 3, 9.5)
tree("MapleGold", ["maple_gold", "maple", "maple_gold"], 9, 8.0)
tree("Oak", ["oak", "oak_dark"], 21, 10.5)
tree("MapleFar", ["maple", "maple_red", "maple_gold"], 3, 9.5, 1)      # the same trees from a distance
tree("MapleGoldFar", ["maple_gold", "maple", "maple_gold"], 9, 8.0, 1)
tree("OakFar", ["oak", "oak_dark"], 21, 10.5, 1)

t = Thing("Fence")                                    # 4 m of rail fence
for x in (-2, 0):
    t.box("sign_white", (x, 0, 0), (.16, .16, 1.3))
for z in (.4, .8, 1.15):
    t.box("sign_white", (0, 0, z), (4, .07, .14))
t.done()

t = Thing("Scarecrow")
t.box("wood_dark", (0, 0, 0), (.14, .14, 2.6))
t.box("wood_dark", (0, 0, 1.75), (2.1, .12, .12))
t.box("denim", (0, 0, .75), (.62, .36, .7), bevel=.08)
t.box("barn_red", (0, 0, 1.35), (.72, .4, .65), bevel=.1)
for s in (-1, 1):
    t.box("barn_red", (s * .62, 0, 1.68), (.65, .26, .26), bevel=.06)
    t.cone("straw", (s * .92, 0, 1.8), .14, .2, .35, 6, (0, s * math.pi / 2, 0))
    t.box("denim", (s * .16, 0, .3), (.24, .26, .6))
t.ball("straw", (0, 0, 2.3), (.27, .27, .3), 0, 2)
t.cone("wood", (0, 0, 2.48), .48, .46, .05, 14)
t.cone("wood", (0, 0, 2.5), .26, .16, .32, 12)
t.done()

t = Thing("SignPost")                                 # the words go on in the game
for x in (-1.5, 1.5):
    t.box("wood_dark", (x, .1, 0), (.18, .18, 2.7))
t.box("wood", (0, 0, 1.4), (3.6, .14, 1.2), bevel=.04)
t.box("trim", (0, -.06, 1.5), (3.35, .06, 1.0))
t.done()

t = house("SugarShack", 9, 7, 3.0, "wood", "roof_blue", False, "barn_red")
t.box("roof_blue", (0, 0, 7.6), (3.4, 1.8, .2))
for x in (-1.5, 1.5):
    t.box("wood_dark", (x, 0, 6.3), (.2, 1.6, 1.3))
for i in range(7):
    t.ball("sign_white", (.15 * i, 0, 8.3 + i * .62), (.55 + i * .1,) * 3, .08, 1, i)
for i in range(6):                                    # firewood, and buckets of sap
    for k in range(3):
        t.cone("wood_dark", (-4.0 + i * .42, -4.3, .3 + k * .4), .2, .2, .9, 8, (math.pi / 2, 0, 0))
for i in range(3):
    t.cone("steel", (2.2 + i * .8, -4.2, 0), .25, .32, .55, 12)
t.done()

t = Thing("Windmill")
t.cone("stone", (0, 0, 0), 4.2, 3.9, 1.6, 8, smooth=False)
t.cone("sign_white", (0, 0, 1.6), 3.7, 2.3, 10.5, 8, smooth=False)
t.cone("barn_red", (0, 0, 12.1), 2.8, .2, 2.8, 8, smooth=False)
t.box("barn_red", (0, -3.95, .2), (1.6, .6, 2.8))
for z in (5, 8.4):
    t.window(0, -3.15 + (z - 5) * .13, z, 1, 1.3)
t.cone("wood_dark", (0, -2.0, 11.4), .3, .3, 2.0, 10, (math.pi / 2, 0, 0))
for i in range(4):
    a = i * math.pi / 2 + .4
    ax, az = math.sin(a), math.cos(a)
    p = lambda u, v: (ax * u + az * v, -4.0, 11.4 + az * u - ax * v)
    t.leaf("cream", [p(1.4, .15), p(8.6, .15), p(8.6, 1.9), p(1.4, 1.5)])
    t.leaf("wood_dark", [p(0, -.14), p(8.8, -.14), p(8.8, .16), p(0, .16)])
    for k in range(5):
        t.leaf("wood_dark", [p(1.6 + k * 1.7, .1), p(1.74 + k * 1.7, .1), p(1.74 + k * 1.7, 1.8), p(1.6 + k * 1.7, 1.8)])
t.done()

t = Thing("CoveredBridge")                            # you drive through it, south to north
for x in (-4.3, 4.3):
    t.box("barn_red", (x, 0, .3), (.3, 20, 4.6))
    for i in range(20):
        t.box("barn_dark", (x + (.17 if x > 0 else -.17), -9.5 + i, .3), (.06, .1, 4.6))
    for i in range(4):
        t.box("window", (x, -6.6 + i * 4.4, 3.2), (.4, 2.2, .9))
t.box("wood", (0, 0, 0), (8.6, 20.4, .3))
for s in (-1, 1):
    t.box("roof", (s * 2.55, 0, 6.05), (6.0, 21.6, .28), (0, s * .5, 0))
for y in (-10, 10):
    t.prism("barn_red", [(-4.45, 4.0), (-3, 4.0), (0, 5.2), (3, 4.0), (4.45, 4.0), (4.45, 4.9), (0, 7.3), (-4.45, 4.9)], y - .15, y + .15)
    t.box("trim", (-4.35, y * 1.01, 0), (.4, .3, 4.9))
    t.box("trim", (4.35, y * 1.01, 0), (.4, .3, 4.9))
t.done()

t = Thing("RallyArch")                                # where a stage starts
for x in (-5, 5):
    t.box("wood_dark", (x, 0, 0), (.5, .5, 6.2))
    for z in range(2):
        for k in range(2):
            t.box("hay" if (z + k) % 2 else "hay_dark", (x + (k - .5) * 1.0, -.9, z * .62), (.95, 1.4, .6), bevel=.06)
t.box("wood", (0, 0, 5.0), (11.4, .35, 1.6))
t.box("trim", (0, -.2, 5.15), (10.6, .1, 1.3))
bunting(t, -4.7, 4.7, -.1, 4.9)
t.done()

def shed(t, x, y, w, d, h, wall, roof, rise):
    """A long building with its roof ridge running west to east, standing at (x, y)."""
    t.box("stone", (x, y, 0), (w + .3, d + .3, .4))
    t.box(wall, (x, y, .4), (w, d, h))
    top, a, run = h + .4, math.atan2(rise, d / 2), math.hypot(rise, d / 2) + .7
    for e in (-w / 2, w / 2):
        t._add(lambda b, e=e: b.faces.new([b.verts.new(p) for p in ((x + e, y - d / 2, top), (x + e, y + d / 2, top), (x + e, y, top + rise))]), wall, (0, 0, 0))
    for s in (-1, 1):
        at = (x, y + s * run / 2 * math.cos(a), top + rise - run / 2 * math.sin(a))
        t.box(roof, at, (w + 1.2, run, .28), (-s * a, 0, 0))
        t.box("sign_white", (x, y + s * run * math.cos(a), top + rise - run * math.sin(a) - .05), (w + 1.3, .2, .4))
    t.box("sign_white", (x, y, top + rise + .1), (w + 1.3, .5, .3))
    for i in range(int(w / 1.2)):                     # boards on the front
        t.box("trim", (x - w / 2 + .6 + i * 1.2, y - d / 2 - .02, .4), (.08, .06, h))


def shutters(t, x, y, z):
    t.box("sign_white", (x, y, z - .15), (1.9, .16, 1.7))
    t.box("glass", (x, y - .04, z), (1.6, .16, 1.4))
    t.box("sign_white", (x, y - .08, z), (.1, .16, 1.4))
    for s in (-1, 1):
        t.box("sign_red", (x + s * 1.35, y, z - .1), (.7, .2, 1.6))
    t.box("wood", (x, y - .3, z - .65), (2.2, .5, .4))
    for i in range(5):
        t.ball("leaf", (x - .8 + i * .4, y - .3, z - .15), (.28, .28, .25), .1, 1, i)


def x_door(t, x, y, w, h):
    t.box("sign_white", (x, y, .4), (w, .16, h))
    t.box("home", (x, y - .04, .6), (w - .5, .16, h - .4))
    n = math.hypot(w - .4, h - .4)
    for s in (-1, 1):
        a = s * math.atan2(w - .4, h - .4)
        t.box("sign_white", (x - math.sin(a) * n / 2, y - .1, .4 + h / 2 - math.cos(a) * n / 2), (.25, .12, n), (0, a, 0))


t = Thing("HomeBrewery")                              # Liquid Bliss, as it stands in the yard
shed(t, 0, 3, 40, 18, 4.4, "home", "home_roof", 7.5)
for x in (-9.5, 9.5):
    t.box("home_black", (x, 3, 11.4), (1.8, 1.8, 1.6))
    t.cone("home_roof", (x, 3, 13), 1.7, 0, 1.5, 4, (0, 0, math.pi / 4))
g, gd = 7.2, -10.5                                    # the black front gable, with the sign on it
t.prism("home_black", [(10 - g, 0), (10 + g, 0), (10 + g, 4.2), (10, 9.0), (10 - g, 4.2)], gd, 3)
for s in (-1, 1):
    a = math.atan2(4.8, g)
    n = math.hypot(4.8, g) + .7
    t.box("home_roof", (10 + s * n / 2 * math.cos(a), (gd + 3) / 2 - .3, 9.05 - n / 2 * math.sin(a)), (n, 3 - gd + .8, .3), (0, s * a, 0))
    t.box("sign_white", (10 + s * n / 2 * math.cos(a), gd - .75, 8.85 - n / 2 * math.sin(a)), (n, .2, .5), (0, s * a, 0))
    t.box("sign_white", (10 + s * g, gd - .05, 0), (.35, .3, 4.2))
    x_door(t, 10 + s * 4.3, gd - .1, 2.8, 3.0)
    t.cone("copper", (10 + s * 5.9, gd - 1.2, 0), .4, .55, .8, 10)
    t.ball("leaf", (10 + s * 5.9, gd - 1.2, 1.5), (.75, .75, .9), .08, 2, 3)
t.box("sign_white", (10, gd - .1, .4), (5.6, .2, 3.1))
for i in range(4):
    for k in range(3):
        t.box("glass", (10 - 1.95 + i * 1.3, gd - .16, .6 + k * .93), (1.1, .2, .78))
t.box("sign_white", (10, gd - .12, 3.95), (7.6, .2, 1.0))
shutters(t, 10, gd - .1, 5.6)
for x in (-16.2, -13.4):
    x_door(t, x, -6.1, 2.8, 3.4)
shutters(t, -9.2, -6.1, 1.9)
shutters(t, -.4, -6.1, 1.9)
t.box("sign_white", (-4.8, -6.1, .4), (2.6, .2, 3.0))
t.box("glass", (-4.8, -6.16, .6), (2.0, .2, 2.5))
t.done()

t = Thing("SourBarn")
shed(t, 0, 0, 15, 11, 3.8, "home", "home_roof", 5)
t.box("sour", (0, -5.7, .4), (4.4, .3, 3.2))
for x in (-1, 1):
    t.box("home", (x, -5.8, .5), (1.7, .3, 2.6))
    t.box("sour", (x, -5.86, .7), (1.3, .3, 2.2))
for x in (-4.8, 4.8):
    shutters(t, x, -5.55, 1.8)
for i in range(3):
    t.cone("wood", (-3.6 - i * .9, -7.2, 0), .4, .4, 1.0, 12)
t.done()

t = Thing("MaltHouse")                                # malt and hops, with the green copper kiln
shed(t, -4, 0, 12, 10, 3.6, "home_black", "home_roof", 4.4)
shed(t, 5.5, -.5, 7, 8, 3.2, "home_black", "home_roof", 3)
t.box("rock", (-1.2, -1, 3.5), (4.4, 4.4, 4.2))
t.cone("verdigris", (-1.2, -1, 7.7), 3.3, .8, 3.0, 4, (0, 0, math.pi / 4))
t.box("sign_white", (-1.2, -1, 10.6), (1.1, 1.1, .7))
t.cone("sign_white", (10.6, 0, 0), 1.8, 1.8, 6.5, 18)
t.ball("verdigris", (10.6, 0, 6.5), (1.95, 1.95, 1.9), 0, 3)
shutters(t, -6.5, -5.1, 1.7)
t.box("door", (-1.6, -5.1, .4), (1.6, .2, 2.5))
t.done()

t = Thing("CaveMouth")                                # the hole in the foot of the mountain, facing west to the yard
for i, (x, y, z, a, b, c) in enumerate(((9, 0, 5, 9, 13, 11), (6, -8, 2, 7, 6, 8), (6, 8, 2, 7, 6, 9), (13, -10, 4, 9, 9, 13), (13, 9, 5, 9, 10, 15), (17, 0, 8, 10, 14, 18))):
    t.ball("rock" if i % 2 else "rock_dark", (x, y, z), (a, b, c), .14, 2, i)
t.ball("dark", (.9, 0, 1.6), (2.2, 3.1, 4.2), 0, 3)
for i in range(9):                                    # stones round the arch
    a = math.pi * i / 8
    t.ball("rock_dark" if i % 2 else "rock", (-.6, math.cos(a) * 3.8, .4 + math.sin(a) * 5.4), (1.3, 1.0, 1.0), .18, 1, i)
for s in (-1, 1):
    t.cone("wood_dark", (-2.0, s * 4.6, 0), .12, .1, 2.6, 6)
    t.box("gold", (-2.0, s * 4.6, 2.5), (.4, .4, .5))
t.done()

t = Thing("FootBridge")                               # over the creek, west to east
for i in range(18):
    x = -8.5 + i
    t.box("wood" if i % 2 else "copper", (x, 0, .25 + .7 * (1 - (x / 8.5) ** 2)), (.92, 3.4, .16))
for s in (-1, 1):
    for i in range(7):
        x = -8.1 + i * 2.7
        t.box("wood_dark", (x, s * 1.7, 0), (.2, .2, 1.5 + .7 * (1 - (x / 8.5) ** 2)))
    for x0 in range(6):
        a, b = -8.1 + x0 * 2.7, -5.4 + x0 * 2.7
        za, zb = (1.35 + .7 * (1 - (q / 8.5) ** 2) for q in (a, b))
        t.box("wood_dark", ((a + b) / 2, s * 1.7, (za + zb) / 2), (math.hypot(b - a, zb - za), .14, .14), (0, -math.atan2(zb - za, b - a), 0))
t.done()

t = Thing("MarketStand")                              # crates of whatever came in this morning
t.box("wood", (0, 0, 0), (10, 5, .25))
for x in (-4.8, 0, 4.8):
    for y in (-2.3, 2.3):
        t.box("trim", (x, y, .2), (.22, .22, 3.3 if y > 0 else 2.7))
for i in range(10):
    t.box("sign_white" if i % 2 else "awning", (-4.95 + i * 1.1, 0, 3.25), (1.1, 6.6, .14), (.12, 0, 0))
t.box("sign_white", (0, -3.2, 2.95), (7.5, .2, 1.2))
for i in range(6):
    x = -4 + i * 1.6
    t.box("wood_dark", (x, -1.6, .25), (1.4, 1.0, .8), (.0, 0, 0))
    for k in range(6):
        t.ball(("pumpkin", "sign_red", "leaf", "gold", "maple", "corn")[i], (x - .45 + (k % 3) * .45, -1.85 + (k // 3) * .45, 1.12), (.24, .24, .22), 0, 1)
t.box("wood_dark", (0, 1.7, .25), (9, .8, 1.2))
t.done()

t = Thing("Henhouse")                                 # The Hen and Barrel: a tall henhouse with a pub in it
shed(t, 0, 0, 12, 8, 5.6, "barn_red", "roof", 4)
for x in (-4, 0, 4):
    t.window(x, -4.05, 4.0, 1.2, 1.1)
for x in (-4, 4):
    t.window(x, -4.05, 1.4, 1.4, 1.4)
t.box("trim", (0, -4.1, .4), (2.0, .2, 2.7))
t.box("door", (0, -4.16, .4), (1.5, .2, 2.4))
t.box("sign_white", (0, -4.3, 3.15), (6.4, .2, .9))
t.box("wood", (7.6, -1, 1.7), (3.4, .9, .12), (0, .5, 0))      # the hens' ladder
for i in range(4):
    t.cone("wood", (3.0 + i * 1.0, -5.2, 0), .42, .42, 1.1, 12)
t.done()

t = Thing("Ferris")
for y in (-1.6, 1.6):
    for s in (-1, 1):
        t.box("sign_white", (s * 3.4, y, 0), (.5, .4, 13.6), (0, -s * .25, 0))
R, z0 = 11, 13
for y in (-1.1, 1.1):
    for i in range(24):
        a = i * math.tau / 24
        t.box("sign_red", (math.cos(a) * R, y, z0 + math.sin(a) * R - 1.5), (.3, .3, 3.0), (0, -a, 0))
    for i in range(12):
        a = i * math.tau / 12
        t.box("sign_white", (0, y, z0), (.16, .16, R), (0, a, 0))
for i in range(12):
    a = i * math.tau / 12
    x, z = math.cos(a) * R, z0 + math.sin(a) * R
    t.box(("bunt1", "bunt2", "bunt3")[i % 3], (x, 0, z - 2.0), (1.7, 1.7, 1.1), bevel=.15)
    t.cone("sign_white", (x, 0, z - .2), 1.2, .1, .6, 8)
t.done()

t = Thing("Tent")
for i in range(12):
    a, b = i * math.tau / 12, (i + 1) * math.tau / 12
    c = "sign_white" if i % 2 else ("sign_red")
    t.leaf(c, [(math.cos(a) * 6, math.sin(a) * 6, 3), (math.cos(b) * 6, math.sin(b) * 6, 3), (0, 0, 7)])
    t.leaf(c, [(math.cos(a) * 6, math.sin(a) * 6, 0), (math.cos(b) * 6, math.sin(b) * 6, 0), (math.cos(b) * 6, math.sin(b) * 6, 3), (math.cos(a) * 6, math.sin(a) * 6, 3)])
t.cone("gold", (0, 0, 6.9), .2, .1, .9, 6)
t.done()

t = Thing("Hill")
t.ball("hill", (0, 0, 0), (60, 60, 14), .05, 3, 4)
t.done()

t = Thing("RoadEnd")                                  # where a road leaves the borough
for x in (-3.2, 3.2):
    t.box("wood_dark", (x, 0, 0), (.22, .22, 1.7))
for z in (.55, 1.15):
    t.box("sign_white", (0, -.14, z), (7.6, .1, .4))
    for i in range(6):
        t.box("sign_red", (-3.1 + i * 1.25, -.2, z), (.55, .05, .4))
t.done()

t = Thing("Duck")
t.ball("sign_white", (0, 0, .28), (.24, .38, .22), 0, 2)
t.ball("sign_white", (0, -.3, .62), (.15, .16, .15), 0, 2)
t.box("gold", (0, -.5, .58), (.13, .2, .06))
t.leaf("sign_white", [(-.1, .3, .34), (.1, .3, .34), (0, .58, .5)])
for x in (-.09, .09):
    t.box("gold", (x, 0, 0), (.05, .12, .12))
t.done()

def mountains(name, seed, size, cells, tops, pines):
    """A stretch of mountains: `tops` = [(x, y, height, how wide)]. Green feet with pines on, bare rock, snow on top.
    Its front is -y. The outline comes down to the ground all round, so pieces can overlap."""
    t, r = Thing(name), random.Random(seed)
    nx, ny = cells
    lumps = [(r.uniform(.05, .11), r.uniform(.05, .11), r.uniform(0, 6)) for _ in range(4)]

    def high(x, y):
        h = 0
        for tx, ty, up, wide in tops:
            d = math.hypot(x - tx, y - ty) / wide
            spur = 1 + .22 * math.sin(5 * math.atan2(y - ty, x - tx) + tx)       # ridges run down from each top
            h = max(h, up * max(0, 1 - d * spur) ** 1.15)
        h += sum(math.sin(x * a + c) * math.sin(y * b + c) for a, b, c in lumps) * min(h, 26) * .09
        edge = max(abs(x) / (size[0] / 2), abs(y) / (size[1] / 2))
        return h * min(1, max(0, (1 - edge) * 5)) - 4 * max(0, edge * 5 - 4)

    pts = []
    for i in range(nx + 1):
        for k in range(ny + 1):
            x, y = (i / nx - .5) * size[0], (k / ny - .5) * size[1]
            if 0 < i < nx and 0 < k < ny:
                x += r.uniform(-.32, .32) * size[0] / nx
                y += r.uniform(-.32, .32) * size[1] / ny
            pts.append((x, y, high(x, y)))
    at = lambda i, k: pts[i * (ny + 1) + k]
    snow = max(p[2] for p in pts) * .6
    for i in range(nx):
        for k in range(ny):
            a, b, c, d = at(i, k), at(i + 1, k), at(i + 1, k + 1), at(i, k + 1)
            for tri in (((a, b, c), (a, c, d)) if (i + k) % 2 else ((a, b, d), (b, c, d))):
                mid = sum(p[2] for p in tri) / 3 + r.uniform(-4, 4)
                col = "snow" if mid > snow else "rock" if mid > 40 and r.random() < .6 else "rock_dark" if mid > 32 else "woods" if mid > 15 else "hill"
                t.leaf(col, tri)
    for _ in range(pines * 4):
        x, y = r.uniform(-.46, .46) * size[0], r.uniform(-.47, .3) * size[1]
        z = high(x, y)
        if pines and 2 < z < 34:
            pines -= 1
            s = r.uniform(.8, 1.5)
            for up, wide, tall in ((0, 3.2, 6), (3.6, 2.3, 5.4)):
                t.cone("pine" if pines % 3 else "woods", (x, y, z - 1 + up * s), wide * s, 0, tall * s, 6)
    t.done()


mountains("Peak", 8, (124, 124), (13, 13), [(0, 0, 96, 62), (-26, 14, 62, 42), (27, 10, 70, 44), (8, -27, 44, 36)], 26)
mountains("RangeA", 21, (330, 170), (30, 14), [(-105, 10, 74, 74), (-48, 22, 112, 88), (12, 6, 84, 74), (66, 20, 124, 92), (118, 8, 70, 62), (-10, -34, 46, 56), (-88, -36, 40, 52), (92, -36, 44, 54)], 60)
mountains("RangeB", 34, (330, 170), (30, 14), [(-112, 14, 92, 78), (-60, 4, 70, 70), (-8, 22, 130, 94), (50, 8, 88, 76), (108, 18, 102, 80), (-44, -38, 42, 54), (26, -36, 48, 56), (128, -30, 36, 44)], 60)
mountains("RangeC", 55, (330, 170), (30, 14), [(-118, 6, 66, 64), (-70, 20, 104, 84), (-14, 10, 90, 76), (38, 24, 108, 86), (94, 10, 96, 78), (-96, -36, 38, 50), (4, -38, 44, 56), (64, -34, 48, 54)], 60)

for o in list(bpy.data.objects):
    if o.type != "MESH" or o.name == "Cube":
        bpy.data.objects.remove(o)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_apply=True, export_animations=False)
for o in bpy.data.objects:
    print("%-12s %6d tris  %s" % (o.name, sum(len(p.vertices) - 2 for p in o.data.polygons), [round(v, 1) for v in o.dimensions]))
