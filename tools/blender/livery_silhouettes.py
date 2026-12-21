# livery_silhouettes.py — Blender silhouettes for the Livery / Label Maker vinyls.
#
# Each vinyl is built from flat pieces in Blender and rendered side-on as a black
# silhouette. White "cut" pieces sit in front of the ink to carve the detail lines
# (seams, jackets, hoops); like the hand-drawn hops, a vinyl's detail comes from
# the GAPS between its pieces. tools/livery_trace.gd then traces the renders into
# data/livery_vinyls.json, which the game draws.
#
#   blender --background --factory-startup --python tools/blender/livery_silhouettes.py -- <out_dir> [id ...]
#
# Coordinates: X right, Z up, the art roughly inside [-0.5, 0.5]. The camera looks
# along +Y, so everything is drawn in the XZ plane; Y only orders the layers.
import bpy
import math
import os
import sys

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else os.path.join(os.path.dirname(__file__), "_renders")
ONLY = set(argv[1:])
RES = 768

INK, CUT, INK2, CUT2, INK3 = "ink", "cut", "ink2", "cut2", "ink3"
_LAYER_Y = {INK: 0.0, CUT: -1.0, INK2: -2.0, CUT2: -3.0, INK3: -4.0}   # nearer the camera draws on top
_COLOR = {INK: (0, 0, 0, 1), CUT: (1, 1, 1, 1), INK2: (0, 0, 0, 1), CUT2: (1, 1, 1, 1), INK3: (0, 0, 0, 1)}
_objs = []


# ─── scene ───────────────────────────────────────────────────────────────────

def _setup_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "FLAT"
    sc.display.shading.color_type = "OBJECT"
    for flag in ("show_object_outline", "show_cavity", "show_shadows", "show_specular_highlight"):
        if hasattr(sc.display.shading, flag):
            setattr(sc.display.shading, flag, False)
    sc.render.resolution_x = RES
    sc.render.resolution_y = RES
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "Standard"
    if sc.world is None:
        sc.world = bpy.data.worlds.new("W")
    sc.world.color = (1, 1, 1)
    cam_data = bpy.data.cameras.new("Cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 1.12
    cam = bpy.data.objects.new("Cam", cam_data)
    cam.location = (0, -10, 0)
    cam.rotation_euler = (math.radians(90), 0, 0)
    sc.collection.objects.link(cam)
    sc.camera = cam


def _clear():
    global _objs
    for o in _objs:
        data = o.data
        bpy.data.objects.remove(o, do_unlink=True)
        if data is not None and data.users == 0:
            if isinstance(data, bpy.types.Mesh):
                bpy.data.meshes.remove(data)
            elif isinstance(data, bpy.types.Curve):
                bpy.data.curves.remove(data)
    _objs = []


def _link(obj, layer):
    obj.color = _COLOR[layer]
    bpy.context.scene.collection.objects.link(obj)
    _objs.append(obj)
    return obj


# ─── pieces ──────────────────────────────────────────────────────────────────

def poly(pts, layer=INK, y=None):
    """A flat filled polygon from [(x, z), ...]. `y` overrides the layer depth."""
    y = _LAYER_Y[layer] if y is None else y
    me = bpy.data.meshes.new("p")
    me.from_pydata([(x, y, z) for x, z in pts], [], [list(range(len(pts)))])
    return _link(bpy.data.objects.new("p", me), layer)


def rect(x0, z0, x1, z1, layer=INK, r=0.0):
    return poly(rect_pts(x0, z0, x1, z1, r), layer)


def rect_pts(x0, z0, x1, z1, r=0.0, seg=6):
    x0, x1 = min(x0, x1), max(x0, x1)
    z0, z1 = min(z0, z1), max(z0, z1)
    r = min(r, (x1 - x0) / 2, (z1 - z0) / 2)
    if r <= 0:
        return [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
    pts = []
    for cx, cz, a0 in ((x1 - r, z0 + r, -90), (x1 - r, z1 - r, 0), (x0 + r, z1 - r, 90), (x0 + r, z0 + r, 180)):
        for i in range(seg + 1):
            a = math.radians(a0 + 90 * i / seg)
            pts.append((cx + math.cos(a) * r, cz + math.sin(a) * r))
    return pts


def circle(cx, cz, r, layer=INK, seg=72):
    return ellipse(cx, cz, r, r, layer, seg=seg)


def ellipse(cx, cz, rx, rz, layer=INK, rot=0.0, seg=72, y=None):
    return poly(ellipse_pts(cx, cz, rx, rz, rot, seg), layer, y)


def ellipse_pts(cx, cz, rx, rz, rot=0.0, seg=72, a0=0.0, a1=360.0):
    out = []
    full = abs(a1 - a0) >= 360
    n = seg if full else seg + 1
    cr, sr = math.cos(math.radians(rot)), math.sin(math.radians(rot))
    for i in range(n):
        a = math.radians(a0 + (a1 - a0) * i / seg)
        x, z = math.cos(a) * rx, math.sin(a) * rz
        out.append((cx + x * cr - z * sr, cz + x * sr + z * cr))
    return out


def ring(cx, cz, r_out, r_in, layer=INK, seg=96):
    """An annulus: ink disc with a cut disc in it (the trace keeps the hole)."""
    circle(cx, cz, r_out, layer, seg)
    circle(cx, cz, r_in, CUT if layer != CUT else INK2, seg)


def stroke(pts, w, layer=INK, smooth=False, cap=True, y=None):
    """A thick line through [(x, z), ...] — round-capped, width w."""
    y = _LAYER_Y[layer] if y is None else y
    cu = bpy.data.curves.new("s", "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = w / 2.0
    cu.bevel_resolution = 6
    cu.use_fill_caps = True
    if smooth:
        sp = cu.splines.new("BEZIER")
        sp.bezier_points.add(len(pts) - 1)
        for bp, (x, z) in zip(sp.bezier_points, pts):
            bp.co = (x, y, z)
            bp.handle_left_type = bp.handle_right_type = "AUTO"
    else:
        sp = cu.splines.new("POLY")
        sp.points.add(len(pts) - 1)
        for p, (x, z) in zip(sp.points, pts):
            p.co = (x, y, z, 1)
    cu.resolution_u = 24
    obj = _link(bpy.data.objects.new("s", cu), layer)
    if cap:   # round ends: bevel tubes end flat, so add discs at both ends
        for x, z in (pts[0], pts[-1]):
            ellipse(x, z, w / 2.0, w / 2.0, layer, seg=24, y=y)
    return obj


def line(x0, z0, x1, z1, w=0.012, layer=CUT):
    """A detail line (a straight cut by default)."""
    return stroke([(x0, z0), (x1, z1)], w, layer, cap=False)


def mirror_x(pts):
    """Close a right-half profile [(x>=0, z), top → bottom] into a full outline."""
    return list(pts) + [(-x, z) for x, z in reversed(pts)]


def rotate_all(deg, cx=0.0, cz=0.0, start=0):
    """Turn everything built so far (or since piece #start) counter-clockwise by `deg`."""
    a = math.radians(deg)
    ca, sa = math.cos(a), math.sin(a)

    def rot(x, z):
        x, z = x - cx, z - cz
        return cx + x * ca - z * sa, cz + x * sa + z * ca

    for o in _objs[start:]:
        if o.type == "MESH":
            for v in o.data.vertices:
                v.co.x, v.co.z = rot(v.co.x, v.co.z)
        elif o.type == "CURVE":
            for sp in o.data.splines:
                for p in sp.points:
                    p.co.x, p.co.z = rot(p.co.x, p.co.z)
                for bp in sp.bezier_points:
                    for attr in ("co", "handle_left", "handle_right"):
                        v = getattr(bp, attr)
                        v.x, v.z = rot(v.x, v.z)


def arc(cx, cz, r, a0, a1, seg=24):
    return [(cx + math.cos(math.radians(a0 + (a1 - a0) * i / seg)) * r,
             cz + math.sin(math.radians(a0 + (a1 - a0) * i / seg)) * r) for i in range(seg + 1)]


SHAPES = {}
_front_y = [-5.0]


def front():
    """A depth in front of everything drawn so far (each call nearer the camera)."""
    _front_y[0] -= 0.004
    return _front_y[0]


def shape(fn):
    SHAPES[fn.__name__] = fn
    return fn


# ─── brewing ─────────────────────────────────────────────────────────────────

@shape
def fermentor_vertical():
    # Unitank, side-on: dished top with manway + fittings, jacketed shell, 60° cone, legs.
    R = 0.17
    top, shoulder, cone_top, apex = 0.27, 0.20, -0.12, -0.31
    dome = ellipse_pts(0, shoulder, R, top - shoulder, a0=0, a1=180, seg=40)
    body = dome + [(-R, cone_top), (-0.03, apex), (0.03, apex), (R, cone_top)]
    poly(body)
    # top: manway neck + clamped lid, PRV on the right, blow-off arm curling left
    rect(-0.055, top - 0.01, 0.055, top + 0.05)
    rect(-0.075, top + 0.05, 0.075, top + 0.075, r=0.01)
    rect(-0.02, top + 0.075, 0.02, top + 0.10, r=0.008)
    rect(0.085, 0.24, 0.115, 0.30)
    rect(0.07, 0.30, 0.13, 0.33, r=0.01)
    stroke([(-0.09, 0.24), (-0.09, 0.36), (-0.12, 0.40), (-0.19, 0.40), (-0.22, 0.37)], 0.026, smooth=True)
    # bottom outlet + butterfly valve, racking arm on the cone
    rect(-0.022, apex - 0.05, 0.022, apex + 0.01)
    circle(0, apex - 0.07, 0.03)
    stroke([(0.0, apex - 0.07), (0.09, apex - 0.10)], 0.018)
    stroke([(-0.11, -0.19), (-0.21, -0.19)], 0.03, cap=False)
    circle(-0.23, -0.19, 0.03)
    stroke([(-0.23, -0.19), (-0.27, -0.12)], 0.016)
    # legs + foot pads
    for s in (-1, 1):
        poly([(s * 0.135, -0.02), (s * 0.165, -0.02), (s * 0.235, -0.455), (s * 0.205, -0.455)])
        rect(s * 0.18, -0.48, s * 0.265, -0.452, r=0.006)
    # cuts: dome seam, cooling jackets, shell/cone seam
    w = R + 0.02
    line(-w, shoulder, w, shoulder)
    for z in (0.13, 0.08, -0.02, -0.07):
        line(-w, z, w, z, 0.009)
    line(-w, cone_top, w, cone_top)


@shape
def fermentor_horizontal():
    # Horizontal lager tank, long side: dished heads, saddles on legs, stack pads on top.
    L, cz, rz = 0.33, 0.07, 0.15
    head = 0.09
    shell = ([(L, cz - rz)] + ellipse_pts(L, cz, head, rz, a0=-90, a1=90, seg=30)
             + ellipse_pts(-L, cz, head, rz, a0=90, a1=270, seg=30))
    poly(shell)
    for s in (-1, 1):
        x = s * 0.2
        rect(x - 0.10, cz - rz - 0.035, x + 0.10, cz - rz + 0.005)              # saddle
        foot = -0.20                                                           # short saddle legs
        poly([(x - 0.09, cz - rz - 0.03), (x - 0.055, cz - rz - 0.03), (x - 0.07, foot), (x - 0.105, foot)])
        poly([(x + 0.055, cz - rz - 0.03), (x + 0.09, cz - rz - 0.03), (x + 0.105, foot), (x + 0.07, foot)])
        rect(x - 0.13, foot - 0.03, x - 0.05, foot + 0.004, r=0.006)
        rect(x + 0.05, foot - 0.03, x + 0.13, foot + 0.004, r=0.006)
        rect(x - 0.07, cz + rz - 0.005, x + 0.07, cz + rz + 0.03)               # stack pad (feet sit here)
    # manway on top, PRV, racking valve off the front head, drain under it
    rect(-0.05, cz + rz - 0.01, 0.05, cz + rz + 0.05, r=0.01)
    rect(-0.065, cz + rz + 0.05, 0.065, cz + rz + 0.075, r=0.01)
    rect(0.30, cz + rz - 0.02, 0.325, cz + rz + 0.05)
    rect(0.29, cz + rz + 0.05, 0.335, cz + rz + 0.075, r=0.008)
    stroke([(L + head - 0.01, cz - 0.04), (L + head + 0.07, cz - 0.04)], 0.028, cap=False)
    circle(L + head + 0.08, cz - 0.04, 0.03)
    stroke([(L + head + 0.08, cz - 0.04), (L + head + 0.12, cz + 0.03)], 0.016)
    # cuts: head welds, saddle lines
    for s in (-1, 1):
        line(s * L, cz - rz - 0.02, s * L, cz + rz + 0.02)
        line(s * 0.2 - 0.11, cz - rz, s * 0.2 + 0.11, cz - rz, 0.01)
        line(s * 0.2 - 0.08, cz + rz, s * 0.2 + 0.08, cz + rz, 0.01)


def _vessel(x0, x1, z_floor, z_shoulder, dome_h, layer=INK):
    cx, r = (x0 + x1) / 2, (x1 - x0) / 2
    pts = [(x0, z_floor), (x1, z_floor)] + ellipse_pts(cx, z_shoulder, r, dome_h, a0=0, a1=180, seg=36)
    return poly(pts, layer)


@shape
def brewhouse():
    # Two-vessel brewhouse, side-on: mash/lauter tun left, kettle with stack + steam right.
    rect(-0.48, -0.47, 0.48, -0.43, r=0.01)                       # deck
    _vessel(-0.44, -0.07, -0.40, 0.02, 0.10)                       # mash / lauter tun
    _vessel(0.0, 0.42, -0.40, 0.08, 0.14)                          # kettle
    rect(-0.275, 0.10, -0.235, 0.20)                               # tun vapour vent
    rect(-0.29, 0.20, -0.22, 0.225, r=0.008)
    rect(0.18, 0.20, 0.24, 0.40)                                   # kettle stack
    rect(0.165, 0.40, 0.255, 0.43, r=0.01)
    for s in ((-0.40, -0.07), (0.04, 0.38)):                       # legs
        for x in s:
            rect(x - 0.015, -0.44, x + 0.015, -0.38)
    stroke([(-0.07, -0.33), (0.0, -0.33)], 0.03, cap=False)        # transfer pipe
    circle(-0.035, -0.33, 0.028)
    # steam
    for dx, h in ((0.30, 0.0), (0.36, 0.05), (0.42, -0.02)):
        stroke([(dx, 0.30 + h * 0.2), (dx + 0.03, 0.35 + h), (dx - 0.01, 0.40 + h), (dx + 0.02, 0.46 + h)], 0.018, smooth=True)
    # cuts: dome seams, sight glasses, kettle manway door, deck line
    line(-0.46, 0.02, -0.05, 0.02)
    line(-0.02, 0.08, 0.44, 0.08)
    rect(-0.40, -0.30, -0.37, -0.02, CUT)
    rect(-0.40, -0.30, -0.37, -0.34, CUT)
    line(-0.385, -0.34, -0.385, -0.41, 0.03)
    rect(0.05, -0.28, 0.08, 0.04, CUT)
    line(0.065, -0.28, 0.065, -0.41, 0.03)
    rect(0.18, -0.22, 0.33, -0.05, CUT, r=0.03)
    rect(0.195, -0.205, 0.315, -0.065, INK2, r=0.022)
    line(-0.48, -0.40, 0.48, -0.40, 0.014)


@shape
def mash_paddle():
    # Brewer's mash paddle: T-grip handle, slotted blade (built upright, then tilted).
    rect(-0.02, -0.10, 0.02, 0.56)                                  # handle
    rect(-0.10, 0.54, 0.10, 0.585, r=0.02)                          # T grip
    poly([(-0.02, -0.06), (0.02, -0.06), (0.08, -0.16), (-0.08, -0.16)])   # neck
    rect(-0.115, -0.60, 0.115, -0.14, r=0.035)                      # blade
    for x in (-0.06, 0.0, 0.06):                                     # slots open at the tip
        rect(x - 0.016, -0.62, x + 0.016, -0.20, CUT, r=0.012)
    for z in (-0.33, -0.47):                                         # cross holes join the slots
        rect(-0.08, z - 0.012, 0.08, z + 0.012, CUT, r=0.01)
    rotate_all(-45)


@shape
def tri_clamp():
    # Sanitary tri-clamp, face on: two hinged half-rings, hinge pin left, wing nut top right.
    cx, cz = -0.06, -0.06
    R_out, R_in = 0.34, 0.235
    ring(cx, cz, R_out, R_in)
    Rm = (R_out + R_in) / 2
    # hinge knuckle on the left, pin split by the parting line
    hx = cx - R_out + 0.01
    circle(hx, cz, 0.07)
    line(hx - 0.09, cz, cx - R_in + 0.02, cz, 0.016)
    circle(hx, cz, 0.026, CUT)
    circle(hx, cz, 0.012, INK2)
    # groove along both halves (the raised centre band)
    stroke(arc(cx, cz, Rm, 48, 172, 40), 0.012, CUT, cap=False)
    stroke(arc(cx, cz, Rm, 188, 358, 48), 0.012, CUT, cap=False)
    # closure, drawn at the ring's right (angle 0) and swung up to 22°: each half
    # ends in a lug, a swing bolt runs up through both, the wing nut sits on top.
    m = len(_objs)
    x0, x1 = cx + R_in + 0.02, cx + R_out + 0.13
    rect(x0, cz - 0.085, x1, cz - 0.012, r=0.018)                    # lower lug
    rect(x0, cz + 0.012, x1, cz + 0.085, r=0.018)                    # upper lug
    line(cx + R_in - 0.02, cz, x1 + 0.03, cz, 0.022)                 # parting gap
    bx = cx + R_out + 0.065
    rect(bx - 0.022, cz - 0.12, bx + 0.022, cz + 0.17)               # swing bolt
    circle(bx, cz - 0.115, 0.03)                                     # bolt eye
    rect(bx - 0.06, cz + 0.085, bx + 0.06, cz + 0.13, r=0.012)       # nut collar
    poly(ellipse_pts(bx, cz + 0.27, 0.095, 0.155, seg=56))           # the wing
    rect(bx - 0.032, cz + 0.20, bx + 0.032, cz + 0.34, CUT, r=0.024) # thread window
    for z in (cz + 0.23, cz + 0.27, cz + 0.31):
        rect(bx - 0.032, z - 0.008, bx + 0.032, z + 0.008, INK2)
    rotate_all(22, cx, cz, start=m)


# ─── glassware & bar ─────────────────────────────────────────────────────────

def _foam(x0, x1, z, r=0.075, n=4, layer=INK):
    rect(x0, z - 0.04, x1, z + 0.02, layer)
    for i in range(n):
        x = x0 + (x1 - x0) * (i + 0.5) / n
        circle(x, z + 0.03 + (0.012 if i % 2 else 0.0), r, layer, seg=40)


@shape
def beer_mug():
    # Faceted glass stein, handle on the right, foam spilling over the rim.
    rect(-0.31, -0.46, 0.15, -0.37, r=0.02)                    # thick base
    rect(-0.29, -0.40, 0.13, 0.25)                             # body
    rect(0.06, -0.24, 0.40, 0.20, r=0.11)                      # handle
    rect(0.15, -0.15, 0.31, 0.11, CUT, r=0.06)
    _foam(-0.32, 0.16, 0.30)
    line(0.13, -0.29, 0.13, 0.25, 0.016)                       # handle joint
    line(-0.34, 0.25, 0.18, 0.25, 0.016)                       # rim
    line(-0.34, -0.37, 0.18, -0.37, 0.014)                     # base
    for x in (-0.19, -0.08, 0.03):                             # facets
        line(x, 0.25, x, -0.37, 0.012)


@shape
def pint_glass():
    # Nonic pint: tapered glass, the bulge near the rim, a foam head.
    half = [(0.255, 0.43), (0.27, 0.38), (0.288, 0.33), (0.27, 0.27), (0.20, -0.44), (0.185, -0.465)]
    poly(mirror_x(half))
    poly(ellipse_pts(0, 0.43, 0.255, 0.045, a0=0, a1=180, seg=30))
    line(-0.32, 0.29, 0.32, 0.29, 0.016)                       # beer / foam line
    line(-0.30, -0.39, 0.30, -0.39, 0.014)                     # thick base


@shape
def bottle():
    # Long-neck beer bottle with a crown cap and body + neck labels.
    half = [(0.052, 0.475), (0.056, 0.44), (0.062, 0.435), (0.062, 0.41), (0.048, 0.40), (0.048, 0.26),
            (0.06, 0.21), (0.10, 0.15), (0.14, 0.10), (0.152, 0.05), (0.152, -0.44), (0.135, -0.47)]
    poly(mirror_x(half))
    line(-0.08, 0.405, 0.08, 0.405, 0.01)
    for z in (0.33, 0.24):
        line(-0.09, z, 0.09, z, 0.01)
    for z in (-0.03, -0.31):
        line(-0.18, z, 0.18, z, 0.014)


@shape
def can():
    # 16 oz can, side-on: rolled rim, necked top, domed base.
    half = [(0.15, 0.465), (0.168, 0.46), (0.168, 0.43), (0.152, 0.42), (0.19, 0.35), (0.19, -0.40),
            (0.172, -0.44), (0.14, -0.465)]
    poly(mirror_x(half))
    for z, w in ((0.425, 0.012), (0.35, 0.014), (-0.40, 0.014)):
        line(-0.22, z, 0.22, z, w)


@shape
def tap_fountain():
    # T-bar tower: three faucets under the bar, tall handles on top, drip tray.
    rect(-0.46, -0.48, 0.46, -0.42, r=0.012)
    poly([(-0.13, -0.42), (0.13, -0.42), (0.065, -0.33), (-0.065, -0.33)])
    rect(-0.06, -0.34, 0.06, 0.08)
    rect(-0.44, 0.05, 0.44, 0.17, r=0.03)
    for x in (-0.30, 0.0, 0.30):
        rect(x - 0.035, -0.02, x + 0.035, 0.06, r=0.01)        # faucet body
        rect(x - 0.013, -0.10, x + 0.013, -0.01)               # spout
        rect(x - 0.022, -0.12, x + 0.022, -0.09, r=0.006)
        rect(x - 0.032, 0.17, x + 0.032, 0.21)                 # collar
        poly([(x - 0.024, 0.21), (x + 0.024, 0.21), (x + 0.05, 0.43), (x - 0.05, 0.43)])
        poly(ellipse_pts(x, 0.43, 0.05, 0.035, a0=0, a1=180, seg=16))
        line(x - 0.08, 0.215, x + 0.08, 0.215, 0.012)
        line(x - 0.08, 0.36, x + 0.08, 0.36, 0.01)             # handle label
    line(-0.10, 0.05, 0.10, 0.05, 0.014)
    line(-0.48, -0.44, 0.48, -0.44, 0.01)


@shape
def side_pull_tap():
    # Side-pull faucet on its shank: flange, body, long spout, lever with a ball knob.
    rect(-0.48, -0.035, -0.18, 0.035)                          # shank
    rect(-0.40, -0.11, -0.355, 0.11, r=0.01)                   # flange nut
    rect(-0.20, -0.11, 0.13, 0.11, r=0.06)                     # body
    poly([(-0.01, -0.09), (0.09, -0.09), (0.075, -0.37), (0.005, -0.37)])
    rect(-0.015, -0.42, 0.095, -0.36, r=0.012)                 # nozzle
    circle(-0.03, 0.10, 0.055)                                 # pivot
    stroke([(-0.03, 0.10), (0.08, 0.40)], 0.05)
    circle(0.095, 0.43, 0.075)                                 # ball knob
    line(-0.19, -0.14, -0.19, 0.14, 0.014)
    line(-0.03, -0.095, 0.12, -0.095, 0.012)


@shape
def cask():
    # Firkin on its side with a keystone tap, resting on two chocks.
    top = [(x / 40 * 0.80 - 0.40, 0.22 + 0.05 * math.cos(math.pi * (x / 40 * 0.80 - 0.40) / 0.84)) for x in range(41)]
    poly(top + [(x, -z) for x, z in reversed(top)])
    rect(-0.475, -0.025, -0.39, 0.025)                         # tap shank
    circle(-0.465, 0.0, 0.036)
    rect(-0.485, -0.12, -0.445, -0.02)                         # spout
    stroke([(-0.465, 0.0), (-0.465, 0.13)], 0.022)
    circle(-0.465, 0.14, 0.028)
    for s in (-1, 1):
        poly([(s * 0.30, -0.36), (s * 0.12, -0.36), (s * 0.15, -0.275), (s * 0.27, -0.275)])
    for x in (-0.34, -0.31, -0.13, -0.10, 0.10, 0.13, 0.31, 0.34):   # hoops
        line(x, -0.30, x, 0.30, 0.012)
    for x0, x1 in ((-0.31, -0.13), (-0.10, 0.10), (0.13, 0.31)):      # staves
        for z in (-0.13, 0.0, 0.13):
            line(x0, z, x1, z, 0.008)


@shape
def bottle_opener():
    # Church-key opener: flat bar, cap mouth on one end, hang hole on the other.
    rect(-0.46, -0.08, 0.46, 0.08, r=0.08)
    rect(0.16, -0.035, 0.37, 0.045, CUT, r=0.02)
    rect(0.22, -0.12, 0.30, -0.02, CUT)
    circle(-0.36, 0.0, 0.035, CUT)
    rotate_all(20)


@shape
def bottle_cap():
    # Crown cap from above: 21 crimps round the skirt, the flat top ringed inside.
    n = 21
    poly([((0.445 + 0.035 * math.cos(n * math.radians(a))) * math.cos(math.radians(a)),
           (0.445 + 0.035 * math.cos(n * math.radians(a))) * math.sin(math.radians(a))) for a in range(0, 360, 1)])
    stroke(arc(0, 0, 0.335, 0, 360, 96), 0.022, CUT, cap=False)
    stroke(arc(0, 0, 0.29, 0, 360, 96), 0.010, CUT, cap=False)
    stroke(arc(0, 0, 0.20, 115, 160, 16), 0.03, CUT)         # shine


@shape
def dartboard():
    # Dartboard face: number ring, doubles + trebles, alternating sectors, bull.
    circle(0, 0, 0.47, seg=120)
    for r in (0.385, 0.355, 0.235, 0.205):
        stroke(arc(0, 0, r, 0, 360, 120), 0.012, CUT, cap=False)
    for i in range(20):
        a0, a1 = 9 + 18 * i, 27 + 18 * i
        line(math.cos(math.radians(a0)) * 0.06, math.sin(math.radians(a0)) * 0.06,
             math.cos(math.radians(a0)) * 0.39, math.sin(math.radians(a0)) * 0.39, 0.008)
        if i % 2 == 0:
            for r0, r1 in ((0.243, 0.347), (0.075, 0.197)):
                pts = arc(0, 0, r1, a0, a1, 8) + list(reversed(arc(0, 0, r0, a0, a1, 8)))
                poly(pts, CUT)
    stroke(arc(0, 0, 0.066, 0, 360, 48), 0.012, CUT, cap=False)
    stroke(arc(0, 0, 0.032, 0, 360, 36), 0.012, CUT, cap=False)


@shape
def dart():
    # Steel-tip dart: point, knurled barrel, shaft, kite flights.
    poly([(-0.48, 0.0), (-0.30, 0.016), (-0.30, -0.016)])
    rect(-0.31, -0.042, -0.06, 0.042, r=0.02)
    rect(-0.07, -0.017, 0.30, 0.017)
    for s in (1, -1):
        poly([(0.10, s * 0.012), (0.30, s * 0.20), (0.47, s * 0.20), (0.47, s * 0.012)])
    for x in (-0.26, -0.22, -0.18, -0.14, -0.10):
        line(x, -0.06, x, 0.06, 0.011)
    rotate_all(35)


@shape
def cornhole_board():
    # Cornhole board seen from the throwing line: slanted deck, hole near the top.
    poly([(-0.30, -0.34), (0.30, -0.34), (0.20, 0.40), (-0.20, 0.40)])
    poly([(-0.30, -0.40), (0.30, -0.40), (0.30, -0.34), (-0.30, -0.34)])
    poly([(0.30, -0.40), (0.33, -0.36), (0.225, 0.39), (0.20, 0.40)])
    ellipse(0, 0.20, 0.08, 0.06, CUT)
    line(-0.34, -0.34, 0.34, -0.34, 0.014)
    line(0.30, -0.34, 0.20, 0.40, 0.012)
    for x0 in (-0.10, 0.10):                                   # stripe
        line(x0 * 1.5, -0.34, x0, 0.40, 0.012)


def _bag(cx, cz, s, rot, ink, cut, seam_cut):
    m = len(_objs)
    if cut is not None:
        rect(cx - s - 0.025, cz - s - 0.025, cx + s + 0.025, cz + s + 0.025, cut, r=0.07)
    rect(cx - s, cz - s, cx + s, cz + s, ink, r=0.05)
    stroke([(cx - s + 0.05, cz - s + 0.05), (cx + s - 0.05, cz - s + 0.05), (cx + s - 0.05, cz + s - 0.05),
            (cx - s + 0.05, cz + s - 0.05), (cx - s + 0.05, cz - s + 0.05)], 0.012, seam_cut, cap=False)
    rotate_all(rot, cx, cz, start=m)


@shape
def cornhole_bags():
    _bag(-0.13, -0.10, 0.22, 14, INK, None, CUT)
    _bag(0.15, 0.13, 0.22, -18, INK2, CUT, CUT2)


@shape
def football():
    # American football, laces up, end stripes.
    n = 40
    top = [(-0.46 + 0.92 * i / n, 0.27 * (1 - ((-1 + 2 * i / n) ** 2)) ** 0.75) for i in range(n + 1)]
    poly(top + [(x, -z) for x, z in reversed(top[1:-1])])
    line(-0.15, 0.10, 0.15, 0.10, 0.018)
    for i in range(6):
        x = -0.125 + 0.05 * i
        line(x, 0.05, x, 0.15, 0.014)
    for x in (-0.33, -0.29, 0.29, 0.33):
        line(x, -0.3, x, 0.3, 0.014)
    rotate_all(28)


def _stick(sx, shaft_layer, blade_layer):
    stroke([(sx * -0.40, 0.47), (sx * 0.20, -0.33)], 0.05, shaft_layer)
    poly([(sx * 0.17, -0.30), (sx * 0.22, -0.35), (sx * 0.46, -0.37), (sx * 0.48, -0.43), (sx * 0.20, -0.44), (sx * 0.15, -0.38)],
         blade_layer)


@shape
def hockey_sticks():
    # Two crossed hockey sticks over a puck.
    _stick(1, INK, INK)
    for t in (0.05, 0.10):                                     # tape
        x, z = -0.40 + (0.60) * (1 - t), 0.47 - 0.80 * (1 - t)
        line(x - 0.03, z - 0.02, x + 0.03, z + 0.02, 0.012)
    stroke([(0.40, 0.47), (-0.20, -0.33)], 0.09, CUT)
    _stick(-1, INK2, INK2)
    rect(-0.10, -0.48, 0.10, -0.41, INK2, r=0.02)


@shape
def crest():
    # Heraldic shield, bordered and quartered, with a three-point crown above.
    sh = [(-0.32, 0.26), (0.32, 0.26), (0.32, 0.0)] + \
         [(0.32 * math.cos(math.radians(a)), -0.0 - 0.46 * math.sin(math.radians(a))) for a in range(5, 90, 5)] + \
         [(0.0, -0.46)] + \
         [(-0.32 * math.cos(math.radians(a)), -0.46 * math.sin(math.radians(a))) for a in range(85, 0, -5)] + [(-0.32, 0.0)]
    poly(sh)
    inner = [(x * 0.84, (z - 0.26) * 0.86 + 0.23) for x, z in sh]
    stroke(inner + [inner[0]], 0.016, CUT, cap=False)
    line(0.0, 0.23, 0.0, -0.37, 0.014)
    line(-0.27, 0.0, 0.27, 0.0, 0.014)
    poly([(-0.20, 0.30), (0.20, 0.30), (0.22, 0.43), (0.10, 0.36), (0.0, 0.47), (-0.10, 0.36), (-0.22, 0.43)])
    for x in (-0.22, 0.0, 0.22):
        circle(x, 0.45 if x else 0.49, 0.028)


@shape
def ribbon():
    # Award rosette: pleated disc with a centre button, two notched tails.
    for s in (-1, 1):
        poly([(s * 0.02, 0.05), (s * 0.20, 0.05), (s * 0.27, -0.46), (s * 0.19, -0.38), (s * 0.10, -0.46)])
    n = 30
    ros = [((0.33 if i % 2 == 0 else 0.285) * math.cos(math.pi * i / n), 0.14 + (0.33 if i % 2 == 0 else 0.285) * math.sin(math.pi * i / n))
           for i in range(2 * n)]
    poly([(x * 1.06, 0.14 + (z - 0.14) * 1.06) for x, z in ros], CUT)
    poly(ros, INK2)
    circle(0, 0.14, 0.215, CUT2)
    circle(0, 0.14, 0.19, INK3)


@shape
def banner():
    # Scroll banner: arched band, folded tails tucked behind each end.
    def band_edge(z0, n=24):
        return [(-0.36 + 0.72 * i / n, z0 + 0.07 * math.sin(math.pi * i / n)) for i in range(n + 1)]
    for s in (-1, 1):
        poly([(s * 0.27, -0.12), (s * 0.49, -0.12), (s * 0.43, -0.03), (s * 0.49, 0.06), (s * 0.27, 0.06)])
    top, bot = band_edge(0.13), band_edge(-0.07)
    outline = top + list(reversed(bot))
    poly([(x * 1.04, z + (0.012 if z > 0.03 else -0.012)) for x, z in outline], CUT)
    poly(outline, INK2)
    for s in (-1, 1):                                           # fold shadows
        poly([(s * 0.36, -0.07), (s * 0.27, -0.12), (s * 0.30, -0.07)], INK2)


# ─── nature ──────────────────────────────────────────────────────────────────

def _wheat(deg):
    m = len(_objs)
    stroke([(0, -0.46), (0, 0.10)], 0.022)
    for i in range(6):
        z = 0.08 + i * 0.058
        for s in (-1, 1):
            ellipse(s * 0.032, z, 0.026, 0.048, rot=-s * 28, seg=24)
            stroke([(s * 0.045, z + 0.03), (s * 0.075, z + 0.13)], 0.006)
    ellipse(0, 0.44, 0.024, 0.05, seg=24)
    stroke([(0, 0.48), (0, 0.56)], 0.006)
    rotate_all(deg, 0, -0.46, start=m)


@shape
def wheat_stalks():
    for d in (22, 0, -22):
        _wheat(d)


def _bract_pts(cx, cz, w, h, seg=10):
    """One hop bract: a rounded top tapering to a point at the bottom."""
    r = w / 2.0
    top = cz + h / 2.0 - r
    pts = arc(cx, top, r, 0, 180, seg)
    tip = (cx, cz - h / 2.0)
    for side in (-1, 1):
        x0 = cx + side * r
        c = (x0, cz - h * 0.18)
        seq = [((1 - t) ** 2 * x0 + 2 * (1 - t) * t * c[0] + t * t * tip[0],
                (1 - t) ** 2 * top + 2 * (1 - t) * t * c[1] + t * t * tip[1]) for t in (i / seg for i in range(1, seg + 1))]
        pts += seq if side == -1 else list(reversed(seq))[:-1]
    return pts


def _hop_cone(cx, cz, s=1.0, rot=0.0, rows=6, stretch=1.0, strig=True):
    """A hop cone `s` tall: staggered rows of overlapping bracts, each upper row
    lapping over the one below like shingles, white gaps between every bract."""
    m = len(_objs)
    H, W = s * stretch, s * 0.64
    gap = s * 0.035
    z_top, z_bot = cz + H * 0.36, cz - H * 0.36
    zt, zb = z_top + H * 0.12, z_bot - H * 0.10          # the teardrop's ends
    def half_w(z):                                       # widest a little above the middle
        u = min(1.0, max(0.0, (z - zb) / (zt - zb)))
        return W / 2.0 * math.sin(math.pi * u ** 1.25) ** 0.8
    poly([(cx + half_w(z) * sx, z) for sx, z in
          [(1, zt - (zt - zb) * i / 30) for i in range(31)] +
          [(-1, zb + (zt - zb) * i / 30) for i in range(31)]], CUT, y=front())
    for r in reversed(range(rows)):                     # bottom row first, so upper rows lap over it
        z = z_top - (z_top - z_bot) * r / (rows - 1)
        w = max(half_w(z), W * 0.16)
        bh = (z_top - z_bot) / (rows - 1) * 1.9
        if r == rows - 1 or r == 0:
            row = [(0.0, w * 1.5)]
        elif r % 2 == 0:
            row = [(-0.48 * w, w * 1.0), (0.48 * w, w * 1.0)]
        else:
            row = [(-0.62 * w, w * 0.62), (0.62 * w, w * 0.62), (0.0, w * 1.0)]
        for dx, bw in row:
            poly(_bract_pts(cx + dx, z, bw + gap * 2, bh + gap * 2), CUT, y=front())
            poly(_bract_pts(cx + dx, z, bw, bh), INK, y=front())
    if strig:
        stroke([(cx, z_top + H * 0.08), (cx + W * 0.06, z_top + H * 0.22)], s * 0.05, y=front())
    rotate_all(rot, cx, cz, start=m)


def _hop_leaf(cx, cz, s, rot, layer=INK, cut=CUT):
    # Hop leaf: a big top lobe and two side lobes, toothed edge, heart notch at the stalk.
    m = len(_objs)
    lobes = (90, 15, 165)
    pts = []
    for i in range(240):
        d = i * 1.5
        a = math.radians(d)
        bump = max(math.exp(-(((d - c + 180) % 360 - 180) / 34.0) ** 2) for c in lobes)
        notch = 1.0 - 0.5 * math.exp(-(((d - 270 + 180) % 360 - 180) / 18.0) ** 2)
        r = (0.075 + 0.10 * bump + 0.003 * math.cos(32 * a)) * notch * s
        pts.append((cx + math.cos(a) * r, cz + math.sin(a) * r))
    poly(pts, layer)
    stroke([(cx, cz - 0.03 * s), (cx + 0.01 * s, cz - 0.15 * s)], 0.014 * s, layer)
    for c in lobes:
        line(cx, cz - 0.02 * s, cx + math.cos(math.radians(c)) * 0.13 * s, cz + math.sin(math.radians(c)) * 0.13 * s, 0.008 * s, cut)
    rotate_all(rot, cx, cz, start=m)


@shape
def hop():
    # A hop cone with its two leaves: rows of overlapping bracts, leaves fanned on top.
    _hop_leaf(-0.17, 0.27, 1.55, 28)
    _hop_leaf(0.17, 0.29, 1.45, -30)
    _hop_cone(0.0, -0.13, 0.80, rows=7)


@shape
def hop_long():
    # A long, slender hop cone (an elongated variety) under a single leaf.
    _hop_leaf(0.10, 0.36, 1.25, -22)
    _hop_cone(0.0, -0.08, 0.66, rows=9, stretch=1.45)


@shape
def hop_vines():
    # A climbing bine with hanging cones and hop leaves.
    stroke([(-0.46, -0.44), (-0.30, -0.18), (-0.10, -0.12), (0.05, 0.08), (0.25, 0.12), (0.40, 0.40)], 0.022, smooth=True)
    for x, z, sc in ((-0.26, -0.36, 1.1), (0.08, -0.12, 1.25), (0.32, 0.03, 1.0)):
        stroke([(x, z + 0.10 * sc), (x, z + 0.17 * sc)], 0.014)
        _hop_cone(x, z - 0.02 * sc, 0.26 * sc, rows=5)
    _hop_leaf(-0.17, 0.07, 1.0, 15)
    _hop_leaf(0.18, 0.34, 0.85, -20)


def _oak_leaf(cx, cz, L, rot):
    m = len(_objs)
    n = 60
    right = []
    for i in range(n + 1):
        t = i / n
        w = 0.13 * math.sin(math.pi * t) ** 0.7 * (0.62 + 0.38 * abs(math.sin(4.5 * math.pi * t)))
        right.append((cx + w, cz + t * L))
    poly(right + [(2 * cx - x, z) for x, z in reversed(right)])
    stroke([(cx, cz - 0.07), (cx, cz + 0.02)], 0.02)
    line(cx, cz - 0.01, cx, cz + L * 0.88, 0.012)
    for k in range(1, 5):
        z = cz + L * (k / 5.0)
        for s in (-1, 1):
            line(cx, z - 0.04, cx + s * 0.07, z + 0.02, 0.009)
    rotate_all(rot, cx, cz, start=m)


@shape
def oak_leaves():
    # Two oak leaves fanned out over an acorn.
    _oak_leaf(0.0, -0.20, 0.62, 32)
    _oak_leaf(0.0, -0.20, 0.62, -32)
    circle(0, -0.36, 0.11, CUT)
    ellipse(0, -0.39, 0.075, 0.09, INK2)
    poly(ellipse_pts(0, -0.31, 0.095, 0.06, a0=0, a1=180, seg=20) + [(-0.095, -0.32), (0.095, -0.32)], INK2)
    stroke([(0, -0.25), (0.02, -0.21)], 0.016, INK2)
    line(-0.11, -0.315, 0.11, -0.315, 0.012, CUT2)


# ─── characters & props ──────────────────────────────────────────────────────

@shape
def beer_mascot():
    # A cheerful pint with arms and legs, waving.
    half = [(0.20, 0.24), (0.215, 0.18), (0.16, -0.30)]
    poly(mirror_x(half))
    _foam(-0.22, 0.22, 0.27, r=0.065, n=4)
    line(-0.26, 0.20, 0.26, 0.20, 0.014)
    for s in (-1, 1):
        ellipse(s * 0.075, 0.03, 0.045, 0.06, CUT, seg=30)
        circle(s * 0.07, 0.015, 0.024, INK2)
    stroke(arc(0, -0.04, 0.09, 200, 340, 16), 0.022, CUT, cap=False)
    stroke([(-0.19, -0.02), (-0.30, 0.10), (-0.33, 0.26)], 0.035, smooth=True)    # waving arm
    circle(-0.335, 0.29, 0.045)
    stroke([(0.18, -0.06), (0.29, -0.13), (0.22, -0.22)], 0.035, smooth=True)    # hand on hip
    for s in (-1, 1):
        stroke([(s * 0.08, -0.28), (s * 0.10, -0.42)], 0.04)
        ellipse(s * 0.13, -0.445, 0.07, 0.035, seg=24)


@shape
def celtic_knot():
    # Trefoil (triquetra) band with true over/under crossings.
    k = 0.135
    N = 600
    pts = [(k * (math.sin(t) + 2 * math.sin(2 * t)), k * (math.cos(t) - 2 * math.cos(2 * t)))
           for t in (2 * math.pi * i / N for i in range(N + 1))]
    stroke(pts, 0.06, cap=False, smooth=False)
    # find the 3 crossings, then make the strand that comes first after each over
    hits = []

    def seg_x(p1, p2, p3, p4):
        d = (p2[0] - p1[0]) * (p4[1] - p3[1]) - (p2[1] - p1[1]) * (p4[0] - p3[0])
        if abs(d) < 1e-12:
            return None
        ta = ((p3[0] - p1[0]) * (p4[1] - p3[1]) - (p3[1] - p1[1]) * (p4[0] - p3[0])) / d
        tb = ((p3[0] - p1[0]) * (p2[1] - p1[1]) - (p3[1] - p1[1]) * (p2[0] - p1[0])) / d
        return ta if 0 <= ta < 1 and 0 <= tb < 1 else None

    for i in range(N):
        for j in range(i + 20, N):
            if i == 0 and j == N - 1:
                continue
            if seg_x(pts[i], pts[i + 1], pts[j], pts[j + 1]) is not None:
                hits.append((i, j))
    events = sorted([(i, "a", n) for n, (i, j) in enumerate(hits)] + [(j, "b", n) for n, (i, j) in enumerate(hits)])
    over = {}
    for idx, (pos, _, n) in enumerate(events):
        if idx % 2 == 0:
            over[n] = pos
    for n, pos in over.items():
        seg = pts[max(0, pos - 14): pos + 15]
        stroke(seg, 0.10, CUT, cap=False)
        stroke(seg, 0.06, INK2, cap=False)
    print("[celtic_knot] crossings:", len(hits))


def _flame(cx, cz, r, h, lean, layer):
    pts = []
    for i in range(21):                                         # round bottom
        a = math.radians(180 + 180 * i / 20)
        pts.append((cx + math.cos(a) * r, cz + math.sin(a) * r))
    tip = (cx + lean, cz + h)
    for i in range(1, 21):                                      # right side up to the tip
        t = i / 20
        c = (cx + r * 1.1, cz + h * 0.45)
        pts.append(((1 - t) ** 2 * (cx + r) + 2 * (1 - t) * t * c[0] + t * t * tip[0],
                    (1 - t) ** 2 * cz + 2 * (1 - t) * t * c[1] + t * t * tip[1]))
    for i in range(1, 20):                                      # left side back down
        t = i / 20
        c = (cx - r * 0.6 + lean * 0.6, cz + h * 0.55)
        pts.append(((1 - t) ** 2 * tip[0] + 2 * (1 - t) * t * c[0] + t * t * (cx - r),
                    (1 - t) ** 2 * tip[1] + 2 * (1 - t) * t * c[1] + t * t * cz))
    poly(pts, layer)


@shape
def flames():
    _flame(-0.20, -0.22, 0.15, 0.48, -0.10, INK)
    _flame(0.20, -0.22, 0.15, 0.46, 0.10, INK)
    _flame(0.0, -0.24, 0.22, 0.72, 0.04, INK)
    _flame(0.0, -0.26, 0.12, 0.40, 0.03, CUT)
    _flame(0.0, -0.28, 0.07, 0.22, 0.02, INK2)


def _skull(cx, cz, s, layer=INK, cut=CUT):
    ellipse(cx, cz + 0.08 * s, 0.34 * s, 0.33 * s, layer)
    ellipse(cx, cz - 0.08 * s, 0.30 * s, 0.15 * s, layer)
    rect(cx - 0.20 * s, cz - 0.38 * s, cx + 0.20 * s, cz - 0.05 * s, layer, r=0.06 * s)
    for sx in (-1, 1):
        ellipse(cx + sx * 0.135 * s, cz - 0.02 * s, 0.095 * s, 0.085 * s, cut)
    poly([(cx, cz - 0.10 * s), (cx + 0.045 * s, cz - 0.19 * s), (cx - 0.045 * s, cz - 0.19 * s)], cut)
    line(cx - 0.22 * s, cz - 0.29 * s, cx + 0.22 * s, cz - 0.29 * s, 0.016 * s, cut)
    for k in range(-2, 3):
        line(cx + k * 0.065 * s, cz - 0.40 * s, cx + k * 0.065 * s, cz - 0.23 * s, 0.013 * s, cut)


@shape
def skull():
    _skull(0, 0.04, 1.15)


@shape
def hop_head_skull():
    # A skull crowned with hop cones and a leaf.
    _skull(0, -0.12, 0.95)
    for x, z, rot in ((-0.20, 0.30, 25), (0.0, 0.36, 0), (0.20, 0.30, -25)):
        ellipse(x, z, 0.10, 0.15, CUT, rot=rot)
        _hop_cone(x, z - 0.01, 0.27, rot, rows=5)


@shape
def eyeglasses():
    # Front-on specs: rounded rims, keyhole bridge, hinge stubs, a lens glint.
    for s in (-1, 1):
        rect(s * 0.06, -0.17, s * 0.45, 0.15, r=0.10)
        rect(s * 0.095, -0.135, s * 0.415, 0.115, CUT, r=0.075)
        rect(s * 0.44, 0.06, s * 0.50, 0.11, r=0.01)
        stroke([(s * 0.33, 0.06), (s * 0.37, 0.02)], 0.014, INK2)
        stroke([(s * 0.30, 0.02), (s * 0.36, -0.04)], 0.014, INK2)
    stroke(arc(0, 0.02, 0.075, 20, 160, 16), 0.032)


@shape
def safety_goggles():
    # Wrap-around safety goggles on their strap: frame, lens, side vents.
    rect(-0.50, -0.05, 0.50, 0.07, r=0.02)                       # strap
    for s in (-1, 1):
        ellipse(s * 0.17, 0.0, 0.25, 0.20, CUT, seg=48)
        ellipse(s * 0.17, 0.0, 0.23, 0.18, INK2, seg=48)
    ellipse(0, -0.20, 0.09, 0.09, CUT2)                          # nose notch
    for s in (-1, 1):
        ellipse(s * 0.16, 0.01, 0.17, 0.12, CUT2, seg=48)
        ellipse(s * 0.155, 0.01, 0.145, 0.10, INK3, seg=48)
        for k in range(3):
            circle(s * 0.36, 0.06 - k * 0.05, 0.013, CUT2)
    stroke([(-0.25, 0.06), (-0.18, 0.09)], 0.016, CUT2)          # glint


@shape
def hat():
    # Fedora: pinched crown, band, wide brim.
    poly(ellipse_pts(0, -0.06, 0.48, 0.08, seg=60))
    poly([(-0.25, -0.03), (-0.23, 0.22), (-0.12, 0.30), (0.0, 0.25), (0.12, 0.30), (0.23, 0.22), (0.25, -0.03)])
    line(-0.30, -0.025, 0.30, -0.025, 0.016)
    line(-0.30, 0.055, 0.30, 0.055, 0.016)
    line(-0.30, 0.015, 0.30, 0.015, 0.008)
    line(0.0, 0.25, 0.0, 0.18, 0.014)


@shape
def hardhat():
    # Hard hat, front-on: dome with a centre ridge, full brim.
    poly(ellipse_pts(0, -0.08, 0.33, 0.36, a0=0, a1=180, seg=48))
    rect(-0.46, -0.17, 0.46, -0.08, r=0.04)
    line(-0.48, -0.085, 0.48, -0.085, 0.016)
    for x in (-0.06, 0.06):
        line(x, -0.09, x * 0.7, 0.30, 0.014)
    for x in (-0.20, 0.20):
        line(x, -0.09, x * 0.55, 0.20, 0.01)


# ─── render ──────────────────────────────────────────────────────────────────

def main():
    _setup_scene()
    os.makedirs(OUT, exist_ok=True)
    for name, fn in SHAPES.items():
        if ONLY and name not in ONLY:
            continue
        _clear()
        _front_y[0] = -5.0
        fn()
        bpy.context.scene.render.filepath = os.path.join(OUT, name + ".png")
        bpy.ops.render.render(write_still=True)
        print("[silhouette]", name)


main()
