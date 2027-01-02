# build_hot_water_tank.py - the cleaning tanks: hot and cold water, caustic and acid (scripts/automation/), and the yeast prop tank.
#
#   python tools/blender/build_hot_water_tank.py        (needs: pip install bpy pillow)
#
# Uses the cellar gear's view, lights and scale. The empty tank is a CellarGear piece
# (cellar_gear/hot_water_tank.png). The same tank 3x bigger for the set-up menu, and one
# see-through picture per part the player can fit, go to assets/brewery/automation/.
# Every picture has the same frame, so a part lands in its place when drawn over the tank.
# The sensor is rendered at SENSOR_Z; the game slides it up and down the wall.
# Keep the numbers in step with scripts/automation/hot_water_tank_art.gd.
import math
import sys
from pathlib import Path


sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_cellar_gear as g
from PIL import Image, ImageChops

OUT = g.ROOT / "assets/brewery/automation"
SIZE = (2.2, 3.1)          # metres
BIG = 3                    # the menu's picture is this much bigger
CX, R = .10, .37           # tank middle and radius
Z0, Z1 = .34, 1.66         # straight wall of the tank
GLASS_X = -.02
SENSOR_X, SENSOR_Z = .27, .40


def wall_y(x):
    return -math.sqrt(R * R - (x - CX) ** 2)


BANDS = {"hot": (.80, .25, .17), "cold": (.16, .42, .78), "caustic": (.46, .24, .66), "acid": (.18, .58, .30)}


def tank(kind="hot"):
    s, d = g.steel(), g.dsteel()
    red = g.mat("band_" + kind, BANDS[kind], 0, .42)
    # skid frame on feet
    for y in (-.38, .38):
        g.box((.02, y, .13), (1.30, .07, .08), d, .01)
    for x in (-.60, .10, .64):
        g.box((x, 0, .13), (.07, .80, .08), d, .01)
    for x in (-.58, .62):
        for y in (-.36, .36):
            g.cyl((x, y, 0), (x, y, .10), .035, g.black())
    # tank: legs, body, dished ends, bands, lid
    for a in (45, 135, 225, 315):
        x, y = CX + .29 * math.cos(math.radians(a)), .29 * math.sin(math.radians(a))
        g.cyl((x, y, .15), (x, y, Z0 + .05), .03, s)
    g.sph((CX, 0, Z0), R, s, (1, 1, .30))
    g.cyl((CX, 0, Z0), (CX, 0, Z1), R, s)
    g.sph((CX, 0, Z1), R, s, (1, 1, .32))
    for z in (Z0 + .02, Z1 - .02):
        g.tor((CX, 0, z), R, .012, s)
    g.cyl((CX, 0, Z1 - .17), (CX, 0, Z1 - .09), R + .004, red)
    g.cyl((CX - .13, .08, Z1 + .09), (CX - .13, .08, Z1 + .16), .09, d, bev=.01)
    # sight glass on the front
    y = wall_y(GLASS_X) - .035
    for z in (Z0 + .02, Z1 - .24):
        g.box((GLASS_X, y + .01, z), (.10, .07, .05), d, .008)
    g.cyl((GLASS_X, y, Z0 + .03), (GLASS_X, y, Z1 - .25), .034, g.mat("tube", (.16, .21, .25), 0, .2))
    # supply pipe up the left side and over into the lid
    g.tube([(-.95, -.10, .24), (-.62, -.10, .24), (-.50, -.10, .30), (-.46, -.10, .50), (-.46, -.10, 1.40), (-.44, -.09, 1.74), (-.30, -.05, 1.86), (-.10, 0, 1.84), (-.04, 0, 1.70)], .035, s)
    g.cyl((-.52, -.10, .24), (-.64, -.10, .24), .05, red)
    # drain and the empty post for the control box
    g.cyl((CX, -.10, .24), (CX, -.44, .24), .035, s)
    g.cyl((CX, -.42, .24), (CX, -.45, .24), .055, d)
    g.cyl((.62, -.20, .15), (.62, -.20, 1.02), .022, d)
    return SIZE


def prop_tank():
    """The yeast propagation tank (scripts/brewing/prop_tank.gd): a round jacketed tank with a cone,
    its valve in front of the cone, an air filter on the lid and a window in the same place as the
    water tanks' sight glass."""
    s, d = g.steel(), g.dsteel()
    gold = g.mat("yeastgold", (.96, .72, .16), 0, .4)
    r, z0, z1 = .38, .78, 1.62
    for a in (45, 135, 225, 315):
        x, y = .34 * math.cos(math.radians(a)), .34 * math.sin(math.radians(a))
        g.cyl((x, y, .03), (x, y, z0 + .12), .030, s)
        g.cyl((x, y, 0), (x, y, .04), .050, g.black())
    g.cyl((0, 0, .34), (0, 0, z0), .05, s, r2=r)
    g.cyl((0, 0, z0), (0, 0, z1), r, s)
    g.sph((0, 0, z1), r, s, (1, 1, .36))
    for z in (z0 + .01, z1 - .01):
        g.tor((0, 0, z), r, .013, s)
    # the jacket, and the yeast's gold band
    g.cyl((0, 0, z0 + .10), (0, 0, z1 - .22), r + .012, s, bev=.01)
    g.cyl((0, 0, z1 - .16), (0, 0, z1 - .07), r + .006, gold)
    # cone valve, where a pipe or a hose goes on
    g.tube([(0, 0, .40), (0, 0, .30), (0, -.06, .24), (0, -.20, .22), (0, -.34, .22)], .035, s)
    g.cyl((0, -.30, .22), (0, -.37, .22), .062, d)
    # lid: hatch, air filter and its hose
    g.cyl((.06, .02, z1 + .11), (.06, .02, z1 + .17), .11, d, bev=.01)
    g.cyl((-.20, -.02, z1 + .10), (-.20, -.02, z1 + .20), .022, s)
    g.cyl((-.20, -.02, z1 + .20), (-.20, -.02, z1 + .36), .060, g.white(), bev=.015)
    g.cyl((-.20, -.02, z1 + .25), (-.20, -.02, z1 + .30), .062, g.blue())
    g.tube([(-.20, -.02, z1 + .35), (-.28, -.02, z1 + .46), (-.46, -.04, z1 + .30), (-.50, -.06, 1.2), (-.48, -.06, .50), (-.46, -.06, .10)], .020, g.blue())
    # the window
    y = -math.sqrt((r + .012) ** 2 - .11 ** 2)
    g.box((-.11, y - .005, 1.13), (.12, .03, .56), d, .02)
    g.box((-.11, y - .022, 1.13), (.072, .012, .50), g.mat("tube", (.16, .21, .25), 0, .2), .004)
    # thermometer
    g.cyl((.16, -.33, 1.18), (.16, -.40, 1.18), .065, d, bev=.008)
    g.cyl((.16, -.40, 1.18), (.16, -.406, 1.18), .052, g.white())
    return SIZE


def valve():
    s = g.steel()
    x, y, z = -.46, -.10, .92
    for dz in (-.10, .10):
        g.cyl((x, y, z + dz - .012), (x, y, z + dz + .012), .072, s)
    g.cyl((x, y, z - .10), (x, y, z + .10), .055, g.dsteel())
    g.cyl((x, y - .04, z), (x, y - .15, z), .03, s)
    g.box((x, y - .20, z), (.19, .13, .17), g.blue(), .02)
    g.cyl((x, y - .265, z + .02), (x, y - .28, z + .02), .035, g.yellow())
    return SIZE


def control_box():
    x, y = .62, -.24
    g.box((x, y, 1.12), (.32, .14, .40), g.mat("boxgrey", (.80, .82, .80), 0, .45), .02)
    g.box((x, y - .075, 1.20), (.22, .012, .12), g.mat("lcd", (.45, .85, .70), 0, .3), .004)
    for i, m in enumerate((g.green(), g.yellow(), g.mat("red", (.85, .12, .10), 0, .3))):
        g.cyl((x - .08 + i * .08, y - .07, 1.03), (x - .08 + i * .08, y - .095, 1.03), .024, m)
    return SIZE


def sensor():
    x, z = SENSOR_X, SENSOR_Z
    y = wall_y(x)
    g.cyl((x, y + .02, z), (x, y - .03, z), .052, g.steel())
    g.cyl((x, y - .03, z), (x, y - .10, z), .040, g.dsteel())
    g.cyl((x, y - .10, z), (x, y - .17, z), .046, g.yellow(), bev=.01)
    return SIZE


def empty_sensor():
    x, y = CX, -.40
    g.cyl((x, y, .27), (x, y, .33), .045, g.steel())
    g.cyl((x, y, .33), (x, y, .43), .042, g.orange() if hasattr(g, "orange") else g.mat("orange", (.95, .45, .10), 0, .4), bev=.01)
    return SIZE


def pathway():
    """A stand with a pump, the outlet pipe to the tank being cleaned (top) and the return (below)."""
    st, d = g.steel(), g.dsteel()
    for x in (-.66, .66):
        g.box((x, .12, .60), (.06, .06, 1.20), d, .01)
        g.box((x, 0, .04), (.08, .62, .06), d, .01)
    g.box((0, .12, .10), (1.32, .05, .05), d, .01)
    g.box((0, .12, 1.19), (1.38, .07, .06), d, .01)
    # pump and motor on a plate
    g.box((-.30, -.06, .12), (.62, .30, .04), d, .01)
    g.cyl((-.52, -.08, .27), (-.42, -.08, .27), .12, st, bev=.015)
    g.cyl((-.42, -.08, .27), (-.10, -.08, .27), .085, g.blue(), bev=.02)
    # outlet: out of the pump, up and across to the right
    out = g.mat("out", (.18, .55, .40), 0, .42)
    g.tube([(-.50, -.08, .38), (-.50, -.08, .70), (-.50, -.08, .90), (-.44, -.08, .97), (-.30, -.08, .98), (.30, -.08, .98), (.92, -.08, .98)], .036, st)
    g.cyl((.70, -.08, .98), (.78, -.08, .98), .052, out)
    g.cyl((.92, -.08, .98), (.95, -.08, .98), .060, d)
    # return: in from the right, along, and down to the pump's inlet
    back = g.mat("back", (.90, .55, .16), 0, .42)
    g.tube([(.92, -.08, .58), (.30, -.08, .58), (-.60, -.08, .58), (-.72, -.08, .56), (-.76, -.08, .46), (-.76, -.08, .34), (-.70, -.08, .27), (-.54, -.08, .27)], .036, st)
    g.cyl((.70, -.08, .58), (.78, -.08, .58), .052, back)
    g.cyl((.92, -.08, .58), (.95, -.08, .58), .060, d)
    # number plate on the top rail
    g.box((0, .06, 1.33), (.30, .03, .22), g.white(), .02)
    return SIZE


# Hard pipe to the tanks, low over the floor: green is the supply loop, orange the return
# loop. The pipe runs on past the picture's edges, so lengths butt together (cip_lines_art.gd).
LOOPS = {"out": (.18, .55, .40), "back": (.90, .55, .16)}


def pipe(way, loop):
    band = g.mat("loop_" + loop, LOOPS[loop], 0, .42)
    if way == "x":
        g.cyl((-3, 0, .12), (3, 0, .12), .045, g.steel())
        g.cyl((-.08, 0, .12), (.08, 0, .12), .058, band)
        g.box((0, 0, .04), (.07, .18, .08), g.dsteel(), .01)
        return (1.0, .6)
    g.cyl((0, -3, .12), (0, 3, .12), .045, g.steel())
    g.cyl((0, -.08, .12), (0, .08, .12), .058, band)
    g.box((0, 0, .04), (.18, .07, .08), g.dsteel(), .01)
    return (.6, 1.0)


def pipe_joint(loop):
    """Where a loop turns, or a tank comes off it."""
    g.box((0, 0, .09), (.17, .17, .16), g.dsteel(), .03)
    g.cyl((0, 0, .16), (0, 0, .22), .07, g.mat("loop_" + loop, LOOPS[loop], 0, .42), bev=.01)
    return (.6, .6)


def pipe_valve(auto, is_open):
    """On a tank's supply or cone: a hand lever (along the pipe = open), or a self-working
    valve with a lamp (green = open)."""
    s = g.steel()
    g.cyl((0, 0, .22), (0, 0, .48), .062, s)
    for z in (.22, .46):
        g.cyl((0, 0, z), (0, 0, z + .03), .085, s)
    if auto:
        g.box((0, -.13, .37), (.20, .14, .22), g.mat("actuator", (.95, .72, .15), 0, .42), .02)
        lamp = (.20, .90, .35) if is_open else (.90, .14, .10)
        g.cyl((0, -.19, .38), (0, -.22, .38), .05, g.mat("lamp%d" % is_open, lamp, 0, .3))
    else:
        g.cyl((0, -.05, .36), (0, -.12, .36), .04, g.dsteel())
        size = (.055, .03, .30) if is_open else (.30, .03, .055)
        at = (0, -.13, .46) if is_open else (.11, -.13, .36)
        g.box(at, size, g.blue(), .01)
    return (.6, .9)


def pipe_up():
    """One pipe going up to a tank's port."""
    g.cyl((0, 0, -3), (0, 0, 4), .045, g.steel())
    return (.3, .5)


def bypass():
    """Joins the outlet to the return, with a valve, so a tank can go round on its own."""
    st, x = g.steel(), .44
    g.cyl((x, -.08, .60), (x, -.08, .96), .034, st)
    for z in (.63, .93):
        g.cyl((x, -.08, z - .015), (x, -.08, z + .015), .058, g.dsteel())
    g.cyl((x, -.08, .72), (x, -.08, .84), .055, g.dsteel())
    g.cyl((x, -.12, .78), (x, -.20, .78), .025, st)
    g.box((x, -.24, .78), (.17, .10, .15), g.yellow(), .02)
    return SIZE


def path_heater():
    """The pipe heater: a fat jacket round the outlet where it climbs out of the pump."""
    x, y = -.50, -.08
    red = g.mat("heatred", (.85, .16, .10), 0, .4)
    g.cyl((x, y, .46), (x, y, .86), .100, g.steel(), bev=.02)
    for z in (.50, .66, .82):
        g.cyl((x, y, z - .02), (x, y, z + .02), .108, red)
    g.box((x + .02, y - .13, .67), (.10, .06, .12), g.black(), .01)
    return SIZE


def path_box():
    """The pathway's control box, on a post in front of the stand."""
    x, y = .42, -.30
    g.cyl((x, y + .03, 0), (x, y + .03, .20), .03, g.dsteel())
    g.box((x, y, .28), (.34, .12, .28), g.mat("boxgrey", (.80, .82, .80), 0, .45), .02)
    g.box((x, y - .065, .33), (.24, .012, .10), g.mat("lcd", (.45, .85, .70), 0, .3), .004)
    for i, m in enumerate((g.green(), g.yellow(), g.mat("red", (.85, .12, .10), 0, .3))):
        g.cyl((x - .08 + i * .08, y - .06, .21), (x - .08 + i * .08, y - .085, .21), .022, m)
    return SIZE


def return_meter():
    """The conductivity meter, drawn on the return: the game slides it along either pipe."""
    x, y, z = .02, -.08, .58
    g.cyl((x - .07, y, z), (x + .07, y, z), .055, g.dsteel())
    g.cyl((x, y - .04, z), (x, y - .13, z), .034, g.steel())
    g.box((x, y - .18, z + .03), (.24, .10, .24), g.white(), .02)
    g.box((x, y - .235, z + .06), (.17, .012, .10), g.mat("lcd2", (.35, .75, .95), 0, .3), .004)
    return SIZE


def temp_meter():
    """A dial thermometer, where the conductivity meter sits: the game slides them along."""
    x, y, z = .02, -.08, .58
    g.cyl((x, y - .02, z), (x, y - .14, z), .030, g.steel())
    g.cyl((x, y - .14, z + .03), (x, y - .19, z + .03), .115, g.dsteel(), bev=.01)
    g.cyl((x, y - .19, z + .03), (x, y - .197, z + .03), .098, g.white())
    g.box((x + .025, y - .20, z + .055), (.075, .008, .018), g.mat("needle", (.85, .12, .10), 0, .4), .002, rot=(0, -.8, 0))
    g.cyl((x, y - .197, z + .03), (x, y - .21, z + .03), .016, g.black())
    return SIZE


def flow_meter():
    x, y, z = .02, -.08, .58
    for dx in (-.10, .10):
        g.cyl((x + dx - .015, y, z), (x + dx + .015, y, z), .075, g.steel())
    g.cyl((x - .09, y, z), (x + .09, y, z), .066, g.mat("flowbody", (.12, .45, .50), 0, .4))
    g.cyl((x, y - .02, z + .05), (x, y - .06, z + .13), .028, g.steel())
    g.box((x, y - .08, z + .18), (.20, .11, .13), g.mat("flowbox", (.12, .45, .50), 0, .4), .02)
    g.box((x, y - .137, z + .185), (.14, .012, .06), g.mat("lcd3", (.75, .92, .55), 0, .3), .004)
    return SIZE


def turb_meter():
    """A sight glass with a lamp shining through it: how cloudy is what goes past?"""
    x, y, z = .02, -.08, .58
    for dx in (-.085, .085):
        g.cyl((x + dx - .015, y, z), (x + dx + .015, y, z), .080, g.steel())
    g.cyl((x - .075, y, z), (x + .075, y, z), .060, g.mat("glass", (.62, .82, .86), 0, .15))
    g.cyl((x, y, z + .05), (x, y, z + .17), .045, g.black(), bev=.01)
    g.cyl((x, y, z - .17), (x, y, z - .05), .045, g.black(), bev=.01)
    g.sph((x, y - .02, z + .18), .035, g.mat("lamp", (1, .85, .35), 0, .3))
    return SIZE


def pump_lobe():
    """A lobe pump, in front of the pathway's own pump and covering it: a square steel head, a gearbox and a motor."""
    st, d, green = g.steel(), g.dsteel(), g.mat("lobegreen", (.16, .46, .34), 0, .4)
    g.box((-.50, -.14, .28), (.24, .32, .32), st, .03)
    for z in (.21, .35):
        g.cyl((-.50, -.30, z), (-.50, -.33, z), .068, d, bev=.01)
        g.cyl((-.50, -.33, z), (-.50, -.345, z), .026, st)
    g.box((-.30, -.14, .27), (.16, .30, .28), d, .03)
    g.cyl((-.23, -.14, .28), (.02, -.14, .28), .125, green, bev=.03)
    g.cyl((.02, -.14, .28), (.05, -.14, .28), .09, d, bev=.01)
    return SIZE


def pump_diaphragm():
    """An air-driven diaphragm pump: two domes either side of a square middle."""
    d, orange = g.dsteel(), g.mat("domes", (.93, .50, .12), 0, .4)
    for x in (-.50, -.10):
        s = -1 if x < -.3 else 1
        g.cyl((x - .055, -.14, .30), (x + .055, -.14, .30), .175, orange, bev=.03)
        g.cyl((x + s * .055, -.14, .30), (x + s * .10, -.14, .30), .10, orange, bev=.03)
        g.box((x, -.14, .13), (.10, .22, .05), d, .01)
    g.box((-.30, -.14, .30), (.30, .28, .28), g.steel(), .03)
    g.box((-.30, -.285, .32), (.14, .02, .10), g.black(), .01)
    g.tube([(-.50, -.16, .47), (-.30, -.16, .52), (-.10, -.16, .47)], .032, g.steel())
    return SIZE


def pump_centrifugal():
    """A centrifugal pump for a pipe (PipePump): a round steel housing with a fan in it, and a blue motor."""
    st, d = g.steel(), g.dsteel()
    g.cyl((-.52, -.14, .28), (-.40, -.14, .28), .17, st, bev=.03)
    g.cyl((-.60, -.14, .28), (-.52, -.14, .28), .06, st, bev=.01)
    g.cyl((-.46, -.14, .42), (-.46, -.14, .52), .05, st, bev=.01)
    g.cyl((-.40, -.14, .28), (-.32, -.14, .28), .11, d, bev=.01)
    g.cyl((-.32, -.14, .28), (.00, -.14, .28), .135, g.blue(), bev=.03)
    for x in (-.24, -.17, -.10):
        g.cyl((x - .012, -.14, .28), (x + .012, -.14, .28), .145, g.blue(), bev=.005)
    g.cyl((.00, -.14, .28), (.03, -.14, .28), .10, d, bev=.01)
    return SIZE


def doser_lobe():
    x, y = jug()
    g.box((x - .05, y, .38), (.14, .16, .16), g.steel(), .02)
    g.cyl((x - .05, y - .08, .38), (x - .05, y - .095, .38), .045, g.dsteel())
    g.cyl((x + .02, y, .38), (x + .16, y, .38), .062, g.mat("lobegreen", (.16, .46, .34), 0, .4), bev=.015)
    return SIZE


def doser_centrifugal():
    x, y = jug()
    g.cyl((x - .12, y, .40), (x - .05, y, .40), .105, g.steel(), bev=.012)
    g.cyl((x - .05, y, .40), (x + .16, y, .40), .075, g.blue(), bev=.018)
    return SIZE


def jug():
    x, y = .34, -.74
    g.cyl((x, y, 0), (x, y, .30), .13, g.mat("jug", (.88, .90, .86), 0, .4), bev=.03)
    g.cyl((x, y, .10), (x, y, .20), .132, g.yellow())
    g.tube([(x + .08, y, .38), (x + .16, y + .02, .42), (x + .10, y + .16, .40), (CX + .04, -.46, .27)], .013, g.black())
    return x, y


def doser():
    """A jug of chemical with a little diaphragm pump on it, feeding the tank's outlet."""
    x, y = jug()
    g.box((x, y, .37), (.17, .14, .13), g.mat("doserbox", (.18, .30, .52), 0, .4), .02)
    g.cyl((x, y - .07, .38), (x, y - .085, .38), .035, g.white())
    return SIZE


def heater():
    x, z = -.17, .56
    y = wall_y(x)
    g.cyl((x, y + .03, z), (x, y - .03, z), .075, g.steel())
    g.cyl((x, y - .03, z), (x, y - .17, z), .062, g.mat("heatred", (.85, .16, .10), 0, .4), bev=.015)
    return SIZE


def radar():
    x, y, z = CX + .14, -.06, Z1 + .10
    g.cyl((x, y, z), (x, y, z + .04), .075, g.steel())
    g.cyl((x, y, z + .04), (x, y, z + .13), .035, g.white(), .06)
    g.cyl((x, y, z + .13), (x, y, z + .22), .075, g.blue(), bev=.015)
    g.cyl((x, y, z + .22), (x, y, z + .235), .05, g.white())
    return SIZE


def big(name, make, shadow):
    """g.render at BIG times the size; parts leave the floor shadow to the tank."""
    pxm = g.PXM
    g.PXM = pxm * BIG
    try:
        g.render(name if shadow else "spirit_" + name, OUT, make)   # "spirit_" = no shadow catcher
    finally:
        g.PXM = pxm
    if not shadow:
        (OUT / f"spirit_{name}.png").replace(OUT / f"{name}.png")


def soften(path):
    """Fades the floor shadow out before the picture's top and right edges cut it off."""
    im = Image.open(path).convert("RGBA")
    w, h = im.size
    px = im.load()
    for y in range(h):
        for x in range(w):
            r, gr, b, a = px[x, y]
            if a and a < 200 and max(r, gr, b) < 40:
                fade = min(1, y / (h * .22), (w - 1 - x) / (w * .22))
                px[x, y] = (r, gr, b, round(a * fade * fade * (3 - 2 * fade)))
    im.save(path)


PER_M = (54.7 * 6, 35.0 * 6)      # part-picture px per metre along / up (hot_water_tank_art.gd)


def ready_made(name, parts=("valve", "control_box")):
    """The tank you buy finished: the same picture with its parts on. (part, along, up) = slid that far."""
    im = Image.open(g.GEAR / f"{name}.png").convert("RGBA")
    for part in parts:
        part, along, up = part if isinstance(part, tuple) else (part, 0, 0)
        pic = Image.open(OUT / f"part_{part}.png")
        pic = ImageChops.offset(pic, round(along * PER_M[0]), round(-up * PER_M[1]))
        im.alpha_composite(pic.convert("RGBa").resize(im.size, Image.LANCZOS).convert("RGBA"))
    im.save(g.GEAR / f"{name}_auto.png")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    want = sys.argv[1:]
    if not want or "tank" in want:
        g.render("hot_water_tank", g.GEAR, tank)
        big("tank_big", tank, True)
        soften(g.GEAR / "hot_water_tank.png")
        soften(OUT / "tank_big.png")
    for kind, name in (("cold", "cold_water_tank"), ("caustic", "caustic_tank"), ("acid", "acid_tank")):
        if not want or kind + "_tank" in want:
            g.render(name, g.GEAR, lambda: tank(kind))
            big("tank_big_" + kind, lambda: tank(kind), True)
            soften(g.GEAR / f"{name}.png")
            soften(OUT / f"tank_big_{kind}.png")
    if not want or "pathway" in want:
        g.render("cip_pathway", g.GEAR, pathway)
        big("pathway_big", pathway, True)
        soften(g.GEAR / "cip_pathway.png")
        soften(OUT / "pathway_big.png")
    if not want or "prop_tank" in want:
        g.render("yeast_prop_tank", g.GEAR, prop_tank)
        big("prop_tank_big", prop_tank, True)
        soften(g.GEAR / "yeast_prop_tank.png")
        soften(OUT / "prop_tank_big.png")
    for f in (valve, control_box, sensor, empty_sensor, radar, doser, doser_lobe, doser_centrifugal, pump_centrifugal, pump_lobe, pump_diaphragm, heater, bypass, path_heater, path_box, return_meter, temp_meter, flow_meter, turb_meter):
        if not want or f.__name__ in want:
            big("part_" + f.__name__, f, False)
    for loop in LOOPS:
        if not want or "pipe_" + loop in want:
            big(f"pipe_x_{loop}", lambda: pipe("x", loop), True)
            big(f"pipe_y_{loop}", lambda: pipe("y", loop), True)
            big(f"pipe_joint_{loop}", lambda: pipe_joint(loop), True)
    for auto in (False, True):
        for is_open in (False, True):
            if not want or "pipe_valves" in want:
                big(f"pipe_valve_{'auto' if auto else 'hand'}_{'open' if is_open else 'shut'}", lambda: pipe_valve(auto, is_open), False)
    if not want or "pipe_up" in want:
        big("pipe_up", pipe_up, False)
    if not want or "ready" in want:
        ready_made("hot_water_tank")
        ready_made("cold_water_tank")
        chem = ("valve", "control_box", "doser")
        ready_made("caustic_tank", chem + ("heater",))
        ready_made("acid_tank", chem)
        ready_made("cip_pathway", ("bypass", "path_heater", "path_box", ("return_meter", -.004, 0), ("temp_meter", .254, 0), ("flow_meter", .088, .4)))   # CipPathway.new_state
