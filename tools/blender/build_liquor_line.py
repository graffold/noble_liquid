# build_liquor_line.py - the legal distillery's bottling line for 750 ml liquor bottles.
#
#   python tools/blender/build_liquor_line.py [name ...]        (needs: pip install bpy pillow)
#
# PackagingLineArt puts it together like the beer lines: one picture per station side by side, with the
# bottles riding the belt drawn on top. Same view as those, so the belt is at the same height.
# Writes liq_t0_<station>.png, spirit_<layer>.png, pallets and the marked floor to
# assets/brewery/packaging/, and their sizes and anchors to liquor_meta.json there.
import fcntl
import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g
import build_distillery as d
import build_stills as st
from build_cellar_gear import box, cyl, mat, sph, tor, tube
from PIL import Image

OUT = g.ROOT / "assets/brewery/packaging"
TILE = 100 / g.PXM                        # one 50 px game tile, metres
DEEP = 1.2                                # tiles, like PackagingLineSpec
PAD = .9                                  # room round a station for its shadow, metres
BELT = .9
K = 2.6                                   # bottles are drawn big on the line, like the beer ones
WIDE = {"infeed": 1.0, "rinser": 1.0, "filler": 1.5, "corker": 1.0, "labeler": 1.0, "pack": 1.0}
glass = lambda: mat("eglass", (.80, .88, .90), 0, .12)
navy = lambda: mat("navy", (.15, .24, .36), 0, .45)


def body(w, front=None):
    """The cabinet under the belt, the belt itself, and copper kick rails."""
    h = w / 2
    box((0, .05, .47), (w - .03, .86, .74), front or navy(), .02)
    box((0, .05, .05), (w - .12, .74, .10), g.black(), .01)
    box((0, .05, .86), (w, .92, .05), g.steel(), .008)
    box((0, 0, BELT - .005), (w, .30, .02), g.black(), 0)
    for y in (-.18, .18):
        cyl((-h, y, BELT + .02), (h, y, BELT + .02), .016, d.copper())
    cyl((-h + .05, -.40, .70), (h - .05, -.40, .70), .014, d.copper())


def infeed():
    w = WIDE["infeed"] * TILE
    body(w)
    cyl((0, .40, .88), (0, .40, .915), .38, g.steel(), bev=.01)
    tor((0, .40, .96), .38, .014, d.copper())
    for x, y in ((-.22, .34), (.02, .28), (.24, .38), (-.12, .54), (.12, .56)):      # empties waiting their turn
        bottle_shape((x, y, .915), 2.0)
    return w


def rinser():
    w = WIDE["rinser"] * TILE
    body(w)
    for x in (-.32, .32):
        box((x, .34, 1.35), (.07, .07, .95), g.steel(), .01)
    box((0, .34, 1.80), (.80, .16, .14), d.copper(), .03)
    for i in range(4):                    # nozzles: a splash of the spirit rinses each bottle
        x = -.27 + i * .18
        tube([(x, .30, 1.76), (x, .12, 1.80), (x, .04, 1.70)], .016, g.dsteel())
        sph((x, .04, 1.68), .024, d.copper())
    cyl((.0, .42, .90), (0, .42, 1.30), .13, d.copper(), bev=.02)
    tube([(0, .42, 1.30), (0, .44, 1.55), (0, .36, 1.74)], .025, d.copper())
    return w


def filler():
    w = WIDE["filler"] * TILE
    body(w)
    for x in (-.56, .56):
        box((x, .34, 1.45), (.08, .08, 1.15), g.steel(), .01)
    # a long copper tank with six spouts
    cyl((-.60, .24, 2.10), (.60, .24, 2.10), .23, d.copper(), bev=.05)
    for x in (-.45, 0, .45):
        tor((x, .24, 2.10), .235, .012, g.dsteel(), (0, math.pi / 2, 0))
    cyl((0, .24, 2.30), (0, .24, 2.42), .06, g.steel())
    cyl((-.30, .015, 2.02), (.30, .015, 2.02), .022, mat("sight", (.80, .46, .16), 0, .15))
    box((0, .10, 1.80), (1.12, .09, .08), g.steel(), .01)
    for i in range(6):
        x = -.45 + i * .18
        cyl((x, .06, 1.80), (x, .03, 1.62), .017, g.dsteel())
        cyl((x, .03, 1.66), (x, .03, 1.62), .030, d.copper())
    box((.46, -.39, .62), (.24, .03, .18), g.black(), .008)
    sph((.40, -.41, .62), .026, g.green())
    sph((.50, -.41, .62), .026, mat("red", (.85, .12, .10), 0, .3))
    return w


def corker():
    w = WIDE["corker"] * TILE
    body(w)
    box((0, .34, 1.50), (.30, .18, 1.25), g.steel(), .02)
    box((0, .16, 2.02), (.24, .40, .18), navy(), .03)
    cyl((0, .03, 1.96), (0, .03, 1.76), .045, g.dsteel())
    cyl((0, .03, 1.76), (0, .03, 1.70), .065, d.copper())
    # a hopper of corks, and the chute down to the press
    cyl((.24, .34, 1.98), (.24, .34, 2.28), .07, d.copper(), .20)
    for i in range(12):
        a = i * 2.4
        r = .045 * math.sqrt(i)
        cyl((.24 + math.cos(a) * r, .34 + math.sin(a) * r, 2.24), (.24 + math.cos(a) * r, .34 + math.sin(a) * r, 2.33), .034, d.cork())
    tube([(.24, .33, 1.98), (.18, .22, 1.84), (.06, .08, 1.78)], .022, g.steel())
    return w


def labeler():
    w = WIDE["labeler"] * TILE
    body(w)
    box((0, .38, 1.18), (.70, .12, .60), g.steel(), .02)
    for x, r, m in ((-.20, .19, d.paper()), (.22, .13, d.paper())):
        cyl((x, .30, 1.62), (x, .30, 1.84), r, m)
        cyl((x, .30, 1.60), (x, .30, 1.63), r + .04, g.dsteel(), bev=.006)
        cyl((x, .30, 1.62), (x, .30, 1.92), .035, d.copper())
    cyl((-.20, .38, 1.45), (-.20, .30, 1.62), .03, g.dsteel())
    cyl((.22, .38, 1.45), (.22, .30, 1.62), .03, g.dsteel())
    box((0, .17, 1.38), (.30, .012, .22), d.paper(), .002)
    cyl((.16, .16, 1.24), (.16, .16, 1.52), .035, g.rubber())
    return w


def pack():
    w = WIDE["pack"] * TILE
    body(w, d.dwood())
    box((0, .05, .875), (w, .92, .05), d.wood(), .01)
    box((-.18, 0, BELT + .005), (w * .55, .30, .012), g.black(), 0)
    cb = mat("card", (.76, .58, .38), 0, .85)
    for sx in (-1, 1):                    # a box being filled, behind the belt
        box((.12 + sx * .25, .34, 1.05), (.02, .30, .28), cb, .003)
    for sy in (-1, 1):
        box((.12, .34 + sy * .15, 1.05), (.5, .02, .28), cb, .003)
    for i in range(3):
        d.bottle(-.04 + i * .16, .34, .91, 1.75)
    return w


def bottle_shape(at, k, m=None):
    st.lathe([(.040 * k, 0), (.044 * k, .01 * k), (.044 * k, .175 * k), (.034 * k, .20 * k), (.016 * k, .215 * k), (.016 * k, .27 * k), (.021 * k, .275 * k), (.021 * k, .285 * k)], m or glass(), at)


# The bottle on the belt, in layers the game puts on one by one. Fill and label are white: it tints them.
def spirit_empty(): bottle_shape((0, 0, 0), K)
def spirit_fill():
    st.lathe([(.036 * K, .01 * K), (.041 * K, .015 * K), (.041 * K, .172 * K), (.031 * K, .195 * K), (.012 * K, .212 * K), (.012 * K, .235 * K)], mat("white1", (.97, .97, .97), 0, .2), (0, 0, 0))
def spirit_cork():
    cyl((0, 0, .27 * K), (0, 0, .315 * K), .023 * K, mat("wax", (.36, .20, .12), 0, .5), bev=.01)
def spirit_label():
    cyl((0, 0, .055 * K), (0, 0, .125 * K), .0455 * K, mat("white2", (.97, .97, .97), 0, .7))


def stack(n, cases):
    g.pallet()
    w = .45
    cb = mat("card", (.76, .58, .38), 0, .85)
    for lv in range(n):
        z = .14 + lv * .33
        if cases:
            for i in range(6):
                x, y = -.36 + (i % 3) * .36, -.26 + (i // 3) * .52
                box((x, y, z + .155), (.345, .50, .305), cb, .008)
                box((x, y, z + .309), (.05, .50, .004), d.paper(), 0)
                box((x, y - .252, z + .16), (.16, .004, .13), navy(), 0)
        else:
            box((0, 0, z + .01), (1.12, 1.0, .015), cb, .003)
            for i in range(7):
                for j in range(6):
                    bottle_shape((-.465 + i * .155, -.40 + j * .16, z + .018), 1.05)


def floor_spot():
    """Where the line will go: tape on the floor, and a crate with its plate on."""
    w, h = 6.5 * TILE, DEEP * TILE
    tape = mat("ftape", (.93, .74, .18), 0, .7)
    for sx in (-1, 1):
        for sy in (-1, 1):
            box((sx * (w / 2 - .3), sy * h / 2, .003), (.6, .07, .006), tape, 0)
            box((sx * w / 2, sy * (h / 2 - .25), .003), (.07, .5, .006), tape, 0)
    for i in range(5):
        for sy in (-1, 1):
            box((-1.6 + i * .8, sy * h / 2, .003), (.35, .05, .006), tape, 0)


STATIONS = {"infeed": infeed, "rinser": rinser, "filler": filler, "corker": corker, "labeler": labeler, "pack": pack}
LAYERS = [spirit_empty, spirit_fill, spirit_cork, spirit_label]


def station(n):
    w = STATIONS[n]()
    return w + PAD * 2, 5.0


if __name__ == "__main__":
    meta = {}
    todo = sys.argv[1:]
    def go(name, make, front, feather=True):
        """Render, cut to what's there, and note where `front` (metres from the middle) ended up."""
        p = OUT / f"{name}.png"
        if todo and name not in todo:
            return
        size = []
        def m():
            size[:] = make()
            return size
        g.render(name, OUT, m)
        if feather:
            st.feather(p)
        im = Image.open(p)
        b = im.getchannel("A").point(lambda a: 255 if a > 5 else 0).getbbox()
        im.crop(b).save(p)
        ax, ay = im.width / 2 + front[0] * g.PXM - b[0], im.height / 2 - front[1] * g.PXM - b[1]
        (OUT / f"{name}.json.tmp").write_text(json.dumps({"w": b[2] - b[0], "h": b[3] - b[1], "anchor": [round(ax, 2), round(ay, 2)]}))
    for n, wt in WIDE.items():
        go(f"liq_t0_{n}", lambda n=n: station(n), (-wt * TILE / 2, -DEEP * TILE / 2))
    for f in LAYERS:
        go(f.__name__, lambda f=f: (f(), (1.0, 1.8))[1], (0, 0), False)
    for i in range(4):
        go(f"liq_glass_{i}", lambda i=i: (stack(i, False), (2.6, 3.6))[1], (0, 0))
        if i:
            go(f"liq_cases_{i}", lambda i=i: (stack(i, True), (2.6, 3.6))[1], (0, 0))
    go("liq_spot", lambda: (floor_spot(), (7.4, 2.6))[1], (0, 0), False)
    lock = open(OUT / "liquor_meta.json.lock", "w")      # so several can run at once
    fcntl.flock(lock, fcntl.LOCK_EX)
    done = json.loads((OUT / "liquor_meta.json").read_text()) if (OUT / "liquor_meta.json").exists() else {}
    for t in sorted(OUT.glob("*.json.tmp")):
        done[t.name[:-9]] = json.loads(t.read_text())
        t.unlink()
    (OUT / "liquor_meta.json").write_text(json.dumps(done, indent=1, sort_keys=True) + "\n")
    (OUT / "liquor_meta.json.lock").unlink(missing_ok=True)
