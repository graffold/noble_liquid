"""Maple Meadows' farm kit: the corn, trees, hay and lesson gate its driving maps are dressed with, in one file.

    blender --background --factory-startup --python tools/blender/build_farm_kit.py -- assets/maple_meadows/farm_kit.glb

Each thing is ONE object standing on z = 0 with its front to -Y (south in the game), in metres. scripts/logistics/
dirt_lesson.gd places them by name. Plants are kept to a few dozen triangles, because there are thousands of them.
"""
import math
import random
import sys

import bpy  # first: it makes bmesh and mathutils importable
import bmesh
from mathutils import Matrix, Vector

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "assets/maple_meadows/farm_kit.glb"

COLORS = {"trim": "f3ead8", "wood": "a9744a", "wood_dark": "6b4a32", "hay": "e0b548", "hay_dark": "bd8f33", "corn": "6f9a3a",
          "corn_dark": "517a2c", "tassel": "e3bf62", "maple": "d8702c", "maple_red": "b8432a", "maple_gold": "e6a63a", "oak": "5f8a3c",
          "oak_dark": "4b7332", "bark": "6a4c36", "sign_white": "fbf5f0", "bunt1": "a83c2c", "bunt2": "f2cf7e", "bunt3": "3a8b95"}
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

    def leaf(self, col, pts):
        def make(t):
            t.faces.new([t.verts.new(p) for p in pts])
        self._add(make, col, (0, 0, 0))

    def done(self):
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for c in self.used:
            me.materials.append(mat(c))
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)


def bunting(t, x0, x1, y, z):
    n = int((x1 - x0) / .55)
    for i in range(n):
        a = x0 + (x1 - x0) * i / n
        b = a + (x1 - x0) / n
        sag = lambda q: z - .5 * (1 - (2 * (q - x0) / (x1 - x0) - 1) ** 2)
        t.leaf("bunt%d" % (i % 3 + 1), [(a + .04, y, sag(a)), (b - .04, y, sag(b)), ((a + b) / 2, y, sag((a + b) / 2) - .6)])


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

def tree(name, cols, seed, tall):
    t = Thing(name)
    r = random.Random(seed)
    t.cone("bark", (0, 0, 0), .38, .2, tall * .5, 7)
    for a in (.6, 2.8, 4.7):
        t.cone("bark", (0, 0, tall * .32), .14, .06, tall * .3, 5, (.75, 0, a))
    for i, (x, y, z, s) in enumerate(((0, 0, .72, .30), (.24, .06, .56, .23), (-.22, .12, .58, .24), (.02, -.24, .55, .23), (-.05, .24, .6, .2), (.1, -.05, .86, .19))):
        t.ball(cols[i % len(cols)], (x * tall, y * tall, z * tall), (s * tall, s * tall, s * tall * .82), .11, 2, seed + i)
    t.done()


tree("Maple", ["maple", "maple_red", "maple_gold"], 3, 9.5)
tree("MapleGold", ["maple_gold", "maple", "maple_gold"], 9, 8.0)
tree("Oak", ["oak", "oak_dark"], 21, 10.5)

t = Thing("Fence")                                    # 4 m of rail fence
for x in (-2, 0):
    t.box("sign_white", (x, 0, 0), (.16, .16, 1.3))
for z in (.4, .8, 1.15):
    t.box("sign_white", (0, 0, z), (4, .07, .14))
t.done()

t = Thing("RallyArch")                                # the gate over a start line
for x in (-5, 5):
    t.box("wood_dark", (x, 0, 0), (.5, .5, 6.2))
    for z in range(2):
        for k in range(2):
            t.box("hay" if (z + k) % 2 else "hay_dark", (x + (k - .5) * 1.0, -.9, z * .62), (.95, 1.4, .6), bevel=.06)
t.box("wood", (0, 0, 5.0), (11.4, .35, 1.6))
t.box("trim", (0, -.2, 5.15), (10.6, .1, 1.3))
bunting(t, -4.7, 4.7, -.1, 4.9)
t.done()

for o in list(bpy.data.objects):
    if o.type != "MESH" or o.name == "Cube":
        bpy.data.objects.remove(o)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_apply=True, export_animations=False)
for o in bpy.data.objects:
    print("%-12s %6d tris  %s" % (o.name, sum(len(p.vertices) - 2 for p in o.data.polygons), [round(v, 1) for v in o.dimensions]))
