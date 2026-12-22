"""The 5 CUP trophies, three designs each (a, b, c). Real 3D: x right, y away, z up. Front is -y."""
from kit import *
import kit
OUT = json.load(open(f'{HERE}/outlines.json'))
SLAB, ROMAN, SPOOK, WEST, GOTH, BLOCK = 'alfa-slab-one', 'cinzel', 'creepster', 'rye', 'cinzel-decorative', 'bungee'
D = {}
def design(slug, letter, title, blurb):
    def w(fn): D[f'{slug}_{letter}'] = (fn, title, blurb); return fn
    return w
RED, WHITE, NAVY = '#c8202f', '#fbf6ea', '#1d3a78'
def pol(r, a, z): return (r * cos(a), r * sin(a), z)          # a = -pi/2 is the front
def at(o, x=0, y=0, z=0, rz=0): return place(o, (x, y, z), (0, 0, rz))
def flat(g, z0, z1, mat, bevel=.015): return plate(g, z0, z1, mat, bevel, stand=False)     # lies on the ground
def base(name, wood='#4a2a18/wood', metal='gold', font=SLAB, r=.78, h=.42, col=None, w=1.0, size=.13):
    """Round stepped plinth with a name plate; its top is at z = 0."""
    lathe([(r + .1, -h), (r + .1, -h + .1), (r + .02, -h + .13), (r, -h + .15), (r - .02, -.07), (r - .1, -.02), (r - .1, 0)], wood, smooth=1)
    lathe([(r + .125, -h), (r + .125, -h + .045)], metal, smooth=0); lathe([(r - .06, -.035), (r - .02, -.035), (r - .02, 0), (r - .06, .012)], metal, smooth=0, cap=False)
    g = text(name, font, size, w); b = rnd(box(g.bounds[0] - .09, -.115, g.bounds[2] + .09, .115), .035); z = -h / 2 - .005
    wrap(A.translate(b, 0, z), r + .015, .03, metal, bulge=0); wrap(A.translate(g, 0, z), r + .015, .04, col or '#2a1810', step=.03, foot=.025)
def square_base(name, wood, metal='gold', font=SLAB, w=1.7, h=.42, col='#2a1810', size=.14):
    flat(box(-w / 2 - .08, -w / 2 - .08, w / 2 + .08, w / 2 + .08), -h, -h + .11, wood, .025); flat(box(-w / 2, -w / 2, w / 2, w / 2), -h + .1, 0, wood, .03)
    g = text(name, font, size, w - .3); b = rnd(box(g.bounds[0] - .08, -.11, g.bounds[2] + .08, .11), .03); z = -h / 2 + .05
    at(plate(b, 0, .05, metal, .012), 0, -w / 2 + .015, z); at(plate(g, .04, .075, col, .006), 0, -w / 2 + .015, z)
def handles(pts, r, mat):
    for sx in (-1, 1): tube([(sx * x, 0, z) for x, z in pts], r, mat)
def foam(r, z, mat='#fff6e2', n=11, big=.2, seed=1):
    rng = np.random.default_rng(seed); lathe([(r, z - .03), (r * .98, z + .06), (r * .6, z + .14), (0, z + .17)], mat, n=40)
    for i in range(n): a = tau * i / n; q = big * rng.uniform(.75, 1.1); ball(pol(r - q * .55, a, z + .05), (q, q, q * .85), mat, 16)
    for i in range(n // 2): a = tau * i / (n // 2) + .3; q = big * rng.uniform(.9, 1.25); ball(pol(r * .42, a, z + .16), (q, q, q * .8), mat, 16)
def up_star(z, r, mat, th=.09, n=5, k=.42):
    """A faceted barn star standing up."""
    P = [((r if i % 2 == 0 else r * k) * sin(pi * i / n), 0, z + (r if i % 2 == 0 else r * k) * cos(pi * i / n)) for i in range(2 * n)]
    V = P + [(0, -th * 2, z), (0, th * 2, z)]; m = 2 * n; F = [((i + 1) % m, i, m) for i in range(m)] + [(i, (i + 1) % m, m + 1) for i in range(m)]
    return obj(V, F, mat, smooth=False)
def ring_text(s, font, size, rfn, z, h, mat, w=None, turn=0): return wrap(A.translate(text(s, font, size, w), 0, z), rfn, h, mat, step=.04, turn=turn, foot=h - .035)

# ───────── Brew Town USA: small-town main street pride ─────────
@design('brew_town_usa', 'a', 'Stars & stripes cup', 'A classic loving cup in red and white stripes, a starry blue band and a star on the lid.')
def _():
    base('BREW TOWN USA', '#1b2c55', w=1.25)
    B = [(.62, 0), (.6, .07), (.3, .16), (.13, .34), (.12, .5), (.2, .6), (.13, .68), (.16, .78), (.5, 1.0), (.7, 1.32), (.76, 1.75), (.78, 2.15), (.86, 2.22), (.86, 2.27)]; lathe(B, 'gold'); R = radius_at(B)
    n = 20
    for i in range(n):
        a = tau * i / n; F = 8; zs = np.linspace(.99, 1.68, 12); r0 = R(1.335)
        hw = pi / n * .97; g = Polygon([(-hw * r0, zs[0]), (hw * r0, zs[0]), (hw * r0, zs[-1]), (-hw * r0, zs[-1])]); wrap(g, R, .022, RED if i % 2 else WHITE, step=.09, turn=a)
    q = .775; wrap(box(-pi * q + .001, 1.74, pi * q - .001, 2.12), R, .02, NAVY, step=.1)
    for i in range(14): wrap(A.translate(star(5, .13, .42), 0, 1.93), R, .05, WHITE, step=.04, turn=tau * i / 14)
    lathe([(R(1.71) + .035, 1.68), (R(1.71) + .05, 1.71), (R(1.71) + .035, 1.74)], 'gold', cap=False)
    handles([(.7, 1.98), (1.0, 2.2), (1.28, 1.98), (1.22, 1.55), (.95, 1.22), (.6, 1.16)], [.05, .06, .07, .07, .06, .05], 'gold')
    lathe([(.86, 2.27), (.78, 2.32), (.5, 2.44), (.2, 2.52), (.07, 2.58), (.07, 2.66), (.0, 2.68)], 'gold'); up_star(2.79, .32, 'whitegold')
@design('brew_town_usa', 'b', 'Water tower', "A small-town water tower that says BREW TOWN, full of beer instead of water.")
def _():
    base('BREW TOWN USA', '#6fa04a/matte', w=1.25, metal='gold', h=.36)
    legs = [pi / 4 + pi / 2 * i for i in range(4)]
    for a in legs: tube([pol(.62, a, 0), pol(.46, a, 1.3)], .045, 'silver', smooth=False)
    for z, r in ((.45, .565), (.9, .51)):
        for i in range(4): tube([pol(r, legs[i], z), pol(r, legs[(i + 1) % 4], z)], .022, 'silver', smooth=False)
    for i in range(4):
        for (z0, r0), (z1, r1) in (((0, .62), (.45, .565)), ((.45, .565), (.9, .51)), ((.9, .51), (1.3, .46))): tube([pol(r0, legs[i], z0), pol(r1, legs[(i + 1) % 4], z1)], .012, 'silver', smooth=False); tube([pol(r0, legs[(i + 1) % 4], z0), pol(r1, legs[i], z1)], .012, 'silver', smooth=False)
    lathe([(.085, 0), (.085, 1.2), (.2, 1.28)], '#f0a52c', n=24); lathe([(.1, 1.22), (.5, 1.28), (.72, 1.42), (.74, 1.5)], RED, cap=False)
    lathe([(.74, 1.48), (.74, 2.18)], WHITE, smooth=0, cap=False); lathe([(.84, 1.45), (.84, 1.5), (.72, 1.5)], 'gold', smooth=0, cap=False)
    for i in range(18): a = tau * i / 18; tube([pol(.82, a, 1.5), pol(.82, a, 1.64)], .01, 'gold', smooth=False)
    tube([pol(.82, a, 1.64) for a in np.linspace(0, tau, 40, endpoint=False)], .014, 'gold', closed=True)
    for t in (0, pi): ring_text('BREW', SLAB, .2, .745, 1.98, .03, NAVY, 1.0, t); ring_text('TOWN', SLAB, .2, .745, 1.74, .03, NAVY, 1.0, t)
    for sx in (-1, 1): wrap(A.translate(star(5, .15, .42), 0, 1.86), .745, .03, RED, step=.05, turn=sx * pi / 2)
    lathe([(.75, 2.14), (.77, 2.18), (.75, 2.22)], NAVY, cap=False); foam(.72, 2.2, n=13, big=.19)
    rng = np.random.default_rng(3)
    for a, l in ((-2.5, .24), (-.62, .2), (.4, .22), (2.5, .16)): tube([pol(.74, a, 2.24), pol(.79, a, 2.12), pol(.78, a, 2.16 - l)], [.07, .075, .07], '#fff6e2'); ball(pol(.78, a, 2.16 - l), .075, '#fff6e2', 12)
    lathe([(.5, 2.5), (.46, 2.55), (.1, 2.82), (.05, 2.95), (0, 2.97)], RED); up_star(3.03, .2, 'gold')
    for x, y, s, c in ((-.45, -.42, .2, '#b5432e'), (.42, -.45, .18, '#e3b04b'), (.05, -.6, .16, '#4a86b8')):
        block((x, y, s * .45), (s, s, s * .9), c, .008); o = plate(Polygon([(-s * .65, 0), (s * .65, 0), (0, s * .55)]), -s * .62, s * .62, '#5a3322/wood', .008); at(o, x, y, s * .88)
        block((x, y - s * .5, s * .28), (s * .25, .02, s * .45), WHITE, .004)
@design('brew_town_usa', 'c', 'Main Street', 'A row of little brick shops with a giant golden beer mug rising behind them.')
def _():
    base('BREW TOWN USA', '#1b2c55', r=.98, w=1.3); lathe([(.86, 0), (.86, .04), (0, .05)], '#77a84d/matte', smooth=0); flat(ellipse(.72, .1, 0, -.68), .04, .06, '#6a6670/matte')
    # giant mug
    P = [(.58, .05), (.6, .1), (.56, .2), (.56, 1.78), (.6, 1.86), (.58, 1.92)]; L = lathe(P, 'gold'); at(L, 0, .2)
    for i in range(12):
        a = tau * i / 12; at(wrap(A.translate(rnd(box(-.1, .95, .1, 1.7), .09), 0, 0), .565, .015, '#ffb52e', step=.06, bulge=.05, turn=a), 0, .2)
    tube([(.52, .2, 1.68), (.95, .2, 1.74), (1.12, .2, 1.4), (1.08, .2, .95), (.85, .2, .72), (.52, .2, .8)], [.07, .08, .085, .085, .08, .07], 'gold')
    f0 = set(bpy.context.scene.objects); foam(.57, 1.92, n=11, big=.2)
    tube([(-.3, -.33, 1.98), (-.31, -.40, 1.8), (-.31, -.40, 1.62)], [.09, .1, .09], '#fff6e2'); ball((-.31, -.4, 1.6), .1, '#fff6e2', 14)
    for o in set(bpy.context.scene.objects) - f0:
        if o.name.startswith('part') and o.data.vertices[0].co.y > -9 and min(v.co.y for v in o.data.vertices) > -.75 and not min(v.co.z for v in o.data.vertices) < 1.65: at(o, 0, .2)
    # shops
    for x, w, h, c, r, k in ((-.62, .3, .5, '#b5432e', 'flat', 0), (-.29, .32, .68, '#e9b64e', 'gable', 1), (.05, .33, .58, '#3f7fae', 'flat', 2), (.38, .3, .74, '#c25a35', 'step', 3), (.67, .25, .48, '#5d9a6a', 'gable', 4)):
        y = -.42 + .18 * abs(x) ; H = h; block((x, y, .05 + H / 2), (w, .3, H), c, .012); fy = y - .15
        if r == 'flat': block((x, y, .05 + H + .02), (w + .05, .35, .06), WHITE, .012)
        elif r == 'gable': at(plate(Polygon([(-w * .58, 0), (w * .58, 0), (0, w * .55)]), -.17, .17, '#6b3a26/wood', .012), x, y, .05 + H)
        else: block((x, y, .05 + H + .03), (w + .04, .34, .07), WHITE, .01); block((x, y, .05 + H + .1), (w * .55, .3, .1), c, .01); block((x, y, .05 + H + .17), (w * .6, .33, .04), WHITE, .008)
        block((x, fy, .15), (w * .28, .02, .2), '#4a2412', .004)
        for sx in (-1, 1):
            block((x + sx * w * .3, fy, .17), (w * .22, .02, .12), '#ffe08a/glow', .004)
            for zz in ([.42] if H < .6 else [.42, .58]): block((x + sx * w * .22, fy, zz), (w * .2, .02, .09), '#ffe08a/glow', .004)
        aw = [RED, NAVY, '#d8501f', '#2f6d4b', RED][k]
        for j in range(5): o = block((0, 0, 0), (w / 5, .13, .02), WHITE if j % 2 else aw, .003); place(o, (x - w / 2 + w * (j + .5) / 5, fy - .05, .285), (.5, 0, 0))

# ───────── Stars & Steins Cup: the big all-American show ─────────
@design('stars_and_steins_cup', 'a', 'Eagle cup', 'A gold bald eagle spreading its wings over a tall silver cup with stars and stripes.')
def _():
    square_base('STARS & STEINS CUP', '#5a1620', w=1.55, size=.1)
    B = [(.6, 0), (.58, .06), (.25, .16), (.13, .35), (.22, .45), (.12, .55), (.18, .66), (.52, .86), (.62, 1.2), (.6, 1.6), (.68, 1.68), (.68, 1.73)]; lathe(B, 'silver'); R = radius_at(B)
    ring_text('STARS', SLAB, .17, R, 1.47, .04, NAVY, .82); ring_text('& STEINS', SLAB, .17, R, 1.22, .04, NAVY, .82)
    for i in range(7): wrap(A.translate(star(5, .085, .42), 0, 1.02), R, .045, RED if i % 2 else NAVY, step=.04, turn=(i - 3) * .3)
    for i in range(24): wrap(Polygon([(-.03, .62), (.03, .62), (.075, .92), (-.075, .92)]), R, .012, RED if i % 2 else WHITE, step=.06, turn=tau * i / 24)
    lathe([(.68, 1.73), (.6, 1.78), (.3, 1.88), (.2, 1.92)], 'gold')
    f = lambda X, Y, Z: smin(ell(X, Y, Z, (0, .02, 2.2), (.2, .19, .34)), ell(X, Y, Z, (0, -.02, 2.42), (.15, .14, .16)), .1); sdf(f, (-.3, -.3, 1.8), (.3, .35, 2.7), .03, 'golddark')
    g = lambda X, Y, Z: smin(ell(X, Y, Z, (.02, -.05, 2.6), (.13, .13, .14)), ell(X, Y, Z, (0, -.02, 2.47), (.14, .13, .12)), .08); sdf(g, (-.25, -.3, 2.25), (.3, .2, 2.85), .025, '#fffaf0')
    tube([(.06, -.15, 2.62), (.1, -.25, 2.61), (.115, -.3, 2.54), (.105, -.29, 2.49)], [.05, .045, .028, .008], '#f5a51d')
    for x in (-.055, .11): ball((x, -.155, 2.64), .024, '#1a1410', 10); 
    tube([(-.12, -.15, 2.69), (-.02, -.18, 2.665)], .014, '#fffaf0'); tube([(.16, -.13, 2.69), (.08, -.18, 2.665)], .014, '#fffaf0')
    for sx in (-1, 1):
        for row, (n, L0, L1, y, m, sp) in enumerate(((9, .62, .98, .06, 'golddark', 1), (8, .42, .66, .0, 'gold', .9), (6, .26, .38, -.05, 'whitegold', .8))):
            for i in range(n):
                t = i / (n - 1); px, pz = .12 + .68 * t * sp, 2.28 + .42 * sin(t * 1.9) * sp; a = -(178 - 118 * t); g = leaf(L0 + (L1 - L0) * t, .2)
                o = plate(mv(g, 0, 0, a), -.02, .02, m, .016); o = at(o, px, y - i * .004 + .1, pz)
                if sx < 0: place(o, s=(-1, 1, 1))
    for a in (-25, 0, 25): o = plate(mv(leaf(.42, .18), 0, 0, 180 + a), -.02, .02, 'whitegold', .015); at(o, 0, .18, 2.0)
    for sx in (-1, 1):
        for d in (-.05, 0, .05): tube([(sx * .1, -.08, 2.0), (sx * .1 + d, -.17, 1.93), (sx * .1 + d, -.2, 1.86)], .025, '#f5a51d')
@design('stars_and_steins_cup', 'b', 'Liberty torch', "Lady Liberty's green copper torch, with a flame in lager gold and amber.")
def _():
    # star-shaped fort base, like Liberty Island
    flat(star(11, 1.0, .8), -.42, -.28, '#b9a98a/matte', .02); flat(circ(.76), -.3, -.02, '#d8c9a6/matte', .03); flat(circ(.66), -.03, .02, 'gold', .01)
    ring_text('STARS & STEINS', SLAB, .13, .76, -.15, .035, NAVY, 1.25)
    H = [(.34, 0), (.34, .08), (.22, .16), (.17, .35), (.2, .8), (.25, 1.12), (.24, 1.18)]; lathe(H, 'patina', flute=lambda t, z: 1 + (.045 * cos(12 * t) if .18 < z < 1.1 else 0), n=96)
    for z in (.18, .64, 1.14): lathe([(.21 + z * .03, z - .04), (.27 + z * .03, z), (.21 + z * .03, z + .04)], 'gold', cap=False)
    lathe([(.24, 1.16), (.4, 1.26), (.62, 1.36), (.66, 1.44), (.62, 1.45)], 'patina')
    for i in range(16): a = tau * i / 16; tube([pol(.6, a, 1.44), pol(.62, a, 1.62)], .022, 'patina', smooth=False)
    tube([pol(.63, a, 1.63) for a in np.linspace(0, tau, 48, endpoint=False)], .035, 'patina', closed=True); lathe([(.3, 1.44), (.34, 1.7), (.42, 1.82), (.42, 1.86)], 'gold')
    def flame(X, Y, Z):
        d = np.full(X.shape, 9.)
        for px, py, ht, w, lean in ((0, 0, 1.25, .33, .10), (-.2, -.1, .78, .2, -.16), (.21, -.1, .9, .2, .16), (0, .2, .8, .22, .0), (.02, -.26, .62, .17, -.05)):
            t = np.clip((Z - 1.84) / ht, 0, 1); cx = px + lean * t + .09 * np.sin(t * 5.5 + px * 9) * t; cy = py * (1 - .5 * t)
            q = np.sqrt((X - cx) ** 2 + (Y - cy) ** 2) - w * (np.sin(np.clip(t * .86 + .14, 0, 1) ** .62 * pi)); d = smin(d, np.maximum(q * .8, Z - 1.84 - ht), .035)
        return np.maximum(d, 1.84 - Z)
    o = sdf(flame, (-.75, -.7, 1.8), (.75, .7, 3.2), .026, '#ff8a1c'); me = o.data; me.materials.append(M('#ffc233')); me.materials.append(M('#ffe88a'))
    ps = [bpy.data.objects.new('f', me.copy()) for _ in range(3)]                    # colour the flame hot at the bottom, orange at the tips
    import bmesh
    for k, f in enumerate(ps):
        bm = bmesh.new(); bm.from_mesh(me); zz = lambda c: (c.z - 1.84) + .12 * sin(c.x * 11) + .1 * cos(c.y * 9); band = lambda c: 2 if zz(c) < .26 else 1 if zz(c) < .6 else 0
        bmesh.ops.delete(bm, geom=[q for q in bm.faces if band(q.calc_center_median()) != k], context='FACES'); bm.to_mesh(f.data); bm.free(); f.data.materials.clear(); f.data.materials.append(M(['#f5661a', '#ff9d22', '#ffd24a'][k])); bpy.context.collection.objects.link(f)
    bpy.data.objects.remove(o)
@design('stars_and_steins_cup', 'c', 'Barn star', 'A giant faceted American barn star with a copper hop, on red, white and blue rings.')
def _():
    square_base('STARS & STEINS CUP', '#3a2114/wood', w=1.55, size=.1); z = 0
    for r, h, c in ((.66, .2, NAVY), (.55, .2, WHITE), (.44, .2, RED)): lathe([(r, z), (r, z + h - .03), (r - .03, z + h)], c, smooth=1); lathe([(r + .015, z), (r + .015, z + .03)], 'gold', smooth=0); z += h
    lathe([(.3, .6), (.16, .7), (.13, .82), (.2, .9)], 'gold'); C = 1.88
    up_star(C, 1.12, RED, .15).data.materials[0] = M(RED); V = []
    for i in range(10):                                                              # two-tone facets like a painted quilt star
        r0, r1 = (1.13, .475) if i % 2 == 0 else (.475, 1.13); a0, a1 = pi * i / 5, pi * (i + 1) / 5
        for sy in (-1, 1): V = [(r0 * sin(a0), sy * .012, C + r0 * cos(a0)), (r1 * sin(a1), sy * .012, C + r1 * cos(a1)), (0, sy * .33, C)]; obj(V, [(1, 0, 2) if sy < 0 else (0, 1, 2)], [RED, WHITE][i % 2] , smooth=False)
        tube([(r0 * sin(a0), 0, C + r0 * cos(a0)), (r1 * sin(a1), 0, C + r1 * cos(a1))], .035, 'gold', smooth=False)
    at(plate(circ(.44), .2, .36, 'gold', .03), 0, 0, C); at(plate(circ(.385), .35, .37, NAVY, .005), 0, 0, C); s0 = set(bpy.context.scene.objects); hop(0, -.06, .42, .37, 'copper', 'gold', rows=7)
    for o in set(bpy.context.scene.objects) - s0: at(o, 0, 0, C)
    g = text('STEINS', SLAB, .19, .84); at(plate(rnd(box(-.5, -.15, .5, .15), .04), .3, .42, 'gold', .02), 0, 0, 1.12); at(plate(g, .41, .47, NAVY, .01), 0, 0, 1.12)

# ───────── Continental Beer Cup ─────────
def on_globe(ps, R, c, mat, h=.03):
    for p in ps:
        p, V, T, rings = tri(p, 5)
        if not len(T): continue
        f = lambda lo, la, r: (c[0] + r * cos(math.radians(la)) * sin(math.radians(lo + 35)), c[1] - r * cos(math.radians(la)) * cos(math.radians(lo + 35)), c[2] + r * sin(math.radians(la)))
        n = len(V); W = [f(x, y, R + h) for x, y in V] + [f(x, y, R - .02) for x, y in V[:rings[-1][0] + rings[-1][1]]]; F = [tuple(t) for t in T]
        for s, k in rings:
            for i in range(k): a, b = s + i, s + (i + 1) % k; F.append((b, a, a + n, b + n))
        obj(W, F, mat).data.set_sharp_from_angle(angle=.7)
LAND = [shape(g).buffer(0) for g in OUT['land']]
def land(): return [q for p in LAND for q in polys(p.intersection(box(-179.5, -58, 179.5, 82)))]
@design('continental_beer_cup', 'a', 'World cup of beer', 'A blue globe with raised gold continents, held up by three hop vines.')
def _():
    base('CONTINENTAL BEER CUP', '#123a4a', w=1.45, size=.115); lathe([(.6, 0), (.58, .07), (.34, .16), (.26, .24)], 'gold'); C = (0, 0, 2.05); R = .78
    for k in range(3):
        a0 = -pi / 2 + tau * k / 3 + .5; P = [pol(r, a0 + tw, z) for r, tw, z in ((.24, 0, .16), (.16, .5, .5), (.14, 1.1, .85), (.35, 1.6, 1.12), (.72, 2.0, 1.5), (.9, 2.25, 1.95), (.92, 2.45, 2.3))]; tube(P, [.09, .085, .075, .07, .06, .045, .03], 'gold')
        L = [Vector(q) for q in P]; on = lambda i, f: L[i].lerp(L[i + 1], f)
        for i, f, sz in ((1, .3, .24), (3, .4, .3), (5, .1, .28)):
            q = on(i, f); a = math.atan2(q.y, q.x); o = puff(mv(hopleaf(sz), 0, 0, 180 if i < 2 else 20), 0, .05, '#5fae45', step=.03); place(o, (q.x - .01 * cos(a), q.y - .01 * sin(a), q.z), (0, 0, a + pi / 2))
        q = on(4, .1); a = math.atan2(q.y, q.x); s0 = set(bpy.context.scene.objects); hop(0, -.12, .27, 0, '#a4d24e', leaves=False)
        for o in list(set(bpy.context.scene.objects) - s0): place(o, (q.x + .07 * cos(a), q.y + .07 * sin(a), q.z), (0, 0, a + pi / 2))
    ball(C, R, '#1c74b8', 64); on_globe(land(), R, C, 'gold')
    for la in (0, ): tube([(C[0] + (R + .005) * cos(t), C[1] + (R + .005) * sin(t), C[2]) for t in np.linspace(0, tau, 64, endpoint=False)], .009, 'whitegold', closed=True)
    lathe([(.3, 2.78), (.22, 2.86), (.1, 2.9), (.08, 2.95)], 'gold'); lathe([(.17, 2.93), (.17, 2.97), (.16, 3.0), (.23, 3.36)], '#ffb52e', smooth=0); lathe([(.185, 2.92), (.185, 2.99)], 'whitegold', smooth=0); foam(.24, 3.37, n=7, big=.12)
@design('continental_beer_cup', 'b', 'Big ears', 'A big-handled silver champions cup ringed with the flags of beer countries.')
def _():
    base('CONTINENTAL BEER CUP', '#16335c', 'silver', w=1.45, size=.115)
    B = [(.56, 0), (.54, .06), (.28, .15), (.17, .3), (.16, .42), (.3, .6), (.58, .9), (.74, 1.3), (.76, 1.65), (.66, 1.95), (.6, 2.2), (.68, 2.45), (.82, 2.6), (.84, 2.64), (.78, 2.62), (.6, 2.4), (0, 2.38)]; lathe(B, 'silver', cap=False); R = radius_at(B[:-3])
    for sx in (-1, 1): tube([(sx * x, 0, z) for x, z in ((.58, .92), (.95, .95), (1.3, 1.3), (1.42, 1.85), (1.3, 2.4), (1.02, 2.62), (.78, 2.5), (.66, 2.3))], [.05, .07, .08, .08, .08, .07, .06, .05], 'silver')
    for z in (1.17, 1.67): lathe([(R(z) + .005, z - .03), (R(z) + .035, z), (R(z) + .005, z + .03)], 'gold', cap=False)
    V3 = lambda *c: ('v', c); H3 = lambda *c: ('h', c); K, Y, B2 = '#1e1a1a', '#ffce2b', '#2450a0'
    flags = [H3(K, '#dd1f26', Y), V3(K, Y, '#e8303a'), 'cz', V3('#169b52', WHITE, '#ff8a3a'), 'us', V3('#0b7a4b', WHITE, '#d2203a'), H3('#d8232e', WHITE, B2), V3(B2, WHITE, '#e8303a'), 'dk', H3('#d8232e', WHITE, '#d8232e'), V3('#11924c', WHITE, '#d2203a'), 'ca']
    n = len(flags); fw, fh = .33, .36; z0 = 1.24
    for i, f in enumerate(flags):
        t = tau * (i - 4) / n; b = box(-fw / 2, z0, fw / 2, z0 + fh); wrap(b.buffer(.018, join_style=2), R, .012, 'gold', step=.08, turn=t); W = lambda g, c, h=.024: wrap(g.intersection(b), R, h, c, step=.07, turn=t)
        if isinstance(f, tuple):
            for j, c in enumerate(f[1]): W(box(-fw / 2 + fw * j / 3, z0, -fw / 2 + fw * (j + 1) / 3, z0 + fh) if f[0] == 'v' else box(-fw, z0 + fh * (2 - j) / 3, fw, z0 + fh * (3 - j) / 3), c)
        elif f == 'cz': W(box(-1, z0 + fh / 2, 1, 9), WHITE); W(box(-1, 0, 1, z0 + fh / 2), '#d7141a'); W(Polygon([(-fw / 2, z0), (0, z0 + fh / 2), (-fw / 2, z0 + fh)]), '#11457e', .032)
        elif f == 'us':
            for j in range(7): W(box(-1, z0 + fh * j / 7, 1, z0 + fh * (j + 1) / 7), RED if j % 2 == 0 else WHITE)
            W(box(-1, z0 + fh * 3 / 7, -.01, 9), NAVY, .032); W(A.translate(star(5, .06, .42), -.088, z0 + fh * .71), WHITE, .042)
        elif f == 'dk': W(b, '#d0142c'); W(union([box(-1, z0 + fh * .43, 1, z0 + fh * .57), box(-.08, 0, -.03, 9)]), WHITE, .032)
        else:
            W(b, WHITE); W(union([box(-1, 0, -fw / 4, 9), box(fw / 4, 0, 1, 9)]), '#d8232e', .032); W(A.translate(leaf(.2, .16).union(mv(leaf(.12, .09), 0, .06, 60)).union(mv(leaf(.12, .09), 0, .06, -60)), 0, z0 + .08), '#d8232e', .032)
    ring_text('CHAMPION', ROMAN, .13, R, 1.93, .025, 'gold', .85); lathe([(.62, 2.4), (.6, 2.46)], '#ffb52e', n=48); foam(.62, 2.46, n=12, big=.18)
@design('continental_beer_cup', 'c', 'Compass & rings', 'A gold armillary sphere turning around a glass of beer, on a compass-rose base.')
def _():
    base('CONTINENTAL BEER CUP', '#1a4a50', w=1.45, size=.115); flat(circ(.66), 0, .02, '#f3e7c8', .004)
    for i in range(4): flat(A.rotate(Polygon([(0, .6), (.09, .1), (-.09, .1)]), 45 + 90 * i, origin=(0, 0)), .01, .04, 'golddark', .006)
    for i in range(4): flat(A.rotate(Polygon([(0, .66), (.12, .1), (0, 0), (-.12, .1)]), 90 * i, origin=(0, 0)), .02, .06, '#c8372d' if i == 2 else 'gold', .01)
    lathe([(.24, .04), (.2, .12), (.1, .24), (.09, .42), (.17, .52), (.1, .6), (.09, .72), (.14, .8)], 'gold'); C = (0, 0, 1.78)
    G = [(.2, 1.12), (.2, 1.16), (.05, 1.22), (.045, 1.4), (.2, 1.52), (.36, 1.75), (.36, 1.98), (.3, 2.16)]; lathe([(.03, .76), (.03, 1.12)], 'gold', smooth=0); lathe(G, 'whitegold'); G2 = radius_at(G); lathe([(G2(z) + .012, z) for z in np.linspace(1.56, 2.08, 9)], '#ffb52e', smooth=0, cap=False); foam(.3, 2.16, n=8, big=.13)
    from mathutils import Euler
    def hoop(R, w, th, rot, mat):
        P = [(R - th, -w), (R, -w), (R, w), (R - th, w), (R - th, -w)]; o = lathe([(r, z) for r, z in P], mat, n=96, smooth=0, cap=False); place(o, C, rot); return o
    hoop(1.0, .045, .05, (pi / 2, 0, .35), 'gold'); hoop(.93, .035, .04, (pi / 2, 0, .35 + pi / 2), 'golddark'); hoop(.87, .1, .03, (.41, .1, 0), '#1c74b8'); hoop(.875, .014, .04, (.41, .1, 0), 'whitegold'); hoop(1.06, .05, .05, (0, 0, 0), 'gold')
    for i in range(12):
        a = tau * i / 12; o = up_star(0, .07, 'whitegold', .02); T = Euler((.41, .1, 0)).to_matrix().to_4x4(); o.data.transform(Matrix.Translation(C) @ T @ Matrix.Translation(pol(.89, a, 0)) @ Matrix.Rotation(a + pi / 2, 4, 'Z'))
    lathe([(.09, 2.76), (.12, 2.82), (.04, 2.88), (.0, 3.02)], 'gold')
    for i in range(4): a = pi / 4 + pi / 2 * i; tube([pol(.13, a, .76), pol(.6, a, .9), pol(1.0, a, 1.35), pol(1.04, a, 1.76)], .035, 'gold')

# ───────── Midnight Malt Cup: dark beers only ─────────
PURP = '#7b2fd0'
def stout_top(r, z): lathe([(r, z), (r * .7, z + .015), (0, z + .02)], '#1a0c08', n=48, cap=False)
def bubbles(r, z, n, mats, seed=2, big=.14):
    q = np.random.default_rng(seed)
    for i in range(n): a = q.uniform(0, tau); s = q.uniform(.4, 1) * big; d = q.uniform(0, r - s * .8); ball(pol(d, a, z + s * .45 + (r - d) * .25), s, mats[i % len(mats)], 16)
@design('midnight_malt_cup', 'a', 'Skull chalice', 'A silver skull brimming with stout, eyes glowing purple.')
def _():
    base('MIDNIGHT MALT CUP', '#17131d', 'silver', GOTH, w=1.4)
    lathe([(.62, 0), (.6, .06), (.32, .14), (.14, .32), (.13, .42), (.25, .52), (.13, .62), (.15, .8), (.3, .95)], 'black'); lathe([(.18, .46), (.27, .52), (.18, .58)], 'silver', cap=False)
    for i in range(6): ball(pol(.255, -pi / 2 + tau * i / 6, .52), .05, PURP, 12)
    def sk(X, Y, Z):
        X = np.abs(X); d = ell(X, Y, Z, (0, .06, 1.75), (.66, .74, .66)); d = smin(d, ell(X, Y, Z, (0, -.28, 1.36), (.42, .38, .34)), .14); d = smin(d, ell(X, Y, Z, (.4, -.36, 1.45), (.17, .2, .12)), .1); d = smin(d, ell(X, Y, Z, (.24, -.52, 1.86), (.26, .16, .1)), .1)
        d = smin(d, ell(X, Y, Z, (0, -.32, 1.1), (.34, .3, .18)), .1); d = smax(d, -ell(X, Y, Z, (.25, -.68, 1.63), (.185, .3, .165)), .05); d = smax(d, -(np.maximum(np.maximum((X * 1.0 - (.12 - (Z - 1.36) * .55)), np.abs(Z - 1.44) - .1), Y + .3)), .03)
        d = smax(d, -ell(X, Y, Z, (.62, -.1, 1.25), (.2, .3, .2)), .06); d = np.maximum(d, Z - 2.13); return np.maximum(d, -ell(X, Y, Z, (0, .06, 2.2), (.5, .56, .4)))
    sdf(sk, (-.8, -.95, .85), (.8, .95, 2.4), .028, 'silver')
    for x in np.linspace(-.24, .24, 6):
        y = -.665 + .55 * x * x; puff(mv(rnd(box(-.038, -.075, .038, .075), .03), 0, 0), 0, .04, '#fff4dc', step=.02); o = bpy.context.scene.objects[-1]; at(o, x, y, 1.215, x * 1.3); o = puff(rnd(box(-.036, -.06, .036, .06), .03), 0, .04, '#f1e2bf', step=.02); at(o, x, y + .045, 1.065, x * 1.3)
    for sx in (-1, 1): ball((sx * .25, -.44, 1.63), .12, '#b05cff/glow', 18)
    lathe([(.575, 2.1), (.62, 2.13), (.6, 2.17), (.54, 2.15)], 'gold', cap=False); T = [o for o in bpy.context.scene.objects][-1]; place(T, (0, .06, 0), s=(1, 1.12, 1)); foam(.52, 2.12, '#e0c196', n=10, big=.18); at([o for o in bpy.context.scene.objects if o.data.materials[0].name == '#e0c196'], 0, .06)
    tube([(-.42, -.32, 2.2), (-.47, -.44, 2.1), (-.46, -.47, 1.98)], [.07, .075, .06], '#e0c196'); ball((-.46, -.47, 1.96), .065, '#e0c196', 12)
@design('midnight_malt_cup', 'b', 'Serpent goblet', 'A black goblet with purple gems and a silver snake coiled around its stem.')
def _():
    base('MIDNIGHT MALT CUP', '#17131d', 'silver', GOTH, w=1.4)
    B = [(.6, 0), (.58, .07), (.3, .17), (.13, .4), (.11, .8), (.13, 1.1), (.3, 1.25), (.58, 1.5), (.7, 1.9), (.68, 2.3), (.72, 2.42), (.72, 2.46), (.64, 2.44), (.6, 2.36)]; lathe(B, 'black', cap=False); R = radius_at(B[:-2])
    for z, w in ((2.4, .05), (1.62, .03)): lathe([(R(z), z - w), (R(z) + .035, z), (R(z), z + w)], 'silver', cap=False)
    for i in range(8):
        t = tau * i / 8; wrap(A.translate(ellipse(.13, .21), 0, 2.02), R, .03, 'silver', step=.05, bulge=.02, turn=t); wrap(A.translate(ellipse(.09, .165), 0, 2.02), R, .05, PURP, step=.03, bulge=.05, turn=t)
        wrap(A.translate(mv(crescent(.07), 0, 0, 0), 0, 1.72), R, .03, 'silver', step=.03, turn=t + pi / 8)
    P, Q = [], []; N = 74
    for i in range(N):
        t = i / (N - 1); z = .13 + 1.02 * t; ra = .14 * min(1, .1 + t * 1.8); r = R(z) + ra * .85; a = -pi / 2 + .75 - (1 - t) * tau * 2.6; P.append(pol(r, a, z)); Q.append(ra)
    e = -pi / 2; P += [pol(.52, e + .85, 1.2), pol(.78, e + .55, 1.2), pol(.92, e + .22, 1.3), pol(.9, e + .02, 1.46)]; Q += [.135, .125, .115, .11]; tube(P, Q, 'silver', res=5)
    for i in range(6, N, 3): q = Vector(P[i]); o = q.normalized(); k = Vector((q.x, q.y, 0)).normalized() * Q[i] * .92; ball(q + k, (Q[i] * .38,) * 3, PURP, 8)
    hx, hy, hz = P[-1]; hd = lambda X, Y, Z: smin(ell(X, Y, Z, (hx, hy - .1, hz + .07), (.2, .24, .13)), ell(X, Y, Z, (hx, hy - .3, hz + .03), (.125, .16, .09)), .08); sdf(hd, (hx - .3, hy - .55, hz - .2), (hx + .3, hy + .25, hz + .3), .02, 'silver')
    for sx in (-1, 1): ball((hx + sx * .12, hy - .24, hz + .13), .05, '#b05cff/glow', 14)
    tube([(hx, hy - .43, hz), (hx, hy - .52, hz - .07)], .016, RED); [tube([(hx, hy - .52, hz - .07), (hx + k * .06, hy - .56, hz - .16)], .013, RED, smooth=False) for k in (-1, 1)]
    foam(.62, 2.42, '#e0c196', n=11, big=.18)
@design('midnight_malt_cup', 'c', "Witch's cauldron", 'A bubbling iron cauldron of black beer on claw feet, under a crescent moon.')
def _():
    base('MIDNIGHT MALT CUP', '#2a1840', 'copper', SPOOK, w=1.4, size=.16)
    for i, (c, r, s) in enumerate((('#5b2030', .2, 1.12), ('#22443c', -.15, 1.0))): o = flat(rnd(box(-.58 * s, -.42 * s, .58 * s, .42 * s), .03), i * .17, i * .17 + .16, c, .02); at(o, rz=r); o = flat(box(-.55 * s, -.44 * s, .59 * s, .4 * s), i * .17 + .025, i * .17 + .135, '#eadcb8/matte', .005); at(o, rz=r)
    B = [(.2, .56), (.5, .64), (.78, .9), (.84, 1.2), (.74, 1.5), (.66, 1.6), (.78, 1.7), (.8, 1.75), (.7, 1.75), (.62, 1.66)]; lathe(B, 'iron', cap=True); R = radius_at(B[:-2])
    for i in range(3): a = -pi / 2 + pi / 3 + tau * i / 3; tube([pol(.55, a, .78), pol(.68, a, .6), pol(.58, a, .42), pol(.66, a, .36)], [.12, .1, .07, .06], 'iron'); [ball(pol(.68, a + d, .37), (.06, .06, .035), 'copper', 12) for d in (-.12, 0, .12)]
    wrap(A.translate(rnd(box(-.46, -.17, .46, .17), .05), 0, 1.18), R, .03, 'copper', step=.06); wrap(A.translate(text('XXX', WEST, .2, .75), 0, 1.18), R, .055, '#17131d', step=.03)
    for i in range(16): ball(pol(R(1.52) + .01, tau * i / 16, 1.52), .035, 'copper', 10)
    for sx in (-1, 1): tube([(sx * (.82 + .16 * sin(t)), .16 * cos(t) * 1.0, 1.3 - .12 * (1 - cos(t * 2)) * .5) for t in np.linspace(0, tau, 20, endpoint=False)], .035, 'copper', closed=True)
    stout_top(.68, 1.68); bubbles(.62, 1.66, 22, ['#a865f2', '#1f0f0a', '#8a3ee0', '#e0c196'], big=.19)
    for a, l in ((-2.1, .42), (-1.0, .26), (-.6, .5)): tube([pol(.66, a, 1.74), pol(.83, a, 1.72), pol(.83, a, 1.6), pol(R(1.72 - l) + .02, a, 1.74 - l)], [.06, .075, .07, .055], '#a865f2'); ball(pol(R(1.72 - l) + .03, a, 1.72 - l), .07, '#a865f2', 12)
    o = plate(mv(crescent(.55, .42, .84), 0, 0, -20), -.07, .07, 'whitegold', .04); at(o, .02, .3, 2.55); tube([(-.0, .3, 1.7), (.0, .3, 2.05)], .04, 'copper', smooth=False); o = puff(mv(bat(.34), 0, 0, 10), 0, .06, 'black', step=.025); at(o, .12, .2, 2.62)
    for x, z, s in ((-.62, 2.5, .09), (.66, 2.35, .075), (.55, 2.95, .1)): o = up_star(z, s, 'whitegold', .025, 4, .3); at(o, x, .28); tube([(x, .28, z), (x * .5, .28, 1.75)], .009, 'copper', smooth=False)

# ───────── Wood & Barrel-Aged Beer ─────────
W1, W2, W3 = '#9a5a2a/wood', '#85491f/wood', '#ab6a35/wood'
def stave_wall(prof, n, gap=.01, h=.012, inner=True):
    R = radius_at(prof); z0, z1 = prof[0][1], prof[-1][1]
    lathe(prof, '#3a2010/wood')
    for i in range(n):
        V, F = [], []; m, k = 18, 4; da = pi / n - gap
        for a_ in range(m + 1):
            z = z0 + (z1 - z0) * a_ / m
            for j in range(k + 1): u = j / k * 2 - 1; r = R(z) + h + .018 * (1 - u ** 4); r = R(z) - .01 if j in (0, k) else r; V.append(pol(r, tau * i / n + da * u, z))
        for a_ in range(m):
            for j in range(k): q = a_ * (k + 1) + j; F.append((q, q + 1, q + k + 2, q + k + 1))
        obj(V, F, (W1, W2, W3)[(i * 5) % 3])
    return R
def hoop_(R, z, w, mat, rivet=True, th=.045):
    lathe([(R(z - w) + .02, z - w), (R(z - w) + th, z - w + .01), (R(z + w) + th, z + w - .01), (R(z + w) + .02, z + w)], mat, smooth=0, cap=False)
    if rivet: ball(pol(R(z) + th, -pi / 2 + .5, z), .022, mat, 8)
@design('wood_and_barrel_aged_beer', 'a', 'Barrel loving cup', 'An oak barrel turned into a trophy cup, with gold hoops and big handles.')
def _():
    base('WOOD & BARREL-AGED', '#3b2012/wood', w=1.35, size=.115); lathe([(.58, 0), (.56, .07), (.28, .16), (.13, .36), (.24, .48), (.13, .6), (.2, .72), (.5, .84), (.54, .9)], 'gold')
    R = stave_wall([(.54, .88), (.68, 1.2), (.74, 1.55), (.68, 1.9), (.56, 2.2)], 18)
    for z in (.94, 1.14, 1.96, 2.15): hoop_(R, z, .05, 'gold')
    wrap(A.translate(rnd(box(-.5, -.23, .5, .23), .08), 0, 1.55), R, .05, 'gold', step=.07); wrap(A.translate(rnd(box(-.46, -.19, .46, .19), .06), 0, 1.55), R, .062, '#2c170c', step=.07); ring_text('OAK', WEST, .24, R, 1.55, .09, 'whitegold', .8)
    handles([(.6, 2.06), (.98, 2.24), (1.26, 1.98), (1.18, 1.5), (.92, 1.16), (.6, 1.06)], [.05, .06, .075, .075, .06, .05], 'gold'); foam(.55, 2.2, '#f3dcae', n=11, big=.19)
@design('wood_and_barrel_aged_beer', 'b', 'Stave goblet', 'A carved oak goblet with copper hoops and oak leaves and acorns at the stem.')
def _():
    base('WOOD & BARREL-AGED', '#5a3118/wood', 'copper', w=1.35, size=.115); lathe([(.6, 0), (.58, .08), (.26, .2), (.15, .42), (.17, .62), (.12, .82), (.2, 1.0), (.36, 1.08)], W2)
    R = stave_wall([(.34, 1.05), (.6, 1.3), (.72, 1.65), (.7, 2.1), (.62, 2.5)], 16)
    for z, w in ((1.2, .045), (1.72, .06), (2.4, .05)): hoop_(R, z, w, 'copper', th=.05)
    lathe([(.17, .56), (.24, .62), (.17, .68)], 'copper', cap=False)
    def oak(s): return A.scale(smooth_poly([(0, 1), (.16, .9), (.14, .78), (.3, .72), (.26, .56), (.4, .46), (.28, .34), (.3, .2), (.1, .12), (.04, -.12), (-.04, -.12), (-.1, .12), (-.3, .2), (-.28, .34), (-.4, .46), (-.26, .56), (-.3, .72), (-.14, .78), (-.16, .9)], 1), s, s, origin=(0, 0))
    for i in range(6):
        a = tau * i / 6 - pi / 2; o = puff(oak(.46), 0, .05, 'copper' if i % 2 else '#6d9a3c', step=.035); place(o, pol(.2, a, .86), (-.25, 0, a + pi / 2)); o = puff(oak(.36), 0, .05, '#c47a2a' if i % 2 else 'copper', step=.035); place(o, pol(.27, a + .5, .3), (-1.0, 0, a + .5 + pi / 2))
    for d in (-.42, .42): p = pol(.36, -pi / 2 + d, .74); ball((p[0], p[1], p[2] - .08), (.085, .085, .125), '#c98a3a/wood', 14); ball(p, (.105, .105, .07), '#5a3318/wood', 14); tube([(p[0], p[1], p[2] + .05), (p[0] * .5, p[1] * .5, p[2] + .2)], .018, '#5a3318/wood')
    wrap(A.translate(circ(.25), 0, 2.05), R, .04, 'copper', step=.05); wrap(A.translate(circ(.21), 0, 2.05), R, .05, '#2c170c', step=.05); wrap(A.translate(mv(oak(.32), 0, -.15), 0, 2.05), R, .075, 'whitegold', step=.03); lathe([(.62, 2.5), (.66, 2.52), (.62, 2.55)], 'copper', cap=False); foam(.58, 2.52, '#f3dcae', n=11, big=.18)
@design('wood_and_barrel_aged_beer', 'c', 'The old oak', 'An oak tree whose branches cradle a barrel under a golden crown of leaves.')
def _():
    base('WOOD & BARREL-AGED', '#3b2012/wood', w=1.35, size=.115); lathe([(.68, 0), (.5, .06), (0, .09)], '#5f8a3a/matte', smooth=1)
    def tree(X, Y, Z):
        d = seg(X, Y, Z, (0, .05, .0), (0, .05, .95), .25, .17)
        for i in range(7): a = tau * i / 7 + .2; d = smin(d, seg(X, Y, Z, (0, .05, .22), (.58 * cos(a), .05 + .5 * sin(a), .05), .13, .04), .12)
        for sx in (-1, 1): d = smin(d, seg(X, Y, Z, (0, .08, .85), (sx * .55, .1, 1.08), .13, .1), .1); d = smin(d, seg(X, Y, Z, (sx * .55, .1, 1.08), (sx * .8, .16, 1.75), .1, .07), .08); d = smin(d, seg(X, Y, Z, (sx * .78, .16, 1.65), (sx * .45, .3, 2.3), .07, .05), .06)
        d = smin(d, seg(X, Y, Z, (0, .1, .85), (0, .5, 1.5), .13, .08), .1); d = smin(d, seg(X, Y, Z, (0, .5, 1.45), (0, .35, 2.3), .08, .05), .06); return d - .012 * np.sin(np.arctan2(Y - .05, X) * 9 + Z * 5)
    sdf(tree, (-1, -.7, 0), (1, .8, 2.4), .032, '#6b3d1f/wood')
    s0 = set(bpy.context.scene.objects); R = stave_wall([(.36, -.5), (.46, -.25), (.49, 0), (.46, .25), (.36, .5)], 14)
    for z in (-.42, -.24, .24, .42): hoop_(R, z, .035, 'gold')
    for z in (-.44, .44): lathe([(.33, z - .01), (.33, z + .01)], W3, smooth=0)
    for o in list(set(bpy.context.scene.objects) - s0): place(o, rot=(pi / 2, 0, 0)); at(o, 0, -.05, 1.52)
    for y, r in ((-.5, .34),): at(plate(circ(.345), .0, .03, W1, .01), 0, y, 1.52); [at(plate(box(x - .006, -.3, x + .006, .3), .025, .036, '#3a2010/wood', .002), 0, y, 1.52) for x in (-.18, -.06, .06, .18)]
    at(plate(text('18 MO', WEST, .1, .44), .03, .055, 'gold', .005), 0, -.5, 1.6); up = plate(star(5, .11, .42), .03, .06, 'gold', .01); at(up, 0, -.5, 1.4)
    rng = np.random.default_rng(5)
    for x, y, z, r in ((0, .2, 2.62, .45), (-.5, .15, 2.42, .36), (.5, .15, 2.42, .36), (-.86, .15, 2.08, .26), (.86, .15, 2.08, .26), (0, .55, 2.35, .35)):
        ball((x, y, z), (r * .86, r * .75, r * .8), '#c98a1e', 18)
        for k in range(int(170 * r)):
            v = Vector(rng.normal(size=3)).normalized(); 
            if v.y > .5: continue
            o = plate(leaf(.24, .15), -.008, .02, ['gold', 'whitegold', '#e0912a', '#d9702a'][k % 4], .008); q = (v + Vector((0, 0, .1))).to_track_quat('-Y', 'Z'); o.data.transform(Matrix.Translation(Vector((x, y, z)) + Vector((v.x * r * .85, v.y * r * .76, v.z * r * .8))) @ q.to_matrix().to_4x4() @ Matrix.Rotation(rng.uniform(0, tau), 4, 'Y') @ Matrix.Rotation(.35, 4, 'X') @ Matrix.Translation((0, 0, -.1)))
    for sx in (-1, 1): ball((sx * .72, -.1, 1.92), (.06, .06, .09), W3, 12); ball((sx * .72, -.1, 1.98), (.075, .075, .05), '#4a2a18/wood', 12)
