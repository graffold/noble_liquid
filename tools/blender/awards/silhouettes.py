"""Simple ONE-COLOUR versions of the chosen awards, for the vinyls on cans and bottles:
python silhouettes.py [preview.png]   ->  data/award_silhouettes.json   (no 3D render, takes a second)
Drawn bold on purpose: a label is small, so each one is a big outer shape plus one cut-out clue."""
import sys, os, json
from math import sin, cos, pi, tau
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
from kit import A, Polygon, Point, LineString, box, union, circ, ring, ellipse, mv, flip, rnd, soften, line, star, heart, leaf, snowflake, crescent, bat, text, shapely
OUT = os.path.join(HERE, '..', '..', '..', 'data', 'award_silhouettes.json'); GAP = .07; D = {}
def sil(slug): return lambda f: D.__setitem__(slug, f())
def cut(g, *hs):
    for h in hs: g = g.difference(h)
    return g
def halo(over, under, gap=GAP): return union([over, under.difference(over.buffer(gap))])      # a clear gap keeps two parts readable in one colour
def ribbon(y, w=.52, h=.62): return Polygon([(-w, y + h), (w, y + h), (w * .55, y), (-w * .55, y)])
def vee(y): return union([Polygon([(sx * .06, y), (sx * .42, y), (sx * .8, y + .7), (sx * .36, y + .7)]) for sx in (-1, 1)])
def medal(g, top=1.0, rib=None): return union([g, (rib or ribbon)(top + GAP)])
def foam(w, y): return union([circ(w * .42, -w * .62, y), circ(w * .52, 0, y + w * .12), circ(w * .42, w * .62, y), box(-w * .95, y - w * .3, w * .95, y)])
def mug(s=1, dimples=True):
    b = rnd(box(-.42, -.55, .3, .3), .06); h = cut(rnd(box(.2, -.4, .66, .2), .16), rnd(box(.2, -.24, .5, .04), .08)); g = union([b, h, A.translate(foam(.4, .42), -.06, 0)])
    return mv(cut(g, *([rnd(box(x - .07, -.42, x + .07, .12), .05) for x in (-.23, .11)] if dimples else [])), 0, 0, 0, s)
def snifter(s=1): return mv(union([cut(ellipse(.42, .48, 0, .12), box(-1, .44, 1, 1)), box(-.05, -.6, .05, -.3), rnd(box(-.3, -.68, .3, -.57), .04)]), 0, 0, 0, s)

@sil('big_fest')            # snifter with a snowflake in it
def _(): return medal(union([cut(circ(1), mv(union([ellipse(.42, .46, 0, .12), box(-.06, -.6, .06, -.3), rnd(box(-.3, -.7, .3, -.55), .05)]), 0, .06, 0, 1.2)), mv(snowflake(.42, .055), 0, .2)]), rib=vee)
@sil('sweetheart_sour_fest')
def _():
    h = heart(1); h = mv(h, 0, 0, 0, 2.0 / (h.bounds[2] - h.bounds[0])); c = h.centroid.y; ch = union([circ(.24, -.32, c - .16), circ(.24, .3, c - .24), line([(-.3, c), (.1, c + .52)], .08), line([(.3, c), (.1, c + .52)], .08), mv(leaf(.46, .24), .1, c + .5, -75)])
    return union([cut(h, ch), vee(h.bounds[3] - .08).difference(h.buffer(GAP))])
@sil('irish_fest')          # trinity knot
def _():
    P = [(.98 / 1.0 * (sin(t) + 2 * sin(2 * t)) / 3, (cos(t) - 2 * cos(2 * t)) / 3) for t in [tau * i / 160 for i in range(161)]]
    n = len(P) - 1; g = line(P, .2); cen = LineString(P); seg = lambda i, w, k=9: LineString([P[(i + j) % n] for j in range(-k, k + 1)]).buffer(w, cap_style=2)
    X = [(i, j) for i in range(n) for j in range(i + 12, n - (12 if i < 12 else 0)) if (P[i][0] - P[j][0]) ** 2 + (P[i][1] - P[j][1]) ** 2 < .0006]; done = []
    for i, j in X:                                                       # weave: over, under, over
        if any(abs(i - a) < 6 and abs(j - b) < 6 for a, b in done): continue
        done.append((i, j)); o = i if len(done) % 2 else j; g = union([g.difference(seg(o, .16, 7)), seg(o, .1, 8)])
    return medal(union([ring(1.0, .87), mv(g, 0, .04, 180, .76)]))
@sil('pale_fest')           # the perfect pint
def _():
    g = Polygon([(-.56, .5), (.56, .5), (.4, -.95), (-.4, -.95)]); g = cut(rnd(g, .06), rnd(Polygon([(-.38, .3), (-.24, .3), (-.19, -.7), (-.28, -.7)]), .03)); f = A.translate(foam(.68, .72), 0, .05)
    return union([halo(f, g), *[mv(Polygon([(-.13, 0), (.13, 0), (.15, -.5), (0, -.38), (-.15, -.5)]), sx * .24, -1.02, sx * 14) for sx in (-1, 1)]])
@sil('lager_fest')          # marigold with a mug
def _(): return medal(cut(union([circ(.76)] + [circ(.2, .82 * sin(tau * i / 13), .82 * cos(tau * i / 13)) for i in range(13)]), ring(.68, .61), mv(mug(.8), -.04, -.02)))
@sil('kolsch_fest')          # punch card and a skinny Stange glass
def _(): return medal(cut(circ(1), *[circ(.1, .8 * sin(tau * i / 10), .8 * cos(tau * i / 10)) for i in range(10)], union([rnd(box(-.2, -.52, .2, .2), .03), A.translate(foam(.2, .34), 0, .03)])))
@sil('hazy_fest')           # haze swirl round a glass
def _():
    arm = Polygon([(r * sin(a + 1.5 * r), r * cos(a + 1.5 * r)) for a, rs in ((0, [i / 20 for i in range(4, 19)]), (.42, [i / 20 for i in range(18, 3, -1)])) for r in rs]); s = mv(snifter(.95), 0, .0)
    return medal(union([cut(circ(1), *[A.rotate(arm, 45 * i, origin=(0, 0)) for i in range(8)], s.buffer(.1)), s]), rib=vee)
@sil('harvest_fest')        # red barn
def _():
    b = Polygon([(-.85, -.85), (.85, -.85), (.85, .1), (.62, .62), (0, .98), (-.62, .62), (-.85, .1)]); d = box(-.36, -.85, .36, -.08); x = union([line([(-.36, -.85), (.36, -.08)], .11), line([(.36, -.85), (-.36, -.08)], .11), cut(d, box(-.27, -.76, .27, -.17))]).intersection(d)
    return medal(union([cut(b, d.buffer(.07, join_style=2), circ(.17, 0, .4)), x.intersection(box(-1, -.85, 1, 1))]), 1.0, vee)
@sil('wet_hop_fest')        # raindrop with a hop
def _():
    d = union([circ(.8, 0, -.2), Polygon([(-.72, .14), (.72, .14), (0, 1.12)])]).buffer(-.08).buffer(.08); hop = []
    for r, (w, n) in enumerate(((.16, 1), (.2, 2), (.2, 3), (.2, 2), (.18, 1))):
        for i in range(n): hop.append(mv(leaf(.42, .27), (i - (n - 1) / 2) * .27, .32 - r * .2, 180))
    h = None
    for p in hop[::-1]: h = p if h is None else union([p, h.difference(p.buffer(.035))])
    return medal(cut(d, mv(h, 0, -.12, 0, .95), *[mv(leaf(.4, .2), 0, .22, a) for a in (-62, 62)]), 1.05)
@sil('oktofest')            # giant pretzel
def _():
    R = [(0, -.62), (.45, -.66), (.86, -.3), (.95, .2), (.68, .62), (.3, .56), (.02, .2), (-.3, -.3), (-.55, -.62)]
    pts = R
    for _i in range(4): pts = [pts[0]] + [q for a, b in zip(pts, pts[1:]) for q in ((a[0] * .75 + b[0] * .25, a[1] * .75 + b[1] * .25), (a[0] * .25 + b[0] * .75, a[1] * .25 + b[1] * .75))] + [pts[-1]]
    a = line(pts, .27); g = union([a, flip(a), line([(-.5, -.63), (.5, -.63)], .27)])
    return medal(cut(g, *[circ(.045, x, y) for x, y in ((-.86, .2), (.86, .2), (-.66, -.42), (.66, -.42), (-.5, .58), (.5, .58))]), .72)
@sil('pumpkin_fest')
def _():
    g = union([ellipse(.5, .78, x, 0) for x in (-.52, 0, .52)] + [Polygon([(-.1, .7), (.1, .7), (.2, 1.08), (.0, 1.05)])]); t = Polygon([(-.17, 0), (.17, 0), (0, .3)])
    m = Polygon([(-.66, -.12), (-.36, -.24), (-.26, -.1), (-.12, -.27), (.12, -.27), (.26, -.1), (.36, -.24), (.66, -.12), (.42, -.5), (.22, -.6), (.12, -.44), (-.12, -.44), (-.22, -.6), (-.42, -.5)])
    return union([cut(g, mv(t, -.38, .1, 0, 1.15), mv(t, .38, .1, 0, 1.15), mv(t, 0, -.12, 0, .55), m), vee(.86).difference(g.buffer(GAP))])
@sil('czech_fest')          # dimpled mug
def _():
    b = rnd(box(-.6, -.85, .5, .5), .1); h = cut(rnd(box(.3, -.6, 1.0, .35), .25), rnd(box(.3, -.38, .78, .13), .13)); f = A.translate(foam(.6, .78), -.05, 0)
    return union([halo(f, cut(union([b, h]), *[circ(.13, x, y) for x in (-.38, -.05, .28) for y in (.2, -.17, -.54)])), ribbon(1.2, .5, .5)])
@sil('xmas_fest')           # tree with a mug
def _():
    t = union([Polygon([(-w, y), (w, y), (0, y + h)]) for w, y, h in ((.92, -.8, .95), (.72, -.28, .85), (.5, .22, .7))]).buffer(-.03).buffer(.05); s = mv(star(5, .27, .45), 0, 1.08)
    return union([halo(s, t, .04), cut(box(-.15, -1.08, .15, -.8), box(0, 0, 0, 0))]).difference(union([mv(mug(.62, False), -.04, -.4), circ(.07, -.2, .2), circ(.07, .2, .3), circ(.07, .5, -.62), circ(.07, -.56, -.6)]))

def star_up(x, y, r): return mv(star(4, r, .32), x, y)
def plinth(y, w=.8): return union([box(-w * .8, y - .16, w * .8, y), box(-w, y - .4, w, y - .16 - GAP)])
@sil('brew_town_usa')       # little shops in front of a giant mug
def _():
    b = rnd(box(-.62, -.9, .5, .85), .06); h = cut(rnd(box(.3, -.35, 1.05, .7), .25), rnd(box(.3, -.13, .83, .48), .13)); f = A.translate(foam(.66, 1.1), -.06, 0)
    m = halo(f, cut(union([b, h]), *[rnd(box(x - .08, .0, x + .08, .6), .06) for x in (-.36, -.06, .24)])); w = lambda x, y: box(x - .055, y - .07, x + .055, y + .07)
    s = union([box(-.95, -.95, -.5, -.4), Polygon([(-.5, -.95), (-.08, -.95), (-.08, -.3), (-.29, -.06), (-.5, -.3)]), box(-.08, -.95, .36, -.45), Polygon([(.36, -.95), (.8, -.95), (.8, -.32), (.58, -.1), (.36, -.32)])])
    s = cut(s, *[w(x + d, y) for x, y in ((-.72, -.6), (-.29, -.45), (.14, -.65), (.58, -.45)) for d in (-.1, .1)], *[box(x - .07, -.95, x + .07, -.74) for x in (-.29, .58)])
    return union([halo(s, m), plinth(-.95 - GAP, 1.0)])
@sil('stars_and_steins_cup')# Liberty's torch
def _():
    f = Polygon([(-.34, .5), (-.5, .82), (-.46, 1.2), (-.3, 1.02), (-.2, 1.4), (.06, 1.85), (.1, 1.4), (.24, 1.2), (.42, 1.5), (.5, 1.0), (.42, .7), (.32, .5)]); f = soften(f.buffer(.03), .02)
    inner = Polygon([(-.16, .5), (-.2, .74), (0, 1.12), (.12, .86), (.2, .7), (.14, .5)])
    c = union([box(-.62, .3, .62, .44), Polygon([(-.56, .1), (.56, .1), (.24, -.16), (-.24, -.16)])] + [box(x - .045, .1, x + .045, .3) for x in (-.5, -.25, 0, .25, .5)])
    return union([cut(f, inner), c, Polygon([(-.2, -.16 - GAP), (.2, -.16 - GAP), (.13, -1.05), (-.13, -1.05)]), plinth(-1.05 - GAP, .72)])
@sil('continental_beer_cup')# compass rings round a glass
def _():
    C = .55; o = A.translate(ring(1.0, .86), 0, C); hoop = lambda rx, ry, w, a: A.translate(A.rotate(ellipse(rx, ry).difference(ellipse(rx - w, ry - w)), a, origin=(0, 0)), 0, C); g = mv(snifter(.8), 0, C)
    r = halo(hoop(1.18, .36, .12, 16), o, .06); g = g.buffer(.02); r = r.difference(g.buffer(.09))
    return union([r, g, star_up(0, 1.78, .2), Polygon([(-.12, -.5), (.12, -.5), (.3, -.95), (-.3, -.95)]), plinth(-.95 - GAP, .8)])
@sil('midnight_malt_cup')   # cauldron under a moon
def _():
    p = union([ellipse(.86, .68, 0, -.25).difference(box(-2, .22, 2, 2)), rnd(box(-.8, .16, .8, .36), .08)] + [mv(Polygon([(-.1, .1), (.1, .1), (.05, -.3), (-.05, -.3)]), sx * .48, -.8, sx * 14) for sx in (-1, 1)] + [A.translate(ring(.2, .1), sx * .9, -.12) for sx in (-1, 1)])
    b = union([circ(.2, -.45, .5), circ(.26, -.05, .56), circ(.18, .38, .5)]).difference(box(-2, -2, 2, .43)); t = text('XXX', 'alfa-slab-one', .36, .95)
    return union([cut(p, A.translate(t, 0, -.26)), b, mv(crescent(.46, .42, .84), .0, 1.4, -20), star_up(-.72, 1.15, .19), star_up(.74, 1.35, .19)])
@sil('wood_and_barrel_aged_beer')
def _():
    b = Polygon([(-.5, -.7), (-.72, -.3), (-.78, .05), (-.72, .4), (-.52, .8), (.52, .8), (.72, .4), (.78, .05), (.72, -.3), (.5, -.7)]); b = soften(b, .1); h = union([box(-1, y - .035, 1, y + .035) for y in (.47, -.37)] + [box(x - .025, y0, x + .025, y1) for x in (-.3, 0, .3) for y0, y1 in ((.5, 1), (-.34, .44), (-1, -.4))])
    H = line([(.6, .62), (1.02, .7), (1.2, .35), (1.05, -.1), (.68, -.35)], .15); H = union([H, flip(H)]).difference(b.buffer(-.02))
    return union([cut(b, h), H, A.translate(foam(.56, 1.0), 0, .05), Polygon([(-.12, -.7 - GAP), (.12, -.7 - GAP), (.32, -1.1), (-.32, -1.1)]), plinth(-1.1 - GAP, .72)])

def pieces(g):
    """Cut every shape through its holes so each piece is a plain outline (the game fills those)."""
    out = []; g = g.buffer(0).buffer(-.004).buffer(.004)
    todo = [p for p in getattr(g, 'geoms', [g])]
    while todo:
        p = todo.pop()
        if p.geom_type != 'Polygon' or p.area < .0015: continue
        if not p.interiors: out.append(p.simplify(.004)); continue
        x = Polygon(p.interiors[0]).representative_point().x; a, b, c, d = p.bounds
        for s in (box(a - 1, b - 1, x, d + 1), box(x, b - 1, c + 1, d + 1)): q = p.intersection(s); todo += list(getattr(q, 'geoms', [q]))
    return out
def build():
    R = {}
    for k, g in D.items():
        a, b, c, d = g.bounds; s = 1 / max(c - a, d - b); g = A.scale(A.translate(g, -(a + c) / 2, -(b + d) / 2), s, -s, origin=(0, 0)); g2 = A.scale(g, 2, 2, origin=(0, 0))
        flat = lambda r: [round(v / 2, 4) for xy in list(r.coords)[:-1] for v in xy]; whole = [p.simplify(.004) for p in getattr(g2, 'geoms', [g2]) if p.area > .0015]
        R[k] = {'fill': [flat(p.exterior) for p in pieces(g2)], 'outline': [flat(r) for p in whole for r in (p.exterior, *p.interiors)]}
    return R
if __name__ == '__main__':
    R = build(); open(OUT, 'w').write('{\n' + ',\n'.join(f'"{k}": ' + json.dumps(v, separators=(',', ':')) for k, v in R.items()) + '\n}\n'); print(len(R), 'silhouettes', os.path.getsize(OUT) // 1024, 'KB')
    if len(sys.argv) > 1:
        from PIL import Image, ImageDraw
        W = Image.new('RGB', (9 * 200, 2 * 290), '#b5432e'); K = 4
        for i, v in enumerate(R.values()):
            for size, ox, oy in ((180, 10, 10), (56, 20, 210), (28, 110, 224)):
                m = Image.new('L', (size * K, size * K)); d = ImageDraw.Draw(m)
                for p in v['fill']: d.polygon([((q + .5) * size * K) for q in p], fill=255)
                m = m.resize((size, size), Image.LANCZOS); W.paste('#fff6e0', (i % 9 * 200 + ox, i // 9 * 290 + oy), m)
        W.save(sys.argv[1])
