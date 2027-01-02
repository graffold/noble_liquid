# build_outdoor_tanks.py - the big tanks that stand on the roof (scripts/brewing/roof_tank.gd).
#
#   python tools/blender/build_outdoor_tanks.py [name ...]      (needs: pip install bpy pillow)
#
# Same view, scale and lights as build_cellar_gear.py, into assets/tanks/outdoor/:
#   roof_<fv|bbt>_<low|mid|tall>  the cylinder as you see it outside, on its steel deck
#   hang_<fv|bbt>                 the bottom that comes through the ceiling, seen from inside
#   hang_shadow                   its soft shadow on the floor under it
#   deck, cap                     one square of steel deck, and the lid on an empty port
# An FV is white and insulated with a ladder and cooling pipes. A bright tank is polished
# steel with a blue band. Both have round (half circle) tops. All are DIA metres across. The
# middle of a roof picture is the middle of the tank on its deck; the middle of a hang picture
# is the middle of the collar in the ceiling, seen from the FVs' lower camera (30 degrees: from
# further overhead the collar would hide the cone).
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g
from PIL import Image, ImageDraw, ImageFilter

OUT = g.ROOT / "assets/tanks/outdoor"
DIA = 3.4
R = DIA / 2
HEIGHTS = {"low": 5.2, "mid": 7.6, "tall": 10.2}
FV_OUT, BBT_OUT = -3.0, -1.35 # the bottom outlet, below the ceiling
LOOK = math.radians(30)


def clad(): return g.mat("clad", (.90, .91, .90), 0, .42)
def seam(): return g.mat("seam", (.72, .75, .77), .2, .45)
def hull(): return g.mat("hull", (.76, .78, .80), 1, .30)
def at(deg, r, z): return (r * math.cos(math.radians(deg)), r * math.sin(math.radians(deg)), z)


def dome(z, r, m, rise):
    g.sph((0, 0, z), r, m, (1, 1, rise))


def ladder(deg, z0, z1):
    s = g.yellow()
    side = math.radians(deg + 90)
    for k in (-.20, .20):
        ox, oy = k * math.cos(side), k * math.sin(side)
        a, b = at(deg, R + .16, z0), at(deg, R + .16, z1 + .95)
        g.cyl((a[0] + ox, a[1] + oy, a[2]), (b[0] + ox, b[1] + oy, b[2]), .026, s)
    z = z0 + .3
    while z < z1:
        a = at(deg, R + .16, z)
        g.cyl((a[0] - .2 * math.cos(side), a[1] - .2 * math.sin(side), z), (a[0] + .2 * math.cos(side), a[1] + .2 * math.sin(side), z), .016, s)
        z += .30


def rail(z, r):
    s = g.yellow()
    for dz in (.5, 1.0):
        g.tor((0, 0, z + dz), r, .022, s)
    for k in range(10):
        a = at(k * 36 + 10, r, z)
        g.cyl(a, (a[0], a[1], z + 1.0), .020, s)


def roof(kind, h):
    fv = kind == "fv"
    m, s = (clad(), seam()) if fv else (hull(), g.dsteel())
    # collar on the deck
    g.cyl((0, 0, 0), (0, 0, .10), R + .22, g.dsteel(), bev=.02)
    g.cyl((0, 0, .08), (0, 0, .24), R + .10, g.rubber(), R + .02)
    top = h - .75
    g.cyl((0, 0, .1), (0, 0, top), R, m)
    dome(top, R, m, .46)
    if fv:
        z = 1.3
        while z < top - .2:
            g.tor((0, 0, z), R, .018, s)
            z += 1.2
        for k in range(8):
            a = at(k * 45 + 12, R + .004, .24)
            g.cyl(a, (a[0], a[1], top), .012, s)
        # cooling in and out, and the blow-off down the side
        for deg, c in ((-118, g.blue()), (-112, g.wine())):
            a = at(deg, R + .10, .1)
            g.cyl(a, (a[0], a[1], top - .5), .050, g.steel())
            b = at(deg, R + .10, .7)
            g.cyl(b, (b[0], b[1], .95), .058, c)
            e = at(deg, R - .02, top - .5)
            g.cyl((a[0], a[1], top - .5), e, .050, g.steel())
        g.tube([(0, 0, top + .74), (0, 0, top + 1.0), (.5, -.3, top + 1.05), (1.2, -.75, top + .8), at(-35, R + .1, top - .1), at(-35, R + .1, .1)], .060, g.steel())
    else:
        g.cyl((0, 0, top * .62), (0, 0, top * .62 + .42), R + .012, g.blue())
        for z in (1.0, top * .62 - .02, top * .62 + .44, top - .05):
            g.tor((0, 0, z), R, .022, s)
        # sight glass and the CO2 line
        a = at(-72, R + .09, .5)
        g.cyl(a, (a[0], a[1], top * .58), .030, g.mat("sight", (.93, .66, .20), 0, .15))
        for z in (.5, top * .58):
            g.cyl((a[0], a[1], z), at(-72, R - .03, z), .035, g.steel())
        g.tube([(0, 0, top + .74), (0, 0, top + .98), (-.6, -.3, top + .98), at(-145, R + .08, top), at(-145, R + .08, .1)], .040, g.copper())
    # top: manway, relief valve, rail
    g.cyl((.45, .35, top + .55), (.45, .35, top + .86), .30, g.dsteel(), bev=.02)
    g.cyl((.45, .35, top + .86), (.45, .35, top + .90), .34, g.steel(), bev=.01)
    g.cyl((-.45, .25, top + .6), (-.45, .25, top + 1.05), .05, g.steel())
    g.sph((-.45, .25, top + 1.08), .09, g.wine())
    rail(top, R - .04)
    ladder(-60 if fv else -40, .1, top)
    return DIA + 2.6, 2 * (h * g.UPM + 300) / g.PXM


def hang(kind):
    fv = kind == "fv"
    m = hull()
    z, low = 0, FV_OUT if fv else BBT_OUT
    g.cyl((0, 0, z), (0, 0, z + 3.4), R, clad() if fv else m)          # goes on up through the roof
    g.tor((0, 0, z + .03), R + .05, .10, g.dsteel())
    for k in range(12):
        a = at(k * 30 + 15, R + .10, z + .06)
        g.cyl(a, (a[0], a[1], z + .16), .035, g.steel())
    if fv:
        g.cyl((0, 0, low + .22), (0, 0, z), .20, m, R)
        for t in (.30, .52, .74):                                       # cooling jacket on the cone
            g.tor((0, 0, low + .22 + (z - low - .22) * t), .20 + (R - .20) * t + .012, .045, g.mat("jacket", (.60, .66, .71), 1, .34))
        # racking arm
        g.cyl(at(-62, .62, low + 1.2), at(-62, 1.02, low + 1.1), .055, g.steel())
        g.cyl(at(-62, 1.02, low + 1.1), at(-62, 1.08, low + 1.08), .10, g.dsteel())
        # probe and manway
        g.cyl(at(-112, .98, low + 1.95), at(-112, 1.26, low + 1.82), .24, g.steel(), bev=.02)
        g.cyl(at(-112, 1.26, low + 1.82), at(-112, 1.31, low + 1.80), .05, g.wine())
    else:
        g.sph((0, 0, z), R, m, (1, 1, .42))
        g.tor((0, 0, z - .30), R * .905, .030, g.dsteel())
        g.cyl((0, 0, low + .14), (0, 0, z - .5), .11, g.steel())
        g.cyl((-.70, -.95, z - .80), (-.70, -.95, z - .30), .05, g.copper())      # carbonation stone
        g.cyl((-.70, -.95, z - .84), (-.70, -.95, z - .78), .09, g.blue())
    # the CIP pipe comes down the left side to where you can reach it
    x, y, end = -R + .16, -.35, -2.28
    g.cyl((x, y, end), (x, y, z - .05), .055, g.steel())
    g.cyl((x, y, end + .16), (x, y, end + .30), .10, g.blue())
    g.box((x - .17, y, end + .23), (.22, .05, .035), g.blue(), .01)
    g.cyl((x, y, end), (x, y, end + .04), .09, g.dsteel())
    # outlet: clamp, butterfly valve and its handle
    g.cyl((0, 0, low + .02), (0, 0, low + .24), .12, g.steel())
    g.cyl((0, 0, low + .08), (0, 0, low + .15), .19, g.dsteel())
    g.box((.24, -.05, low + .12), (.32, .05, .035), g.wine(), .01)
    g.cyl((0, 0, low), (0, 0, low + .03), .17, g.steel())
    return DIA + .7, 7.2


def deck():
    """One 100 px outside square of grating on steel beams."""
    s = g.mat("grate", (.56, .59, .62), .7, .5)
    w = 100 / 54.7
    g.box((0, 0, .06), (w, w, .04), g.mat("under", (.24, .26, .29), .3, .6), 0)
    for k in range(14):
        x = -w / 2 + (k + .5) * w / 14
        g.box((x, 0, .10), (.045, w, .05), s, .004)
    for k in (-1, 1):
        g.box((0, k * (w / 2 - .05), .10), (w, .10, .09), g.dsteel(), .01)
        g.box((k * (w / 2 - .05), 0, .10), (.10, w, .09), g.dsteel(), .01)
    return w, w + .12


def cap():
    g.cyl((0, 0, 0), (0, 0, .14), 1.02, g.dsteel(), bev=.02)
    g.cyl((0, 0, .14), (0, 0, .24), .92, g.steel(), .86)
    for k in range(10):
        a = at(k * 36, .97, .13)
        g.cyl(a, (a[0], a[1], .18), .035, g.steel())
    g.tube([(-.22, 0, .22), (-.20, 0, .42), (.20, 0, .42), (.22, 0, .22)], .03, g.yellow())
    return 2.9, 2.6


def fade_up(name):
    """The cylinder melts away above the ceiling."""
    p = OUT / f"{name}.png"
    im = Image.open(p)
    px = im.load()
    for x in range(im.width):
        u = min(abs(x - im.width / 2) / (R * g.PXM), 1)
        rim = im.height / 2 + math.sqrt(1 - u * u) * R * g.PXM * math.sin(LOOK)      # the collar's front edge
        for y in range(im.height):
            up = (rim - y) / (g.PXM * math.cos(LOOK))                                # metres above it
            k = max(0, min(1, (1.9 - up) / 1.5))
            r, gg, b, a = px[x, y]
            px[x, y] = (r, gg, b, int(a * k * k * (3 - 2 * k)))
    im.save(p)


def soft_shadow():
    w = round((DIA + 1.6) * g.PXM)
    im = Image.new("L", (w, w), 0)
    k = R * .78 * g.PXM
    ImageDraw.Draw(im).ellipse((w / 2 - k, w / 2 - k, w / 2 + k, w / 2 + k), fill=105)
    im = im.filter(ImageFilter.GaussianBlur(.34 * g.PXM))
    out = Image.new("RGBA", (w, w), (20, 24, 30, 0))
    out.putalpha(im)
    out.save(OUT / "hang_shadow.png")


NAMES = ["roof_%s_%s" % (k, h) for k in ("fv", "bbt") for h in HEIGHTS] + ["hang_fv", "hang_bbt", "deck", "cap", "hang_shadow"]
if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for name in sys.argv[1:] or NAMES:
        part = name.split("_")
        if name == "hang_shadow":
            soft_shadow()
        elif part[0] == "roof":
            g.render(name, OUT, lambda: roof(part[1], HEIGHTS[part[2]]))
            g.soften_right(OUT / f"{name}.png")
        elif part[0] == "hang":
            view = g.ELEV, g.STR
            g.ELEV, g.STR = LOOK, 1
            g.render(name, OUT, lambda: hang(part[1]), shadow=False)
            g.ELEV, g.STR = view
            fade_up(name)
        else:
            g.render(name, OUT, {"deck": deck, "cap": cap}[name], shadow=name != "deck")
