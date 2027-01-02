# build_swing_panel.py - the swing panels (scripts/brewing/swing_panel.gd) and their overhead pipe.
#
#   python tools/blender/build_swing_panel.py        (needs: pip install bpy pillow)
#
# Same view, scale and lights as the brewery's floor gear (build_cellar_gear.py). One picture
# per number of pathways, assets/brewery/swing_panel/panel_<1-8>.png: a steel plate on a stand,
# and for each pathway an upper and a lower port joined by a swing elbow, a coloured ring, a
# hose valve at the bottom and a riser to the overhead line. pipe.png is one length of that line.
# The numbers the game needs (SwingPanel.ART_*) are in step with STEP, VALVE_Z and RISER_Z.
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g

OUT = g.ROOT / "assets/brewery/swing_panel"
STEP = .1828                  # between pathways: 10 game px (SwingPanel.VALVE_SIZE + VALVE_GAP)
VALVE_Z, LOW_Z, HIGH_Z, RISER_Z = .42, .74, 1.24, 1.80
PLATE_Y = .04
COLORS = [(.78, .56, .16), (.30, .61, .25), (.25, .50, .80), (.70, .25, .70),
          (.80, .28, .28), (.22, .72, .72), (.85, .65, .10), (.55, .55, .55)]


def panel(n):
    s, d = g.steel(), g.dsteel()
    w = n * STEP + .16
    # stand
    for x in (-w / 2 + .03, w / 2 - .03):
        g.box((x, PLATE_Y + .05, .78), (.05, .05, 1.52), d, .008)
        g.box((x, PLATE_Y, .03), (.07, .50, .05), d, .01)
        for y in (-.20, .22):
            g.cyl((x, y + PLATE_Y, 0), (x, y + PLATE_Y, .03), .038, g.black())
    g.box((0, PLATE_Y + .05, .28), (w - .06, .035, .035), d, .006)
    # plate, with a turned-over edge and a name strip
    g.box((0, PLATE_Y, 1.0), (w + .03, .035, .84), g.mat("plate", (.70, .73, .76), 1, .38), .012)
    g.box((0, PLATE_Y - .005, 1.435), (w + .05, .07, .035), s, .008)
    g.box((0, PLATE_Y - .005, .575), (w + .05, .07, .030), s, .008)
    for i in range(n):
        x = (i - (n - 1) / 2) * STEP
        ring = g.mat("path%d" % i, COLORS[i], 0, .38)
        f = PLATE_Y - .02
        for z in (LOW_Z, HIGH_Z):
            g.cyl((x, f, z), (x, f - .02, z), .076, ring)
            g.cyl((x, f - .02, z), (x, f - .055, z), .055, s)
            g.cyl((x, f - .05, z), (x, f - .075, z), .064, d)
        # the swing elbow: unclamp one end and swing it to another port
        y = f - .17
        g.tube([(x, f - .06, LOW_Z), (x, f - .12, LOW_Z + .01), (x, y, LOW_Z + .08), (x, y, (LOW_Z + HIGH_Z) / 2), (x, y, HIGH_Z - .08), (x, f - .12, HIGH_Z - .01), (x, f - .06, HIGH_Z)], .034, s)
        g.cyl((x, y, .965), (x, y, 1.015), .044, d)
        # hose valve below
        g.cyl((x, f - .03, .60), (x, f - .03, VALVE_Z), .034, s)
        g.cyl((x, f - .03, VALVE_Z + .07), (x, f - .03, VALVE_Z + .12), .054, d)
        g.box((x + .025, f - .085, VALVE_Z + .095), (.10, .022, .020), ring, .005)
        g.cyl((x, f - .03, VALVE_Z), (x, f - .03, VALVE_Z - .03), .058, s)
        # riser
        g.cyl((x, PLATE_Y + .08, 1.30), (x, PLATE_Y + .08, RISER_Z), .034, s)
        g.cyl((x, PLATE_Y + .08, 1.52), (x, PLATE_Y + .08, 1.57), .046, ring)
    return w + .9, 3.7


def pipe():
    """Half a metre of the overhead line, end to end with the next one."""
    g.cyl((-.5, 0, 0), (.5, 0, 0), .036, g.steel())
    g.cyl((-.03, 0, 0), (.03, 0, 0), .050, g.dsteel())
    return .5, .12


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for k in range(1, 9):
        g.render(f"panel_{k}", OUT, lambda: panel(k))
        g.soften_right(OUT / f"panel_{k}.png", 42)
    g.render("pipe", OUT, pipe)
