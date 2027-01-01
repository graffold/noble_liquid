# build_own_line.py - the pieces of a bottling / canning line players lay out themselves.
#
#   python tools/blender/build_own_line.py [name ...]        (needs: pip install bpy pillow)
#
# Same view and scale as the lines' own machines (109.4 px a metre on the floor, 70 px a metre
# up, drawn at half size), so the belts meet them at the same height. Writes to
# assets/brewery/own_line/:
#   belt_<w|n>_h, _v      48 game px of wide / narrow belt running across, and up the screen
#   belt_<w|n>_<en|es|wn|ws>   a corner, by the two sides it joins
#   leg                   the tall leg OwnLineArt cuts to length under a belt
#   table, table_big      a round table
#   twist drum grip grip_rinse switchback spiral vacuum     ways down from the pallet (LineSim.DROPS)
#   labeler_1 ... _6      wrap-around, cold glue, shrink sleeve, hot glue, rotary, printer (LineSim.LEVELS); eye = the queue sensor
#   caps_box lids_box carton label_roll spare_roller(_full)     what it uses up, standing beside it (LineStock)
#   packer_3              the packing table the player builds (its parts close up: build_pack_cell.py)
#   <machine>_v           the same standing up and down the screen; filler_v_<bot|can>, and its _heads to go over the bottles
#   ring, ring_heads      the ring filler, and what hangs over its bottles
#   bench, bench_<purge|fill|cap>, head_<purge|fill|cap|seam>     one 12 px slot of the filler, close up
#   belt_<w|n>_slide_h, _v     the steel chute of the gravity slide
#   unload                the table that takes the top layer off a pallet, at the pallet's height
# OwnLineArt knows where the belt's middle is in each: CUT below.
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g
import build_stills as st
from build_cellar_gear import box, cyl, mat
from mathutils import Matrix
from PIL import Image

BIG = 2.5                                 # the filler's heads are seen this much closer (OwnLineMenu)
OUT = g.ROOT / "assets/brewery/own_line"
OUT.mkdir(parents=True, exist_ok=True)
BELT = .9
WIDTH = {"w": 44, "n": 20}                # game px, edge to edge (OwnLineArt.WIDTH)
CUT = {"top": 4, "skirt": 9}              # game px kept above the back edge / below the front edge
M = 2 / g.PXM                             # one game px, metres
HIGH = 1.65                               # the unload table's top: the pallet's top layer


def run(hw, x0, x1, y0, y1, rails, top=None):
    """A stretch of belt; `rails` = which edges (n s e w) have a side rail."""
    cx, cy, lx, ly = (x0 + x1) / 2, (y0 + y1) / 2, x1 - x0, y1 - y0
    box((cx, cy, BELT - .05), (lx, ly, .09), g.steel(), 0)
    box((cx, cy, BELT - .002), (lx - (.05 if rails in ("ew", "e", "w") else 0), ly - (.05 if rails == "ns" else 0), .012), top or g.black(), 0)
    r = .013
    if "n" in rails: cyl((x0, y1 - r, BELT + .045), (x1, y1 - r, BELT + .045), r, g.steel())
    if "s" in rails: cyl((x0, y0 + r, BELT + .045), (x1, y0 + r, BELT + .045), r, g.steel())
    if "e" in rails: cyl((x1 - r, y0, BELT + .045), (x1 - r, y1, BELT + .045), r, g.steel())
    if "w" in rails: cyl((x0 + r, y0, BELT + .045), (x0 + r, y1, BELT + .045), r, g.steel())


def cut(n, x0, x1, y0, y1):
    """Keep x0..x1, y0..y1 (game px from the belt's middle)."""
    p = OUT / f"{n}.png"
    im = Image.open(p)
    cx, cy = im.width / 2, im.height / 2 - BELT * g.UPM
    im.crop((round(cx + x0 * 2), round(cy + y0 * 2), round(cx + x1 * 2), round(cy + y1 * 2))).save(p)


def belts(todo):
    for k, w in WIDTH.items():
        hw = w * M / 2
        far = 1.1
        def straight():
            run(hw, -far, far, -hw, hw, "ns")
            return 1.6, 2.6
        def upright():
            run(hw, -hw, hw, -far, far, "ew")
            return 1.6, 2.6
        if not todo or f"belt_{k}_h" in todo:
            g.render(f"belt_{k}_h", OUT, straight)
            cut(f"belt_{k}_h", -24, 24, -w / 2 - CUT["top"], w / 2 + CUT["skirt"])
        if not todo or f"belt_{k}_v" in todo:
            g.render(f"belt_{k}_v", OUT, upright)
            cut(f"belt_{k}_v", -w / 2, w / 2, -24, 24)
        def chute():
            run(hw, -far, far, -hw, hw, "ns", g.steel())
            return 1.6, 2.6
        def chute_up():
            run(hw, -hw, hw, -far, far, "ew", g.steel())
            return 1.6, 2.6
        if not todo or f"belt_{k}_slide_h" in todo:
            g.render(f"belt_{k}_slide_h", OUT, chute)
            cut(f"belt_{k}_slide_h", -24, 24, -w / 2 - CUT["top"], w / 2 + CUT["skirt"])
        if not todo or f"belt_{k}_slide_v" in todo:
            g.render(f"belt_{k}_slide_v", OUT, chute_up)
            cut(f"belt_{k}_slide_v", -w / 2, w / 2, -24, 24)
        for c in ("en", "es", "wn", "ws"):
            if todo and f"belt_{k}_{c}" not in todo:
                continue
            def corner():
                sx, sy = (1 if c[0] == "e" else -1), (1 if c[1] == "n" else -1)
                run(hw, -hw, hw, -hw, hw, ("w" if sx > 0 else "e") + ("s" if sy > 0 else "n"))
                run(hw, *((hw, far) if sx > 0 else (-far, -hw)), -hw, hw, "ns")
                run(hw, -hw, hw, *((hw, far) if sy > 0 else (-far, -hw)), "ew")
                return 1.6, 2.6
            g.render(f"belt_{k}_{c}", OUT, corner)
            cut(f"belt_{k}_{c}", -w / 2, w / 2, -w / 2 - CUT["top"], w / 2 + CUT["skirt"])


def leg():
    cyl((0, 0, 0), (0, 0, 1.8), .022, g.steel())
    cyl((0, 0, 0), (0, 0, .02), .045, g.black())
    return .5, 3.2


def unload():
    """One tile wide: a roller table as high as the pallet's top layer, with a pusher over it."""
    w = 100 / g.PXM
    blue = mat("lineblue", (.26, .50, .78), 0, .45)
    for x in (-w / 2 + .06, w / 2 - .06):
        for y in (-.42, .42):
            box((x, y, HIGH / 2), (.07, .07, HIGH), blue, .008)
    for z in (.35, 1.05):
        for y in (-.42, .42):
            box((0, y, z), (w - .1, .04, .05), g.steel(), .004)
    box((0, 0, HIGH - .06), (w, .92, .08), g.steel(), .008)
    for i in range(9):
        x = -w / 2 + .06 + i * (w - .12) / 8
        cyl((x, -.42, HIGH), (x, .42, HIGH), .022, g.dsteel())
    for y in (-.45, .45):
        cyl((-w / 2, y, HIGH + .10), (w / 2, y, HIGH + .10), .016, g.steel())
    for y in (-.38, .38):                     # the pusher: a bar on two rails overhead
        box((-w / 2 + .08, y, HIGH + .28), (.05, .05, .50), blue, .006)
    box((-w / 2 + .08, 0, HIGH + .16), (.06, .74, .10), mat("lineyellow", (.95, .74, .12), 0, .4), .01)
    box((w / 2 - .14, -.47, 1.05), (.16, .05, .22), g.black(), .01)
    box((w / 2 - .14, -.50, 1.08), (.09, .02, .06), g.green(), .004)
    return 2.6, 5.4


def table_big():
    return table(66)                      # LineSim.BIG_R


def table(size=42):
    """A round table turning slowly: bottles waiting their turn go round on it."""
    r = size * M                          # LineSim.TABLE_R
    cyl((0, 0, 0), (0, 0, BELT - .10), .10, g.steel())
    cyl((0, 0, 0), (0, 0, .03), .34, g.dsteel(), bev=.01)
    cyl((0, 0, BELT - .10), (0, 0, BELT - .02), r, g.steel(), bev=.01)
    cyl((0, 0, BELT - .02), (0, 0, BELT), r - .03, g.black())
    for k in (.35, .68):
        g.tor((0, 0, BELT), r * k, .006, g.dsteel())
    g.tor((0, 0, BELT + .045), r, .014, g.steel())
    return 2.8 * size / 42, 4.0 * size / 42


def helix(r, turns, start, n, z0=HIGH, z1=BELT):
    """Points winding down (as OwnLineArt._on_drop has the bottles go)."""
    out = []
    for i in range(n + 1):
        a = start + i / n * turns * math.tau
        out.append((r * math.cos(a), -r * math.sin(a), z0 + (z1 - z0) * i / n))
    return out


def tube(pts, r, m):
    for a, b in zip(pts, pts[1:]):
        cyl(a, b, r, m)


def spiral():
    """A belt of slats winding twice round a post."""
    blue = mat("lineblue", (.26, .50, .78), 0, .45)
    cyl((0, 0, 0), (0, 0, HIGH + .22), .085, blue, bev=.01)
    cyl((0, 0, 0), (0, 0, .03), .34, g.dsteel(), bev=.01)
    cyl((0, 0, HIGH + .22), (0, 0, HIGH + .27), .12, g.dsteel(), bev=.01)
    mid, outer, inner = (helix(r * M, 2, math.pi / 2, 64) for r in (17, 23, 11))
    for a, b, c, d in zip(outer, outer[1:], inner, inner[1:]):
        x, y, z = [(a[k] + b[k] + c[k] + d[k]) / 4 for k in range(3)]
        slat = box((x, y, z - .02), (12 * M, .066, .022), g.black(), .003)
        slat.rotation_euler[2] = math.atan2(y, x)
    for p, up in ((outer, .06), (inner, .03)):
        tube([(x, y, z + up) for x, y, z in p], .011, g.steel())
        tube([(x, y, z - .04) for x, y, z in p], .015, g.steel())
    for k in range(4):
        a = math.tau * k / 4 + .4
        cyl((23 * M * math.cos(a), 23 * M * math.sin(a), 0), (23 * M * math.cos(a), 23 * M * math.sin(a), HIGH - .1), .014, g.steel())
    return 2.4, 5.4


def drum():
    """A turning drum with pockets; a rail winds down round it for the bottles to stand on."""
    yellow = mat("lineyellow", (.95, .74, .12), 0, .4)
    cyl((0, 0, 0), (0, 0, .04), .30, g.dsteel(), bev=.01)
    cyl((0, 0, 0), (0, 0, BELT - .06), .07, mat("lineblue", (.26, .50, .78), 0, .45))
    cyl((0, 0, BELT - .06), (0, 0, HIGH + .16), 9 * M, mat("lineblue", (.26, .50, .78), 0, .45), bev=.012)
    for k in range(10):                       # the pockets' edges
        a = math.tau * k / 10
        r = 10.5 * M
        cyl((r * math.cos(a), r * math.sin(a), BELT - .04), (r * math.cos(a), r * math.sin(a), HIGH + .14), .016, yellow)
    cyl((0, 0, HIGH + .16), (0, 0, HIGH + .28), .09, g.dsteel(), bev=.01)
    tube([(x, y, z - .015) for x, y, z in helix(17 * M, 1, -math.pi / 2, 40)], .022, g.steel())
    for h in (.10,):
        tube([(x, y, z + h) for x, y, z in helix(22 * M, 1, -math.pi / 2, 40)], .010, g.steel())
    for k in range(3):
        a = math.tau * k / 3 + .5
        cyl((22 * M * math.cos(a), 22 * M * math.sin(a), 0), (22 * M * math.cos(a), 22 * M * math.sin(a), HIGH), .014, g.steel())
    return 2.4, 5.4


def switchback():
    """Four short runs of belt, each lower than the last and nearer to us."""
    blue = mat("lineblue", (.26, .50, .78), 0, .45)
    for n in range(4):
        y = (13.5 - 9 * n) * M
        z = HIGH + (BELT - HIGH) * n / 3
        box((0, y, z - .03), (44 * M, 8.4 * M, .05), g.steel(), .006)
        box((0, y, z - .002), (42 * M, 6.6 * M, .012), g.black(), 0)
        for x in (-20 * M, 20 * M):
            cyl((x, y, z - .05), (x, y, z + .004), 4 * M, g.dsteel(), bev=.004)
        cyl((-21 * M, y - 4 * M, z + .05), (21 * M, y - 4 * M, z + .05), .009, g.steel())
        for x in (-20 * M, 20 * M):
            cyl((x, y, 0), (x, y, z - .05), .016, blue)
    return 2.4, 5.4


def twist():
    """A cage of rods that turns the cans right over as they fall through it."""
    yellow = mat("lineyellow", (.95, .74, .12), 0, .4)
    for k in range(6):
        tube([(x, y, z + .03) for x, y, z in helix(9 * M, .5, math.tau * k / 6, 20, HIGH + .12, BELT)], .011, g.steel())
    for z in (HIGH + .15, (HIGH + BELT) / 2 + .1, BELT + .06):
        g.tor((0, 0, z), 10 * M, .016, yellow)
    for x in (-15 * M, 15 * M):
        cyl((x, 6 * M, 0), (x, 6 * M, HIGH + .15), .022, g.steel())
        for z in (HIGH + .15, BELT + .06):
            cyl((x, 6 * M, z), (0, 9 * M, z), .014, g.steel())
    spray(12 * M)
    return 2.4, 5.4


def spray(y):
    """A water pipe with nozzles, and a tray under it."""
    cyl((14 * M, y, .5), (14 * M, y, HIGH + .10), .024, mat("linewater", (.20, .62, .80), 0, .35))
    for i in range(3):
        z = BELT + .28 + i * .20
        cyl((14 * M, y, z), (8 * M, y - 3 * M, z), .014, mat("linewater", (.20, .62, .80), 0, .35))
        cyl((8 * M, y - 3 * M, z), (6 * M, y - 4 * M, z), .024, g.dsteel())
    box((0, 0, .34), (32 * M, 18 * M, .06), g.steel(), .01)


def grip_rinse():
    out = grip()
    spray(-2 * M)
    return out


def vacuum():
    """The fan under a vacuum ramp, with its pipe up to the belt."""
    blue = mat("lineblue", (.26, .50, .78), 0, .45)
    y = -.42                                  # in front of the belt's legs
    box((0, y, .16), (.46, .26, .28), blue, .03)
    cyl((-.06, y - .10, .20), (-.06, y - .17, .20), .10, g.dsteel(), bev=.01)
    cyl((-.06, y - .17, .20), (-.06, y - .18, .20), .06, g.black())
    cyl((.12, y, .28), (.12, y, .62), .055, g.steel())
    cyl((.12, y, .62), (.12, -.10, .86), .055, g.steel())
    return 2.4, 5.4


def grip():
    """Bottles go in at the top between two gripping belts and come out at the filler's height."""
    blue = mat("lineblue", (.26, .50, .78), 0, .45)
    for x in (-.26, .26):
        box((x, .30, .98), (.08, .10, 1.96), blue, .01)
    box((0, .30, 1.98), (.60, .16, .10), blue, .02)
    for x in (-.13, .13):
        for z in (BELT + .10, HIGH + .06):
            cyl((x, .10, z), (x, .24, z), .07, g.dsteel(), bev=.008)
        box((x, .17, (BELT + HIGH) / 2 + .08), (.15, .12, HIGH - BELT), g.rubber(), .02)
    for i in range(7):
        for x in (-.05, .05):
            box((x, .10, BELT + .16 + i * .10), (.03, .05, .05), mat("lineyellow", (.95, .74, .12), 0, .4), .005)
    return 2.4, 5.4


def frame(panel):
    """A labeler's table with the belt through it, 50 x 100 floor px, and a panel at the back."""
    w = 50 * M
    box((0, 0, BELT - .09), (w, .80, .10), g.steel(), .012)
    box((0, 0, BELT - .002), (w, 14 * M, .012), g.black(), 0)
    for y in (-10 * M, 10 * M):
        cyl((-w / 2, y, BELT + .09), (w / 2, y, BELT + .09), .012, g.steel())
    for x in (-w / 2 + .06, w / 2 - .06):
        for y in (-.36, .36):
            cyl((x, y, 0), (x, y, BELT - .12), .028, g.steel())
    box((0, .34, BELT + panel / 2), (w, .05, panel), g.steel(), .01)
    box((w / 2 - .10, -.40, BELT + .10), (.16, .05, .14), g.black(), .01)
    box((w / 2 - .10, -.43, BELT + .11), (.11, .01, .08), mat("lcd", (.45, .85, .95), 0, .3), .003)


def labeler_1():
    """Wrap-around: a roll of labels in, the backing paper out, a pad that turns them."""
    frame(.62)
    blue = mat("lineblue", (.26, .50, .78), 0, .45)
    for x, r in ((-.22, .19), (.24, .12)):
        cyl((x, .30, BELT + .72), (x, .20, BELT + .72), r, g.white(), bev=.01)
        cyl((x, .20, BELT + .72), (x, .17, BELT + .72), r * .3, g.black())
    cyl((.02, .24, BELT), (.02, .24, BELT + .42), .05, blue, bev=.01)
    box((-.10, .24, BELT + .30), (.26, .02, .20), g.white(), .003, (0, 0, .3))
    box((.10, -.20, BELT + .22), (.40, .05, .26), blue, .02)
    return 2.4, 5.0


def labeler_2():
    """Cold glue: a tall stack of paper labels, a glue roller and its pot."""
    frame(.40)
    red = mat("linered", (.72, .24, .18), 0, .45)
    amber = mat("glue", (.93, .72, .34), 0, .35)
    box((-.26, .24, BELT + .55), (.22, .16, .80), red, .02)
    box((-.26, .155, BELT + .52), (.15, .02, .62), g.white(), .004)
    cyl((.02, .22, BELT + .06), (.02, .22, BELT + .46), .11, amber, bev=.015)
    cyl((.02, .22, BELT + .46), (.02, .22, BELT + .62), .035, g.steel())
    cyl((.29, .22, BELT + .04), (.29, .22, BELT + .42), .12, g.steel(), bev=.015)
    cyl((.29, .22, BELT + .42), (.29, .22, BELT + .425), .10, amber)
    g.tube([(.29, .22, BELT + .42), (.26, .20, BELT + .66), (.10, .20, BELT + .66), (.03, .21, BELT + .58)], .016, g.black())
    return 2.4, 5.0


def labeler_3():
    """Shrink sleeve: a reel of sleeves on top, then a hot tunnel glowing inside."""
    frame(.30)
    glow = mat("hot", (1.0, .48, .14), 0, .4)
    b = glow.node_tree.nodes["Principled BSDF"]
    b.inputs["Emission Color"].default_value = (1.0, .30, .05, 1)
    b.inputs["Emission Strength"].default_value = 1.6
    box((.14, .22, BELT + .52), (.54, .14, 1.0), g.steel(), .02)
    box((.14, .145, BELT + .46), (.44, .01, .74), g.black(), 0)
    for i in range(4):
        box((.14, .135, BELT + .18 + i * .19), (.38, .02, .035), glow, .008)
    box((.14, .06, BELT + 1.02), (.56, .48, .07), g.steel(), .02)
    cyl((.14, .06, BELT + 1.05), (.14, .06, BELT + 1.24), .05, g.dsteel())
    box((-.28, .28, BELT + .55), (.08, .08, 1.1), mat("lineblue", (.26, .50, .78), 0, .45), .01)
    cyl((-.26, .24, BELT + 1.02), (-.26, .12, BELT + 1.02), .20, mat("sleeve", (.62, .80, .74), 0, .3), bev=.01)
    cyl((-.26, .12, BELT + 1.02), (-.26, .09, BELT + 1.02), .06, g.black())
    return 2.4, 5.4


def labeler_0():
    """Hand-fed: a tilted roll and one pad, for someone to feed bottles past."""
    frame(.30)
    cyl((-.04, .30, BELT + .55), (-.04, .16, BELT + .55), .20, g.white(), bev=.01)
    cyl((-.04, .16, BELT + .55), (-.04, .13, BELT + .55), .06, g.black())
    box((.18, .20, BELT + .20), (.08, .10, .34), mat("lineblue", (.26, .50, .78), 0, .45), .02)
    box((-.04, .30, BELT + .30), (.06, .06, .5), g.steel(), .008)
    return 2.4, 5.0


def labeler_4():
    """Hot glue wrap: a tall reel of film, a heated glue tank and its hose."""
    frame(.34)
    amber = mat("glue", (.93, .72, .34), 0, .35)
    cyl((-.20, .26, BELT + .10), (-.20, .26, BELT + .72), .17, mat("film", (.86, .90, .84), 0, .25), bev=.01)
    cyl((-.20, .26, BELT + .72), (-.20, .26, BELT + .80), .05, g.black())
    cyl((.04, .22, BELT + .05), (.04, .22, BELT + .60), .06, g.steel(), bev=.01)
    box((.28, .24, BELT + .34), (.22, .20, .56), mat("lineorange", (.86, .46, .16), 0, .45), .03)
    box((.28, .13, BELT + .42), (.12, .01, .12), amber, .004)
    g.tube([(.28, .24, BELT + .60), (.24, .22, BELT + .82), (.10, .20, BELT + .78), (.05, .18, BELT + .55)], .02, g.black())
    return 2.4, 5.0


def labeler_5():
    """Rotary: a wheel with six places, and the label head behind it."""
    w = 50 * M
    blue = mat("lineblue", (.26, .50, .78), 0, .45)
    box((0, .04, .44), (w, .84, .76), blue, .03)
    box((0, 0, BELT - .05), (w, .86, .08), g.steel(), .012)
    box((0, 0, BELT - .002), (w, 14 * M, .012), g.black(), 0)
    cyl((0, .10, BELT - .02), (0, .10, BELT + .012), .36, g.dsteel(), bev=.006)
    cyl((0, .10, BELT), (0, .10, BELT + .95), .10, g.steel(), bev=.01)
    cyl((0, .10, BELT + .86), (0, .10, BELT + 1.0), .34, blue, bev=.03)
    for k in range(6):
        a = math.tau * k / 6 + .26
        cyl((.27 * math.cos(a), .10 + .27 * math.sin(a), BELT + .70), (.27 * math.cos(a), .10 + .27 * math.sin(a), BELT + .88), .035, g.steel())
    cyl((.30, .40, BELT + .10), (.30, .40, BELT + .62), .13, g.white(), bev=.01)
    box((w / 2 - .12, -.44, BELT - .26), (.18, .03, .14), mat("lcd", (.45, .85, .95), 0, .3), .006)
    return 2.4, 5.4


def labeler_6():
    """Printer: a clean white hood with four ink colours along the top."""
    frame(.30)
    box((0, .20, BELT + .62), (44 * M, .30, .62), g.white(), .05)
    box((0, .04, BELT + .46), (30 * M, .06, .20), g.black(), .01)
    for i, c in enumerate(((.10, .62, .78), (.82, .16, .46), (.95, .80, .16), (.14, .14, .16))):
        x = (-13.5 + 9 * i) * M
        cyl((x, .22, BELT + .92), (x, .22, BELT + 1.14), .055, mat(f"ink{i}", c, 0, .25), bev=.01)
    box((.22, .045, BELT + .74), (.16, .01, .10), mat("lcd", (.45, .85, .95), 0, .3), .003)
    return 2.4, 5.4


def packer():
    """The packing table: a press bar at the back and a flat place to stand cases."""
    w = 50 * M
    box((0, 0, BELT - .05), (w, .84, .08), g.steel(), .012)
    for x in (-w / 2 + .06, w / 2 - .06):
        for y in (-.36, .36):
            cyl((x, y, 0), (x, y, BELT - .08), .028, g.steel())
    box((-.10, 0, BELT - .002), (30 * M, 14 * M, .012), g.black(), 0)
    kraft = mat("kraft", (.78, .60, .40), 0, .7)
    for i in range(3):
        box((-.08, .30, BELT + .03 + i * .05), (.50, .16, .045), kraft, .004)
    cyl((.34, .34, BELT), (.34, .34, BELT + .52), .03, g.steel())
    box((.22, .34, BELT + .50), (.30, .08, .06), mat("lineyellow", (.95, .74, .12), 0, .4), .01)
    return 2.4, 5.0


def packer_3():
    """The packing table the player builds: a steel top with a pusher, a stop, a sensor and the control box."""
    w = 50 * M
    box((0, 0, BELT - .05), (w, .84, .08), g.steel(), .012)
    for x in (-w / 2 + .06, w / 2 - .06):
        for y in (-.36, .36):
            cyl((x, y, 0), (x, y, BELT - .08), .028, g.steel())
    yellow = mat("lineyellow", (.95, .74, .12), 0, .4)
    box((-.12, .32, BELT + .07), (.12, .20, .12), mat("lineblue", (.26, .50, .78), 0, .45), .015)
    cyl((-.12, .24, BELT + .07), (-.12, .16, BELT + .07), .016, g.steel())
    box((-.12, .15, BELT + .08), (.34, .03, .12), yellow, .006)
    cyl((-.38, -.12, BELT), (-.38, -.12, BELT + .20), .022, mat("stopred", (.84, .20, .15), 0, .4))
    cyl((.10, .30, BELT), (.10, .30, BELT + .26), .014, g.steel())
    box((.10, .29, BELT + .28), (.07, .07, .08), mat("darksteel", (.30, .33, .37), 0, .5), .01)
    box((.33, .32, BELT + .34), (.20, .13, .30), mat("cabinet", (.60, .66, .72), 0, .45), .015)
    cyl((.33, .34, BELT), (.33, .34, BELT + .22), .022, g.steel())
    box((.33, .25, BELT + .40), (.13, .01, .08), mat("lcd", (.45, .85, .95), 0, .3), .003)
    return 2.4, 5.0


# Machines standing up and down the screen: the filler on its own, the rest are the ones above
# turned a quarter, tall side to the right.
def filler_v(can, heads):
    long, y = (100 if can else 75) * M, 0
    blue = mat("lineblue", (.26, .50, .78), 0, .45)
    n = 6
    ys = [(long / 2 - 18 * M - i * (long - 36 * M) / (n - 1)) for i in range(n)]
    if heads:                                 # hang over the bottles, so they're drawn after them
        box((.05, 0, BELT + 1.16), (.16, long - 14 * M, .14), g.steel(), .02)
        for v in ys:
            cyl((0, v, BELT + .94), (0, v, BELT + 1.10), .034, g.dsteel(), .044)
        for v in ys[::2]:
            cyl((.08, v, BELT + 1.18), (.36, v, BELT + 1.18), .022, g.steel())
        return 2.8, 6.0
    box((.03, 0, .44), (.86, long, .78), blue, .03)
    box((0, 0, BELT - .05), (.90, long, .08), g.steel(), .012)
    box((0, 0, BELT - .002), (20 * M, long, .012), g.black(), 0)
    for x in (-11 * M, 11 * M):
        cyl((x, -long / 2, BELT + .09), (x, long / 2, BELT + .09), .012, g.steel())
    box((.38, 0, BELT + .72), (.07, long, 1.40), g.steel(), .015)
    cyl((.30, long / 2 - .16, BELT + 1.18), (.30, -long / 2 + .16, BELT + 1.18), .07, mat("pipefill", (.86, .58, .16), 0, .35), bev=.01)
    box((-.40, -long / 2 + .16, BELT - .20), (.03, .18, .14), mat("lcd", (.45, .85, .95), 0, .3), .006)
    return 2.8, 6.0


def ring(heads):
    """The ring filler: it looks the same from every side, so there's one picture for all ways."""
    r, n = 23 * M, 12
    amber = mat("pipefill", (.86, .58, .16), 0, .35)
    if heads:                                 # over the bottles
        cyl((0, 0, BELT + .74), (0, 0, BELT + 1.02), r + .10, g.steel(), bev=.03)
        cyl((0, 0, BELT + .80), (0, 0, BELT + .88), r + .108, amber)
        cyl((0, 0, BELT + 1.02), (0, 0, BELT + 1.22), .17, mat("press", (.72, .26, .18), 0, .4), bev=.03)
        for i in range(n):
            a = 2 * math.pi * i / n
            x, y = r * math.cos(a), r * math.sin(a)
            cyl((x, y, BELT + .54), (x, y, BELT + .75), .042, g.dsteel(), .05)
        return 2.8, 6.0
    blue = mat("lineblue", (.26, .50, .78), 0, .45)
    box((0, 0, .40), (75 * M, .96, .74), blue, .04)
    box((0, 0, BELT - .09), (75 * M, .98, .05), g.steel(), .01)
    cyl((0, 0, BELT - .06), (0, 0, BELT), r + .13, g.steel(), bev=.01)
    cyl((0, 0, BELT), (0, 0, BELT + .75), .10, g.steel())
    box((-.42, -.49, .56), (.20, .03, .16), mat("lcd", (.45, .85, .95), 0, .3), .006)
    return 2.8, 6.0


def upright(make):
    """The same thing, a quarter turn round: what faced the back faces right."""
    def turned():
        size = make()
        g.bpy.context.view_layer.update()
        for o in list(g.bpy.context.scene.objects):
            o.matrix_world = Matrix.Rotation(-math.pi / 2, 4, "Z") @ o.matrix_world
        return 2.8, size[1]
    return turned


def eye():
    """A sensor on a post, looking across the belt."""
    cyl((0, 0, 0), (0, 0, BELT + .20), .022, g.steel())
    cyl((0, 0, 0), (0, 0, .02), .06, g.black())
    box((0, .01, BELT + .25), (.13, .10, .13), mat("lineyellow", (.95, .74, .12), 0, .4), .02)
    cyl((0, -.045, BELT + .25), (0, -.055, BELT + .25), .035, mat("lens", (.90, .16, .12), 0, .25))
    return 1.4, 4.0


# What the line uses up, standing beside it (LineStock). Each is carried by whoever fetched it, too.
def carton(w, d, h, z, m, tape=True):
    box((0, 0, z + h / 2), (w, d, h), m, .012)
    if tape: box((0, 0, z + h + .001), (.06, d * 1.005, .004), mat("tape", (.86, .74, .50), 0, .5), 0)


def caps_box():
    """An open box of crowns on a low stool."""
    cardboard = mat("carton", (.62, .43, .25), 0, .8)
    box((0, 0, .20), (.46, .36, .04), g.steel(), .01)
    for x in (-.19, .19):
        for y in (-.14, .14):
            cyl((x, y, 0), (x, y, .19), .016, g.steel())
    for x, y, w, d in ((-.20, 0, .02, .32), (.20, 0, .02, .32), (0, -.15, .42, .02), (0, .15, .42, .02)):
        box((x, y, .36), (w, d, .28), cardboard, .004)
    for side in (-1, 1):
        box((side * .26, 0, .48), (.14, .30, .012), cardboard, .003, (0, side * .7, 0))
    gold = mat("crowngold", (.88, .66, .22), .8, .3)
    for i in range(40):
        x, y = -.16 + (i * .37 % 1) * .32, -.11 + (i * .61 % 1) * .22
        cyl((x, y, .43 + (i % 5) * .012), (x + .008, y, .448 + (i % 5) * .012), .032, gold, bev=.005)
    return 1.6, 2.6


def lids_box():
    """A case of lids in paper sleeves, one standing open."""
    cardboard = mat("carton", (.62, .43, .25), 0, .8)
    carton(.46, .34, .26, 0, cardboard, False)
    paper = mat("sleeve", (.93, .90, .82), 0, .7)
    for i in range(3):
        for k in range(2):
            cyl((-.14 + i * .14, -.08 + k * .16, .25), (-.14 + i * .14, -.08 + k * .16, .44 - .06 * ((i + k) % 2)), .060, paper, bev=.008)
            cyl((-.14 + i * .14, -.08 + k * .16, .44 - .06 * ((i + k) % 2)), (-.14 + i * .14, -.08 + k * .16, .452 - .06 * ((i + k) % 2)), .056, g.steel(), bev=.004)
    return 1.6, 2.6


def carton_shut():
    """What someone carries from the storage."""
    carton(.40, .30, .26, 0, mat("carton", (.62, .43, .25), 0, .8))
    return 1.2, 1.8


def label_roll():
    """One roll of labels lying flat. They stack."""
    cyl((0, 0, 0), (0, 0, .03), .20, mat("core", (.50, .36, .22), 0, .8))          # the card between two rolls
    cyl((0, 0, .03), (0, 0, .13), .19, g.white(), bev=.01)
    cyl((0, 0, .128), (0, 0, .134), .15, mat("labelblue", (.26, .50, .78), 0, .45))
    cyl((0, 0, .130), (0, 0, .138), .055, mat("core", (.50, .36, .22), 0, .8))
    return 1.2, 1.6


def spare_roller():
    """The second spindle on its post, for the next roll."""
    cyl((0, 0, 0), (0, 0, .03), .17, g.black())
    cyl((0, 0, 0), (0, 0, 1.25), .028, g.steel())
    cyl((0, .03, 1.20), (0, -.14, 1.20), .035, g.steel())
    cyl((0, -.13, 1.20), (0, -.16, 1.20), .07, mat("lineyellow", (.95, .74, .12), 0, .4))
    return 1.4, 4.0


def spare_roller_full():
    spare_roller()
    cyl((0, .0, 1.20), (0, -.12, 1.20), .19, g.white(), bev=.01)
    cyl((0, -.12, 1.20), (0, -.123, 1.20), .15, mat("labelblue", (.26, .50, .78), 0, .45))
    return 1.4, 4.0


# The filler, close up. Every tile is one head wide and they stand side by side, so what runs
# along the line runs past both edges.
def bench(kind=""):
    e = .8
    box((0, 0, BELT - .06), (e, 26 * M, .12), g.steel(), 0)
    box((0, 0, BELT - .002), (e, 18 * M, .014), g.black(), 0)
    for y in (-12 * M, 12 * M):
        cyl((-e / 2, y, BELT + .10), (e / 2, y, BELT + .10), .014, g.steel())
    box((0, -.24, BELT - .30), (e, .03, .42), g.dsteel(), 0)
    tint = {"": (.62, .65, .68), "purge": (.44, .60, .50), "fill": (.66, .55, .36), "cap": (.40, .52, .68)}[kind]
    box((0, .27, BELT + .85), (e, .03, 1.74), mat("back" + kind, tint, 0, .55), 0)
    if kind:
        pipe = {"purge": (.30, .62, .38), "fill": (.86, .58, .16), "cap": (.26, .50, .78)}[kind]
        cyl((-e / 2, .16, BELT + 1.56), (e / 2, .16, BELT + 1.56), .062, mat("pipe" + kind, pipe, 0, .35))
        cyl((-e / 2, .22, BELT + 1.36), (e / 2, .22, BELT + 1.36), .022, g.steel())
    return 1.2, 4.1


TOP = BELT + 31 / 35                      # a bottle's mouth, as tall as the game draws it


def head_purge():
    green = mat("pipepurge", (.30, .62, .38), 0, .35)
    cyl((0, .12, TOP + .28), (0, .16, TOP + .70), .018, green)
    cyl((0, 0, TOP + .16), (0, 0, TOP + .32), .052, green, bev=.01)
    g.tube([(0, 0, TOP + .30), (0, .06, TOP + .38), (0, .12, TOP + .34)], .018, green)
    cyl((0, 0, TOP + .02), (0, 0, TOP + .17), .036, g.steel(), .046)
    return 1.2, 4.1


def head_fill():
    gold = mat("pipefill", (.86, .58, .16), 0, .35)
    cyl((0, .14, TOP + .30), (0, .16, TOP + .70), .024, gold)
    cyl((0, 0, TOP + .06), (0, 0, TOP + .40), .064, g.steel(), bev=.012)
    g.tor((0, 0, TOP + .24), .064, .012, gold)
    cyl((0, 0, TOP + .0), (0, 0, TOP + .08), .046, g.black(), .060)
    cyl((0, 0, TOP + .40), (0, 0, TOP + .47), .03, gold)
    cyl((0, .02, TOP + .34), (0, .14, TOP + .34), .026, g.steel())
    return 1.2, 4.1


def head_cap():
    blue = mat("pipecap", (.26, .50, .78), 0, .45)
    cyl((0, .04, TOP + .30), (0, .04, TOP + .74), .046, g.steel())
    box((0, .04, TOP + .30), (.17, .15, .20), blue, .02)
    cyl((0, 0, TOP + .04), (0, 0, TOP + .22), .056, g.dsteel(), .066, bev=.008)
    cyl((0, 0, TOP + .0), (0, 0, TOP + .045), .050, mat("lineyellow", (.95, .74, .12), 0, .4))
    return 1.2, 4.1


def head_seam():
    blue = mat("pipecap", (.26, .50, .78), 0, .45)
    cyl((0, .04, TOP + .30), (0, .04, TOP + .74), .046, g.steel())
    box((0, .04, TOP + .28), (.18, .15, .16), blue, .02)
    cyl((0, 0, TOP + .02), (0, 0, TOP + .10), .070, g.steel(), bev=.008)
    for x in (-.075, .075):
        cyl((x, -.02, TOP + .0), (x, -.02, TOP + .20), .022, g.dsteel(), bev=.004)
    return 1.2, 4.1


def close_up(todo):
    pics = {f"bench{'_' + k if k else ''}": (lambda k=k: bench(k)) for k in ("", "purge", "fill", "cap")}
    pics |= {f.__name__: f for f in (head_purge, head_fill, head_cap, head_seam)}
    pxm, g.PXM = g.PXM, g.PXM * BIG
    for n, f in pics.items():
        if todo and n not in todo:
            continue
        g.render(n, OUT, f)
        im = Image.open(OUT / f"{n}.png")
        cx, cy, k = im.width / 2, im.height / 2, 2 * BIG
        im.crop((round(cx - 6 * k), round(cy - 106 * k), round(cx + 6 * k), round(cy - 8 * k))).save(OUT / f"{n}.png")
    g.PXM = pxm


if __name__ == "__main__":
    todo = sys.argv[1:]
    belts(todo)
    if not todo or "leg" in todo:
        g.render("leg", OUT, leg)
        im = Image.open(OUT / "leg.png")
        cx, cy = im.width // 2, im.height // 2
        im.crop((cx - 6, cy - round(1.8 * g.UPM), cx + 6, cy + 4)).save(OUT / "leg.png")
    if not todo or "unload" in todo:
        g.render("unload", OUT, unload)
        st.feather(OUT / "unload.png")
    standing = {f"{k}_v": upright(f) for k, f in {"unload": unload, "packer": packer, "packer_3": packer_3, "labeler_0": labeler_0, "labeler_1": labeler_1, "labeler_2": labeler_2,
                                                  "labeler_3": labeler_3, "labeler_4": labeler_4, "labeler_5": labeler_5, "labeler_6": labeler_6}.items()}
    for k, can in (("bot", False), ("can", True)):
        standing[f"filler_v_{k}"] = lambda can=can: filler_v(can, False)
        standing[f"filler_v_{k}_heads"] = lambda can=can: filler_v(can, True)
    standing |= {"ring": lambda: ring(False), "ring_heads": lambda: ring(True)}
    for n, f in (standing | {"table": table, "table_big": table_big, "twist": twist, "drum": drum, "grip": grip, "grip_rinse": grip_rinse, "switchback": switchback,
                 "spiral": spiral, "vacuum": vacuum,
                 "labeler_1": labeler_1, "labeler_2": labeler_2, "labeler_3": labeler_3, "labeler_4": labeler_4, "labeler_5": labeler_5, "labeler_6": labeler_6, "packer_3": packer_3, "eye": eye,
                 "caps_box": caps_box, "lids_box": lids_box, "carton": carton_shut, "label_roll": label_roll, "spare_roller": spare_roller, "spare_roller_full": spare_roller_full}).items():
        if not todo or n in todo:
            g.render(n, OUT, f)
            st.feather(OUT / f"{n}.png")
    close_up(todo)
