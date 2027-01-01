# build_pack_cell.py - the small parts players build a packing table from, seen from straight above.
#
#   python tools/blender/build_pack_cell.py [name ...]        (needs: pip install bpy pillow)
#
# One square of the table is 1 unit here and 128 px in the picture. PackCellMenu draws them.
# Writes to assets/brewery/pack_cell/:
#   floor plate belt      the open frame, a smooth plate, the belt they arrive on
#   rod_up rod_down       stop rod
#   push_body push_arm push_bar       the pusher's air cylinder, its arm, and one square of its bar (shoves up)
#   divider blade         lane divider, and its swinging blade (points right)
#   beam counter box      light beam (post either side of the square), counter, control box
#   carrier               six pack carrier, 3 x 2 squares
#   bottle can            what's packed
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g
from build_cellar_gear import box, cyl, mat

OUT = g.ROOT / "assets/brewery/pack_cell"
OUT.mkdir(parents=True, exist_ok=True)
g.PXM, g.UPM, g.ELEV, g.STR = 128, 128, math.pi / 2, 1


def yellow(): return mat("lineyellow", (.95, .74, .12), 0, .4)
def blue(): return mat("lineblue", (.26, .50, .78), 0, .45)
def red(): return mat("stopred", (.84, .20, .15), 0, .4)
def satin(): return mat("satin", (.74, .77, .80), 0, .4)
def dark(): return mat("darksteel", (.30, .33, .37), 0, .5)


def floor():
    box((0, 0, .02), (1, 1, .04), mat("under", (.17, .20, .24), 0, .8), 0)
    for a in (-.5, .5):
        box((a, 0, .16), (.08, 1, .10), dark(), 0)
        box((0, a, .16), (1, .08, .10), dark(), 0)
    return 1, 1


def plate():
    box((0, 0, -.5), (1, 1, .9), dark(), 0)
    box((0, 0, .0), (.975, .975, .08), satin(), .012)
    for x in (-.42, .42):
        for y in (-.42, .42):
            cyl((x, y, .04), (x, y, .052), .028, dark())
    return 1, 1


def belt():
    box((0, 0, .02), (1, 1, .04), g.black(), 0)
    for y in (-.44, .44):
        cyl((-.5, y, .12), (.5, y, .12), .045, g.steel())
    for x in (-.3, .1):
        for s in (-1, 1):
            box((x, s * .12, .046), (.36, .07, .012), yellow(), 0, (0, 0, -s * math.radians(42)))
    return 1, 1


def rod(up):
    cyl((0, .0, 0), (0, .0, .03), .17, dark())
    if up:
        cyl((0, 0, 0), (0, 0, .75), .10, g.steel())
        cyl((0, 0, .72), (0, 0, .86), .14, red(), bev=.03)
        box((0, 0, .60), (.12, .86, .12), red(), .03)
    else:
        cyl((0, 0, .02), (0, 0, .045), .12, mat("redflat", (.55, .22, .19), 0, .6))
        cyl((0, 0, .04), (0, 0, .055), .05, dark())
    return 1, 1


def push_body():
    box((0, -.12, .16), (.46, .66, .26), blue(), .04)
    box((0, .24, .16), (.54, .10, .32), g.steel(), .02)
    box((0, -.44, .16), (.54, .08, .32), g.steel(), .02)
    for x in (-.15, .15):
        cyl((x, -.32, .30), (x, -.32, .37), .045, yellow())
    return 1, 1


def push_arm():
    cyl((0, -.5, .2), (0, .5, .2), .06, g.steel())
    return .3, 1


def push_bar():
    box((0, 0, .22), (1, .13, .34), g.steel(), 0)
    box((0, .075, .22), (1, .05, .30), yellow(), 0)
    return 1, .3


def divider():
    plate()
    box((-.2, .40, .16), (.55, .08, .24), g.steel(), .015)
    box((-.2, -.40, .16), (.55, .08, .24), g.steel(), .015)
    return 1, 1


def blade():
    box((.05, 0, .22), (.72, .07, .26), yellow(), .02)
    cyl((-.30, 0, .04), (-.30, 0, .42), .09, dark(), bev=.015)
    return 1, 1


def beam():
    for y, c in ((.41, dark()), (-.41, dark())):
        box((0, y, .24), (.24, .15, .40), c, .025)
        cyl((0, y * .84, .26), (0, y * .76, .26), .05, red())
    cyl((0, .43, .43), (0, .43, .47), .04, mat("led", (.35, .95, .45), 0, .3))
    return 1, 1


def counter():
    box((0, .38, .26), (.62, .24, .40), yellow(), .03)
    box((0, .38, .465), (.46, .17, .012), mat("screen", (.08, .14, .11), 0, .4), 0)
    return 1, 1


def ctl():
    box((0, 0, .24), (.80, .80, .46), mat("cabinet", (.60, .66, .72), 0, .45), .04)
    box((0, .14, .475), (.56, .30, .014), mat("lcd", (.45, .85, .95), 0, .3), .004)
    for x, c in ((-.20, (.35, .85, .42)), (0, (.95, .74, .12)), (.20, (.84, .20, .15))):
        cyl((x, -.20, .46), (x, -.20, .52), .065, mat(f"btn{x}", c, 0, .35), bev=.015)
    return 1, 1


def carrier():
    kraft, inside = mat("kraft", (.80, .60, .38), 0, .75), mat("kraftin", (.50, .35, .21), 0, .85)
    box((0, 0, .02), (2.94, 1.94, .04), inside, 0)
    for y in (-.95, 0, .95):
        box((0, y, .22), (2.96, .07, .40), kraft, .012)
    for x in (-1.45, -.5, .5, 1.45):
        box((x, 0, .20), (.06, 1.94, .36), kraft, .012)
    box((0, 0, .44), (1.0, .10, .10), kraft, .02)
    return 3, 2


def bottle():
    glass = mat("amber", (.34, .16, .05), 0, .15)
    cyl((0, 0, 0), (0, 0, .60), .37, glass, bev=.05)
    cyl((0, 0, .60), (0, 0, .85), .36, glass, .15)
    cyl((0, 0, .85), (0, 0, 1.15), .14, glass)
    cyl((0, 0, 1.12), (0, 0, 1.20), .18, mat("crown", (.86, .68, .24), .2, .35), bev=.03)
    return 1, 1


def can():
    cyl((0, 0, 0), (0, 0, .85), .39, blue(), bev=.05)
    cyl((0, 0, .84), (0, 0, .90), .35, g.steel(), bev=.012)
    cyl((0, 0, .895), (0, 0, .902), .29, satin())
    cyl((0, -.13, .90), (0, -.13, .906), .115, g.dsteel())
    g.tor((0, .08, .915), .075, .022, g.steel())
    box((0, -.01, .915), (.10, .08, .02), g.steel(), .006)
    return 1, 1


if __name__ == "__main__":
    pics = {f.__name__: f for f in (floor, plate, belt, push_body, push_arm, push_bar, divider, blade, beam, counter, carrier, bottle, can)}
    pics |= {"box": ctl, "rod_up": lambda: rod(True), "rod_down": lambda: rod(False)}
    for n, f in pics.items():
        if not sys.argv[1:] or n in sys.argv[1:]:
            g.render(n, OUT, f)
