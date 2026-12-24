"""Render the forest water gear: spring pumps, their batteries, the solar panel and
its battery bank, the painted water pipes, and the signs along each pipe.

Each water has its own paint and its own symbol, so you can tell the pipes apart
by colour OR by shape:
  round   Haze Hollow     violet, a hazy cloud
  soft    Alpine Crisp    sky blue, a snowy peak
  gypsum  Pacific Bitter  yellow, crystal blades

  pump_off / pump_on / pump_flat     lamp dark / green / red
  battery_0..4, bank_0..4            charge windows, 0 = flat
  solar_panel                        on its post
  pipe_<water>                       one seamless length, flowing left to right
  tag_<water>                        the signpost beside the pipe
  stake                              where a path you're laying out starts

Uses the hop nursery's rig (same camera, sun and scale). Run with Blender or the
`bpy` module from PyPI:
  blender -b --factory-startup -P tools/blender/forest_water/build.py -- [--only a,b]
  python tools/blender/forest_water/build.py [--only a,b]
Sprites + forest_water_meta.json land in assets/forest/water/ (forest_water_sprites.gd).
"""
from __future__ import annotations

import fcntl
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "hop_nursery"))

import bpy  # noqa: E402
import common as C  # noqa: E402
from mathutils import Matrix, Vector as V  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "assets", "forest", "water")
META = os.path.join(OUT, "forest_water_meta.json")
FONT = os.path.join(ROOT, "assets", "fonts", "Nunito-Variable.ttf")
SHADOW = (-2.5, -1.5, 3.5, 3.0)
BASE_PXM = C.PXM

PAINT = {"round": "#8a4fd0", "soft": "#2f9be8", "gypsum": "#f0b81e"}
NAME = {"round": "HAZE HOLLOW", "soft": "ALPINE CRISP", "gypsum": "PACIFIC BITTER"}
PIPE_PX = 192          # one pipe length, render px
PIPE_H = 34


def mats():
    m = {
        "blue": C.mat_basic("PumpBlue", "#2b5f93", rough=0.38, coat=0.4, noise=0.06),
        "navy": C.mat_basic("Navy", "#1d2f49", rough=0.4, coat=0.3),
        "steel": C.mat_basic("Steel", "#b4bac2", rough=0.32, metal=0.55),
        "dark": C.mat_basic("Dark", "#2a2d33", rough=0.55),
        "brass": C.mat_basic("Brass", "#c99a3e", rough=0.3, metal=0.6),
        "wood": C.mat_basic("Wood", "#8a5d36", rough=0.75, noise=0.25, noise_scale=9.0),
        "wood_d": C.mat_basic("WoodDark", "#5f3f25", rough=0.8, noise=0.25, noise_scale=9.0),
        "cream": C.mat_basic("Cream", "#f7efd9", rough=0.5),
        "white": C.mat_basic("White", "#ffffff", rough=0.45),
        "red": C.mat_basic("Red", "#c8372d", rough=0.4, coat=0.4),
        "cell": C.mat_basic("Cell", "#173f8f", rough=0.3, spec=0.4, coat=0.25),
        "rubber": C.mat_basic("Rubber", "#23252a", rough=0.7),
        "gauge": C.mat_basic("GaugeOff", "#3a4048", rough=0.4),
    }
    for k, c, s in (("lit_g", "#4dff6e", 1.6), ("lit_r", "#ff3a2c", 1.6), ("lit_a", "#ffc233", 1.4), ("unlit", "#26362b", 0.0)):
        mm = C.mat_basic("Lamp_" + k, c, rough=0.3)
        b = mm.node_tree.nodes["Principled BSDF"]
        b.inputs["Emission Color"].default_value = (*C.srgb(c), 1.0)
        b.inputs["Emission Strength"].default_value = s
        m[k] = mm
    for w, c in PAINT.items():
        m[w] = C.mat_basic("Paint_" + w, c, rough=0.35, coat=0.5)
    return m


def rounded_box(mb, c, size, mat, r=0.03):
    """A box with softened top edges: a body plus a slightly smaller cap."""
    x, y, z = c
    sx, sy, sz = size
    mb.box((x, y, z - r * 0.5), (sx, sy, sz - r), mat)
    mb.box((x, y, z + sz * 0.5 - r * 0.5), (sx - r * 1.6, sy - r * 1.6, r), mat)


def cyl_x(mb, x0, x1, y, z, r, mat, sides=24):
    mb.tube([V((x0, y, z)), V((x0 + 1e-3, y, z)), V((x1 - 1e-3, y, z)), V((x1, y, z))], [1e-3, r, r, 1e-3], mat, sides=sides)


def cyl_z(mb, x, y, z0, z1, r, mat, sides=24):
    mb.tube([V((x, y, z0)), V((x, y, z0 + 1e-3)), V((x, y, z1 - 1e-3)), V((x, y, z1))], [1e-3, r, r, 1e-3], mat, sides=sides)


def pump(mb, M, state):
    # skid of two timbers and a steel plate
    for y in (-0.15, 0.15):
        mb.box((0, y, 0.045), (1.02, 0.11, 0.09), M["wood_d"])
    mb.box((0, 0, 0.105), (0.92, 0.36, 0.035), M["dark"])
    # finned motor on the left
    cyl_x(mb, -0.42, 0.04, 0, 0.35, 0.185, M["blue"], 28)
    for i in range(6):
        x = -0.35 + i * 0.065
        cyl_x(mb, x, x + 0.022, 0, 0.35, 0.208, M["blue"], 28)
    cyl_x(mb, -0.47, -0.42, 0, 0.35, 0.15, M["dark"], 24)
    for x in (-0.33, -0.05):
        mb.box((x, 0, 0.17), (0.08, 0.3, 0.12), M["navy"])
    # coupling + round volute with its bolted face
    cyl_x(mb, 0.04, 0.16, 0, 0.35, 0.07, M["steel"])
    cyl_x(mb, 0.14, 0.32, 0, 0.33, 0.235, M["steel"], 32)
    cyl_x(mb, 0.32, 0.36, 0, 0.33, 0.17, M["brass"], 28)
    mb.box((0.23, 0, 0.15), (0.13, 0.26, 0.08), M["navy"])
    for i in range(8):
        a = i * math.tau / 8
        cyl_x(mb, 0.32, 0.345, math.cos(a) * 0.205, 0.33 + math.sin(a) * 0.205, 0.018, M["dark"], 8)
    # suction out to the water, discharge up and over
    cyl_x(mb, 0.36, 0.55, 0, 0.33, 0.075, M["steel"])
    cyl_x(mb, 0.5, 0.54, 0, 0.33, 0.115, M["steel"])
    # intake hose, down into the water
    hose = [V((0.54, 0, 0.33)), V((0.68, 0, 0.33)), V((0.82, -0.01, 0.27)), V((0.92, -0.02, 0.15)), V((0.98, -0.03, 0.0))]
    mb.tube(hose, [0.062] * 5, M["rubber"], sides=14)
    for q in hose[1:4]:
        mb.ellipsoid(q, (0.03, 0.074, 0.074), M["steel"], segs=14, rings=8)
    cyl_z(mb, 0.23, 0, 0.52, 0.76, 0.07, M["steel"])
    cyl_z(mb, 0.23, 0, 0.7, 0.745, 0.11, M["steel"])
    # pressure gauge
    cyl_z(mb, 0.23, -0.08, 0.6, 0.6 + 1e-2, 0.02, M["brass"], 8)
    mb.tube([V((0.23, -0.07, 0.62)), V((0.23, -0.13, 0.62))], [0.075, 0.075], M["brass"], sides=20)
    mb.tube([V((0.23, -0.13, 0.62)), V((0.23, -0.135, 0.62))], [0.058, 0.058], M["cream"], sides=20)
    mb.box((0.245, -0.14, 0.635), (0.012, 0.006, 0.05), M["red"])
    # control box with a big lamp
    rounded_box(mb, (-0.2, -0.01, 0.62), (0.26, 0.2, 0.18), M["navy"])
    mb.box((-0.2, -0.115, 0.61), (0.2, 0.012, 0.11), M["cream"])
    lamp = {"off": "unlit", "on": "lit_g", "flat": "lit_r"}[state]
    mb.ellipsoid((-0.2, 0, 0.735), (0.062, 0.062, 0.062), M[lamp], segs=16, rings=10)
    cyl_z(mb, -0.2, 0, 0.7, 0.722, 0.075, M["brass"], 20)
    mb.box((-0.24, -0.125, 0.61), (0.03, 0.02, 0.06), M["red"])
    mb.box((-0.17, -0.125, 0.61), (0.05, 0.012, 0.03), M[lamp])


def charge_bars(mb, M, x, y, z, w, h, n):
    """Four stacked windows, lit from the bottom."""
    lit = "lit_g" if n >= 3 else ("lit_a" if n == 2 else "lit_r")
    mb.box((x, y, z + h * 0.5), (w + 0.04, 0.012, h + 0.05), M["dark"])
    for i in range(4):
        mb.box((x, y - 0.012, z + h * (i + 0.5) / 4), (w, 0.012, h / 4 - 0.035), M[lit if i < n else "gauge"])


def battery(mb, M, n):
    mb.box((0, 0, 0.03), (0.5, 0.36, 0.06), M["wood_d"])
    rounded_box(mb, (0, 0, 0.27), (0.42, 0.28, 0.42), M["navy"])
    mb.box((0, 0, 0.45), (0.44, 0.3, 0.03), M["brass"])
    charge_bars(mb, M, -0.07, -0.15, 0.09, 0.17, 0.32, n)
    mb.box((0.11, -0.147, 0.3), (0.09, 0.012, 0.03), M["cream"])
    mb.box((0.11, -0.147, 0.3), (0.03, 0.014, 0.09), M["cream"])
    cyl_z(mb, -0.12, 0.03, 0.47, 0.54, 0.035, M["red"], 14)
    cyl_z(mb, 0.12, 0.03, 0.47, 0.54, 0.035, M["dark"], 14)
    mb.tube([V((-0.12, 0.03, 0.54)), V((-0.1, 0, 0.6)), V((0.1, 0, 0.6)), V((0.12, 0.03, 0.54))], [0.016] * 4, M["rubber"], sides=8)


def bank(mb, M, n):
    mb.box((0, 0, 0.03), (0.78, 0.44, 0.06), M["wood_d"])
    rounded_box(mb, (0, 0, 0.36), (0.68, 0.34, 0.6), M["cream"])
    mb.box((0, 0, 0.69), (0.78, 0.46, 0.05), M["navy"])
    mb.box((0.0, -0.176, 0.35), (0.018, 0.01, 0.52), M["dark"])
    charge_bars(mb, M, -0.17, -0.18, 0.16, 0.19, 0.38, n)
    for i in range(4):
        mb.box((0.17, -0.178, 0.42 + i * 0.045), (0.2, 0.012, 0.018), M["dark"])
    mb.box((0.17, -0.178, 0.24), (0.14, 0.012, 0.14), M["lit_a"])
    mb.box((0.17, -0.186, 0.24), (0.035, 0.012, 0.1), M["dark"], rot_z=0.0)


def solar_panel(mb, M):
    # a tilted 4 x 3 panel facing south on a braced post
    tilt = math.radians(42)
    c = V((0, 0, 1.0))
    ux = V((1, 0, 0))
    uy = V((0, math.cos(tilt), math.sin(tilt)))
    n = ux.cross(uy)

    def slab(cx, cy, w, h, off, th, mat):
        p = c + ux * cx + uy * cy + n * off
        pts = []
        for k in (-th * 0.5, th * 0.5):
            for (a, b) in ((-w, -h), (w, -h), (w, h), (-w, h)):
                pts.append(p + ux * a * 0.5 + uy * b * 0.5 + n * k)
        mb.add(pts, [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], mat, (1, 1, 1), False)

    W, H = 1.5, 1.0
    slab(0, 0, W + 0.09, H + 0.09, 0.0, 0.05, M["steel"])
    slab(0, 0, W, H, 0.03, 0.012, M["white"])
    for i in range(4):
        for j in range(3):
            cw, ch = W / 4, H / 3
            slab(-W / 2 + cw * (i + 0.5), -H / 2 + ch * (j + 0.5), cw - 0.022, ch - 0.022, 0.04, 0.014, M["cell"])
            for q in (-0.5, 0.5):
                slab(-W / 2 + cw * (i + 0.5 + q * 0.4), -H / 2 + ch * (j + 0.5), 0.008, ch - 0.03, 0.05, 0.004, M["steel"])
    cyl_z(mb, 0, 0.06, 0.0, 0.98, 0.05, M["steel"])
    cyl_z(mb, 0, 0.06, 0.0, 0.06, 0.16, M["dark"])
    for sx in (-1, 1):
        mb.tube([V((0, 0.06, 0.5)), V((sx * 0.5, 0.1, 0.98))], [0.025, 0.025], M["steel"], sides=10)


def symbol(mb, M, w, z):
    y = -0.075
    if w == "round":            # a hazy cloud
        for x, dz, r in ((-0.13, 0.0, 0.085), (0.0, 0.05, 0.125), (0.14, 0.005, 0.09)):
            mb.ellipsoid((x, y, z + dz), (r, 0.05, r), M["white"], segs=20, rings=12)
        mb.box((0, y, z - 0.055), (0.3, 0.09, 0.06), M["white"])
    elif w == "soft":           # a snowy peak
        def tri(x, h, half, mat, base, yy):
            pts = [(x - half, yy, base), (x + half, yy, base), (x, yy, base + h), (x - half, yy + 0.05, base), (x + half, yy + 0.05, base), (x, yy + 0.05, base + h)]
            mb.add(pts, [(0, 1, 2), (3, 5, 4), (0, 2, 5, 3), (1, 4, 5, 2), (0, 3, 4, 1)], mat, (1, 1, 1), False)
        tri(0.11, 0.2, 0.15, M["navy"], z - 0.1, y + 0.01)
        tri(-0.05, 0.3, 0.2, M["navy"], z - 0.1, y - 0.01)
        tri(-0.05, 0.14, 0.095, M["white"], z + 0.06, y - 0.03)
    else:                       # crystal blades
        for x, h, lean in ((-0.12, 0.2, -0.3), (0.0, 0.31, 0.0), (0.12, 0.22, 0.32)):
            b = V((x, y, z - 0.11))
            d = V((math.sin(lean), 0, math.cos(lean)))
            mb.tube([b, b + d * h * 0.72, b + d * h], [0.042, 0.05, 0.002], M["white"], sides=6)


def text(body, loc, mat, size=0.2, width=1.04):
    cu = bpy.data.curves.new("Text", "FONT")
    cu.body = body
    cu.font = bpy.data.fonts.load(FONT, check_existing=True)
    cu.size = size
    cu.align_x = "CENTER"
    cu.align_y = "CENTER"
    cu.extrude = 0.004
    cu.offset = 0.007          # the font opens at its lightest weight: thicken it
    ob = bpy.data.objects.new("Text", cu)
    bpy.context.scene.collection.objects.link(ob)
    cu.materials.append(mat)
    ob.parent = C.root()
    ob.location = loc
    ob.rotation_euler = (math.pi / 2, 0, 0)
    bpy.context.view_layer.update()
    ob.scale = (width / (ob.dimensions.x / ob.matrix_world.to_scale().x), 1, 1)     # condensed to fill the board


def tag(mb, M, w):
    for x in (-0.42, 0.42):
        mb.box((x, 0.02, 0.5), (0.085, 0.085, 1.0), M["wood"])
    mb.box((0, 0, 0.88), (1.24, 0.07, 0.7), M["wood_d"])
    mb.box((0, -0.03, 0.88), (1.15, 0.05, 0.62), M[w])
    mb.box((0, -0.058, 0.7), (1.13, 0.01, 0.25), M["cream"])
    mb.box((0, 0.0, 1.25), (1.34, 0.12, 0.05), M["wood"])
    symbol(mb, M, w, 1.0)
    text(NAME[w], (0, -0.068, 0.7), M["navy"])


def stake(mb, M):
    mb.tube([V((0, 0, 0)), V((0, 0, 0.95))], [0.035, 0.03], M["wood"], sides=8)
    pts = [(0.02, -0.02, 0.93), (0.44, -0.04, 0.8), (0.02, -0.02, 0.62), (0.02, 0.0, 0.93), (0.44, -0.02, 0.8), (0.02, 0.0, 0.62)]
    mb.add(pts, [(0, 2, 1), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4)], M["red"], (1, 1, 1), False)
    for i in range(6):
        a = i * math.tau / 6
        mb.ellipsoid((math.cos(a) * 0.12, math.sin(a) * 0.07, 0.03), (0.06, 0.05, 0.045), M["steel"], segs=8, rings=6)


def pipe(w, M):
    """Three lengths side by side; the middle one is cut out so its ends match."""
    L = PIPE_PX / C.PXM
    R = 0.085
    mb = C.MB("Pipe")
    n = 1.5
    # upright scale is squashed by the rig, so lay the pipe on the root's own axes and cancel it
    C.root().scale = (1, 1, 1)
    cyl_x(mb, -L * 2.5, L * 2.5, 0, 0, R, M[w], 40)
    for i in range(-2, 4):
        x = (i - 0.5) * L
        cyl_x(mb, x - 0.075, x - 0.012, 0, 0, R + 0.036, M["steel"], 40)
        cyl_x(mb, x + 0.012, x + 0.075, 0, 0, R + 0.036, M["steel"], 40)
        cyl_x(mb, x - 0.012, x + 0.012, 0, 0, R + 0.02, M["dark"], 40)
    # flow arrows, wrapped on the side facing the camera
    for i in range(-2, 3):
        for off in (-0.13, 0.13):
            x = i * L + off + 0.05
            for s in (-1, 1):
                pts = []
                for k in range(7):
                    a = s * k / 6 * 0.95
                    for dx in (-0.055, 0.02):
                        # 0 = straight at the camera (30 deg above the horizon, from the south)
                        th = math.radians(210) - a
                        pts.append((x - abs(a) * 0.09 + dx, math.cos(th) * (R + 0.004), -math.sin(th) * (R + 0.004)))
                mb.add(pts, [(2 * k, 2 * k + 1, 2 * k + 3, 2 * k + 2) for k in range(6)], M["white"], (1, 1, 1), True)
    mb.build()
    half_w = PIPE_PX * n / C.PXM
    half_h = PIPE_H * 0.5 / C.PXM
    C.frame(fixed=(-half_w, half_w, -half_h, half_h))
    path = os.path.join(OUT, "pipe_%s.png" % w)
    C.render(path)
    from PIL import Image
    im = Image.open(path).convert("RGBA")
    im.crop((PIPE_PX, 0, PIPE_PX * 2, PIPE_H)).save(path, optimize=True)
    return PIPE_PX, PIPE_H, (0, PIPE_H / 2)


def save_meta(name, w, h, a):
    lock = open(META + ".lock", "w")
    fcntl.flock(lock, fcntl.LOCK_EX)
    d = {}
    if os.path.exists(META):
        with open(META) as f:
            d = json.load(f)
    d[name] = {"w": w, "h": h, "anchor": [round(a[0], 2), round(a[1], 2)]}
    with open(META, "w", newline="\n") as f:
        json.dump(d, f, indent=1, sort_keys=True)
        f.write("\n")
    lock.close()


def jobs():
    out = [("pump_" + s, lambda mb, M, s=s: pump(mb, M, s)) for s in ("off", "on", "flat")]
    for i in range(5):
        out.append(("battery_%d" % i, lambda mb, M, i=i: battery(mb, M, i)))
        out.append(("bank_%d" % i, lambda mb, M, i=i: bank(mb, M, i)))
    out.append(("solar_panel", solar_panel))
    out.append(("stake", stake))
    out += [("tag_" + w, lambda mb, M, w=w: tag(mb, M, w)) for w in PAINT]
    out += [("pipe_" + w, None) for w in PAINT]
    return out


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    only = set(argv[argv.index("--only") + 1].split(",")) if "--only" in argv else None
    os.makedirs(OUT, exist_ok=True)
    for name, fn in jobs():
        if only and name not in only:
            continue
        C.reset()
        C.set_samples(48)
        M = mats()
        if fn is None:
            w, h, a = pipe(name[5:], M)
        else:
            mb = C.MB("Gear")
            fn(mb, M)
            mb.build()
            C.shadow_plane(*SHADOW)
            w, h, a = C.frame(shadow_rect=SHADOW, margin_px=8)
            C.render(os.path.join(OUT, name + ".png"))
        save_meta(name, w, h, a)
        print("[water]", name, w, h, flush=True)


if __name__ == "__main__":
    main()
