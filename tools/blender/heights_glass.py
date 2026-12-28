# heights_glass.py — the window-glass tiles that make each Heights landmark stand out.
#
#   blender --background --factory-startup --python tools/blender/heights_glass.py -- [only=stained]
#
# Renders one repeating tile per pattern into assets/heights2/glass/<pattern>.png. Each tile is real geometry
# (glass panes standing in a dark lead or steel bed) seen square-on, and its right edge meets its left. Most are pale,
# so data/heights_glass.json can tint one pattern many ways; "stained" and "facet" carry their own colours.
import math
import pathlib
import random
import sys

import bpy

OUT = pathlib.Path(__file__).resolve().parents[2] / "assets" / "heights2" / "glass"
PX = 512
PALE = (0.80, 0.82, 0.80)
LEAD = (0.018, 0.019, 0.022)


def material(name, rgb, rough=0.22):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    return m


_mats = {}


def glass(rgb, rng=None, spread=0.14):
    """A pane colour; every pane is a little lighter or darker than the next."""
    k = round(1 + rng.uniform(-spread, spread), 2) if rng else 1
    key = tuple(round(min(1, c * k), 3) for c in rgb)
    if key not in _mats:
        _mats[key] = material("glass", key)
    return _mats[key]


def pane(poly, mat, gap=0.012, thick=0.03):
    """A pillowed pane, pulled in from its outline so the lead shows round it."""
    n = len(poly)
    cx, cy = sum(p[0] for p in poly) / n, sum(p[1] for p in poly) / n
    r = min(math.dist((cx, cy), ((poly[i][0] + poly[i - 1][0]) / 2, (poly[i][1] + poly[i - 1][1]) / 2)) for i in range(n))

    def ring(inset, z):
        k = max(0.05, 1 - inset / r)
        return [(cx + (x - cx) * k, cy + (y - cy) * k, z) for x, y in poly]
    v = ring(gap, 0) + ring(gap, thick * 0.6) + ring(gap + 0.012, thick) + [(cx, cy, thick * 1.25)]
    f = [(k * n + i, k * n + (i + 1) % n, (k + 1) * n + (i + 1) % n, (k + 1) * n + i) for k in (0, 1) for i in range(n)]
    f += [(2 * n + i, 2 * n + (i + 1) % n, 3 * n) for i in range(n)]
    me = bpy.data.meshes.new("pane")
    me.from_pydata(v, [], f)
    me.materials.append(mat)
    bpy.context.collection.objects.link(bpy.data.objects.new("pane", me))


def dome(x, y, r, mat, h=0.35):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, radius=r, location=(x, y, 0))
    o = bpy.context.object
    o.scale.z = h
    o.data.materials.append(mat)
    bpy.ops.object.shade_smooth()


def bed(rgb, rough=0.55):
    bpy.ops.mesh.primitive_plane_add(size=6, location=(0.5, 0.5, 0))
    bpy.context.object.data.materials.append(material("bed", rgb, rough))


def around(w=1.0, h=1.0):
    """The tile and its eight neighbours, so shadows and halves wrap."""
    return [(i * w, j * h) for i in (-1, 0, 1) for j in (-1, 0, 1)]


def repeat(polys, w=1.0, h=1.0, gap=0.012):
    for poly, mat in polys:
        for dx, dy in around(w, h):
            q = [(x + dx, y + dy) for x, y in poly]
            if max(p[0] for p in q) > -0.1 and min(p[0] for p in q) < w + 0.1 and max(p[1] for p in q) > -0.1 and min(p[1] for p in q) < h + 0.1:
                pane(q, mat, gap)


# ── the patterns: each builds one tile and returns its (width, height) ───────
def diamond(rng):
    bed(LEAD)
    a, b = 1 / 4, 1 / 3
    repeat([([(x, y - b / 2), (x + a / 2, y), (x, y + b / 2), (x - a / 2, y)], glass(PALE, rng))
            for j in range(6) for i in range(4) for x, y in [(i * a + (j % 2) * a / 2, j * b / 2)]])
    return 1, 1


def honeycomb(rng):
    bed(LEAD)
    s = 1 / (3 * math.sqrt(3))
    w, h = math.sqrt(3) * s, 6 * s
    repeat([([(x + s * math.sin(k * math.pi / 3), y + s * math.cos(k * math.pi / 3)) for k in range(6)], glass(PALE, rng, 0.2))
            for j in range(4) for i in range(3) for x, y in [(i * w + (j % 2) * w / 2, j * 1.5 * s)]], 1, h)
    return 1, h


def fluted(rng):
    bed(LEAD)
    for i in range(-2, 13):
        bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=0.05, depth=4, location=(i / 10 + 0.05, 0.5, 0), rotation=(math.pi / 2, 0, 0))
        o = bpy.context.object
        o.data.materials.append(glass(PALE))
        bpy.ops.object.shade_smooth()
    return 1, 1


def block(rng):
    bed((0.55, 0.56, 0.55))
    for i in range(4):
        for j in range(4):
            g = glass(PALE, rng, 0.1)
            x, y = i / 4, j / 4
            repeat([([(x, y), (x + .25, y), (x + .25, y + .25), (x, y + .25)], g)], gap=0.014)
            for dx, dy in around():
                if -0.1 < x + dx + .125 < 1.1 and -0.1 < y + dy + .125 < 1.1:
                    dome(x + dx + .125, y + dy + .125, 0.075, g, 0.8)
    return 1, 1


def wire(rng):
    """Factory sash: steel bars, and thin wire caught in every pane."""
    bed(LEAD)
    repeat([([(i / 3, j / 2), ((i + 1) / 3, j / 2), ((i + 1) / 3, (j + 1) / 2), (i / 3, (j + 1) / 2)], glass(PALE, rng, 0.28))
            for i in range(3) for j in range(2)], gap=0.016)
    m = material("wire", (0.03, 0.03, 0.03), 0.4)
    for k in range(-14, 28):
        for s in (1, -1):
            bpy.ops.mesh.primitive_cube_add(size=1, location=(k / 12 + 0.5 * s, 0.5, 0.045), rotation=(0, 0, s * math.pi / 4))
            o = bpy.context.object
            o.scale = (4, 0.0035, 0.004)
            o.data.materials.append(m)
    return 1, 1


def bullseye(rng):
    """Round crown-glass panes, like bottle ends set in lead."""
    bed(LEAD)
    for i in range(4):
        for j in range(4):
            g = glass(PALE, rng)
            for dx, dy in around():
                x, y = i / 4 + dx + .125, j / 4 + dy + .125
                if -0.2 < x < 1.2 and -0.2 < y < 1.2:
                    dome(x, y, 0.112, g, 0.22)
                    dome(x, y, 0.028, g, 1.6)
                    bpy.ops.mesh.primitive_torus_add(location=(x, y, 0.018), major_radius=0.07, minor_radius=0.008)
                    bpy.context.object.data.materials.append(g)
    repeat([([(x + .045 * math.cos(a), y + .045 * math.sin(a)) for a in (0, math.pi / 2, math.pi, 3 * math.pi / 2)], glass(PALE, rng))
            for i in range(4) for j in range(4) for x, y in [(i / 4, j / 4)]], gap=0.008)
    return 1, 1


def scallop(rng):
    """Art-deco fans, each row lapping the one above."""
    bed(LEAD)
    for j in range(-2, 7):
        for i in range(-2, 6):
            x, y = i / 3 + (j % 2) / 6, j / 6 + 0.02
            for k, r in enumerate((0.158, 0.112, 0.066)):
                c = 1.0 - 0.17 * k
                bpy.ops.mesh.primitive_cylinder_add(vertices=64, radius=r, depth=0.02, location=(x, y, 0.3 - 0.03 * j + 0.012 * k))
                bpy.context.object.data.materials.append(glass([v * c for v in PALE]))
                bpy.ops.mesh.primitive_torus_add(location=(x, y, 0.31 - 0.03 * j + 0.012 * k), major_radius=r, minor_radius=0.006, major_segments=64)
                bpy.context.object.data.materials.append(material("came", LEAD, 0.4))
    return 1, 1


def bubble(rng):
    """Seeded glass, full of bubbles."""
    bpy.ops.mesh.primitive_plane_add(size=6, location=(0.5, 0.5, 0))
    bpy.context.object.data.materials.append(glass([v * 0.62 for v in PALE]))
    got = []
    while len(got) < 60:
        r = rng.choice((0.014, 0.02, 0.03, 0.05, 0.07))
        x, y = rng.random(), rng.random()
        if all(math.hypot(min(abs(x - a), 1 - abs(x - a)), min(abs(y - b), 1 - abs(y - b))) > r + c + 0.008 for a, b, c in got):
            got.append((x, y, r))
    for x, y, r in got:
        for dx, dy in around():
            if -0.1 < x + dx < 1.1 and -0.1 < y + dy < 1.1:
                dome(x + dx, y + dy, r, glass(PALE), 0.7)
    return 1, 1


RUBY, COBALT, GOLD, GREEN, VIOLET, ROSE = ((.62, .03, .05), (.03, .12, .62), (.90, .52, .06), (.05, .42, .16), (.32, .08, .50), (.85, .30, .36))


def stained(rng):
    """A rose window: gold heart, ruby and cobalt petals, green and violet corners."""
    bed(LEAD)

    def arc(r0, r1, a0, a1, n=8):
        p = [(.5 + r1 * math.cos(a0 + (a1 - a0) * k / n), .5 + r1 * math.sin(a0 + (a1 - a0) * k / n)) for k in range(n + 1)]
        return p + [(.5 + r0 * math.cos(a1 + (a0 - a1) * k / n), .5 + r0 * math.sin(a1 + (a0 - a1) * k / n)) for k in range(n + 1)]
    t = math.tau
    polys = [([(.5 + .1 * math.cos(k * t / 24), .5 + .1 * math.sin(k * t / 24)) for k in range(24)], glass(GOLD, rng))]
    for k in range(8):
        polys.append((arc(.1, .29, k * t / 8, (k + 1) * t / 8), glass((RUBY, COBALT)[k % 2], rng)))
    for k in range(16):
        polys.append((arc(.29, .42, k * t / 16, (k + 1) * t / 16, 4), glass((GOLD, ROSE, GREEN, VIOLET)[k % 4], rng)))
    for q in range(4):                              # what's left between the wheel and the square
        a0 = q * t / 4
        for s in range(2):
            b0 = a0 + s * t / 8
            curve = [(.5 + .42 * math.cos(b0 + t / 8 * k / 6), .5 + .42 * math.sin(b0 + t / 8 * k / 6)) for k in range(7)]
            c, e = curve[0], curve[-1]

            def edge(p):
                m = max(abs(p[0] - .5), abs(p[1] - .5))
                return .5 + (p[0] - .5) * .5 / m, .5 + (p[1] - .5) * .5 / m
            polys.append((curve + [edge(e), edge(c)], glass((COBALT, GREEN)[(q + s) % 2], rng)))
    repeat(polys[:25], gap=0.009)
    repeat(polys[25:], gap=0.003)       # long thin corners: a little gap goes a long way
    return 1, 1


def facet(rng):
    """Dichroic triangles: teal, violet, rose and gold as the light moves."""
    bed(LEAD)
    cols = [(.10, .55, .62), (.35, .22, .72), (.85, .32, .55), (.92, .60, .22), (.20, .38, .78), (.55, .80, .70)]
    polys, last = [], None
    for j in range(4):
        for i in range(4):
            x, y, s = i / 4, j / 4, .25
            a, b, c, d = (x, y), (x + s, y), (x + s, y + s), (x, y + s)
            for tri in ((a, b, c), (a, c, d)) if (i + j) % 2 else ((a, b, d), (b, c, d)):
                last = rng.choice([k for k in cols if k != last])
                polys.append((list(tri), glass(last, rng)))
    repeat(polys, gap=0.008)
    return 1, 1


PATTERNS = {f.__name__: f for f in (diamond, honeycomb, fluted, block, wire, bullseye, scallop, bubble, stained, facet)}


def render(name):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _mats.clear()
    w, h = PATTERNS[name](random.Random(name))
    sc = bpy.context.scene
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = max(w, h)
    cam.location = (w / 2, h / 2, 5)
    sc.collection.objects.link(cam)
    sc.camera = cam
    for rgb, e, rot in (((1, .95, .86), 2.6, (.55, -.5, 0)), ((.75, .86, 1), 1.0, (-.6, .6, 0))):     # warm key, cool fill
        s = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
        s.data.color, s.data.energy, s.data.angle, s.rotation_euler = rgb, e, .2, rot
        sc.collection.objects.link(s)
    sc.world = bpy.data.worlds.new("w")
    sc.world.use_nodes = True
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (.60, .66, .74, 1)
    sc.world.node_tree.nodes["Background"].inputs[1].default_value = .6
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 48
    sc.view_settings.view_transform = "Standard"
    sc.render.resolution_x = PX
    sc.render.resolution_y = round(PX * h / w)
    sc.render.image_settings.color_mode = "RGB"
    sc.render.filepath = str(OUT / f"{name}.png")
    bpy.ops.render.render(write_still=True)


args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
only = [a[5:] for a in args if a.startswith("only=")]
OUT.mkdir(parents=True, exist_ok=True)
for pattern in PATTERNS:
    if not only or pattern in only:
        render(pattern)
