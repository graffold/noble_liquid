# build_distillery.py - the legal distillery (scripts/distillery/): the lot in the yard before it's
# built, the bench and the order board inside, the spirit tanks, and the bottle your label goes on.
#
#   python tools/blender/build_distillery.py [name ...]        (needs: pip install bpy pillow)
#
# Same view, scale, light and helpers as build_cellar_gear.py and build_stills.py: drawn at half size, the
# picture's centre is the spot on the ground. Writes assets/distillery/<name>.png. The building itself
# is ExteriorBuilder._distillery(), like the malt house.
import math
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g
import build_stills as st
from build_cellar_gear import box, cyl, mat, sph, tor, tube

OUT = g.ROOT / "assets/distillery"
wood = lambda: mat("wood", (.68, .50, .32), 0, .7)
dwood = lambda: mat("dwood", (.44, .29, .17), 0, .7)
paper = lambda: mat("paper", (.95, .92, .84), 0, .7)
copper = st.copper
cork = lambda: mat("cork", (.78, .60, .40), 0, .8)
W, D = 400 / 54.7, 260 / 54.7             # the lot, metres


def bottle(x, y, z=0, k=1.0, fill=(.80, .46, .16)):
    """A square-shouldered 750 ml bottle. k = 1 is .3 m tall."""
    m = mat("spirit%.2f%.2f" % fill[:2], fill, 0, .12)
    st.lathe([(.040 * k, 0), (.044 * k, .01 * k), (.044 * k, .175 * k), (.034 * k, .20 * k), (.016 * k, .215 * k)], m, (x, y, z))
    cyl((x, y, z + .21 * k), (x, y, z + .27 * k), .015 * k, g.mat("bglass", (.86, .92, .92), 0, .1))
    cyl((x, y, z + .265 * k), (x, y, z + .30 * k), .017 * k, cork())


def stakes():
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (W / 2 - .15), sy * (D / 2 - .15)
            cyl((x, y, 0), (x, y, .75), .045, wood(), .04)
            box((x, y, .66), (.12, .12, .1), mat("tape", (.92, .36, .16), 0, .6))
    tw = mat("twine", (.93, .88, .72), 0, .9)
    for sy in (-1, 1):
        y = sy * (D / 2 - .15)
        tube([(-W / 2 + .15, y, .6), (0, y, .52), (W / 2 - .15, y, .6)], .014, tw)
    for sx in (-1, 1):
        x = sx * (W / 2 - .15)
        tube([(x, -D / 2 + .15, .6), (x, 0, .54), (x, D / 2 - .15, .6)], .014, tw)


def lot_empty():
    stakes()
    # a board with a little copper still on it
    for x in (-.75, .75):
        cyl((x, .3, 0), (x, .3, 1.75), .06, dwood())
    box((0, .28, 1.25), (1.9, .08, 1.0), wood(), .02)
    box((0, .235, 1.25), (1.7, .02, .82), paper(), .01)
    f = .2
    sph((-.30, f, 1.10), .20, copper(), (1, .25, .85))
    sph((-.30, f, 1.34), .11, copper(), (1, .3, .9))
    tube([(-.30, f, 1.42), (-.18, f, 1.55), (.12, f, 1.50), (.30, f, 1.25)], .035, copper())
    cyl((.30, f + .02, .95), (.30, f + .02, 1.25), .09, g.steel())
    for x, y, s in ((-2.6, .9, .13), (2.4, -1.2, .17), (2.0, 1.2, .1), (-2.0, -1.3, .12)):
        sph((x, y, 0), s, mat("rock", (.52, .51, .48), 0, .9), (1.2, 1, .6))
    return W + 1.2, D + 2.4


def lot_building():
    """Footings, a floor and the first frames going up."""
    rnd = random.Random(4)
    box((0, 0, .04), (W - .5, D - .5, .08), mat("slab", (.72, .71, .68), 0, .85), .02)
    y1 = D / 2 - .4
    for i in range(8):
        x = -W / 2 + .5 + i * (W - 1) / 7
        box((x, y1, 1.2), (.1, .1, 2.3), wood(), .008)
    for z in (.14, 2.3):
        box((0, y1, z), (W - .9, .13, .1), wood(), .008)
    for i in range(5):
        y = -D / 2 + .7 + i * (D - 1.2) / 5
        box((-W / 2 + .5, y, 1.2), (.1, .1, 2.3), wood(), .008)
    for z in (.14, 2.3):
        box((-W / 2 + .5, 0, z), (.13, D - .9, .1), wood(), .008)
    for i in range(9):                    # a stack of timber
        box((1.3 + rnd.uniform(-.04, .04), -.6 + (i % 3) * .16, .14 + (i // 3) * .1), (2.3, .13, .08), wood(), .006)
    for i in range(12):                   # and bricks
        box((-1.6 + (i % 4) * .24, -.9 + (i // 8) * .14, .15 + (i // 4 % 2) * .11), (.22, .12, .09), mat("brick", (.66, .31, .22), 0, .85), .006)
    tube([(.2, y1 - .5, .08), (.2, y1 - .06, 2.5)], .03, dwood())
    tube([(.6, y1 - .5, .08), (.6, y1 - .06, 2.5)], .03, dwood())
    for i in range(7):
        t = (i + .7) / 7.6
        box((.4, y1 - .5 + t * .44, .08 + t * 2.42), (.4, .04, .05), dwood(), .004)
    return W + 1.2, D + 3.4


def bench():
    """The bottling bench: a filler on the left, bottles, a roll of labels, a full box."""
    for x in (-1.25, 1.25):
        for y in (-.36, .36):
            box((x, y, .42), (.1, .1, .84), dwood(), .01)
    box((0, 0, .87), (2.8, .92, .08), wood(), .015)
    box((0, 0, .22), (2.6, .8, .05), wood(), .01)
    z = .91
    # filler: a steel tank on legs with three copper spouts
    cyl((-.9, .12, z + .48), (-.9, .12, z + .95), .24, g.steel(), bev=.02)
    tor((-.9, .12, z + .9), .24, .014, g.dsteel())
    for a in (.6, 2.6, 4.7):
        cyl((-.9 + math.cos(a) * .2, .12 + math.sin(a) * .2, z), (-.9 + math.cos(a) * .2, .12 + math.sin(a) * .2, z + .5), .016, g.dsteel())
    for i in range(3):
        x = -1.04 + i * .14
        tube([(x, -.06, z + .56), (x, -.2, z + .54), (x, -.2, z + .40)], .014, copper())
        bottle(x, -.2, z, 1.15)
    for i in range(7):
        bottle(-.42 + (i % 4) * .13 + (i // 4) * .06, .12 - (i // 4) * .15, z, 1.15, (.80, .46, .16) if i % 3 else (.88, .91, .90))
    # the labeler: a roll on a stand
    cyl((.42, .02, z), (.42, .02, z + .05), .15, g.black())
    cyl((.42, .02, z + .05), (.42, .02, z + .24), .11, paper())
    cyl((.42, .02, z + .05), (.42, .02, z + .28), .03, g.dsteel())
    box((.42, -.22, z + .01), (.22, .16, .01), mat("lab", (.18, .32, .42), 0, .6), .002)
    # a box ready to go
    cb = mat("card", (.76, .58, .38), 0, .85)
    for sx in (-1, 1):
        box((.98 + sx * .24, .02, z + .13), (.02, .46, .26), cb, .003)
    for sy in (-1, 1):
        box((.98, .02 + sy * .22, z + .13), (.5, .02, .26), cb, .003)
    for i in range(6):
        bottle(.84 + (i % 3) * .14, -.07 + (i // 3) * .18, z, 1.05)
    for i in range(4):                    # empties underneath
        box((-.9 + i * .58, 0, .37), (.5, .5, .25), cb, .01)
    return 3.6, 3.4


def board():
    """The order board: a desk with a ledger, and the places you sell to pinned up behind it."""
    for x in (-.8, .8):
        box((x, 0, .38), (.08, .5, .76), dwood(), .01)
    box((0, 0, .79), (1.9, .62, .06), wood(), .012)
    box((-.2, -.06, .835), (.46, .32, .03), mat("ledger", (.36, .13, .12), 0, .6), .006)
    box((-.2, -.06, .855), (.42, .29, .015), paper(), .003)
    cyl((.45, -.05, .82), (.45, -.05, .93), .05, copper())
    bottle(.7, .08, .82, 1.15)
    for x in (-.95, .95):
        box((x, .42, .95), (.09, .07, 1.9), dwood(), .01)
    box((0, .42, 1.45), (1.95, .05, .95), mat("corkb", (.72, .55, .36), 0, .9), .01)
    box((0, .40, 1.93), (2.0, .08, .07), dwood(), .01)
    box((0, .40, .97), (2.0, .08, .07), dwood(), .01)
    rnd = random.Random(8)
    cols = [paper(), mat("noteb", (.62, .78, .86), 0, .8), mat("notey", (.95, .82, .45), 0, .8)]
    for i in range(10):
        x, zz = -.76 + (i % 5) * .38, 1.68 - (i // 5) * .42
        box((x + rnd.uniform(-.03, .03), .385, zz), (.26, .012, .30), cols[i % 3], .002, (0, rnd.uniform(-.09, .09), 0))
        sph((x, .37, zz + .12), .02, mat("pin", (.8, .18, .14), 0, .4))
    return 3.0, 3.6


def tanks():
    """Where the spirit waits: three steel tanks on legs, joined with copper."""
    for i in range(3):
        x = -1.05 + i * 1.05
        for a in (.8, 2.3, 3.9, 5.5):
            cyl((x + math.cos(a) * .3, math.sin(a) * .3, 0), (x + math.cos(a) * .3, math.sin(a) * .3, .35), .025, g.dsteel())
        st.lathe([(.08, .22), (.42, .38), (.42, 1.45), (.3, 1.58), (.08, 1.63)], g.steel(), (x, 0, 0))
        for z in (.55, 1.3):
            tor((x, 0, z), .422, .012, g.dsteel())
        cyl((x, 0, 1.62), (x, 0, 1.7), .09, g.dsteel())
        cyl((x + .15, -.42, .6), (x + .15, -.42, 1.25), .018, mat("sight", (.80, .46, .16), 0, .15))
        tube([(x, -.02, .24), (x, -.3, .16), (x, -.46, .2)], .025, copper())
        cyl((x - .03, -.46, .2), (x + .03, -.46, .2), .04, g.dsteel())
    tube([(-1.05, 0, 1.7), (-1.05, 0, 1.85), (0, 0, 1.88), (1.05, 0, 1.85), (1.05, 0, 1.7)], .03, copper())
    return 4.0, 3.6


def shot_bottle():
    """Big, for the label screen. The label itself is drawn by the game (DistilleryMenu.BottlePic)."""
    bottle(0, -.84, 0, 9.0, (.74, .40, .13))
    return 1.1, 2.0


NAMES = {"lot_empty": lot_empty, "lot_building": lot_building, "bench": bench, "board": board, "tanks": tanks, "bottle": shot_bottle}

if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for n in sys.argv[1:] or NAMES:
        g.render(n, OUT, NAMES[n])
        if n == "bottle":                 # just the bottle: no floor under it
            from PIL import Image
            im = Image.open(OUT / "bottle.png")
            im.crop(im.getbbox()).save(OUT / "bottle.png")
        else:
            st.feather(OUT / f"{n}.png")
