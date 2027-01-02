# build_yard.py - the delivery corner of the yard (scripts/exterior/loading_dock.gd, garage_lot.gd).
#
#   python tools/blender/build_yard.py [name ...]      (needs: pip install bpy pillow)
#
# Same view, scale and lights as build_cellar_gear.py, into assets/exterior/yard/:
#   dock          the raised dock with its bumpers and steps, and the pad the car backs onto
#   garage        three open bays under the brewery's dark roof and white trim
#   garage_apron  the concrete in front of it, one parking bay per car
# WALL is how far behind the middle of the picture the wall stands (metres).
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g
import bpy

OUT = g.ROOT / "assets/exterior/yard"
DOCK_WALL, GARAGE_WALL = 3.4, -1.3


def paint(n, c, r=.55): return g.mat(n, c, 0, r)
def concrete(): return paint("concrete", (.60, .59, .57), .85)
def joint(): return paint("joint", (.45, .44, .43), .9)
def board(): return paint("board", (.27, .31, .35), .6)
def trim(): return paint("trim", (.90, .89, .86), .5)
def shingle(k=0): return paint(f"shingle{k}", (.20 + .025 * k, .22 + .025 * k, .26 + .025 * k), .8)
def dark(): return paint("dark", (.13, .12, .12), .9)
def wood(): return paint("wood", (.52, .36, .23), .7)


def tyre(x, y, z, flat=True):
    g.tor((x, y, z), .23, .09, g.black(), (0, 0, 0) if flat else (math.pi / 2, 0, 0))


def pad(x0, x1, y0, y1, nx, ny):
    """A concrete slab poured in squares."""
    g.box(((x0 + x1) / 2, (y0 + y1) / 2, .02), (x1 - x0, y1 - y0, .04), joint(), .02)
    w, d = (x1 - x0) / nx, (y1 - y0) / ny
    for i in range(nx):
        for j in range(ny):
            g.box((x0 + w * (i + .5), y0 + d * (j + .5), .03), (w - .035, d - .035, .05), concrete(), .012)


def stripe(x, y, w, d, m=None):
    g.box((x, y, .058), (w, d, .006), m or trim(), .002)


def dock():
    w = DOCK_WALL
    pad(-3.0, 2.7, -2.7, w, 4, 4)
    for s in (-1, 1):                                          # where the car goes
        stripe(s * 1.35, -.35, .09, 4.4, g.yellow())
    h, d = .82, 1.25
    g.box((0, w - d / 2, h / 2), (4.6, d, h), concrete(), .03)
    g.box((0, w - d + .02, h - .06), (4.62, .07, .13), g.dsteel(), .01)
    for i in range(12):                                        # yellow and black edge
        g.box((-2.1 + i * .382, w - d + .10, h + .004), (.382, .18, .012), g.yellow() if i % 2 == 0 else g.black(), .001)
    for s in (-1, 1):                                          # rubber bumpers
        g.box((s * .82, w - d - .07, h - .30), (.30, .16, .42), g.rubber(), .04)
        for z in (-.12, .12):
            g.cyl((s * .82, w - d - .16, h - .30 + z), (s * .82, w - d - .14, h - .30 + z), .03, g.steel())
    g.box((0, w - d + .28, h + .015), (1.7, .62, .03), g.steel(), .01)      # the dock plate
    for k in range(5):
        g.box((-.6 + k * .3, w - d + .28, h + .035), (.03, .5, .012), g.dsteel(), .003)
    for k in range(3):                                         # steps up the side
        g.box((2.3 + .17 + k * .30, w - .62, (h - .22 * (k + 1)) / 2), (.32, 1.0, h - .22 * (k + 1)), concrete(), .015)
    for y in (w - 1.1, w - .14):
        for a, b in (((2.2, y, h), (2.2, y, h + .9)), ((2.2, y, h + .9), (3.1, y, .95)), ((3.1, y, .95), (3.1, y, .05))):
            g.cyl(a, b, .028, g.yellow())
            g.sph(b, .028, g.yellow())
    for s in (-1, 1):                                          # posts nobody backs into twice
        g.cyl((s * 2.45, w - 2.0, 0), (s * 2.45, w - 2.0, .95), .09, g.yellow())
        g.cyl((s * 2.45, w - 2.0, .62), (s * 2.45, w - 2.0, .76), .093, g.black())
    g.box((-1.85, w - .42, h + .07), (.75, .62, .12), wood(), .01)          # two pallets, a hand truck
    g.box((-1.85, w - .42, h + .21), (.75, .62, .12), wood(), .01)
    return 7.0, 9.6


def garage_apron():
    pad(-3.75, 3.75, -2.3, 2.6, 3, 3)
    for k in range(4):
        stripe(-3.6 + k * 2.4, .12, .08, 4.5)
    return 7.9, 5.6


def garage():
    f = GARAGE_WALL                                            # the front wall
    w, d, h, rise = 7.5, 4.2, 3.0, 1.9
    b = f + d
    g.box((0, f + d / 2, .03), (w, d, .06), concrete(), .01)
    g.box((0, b - .08, h / 2), (w, .16, h), board(), .01)
    for s in (-1, 1):
        g.box((s * (w / 2 - .08), f + d / 2, h / 2), (.16, d, h), board(), .01)
    bay, post = 2.1, .3
    for k in range(4):                                         # posts between the bays
        x = -w / 2 + post / 2 + k * (bay + post)
        g.box((x, f + .08, h / 2), (post, .18, h), board(), .01)
        for s in (-1, 1):
            g.box((x + s * (post / 2 - .05), f - .03, 1.25), (.11, .08, 2.5), trim(), .01)
    g.box((0, f + .08, h - .24), (w, .18, .5), board(), .01)
    for k in range(3):
        x = -w / 2 + post + bay / 2 + k * (bay + post)
        g.box((x, f - .03, 2.55), (bay + .2, .08, .13), trim(), .01)
        for j in range(3):                                     # the door, rolled most of the way up
            g.box((x, f + .12, 2.44 - j * .13), (bay, .05, .12), trim(), .012)
        g.box((x, f + 2.4, .07), (bay - .3, 3.0, .02), paint("floor", (.42, .41, .40), .6), .002)
        g.cyl((x, f - .18, 2.98), (x, f - .34, 2.86), .11, g.black(), .15)                 # lamps
        g.sph((x, f - .33, 2.83), .07, g.mat("bulb", (1, .9, .65), 0, .3))
    # what's inside, as far as you can see in
    for j in range(4):
        tyre(-3.25, f + .75, .15 + j * .18)
    g.box((-2.2, f + 1.2, .45), (1.1, .5, .9), paint("chest", (.70, .16, .13), .4), .03)
    for z in (.25, .45, .65, .82):
        g.box((-2.2, f + .945, z), (.95, .02, .03), g.steel(), .004)
    g.box((0, f + 1.3, .82), (1.7, .6, .08), wood(), .01)
    for s in (-1, 1):
        g.box((s * .75, f + 1.3, .4), (.1, .5, .8), wood(), .01)
    g.cyl((.5, f + 1.2, .86), (.5, f + 1.2, 1.1), .10, paint("can", (.20, .42, .58), .4))
    g.cyl((-.2, f + 1.2, .86), (-.2, f + 1.2, 1.05), .08, g.yellow())
    for x in (1.62, 3.18):                                       # a two-post lift
        g.box((x, f + 1.0, 1.1), (.22, .25, 2.2), paint("lift", (.16, .38, .55), .4), .02)
    # roof: rows of shingles, ridge along the front
    over, half = .35, d / 2 + .35
    slope = math.atan2(rise, half)
    length = math.hypot(rise, half)
    n = 9
    for s in (-1, 1):
        for i in range(n):
            t = (i + .5) / n
            y, z = f + d / 2 + s * half * (1 - t), h + rise * t - .02
            g.box((0, y, z), (w + 2 * over, length / n + .05, .07), shingle(i % 3), .012, (-s * slope + .03 * s, 0, 0))
            if s < 0:                             # the gaps between the shingles, every other row shifted
                for k in range(-12, 13):
                    x = (k + .5 * (i % 2)) * .42
                    if abs(x) < w / 2 + over:
                        g.box((x, y, z + .037), (.018, length / n, .01), dark(), .001, (slope - .03, 0, 0))
        g.box((0, f + d / 2 + s * (half + .02), h - .05), (w + 2 * over + .06, .07, .18), trim(), .01)
    for s in (-1, 1):                                          # gable ends
        for k in (-1, 1):
            g.box((s * (w / 2 + over), f + d / 2 + k * half / 2, h + rise / 2 - .01), (.08, length + .06, .20), trim(), .01, (-k * slope, 0, 0))
    g.box((0, f + d / 2, h + rise + .02), (w + 2 * over, .16, .08), trim(), .02)
    # the name board stands on the front of the roof
    g.box((0, f - .02, h + .62), (3.6, .09, .72), wood(), .03)
    g.box((0, f - .08, h + .62), (3.4, .03, .54), board(), .01)
    t = bpy.data.curves.new("t", "FONT")
    t.body, t.align_x, t.align_y, t.size, t.extrude = "GARAGE", "CENTER", "CENTER", .56, .015
    o = bpy.data.objects.new("t", t)
    o.location, o.rotation_euler = (0, f - .12, h + .62), (math.pi / 2, 0, 0)
    o.data.materials.append(trim())
    bpy.context.collection.objects.link(o)
    for s in (-1, 1):                                          # a tyre on the wall, a barrel, a cone
        tyre(s * 3.6, f - .08, 1.5, False)
    g.cyl((4.0, f - .05, 0), (4.0, f - .05, .8), .26, paint("drum", (.16, .38, .55), .4), bev=.02)
    return 8.9, 11.2


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for name in sys.argv[1:] or ["dock", "garage", "garage_apron"]:
        g.render(name, OUT, globals()[name], shadow=name != "garage_apron")
