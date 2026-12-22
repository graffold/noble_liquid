"""One picture sign per brewery: a round plaque you can recognise across a festival.

EMBLEMS[id] = (field colour, rim, [(shape, h0, h1, material), ...]); the plaque has radius 1.
Rendered straight on by build.py as assets/fest/emblem_<id>.png.
"""
from kit import *

def gear(n=10, r=.62, d=.13):
    return union([circ(r), *rays(box(-.11, r - .05, .11, r + d), n)]).difference(circ(.24))
def P(*pts): return Polygon(pts)
def curve(fn, a, b, w, n=60): return line([fn(t) for t in np.linspace(a, b, n)], w)
DROPLET = smooth_poly([(0, .78), (.2, .38), (.47, -.02), (.5, -.34), (.3, -.62), (0, -.72), (-.3, -.62), (-.5, -.34), (-.47, -.02), (-.2, .38)], 3)
WAVE = lambda y, w=.09, r=.62: curve(lambda t: (t, y + .07 * sin(t * 9)), -r, r, w)
MUG = union([rnd(box(-.42, -.6, .28, .4), .05), ring(.3, .17).intersection(box(0, -1, 1, 1)).buffer(0)])
MUG = union([rnd(box(-.42, -.6, .28, .4), .05), mv(ring(.3, .18), .3, -.1)])
FOAM = union([circ(.17, -.32, .43), circ(.21, -.07, .5), circ(.17, .2, .44), box(-.45, .3, .31, .45)])
BARREL = smooth_poly([(-.36, .62), (.36, .62), (.52, 0), (.36, -.62), (-.36, -.62), (-.52, 0)], 2)
BOTTLE = union([rnd(box(-.24, -.72, .24, .18), .06), P((-.24, .1), (-.09, .42), (.09, .42), (.24, .1)), box(-.09, .3, .09, .74)])
CAN = rnd(box(-.32, -.6, .32, .6), .08)
FLASK = union([P((-.13, .7), (.13, .7), (.13, .16), (.56, -.56), (.5, -.68), (-.5, -.68), (-.56, -.56), (-.13, .16)), rnd(box(-.2, .62, .2, .76), .03)])
FLAME = smooth_poly([(0, .8), (.12, .45), (.42, .2), (.5, -.2), (.34, -.55), (0, -.7), (-.34, -.55), (-.5, -.2), (-.36, .1), (-.22, .02), (-.2, .4)], 3)
CHICK = union([mv(ellipse(.46, .36), -.02, -.12), circ(.24, .3, .3), P((.1, .1), (.5, .2), (.4, -.2)), P((-.35, .0), (-.72, .38), (-.5, -.2)), P((-.35, -.1), (-.78, .18), (-.4, -.3))])
WRENCH = mv(union([rnd(box(-.09, -.6, .09, .4), .04), circ(.24, 0, .5).difference(box(-.1, .5, .1, .9)), circ(.18, 0, -.62).difference(circ(.08, 0, -.62))]), rot=-40, s=.95)
FIN = smooth_poly([(-.6, -.3), (-.2, .05), (.12, .62), (.3, .72), (.26, .3), (.38, -.05), (.62, -.3)], 3)
BARN = P((-.55, -.6), (-.55, .1), (-.38, .46), (0, .7), (.38, .46), (.55, .1), (.55, -.6))
HORN = smooth_poly([(.2, .36), (.42, .4), (.56, .58), (.52, .84), (.7, .6), (.66, .34), (.44, .18), (.26, .2)], 2)
MEGA = union([P((-.3, .14), (.42, .5), (.42, -.42), (-.3, -.12)), rnd(box(-.5, -.14, -.28, .16), .05), P((-.24, -.12), (-.02, -.18), (.0, -.56), (-.18, -.56))])
STAR_ = lambda x, y, r: mv(star(4, r, .3), x, y)

EMBLEMS = {
 'player': ('#f6efe0', '#fefefe/matte', []),      # blank: the game tints the rim and hangs the player's own logo on it
 'mostly_water': ('#eef3f8', 'silver', [(DROPLET, .0, .1, '#1f4fa0'), (mv(ellipse(.07, .2), -.22, -.2, 20), .1, .13, '#bcd6f2'), (WAVE(-.3).intersection(DROPLET.buffer(-.06)), .1, .13, '#eef3f8')]),
 'local_twist': ('#f7f5f0', 'silver', [(mv(CAN, -.0, 0), 0, .1, '#b3241c'), (box(-.36, .5, .36, .6), .1, .13, 'silver'), (box(-.36, -.6, .36, -.5), .1, .13, 'silver'),
    (union([ring(.25, .16).difference(box(0, 0, 1, 1)), P((0, .38), (0, .04), (.2, .21))]), .1, .14, '#f7f5f0')]),
 'somebody_elses': ('#8a8f94', 'silver', [(BOTTLE, 0, .1, '#5a3a1c'), (box(-.24, -.5, .24, -.02), .1, .13, '#fbf8ee'), (mv(text('?', 'alfa-slab-one', .36), 0, -.39), .13, .15, '#33373b')]),
 'science_beyond': ('#eaf2f8', 'silver', [(FLASK, 0, .07, '#cfe2ef'), (FLASK.buffer(-.05).intersection(box(-1, -1, 1, -.12)), .07, .11, '#e8a93a'), (union([circ(.06, -.12, -.4), circ(.09, .12, -.32), circ(.05, .02, .0), circ(.07, .05, .24)]), .1, .14, '#ffffff'), (ring(.92, .85).intersection(box(-1, -1, 1, 1)), 0, .04, '#2f6fa8')]),
 'neon_bee': ('#17171a', '#f5e400', [(union([mv(ellipse(.42, .2), -.4, .3, -30), mv(ellipse(.42, .2), .4, .3, 30)]), 0, .05, '#cfeef6'), (mv(ellipse(.32, .5), 0, -.14), .03, .12, '#f5e400'),
    (union([box(-.4, y, .4, y + .12) for y in (-.5, -.24, .02)]).intersection(mv(ellipse(.32, .5), 0, -.14)), .12, .14, '#17171a'), (circ(.21, 0, .4), .03, .13, '#f5e400'), (union([circ(.045, -.08, .42), circ(.045, .08, .42)]), .13, .15, '#17171a'), (union([line([(-.08, .56), (-.2, .76)], .05), line([(.08, .56), (.2, .76)], .05)]), .02, .08, '#f5e400')]),
 'dock_dunkel': ('#efe6cf', 'bronze', [(union([mv(ring(.15, .07), 0, .62), box(-.06, -.6, .06, .5), box(-.32, .3, .32, .42), ring(.6, .47).intersection(box(-1, -1, 1, -.12)), P((-.72, -.02), (-.4, -.1), (-.62, -.36)), P((.72, -.02), (.4, -.1), (.62, -.36))]), 0, .11, '#2d5a3a')]),
 'shift_change': ('#3c4045', 'silver', [(gear(), 0, .11, '#e8701c'), (circ(.36).difference(circ(.24)), .11, .13, '#3c4045'), (union([line([(0, 0), (0, .2)], .06), line([(0, 0), (.13, -.06)], .06), circ(.05)]), .02, .08, '#f4efe2')]),
 'multiple_of_sins': ('#6e1f24', 'gold', [(union([HORN, flip(HORN)]), 0, .08, 'gold'), (mv(MUG, .07, -.12, 0, .85), 0, .1, '#b8651f'), (mv(FOAM, .07, -.12, 0, .85), .06, .14, '#fff6e0')]),
 'single_cell_sharks': ('#14b8b0', '#ff3fa4', [(FIN, 0, .1, '#ff3fa4'), (union([WAVE(-.36), WAVE(-.58, .09, .45)]), .02, .12, '#ffffff'), (union([circ(.07, -.42, .3), circ(.05, -.28, .52), circ(.06, .5, .22)]), 0, .06, '#ffffff')]),
 'moon_lit_path': ('#1b2140', 'gold', [(mv(crescent(.5), -.06, .16, 35), 0, .1, 'gold'), (union([STAR_(.4, .44, .14), STAR_(.52, .02, .1), STAR_(.18, .62, .08)]), 0, .07, 'gold'), (P((-.12, -.36), (.12, -.36), (.36, -.86), (-.36, -.86)).intersection(circ(.86)), 0, .06, '#c9a447')]),
 'lonely_cloud': ('#5f86a0', '#6b4a32/wood', [(mv(cloud(.72), 0, .16), 0, .13, '#fbfdff'), (union([line([(x, -.2), (x - .08, -.42)], .06) for x in (-.36, -.08, .2, .44)] ), 0, .06, '#dcecf5')]),
 'dangerous_irresponsible': ('#2e2420', 'silverdark', [(FLAME, 0, .09, '#e4572e'), (mv(FLAME, 0, -.2, 0, .55), .09, .13, '#f2c14e'), (mv(P((-.06, .3), (.2, .3), (.05, .06), (.2, .06), (-.14, -.36), (-.02, -.04), (-.18, -.04)), 0, -.2, 0, .8), .13, .15, '#2e2420')]),
 'some_last_name': ('#4a5058', 'silver', [(WRENCH, 0, .1, 'silver'), (flip(WRENCH), .06, .14, '#d9dde2')]),
 'velvet_rope': ('#1d1416', 'rosegold', [(union([box(x - .05, -.55, x + .05, .36) for x in (-.5, .5)] + [mv(ellipse(.17, .06), x, -.58) for x in (-.5, .5)]), 0, .08, 'gold'), (union([circ(.11, -.5, .44), circ(.11, .5, .44)]), 0, .13, 'gold'), (curve(lambda t: (t, .3 - .46 * (1 - (t / .5) ** 2)), -.5, .5, .15), .04, .14, '#8e1f33')]),
 'quiet_hours': ('#8b8378', '#e9e2d0', [(rnd(box(-.17, -.5, .17, .16), .04), 0, .1, '#fbf6e6'), (mv(FLAME, 0, .47, 0, .34), 0, .1, '#f2a83a'), (rnd(box(-.42, -.64, .42, -.5), .04), 0, .13, '#6b5a40')]),
 'barn_again': ('#8fb356', '#efe6cf', [(BARN, 0, .08, '#a3352a'), (BARN.difference(BARN.buffer(-.07)), .08, .12, '#efe6cf'), (box(-.24, -.6, .24, -.02).difference(union([line([(-.24, -.6), (.24, -.02)], .05), line([(.24, -.6), (-.24, -.02)], .05)])), .08, .11, '#efe6cf'), (circ(.11, 0, .3), .08, .12, '#efe6cf')]),
 'tap_and_copy': ('#f1f4f1', '#2f6b4a', [(mv(MUG, x, y, 0, .62), h, h + .05, c) for x, y, h, c in ((.3, .24, 0, '#a8cdb8'), (.06, .04, .05, '#64a383'), (-.18, -.16, .1, '#2f6b4a'))] + [(mv(FOAM, -.18, -.16, 0, .62), .14, .18, '#fff6e0')]),
 'odd_chirping': ('#7cc0c9', '#d3a83a', [(CHICK, 0, .1, '#fbf3df'), (union([circ(.09, .2, .54), circ(.1, .32, .57), circ(.08, .43, .51)]), 0, .08, '#d8402f'), (P((.5, .34), (.74, .26), (.5, .19)), 0, .1, '#f2a83a'), (circ(.045, .36, .34), .1, .13, '#22252b'), (mv(ellipse(.22, .15), -.1, -.1, 20), .1, .13, '#e8d3a0'), (union([line([(x, -.4), (x, -.66), (x + .12, -.66)], .055) for x in (-.12, .12)]), 0, .07, '#f2a83a')]),
 'small_batch_big_talk': ('#3a3d36', '#a8e02a', [(MEGA, 0, .1, '#a8e02a'), (union([curve(lambda t: (.42 + r * cos(t), .04 + r * sin(t)), -.55, .55, .07) for r in (.22, .38)]), 0, .07, '#ffffff')]),
}
def emblem(id_):
    field, rim, parts = EMBLEMS[id_]
    plate(circ(1.0), -.12, 0, field, .02); plate(ring(1.09, .95), -.12, .13, rim, .04)
    for g, a, b, m in parts: plate(g, a, b, m, .02)
