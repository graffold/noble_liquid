# build_hot_water_tank.py - the self-filling hot and cold water tanks (scripts/automation/).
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
from PIL import Image

OUT = g.ROOT / "assets/brewery/automation"
SIZE = (2.2, 3.1)          # metres
BIG = 3                    # the menu's picture is this much bigger
CX, R = .10, .37           # tank middle and radius
Z0, Z1 = .34, 1.66         # straight wall of the tank
GLASS_X = -.02
SENSOR_X, SENSOR_Z = .27, .40


def wall_y(x):
    return -math.sqrt(R * R - (x - CX) ** 2)


def tank(cold=False):
    s, d = g.steel(), g.dsteel()
    red = g.mat("coldblue", (.16, .42, .78), 0, .42) if cold else g.mat("hotred", (.80, .25, .17), 0, .42)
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


def cold_tank():
    return tank(cold=True)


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


def ready_made(kind):
    """The tank you buy finished: the same picture with the valve and control box on it."""
    im = Image.open(g.GEAR / f"{kind}_water_tank.png").convert("RGBA")
    for part in ("valve", "control_box"):
        im.alpha_composite(Image.open(OUT / f"part_{part}.png").convert("RGBa").resize(im.size, Image.LANCZOS).convert("RGBA"))
    im.save(g.GEAR / f"{kind}_water_tank_auto.png")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    want = sys.argv[1:]
    if not want or "tank" in want:
        g.render("hot_water_tank", g.GEAR, tank)
        big("tank_big", tank, True)
        soften(g.GEAR / "hot_water_tank.png")
        soften(OUT / "tank_big.png")
        ready_made("hot")
    if not want or "cold_tank" in want:
        g.render("cold_water_tank", g.GEAR, cold_tank)
        big("tank_big_cold", cold_tank, True)
        soften(g.GEAR / "cold_water_tank.png")
        soften(OUT / "tank_big_cold.png")
        ready_made("cold")
    for f in (valve, control_box, sensor, empty_sensor, radar):
        if not want or f.__name__ in want:
            big("part_" + f.__name__, f, False)
