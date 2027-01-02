# build_supply_rack.py - the small rack for boxes of crowns, lids and labels.
#
#   python tools/blender/build_supply_rack.py [name ...]        (needs: pip install bpy pillow)
#
# Writes to assets/brewery/supply_rack/ (drawn together by SupplyRack, boxes between the shelves):
#   shelf_0, shelf_1              the rack below and from its top shelf up
#   box_crowns box_lids box_labels
#   crowns lids labels            close up, for the screen where they're ordered
# and the whole rack for Build Mode to assets/brewery/cellar_gear/supply_rack.png.
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g
import build_stills as st
import build_own_line as ol
from build_cellar_gear import box, cyl, mat

OUT = g.ROOT / "assets/brewery/supply_rack"
OUT.mkdir(parents=True, exist_ok=True)
PXM = g.PXM
W, D, PITCH = 1.46, .42, .48


def paint(): return mat("rackblue", (.16, .30, .44), .2, .45)


def shelf(z, posts_to):
    box((0, 0, z), (W - .05, D - .02, .03), mat("shelfwood", (.70, .50, .30), 0, .7), .004)
    for y in (-1, 1):
        box((0, y * (D / 2 - .012), z - .005), (W, .024, .07), paint(), .004)
        for x in (-1, 1):
            box((x * (W / 2 - .025), y * (D / 2 - .025), (z - .09 + posts_to) / 2), (.05, .05, posts_to - z + .09), paint(), .004)


def shelf_0():
    shelf(.09, PITCH + .05)
    return 2.2, 2.6


def shelf_1():
    shelf(.09 + PITCH, .09 + PITCH + .12)
    return 2.2, 2.6


def supply_rack():
    shelf_0(); shelf_1()
    return 2.2, 2.6


def a_box(card, tape, mark):
    """A shut box with a wide band of its own colour round it."""
    box((0, 0, .14), (.38, .30, .28), card, .012)
    box((0, 0, .14), (.13, .304, .284), tape, .006)
    mark()
    return 1.0, 1.4


def box_crowns():
    gold = mat("crowngold", (.90, .66, .18), .5, .35)
    return a_box(mat("carton", (.62, .43, .25), 0, .8), gold, lambda: cyl((0, 0, .282), (0, 0, .30), .055, mat("crownred", (.78, .20, .14), 0, .4), bev=.008))


def box_lids():
    steel = mat("lidsteel", (.80, .84, .88), .7, .3)
    return a_box(mat("cartongrey", (.45, .52, .58), 0, .8), steel, lambda: cyl((0, 0, .282), (0, 0, .295), .06, mat("lidrim", (.35, .40, .46), .6, .4), bev=.006))


def box_labels():
    blue = mat("labelblue", (.22, .48, .80), 0, .45)
    return a_box(mat("cartonwhite", (.90, .88, .82), 0, .7), blue, lambda: cyl((0, 0, .282), (0, 0, .30), .05, g.white(), bev=.006))


def crowns():
    ol.caps_box()
    return .95, 1.25


def lids():
    ol.lids_box()
    return .95, 1.25


def labels():
    """A few rolls, stacked and standing about."""
    core, blue = mat("core", (.50, .36, .22), 0, .8), mat("labelblue", (.26, .50, .78), 0, .45)
    for x, y, z in ((-.17, .08, 0), (-.17, .08, .15), (.20, .10, 0), (.06, -.20, 0)):
        cyl((x, y, z), (x, y, z + .13), .17, g.white(), bev=.01)
        cyl((x, y, z + .128), (x, y, z + .134), .135, blue)
        cyl((x, y, z + .130), (x, y, z + .138), .05, core)
    return .95, 1.25


if __name__ == "__main__":
    todo = sys.argv[1:]
    for n, f in {"shelf_0": shelf_0, "shelf_1": shelf_1, "box_crowns": box_crowns, "box_lids": box_lids, "box_labels": box_labels, "supply_rack": supply_rack, "crowns": crowns, "lids": lids, "labels": labels}.items():
        if not todo or n in todo:
            out = OUT if n != "supply_rack" else g.ROOT / "assets/brewery/cellar_gear"
            g.PXM = PXM * (2.2 if n in ("crowns", "lids", "labels") else 1)
            g.render(n, out, f)
            st.feather(out / f"{n}.png")
