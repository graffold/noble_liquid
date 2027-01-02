# build_brewhouse.py - every brewhouse vessel, and the 5 BBL rig's frame.
#
#   python tools/blender/build_brewhouse.py [key ...]        (needs: pip install bpy pillow)
#   e.g. python tools/blender/build_brewhouse.py bh_50_boil_kettle
#
# Same view, scale and steel as the fermentors and bright tanks (build_cellar_gear.py), but
# a brewhouse must never be mistaken for one of them:
#   fermentors + bright tanks   rounded tops, closed, pressure fittings
#   brewhouse vessels           CONE tops with a vent, a door to add ingredients through,
#                               and a blue rake motor on the tuns
#   5 + 15 BBL   a rectangular lid        30 BBL   a round steel door
#   50 BBL up    a big round glass door, lit from inside
# Writes assets/tanks/<key>_{idle,lit,metal,mask,liquid}.png (see shaders/tank_paint.gdshader),
# <key>_spin_<n>.png (the turning top of the rake motor) and the key's entry in tank_meta.json:
#   "spin": {"at": [x, y], "n": frames}    "vent": [x, y] where steam comes out
# Sizes come from SIZES, which match BrewhouseLayout, so clicks and the catwalk line up.
import json
import math
import sys

import bpy
from mathutils import Matrix, Vector
from PIL import Image

from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g

OUT = g.ROOT / "assets/tanks"
META = OUT / "tank_meta.json"
PXM, UPM = g.PXM, g.UPM
SPIN = 8
FOOT = {5: .9464, 15: 1.2344, 30: 1.4813, 50: 1.7282, 100: 2.0574, 250: 2.6335}    # floor width, m
TOP = {5: 1.53, 15: 1.90, 30: 2.19, 50: 2.38, 100: 2.74, 250: 3.22}                 # top of the straight wall
ROLES = {5: "mash_tun boil_kettle", 15: "mash_tun boil_kettle", 30: "mash_tun lauter_tun boil_kettle",
         50: "mash_tun lauter_tun boil_kettle whirlpool", 100: "mash_tun lauter_tun boil_kettle whirlpool",
         250: "mash_tun lauter_tun holding_vessel boil_kettle whirlpool"}
KEYS = ["bh_%d_%s" % (b, r) for b in ROLES for r in ROLES[b].split()] + ["bh_5_skid"]


# ---- materials: the name says which paint zone it is in (body_, trim_, fit_; else never painted)
def body(): return g.mat("body_steel", (.74, .755, .775), 1, .34)
def cone(): return g.mat("trim_cone", (.78, .795, .815), 1, .26)
def seam(): return g.mat("trim_seam", (.62, .65, .68), 1, .32)
def fit(): return g.mat("fit_steel", (.78, .80, .82), 1, .22)
def fitd(): return g.mat("fit_dark", (.42, .45, .48), 1, .4)
def brass(): return g.mat("brass", (.80, .60, .28), 1, .35)


def glow():
    m = bpy.data.materials.get("glow")
    if m is None:
        m = g.mat("glow", (.42, .20, .07), 0, .06)
        t = m.node_tree
        b = t.nodes["Principled BSDF"]
        # the lamp inside lights the wort from the top: bright amber down to brown
        c, x, r = t.nodes.new("ShaderNodeTexCoord"), t.nodes.new("ShaderNodeSeparateXYZ"), t.nodes.new("ShaderNodeValToRGB")
        r.color_ramp.elements[0].color, r.color_ramp.elements[1].color = (.16, .045, .008, 1), (.95, .50, .12, 1)
        t.links.new(c.outputs["Generated"], x.inputs[0])
        t.links.new(x.outputs[1], r.inputs[0])
        t.links.new(r.outputs[0], b.inputs["Emission Color"])
        b.inputs["Emission Strength"].default_value = .75
    return m


class Shape:
    def __init__(self, bbl, role):
        self.bbl, self.role = bbl, role
        wide = role == "lauter_tun"
        self.foot = FOOT[bbl] * (1.4 if wide else 1)
        self.R = .46 * self.foot
        self.zt = TOP[bbl] * (.78 if wide else 1)
        self.zb = .36 * .46 * FOOT[bbl] + .20
        self.r0 = .16 * self.R if bbl > 5 else self.R               # top of the cone
        self.rise = (.62 if wide else .84) * self.R if bbl > 5 else .03
        self.tun = role in ("mash_tun", "lauter_tun")
        self.grain = role == "lauter_tun" or (role == "mash_tun" and bbl <= 15)

    def top(self):
        return self.zt + self.rise

    def on_cone(self, t, round_deg=0., out=0.):
        """A spot t of the way up the cone; 0 degrees = the front. Returns the place and its frame."""
        r = self.R + (self.r0 - self.R) * t
        a = math.radians(round_deg - 90)
        o = Vector((math.cos(a), math.sin(a), 0))
        up = Vector((-o.x * (self.R - self.r0), -o.y * (self.R - self.r0), self.rise)).normalized()
        if self.bbl <= 5:
            up, n = -o, Vector((0, 0, 1))
        else:
            n = Vector((o.x * self.rise, o.y * self.rise, self.R - self.r0)).normalized()
        across = up.cross(n).normalized()
        p = Vector((o.x * r, o.y * r, self.zt + self.rise * t)) + n * out
        return p, across, up, n

    def wall(self, deg, z, out=0.):
        a = math.radians(deg - 90)
        return Vector((math.cos(a) * (self.R + out), math.sin(a) * (self.R + out), z))


def put(make, p, x, y, n):
    """Build with make() round the origin (z = out), then stand it at p facing n."""
    have = set(bpy.data.objects)
    make()
    m = Matrix((x, y, n)).transposed().to_4x4()
    m.translation = p
    for o in set(bpy.data.objects) - have:
        o.matrix_world = m @ o.matrix_world


def pipe(pts, r, m, bend=None):
    """Straight runs with tight round elbows."""
    pts = [Vector(p) for p in pts]
    out = [pts[0]]
    for a, b, c in zip(pts, pts[1:], pts[2:]):
        k = min(bend or r * 2.6, (a - b).length * .48, (c - b).length * .48)
        p, q = b + (a - b).normalized() * k, b + (c - b).normalized() * k
        out += [p * (1 - t) ** 2 + b * 2 * t * (1 - t) + q * t * t for t in [i / 8 for i in range(9)]]
    out.append(pts[-1])
    cu = bpy.data.curves.new("p", "CURVE")
    cu.dimensions, cu.bevel_depth, cu.bevel_resolution, cu.use_fill_caps = "3D", r, 6, True
    sp = cu.splines.new("POLY")
    sp.points.add(len(out) - 1)
    for a, b in zip(sp.points, out):
        a.co = (*b, 1)
    o = bpy.data.objects.new("p", cu)
    bpy.context.collection.objects.link(o)
    cu.materials.append(m)
    return o


# ---- doors to add ingredients through
def square_lid(s):
    def make():
        w, h = s * 1.25, s
        g.box((0, 0, .012), (w + .07, h + .07, .03), fit(), .008)
        g.box((0, 0, .040), (w, h, .030), body(), .012)
        g.box((0, 0, .060), (w * .72, h * .62, .012), seam(), .004)
        for x in (-w * .32, w * .32):
            g.cyl((x - .035, h / 2 + .02, .05), (x + .035, h / 2 + .02, .05), .022, g.dsteel())
        g.tube([(-.09, -h * .32, .05), (-.08, -h * .32, .11), (.08, -h * .32, .11), (.09, -h * .32, .05)], .013, g.black())
    return make


def round_door(r, glass):
    def make():
        g.cyl((0, 0, -.06), (0, 0, .05), r * 1.10, fit())
        if glass:
            g.cyl((0, 0, .05), (0, 0, .058), r * .88, glow())
            g.tor((0, 0, .06), r * .96, r * .11, fit())
            # the window catches the brewery's lights
            shine = g.mat("shine", (1, .97, .88), 0, .2)
            for k, w in ((-.16, .10), (.10, .045)):
                g.box((k * r * 1.5, .18 * r, .064), (w * r, .80 * r, .004), shine, .0, (0, 0, -.5))
        else:
            g.sph((0, 0, .05), r, body(), (1, 1, .22))
            g.tor((0, 0, .055), r, r * .07, fit())
        for i in range(8):
            a = math.tau * (i + .5) / 8
            g.cyl((math.cos(a) * r * 1.12, math.sin(a) * r * 1.12, .03), (math.cos(a) * r * 1.12, math.sin(a) * r * 1.12, .095), .020 + r * .03, g.dsteel())
        g.box((0, r * 1.20, .05), (r * .55, r * .20, .07), g.dsteel(), .01)              # hinge
        g.tube([(-r * .30, -r * 1.16, .05), (-r * .25, -r * 1.34, .12), (r * .25, -r * 1.34, .12), (r * .30, -r * 1.16, .05)], .018, g.black())
    return make


# ---- the parts
def rake_motor(s):
    """Gearbox on the peak, the motor lying beside it. Its top turns (spinner())."""
    z, k = s.top(), .55 * s.R if s.bbl > 5 else .42 * s.R
    k = min(k, .50)
    y = .0 if s.bbl > 5 else .42 * s.R
    g.cyl((0, y, z - .06), (0, y, z + .05 * k + .02), k * .62, fit())
    g.box((0, y, z + .30 * k), (.72 * k, .72 * k, .56 * k), g.dsteel(), .05 * k)
    blue = g.blue()
    g.cyl((.34 * k, y, z + .34 * k), (1.42 * k, y, z + .34 * k), .31 * k, blue, bev=.04 * k)
    for i in range(7):
        g.tor(((.55 + i * .11) * k, y, z + .34 * k), .315 * k, .020 * k, g.mat("bluedk", (.10, .30, .54), 0, .45), (0, math.pi / 2, 0))
    g.cyl((1.42 * k, y, z + .34 * k), (1.56 * k, y, z + .34 * k), .27 * k, g.dsteel())
    g.box((.90 * k, y - .05 * k, z + .70 * k), (.34 * k, .26 * k, .16 * k), g.dsteel(), .02 * k)
    g.cyl((0, y, z + .56 * k), (0, y, z + .64 * k), .16 * k, g.dsteel())
    return (0, y, z + .64 * k), k


def spinner(at, k, turn):
    x, y, z = at
    g.cyl((x, y, z), (x, y, z + .07 * k), .34 * k, g.mat("hub", (.22, .24, .26), 1, .35), bev=.01)
    for i in range(3):
        a = turn + math.tau * i / 3
        c, d = math.cos(a), math.sin(a)
        g.box((x + c * .20 * k, y + d * .20 * k, z + .08 * k), (.24 * k, .10 * k, .03 * k), g.yellow(), .004, (0, 0, a))
    g.cyl((x, y, z + .05 * k), (x, y, z + .14 * k), .07 * k, g.steel())


def stack(x, y, z, r, h):
    """A straight vent with a rain cap. Returns where the steam comes out."""
    g.cyl((x, y, z - .25), (x, y, z + h), r, fit())
    g.cyl((x, y, z - .02), (x, y, z + .05), r * 1.35, fit())
    g.tor((x, y, z + h * .5), r, r * .09, seam())
    for i in range(4):
        a = math.tau * (i + .5) / 4
        g.cyl((x + math.cos(a) * r * .85, y + math.sin(a) * r * .85, z + h - .02), (x + math.cos(a) * r * .85, y + math.sin(a) * r * .85, z + h + r * .75), r * .09, g.dsteel())
    g.cyl((x, y, z + h + r * .70), (x, y, z + h + r * 1.35), r * 1.55, fit(), r * .12)
    return (x, y, z + h + r * .5)


def gooseneck(p, r, h):
    """A vent that bends over, so nothing drips back in."""
    x, y, z = p
    g.cyl((x, y, z - .15), (x, y, z + .03), r * 1.5, fit())
    pipe([(x, y, z - .1), (x, y, z + h), (x - r * 4.1, y, z + h), (x - r * 4.1, y, z + h * .66)], r, fit(), r * 2)
    g.tor((x - r * 4.1, y, z + h * .67), r, r * .2, seam())
    return (x - r * 4.1, y, z + h * .66)


def grain_door(s):
    w = .62 * s.R
    zc = s.zb + .24 * (s.zt - s.zb) + .06
    h = .40 * (s.zt - s.zb)
    y = -s.R
    g.box((0, y + .05, zc), (w * 1.18, .16, h * 1.16), fitd(), .02)
    g.box((0, y - .035, zc), (w, .05, h), body(), .015)
    g.box((0, y - .065, zc), (w * .74, .02, h * .55), seam(), .006)
    for x in (-w * .62, w * .62):
        for z in (-h * .30, h * .30):
            g.cyl((x, y - .07, zc + z), (x * .72, y - .09, zc + z), .020, g.black())
    # the chute the spent grain slides down
    zl = zc - h * .62
    g.box((0, y - .14, zl - .05), (w * 1.05, .22, .018), fit(), .004, (.42, 0, 0))
    for x in (-w * .53, w * .53):
        g.box((x, y - .14, zl - .01), (.016, .22, .09), fit(), .004, (.42, 0, 0))


def valve(p, d, r=.04):
    p, d = Vector(p), Vector(d).normalized()
    g.cyl(p, p + d * .22, r, fit())
    g.cyl(p + d * .08, p + d * .16, r * 1.5, fitd())
    g.cyl(p + d * .22, p + d * .25, r * 1.6, fit())
    q = p + d * .12
    g.box(tuple(q + Vector((.05, 0, r * 1.9))), (.17, .028, .018), g.mat("handle", (.15, .38, .78), 0, .4), .005)


def vessel(s):
    R, zt, zb = s.R, s.zt, s.zb
    info = {}
    # legs, rail, feet
    a0 = .76 * R
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * a0, sy * a0 * .80
            g.cyl((x, y, .03), (x, y, zb + .30), .035 + .012 * R, body())
            g.cyl((x, y, 0), (x, y, .035), .06 + .014 * R, g.dsteel())
    g.cyl((-a0, -a0 * .80, .17), (a0, -a0 * .80, .17), .022, body())
    # wall, dished floor, seams
    g.sph((0, 0, zb), R, body(), (1, 1, .22))
    g.cyl((0, 0, zb), (0, 0, zt), R, body())
    for f in ((.5,) if s.bbl <= 30 else (.34, .68)):
        g.tor((0, 0, zb + (zt - zb) * f), R, .008 + .004 * R, seam())
    g.tor((0, 0, zb + .01), R, .012, seam())
    # top: a cone with pressed ribs, sitting on a bolted ring
    g.cyl((0, 0, zt - .035), (0, 0, zt + .012), R * 1.035, seam())
    if s.bbl > 5:
        g.cyl((0, 0, zt), (0, 0, s.top()), R, cone(), s.r0)
        g.cyl((0, 0, s.top() - .02), (0, 0, s.top() + .03), s.r0 * 1.25, fit())
        for i in range(12):
            a = 15 + 30 * i
            p, _, _, n = s.on_cone(.02, a)
            q, _, _, n = s.on_cone(.97, a)
            g.cyl(p, q, .007 + .006 * R, seam())
    else:
        g.cyl((0, 0, zt), (0, 0, zt + .03), R, cone(), R * .97)
    for i in range(24):
        a = math.tau * i / 24
        g.cyl((math.cos(a) * R * 1.0, math.sin(a) * R * 1.0, zt), (math.cos(a) * R, math.sin(a) * R, zt + .026), .010 + .004 * R, g.dsteel())

    # the door to add ingredients through: on the front of the cone
    glass = s.bbl >= 50
    if s.bbl == 5:
        p, x, y, n = s.on_cone(0)
        put(square_lid(.62 * R), Vector((0, -.42 * R if s.tun else -.38 * R, zt + .028)), x, y, n)
    elif s.bbl == 15:
        p, x, y, n = s.on_cone(.40)
        put(square_lid(.60 * R), p, x, y, n)
    else:
        p, x, y, n = s.on_cone(.37 if glass else .40)
        put(round_door((.34 if glass else .27) * R, glass), p, x, y, n)
    if s.bbl >= 100:                                       # a little lamp glass beside the big one
        p, x, y, n = s.on_cone(.42, 50)
        put(round_door(.12 * R, True), p, x, y, n)

    # the top: rake motor on the tuns, vents on everything
    if s.tun:
        info["spin"] = rake_motor(s)
        p = s.on_cone(.45, 222)[0] if s.bbl > 5 else Vector((-.60 * R, .42 * R, zt))
        info["vent"] = gooseneck(p, .050 + .05 * R, .30 + .28 * R)
    elif s.role == "boil_kettle":
        big = s.bbl > 5
        info["vent"] = stack(0, 0 if big else .45 * R, s.top(), .17 * R + .03, .55 * R + .35)
    elif s.role == "whirlpool":
        info["vent"] = stack(0, 0, s.top(), .11 * R + .03, .22 * R + .12)
    else:
        info["vent"] = gooseneck((0, 0, s.top()), .06 + .06 * R, .25 + .2 * R)

    # pipes in: over the top from the left, the wort or the water
    xl = -(R + .17)
    q = s.on_cone(.55, 270, .0)[0] if s.bbl > 5 else Vector((-.72 * R, .05, zt))
    pipe([(xl, 0, zb + .25), (xl, 0, q.z + .22), (q.x, 0, q.z + .22), (q.x, 0, q.z - .05)], .026 + .010 * R, fit())
    valve((xl, 0, zb + .27), (0, -1, 0), .030)
    for z in (zb + .5, zt - .12):
        g.cyl((xl, 0, z), (-R * .98, 0, z), .013, fitd())
    if s.grain:
        grain_door(s)
        valve(s.wall(52, zb + .12, -.03), (math.sin(math.radians(52)), -math.cos(math.radians(52)), 0))
    else:
        valve((0, -R * .55, zb - .10), (0, -1, 0), .035 + .01 * R)
    if s.role == "boil_kettle":                            # steam jackets hug the wall
        for z in ((.12, .30) if s.bbl < 50 else (.10, .24, .38)):
            g.cyl((0, 0, zb + (zt - zb) * z), (0, 0, zb + (zt - zb) * (z + .10)), R * 1.028, seam())
        for z in (.15, .33):
            p = s.wall(78, zb + (zt - zb) * z, 0)
            g.cyl(p, p + Vector((.16, -.03, 0)), .030, g.copper())
    if s.role == "whirlpool":                              # the inlet that makes it spin
        z = zb + .42 * (zt - zb)
        pipe([(R * .45, -R * .86, z), (R + .24, -R * .50, z), (R + .24, 0, z), (R + .24, 0, zb)], .045 + .015 * R, fit())
    if s.role == "holding_vessel":                         # level tube
        x = .34 * R
        y = -math.sqrt(R * R - x * x) - .05
        g.cyl((x, y, zb + .15), (x, y, zt - .15), .024, g.mat("tube", (.72, .48, .16), 0, .15))
        for z in (zb + .13, zt - .15):
            g.cyl((x, y + .08, z), (x, y - .03, z), .035, fitd())
    # thermometer and name plate
    a = -34
    p = s.wall(a, zb + .62 * (zt - zb), 0)
    o = Vector((math.sin(math.radians(a)), -math.cos(math.radians(a)), 0))
    g.cyl(p - o * .02, p + o * .07, .02, fitd())
    p, o = p + o * .09, (o + Vector((0, 0, 1.2))).normalized()
    g.cyl(p - o * .02, p + o * .02, .058 + .012 * R, fitd())
    g.cyl(p + o * .02, p + o * .026, .048 + .012 * R, g.white())
    g.box(p + o * .03, (.008, .06, .004), g.mat("red", (.85, .12, .10), 0, .3), 0, (.5, 0, .5))
    g.box((0, -R - .012, zb + .80 * (zt - zb)), (.26 + .05 * R, .02, .09), brass(), .006)
    return info


def skid():
    """The 5 BBL rig: one frame, the pump and the panel between the two kettles."""
    s = Shape(5, "mash_tun")
    X, R = 1.0217, s.R
    d = fit()
    for y in (-.36, .36):
        g.box((0, y, .10), (3.06, .06, .07), body(), .01)
    for x in (-1.5, -.48, .48, 1.5):
        g.box((x, 0, .10), (.06, .76, .07), body(), .01)
        for y in (-.36, .36):
            g.cyl((x, y, 0), (x, y, .07), .04, g.black())
    # pump
    g.box((0, -.12, .17), (.50, .28, .03), d, .006)
    g.cyl((-.20, -.12, .32), (-.10, -.12, .32), .12, d, bev=.015)
    g.cyl((-.10, -.12, .32), (.20, -.12, .32), .09, g.blue(), bev=.02)
    g.cyl((.20, -.12, .32), (.25, -.12, .32), .08, g.dsteel())
    # mash tun -> pump -> kettle
    z = .30
    g.tube([(-X + R * .9, -.12, z), (-.5, -.12, z), (-.34, -.12, .32), (-.20, -.12, .32)], .030, d)
    g.tube([(-.15, -.12, .44), (-.15, -.12, .66), (-.08, -.12, .74), (.10, -.12, .74), (.36, -.12, .74), (X - R * .9, -.12, .74)], .030, d)
    valve((-.42, -.12, z), (0, -1, 0), .024)
    valve((.34, -.12, .74), (0, -1, 0), .024)
    # panel on a post
    g.cyl((0, .22, .10), (0, .22, 1.20), .035, body())
    g.box((0, .17, 1.42), (.54, .18, .48), g.mat("boxgrey", (.80, .82, .80), 0, .45), .02)
    g.box((-.04, .075, 1.53), (.34, .012, .16), g.mat("lcd", (.45, .85, .70), 0, .3), .004)
    for i, c in enumerate(((.20, .62, .32), (.95, .74, .12), (.85, .12, .10))):
        g.cyl((-.14 + i * .14, .08, 1.31), (-.14 + i * .14, .045, 1.31), .035, g.mat("btn%d" % i, c, 0, .3))


# ---- pictures
def emit(name, build):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    e, o = t.nodes.new("ShaderNodeEmission"), t.nodes.new("ShaderNodeOutputMaterial")
    t.links.new(e.outputs[0], o.inputs[0])
    build(t, e.inputs[0])
    return m


def flat(rgb):
    return lambda t, c: setattr(c, "default_value", (*rgb, 1))


def normals(t, c):
    """As the game's shader reads them: right, and up for a camera 30 degrees overhead."""
    n = t.nodes.new("ShaderNodeNewGeometry")
    mix = t.nodes.new("ShaderNodeCombineColor")
    for ax, v in ((1, (1, 0, 0)), (2, (0, .5, .8660254))):
        d = t.nodes.new("ShaderNodeVectorMath")
        d.operation = "DOT_PRODUCT"
        d.inputs[1].default_value = v
        t.links.new(n.outputs["Normal"], d.inputs[0])
        k = t.nodes.new("ShaderNodeMath")
        k.operation = "MULTIPLY_ADD"
        k.inputs[1].default_value = k.inputs[2].default_value = .5
        t.links.new(d.outputs["Value"], k.inputs[0])
        t.links.new(k.outputs[0], mix.inputs[ax])
    t.links.new(mix.outputs[0], c)


def height(z0, z1):
    def build(t, c):
        n, s = t.nodes.new("ShaderNodeNewGeometry"), t.nodes.new("ShaderNodeSeparateXYZ")
        r = t.nodes.new("ShaderNodeMapRange")
        r.inputs["From Min"].default_value, r.inputs["From Max"].default_value = z0, z1
        t.links.new(n.outputs["Position"], s.inputs[0])
        t.links.new(s.outputs[2], r.inputs[0])
        t.links.new(r.outputs[0], c)
    return build


def everything():
    return [o for o in bpy.data.objects if o.type in ("MESH", "CURVE") and not o.is_shadow_catcher]


def dress(pick):
    for o in everything():
        for i, m in enumerate(o.data.materials):
            o.data.materials[i] = pick(m.name)


class Frame:
    """What the picture shows, in art px round the spot on the floor: left, right, up, down."""
    def __init__(self, left, right, up, down):
        self.l, self.u = math.ceil(left), math.ceil(up)
        self.w, self.h = self.l + math.ceil(right), self.u + math.ceil(down)


def lights():
    sc = bpy.context.scene
    wd = bpy.data.worlds.new("w")
    sc.world = wd
    wd.use_nodes = True
    bg = wd.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (.62, .68, .76, 1)
    bg.inputs[1].default_value = .75
    for e, c, rot, ang in ((3.1, (1, .94, .84), (38, 0, -38), .12), (.9, (.75, .85, 1), (50, 0, 60), .6)):
        l = bpy.data.lights.new("s", "SUN")
        l.energy, l.color, l.angle = e, c, ang
        l.use_shadow = ang < .3
        o = bpy.data.objects.new("s", l)
        o.rotation_euler = [math.radians(v) for v in rot]
        bpy.context.collection.objects.link(o)


def shoot(path, f, samples, ss=1.6):
    sc = bpy.context.scene
    cam = sc.camera
    if cam is None:
        c = bpy.data.cameras.new("c")
        c.type = "ORTHO"
        cam = bpy.data.objects.new("c", c)
        bpy.context.collection.objects.link(cam)
        sc.camera = cam
    w, h = f.w / PXM, f.h / PXM / g.STR                    # metres across the camera's own view
    mid = Vector(((f.w / 2 - f.l) / PXM, 0, 0))
    up = Vector((0, math.sin(g.ELEV), math.cos(g.ELEV)))
    d = Vector((0, -math.cos(g.ELEV), math.sin(g.ELEV)))
    cam.location = mid + up * ((f.u - f.h / 2) / PXM / g.STR) + d * 20
    cam.rotation_euler = (math.pi / 2 - g.ELEV, 0, 0)
    cam.data.ortho_scale = max(w, h)
    cam.data.sensor_fit = "HORIZONTAL" if w >= h else "VERTICAL"
    r = sc.render
    r.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = False
    r.threads_mode, r.threads = "FIXED", 1
    r.film_transparent = True
    r.resolution_x, r.resolution_y, r.resolution_percentage = round(f.w * ss), round(f.h * ss / g.STR), 100
    sc.view_settings.view_transform = "Standard"
    r.image_settings.file_format, r.image_settings.color_mode = "PNG", "RGBA"
    r.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    im = Image.open(path).convert("RGBa").resize((f.w, f.h), Image.LANCZOS).convert("RGBA")
    im.save(path, optimize=True)
    return im


def catcher(on):
    for o in bpy.data.objects:
        if o.is_shadow_catcher:
            o.hide_render = not on


def px(f, p):
    return [round(f.l + p[0] * PXM, 1), round(f.u - p[1] * PXM - p[2] * UPM, 1)]


def passes(key, f):
    """The layers the paint shader needs, on top of the picture itself."""
    names = {o.name: [m.name for m in o.data.materials] for o in everything()}
    back = lambda: [o.data.materials.__setitem__(i, bpy.data.materials[n]) for o in everything() for i, n in enumerate(names[o.name])]
    shoot(OUT / f"{key}_idle.png", f, 110)
    g.soften_right(OUT / f"{key}_idle.png")
    catcher(False)
    zone = {"body": (1, 0, 0), "trim": (0, 1, 0), "fit": (0, 0, 1)}
    dress(lambda n: emit("m_" + n.split("_")[0], flat(zone.get(n.split("_")[0], (0, 0, 0)))))
    shoot(OUT / f"{key}_mask.png", f, 12)
    dress(lambda n: emit("m_normal", normals))
    shoot(OUT / f"{key}_metal.png", f, 12)
    dress(lambda n: g.mat("pass_matte", (.95, .95, .95), 0, 1))
    matte = shoot(OUT / f"{key}_lit.png", f, 48)
    dress(lambda n: g.mat("pass_shine", (1, 1, 1), 1, .12))
    shine = shoot(OUT / f"{key}_lit.png", f, 48)
    r, s = matte.split(), shine.split()
    bright, dim = r[0].point(lambda v: min(255, round(v * 1.5))), s[1].point(lambda v: round(v * .33))
    Image.merge("RGBA", (bright, dim, dim, r[3])).save(OUT / f"{key}_lit.png", optimize=True)
    back()


def save_meta(key, m):
    """One key at a time, so several of these can run at once."""
    (OUT / f".{key}.meta").write_text(json.dumps(m))


def merge_meta():
    d = json.loads(META.read_text())
    for f in sorted(OUT.glob(".bh_*.meta")):
        d[f.name[1:-5]] = json.loads(f.read_text())
        f.unlink()
    META.write_text(json.dumps(d))


def floor():
    bpy.ops.mesh.primitive_plane_add(size=30)
    bpy.context.object.is_shadow_catcher = True


def build(key):
    g.reset()
    _, bbl, role = key.split("_", 2)
    if role == "skid":
        skid()
        floor()
        lights()
        # the kettles stand in front of it: cut them out
        cut = bpy.data.materials.new("cut")
        cut.use_nodes = True
        cut.node_tree.nodes.clear()
        hold, out = cut.node_tree.nodes.new("ShaderNodeHoldout"), cut.node_tree.nodes.new("ShaderNodeOutputMaterial")
        cut.node_tree.links.new(hold.outputs[0], out.inputs[0])
        s = Shape(5, "mash_tun")
        for x in (-1.0217, 1.0217):
            o = g.cyl((x, 0, s.zb), (x, 0, s.zt), s.R * 1.01, cut)
            o.visible_shadow = False
            o.name = "cut"
        f = Frame(190, 220, 150, 75)
        keep = {o.name for o in bpy.data.objects if o.name.startswith("cut")}
        global everything
        every = everything
        everything = lambda: [o for o in every() if o.name not in keep]
        passes(key, f)
        everything = every
        save_meta(key, {"w": f.w, "h": f.h, "anchor": [f.l, f.u], "frames": 0, "foot_m": 3.1947,
                        "cip_port": px(f, (0, -.12, .32)), "dump": px(f, (0, -.12, .32)),
                        "rect": [f.l - 174.0, 100.0, f.l + 174.0, f.u + 42.0], "floor_depth_px": 117.1})
        return
    s = Shape(int(bbl), role)
    info = vessel(s)
    spin = info.get("spin")
    turning = set()
    if spin:
        have = set(bpy.data.objects)
        spinner(*spin, 0.)
        turning = {o.name for o in set(bpy.data.objects) - have}
    bpy.context.view_layer.update()
    pts = [(o.matrix_world @ Vector(c)) for o in everything() for c in o.bound_box]
    pad = 8
    f = Frame(-min(p.x for p in pts) * PXM + pad, max(p.x for p in pts) * PXM + pad + .55 * s.R * PXM + 20,
              max(p.y * PXM + p.z * UPM for p in pts) + pad, -min(p.y * PXM + p.z * UPM for p in pts) + pad)
    floor()
    lights()
    passes(key, f)
    R, z0, z1 = s.R * .95, s.zb - .20 * s.R, s.zt - .04
    meta = {"w": f.w, "h": f.h, "anchor": [f.l, f.u], "frames": 0, "foot_m": s.foot,
            "cip_port": px(f, (-(s.R + .17), -.25, s.zb + .27)), "dump": px(f, (0, -s.R * .55 - .2, s.zb - .10)),
            "rect": [round(f.l - s.R * PXM, 1), round(f.u + s.R * PXM - s.zt * UPM, 1), round(f.l + s.R * PXM, 1), round(f.u + s.R * PXM - s.zb * UPM, 1)],
            "floor_depth_px": round(s.foot * PXM, 1), "vent": px(f, info["vent"]),
            "lid": [*px(f, (0, 0, s.zt)), round(s.R * PXM, 1)],
            "liquid": {"kind": "v", "cone": round(.20 * s.R, 4), "cyl": round(z1 - s.zb, 4)}}
    meta["top_px"] = meta["rect"][1]
    if spin:                                               # just the turning part, a few pixels round it
        for o in everything():
            o.hide_render = o.name not in turning
        catcher(False)
        (x, y, z), k = spin
        cx, cy = px(f, (x, y, z))
        r = math.ceil(.40 * k * PXM)
        small = Frame(r - (cx - f.l), r + (cx - f.l), f.u - cy + r + 6, r - (f.u - cy))
        for o in [o for o in bpy.data.objects if o.name in turning]:
            bpy.data.objects.remove(o)
        for i in range(SPIN):
            have = set(bpy.data.objects)
            spinner((x, y, z), k, math.tau / 3 * i / SPIN)
            new = set(bpy.data.objects) - have
            shoot(OUT / f"{key}_spin_{i}.png", small, 64)
            for o in new:
                bpy.data.objects.remove(o)
        meta["spin"] = {"at": [f.l - small.l, f.u - small.u], "n": SPIN}
        for o in everything():
            o.hide_render = False
    # what's inside, by height
    for o in list(everything()):
        bpy.data.objects.remove(o)
    m = emit("m_height", height(z0, z1))
    g.sph((0, 0, s.zb), R, m, (1, 1, .20))
    g.cyl((0, 0, s.zb), (0, 0, z1), R, m)
    shoot(OUT / f"{key}_liquid.png", f, 12)
    save_meta(key, meta)
    print("DONE", key, f.w, f.h, flush=True)


if __name__ == "__main__":
    if sys.argv[1:] == ["merge"]:
        merge_meta()
    else:
        for name in sys.argv[1:] or KEYS:
            build(name)
        if not sys.argv[1:]:
            merge_meta()
