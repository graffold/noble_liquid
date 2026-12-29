# build_stills.py - the moonshine stills in the forest valley (moonshine_still.gd).
#
#   python tools/blender/build_stills.py [name ...]        (needs: pip install bpy pillow)
#
# Same view, scale, light and helpers as build_cellar_gear.py: drawn at half size, the picture's
# centre is the spot on the ground. Writes assets/forest/stills/<name>.png, and <name>_lit.png with the
# fire going: pot_50, pot_100, pot_200, alembic_25, alembic_50, column_50, column_100, column_200 (each also with
# "_thump": a thumper barrel in the line; the column has none), plus "broken", the old still as it's
# found, "fermenter", the barrel the wash sits in, and "stump", the drop-off by the road
# ("stump_jars" with jars in it, "stump_cash" with the money tin).
import math
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g
from PIL import Image, ImageChops
from build_cellar_gear import box, cyl, mat, sph, tor, tube

OUT = g.ROOT / "assets/forest/stills"
copper = lambda: mat("cu", (.86, .47, .27), 1, .30)
dcopper = lambda: mat("dcu", (.62, .32, .18), 1, .38)
verd = lambda: mat("verd", (.36, .55, .45), .2, .75)
oak = lambda: mat("oak", (.60, .40, .22), 0, .7)
doak = lambda: mat("doak", (.46, .29, .15), 0, .75)
iron = lambda: mat("iron", (.20, .20, .22), .8, .5)
glass = lambda: mat("glass", (.82, .90, .92), 0, .12)
soot = lambda: mat("soot", (.05, .04, .04), 0, .9)


def glow(n, col, power):
    m = mat(n, col)
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Emission Color"].default_value = (*[c ** 2.2 for c in col], 1)
    b.inputs["Emission Strength"].default_value = power
    return m


def lathe(prof, m, at=(0, 0, 0)):
    """A turned shape from (radius, height) steps."""
    x, y, z = at
    for (r1, h1), (r2, h2) in zip(prof, prof[1:]):
        cyl((x, y, z + h1), (x, y, z + h2), r1, m, r2)


def furnace(r, h, lit, seed=2):
    """A ring of field stones with a firebox mouth toward the player."""
    rnd = random.Random(seed)
    cyl((0, 0, 0), (0, 0, h), r * .96, soot())
    rows = max(2, round(h / .13))
    for row in range(rows):
        n = round(2 * math.pi * r / .2)
        for i in range(n):
            a = 2 * math.pi * (i + (row % 2) * .5) / n
            if abs((a - 1.5 * math.pi + math.pi) % (2 * math.pi) - math.pi) < .22 / r and row < rows - 1:
                continue
            k = rnd.uniform(.36, .54)
            sph((math.cos(a) * r, math.sin(a) * r, (row + .5) * h / rows), .1, mat("stone%d" % int(k * 20), (k, k * .97, k * .92), 0, .85),
                (rnd.uniform(.95, 1.15), rnd.uniform(.95, 1.15), h / rows / .19))
    for i in range(3):
        cyl((-.16 + i * .14, -r - .2, .05), (-.1 + i * .1, -r * .5, .06), .042, doak() if i % 2 else oak())
    if lit:
        for i in range(8):
            x = rnd.uniform(-.14, .14)
            cyl((x, -r * .97, .04), (x * .7, -r * .97, rnd.uniform(.14, h * .8)), .045, glow("flame%d" % (i % 2), [(1, .45, .08), (1, .75, .2)][i % 2], 5), .004)


def barrel(x, y, r, h, m=None, z=0):
    n = 9
    prof = [(r * (.86 + .14 * math.sin(math.pi * i / n)), h * i / n) for i in range(n + 1)]
    lathe(prof, m or oak(), (x, y, z))
    for t in (.1, .3, .7, .9):
        tor((x, y, z + h * t), r * (.86 + .14 * math.sin(math.pi * t)) + .004, .013, iron())


def worm(x, y, r, h):
    """The worm tub: a barrel of cold water with the copper coil going round in it, and a jar under the spout."""
    barrel(x, y, r, h)
    cyl((x, y, h - .02), (x, y, h + .004), r * .82, mat("water", (.20, .42, .50), 0, .08))
    for i in range(2):
        tor((x, y, h + .01 + i * .05), r * (.6 - i * .02), .022, copper())
    tube([(x + r * .8, y - r * .5, .32), (x + r * 1.2, y - r * .75, .31), (x + r * 1.28, y - r * .8, .26)], .018, copper())
    jx, jy = x + r * 1.28, y - r * .8
    cyl((jx, jy, 0), (jx, jy, .17), .058, glass(), bev=.012)
    cyl((jx, jy, .17), (jx, jy, .20), .044, mat("tin", (.75, .75, .72), 1, .4))


def thumper(x, y, r, h):
    barrel(x, y, r, h, doak())
    cyl((x, y, h - .01), (x, y, h + .02), r * .8, oak())


def line(top, end, thump, r=.03):
    """The lyne arm: from the head over to the worm, by way of the thumper if there is one."""
    if thump:
        tx, ty, th = thump
        tube([top, ((top[0] + tx) / 2, (top[1] + ty) / 2, top[2] + .03), (tx - .06, ty, th + .22), (tx - .06, ty, th)], r, copper())
        tube([(tx + .07, ty, th), (tx + .08, ty, th + .16), ((tx + end[0]) / 2 + .04, end[1], end[2] + .16), end], r, copper())
    else:
        tube([top, (top[0] + .12, top[1], top[2] + .02), (end[0] - .1, end[1], end[2] + .14), end], r, copper())


def base(lit, thump, r, fh, top, wr, wh):
    """Furnace, optional thumper, worm tub and the pipe between them. Returns nothing: the pot goes on after."""
    furnace(r, fh, lit)
    gap = .16
    wx = r + gap + wr + ((wr * 1.5 + gap) if thump else 0)
    if thump:
        tr = wr * .72
        tx = r + gap + tr
        thumper(tx, 0, tr, wh * .8)
        line(top, (wx, 0, wh + .06), (tx, 0, wh * .8))
    else:
        line(top, (wx, 0, wh + .06), None)
    worm(wx, 0, wr, wh)


def pot(size, lit, thump):
    k = {50: 1.0, 100: 1.26, 200: 1.55}[size]
    r, fh = .40 * k, .34 * k
    z = fh
    hh = z + (.52 + .42) * k
    base(lit, thump, r * 1.08, fh, (0, 0, hh + .1 * k), .26 * k, .62 * k)
    cu = copper()
    lathe([(r * .92, z), (r * 1.02, z + .1 * k), (r * 1.02, z + .36 * k), (r * .9, z + .46 * k), (r * .5, z + .54 * k), (r * .42, z + .58 * k)], cu)
    # the onion head
    lathe([(r * .42, z + .58 * k), (r * .62, z + .68 * k), (r * .66, z + .76 * k), (r * .5, z + .88 * k), (r * .2, z + .98 * k), (.05 * k, z + 1.05 * k)], cu)
    for zz, rr in ((.1, 1.03), (.36, 1.03), (.58, .45)):
        tor((0, 0, z + zz * k), r * rr, .014 * k, dcopper())
    for i in range(14):
        a = i / 14 * 2 * math.pi
        sph((math.cos(a) * r * 1.03, math.sin(a) * r * 1.03, z + .23 * k), .014 * k, dcopper())
    return (4.9 if thump else 3.8) * k, 3.4 * k


def alembic(size, lit, thump):
    k = {25: .82, 50: 1.05}[size]
    r, fh = .40 * k, .30 * k
    z = fh
    # a squat round belly and a tall swan's neck
    base(lit, thump, r * 1.0, fh, (.10 * k, 0, z + 1.28 * k), .25 * k, .60 * k)
    cu = copper()
    sph((0, 0, z + .26 * k), r * 1.04, cu, (1, 1, .74))
    sph((0, 0, z + .70 * k), r * .56, cu, (1, 1, .9))
    tor((0, 0, z + .53 * k), r * .40, .02 * k, dcopper())
    tor((0, 0, z + .26 * k), r * 1.04, .013 * k, dcopper())
    tube([(0, 0, z + .8 * k), (-.02 * k, 0, z + 1.08 * k), (.03 * k, 0, z + 1.24 * k), (.14 * k, 0, z + 1.28 * k)], .06 * k, cu)
    return (4.8 if thump else 3.6) * k, 3.6 * k


def column(size, lit, _thump):
    k = {50: 1.0, 100: 1.28, 200: 1.6}[size]
    r, fh = .38 * k, .26 * k
    z = fh
    furnace(r * 1.08, fh, lit)
    cu = copper()
    lathe([(r, z), (r, z + .46 * k), (r * .8, z + .54 * k), (.14 * k, z + .60 * k)], g.steel())
    tor((0, 0, z + .46 * k), r, .014 * k, g.dsteel())
    top = z + 2.0 * k
    cyl((0, 0, z + .58 * k), (0, 0, top), .13 * k, cu)
    for i in range(6):                       # one ring and a sight glass for every plate
        zz = z + (.72 + i * .22) * k
        tor((0, 0, zz), .135 * k, .022 * k, dcopper())
        if i < 5:
            cyl((0, -.12 * k, zz + .11 * k), (0, -.15 * k, zz + .11 * k), .05 * k, dcopper())
            cyl((0, -.15 * k, zz + .11 * k), (0, -.156 * k, zz + .11 * k), .036 * k, glass())
    sph((0, 0, top), .14 * k, cu, (1, 1, .7))
    # a slim jacketed condenser hangs down beside it, into a steel can
    x = .62 * k
    tube([(0, 0, top + .04 * k), (.08 * k, 0, top + .16 * k), (x - .08 * k, 0, top + .14 * k), (x, 0, top - .1 * k)], .032 * k, cu)
    cyl((x, 0, top - .1 * k), (x, 0, .62 * k), .07 * k, g.steel(), bev=.01)
    cyl((x, 0, .62 * k), (x, 0, .44 * k), .02 * k, cu)
    cyl((x, 0, 0), (x, 0, .38 * k), .15 * k, g.steel(), bev=.015)
    cyl((x, 0, .38 * k), (x, 0, .42 * k), .09 * k, g.dsteel())
    for s in (.7, 1.5):
        cyl((.1 * k, 0, z + s * k), (x, 0, z + s * k), .012 * k, iron())
    return 3.2 * k, 4.6 * k


def broken(_lit=False):
    import bpy
    from mathutils import Matrix
    furnace(.44, .2, False, 5)
    before = set(bpy.data.objects)
    v, c = verd(), mat("tarn", (.45, .33, .22), .7, .6)
    lathe([(.37, 0), (.41, .1), (.41, .36), (.36, .46), (.2, .54), (.17, .58)], c)
    lathe([(.17, .58), (.25, .68), (.26, .76), (.2, .88), (.08, .98)], v)
    rnd = random.Random(4)
    for i in range(11):
        a = rnd.uniform(math.pi, 2 * math.pi)
        sph((math.cos(a) * .395, math.sin(a) * .395, rnd.uniform(.08, .4)), rnd.uniform(.05, .11), v, (1, .3, 1))
    lean = Matrix.Translation((.02, 0, .2)) @ Matrix.Rotation(.3, 4, "Y")
    for o in set(bpy.data.objects) - before:
        o.matrix_world = lean @ o.matrix_world
    tube([(.55, -.35, .04), (.85, -.42, .04), (1.15, -.3, .05)], .03, v)
    barrel(.95, .15, .25, .5, mat("grey", (.42, .38, .33), 0, .9))
    for i in range(3):
        tor((.2 + i * .06, -.72, .03 + i * .03), .16, .02, c, (.15 * i, .1, 0))
    for i in range(34):
        x, y = rnd.uniform(-.8, 1.3), rnd.uniform(-.85, -.25)
        col = rnd.choice([(.62, .38, .14), (.52, .28, .12), (.70, .52, .20)])
        sph((x, y, .015), .06, mat("leaf%d" % int(col[0] * 100), col, 0, .8), (1, .6, .15))
    return 3.4, 2.8


def fermenter():
    barrel(0, 0, .34, .66)
    cyl((0, 0, .62), (0, 0, .655), .28, mat("mash", (.80, .66, .38), 0, .8))
    rnd = random.Random(7)
    for i in range(46):
        a, d = rnd.uniform(0, 6.28), .26 * math.sqrt(rnd.random())
        sph((math.cos(a) * d, math.sin(a) * d, .655), rnd.uniform(.02, .055), mat("foam", (.95, .89, .74), 0, .6), (1, 1, .6))
    return 1.4, 1.5


def stump(holds):
    """A hollow stump, open toward the player, with whatever's in it."""
    rnd = random.Random(11)
    bark = [mat("bark%d" % i, (.30 + i * .05, .21 + i * .035, .14 + i * .02), 0, .95) for i in range(3)]
    moss = mat("moss", (.34, .44, .16), 0, .95)
    for i in range(26):
        a = 2 * math.pi * i / 26
        front = abs((a - 1.5 * math.pi + math.pi) % (2 * math.pi) - math.pi) < .75
        x, y = math.cos(a) * .36, math.sin(a) * .36
        h = rnd.uniform(.08, .12) if front else rnd.uniform(.46, .62)
        cyl((x * 1.14, y * 1.14, 0), (x, y, h), .075, bark[i % 3], .05)
        if i % 4 == 0:
            cyl((x * 1.1, y * 1.1, .05), (x * 1.75, y * 1.75, 0), .07, bark[i % 3], .02)
        if not front and i % 3:
            sph((x, y, h), .06, moss, (1.1, 1.1, .4))
    cyl((0, 0, 0), (0, 0, .03), .34, soot())
    if holds == "jars":
        for x, y in ((-.15, -.1), (.01, -.16), (.16, -.08), (-.07, .06), (.1, .08)):
            cyl((x, y, .03), (x, y, .23), .068, glass(), bev=.012)
            cyl((x, y, .23), (x, y, .265), .052, mat("tin", (.75, .75, .72), 1, .4))
    elif holds == "cash":
        cyl((0, -.1, .03), (0, -.1, .25), .1, mat("can", (.66, .16, .12), .3, .45), bev=.008)
        for i in range(3):
            box((-.04 + i * .04, -.1, .28), (.02, .10, .12), mat("bill", (.45, .60, .38), 0, .8), rot=(0, .15 * (i - 1), .2))
    return 2.0, 1.9


def draw(kind, size=0, lit=False, thump=False):
    if kind == "stump":
        return stump(size)
    if kind in ("broken", "fermenter"):
        return broken() if kind == "broken" else fermenter()
    return {"pot": pot, "alembic": alembic, "column": column}[kind](size, lit, thump)


def names():
    out = {"broken": ("broken",), "fermenter": ("fermenter",)}
    for holds in ("", "jars", "cash"):
        out["stump" + ("_" + holds if holds else "")] = ("stump", holds)
    for kind, sizes in (("pot", (50, 100, 200)), ("alembic", (25, 50)), ("column", (50, 100, 200))):
        for size in sizes:
            for thump in ((False,) if kind == "column" else (False, True)):
                for lit in (False, True):
                    out["%s_%d%s%s" % (kind, size, "_thump" if thump else "", "_lit" if lit else "")] = (kind, size, lit, thump)
    return out


def feather(path, edge=24):
    """Fade the long shadows out before the picture's edge cuts them."""
    im = Image.open(path).convert("RGBA")
    ramp = Image.new("L", im.size, 0)
    px = ramp.load()
    for y in range(im.height):
        for x in range(im.width):
            px[x, y] = min(255, round(255 * min(x, y, im.width - 1 - x, im.height - 1 - y) / edge))
    im.putalpha(ImageChops.multiply(im.getchannel("A"), ramp))
    im.save(path)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    todo = names()
    for n in sys.argv[1:] or todo:
        g.render(n, OUT, lambda: draw(*todo[n]))
        feather(OUT / f"{n}.png")
