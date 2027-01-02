# build_line_repair.py - a bottling / canning line that's out of order, and OG's spare parts for it.
#
#   python tools/blender/build_line_repair.py [name ...]        (needs: pip install bpy pillow)
#
# Writes to assets/brewery/line_repair/:
#   crate      OG's box of parts, on the floor by a broken line       sign   "out of order", beside it
#   belt seals spring roller nozzle hose rolls      one part each, close up (LineRepair.PARTS)
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import build_cellar_gear as g
import build_stills as st
from build_cellar_gear import box, cyl, mat

OUT = g.ROOT / "assets/brewery/line_repair"
OUT.mkdir(parents=True, exist_ok=True)


def rubber(): return mat("rubber", (.10, .10, .11), 0, .6)
def brass(): return mat("partbrass", (.86, .62, .22), .8, .3)
def blue(): return mat("hoseblue", (.20, .45, .78), 0, .4)
def wood(): return mat("crate", (.66, .46, .27), 0, .8)
def yellow(): return mat("lineyellow", (.95, .74, .12), 0, .4)
def red(): return mat("stopred", (.84, .20, .15), 0, .4)


def tube(pts, r, m, closed=False):
    """A round bar along these points."""
    c = bpy.data.curves.new("t", "CURVE")
    c.dimensions = "3D"; c.bevel_depth = r; c.bevel_resolution = 6; c.use_fill_caps = True
    s = c.splines.new("POLY"); s.points.add(len(pts) - 1); s.use_cyclic_u = closed
    for p, at in zip(s.points, pts):
        p.co = (*at, 1)
    o = bpy.data.objects.new("t", c); bpy.context.collection.objects.link(o)
    c.materials.append(m); c.splines[0].use_smooth = True
    return o


def ring(x, y, z, R, r, m, tilt=0.0):
    tube([(x + R * math.cos(a), y + R * math.sin(a) * math.cos(tilt), z + R * math.sin(a) * math.sin(tilt)) for a in (i * math.tau / 48 for i in range(48))], r, m, True)


def belt(x=0, y=0, z=.06, k=1.0):
    """A ribbed rubber drive belt, lying in a long loop."""
    pts = []
    for i in range(60):
        a = i * math.tau / 60
        pts.append((x + k * .52 * math.copysign(abs(math.cos(a)) ** .7, math.cos(a)), y + k * .24 * math.copysign(abs(math.sin(a)) ** .8, math.sin(a)), z))
    tube(pts, .055 * k, rubber(), True)
    for i in range(0, 60, 2):
        px, py, pz = pts[i]
        cyl((px, py, pz + .03 * k), (px, py, pz + .062 * k), .022 * k, mat("rubberlight", (.30, .30, .32), 0, .6))
    return 1.5, 1.5


def seals():
    """Rubber rings for the fill valves."""
    orange = mat("seal", (.86, .34, .16), 0, .5)
    for x, y, z, t in ((-.24, .06, .06, 0), (.24, .10, .06, 0), (0, -.20, .06, 0), (.04, .0, .16, .35)):
        ring(x, y, z, .19, .05, orange, t)
    return 1.5, 1.5


def spring():
    """The crowner's spring, lying down."""
    n = 9 * 24
    tube([(-.46 + .92 * i / n, .19 * math.cos(i * math.tau / 24), .25 + .19 * math.sin(i * math.tau / 24)) for i in range(n + 1)], .035, g.steel())
    return 1.5, 1.5


def roller():
    """A rubber pressing roller on its steel shaft."""
    cyl((-.60, 0, .22), (.60, 0, .22), .05, g.steel())
    cyl((-.38, 0, .22), (.38, 0, .22), .20, mat("rollgreen", (.22, .50, .36), 0, .5), bev=.03)
    for x in (-.40, .38):
        cyl((x, 0, .22), (x + .02, 0, .22), .13, g.steel())
    return 1.5, 1.5


def nozzle():
    """A spray nozzle for the rinser."""
    cyl((0, 0, 0), (0, 0, .18), .17, brass(), bev=.01)
    cyl((0, 0, .18), (0, 0, .34), .25, brass(), bev=.01)
    cyl((0, 0, .34), (0, 0, .56), .15, brass(), bev=.03)
    for i in range(5):
        a = i * math.tau / 5
        cyl((.075 * math.cos(a), .075 * math.sin(a), .55), (.075 * math.cos(a), .075 * math.sin(a), .566), .024, rubber())
    return 1.5, 1.8


def hose(x=0, y=0, k=1.0, z=0.0):
    """A coil of CO2 hose with its two ends."""
    pts = []
    for i in range(0, 24 * 3 + 1):
        a = i * math.tau / 24
        pts.append((x + k * .36 * math.cos(a), y + k * .32 * math.sin(a), z + k * (.06 + .10 * i / 24)))
    pts = [(x + k * .36, y - k * .36, z + k * .06)] + pts + [(x + k * .42, y - k * .30, z + k * .36)]
    tube(pts, .05 * k, blue())
    for a, b in ((pts[0], (pts[0][0], pts[0][1] - .12 * k, pts[0][2])), (pts[-1], (pts[-1][0] + .05 * k, pts[-1][1] - .12 * k, pts[-1][2]))):
        cyl(a, b, .07 * k, brass())
    return 1.5, 1.7


def rolls():
    """A pair of seaming rolls: steel wheels with a groove round them."""
    for x, y in ((-.24, .06), (.26, -.06)):
        for z0, z1, r in ((0, .08, .22), (.08, .16, .17), (.16, .24, .22), (.24, .34, .09)):
            cyl((x, y, z0), (x, y, z1), r, g.steel() if r != .17 else mat("groove", (.34, .36, .40), .6, .4), bev=.008)
        cyl((x, y, .34), (x, y, .345), .045, rubber())
    return 1.5, 1.5


def crate():
    """An open wooden crate of new parts, still packed the way they came."""
    for z in (.07, .20, .33):
        for y in (-.24, .24):
            box((0, y, z), (.80, .03, .11), wood(), .006)
        for x in (-.39, .39):
            box((x, 0, z), (.03, .46, .11), wood(), .006)
    for x in (-.36, .36):
        for y in (-.26, .26):
            box((x, y, .20), (.06, .03, .40), wood(), .004)
    box((0, 0, .18), (.74, .44, .10), mat("straw", (.86, .72, .42), 0, .9), .02)
    belt(-.16, .02, .28, .42)
    hose(.20, .08, .36, .24)
    cyl((-.05, -.14, .30), (.25, -.17, .36), .055, mat("rollgreen", (.22, .50, .36), 0, .5), bev=.01)
    cyl((-.12, -.13, .29), (.32, -.18, .37), .016, g.steel())
    box((-.10, -.262, .22), (.26, .01, .16), mat("note", (.95, .92, .82), 0, .7), .002)
    return 1.6, 1.9


def sign():
    """A folding yellow sign with a red cross on it."""
    for s in (-1, 1):
        box((0, s * .11, .38), (.44, .03, .78), yellow(), .02, (s * .28, 0, 0))
    for s in (-1, 1):
        box((0, -.145, .42), (.34, .02, .07), red(), .005, (-.28, s * .8, 0))
    return 1.3, 2.4


if __name__ == "__main__":
    todo = sys.argv[1:]
    for n, f in {"crate": crate, "sign": sign, "belt": belt, "seals": seals, "spring": spring, "roller": roller, "nozzle": nozzle, "hose": hose, "rolls": rolls}.items():
        if not todo or n in todo:
            g.render(n, OUT, f)
            st.feather(OUT / f"{n}.png")
