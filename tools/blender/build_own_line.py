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
#   table, lift           a round table, and the way straight down from the pallet
#   unload                the table that takes the top layer off a pallet, at the pallet's height
# OwnLineArt knows where the belt's middle is in each: CUT below.
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g
import build_stills as st
from build_cellar_gear import box, cyl, mat
from PIL import Image

OUT = g.ROOT / "assets/brewery/own_line"
OUT.mkdir(parents=True, exist_ok=True)
BELT = .9
WIDTH = {"w": 44, "n": 20}                # game px, edge to edge (OwnLineArt.WIDTH)
CUT = {"top": 4, "skirt": 9}              # game px kept above the back edge / below the front edge
M = 2 / g.PXM                             # one game px, metres
HIGH = 1.65                               # the unload table's top: the pallet's top layer


def run(hw, x0, x1, y0, y1, rails):
    """A stretch of belt; `rails` = which edges (n s e w) have a side rail."""
    cx, cy, lx, ly = (x0 + x1) / 2, (y0 + y1) / 2, x1 - x0, y1 - y0
    box((cx, cy, BELT - .05), (lx, ly, .09), g.steel(), 0)
    box((cx, cy, BELT - .002), (lx - (.05 if rails in ("ew", "e", "w") else 0), ly - (.05 if rails == "ns" else 0), .012), g.black(), 0)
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


def table():
    """A round table turning slowly: bottles waiting their turn go round on it."""
    r = 42 * M                            # LineSim.TABLE_R
    cyl((0, 0, 0), (0, 0, BELT - .10), .10, g.steel())
    cyl((0, 0, 0), (0, 0, .03), .34, g.dsteel(), bev=.01)
    cyl((0, 0, BELT - .10), (0, 0, BELT - .02), r, g.steel(), bev=.01)
    cyl((0, 0, BELT - .02), (0, 0, BELT), r - .03, g.black())
    for k in (.35, .68):
        g.tor((0, 0, BELT), r * k, .006, g.dsteel())
    g.tor((0, 0, BELT + .045), r, .014, g.steel())
    return 2.8, 4.0


def lift():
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
    for n, f in {"table": table, "lift": lift}.items():
        if not todo or n in todo:
            g.render(n, OUT, f)
            st.feather(OUT / f"{n}.png")
