"""The 13 FEST medals, three designs each (a, b, c). See kit.py for the tools."""
from kit import *
OUT = json.load(open(f'{HERE}/outlines.json'))
SLAB, IRISH, GERMAN, SPOOK, XMAS, WEST, FUN, SCRIPT = 'alfa-slab-one', 'uncial-antiqua', 'unifrakturcook', 'creepster', 'mountains-of-christmas', 'rye', 'chango', 'pacifico'
D = {}
def design(slug, letter, title, blurb):
    def w(fn): D[f'{slug}_{letter}'] = (fn, title, blurb); return fn
    return w

# ───────── Big FEST: January, stouts, porters, barleywines ─────────
@design('big_fest', 'a', 'Winter snifter', 'A foaming snifter of stout over a snowflake, on a frosty blue ribbon.')
def _():
    coin('#1d3f73', 'silver', '#12294d', 'BIG FEST', 'STRONG & DARK', beads=28)
    plate(snowflake(.7, .06), 0, .03, '#8fc3ea'); pint(0, .06, .72, .04, '#3a1a0c', 'snifter', '#ecd2a4', 'silver')
    hang_neck(1.05, rib_stripes('#12294d', 3, '#e9f1f8', 1, '#5fa3d8', 2, '#e9f1f8', 1, '#12294d', 3), 'silver')
@design('big_fest', 'b', 'The big barrel', 'A fat oak barrel with BIG stamped across it, as heavy as the beers.')
def _():
    b = soften(sym([(.72, 1), (.95, .5), (1.0, 0), (.95, -.5), (.72, -1)]), .05); b = b.buffer(.02)
    plate(b, -.14, 0, 'golddark', .04)
    xs = np.linspace(-1, 1, 8)
    for i in range(7):
        def cut(y, x): return x * (1 - .27 * y * y)
        s = Polygon([(cut(y, xs[i]) + .012, y) for y in np.linspace(-1, 1, 14)] + [(cut(y, xs[i + 1]) - .012, y) for y in np.linspace(1, -1, 14)])
        puff(s.intersection(b.buffer(-.02)), -.02, .08, ['#8a4b20/wood', '#9c5826/wood', '#7b401a/wood'][i % 3], soft=.05, step=.04)
    for y, h in ((.8, .11), (-.8, .11), (.5, .08), (-.5, .08)): plate(b.buffer(.025).intersection(box(-2, y - h / 2, 2, y + h / 2)), -.1, .1, 'gold', .02)
    plate(rnd(box(-.93, -.36, .93, .36), .06), .02, .10, '#1d1410', .02); plate(text('BIG', SLAB, .5, 1.6), .09, .2, 'gold', .025)
    for x in (-.42, 0, .42): puff(mv(star(5, .11, .45), x, .65), .05, .05, 'gold', step=.03)
    plate(text('FEST', SLAB, .17), .04, .13, 'whitegold', .012).data.transform(Matrix.Translation((0, 0, -.65)))
    hang_bar(1.02, rib_stripes('#2b1710', 2, '#d9a441', 1, '#5b1f1a', 5, '#d9a441', 1, '#2b1710', 2), 'gold')
@design('big_fest', 'c', 'Heavyweight', 'A kettlebell for the heaviest beers of the year, with a snowflake.')
def _():
    body = circ(.86, 0, -.2).intersection(box(-1, -.95, 1, 1)); h = soften(union([body, rnd(sym([(.4, 1.02), (.62, .8), (.5, .3)]), .1)]), .06).difference(rnd(sym([(.26, .82), (.36, .72), (.3, .5)]), .06))
    plate(h, -.14, 0, 'silver', .04); puff(h.buffer(-.045), -.02, .2, '#28303c', soft=.32, step=.05)
    plate(A.translate(ring(.62, .56), 0, -.2), .1, .22, 'silver', .02)
    plate(circ(.565, 0, -.2), .1, .185, '#2f6fae', .01); plate(text('BIG', SLAB, .32, .95).buffer(0), .18, .27, 'whitegold', .018).data.transform(Matrix.Translation((0, 0, -.13)))
    plate(text('FEST', SLAB, .13), .18, .25, 'whitegold', .01).data.transform(Matrix.Translation((0, 0, -.45)))
    plate(mv(snowflake(.11, .025), 0, .2), .18, .23, '#e8f4ff', .008)
    hang_tails(1.02, rib_stripes('#28303c', 2, '#c9d6e2', 1, '#2f6fae', 4, '#c9d6e2', 1, '#28303c', 2), 'silver', low=-.8)

# ───────── Sweetheart Sour FEST: Valentine's fruited sours ─────────
HE = heart(1.12)
PINK = lambda: rib_motif(rib_stripes('#d8315f', 1, '#f7a3bd', 5, '#d8315f', 1), [(heart(1), '#c21f4e')], .42, 1, 26)
@design('sweetheart_sour_fest', 'a', 'Cherry heart', 'A rose-gold heart with a pair of sour cherries.')
def _():
    shaped(HE, '#f58fb0', 'rosegold', .08); plate(HE.buffer(-.13).difference(HE.buffer(-.155)), 0, .03, 'rosegold', .006)
    for x, y, r in ((-.27, -.06, .25), (.22, -.17, .25)):
        ball((x, y, .1), (r, r * .97, .17), '#c3122f', 28, stand=True); ball((x - .09, y + .1, .24), (.05, .035, .015), '#ffd9df', 10, stand=True)
    tube([(-.27, .14, .16), (-.2, .35, .13), (.05, .55, .1)], .025, '#4c7a2c', stand=True); tube([(.22, .04, .16), (.2, .3, .13), (.05, .55, .1)], .025, '#4c7a2c', stand=True)
    puff(mv(leaf(.42, .24), .05, .52, -72), .05, .07, '#5aa33a')
    plate(mv(text('SOUR', SLAB, .13), 0, -.53), 0, .06, '#a30f3b', .008)
    tab(.6, .98, 'rosegold'); hang_neck(.98, PINK(), 'rosegold')
@design('sweetheart_sour_fest', 'b', 'Raspberry heart', 'A heart built out of plump raspberry beads, with leaves on top.')
def _():
    plate(HE, -.14, 0, 'gold', .04); q = .215
    for j in range(-7, 7):
        for i in range(-6, 7):
            x, y = (i + (j % 2) / 2) * q, j * q * .84
            if HE.buffer(-.09).contains(Point(x, y)):
                r = HE.boundary.distance(Point(x, y)); ball((x, y, .02 + .16 * min(1, r / .5)), (.122, .122, .11), ['#d81e52', '#c9164a', '#e2336a'][(i + 2 * j) % 3], 16, stand=True)
    for a, l in ((0, .4), (55, .42), (-55, .42), (100, .38), (-100, .38)): puff(mv(leaf(l, .2), 0, .52, a), .2, .06, '#4f9a3a')
    b = Polygon([(-.98, -.02), (.98, -.02), (.86, .12), (.98, .26), (-.98, .26), (-.86, .12)]); plate(mv(b, 0, -.24), .1, .32, 'gold', .02); plate(mv(text('SWEETHEART', SLAB, .14, 1.5), 0, -.12), .31, .37, '#a30f3b', .01)
    tab(.6, .98, 'gold'); hang_bar(.98, rib_stripes('#ffffff', 1, '#e2336a', 2, '#ffd0dc', 3, '#e2336a', 2, '#ffffff', 1), 'gold')
@design('sweetheart_sour_fest', 'c', "Cupid's citrus", "A lemon slice in a heart, shot through by Cupid's arrow.")
def _():
    shaped(HE, '#c81d50', 'gold', .08)
    c = heart(.86); plate(A.translate(c, 0, -.01), 0, .05, '#ffd21f', .015); plate(A.translate(heart(.77), 0, -.01), .04, .065, '#fff6cf', .005)
    H = A.translate(heart(.72), 0, -.01); o = (0, .02)
    segs = [Polygon([o, (o[0] + 2 * sin(a), o[1] + 2 * cos(a)), (o[0] + 2 * sin(a + .785), o[1] + 2 * cos(a + .785))]).buffer(-.03).intersection(H) for a in np.arange(0, tau - .01, pi / 4)]
    for s in segs: puff(rnd(s, .02), .05, .07, '#ffe04a', step=.05, soft=.08)
    tube([(-1.15, -.42, .2), (1.05, .36, .2)], .035, 'gold', stand=True, smooth=False)
    plate(mv(Polygon([(0, .3), (.16, -.06), (0, 0), (-.16, -.06)]), 1.08, .37, -70), .13, .27, 'gold', .03)
    for k in range(3): plate(mv(Polygon([(0, .06), (.17, -.08), (.17, -.17), (0, -.03), (-.17, -.17), (-.17, -.08)]), -1.12 + k * .1, -.41 + k * .035, -70), .15, .25, '#ffffff', .012)
    tab(.6, .98, 'gold'); hang_tails(.98, rib_stripes('#ffffff', 1, '#c81d50', 6, '#ffffff', 1), 'gold', low=-.75)

# ───────── Irish FEST ─────────
TRI = lambda: rib_stripes('#169b52', 1, '#ffffff', 1, '#ff8a3a', 1)
def braid(R, n, amp, r, mat, h=.05):
    for s in (1, -1):
        t = np.linspace(0, tau, n * 8, endpoint=False)
        tube([((R + s * amp * sin(n / 2 * a)) * cos(a), (R + s * amp * sin(n / 2 * a)) * sin(a), h + s * r * 1.05 * cos(n / 2 * a)) for a in t], r, mat, closed=True, stand=True, res=2)
def trefoil(R, r, mat, h=.1, lobe=1.0):
    t = np.linspace(0, tau, 96, endpoint=False); k = R / 3
    return tube([(k * (sin(a) + 2 * sin(2 * a)), k * (cos(a) - 2 * cos(2 * a)), h - r * 1.1 * sin(3 * a)) for a in t], r, mat, closed=True, stand=True)
@design('irish_fest', 'a', 'Map of Ireland', 'The real outline of Ireland in green enamel, with a gold shamrock and tricolour ribbon.')
def _():
    g = A.scale(shape(OUT['ireland']), 1.18, 1.18, origin=(0, 0)); g = max(polys(soften(g, .012)), key=lambda p: p.area)
    plate(g.buffer(.05), -.16, .0, 'gold', .04); plate(g.buffer(.05).difference(g.buffer(-.012)), -.02, .08, 'gold', .015); puff(g.buffer(-.005), -.02, .1, '#17924b', soft=.2, step=.05)
    puff(mv(shamrock(.62), 0, .08), .07, .09, 'gold', step=.03); plate(mv(text('IRISH FEST', IRISH, .15, .86), -.12, -.6), .07, .13, 'whitegold', .008)
    hang_neck(g.bounds[3] - .06, TRI(), 'gold')
@design('irish_fest', 'b', 'Celtic knot', 'A woven trinity knot inside a braided gold border.')
def _():
    plate(circ(1.08), -.14, -.0, 'gold', .04); plate(circ(.76), 0, .012, '#0f6b3c', .003); plate(ring(1.02, .78), 0, .012, '#0a3f26', .003)
    braid(.9, 24, .07, .035, 'gold', .06); plate(ring(1.09, 1.01), -.04, .08, 'gold', .02); plate(ring(.79, .74), 0, .08, 'gold', .015)
    trefoil(.69, .072, 'whitegold', .11)
    puff(mv(shamrock(.2), 0, .03), .03, .1, '#37b35f', step=.02)
    hang_bar(1.08, TRI(), 'gold')
@design('irish_fest', 'c', 'Shamrock & stout', 'A shamrock-shaped medal with a creamy pint of dry stout.')
def _():
    g = A.scale(shamrock(1.12).buffer(.02), 1.12, 1.12, origin=(0, 0)); plate(g, -.14, 0, 'gold', .04); puff(g.buffer(-.055), -.02, .16, '#1f9d50', soft=.28, step=.045)
    plate(circ(.5), .06, .17, 'gold', .03); plate(circ(.44), .16, .18, '#f3e6c4', .005); pint(0, -.03, .58, .17, '#1a0d09', 'pint', '#f1dcb4')
    hang_tails(g.bounds[3] - .1, TRI(), 'gold', low=-.85)

# ───────── Pale FEST: National Beer Day, pale ale ─────────
@design('pale_fest', 'a', 'Sunny pint', 'A bright pale ale in the middle of an April sunburst.')
def _():
    g = union([circ(.86)] + rays(mv(Polygon([(-.13, .8), (.13, .8), (0, 1.12)]), 0, 0), 16)); shaped(g, '#ffd35c', 'gold', .05)
    plate(circ(.8), 0, .06, 'gold', .02); plate(circ(.75), .05, .065, '#4aa8dc', .004)
    plate(arc_text('PALE FEST', SLAB, .13, .57), .06, .11, 'whitegold', .008); pint(0, -.1, .72, .065, '#ffc64a', 'pint')
    hang_neck(1.08, rib_stripes('#4aa8dc', 2, '#fff7df', 1, '#ffcf52', 4, '#fff7df', 1, '#4aa8dc', 2), 'gold')
@design('pale_fest', 'b', 'Bottle cap', 'A crimped bottle cap stamped with a hop cone.')
def _():
    g = polar(lambda t: 1.03 + .05 * cos(21 * t), 420); plate(g, -.16, .0, '#e8a91f', .05)
    for i in range(21): a = tau * i / 21; ball((.99 * sin(a), .99 * cos(a), -.02), (.07, .07, .09), 'gold', 12, stand=True)
    puff(circ(.93), -.02, .1, '#f7e6b0', soft=.16, step=.06); plate(ring(.86, .82), .05, .1, '#c97a16', .008)
    hop(0, -.1, .55, .08); plate(arc_text('PALE FEST', SLAB, .13, .64, maxspan=1.9), .07, .115, '#c4551b', .008); plate(arc_text('NATIONAL BEER DAY', SLAB, .085, .67, bottom=True, maxspan=2.0), .07, .11, '#c4551b', .006)
    hang_bar(1.06, rib_check('#fff3d0', '#eaa827', 4), 'gold')
@design('pale_fest', 'c', 'The perfect pint', 'The whole medal is a pale ale pint with a foam crown.')
def _():
    g = soften(sym([(.72, .72), (.66, .2), (.52, -1.0)]), .06); f = union([circ(.3, -.55, .75), circ(.34, 0, .84), circ(.3, .55, .76), box(-.74, .5, .74, .8)])
    plate(union([g, f]).buffer(.05), -.14, 0, 'gold', .04); puff(g.buffer(-.02), -.02, .16, '#ffbe3d', soft=.2, step=.05)
    drip = rnd(union([f, box(-.45, .2, -.25, .6), box(.2, .34, .4, .6)]), .08); puff(drip, .1, .15, '#fff8e6', soft=.18, step=.04)
    for x, y, r in ((-.3, -.6, .04), (.2, -.75, .03), (.35, -.4, .045), (-.1, -.82, .03), (-.42, .1, .035), (.44, .16, .03)): ball((x, y, .14), r, '#fff0c0', 10, stand=True)
    plate(mv(text('PALE', SLAB, .27, 1.0), 0, -.06), .12, .22, '#b34e16', .018); plate(mv(text('FEST', SLAB, .17), 0, -.36), .12, .21, '#b34e16', .012)
    hang_tails(1.2, rib_stripes('#ffcf52', 1, '#fff7df', 1, '#ffcf52', 1, '#fff7df', 1, '#ffcf52', 1), 'gold', low=-.85)

# ───────── Lager FEST: Cinco de Mayo, any lager ─────────
MEX = lambda: rib_stripes('#0b7a4b', 1, '#ffffff', 1, '#d2203a', 1)
def papel(cx, cy, w, h, col, z=.06):
    g = union([box(-w / 2, -h / 2, w / 2, h / 2)] + [circ(w / 10, -w / 2 + w * (i + .5) / 5, -h / 2) for i in range(5)])
    holes = union([circ(w * .09)] + [mv(leaf(w * .2, w * .12), 0, 0, a).difference(circ(w * .11)) for a in range(0, 360, 60)] + [mv(circ(w * .05), sx * w * .36, sy * h * .3) for sx in (-1, 1) for sy in (-1, 1)])
    plate(mv(g.difference(holes), cx, cy), z, z + .025, col, .005)
@design('lager_fest', 'a', 'Papel picado', 'A crisp pilsner under strings of cut-paper fiesta flags.')
def _():
    coin('#fff1cf', 'gold', '#0b7a4b', 'LAGER FEST', 'CINCO DE MAYO', beads=0)
    for y0, xs, cs in ((.42, (-.4, 0, .4), ('#e8345a', '#1ba6a6', '#f59a1e')),):
        tube([(-.7, .56, .06), (-.35, .5, .06), (0, .49, .06), (.35, .5, .06), (.7, .56, .06)], .012, 'golddark', stand=True)
        for x, c in zip(xs, cs): papel(x, y0 - .06 - .04 * (x == 0), .34, .27, c)
    papel(-.52, -.04, .26, .22, '#8a4bbf'); papel(.52, -.04, .26, .22, '#3aa54a')
    pint(0, -.2, .62, .1, '#ffcb3f', 'pilsner'); hang_neck(1.05, MEX(), 'gold')
@design('lager_fest', 'b', 'Marigold', 'Layers of orange marigold petals round a cold mug of lager.')
def _():
    plate(union([circ(.9)] + rays(mv(circ(.17), 0, .92), 14)), -.14, -.02, 'gold', .04)
    for k, (r, n, c, sz) in enumerate(((.92, 14, '#f0701c', .165), (.76, 14, '#f98a1f', .15), (.62, 12, '#ffa62b', .14))):
        for i in range(n):
            a = 360 * (i + (k % 2) / 2) / n; pet = A.rotate(A.translate(A.scale(circ(sz), 1.05, 1.2), 0, r - .02), a, origin=(0, 0)); puff(pet, -.03 + k * .035, .09, c, step=.05)
    plate(circ(.56), .05, .17, 'gold', .03); plate(circ(.5), .16, .18, '#0b7a4b', .004); pint(-.06, -.04, .56, .175, '#ffcb3f', 'mug')
    hang_bar(1.08, MEX(), 'gold')
@design('lager_fest', 'c', 'Cold cellar', 'An ice crystal, because lager means "to store cold", with a golden pilsner.')
def _():
    g = union([snowflake(1.18, .13), circ(.6)])
    plate(g, -.14, 0, 'silver', .04); puff(g.buffer(-.03), -.02, .09, '#d8f3ff', soft=.05, step=.03)
    plate(circ(.6), .02, .12, 'silver', .03); plate(circ(.54), .11, .13, '#1573a8', .004); pint(0, -.06, .6, .125, '#ffcb3f', 'pilsner', glass='whitegold')
    hang_tails(1.1, MEX(), 'silver', low=-.85)

# ───────── Kölsch FEST: Cologne ─────────
KOELN = lambda: rib_stripes('#d6202f', 1, '#ffffff', 1, '#d6202f', 1)
def dom(s=1):
    """Cologne Cathedral's twin spires."""
    t = Polygon([(-.17, -.75), (.17, -.75), (.17, .1), (.13, .14), (.1, .42), (.02, .98), (0, 1.06), (-.02, .98), (-.1, .42), (-.13, .14), (-.17, .1)])
    pin = union([mv(Polygon([(-.035, 0), (.035, 0), (0, .22)]), x, y) for x, y in ((-.16, .1), (.16, .1), (-.1, .4), (.1, .4))])
    nave = Polygon([(-.16, -.75), (.16, -.75), (.16, 0), (0, .3), (-.16, 0)]); aisle = Polygon([(-.72, -.75), (.72, -.75), (.72, -.25), (.62, -.2), (-.62, -.2), (-.72, -.25)])
    tw = union([mv(t.union(pin), x) for x in (-.33, .33)]); win = union([mv(leaf(.42, .12), x, y) for x in (-.33, .33) for y in (-.5, -.02)] + [circ(.09, 0, -.1)] + [mv(leaf(.3, .1), x, -.6) for x in (-.6, .6)] + [mv(union([box(-.08, -.76, .08, -.5), circ(.08, 0, -.5)]), 0)])
    return A.scale(union([tw, nave, aisle]).difference(win), s, s, origin=(0, 0))
@design('kolsch_fest', 'a', 'Cologne Cathedral', "The cathedral's twin spires against a red sky.")
def _():
    coin('#d6202f', 'silver', '#ffffff', 'Kölsch Fest', 'Köln am Rhein', letter='#b3131f', font=GERMAN, size=.14)
    m = circ(.71); puff(A.translate(dom(.72), 0, -.04).intersection(m), .0, .05, '#2a2430', step=.03, soft=.02); plate(A.translate(dom(.72), 0, -.04).intersection(m).buffer(-.012), .04, .09, 'silver', .008)
    for k in range(3): plate(line([(x, -.6 - k * .045 + .014 * sin(x * 16 + k * 2)) for x in np.linspace(-.7, .7, 40)], .02).intersection(m), 0, .05, '#8fd0ee', .005)
    hang_neck(1.05, KOELN(), 'silver')
@design('kolsch_fest', 'b', 'Punch card', 'A beer coaster used as a punch card: a hole and a tally mark for every little glass.')
def _():
    spot = [(.86 * sin(tau * i / 12), .86 * cos(tau * i / 12)) for i in range(12)]; punched = spot[1:9]
    card = circ(1.0).difference(union([circ(.085, x, y) for x, y in punched]))
    plate(card, -.12, 0, '#f3e4c1/matte', .015); plate(ring(1.07, .975), -.14, .06, 'gold', .03)
    for x, y in punched: plate(A.translate(ring(.108, .078), x, y), -.13, .035, 'gold', .012)          # real holes with metal eyelets
    for x, y in spot:
        if (x, y) not in punched: plate(A.translate(ring(.085, .06), x, y), 0, .012, '#c8202f', .003); plate(mv(union([box(-.02, -.035, .02, .03), circ(.022, 0, .03)]), x, y), 0, .012, '#c8202f', .002)
    plate(ring(.725, .705), 0, .015, '#c8202f', .003); plate(circ(.42), 0, .02, '#c8202f', .005); plate(ring(.44, .41), 0, .045, 'gold', .01)
    plate(arc_text('KÖLSCH FEST', SLAB, .135, .515, maxspan=2.5), 0, .045, '#b3131f', .006); plate(arc_text('PROST!', SLAB, .115, .515, bottom=True, track=.03), 0, .045, '#b3131f', .006)
    pint(0, -.03, .42, .02, '#ffd35a', 'stange')
    for sx, n in ((-1, 5), (1, 3)):                                                              # the waiter's tally
        for k in range(min(n, 4)): plate(line([(sx * .24 - .075 + k * .05, -.12), (sx * .24 - .067 + k * .05, .12)], .018), .018, .035, '#fff6e0', .003)
        if n == 5: plate(line([(sx * .24 - .11, -.07), (sx * .24 + .11, .08)], .018), .02, .04, '#fff6e0', .003)
    hang_bar(1.06, KOELN(), 'gold')
@design('kolsch_fest', 'c', 'The Kranz', 'The round tray Cologne waiters carry, packed with little glasses.')
def _():
    plate(circ(1.05), -.14, 0, 'silver', .04); plate(ring(1.06, .96), -.02, .1, 'silver', .03); plate(circ(.96), -.01, .01, '#b01c28', .002)
    for i in range(9):
        a = tau * i / 9; x, y = .7 * sin(a), .7 * cos(a); plate(A.translate(ring(.225, .185), x, y), 0, .2, 'whitegold', .02); plate(circ(.19, x, y), 0, .12, '#ffcf4a', .01)
        for dx, dy, r in ((-.06, .03, .08), (.06, .04, .075), (0, -.06, .085)): ball((x + dx, y + dy, .12), (r, r, .06), '#fff8e8', 12, stand=True)
    plate(ring(.42, .37), 0, .12, 'silver', .02); plate(circ(.375), 0, .06, '#ffffff', .01); plate(mv(dom(.34), 0, -.05), .05, .1, '#b01c28', .004)
    hang_tails(1.06, KOELN(), 'silver', low=-.85)

# ───────── Hazy FEST: midsummer hazy IPA ─────────
SUNSET = lambda: rib_fade('#ff7a3c', '#ffb03a', '#ffe08a', '#ffb03a', '#ff7a3c', across=True)
@design('hazy_fest', 'a', 'Sun in the haze', 'A smiling midsummer sun rising through soft clouds.')
def _():
    g = union([circ(.8)] + [mv(leaf(.42, .3), 1 * .72 * sin(math.radians(-a)), .72 * cos(math.radians(a)), a) for a in np.arange(0, 360, 30)]); plate(g.buffer(.03), -.14, 0, 'gold', .04); puff(g.buffer(-.02), -.02, .1, '#ff9a2e', soft=.1, step=.05)
    puff(circ(.66), .06, .16, '#ffc93d', step=.05, soft=.4)
    for x in (-.2, .2): tube([(x - .08, .17, .22), (x, .25, .235), (x + .08, .17, .22)], .022, '#8a3d10', stand=True); ball((x * 1.75, .03, .2), (.09, .06, .02), '#ff8f55', 12, stand=True)
    tube([(-.13, .04, .23), (0, -.05, .24), (.13, .04, .23)], .022, '#8a3d10', stand=True)
    puff(mv(cloud(.78), -.42, -.5), .16, .2, '#fff3e2', step=.045, soft=.25); puff(mv(cloud(.82), .44, -.62), .2, .2, '#ffe0c4', step=.045, soft=.25)
    plate(mv(text('HAZY', FUN, .17), 0, -.6), .38, .44, '#e8641e', .01)
    hang_neck(1.12, SUNSET(), 'gold')
@design('hazy_fest', 'b', 'Juicy hop', 'An orange slice with a hop cone, for juice-bomb IPAs.')
def _():
    plate(circ(1.06), -.14, .0, 'gold', .04); plate(circ(1.0), -.02, .06, '#ff8a1e', .03); plate(circ(.9), .05, .075, '#fff0cf', .005)
    for i in range(10):
        s = Polygon([(0, 0), (2 * sin(tau * i / 10), 2 * cos(tau * i / 10)), (2 * sin(tau * (i + 1) / 10), 2 * cos(tau * (i + 1) / 10))]).buffer(-.03).intersection(circ(.85)); puff(rnd(s, .04), .06, .08, '#ffa52b', soft=.08, step=.05)
    hop(0, .02, .74, .13); b = Polygon([(-1.0, -.13), (1.0, -.13), (.88, 0), (1.0, .13), (-1.0, .13), (-.88, 0)]); plate(mv(b, 0, -.66), .2, .28, 'gold', .02); plate(mv(text('HAZY FEST', FUN, .13, 1.5), 0, -.66), .27, .33, '#b8440f', .008)
    hang_bar(1.06, rib_stripes('#5da832', 1, '#ffb03a', 2, '#ff7a3c', 3, '#ffb03a', 2, '#5da832', 1), 'gold')
@design('hazy_fest', 'c', 'Haze swirl', 'Swirling peach haze around a glowing tulip glass.')
def _():
    coin('#ffcf6b', 'rosegold')
    for i in range(9):
        a0 = tau * i / 9; P1 = [(r * sin(a0 + r * 2.1), r * cos(a0 + r * 2.1)) for r in np.linspace(.05, .93, 24)]; P2 = [(r * sin(a0 + .4 + r * 2.1), r * cos(a0 + .4 + r * 2.1)) for r in np.linspace(.93, .05, 24)]
        puff(Polygon(P1 + P2).buffer(0), .008, .08, ['#ff8a4a', '#ff6f6f', '#ffa93c'][i % 3], step=.05, soft=.09)
    pint(0, -.02, .98, .06, '#ffae2e', 'tulip', glass='whitegold')
    for sx in (-1, 1): puff(mv(cloud(.36), sx * .52, -.62), .08, .12, '#fff3e2', step=.03)
    hang_tails(1.05, SUNSET(), 'rosegold', low=-.85)

# ───────── Harvest FEST: farmhouse saison ─────────
def barnshape(): return Polygon([(-.8, -.8), (.8, -.8), (.8, .15), (.55, .62), (0, .95), (-.55, .62), (-.8, .15)])
GING = lambda: rib_check('#fff4dd', '#c0392b', 4)
@design('harvest_fest', 'a', 'Red barn', 'A barn-shaped medal with hayloft, big doors and wheat.')
def _():
    b = barnshape(); plate(b.buffer(.1, join_style=2), -.16, 0, 'gold', .04); plate(b, -.02, .03, '#b5301f', .01)
    for x in np.linspace(-.7, .7, 9): plate(box(x - .008, -.8, x + .008, 1).intersection(b), .02, .04, '#8c2114', .003)
    roof = LineString([(-.86, .1), (-.58, .66), (0, 1.0), (.58, .66), (.86, .1)]).buffer(.075, join_style=2); plate(roof, -.02, .13, 'gold', .025)
    d = box(-.36, -.8, .36, -.12); plate(d, .03, .07, '#fff4dd', .01); plate(union([box(-.3, -.74, -.03, -.18), box(.03, -.74, .3, -.18)]), .06, .085, '#8c2114', .004)
    for sx in (-1, 1): plate(union([line([(sx * .04, -.73), (sx * .29, -.19)], .04), line([(sx * .29, -.73), (sx * .04, -.19)], .04)]), .08, .1, '#fff4dd', .004)
    plate(circ(.2, 0, .5), .03, .08, '#fff4dd', .01); plate(circ(.15, 0, .5), .07, .09, '#4a2412', .003); plate(mv(text('HARVEST', WEST, .16, 1.15), 0, .1), .03, .09, 'whitegold', .008)
    for sx in (-1, 1):
        for k, r in ((0, -14), (1, 4), (2, 20)): wheat(sx * .62, -.92, .68, .09, 'gold', -sx * r, n=5)
    hang_neck(1.02, GING(), 'gold')
@design('harvest_fest', 'b', 'Wheat sheaf', 'A tied golden sheaf in front of the setting sun.')
def _():
    coin('#e2762b', 'bronze', '#6b3414', 'HARVEST FEST', 'FARMHOUSE ALE', font=WEST, letter='whitegold', size=.12)
    plate(circ(.4, 0, .1), 0, .018, '#ffd257', .005); m = circ(.735)
    for k, (y, c) in enumerate(((-.16, '#c8932c'), (-.34, '#8f9a35'), (-.5, '#5f7a2c'))): plate(Polygon([(-1, -1), (1, -1)] + [(x, y + .05 * sin(x * 4 + k * 2)) for x in np.linspace(1, -1, 24)]).intersection(m), .0, .02 + .014 * k, c, .004)
    for a in (-30, -20, -10, 0, 10, 20, 30): wheat(sin(math.radians(a)) * -.0, -.32, .92 - abs(a) * .004, .06 + .02 * (3 - abs(a) / 10) / 3, 'gold', -a, n=6)
    for a in (-24, -14, -5, 5, 14, 24): plate(mv(line([(0, 0), (0, -.36)], .03), 0, -.28, a), .06, .1, 'gold', .008)
    plate(rnd(box(-.15, -.35, .15, -.23), .04), .08, .17, '#b5301f', .02)
    hang_bar(1.05, rib_stripes('#8f5a22', 2, '#e9c679', 1, '#c98a2b', 4, '#e9c679', 1, '#8f5a22', 2), 'bronze')
@design('harvest_fest', 'c', 'Farmhouse saison', 'A tulip of saison framed by a full wheat wreath.')
def _():
    plate(ring(1.02, .7), -.12, -.02, 'golddark', .03); plate(circ(.72), -.12, .0, 'gold', .03); plate(circ(.66), 0, .012, '#f6e3b4', .003)
    for sx in (-1, 1):
        for i in range(12):
            a = math.radians(188 + sx * 0 - 15 * (i + .4)); x, y = .87 * sin(a) * sx, .87 * cos(a); t = -math.degrees(a) * sx + sx * 90
            for d in (-26, 0, 26): puff(mv(wheat_grain(.27, .125), x, y, t + d), .0 + (d == 0) * .035, .07, 'gold', step=.035)
    pint(0, .06, .74, .01, '#f0a530', 'tulip'); plate(rnd(box(-.4, -1.12, .4, -.84), .05), -.1, .12, '#b5301f', .03); plate(mv(text('SAISON', WEST, .13, .66), 0, -.98), .11, .16, 'whitegold', .008)
    hang_tails(1.05, GING(), 'gold', low=-.95)

# ───────── Wet Hop FEST: fresh hop harvest ─────────
HOPR = lambda: rib_stripes('#2f6d2b', 2, '#9ccc4a', 1, '#e8f3c0', 1, '#9ccc4a', 1, '#2f6d2b', 2)
def dew(x, y, r, h): ball((x, y, h), (r, r * 1.15, r * .7), '#bfeaff', 16, stand=True); ball((x - r * .3, y + r * .4, h + r * .6), r * .2, '#ffffff', 8, stand=True)
@design('wet_hop_fest', 'a', 'Dewy hop cone', 'One huge fresh hop cone, still wet with dew.')
def _():
    b = union([soften(sym([(0, .66), (.24, .55), (.38, .28), (.42, 0), (.33, -.35), (.13, -.66), (0, -.82)]), .05), mv(leaf(.62, .36), 0, .58, 62), mv(leaf(.62, .36), 0, .58, -62)]); s = 1.42; g = A.scale(b, s, s, origin=(0, 0)).buffer(.06)
    plate(soften(g, .05).buffer(.02), -.14, 0, 'gold', .04); hop(0, 0, s, .0, '#8cc63f')
    for x, y, r in ((-.28, .3, .07), (.25, .02, .085), (-.12, -.42, .06), (.12, .55, .05), (-.36, -.08, .05), (.55, .98, .05)): dew(x, y, r, .35 if abs(x) < .4 else .12)
    tab(.95, 1.3, 'gold', .1); hang_neck(1.3, HOPR(), 'gold')
@design('wet_hop_fest', 'b', 'Rain drop', 'A water-drop medal with a hop cone floating inside.')
def _():
    g = A.scale(drop(1.0), 1.22, 1.12, origin=(0, 0)); shaped(g, '#1f86b8', 'silver', .07); puff(g.buffer(-.08), -.01, .06, '#3fa9d8', soft=.3, step=.06)
    hop(0, -.33, .68, .05); plate(mv(line([(-.52, 0), (-.36, .34)], .05), -.02, 0), .05, .09, '#e2f6ff', .02)
    plate(A.translate(arc_text('WET HOP', SLAB, .11, .66, bottom=True, maxspan=1.7), 0, -.36), .02, .08, '#ffffff', .006)
    hang_bar(1.12, rib_stripes('#1f86b8', 2, '#bfe9fa', 1, '#5da832', 3, '#bfe9fa', 1, '#1f86b8', 2), 'silver')
@design('wet_hop_fest', 'c', 'Hop bine', 'A climbing bine with cones and leaves twisting round the rim.')
def _():
    coin('#f4efcf', 'copper'); t = np.linspace(0, tau, 80, endpoint=False)
    tube([((.86 + .04 * sin(9 * a)) * cos(a), (.86 + .04 * sin(9 * a)) * sin(a), .07 + .03 * cos(9 * a)) for a in t], .032, '#4c7a2c', closed=True, stand=True)
    for i in range(6):
        a = 60 * i; r = math.radians(a); puff(mv(hopleaf(.36), .8 * sin(r), .8 * cos(r), -a + 180), .06, .06, '#3f9038', step=.03)
        b = a + 30; r = math.radians(b); hop(.86 * sin(r), .86 * cos(r), .28, .08, '#a4d24e', leaves=False, rot=180 - b if False else 0, rows=5)
    plate(mv(text('WET', SLAB, .24), 0, .2), 0, .08, '#2f6d2b', .016); plate(mv(text('HOP', SLAB, .24), 0, -.1), 0, .08, '#2f6d2b', .016); plate(mv(text('FEST', SLAB, .12), 0, -.35), 0, .06, 'copper', .01)
    hang_tails(1.08, HOPR(), 'copper', low=-.9)

# ───────── OktoFEST ─────────
BLUE = '#1c8fd6'
BAV = lambda w=36: rib_bands('#ffffff', BLUE, w=w)              # plain stripes, not the Bavarian state diamonds
def checks(g, h, w=.2):
    sq = [box(i * w, j * w, (i + 1) * w, (j + 1) * w).buffer(-.003) for i in range(-6, 6) for j in range(-6, 6) if (i + j) % 2]
    plate(union(sq).intersection(g), h - .01, h + .014, BLUE, .003)
@design('oktofest', 'a', 'Blue & white checks', 'A blue and white checkerboard behind a frothy one-litre Masskrug, on a striped ribbon.')
def _():
    coin('#ffffff', 'gold', '#1257a0', 'Oktofest', 'Ein Prosit', font=GERMAN, size=.15, letter='#ffffff'); checks(circ(.72), .012); pint(-.08, -.02, .92, .03, '#f0a02c', 'mug')
    hang_neck(1.05, BAV(), 'gold')
@design('oktofest', 'b', 'Giant pretzel', 'A shiny salted pretzel hanging from a blue and white striped ribbon.')
def _():
    ctl = [(0, -.72, .0), (-.45, -.74, 0), (-.95, -.3, .0), (-.98, .35, 0), (-.55, .78, 0), (-.1, .5, .02), (.12, .1, .16), (.3, -.25, .1), (.52, -.62, .16)]
    left = ctl; right = [(-x, y, h) for x, y, h in ctl]; right[6] = (-.12, .1, -.03); 
    rl = [.2, .19, .17, .15, .13, .12, .11, .1, .1]
    path = left[::-1] + right[1:]; rr = rl[::-1] + rl[1:]
    plate(union([LineString([(x, y) for x, y, h in smooth_line(path)]).buffer(.2)]), -.2, -.08, 'gold', .04)
    tube(path, rr, '#a85418', stand=True, res=6)
    for q in (path[0], path[-1]): ball(q, .105, '#a85418', stand=True)
    for x, y in ((-.3, -.74), (-.05, -.7), (.22, -.76), (.5, -.6), (-.62, -.55), (.7, -.42), (-.9, -.1), (.9, -.05), (-.9, .28), (.88, .32), (-.68, .62), (.68, .62), (-.15, -.8), (.1, -.62), (-.8, -.32), (.4, -.7)):
        place(plate(box(-.03, -.03, .03, .03), -.03, .03, '#fff9ea', .01), (x, -.19 + .05 * max(0, abs(x) - .5), y), (.4, x * 3, y * 2))
    hang_bar(.72, BAV(), 'gold')
@design('oktofest', 'c', 'Lebkuchen heart', 'A gingerbread fair heart with piped icing, just like the ones at the Wiesn.')
def _():
    g = heart(1.16); puff(g, -.12, .2, '#8a4a1f/wood', soft=.18, step=.045); plate(g.buffer(-.02), -.2, -.1, 'gold', .03)
    e = g.buffer(-.1).exterior; n = 46
    for i in range(n): q = e.interpolate(i / n, True); ball((q.x, q.y, .08), (.062, .062, .05), '#ffffff' if i % 2 else BLUE, 12, stand=True)
    plate(mv(text('Oktofest', GERMAN, .27, 1.45), 0, .2), .07, .13, '#ffffff', .014)
    for sx in (-1, 1): puff(mv(leaf(.22, .12), sx * .12, -.32, sx * -70), .08, .04, '#5aa33a', step=.03)
    fl = union(rays(mv(circ(.08), 0, .1), 6)); puff(mv(fl, 0, -.32), .08, .05, '#ffffff', step=.03); ball((0, -.32, .13), .05, '#ffcf3a', 12, stand=True)
    for sx in (-1, 1): ball((sx * .42, -.1, .08), (.04, .04, .03), '#ffcf3a', 10, stand=True)
    tab(.6, 1.0, 'gold'); hang_tails(1.0, BAV(52), 'gold', low=-.75, bow=rib_stripes(*['#ffffff', 1, BLUE, 1] * 2, '#ffffff', 1))
def smooth_line(p, n=3):
    P = np.array(p, float)
    for _ in range(n): P = np.vstack([P[:1], np.stack([P[:-1] * .75 + P[1:] * .25, P[:-1] * .25 + P[1:] * .75], 1).reshape(-1, 3), P[-1:]])
    return P

# ───────── Pumpkin FEST: Halloween ─────────
HALLO = lambda: rib_stripes('#1c1524', 2, '#ff7a1a', 1, '#1c1524', 1, '#ff7a1a', 3, '#1c1524', 1, '#ff7a1a', 1, '#1c1524', 2)
def pumpkin(x, y, s, h, col='#f47a16', face=True, metal='gold', stem=True):
    for off, rx in ((-.62, .36), (.62, .36), (-.34, .42), (.34, .42), (0, .4)):
        z = {.62: 0, .34: .05, 0: .09}[abs(off)]; puff(mv(ellipse(rx, .74 - abs(off) * .14, off, 0), x, y, 0, s), h + z * s, .2 * s, col, step=.06 * s, soft=.3)
    if stem: puff(mv(soften(Polygon([(-.13, .6), (.13, .6), (.08, .85), (.2, 1.02), (.04, 1.06), (-.07, .86)]), .02), x, y, 0, s), h + .1 * s, .14 * s, '#5f8a30', step=.04 * s)
    if face:
        f = [Polygon([(-.5, .08), (-.16, .08), (-.3, .38)]), Polygon([(.5, .08), (.16, .08), (.3, .38)]), Polygon([(-.08, -.06), (.08, -.06), (0, .08)]),
             Polygon([(-.62, -.12), (-.4, -.22), (-.3, -.14), (-.2, -.27), (.16, -.27), (.26, -.15), (.4, -.22), (.62, -.12), (.44, -.44), (.2, -.54), (.14, -.42), (-.04, -.42), (-.1, -.56), (-.42, -.44)])]
        for q in f: q = mv(q, x, y, 0, s); plate(q.buffer(.03 * s), h + .1 * s, h + .3 * s, '#3a1405', .01); plate(q.buffer(-.012 * s), h + .28 * s, h + .32 * s, '#ffd53d/glow', .005)
@design('pumpkin_fest', 'a', "Jack-o'-lantern", 'A grinning carved pumpkin, lit from inside.')
def _():
    g = union([ellipse(.36, .66, -.62), ellipse(.36, .66, .62), ellipse(.42, .7, -.34), ellipse(.42, .7, .34), ellipse(.4, .74)]); g = A.scale(g, 1.12, 1.12, origin=(0, 0)); plate(soften(g, .03).buffer(.05), -.14, 0, 'gold', .04); pumpkin(0, 0, 1.12, -.02, stem=False)
    puff(soften(Polygon([(-.16, .7), (.16, .7), (.1, .98), (-.1, .98)]), .03), .05, .14, '#5f8a30', step=.04); hang_neck(.93, HALLO(), 'gold')
@design('pumpkin_fest', 'b', 'Midnight patch', 'Bats across a full moon, over a little pumpkin patch.')
def _():
    coin('#2d1b4e', 'copper', '#1c1524', 'PUMPKIN FEST', 'SPICED ALE', font=SPOOK, letter='#ff8c2a', size=.15); plate(circ(.42, .1, .2), 0, .03, '#ffe9a8/glow', .008)
    for x, y, r in ((.0, .32, .07), (.25, .12, .09), (.16, .42, .04)): plate(circ(r, x, y), .025, .035, '#f0cf7c', .002)
    for x, y, s, r in ((.12, .24, .32, 8), (-.42, .36, .2, -12), (.5, .5 - .1, .15, 15)): puff(mv(bat(s), x, y, r), .035, .04, '#120c18', step=.03)
    plate(Polygon([(-1, -1), (1, -1)] + [(x, -.32 + .06 * cos(x * 3)) for x in np.linspace(1, -1, 24)]).intersection(circ(.73)), 0, .04, '#3c5a26', .01)
    pumpkin(-.4, -.3, .22, .05, '#e8650f', False); pumpkin(.42, -.32, .24, .05, '#f08a22', False); pumpkin(0, -.36, .36, .09)
    hang_bar(1.05, rib_motif(rib_stripes('#ff7a1a', 1, '#2d1b4e', 6, '#ff7a1a', 1), [(bat(1), '#ff9a3a')], .4, 1, 40), 'copper')
@design('pumpkin_fest', 'c', 'Pumpkin keg', 'A pumpkin with a brass tap, pouring spiced ale into a mug.')
def _():
    g = A.scale(union([ellipse(.36, .66, -.62), ellipse(.36, .66, .62), ellipse(.4, .74), ellipse(.42, .7, .34), ellipse(.42, .7, -.34)]), .95, .95, origin=(0, 0)); plate(union([soften(g, .03).buffer(.05), rnd(box(-.34, -1.08, .34, -.4), .1)]), -.14, 0, 'bronze', .04)
    pumpkin(0, 0, .95, -.02, '#e96f14', False, stem=True)
    puff(mv(leaf(.5, .3), .06, .74, -70), .1, .06, '#4f8a30'); tube([(-.05, .72, .15), (-.3, .84, .15), (-.42, .7, .18), (-.55, .78, .15)], .02, '#4f8a30', stand=True)
    plate(circ(.17, 0, .1), .2, .34, 'gold', .03); tube([(0, .1, .3), (0, .1, .55), (0, .04, .62), (0, -.14, .62)], .065, 'gold', stand=True); tube([(0, .1, .45), (0, .34, .45)], .035, 'gold', stand=True); plate(rnd(box(-.17, .3, .17, .4), .05), .38, .52, '#1c1524', .02)
    tube([(0, -.14, .62), (0, -.5, .5)], .028, '#e58a1a', stand=True); pint(-.05, -.75, .52, .22, '#d9701a', 'mug')
    hang_tails(.93, rib_plaid('#e8701a', (.5, 14, '#1c1524', 150), (.0, 5, '#ffe2a8', 200)), 'bronze', low=-.95)

# ───────── Czech FEST ─────────
CZ = lambda: rib_stripes('#ffffff', 1, '#11457e', 1, '#d7141a', 1)
def czflag(g, h):
    x0, y0, x1, y1 = g.bounds; ym = (y0 + y1) / 2; tri_ = Polygon([(x0, y0), (x0 + (x1 - x0) * .48, ym), (x0, y1)])
    plate(g.intersection(box(x0, ym, x1, y1)).difference(tri_.buffer(.008)), h, h + .02, '#ffffff', .004); plate(g.intersection(box(x0, y0, x1, ym - .008)).difference(tri_.buffer(.008)), h, h + .02, '#d7141a', .004); plate(g.intersection(tri_), h, h + .02, '#11457e', .004)
@design('czech_fest', 'a', 'Map of Czechia', 'The real outline of Czechia filled with its flag, with a Saaz hop.')
def _():
    g = A.scale(shape(OUT['czechia']), 1.3, 1.3, origin=(0, 0)); g = soften(g, .01); plate(g.buffer(.06), -.16, 0, 'gold', .04); plate(g.buffer(.06).difference(g.buffer(-.01)), -.02, .08, 'gold', .015); czflag(g.buffer(-.005), 0)
    hop(.12, -.04, .62, .03, '#9ccb45'); t = mv(text('CZECH FEST', SLAB, .13, 1.2), .05, -.72); b = rnd(box(-.68, -.87, .78, -.57), .06); plate(b, -.1, .14, 'gold', .03); plate(t, .13, .19, '#11457e', .008)
    hang_neck(g.intersection(box(-.1, -2, .1, 2)).bounds[3] - .0, CZ(), 'gold')
@design('czech_fest', 'b', 'Dimpled mug', "The classic dimpled half-litre with thick wet foam, on the Czech flag.")
def _():
    coin('#ffffff', 'gold', '#ffffff', 'NA ZDRAVÍ', 'CZECH FEST', letter='#d7141a', size=.13); czflag(circ(.725), .005)
    g = rnd(box(-.4, -.52, .34, .26), .08); hd = rnd(box(.2, -.4, .64, .14), .14).difference(rnd(box(.3, -.26, .5, .0), .08)); plate(hd, .02, .12, 'whitegold', .03); plate(g.buffer(.04), .02, .08, 'whitegold', .02); puff(g, .06, .08, '#d98a1c', step=.05, soft=.06)
    for i in range(3):
        for j in range(3): puff(circ(.095, -.27 + i * .24, -.38 + j * .23), .12, .07, '#ffc14a', step=.03)
    puff(rnd(union([circ(.17, -.3, .32), circ(.2, -.02, .37), circ(.16, .24, .31), box(-.43, .12, .37, .32), circ(.07, -.3, .1)]), .03), .12, .13, '#fffaf0', step=.04, soft=.1)
    hang_bar(1.05, CZ(), 'gold')
@design('czech_fest', 'c', 'Prague skyline', 'Prague Castle and Charles Bridge over a river of amber lager.')
def _():
    coin('#5b8fd0', 'silver', '#11457e', 'CZECH FEST', 'PRAHA'); m = circ(.725)
    sp = lambda x, w, h, t: union([box(x - w, -.2, x + w, h), Polygon([(x - w * 1.15, h), (x + w * 1.15, h), (x, h + t)])])
    castle = union([box(-.8, -.2, .8, .02), sp(-.1, .07, .28, .34), sp(.1, .07, .28, .34), sp(.32, .05, .22, .42), box(-.17, -.2, .36, .22), sp(-.45, .06, .08, .22), sp(.6, .05, .06, .24), box(-.7, -.2, -.3, .08)]); plate(castle.intersection(m), 0, .05, '#fff0cf', .008)
    plate(union([box(x - .014, y, x + .014, y + .07) for x in np.arange(-.62, .66, .09) for y in (-.12,)] + [mv(leaf(.16, .05), x, .06) for x in (-.1, .1, .0, .22)]).intersection(m), .045, .055, '#11457e', .002)
    plate(union([Polygon([(x - w, h), (x + w, h), (x, h + t)]) for x, w, h, t in ((-.1, .085, .28, .34), (.1, .085, .28, .34), (.32, .062, .22, .42), (-.45, .07, .08, .22), (.6, .06, .06, .24))]).intersection(m), .045, .07, '#d7141a', .006)
    puff(box(-.8, -.8, .8, -.3).intersection(m), 0, .04, '#f0a42a', step=.05, soft=.04)
    br = box(-.8, -.4, .8, -.16).difference(union([ellipse(.13, .2, x, -.42) for x in (-.54, -.18, .18, .54)])); plate(br.intersection(m), .02, .1, 'silver', .015)
    for x in (-.54, -.18, .18, .54): plate(line([(x - .1, -.52), (x + .1, -.52)], .02), .03, .06, '#ffe0a0', .005)
    for x in (-.36, 0, .36): plate(union([box(x - .02, -.18, x + .02, -.07), circ(.025, x, -.05)]), .02, .08, '#3a3a44', .006)
    hang_tails(1.05, CZ(), 'silver', low=-.85)

# ───────── Xmas FEST ─────────
PLAID = lambda: rib_plaid('#b5172a', (.5, 16, '#14532d', 170), (.0, 7, '#14532d', 150), (.25, 2, '#ffe08a', 220))
def holly(x, y, s, h, rot=0):
    lf = polar(lambda t: 1, 8); L = leaf(1, .62); bites = union([circ(.11, sx * .34, v) for sx in (-1, 1) for v in (.2, .45, .7)]); L = L.buffer(.04).difference(bites)
    for a in (75, -75): puff(mv(L, x, y, a + rot, s), h, .1 * s, '#1f7a3a', step=.07 * s)
    for dx, dy in ((-.12, .1), (.12, .1), (0, -.08)): ball((x + dx * s, y + dy * s, h + .12 * s), .13 * s, '#d8182c', 14, stand=True)
@design('xmas_fest', 'a', 'Christmas tree', 'A decorated tree with a star on top and a mug of winter warmer.')
def _():
    tr = union([Polygon([(0, 1.05), (.42, .42), (-.42, .42)]), Polygon([(0, .75), (.62, -.08), (-.62, -.08)]), Polygon([(0, .35), (.84, -.68), (-.84, -.68)])]); tr = soften(tr, .03); tk = box(-.16, -.95, .16, -.6); st = mv(star(5, .27, .45), 0, 1.03)
    plate(union([tr, tk, st]).buffer(.06), -.14, 0, 'gold', .04); plate(tk, -.02, .06, '#7a4320/wood', .02)
    for p, h in ((Polygon([(0, .35), (.84, -.68), (.42, -.6), (0, -.7), (-.42, -.6), (-.84, -.68)]), 0), (Polygon([(0, .75), (.62, -.08), (.3, -.02), (0, -.1), (-.3, -.02), (-.62, -.08)]), .06), (Polygon([(0, 1.05), (.42, .42), (.2, .46), (0, .4), (-.2, .46), (-.42, .42)]), .12)): puff(soften(p, .03), h, .1, '#1c7c40', step=.05, soft=.12); plate(soften(p, .03), -.02, h + .012, '#1c7c40', .01)      # solid down to the metal
    for y, w, h in ((.2, .5, .2), (-.38, .72, .13)): tube([(x, y - .13 * (1 - (x / w) ** 2) + .1 * x, h + .02) for x in np.linspace(-w * .85, w * .85, 12)], .02, 'gold', stand=True)
    for x, y, c, h in ((-.2, .55, '#e8283c', .23), (.12, .32, '#ffd23a', .2), (-.4, .08, '#4ab0e8', .15), (.36, .02, '#e8283c', .16), (.62, -.5, '#ffd23a', .09), (-.62, -.52, '#e8283c', .09), (.36, -.4 - .1, '#4ab0e8', .12)): ball((x, y, h), .075, c, 14, stand=True)
    pint(-.06, -.42, .44, .12, '#8f2f12', 'mug'); puff(st, .1, .14, 'whitegold', step=.03); plate(st, -.02, .112, 'whitegold', .01); hang_neck(1.34, PLAID(), 'gold')
@design('xmas_fest', 'b', 'Holly wreath', 'An evergreen wreath with berries, a red bow and gold lettering.')
def _():
    plate(circ(.72), -.12, 0, 'gold', .03); plate(circ(.68), 0, .015, '#b5172a', .004); plate(ring(1.02, .6), -.12, -.0, '#14532d', .04)
    rng = np.random.default_rng(4)
    for i in range(96): a = tau * i / 96; r = .82 + rng.uniform(-.1, .1); puff(mv(leaf(.3, .12), r * sin(a), r * cos(a), -math.degrees(a) - 90 + rng.uniform(-45, 45)), rng.uniform(0, .08), .05, ['#1f7a3a', '#2c9a4b', '#176330'][i % 3], step=.05)
    for i in range(11): a = tau * (i + .5) / 11; ball((.82 * sin(a), .82 * cos(a), .16), .065, '#e8283c' if i % 3 else 'gold', 14, stand=True)
    plate(mv(text('Xmas', XMAS, .3), 0, .12), .01, .08, 'whitegold', .014); plate(mv(text('FEST', XMAS, .2), 0, -.24), .01, .08, 'whitegold', .01)
    for sx in (-1, 1): puff(soften(Polygon([(0, -.82), (sx * .36, -.64), (sx * .4, -1.0)]), .06), .14, .12, '#d8182c', step=.04); puff(Polygon([(sx * .02, -.84), (sx * .3, -1.24), (sx * .14, -1.2), (sx * .06, -1.3)]), .1, .06, '#b5172a', step=.04)
    ball((0, -.82, .2), (.09, .09, .08), '#d8182c', 14, stand=True); hang_bar(1.04, rib_diag('#d8182c', '#ffffff', w=32), 'gold')
@design('xmas_fest', 'c', 'Bauble', 'A shiny tree bauble with a snowy band, holly and crossed candy canes.')
def _():
    plate(circ(1.03), -.14, 0, 'gold', .04); puff(circ(.98), -.05, .3, '#c4162c', soft=.95, step=.06)
    plate(rnd(box(-.2, .95, .2, 1.17), .03), -.12, .1, 'gold', .03)
    for y in (.38, -.38): plate(LineString([(x, y + .035 * sin(x * 22)) for x in np.linspace(-1, 1, 90)]).buffer(.03).intersection(circ(.94)), .05, .265, 'whitegold', .01)
    plate(box(-1, -.3, 1, .3).intersection(circ(.95)), .05, .252, '#fff8ea', .005); plate(text('XMAS FEST', XMAS, .26, 1.6), .24, .3, '#14733a', .012)
    for x, y in ((-.5, .6), (.5, .6), (-.5, -.6), (.5, -.6)): plate(mv(snowflake(.14, .03), x, y), .1, .24, '#ffffff', .006)
    holly(0, .62, .3, .25)
    for sx in (-1, 1):
        P = [(sx * .24, -.86, .22), (sx * 0, -.62, .26), (-sx * .13, -.5, .26), (-sx * .24, -.45, .25), (-sx * .28, -.56, .24)]; Q = smooth_line(P, 2)
        for k in range(len(Q) - 1): tube([Q[k], Q[k + 1]], .036, '#ffffff' if k % 2 else '#1f7a3a', stand=True, smooth=False, res=2)
    hang_tails(1.17, PLAID(), 'gold', low=-.85)
