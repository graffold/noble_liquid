"""Renders the FEST festival props (tents, stage, judges' table…) to assets/fest/.

  python tools/blender/fest/build.py            all of them
  python tools/blender/fest/build.py tent stage  just these

1 Blender unit = 100 game pixels. x = right, y = away from the viewer, z = up. (0,0,0) is
the spot on the ground the game places the prop by (its front edge). Same 3/4 view as the
taproom bar and tables. Images are twice game size; fest_meta.json says where (0,0,0) is.
"<name>_tint.png" holds only the cloth that takes the brewery's colour, in white.
"""
import json, math, os, sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'awards'))
import kit
from kit import *
from random import Random

_plain = kit.M
def M(name):
    """The awards' materials, plus wood grain ('/wood' runs along x, '/post' runs up) and woven cloth ('/matte')."""
    if name in bpy.data.materials: return bpy.data.materials[name]
    post = name.endswith('/post'); m = _plain(name.replace('/post', '/wood')); m.name = name
    if not name.endswith(('/wood', '/post', '/matte')): return m
    nt = m.node_tree; b = nt.nodes['Principled BSDF']; add = nt.nodes.new; col = b.inputs['Base Color'].default_value[:]
    tc = add('ShaderNodeTexCoord'); mp = add('ShaderNodeMapping'); nz = add('ShaderNodeTexNoise'); bp = add('ShaderNodeBump')
    nt.links.new(tc.outputs['Object'], mp.inputs[0]); nt.links.new(mp.outputs[0], nz.inputs['Vector'])
    nt.links.new(nz.outputs[0], bp.inputs['Height']); nt.links.new(bp.outputs[0], b.inputs['Normal'])
    cloth = name.endswith('/matte')
    mp.inputs['Scale'].default_value = (7, 7, 1.6) if cloth else ((28, 28, 1.6) if post else (1.6, 28, 28))
    nz.inputs['Scale'].default_value = 1.5; nz.inputs['Detail'].default_value = 2 if cloth else 5
    bp.inputs['Strength'].default_value = .35 if cloth else .4; bp.inputs['Distance'].default_value = .05 if cloth else .02
    rp = add('ShaderNodeValToRGB'); e = rp.color_ramp.elements; k = .88 if cloth else .5
    e[0].position, e[1].position = (.3, .7) if cloth else (.36, .6)
    e[0].color = (*[c * k for c in col[:3]], 1); e[1].color = (*[min(1, c * (1.0 if cloth else 1.25)) for c in col[:3]], 1)
    nt.links.new(nz.outputs[0], rp.inputs[0]); nt.links.new(rp.outputs[0], b.inputs['Base Color'])
    return m
kit.M = M

OUT = os.path.join(HERE, '..', '..', '..', 'assets', 'fest')
ELEV = math.radians(40)
PX = 200                                   # image pixels per unit (game pixel x 2)
TINT = '#fefefe/matte'                     # cloth in this colour goes in the _tint picture
CLOTH, WOOD, DARK, STEEL = '#f6efdf/matte', '#a8753f/wood', '#6d4524/post', 'silver'

def quad(a, b, c, d, mat, thick=.012):
    o = obj([a, b, c, d], [(0, 1, 2, 3)], mat, smooth=False)
    m = o.modifiers.new('s', 'SOLIDIFY'); m.thickness = thick
    me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get())); o.modifiers.clear(); o.data = me
    return o
def pole(x, y, z0, z1, r=.022, mat=STEEL): return tube([(x, y, z0), (x, y, z1)], r, mat, smooth=False)
def planks(x0, x1, y0, y1, z, n, mats=(WOOD, '#9c6b38/wood', '#b17e47/wood'), th=.04):
    d = (y1 - y0) / n
    for i in range(n): block(((x0 + x1) / 2, y0 + d * (i + .5), z), (x1 - x0, d - .012, th), mats[i % len(mats)], .008)
def keg(x, y, z=0, s=1.0):
    place(lathe([(.0, 0), (.12, 0), (.13, .02), (.13, .09), (.118, .105), (.13, .12), (.13, .24), (.118, .255), (.13, .27), (.13, .34), (.12, .36), (.09, .36), (.09, .34), (0, .34)], STEEL, 32, 1), (x, y, z), s=s)
def glass(x, y, z, col='#e8a93a', s=1.0):
    place(lathe([(0, 0), (.022, 0), (.03, .075), (0, .075)], col, 16, 0), (x, y, z), s=s)
    place(lathe([(0, 0), (.031, 0), (.031, .016), (0, .02)], '#fffaf0/matte', 16, 0), (x, y, z + .075 * s), s=s)

ROPE, BRASS, CHALK = '#cdb283/matte', 'gold', '#f4f1e6/matte'
def rope(pts, r=.011):
    tube(pts, r, ROPE)
def coil(x, y, z0, z1, r, n=6):                                   # rope wound round a post
    tube([(x + r * cos(t), y + r * sin(t), z0 + (z1 - z0) * t / (n * tau)) for t in np.linspace(0, n * tau, n * 14)], .013, ROPE)
def stitches(a, b, n, y=0):                                       # dashed seam
    for i in range(n):
        p, q = [tuple(a[k] + (b[k] - a[k]) * (i + f) / n for k in range(3)) for f in (.2, .75)]
        tube([p, q], .0045, '#8a7a5c/matte', smooth=False)
def pretzel(x, y, z, s=1.0, up=False):
    t = np.linspace(-.12, pi + .12, 40); pts = [((.055 * cos(a) + .035 * cos(3 * a)) * s, (.06 * sin(a) + .028 * abs(sin(2 * a))) * s, .012 * sin(3 * a)) for a in t]
    pts = [(-.035 * s, .0, .01)] + pts[::-1] + [(.035 * s, .0, .01)]
    o = tube(pts, .013 * s, '#a85a22'); place(o, (x, y, z), (pi / 2 if up else 0, 0, 0))
def bunting(a, b, sag, n, cols):
    P = [tuple(a[k] + (b[k] - a[k]) * t - (sag * sin(pi * t) if k == 2 else 0) for k in range(3)) for t in np.linspace(0, 1, n * 2 + 1)]
    tube(P, .006, ROPE)
    for i in range(n):
        p, q = P[2 * i], P[2 * i + 1]; m = [(p[k] + q[k]) / 2 for k in range(3)]
        quad(p, q, (m[0], m[1] - .01, m[2] - .1), (m[0] - .001, m[1] - .01, m[2] - .1), cols[i % len(cols)], .004)
def leaf(x, y, z, a, s=1.0):
    place(ball((0, 0, 0), (.05 * s, .022 * s, .01 * s), ('#5d8a3a/matte', '#6f9c46/matte', '#4c7431/matte')[int(abs(a) * 10) % 3], 8), (x, y, z), (.4 * sin(a * 3), .5, a))
def hop(x, y, z, s=1.0):
    for k in range(4):
        for j in range(5): ball((x + .02 * s * (1 - k * .2) * cos(j * tau / 5 + k), y + .02 * s * (1 - k * .2) * sin(j * tau / 5 + k), z - k * .02 * s), (.014 * s, .014 * s, .018 * s), '#a9c25a/matte', 6)
def garland(pts, n, seed=1):
    R = Random(seed); rope(pts, .008); P = np.array(pts)
    for i in range(n):
        f = i / n * (len(P) - 1); k = int(f); p = P[k] + (P[min(k + 1, len(P) - 1)] - P[k]) * (f - k)
        leaf(p[0] + R.uniform(-.03, .03), p[1] - .03, p[2] + R.uniform(-.03, .03), R.uniform(0, 6))
        if i % 4 == 0: hop(p[0], p[1] - .05, p[2] - .02)

def tent(printed=False):                                          # printed: all the canvas takes the colour (the player's own design goes on it)
    w, d, h, top, over = .85, .95, 1.5, 1.92, .07
    for x in (-w, w):
        pole(x, .03, 0, h); pole(x, d, 0, h)
    a = [(-w - over, -.05), (w + over, -.05), (w + over, d + over), (-w - over, d + over)]
    r0, r1 = (-.28, d / 2, top), (.28, d / 2, top)                       # ridge
    n = 8                                                                # striped front and back slopes
    lerp = lambda p, q, t: tuple(p[i] + (q[i] - p[i]) * t for i in range(3))
    f0, f1 = (*a[0], h), (*a[1], h)
    for i in range(n):
        m = TINT if printed or i % 2 == 0 else CLOTH
        p, q = lerp(f0, f1, i / n), lerp(f0, f1, (i + 1) / n)
        quad(p, q, lerp(r0, r1, (i + 1) / n), lerp(r0, r1, i / n), m)
        # scalloped valance
        pts = [(p[0], 0), (q[0], 0)] + [(q[0] + (p[0] - q[0]) * t, -.08 - .055 * math.sin(pi * t)) for t in np.linspace(0, 1, 9)]
        o = plate(Polygon(pts).buffer(0), -.008, .008, m, .003); place(o, (0, -.055, h))
    quad((*a[3], h), (*a[0], h), r0, r0, TINT); quad((*a[1], h), (*a[2], h), r1, r1, TINT)
    ball((-.28, d / 2, top + .02), .03, 'gold'); ball((.28, d / 2, top + .02), .03, 'gold')
    # counter: wooden top, cloth front with a coloured band
    block((0, .17, .2), (1.6, .3, .38), CLOTH, .02)
    block((0, .012, .2), (1.6, .014, .17), TINT, .004)
    block((0, .17, .41), (1.7, .38, .045), WOOD, .012)
    # details: wire-wrapped poles, seams, counter clutter
    for x in (-w, w): coil(x, .03, .5, .62, .03, 4); block((x, .03, .015), (.1, .1, .03), 'iron', .008)
    for x in (-w - over, w + over): rope([(x, -.05, h), (x + .03 * np.sign(x), -.06, h - .2), (x, -.05, h - .33)], .007)
    stitches((-.78, .003, .315), (.78, .003, .315), 26); stitches((-.78, .003, .085), (.78, .003, .085), 26)
    for x in (-.55, 0, .55): plate_ = plate(circ(.05), 0, .008, BRASS, .003); place(plate_, (x, .003, .2))
    block((-.25, .11, .438), (.13, .15, .012), '#3f4f63/matte', .004)                        # bar towel
    block((.3, .13, .438), (.2, .16, .01), '#6b4526/wood', .003)
    for i in range(3): pretzel(.25 + i * .05, .09 + i * .025, .455 + i * .006, .75)          # snack board
    place(lathe([(0, 0), (.04, 0), (.045, .1), (.036, .11), (0, .11)], '#bfd8df', 20, 1), (.72, .16, .433))   # tip jar
    for i in range(4): ball((.71 + .012 * i, .14, .45 + .012 * i), .014, BRASS, 8)
    quad((-.8, .1, .43), (-.68, .1, .43), (-.68, .15, .56), (-.8, .15, .56), '#23302a/matte', .012)            # little menu
    for i in range(3): block((-.74, .098 + i * .012, .47 + i * .028), (.075 - i * .012, .004, .008), CHALK, .001)
    # tap tower + a few poured beers
    tube([(-.12, .2, .43), (-.12, .2, .62), (.12, .2, .62), (.12, .2, .43)], .028, STEEL, smooth=False)
    for i, x in enumerate((-.08, 0, .08)):
        tube([(x, .19, .62), (x, .12, .615), (x, .11, .57)], .011, STEEL, smooth=False)
        tube([(x, .15, .64), (x, .15, .75)], [.012, .02], TINT, smooth=False)
    for i, x in enumerate((-.62, -.52, -.42, .45, .56)): glass(x, .1 + .06 * (i % 2), .433, ('#e8a93a', '#f0c65a', '#b8651f')[i % 3])

def _judges_extra():
    for i in range(13): tube([(-.96 + i * .16, -.014, .25), (-.955 + i * .16, -.02, .12), (-.965 + i * .16, -.012, .01)], [.004, .012, .017], CLOTH)
    stitches((-.98, -.022, .262), (.98, -.022, .262), 34)
    for x in (-.36, .34):
        place(lathe([(0, 0), (.05, 0), (.06, .06), (.04, .13), (.048, .16), (0, .16)], '#c5dde6', 24, 1), (x, .28, .405)); place(lathe([(0, 0), (.03, 0), (.03, .012), (0, .012)], STEEL, 16, 0), (x, .28, .565))
    for x in (-.95, .95):
        tube([(x, .3, .405), (x, .3, .7)], .008, BRASS, smooth=False); quad((x, .3, .7), (x - .13 * np.sign(x), .3, .66), (x - .001 * np.sign(x), .3, .6), (x, .3, .6), TINT, .006)
    for x in (-.68, 0, .68): block((x - .22, .33, .41), (.09, .06, .01), '#c99a5a/matte', .002); ball((x - .22, .33, .425), (.03, .02, .012), '#e6c98a/matte', 10)

def judges():
    _judges_extra()
    block((0, .2, .19), (2.0, .4, .36), CLOTH, .02)
    block((0, .2, .39), (2.06, .46, .03), '#fffaf0/matte', .01)
    block((0, -.012, .3), (2.0, .012, .09), TINT, .004)
    cols = ('#e8a93a', '#f0c65a', '#b8651f', '#4a2514', '#d9822b')
    for j, x in enumerate((-.68, 0, .68)):
        for i in range(5): glass(x - .2 + i * .1, .1 + .07 * (i % 2), .405, cols[(i + j) % 5], .85)
        c = block((x + .02, .3, .412), (.2, .13, .008), '#ffffff/matte', .002)
        for k in range(3): block((x + .02, .265 + k * .03, .418), (.14, .006, .003), '#6b6b75/matte', .001)
        tube([(x + .16, .26, .415), (x + .2, .34, .43)], .007, '#b8322c', smooth=False)

def stage():
    w, d = 2.2, 1.15
    block((0, d / 2, .11), (2 * w, d, .22), '#4b3222/wood', .02)
    planks(-w - .03, w + .03, -.02, d + .02, .235, 9)
    for i in range(14):                                                 # skirt
        x0 = -w + i * 2 * w / 14; quad((x0, -.025, 0), (x0 + 2 * w / 14, -.025, 0), (x0 + 2 * w / 14, -.025, .21), (x0, -.025, .21), TINT if i % 2 else CLOTH)
    for x in (-w + .08, w - .08):                                       # truss towers + beam
        for y in (.95, 1.08): pole(x - .05, y, .25, 1.95, .015); pole(x + .05, y, .25, 1.95, .015)
        for k in range(8): tube([(x - .05, .95, .3 + k * .2), (x + .05, .95, .5 + k * .2)], .008, STEEL, smooth=False)
    for z in (1.85, 1.95): tube([(-w, 1.0, z), (w, 1.0, z)], .015, STEEL, smooth=False)
    for k in range(20): tube([(-w + k * w / 10, 1.0, 1.85), (-w + (k + 1) * w / 10, 1.0, 1.95)], .007, STEEL, smooth=False)
    quad((-w + .2, 1.06, .3), (w - .2, 1.06, .3), (w - .2, 1.06, 1.8), (-w + .2, 1.06, 1.8), TINT, .01)
    for i in range(7):                                                  # stage lamps
        x = -w + .45 + i * (2 * w - .9) / 6
        tube([(x, .97, 1.83), (x, .9, 1.74)], .045, 'black', smooth=False); ball((x, .885, 1.72), .035, '#ffe9a8/glow', 12)
    for x in (-w + .32, w - .32):                                       # speakers
        block((x, .3, .52), (.34, .26, .54), '#201d22/matte', .02)
        for z, r in ((.4, .11), (.63, .065)):
            o = plate(circ(r), 0, .012, '#4a4650/matte', .004); place(o, (x, .168, z))
    bunting((-w + .1, .93, 1.8), (0, .93, 1.8), .12, 12, (TINT, CLOTH, '#f2c14e/matte')); bunting((0, .93, 1.8), (w - .1, .93, 1.8), .12, 12, (TINT, CLOTH, '#f2c14e/matte'))
    for i in range(9): x = -w + .35 + i * (2 * w - .7) / 8; tube([(x, 1.045, 1.78), (x + .015, 1.03, 1.0), (x - .01, 1.045, .32)], [.01, .022, .03], TINT)
    # drum kit
    o = lathe([(0, 0), (.17, 0), (.17, .2), (0, .2)], '#8e2f2b', 36, 0); place(o, (0, .86, .43), (pi / 2, 0, 0)); o = plate(circ(.155), 0, .008, CHALK, .002); place(o, (0, .655, .43)); o = plate(ring(.175, .155), 0, .014, STEEL, .004); place(o, (0, .656, .43))
    for x, z, rr in ((-.25, .6, .1), (.25, .6, .1), (-.1, .72, .075), (.1, .72, .075)):
        place(lathe([(0, 0), (rr, 0), (rr, .1), (0, .1)], '#8e2f2b', 28, 0), (x, .8, z)); place(lathe([(0, 0), (rr + .006, 0), (rr + .006, .014), (0, .016)], CHALK, 28, 0), (x, .8, z + .1))
    for x in (-.42, .42): tube([(x, .85, .25), (x, .85, .92)], .007, STEEL, smooth=False); place(lathe([(0, .012), (.12, 0), (0, -.004)], BRASS, 28, 0), (x, .85, .92), (.25, 0, 0))
    for x in (-1.2, 1.2):                                              # amps, wedges, cables
        block((x, .8, .42), (.32, .18, .34), '#3a2a20/matte', .02); block((x, .706, .39), (.27, .01, .23), '#8a7a5c/matte', .004); block((x, .706, .55), (.27, .01, .04), BRASS, .003)
        for k in range(4): ball((x - .08 + k * .055, .698, .55), .009, 'black', 8)
        o = block((x * .62, .12, .31), (.3, .16, .12), '#201d22/matte', .02)
        rope_ = tube([(x, .72, .27), (x * .9, .5, .265), (x * .72, .42, .265), (x * .55, .5, .265), (0, .4, .265)], .008, 'black')
    for i in range(3): block((0, -.16 + i * .06, .05 + i * .075), (.42, .1, .03), WOOD, .006)       # steps
    tube([(0, .35, .25), (0, .35, .72)], .011, 'black', smooth=False); ball((0, .34, .75), .035, 'iron', 14)

def hightop():
    place(lathe([(0, 0), (.13, 0), (.165, .12), (.175, .22), (.165, .32), (.13, .44), (0, .44)], DARK, 40, 1), (0, .18, 0))
    for z, r in ((.07, .152), (.15, .172), (.29, .172), (.37, .153)): place(lathe([(r, -.014), (r + .006, -.014), (r + .006, .014), (r, .014)], 'iron', 40, 0, cap=False), (0, .18, z))
    place(lathe([(0, 0), (.29, 0), (.3, .015), (.29, .03), (0, .03)], WOOD, 48, 0), (0, .18, .44))
    glass(-.13, .12, .47); glass(.11, .24, .47, '#b8651f'); glass(.02, .06, .47, '#f0c65a')
    for x, y in ((-.05, .27), (.17, .12)): place(lathe([(0, 0), (.036, 0), (.036, .005), (0, .005)], '#e9dcc0/matte', 20, 0), (x, y, .47))
    pretzel(-.05, .24, .485, .8)
    for i in range(12): a = i * tau / 12; tube([(.166 * cos(a), .18 + .166 * sin(a), .1), (.176 * cos(a), .18 + .176 * sin(a), .22), (.166 * cos(a), .18 + .166 * sin(a), .34)], .0025, '#3a2413/matte', smooth=False)

def picnic():
    planks(-.62, .62, .22, .66, .4, 4)
    for y in (.0, .8): planks(-.62, .62, y, y + .16, .22, 1)
    for x in (-.45, .45):
        tube([(x, .1, 0), (x, .34, .39)], .025, DARK, smooth=False); tube([(x, .86, 0), (x, .54, .39)], .025, DARK, smooth=False)
        block((x, .48, .21), (.05, .9, .04), DARK, .008)
    for x in (-.45, .45):
        for y in (.27, .38, .5, .61, .05, .11, .85, .91): ball((x, y, .421 if .2 < y < .7 else .241), .008, 'iron', 8)
    for x, y in ((-.12, .36), (.18, .54)):
        place(lathe([(0, 0), (.075, 0), (.09, .012), (.08, .01), (0, .006)], CHALK, 28, 0), (x, y, .421)); pretzel(x, y - .03, .44)
    block((.45, .55, .425), (.13, .1, .006), '#c8503c/matte', .002); block((.46, .55, .43), (.09, .07, .005), CHALK, .001)
    glass(-.3, .36, .42); glass(-.42, .55, .42, '#4a2514'); glass(.05, .5, .42, '#b8651f'); glass(.35, .35, .42, '#f0c65a')

def arch():
    for x in (-1.35, 1.35):
        coil(x, .06, .5, .72, .105, 5); coil(x, .06, 1.42, 1.54, .105, 3)
        garland([(x + .1 * cos(t * 2.2), .06 + .1 * sin(t * 2.2) - .02, .75 + t * .11) for t in np.linspace(0, 5.5, 30)], 34, 3)
        k = -.2 * np.sign(x); tube([(x, .06, 1.08), (x + k, .0, 1.1)], .012, 'iron', smooth=False)      # lantern
        place(lathe([(0, 0), (.035, 0), (.04, .02), (.04, .1), (.02, .13), (0, .13)], '#ffe3a0/glow', 16, 0), (x + k, 0, .93)); place(lathe([(.045, .1), (.05, .1), (.012, .16), (0, .16)], 'iron', 16, 0), (x + k, 0, .93)); place(lathe([(0, -.01), (.045, -.01), (.045, .01), (0, .01)], 'iron', 16, 0), (x + k, 0, .93))
        block((x, .06, .8), (.14, .14, 1.6), DARK, .02); block((x, .06, .06), (.26, .26, .12), '#7d7a76/matte', .02); ball((x, .06, 1.66), .075, 'gold', 18)
        place(lathe([(0, 0), (.13, 0), (.17, .2), (.15, .22), (0, .22)], WOOD, 24, 0), (x * 1.22, -.02, 0))
        for i in range(9): ball((x * 1.22 + .09 * cos(i * 2.4), -.02 + .07 * sin(i * 2.4), .27 + .03 * (i % 3)), .05, ('#e4572e/matte', '#f2c14e/matte', '#fff4d8/matte', '#5d8a3a/matte')[i % 4], 10)
    pts = [(-1.28, 1.18), (1.28, 1.18)] + [(1.28 * cos(t), 1.5 + .2 * sin(t)) for t in np.linspace(0, pi, 24)]
    o = plate(Polygon(pts), -.02, .02, TINT, .01); place(o, (0, .0, 0))
    garland([(1.3 * cos(t), -.03, 1.52 + .2 * sin(t)) for t in np.linspace(pi, 0, 40)], 90, 5)
    bunting((-1.25, -.03, 1.17), (1.25, -.03, 1.17), .06, 17, (CLOTH, '#f2c14e/matte', TINT))
    o = plate(Polygon(pts).difference(Polygon(pts).buffer(-.03)), -.01, .035, 'gold', .008); place(o, (0, .0, 0))

def pole_():
    block((0, .05, .05), (.22, .22, .1), '#7d7a76/matte', .02); tube([(0, .05, 0), (0, .05, 1.6)], [.03, .02], DARK, smooth=False); ball((0, .05, 1.62), .035, 'gold', 14)
    coil(0, .05, .35, .5, .032, 5); coil(0, .05, 1.4, 1.48, .026, 4); garland([(.04 * cos(t * 2), .05 + .04 * sin(t * 2), .55 + t * .09) for t in np.linspace(0, 8, 30)], 30, 2)
def hay():
    from random import Random
    R = Random(4)
    for x, y, z, r in ((-.2, .15, .13, .05), (.2, .18, .13, -.04), (0, .17, .38, .1)):
        block((x, y, z), (.38, .25, .24), '#d8b04c/matte', .03, r)
        for k in (-.1, .1): block((x + k, y, z), (.012, .262, .252), '#7a5a2c/matte', .003, r)
        for _ in range(70):
            a, b, c = x + R.uniform(-.17, .17), y - .13, z + R.uniform(-.1, .1); tube([(a, b + .01, c), (a + R.uniform(-.04, .04), b - .015, c + R.uniform(-.03, .03))], .004, '#edcf77/matte', smooth=False)
def kegs():
    for x, y, z in ((-.15, .2, 0), (.15, .22, 0), (0, .2, .36)):
        keg(x, y, z); place(lathe([(.1335, .15), (.1345, .15), (.1345, .21), (.1335, .21)], ('#b5443a', '#2f7d78', '#d08a2e')[int(x * 20) % 3], 40, 0, cap=False), (x, y, z))
        place(lathe([(0, 0), (.03, 0), (.03, .02), (.012, .03), (0, .03)], BRASS, 16, 0), (x, y, z + .34))
        for a in (0, pi): block((x + .1 * cos(a), y + .1 * sin(a), z + .352), (.012, .06, .014), 'black', .003)
    tube([(.0, .2, .73), (.03, .1, .8), (.18, .06, .7), (.26, .04, .3), (.3, .02, .02)], .012, 'black')
def board():
    for y0, y1 in ((0, .1), (.22, .12)):
        for x in (-.2, .2): tube([(x, y0, 0), (x, y1, .66)], .018, DARK, smooth=False)
    o = quad((-.2, .015, .1), (.2, .015, .1), (.2, .1, .64), (-.2, .1, .64), '#23302a/matte', .015)
    at = lambda u, v: (u, .004 + .085 * (v - .1) / .54, v)                                    # chalk drawing
    for v, a, b in ((.54, -.13, .13), (.47, -.15, .02), (.42, -.15, .05), (.37, -.15, -.02), (.32, -.15, .04)): tube([at(a, v), at((a + b) / 2, v + .006), at(b, v)], .006, CHALK)
    tube([at(.08, .3), at(.08, .45), at(.15, .45), at(.15, .3), at(.08, .3)], .006, '#f2c14e/matte', smooth=False); tube([at(.15, .42), at(.18, .4), at(.15, .34)], .006, '#f2c14e/matte')
    for u in (.09, .115, .14): ball(at(u, .46), .014, CHALK, 8)
    tube([at(-.13, .22), at(.0, .17), at(.13, .22)], .006, '#8fb356/matte'); block((-.2 + .2, -.03, .115), (.4, .05, .012), WOOD, .003); block((.1, -.03, .126), (.05, .012, .012), CHALK, .003)
    quad((-.2, .01, .6), (.2, .01, .6), (.2, .015, .66), (-.2, .015, .66), WOOD, .02)
def flower(x, y, z, col, s=1.0):
    for k in range(6):
        a = k * tau / 6; ball((x + .026 * s * cos(a), y - .012, z + .026 * s * sin(a)), (.019 * s, .01, .019 * s), col, 8)
    ball((x, y - .02, z), (.014 * s, .012, .014 * s), '#f2c14e/matte' if col != '#f2c14e/matte' else '#7a431c/matte', 8)

def planter():
    R = Random(4)
    place(lathe([(0, 0), (.14, 0), (.175, .11), (.17, .22), (0, .22)], '#5a3820/wood', 32, 1), (0, .18, 0))
    for z, rr in ((.045, .158), (.18, .177)): place(lathe([(rr - .01, -.011), (rr + .004, -.011), (rr + .004, .011), (rr - .01, .011)], 'iron', 32, 0, cap=False), (0, .18, z))
    for i in range(150):                                                    # a leafy bush ...
        a, u = R.uniform(0, tau), R.uniform(0, 1); r = .2 * math.sqrt(1 - u * u * .7)
        leaf(r * cos(a), .18 + r * .8 * sin(a), .24 + .26 * u, a, R.uniform(1.0, 1.5))
    ball((0, .18, .3), (.16, .13, .15), '#3f6329/matte', 16)
    for i, (x, z) in enumerate([(-.15, .3), (-.05, .27), (.06, .29), (.16, .31), (-.1, .38), (.01, .37), (.11, .4), (-.04, .46), (.06, .49), (-.17, .42), (.18, .43)]):
        flower(x, .03 + abs(x) * .2, z, ('#e4572e/matte', '#fff4d8/matte', '#f2c14e/matte', '#d9688f/matte')[i % 4], 1.15)   # ... with flowers

# ── What each kind of brewery puts out ───────────────────────────────────────
def signpost():                                                    # the game hangs the brewery's emblem on it, centre 1.72 up
    for a, b in (((-.3, .05, .0), (0, .05, .3)), ((.3, .05, 0), (0, .05, .3))): tube([a, b], .035, DARK, smooth=False)
    pole(0, .05, 0, 1.3, .05, DARK); coil(0, .05, .5, .62, .06, 4); block((0, .05, .03), (.7, .22, .06), DARK, .015)
    garland([(.5 * cos(t), .0, 1.72 + .5 / cos(ELEV) * sin(t)) for t in np.linspace(pi * 1.08, pi * 1.92, 24)], 34, 7)
def flag():
    pole(0, .05, 0, 1.75, .018); block((0, .05, .015), (.3, .2, .03), 'iron', .01)
    e = [(0.02, 1.74), (.2, 1.72), (.36, 1.56), (.4, 1.2), (.38, .45), (.02, .36)]
    o = plate(smooth_poly(e, 2), 0, .015, TINT, .004); place(o, (0, .05, 0)); stitches((.05, .025, .42), (.05, .025, 1.66), 16)
def spool():                                                       # industrial: cable spool table + oil drum seats
    for z in (.0, .4): place(lathe([(0, 0), (.36, 0), (.36, .06), (0, .06)], WOOD, 40, 0), (0, .36, z))
    for i in range(12): a = i * tau / 12; pole(.17 * cos(a), .36 + .17 * sin(a), .06, .4, .045, DARK)
    for i in range(6): a = i * tau / 6; ball((.26 * cos(a), .36 + .26 * sin(a), .465), .014, 'iron', 8)
    for x, c in ((-.55, '#3f6d8a'), (.55, '#c8703a')):
        place(lathe([(0, 0), (.17, 0), (.17, .13), (.183, .14), (.17, .15), (.17, .27), (.183, .28), (.17, .29), (.17, .42), (.15, .43), (.15, .41), (0, .41)], c, 36, 0), (x, .25, 0))
    glass(-.1, .3, .46); glass(.12, .42, .46, '#b8651f')
def cube():                                                        # modern: white planters with a glowing edge
    for x, h_, w_ in ((-.27, .34, .42), (.24, .5, .42)):
        block((x, .24, h_ / 2 + .03), (w_, w_, h_), '#eef0f2', .03); block((x, .24, .02), (w_ + .03, w_ + .03, .035), '#fff0b8/glow', .008)
        R = Random(int(h_ * 100))
        for i in range(60):
            a, l = R.uniform(0, tau), R.uniform(.25, .48); r = R.uniform(0, .15); bx, by = x + r * cos(a), .24 + r * sin(a)
            tube([(bx, by, h_), (bx + .06 * cos(a), by + .06 * sin(a), h_ + l * .7), (bx + .17 * cos(a), by + .12 * sin(a), h_ + l)], [.012, .009, .002], ('#6f9c46/matte', '#4c7431/matte', '#8fb356/matte')[i % 3])
def _barrel(x, y, z, r, h, lay=False):
    prof = [(0, 0), (r * .8, 0), (r * .95, h * .25), (r, h * .5), (r * .95, h * .75), (r * .8, h), (r * .74, h), (r * .74, h - .015), (0, h - .015)]
    rot, loc = ((pi / 2, 0, 0), (x, y + h, z + r)) if lay else ((0, 0, 0), (x, y, z))
    place(lathe(prof, WOOD if lay else '#8a5a30/post', 36, 1), loc, rot)
    for t, k in ((.1, .885), (.26, .965), (.74, .965), (.9, .885)): place(lathe([(r * k - .012, h * t - .016), (r * k + .008, h * t - .016), (r * k + .008, h * t + .016), (r * k - .012, h * t + .016)], 'iron', 36, 0, cap=False), loc, rot)
    if lay: ball((x, y - .0, z + r), (.03, .03, .03), DARK, 10); 
def barrels():                                                     # pub / barrel cellar
    _barrel(-.3, .1, 0, .28, .6, True); _barrel(.3, .1, 0, .28, .6, True); _barrel(0, .14, .47, .27, .58, True)
    for x in (-.6, .6): block((x, .3, .05), (.08, .5, .1), DARK, .01)
def ropes():                                                       # deco: brass posts and a velvet rope
    for x in (-.8, 0, .8):
        place(lathe([(0, 0), (.13, 0), (.13, .02), (.03, .045), (.022, .1), (.022, .56), (.035, .58), (.035, .61), (0, .62)], BRASS, 28, 1), (x, .12, 0)); ball((x, .12, .65), .05, BRASS, 16)
    for a in (-.8, 0): tube([(a + .8 * t, .12, .56 - .22 * (1 - (2 * t - 1) ** 2)) for t in np.linspace(0, 1, 20)], .03, '#8e1f33/matte')
def cart():                                                        # rustic: farm cart full of hops and pumpkins
    planks(-.62, .62, .12, .62, .42, 4); 
    for y in (.1, .64): block((0, y, .54), (1.28, .035, .2), WOOD, .01)
    for x in (-.63, .63): block((x, .37, .54), (.035, .54, .2), DARK, .01)
    for x in (-.4, .4):
        place(plate(ring(.27, .22), 0, .05, DARK, .01), (x, .05, .27)); place(plate(circ(.06), 0, .08, 'iron', .01), (x, .05, .27))
        for i in range(8): a = i * tau / 8; tube([(x + .05 * cos(a), .03, .27 + .05 * sin(a)), (x + .23 * cos(a), .03, .27 + .23 * sin(a))], .014, DARK, smooth=False)
    tube([(.63, .37, .42), (1.0, .3, .1)], .025, DARK, smooth=False)
    for x, y, r in ((-.36, .3, .14), (-.08, .42, .12), (.12, .25, .1)):
        for k in range(7): a = k * tau / 7; ball((x + r * .45 * cos(a), y + r * .45 * sin(a), .56 + r * .5), (r * .6, r * .6, r * .75), '#d9742a', 12)
        pole(x, y, .56 + r * 1.1, .56 + r * 1.6, .016, '#4c7431/matte')
    R = Random(3)
    for i in range(24): hop(R.uniform(.24, .56), R.uniform(.2, .55), .62 + R.uniform(0, .12), 1.2)
    for i in range(20): leaf(R.uniform(.2, .58), R.uniform(.16, .56), .6 + R.uniform(0, .1), R.uniform(0, 6), 1.1)
def heater():
    place(lathe([(0, 0), (.19, 0), (.19, .05), (.15, .08), (.15, .42), (.12, .46), (.03, .48), (.028, 1.3), (.09, 1.2), (.1, 1.5), (0, 1.52)], '#4a4f55', 32, 1), (0, .2, 0))
    place(lathe([(.1, 1.12), (.15, 1.14), (.15, 1.44), (.1, 1.46)], '#ff8a3c/glow', 32, 0, cap=False), (0, .2, 0)); place(lathe([(0, 1.64), (.24, 1.56), (.25, 1.54), (.1, 1.56), (0, 1.56)], STEEL, 40, 1), (0, .2, 0))
def umbrella():
    for x in (-.52, .52): block((x, .45, .24), (.1, .5, .04), WOOD, .01); 
    place(lathe([(0, 0), (.44, 0), (.44, .04), (0, .04)], WOOD, 44, 0), (0, .45, .42)); pole(0, .45, 0, 1.75, .03, DARK); block((0, .45, .02), (.4, .3, .04), 'iron', .02)
    for sgn in (-1, 1):
        for y in (.24, .66): pole(sgn * .52, y, 0, .24, .02, 'iron')
    n = 8; top = (0, .45, 1.72)
    for i in range(n):
        a, b = [(j - .5) * tau / n for j in (i, i + 1)]; p, q = [(.86 * cos(t), .45 + .86 * sin(t), 1.36) for t in (a, b)]
        quad(top, p, q, (top[0] + .001, top[1], top[2]), TINT if i % 2 else CLOTH, .008)
        quad(p, q, (q[0], q[1], q[2] - .09), (p[0], p[1], p[2] - .09), TINT if i % 2 else CLOTH, .008)
    ball((0, .45, 1.76), .035, BRASS, 12); glass(-.2, .3, .46); glass(.2, .34, .46, '#b8651f')
def chicken():
    ball((0, .12, .17), (.13, .1, .105), '#f6ecd6/matte', 20); ball((.11, .1, .29), (.058, .055, .066), '#f6ecd6/matte', 16)
    for i in range(4): ball((-.12 - .015 * i, .12, .2 + .035 * i), (.055, .025, .03), ('#e0cfa8/matte', '#c9ab74/matte')[i % 2], 10)
    ball((-.01, .035, .18), (.08, .02, .055), '#dcc79c/matte', 12)
    for i in range(3): ball((.085 + .026 * i, .1, .355 - .006 * i), (.018, .012, .022), '#d8402f/matte', 8)
    ball((.17, .1, .285), (.026, .014, .014), '#f2a83a/matte', 8); ball((.155, .09, .25), (.014, .01, .022), '#d8402f/matte', 8); ball((.125, .048, .3), .01, 'black', 6)
    for x in (-.03, .05): tube([(x, .1, .08), (x, .1, .005), (x + .035, .07, .005)], .009, '#e09a2e/matte', smooth=False)

#       maker, half width, units below / above the ground spot
PROPS = {'tent': (tent, 1.25, .25, 2.1), 'judges': (judges, 1.45, .25, 1.0), 'stage': (stage, 2.8, .25, 2.55), 'hightop': (hightop, .65, .15, .8),
         'picnic': (picnic, .95, .15, 1.1), 'arch': (arch, 2.2, .25, 1.6), 'pole': (pole_, .4, .15, 1.45), 'hay': (hay, .7, .15, .75),
         'kegs': (kegs, .6, .15, .85), 'board': (board, .6, .15, .7), 'planter': (planter, .55, .15, .75), 'signpost': (signpost, .8, .15, 1.85), 'flag': (flag, .6, .15, 1.6), 'spool': (spool, .95, .15, .85), 'cube': (cube, .7, .15, 1.05),
         'barrels': (barrels, .85, .15, 1.4), 'ropes': (ropes, 1.05, .15, .7), 'cart': (cart, 1.2, .2, 1.1), 'heater': (heater, .55, .15, 1.6), 'umbrella': (umbrella, 1.05, .15, 2.0),
         'chicken': (chicken, .3, .08, .42)}
from emblems import EMBLEMS, emblem
PROPS.update({'emblem_' + i: ((lambda i=i: place_all(lambda: emblem(i), .55)), .62, .62, .62) for i in EMBLEMS})
PROPS['tent_print'] = (lambda: tent(True), *PROPS['tent'][1:])
def place_all(fn, s):
    fn()
    for o in bpy.context.scene.objects: o.scale = (s,) * 3

def soften(path):
    """Shadows: drop the faint haze and fade out before the picture's edge."""
    a = np.array(Image.open(path)).astype(float); h, w = a.shape[:2]
    shade = (a[..., :3].max(-1) < 6) & (a[..., 3] < 235)
    y, x = np.mgrid[:h, :w]; edge = np.clip(np.minimum.reduce([x, y, w - 1 - x, h - 1 - y]) / 26, 0, 1)
    a[..., 3] = np.where(shade, np.clip(a[..., 3] - 34, 0, 150) * edge, a[..., 3])
    Image.fromarray(a.astype('uint8')).save(path)

def shoot(name):
    make, hw, below, above = PROPS[name]; ELEV = 0 if name.startswith('emblem') else globals()['ELEV']      # emblems: straight on
    reset(); make()
    sc = bpy.context.scene
    W, H = round(hw * 2 * PX), round((below + above) * PX)
    w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True; bg = w.node_tree.nodes['Background']
    bg.inputs[0].default_value = (1, .96, .9, 1); bg.inputs[1].default_value = .75
    sun = bpy.data.lights.new('s', 'SUN'); sun.energy = 3.0; sun.angle = .12; sun.color = (1, .95, .86)
    so = bpy.data.objects.new('s', sun); sc.collection.objects.link(so); so.rotation_euler = Vector((.55, .6, -1.1)).to_track_quat('-Z', 'Y').to_euler()
    cam = bpy.data.cameras.new('c'); co = bpy.data.objects.new('c', cam); sc.collection.objects.link(co); sc.camera = co
    cam.type = 'ORTHO'; cam.ortho_scale = max(W, H) / PX; co.rotation_euler = (pi / 2 - ELEV, 0, 0)
    up = Vector((0, sin(ELEV), cos(ELEV))); back = Vector((0, -cos(ELEV), sin(ELEV)))
    co.location = up * ((above - below) / 2) + back * 20
    sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.samples = 48; sc.cycles.use_denoising = True; sc.cycles.max_bounces = 4
    sc.render.film_transparent = True; sc.render.resolution_x, sc.render.resolution_y = W, H
    sc.view_settings.view_transform = 'Khronos PBR Neutral'; sc.render.image_settings.color_mode = 'RGBA'
    me = bpy.data.meshes.new('g'); me.from_pydata([(-9, -9, 0), (9, -9, 0), (9, 9, 0), (-9, 9, 0)], [], [(0, 1, 2, 3)])
    g = bpy.data.objects.new('g', me); g.is_shadow_catcher = True
    if ELEV: sc.collection.objects.link(g)
    sc.render.filepath = f'{OUT}/{name}.png'; bpy.ops.render.render(write_still=True)
    if ELEV: soften(sc.render.filepath)
    if TINT in bpy.data.materials:                                     # again with everything else cut out
        bpy.data.objects.remove(g)
        for m in bpy.data.materials:
            if m.name == TINT: continue
            nt = m.node_tree; h = nt.nodes.new('ShaderNodeHoldout'); nt.links.new(h.outputs[0], next(n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL').inputs[0])
        sc.render.filepath = f'{OUT}/{name}_tint.png'; bpy.ops.render.render(write_still=True)
    return {'w': W, 'h': H, 'anchor': [W / 2, round(above * PX)]}

if __name__ == '__main__':
    OUT = os.path.abspath(OUT); os.makedirs(OUT, exist_ok=True); mp = f'{OUT}/fest_meta.json'
    meta = json.load(open(mp)) if os.path.exists(mp) else {}
    for n in (sys.argv[1:] or PROPS):
        new = shoot(n); meta = json.load(open(mp)) if os.path.exists(mp) else meta     # (several builds may run side by side)
        meta[n] = new; json.dump(meta, open(mp, 'w'), indent=1, sort_keys=True)
    json.dump(meta, open(mp, 'w'), indent=1, sort_keys=True)
