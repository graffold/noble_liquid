"""Shared Blender toolkit for the CUP trophies and FEST medals.

Most details start as flat 2D shapes (shapely), then get turned into metal:
  plate()  crisp raised piece      puff()  soft rounded piece
  wrap()   piece bent round a cup  lathe() a spun shape such as a goblet
  tube()   bent wire / handle      sdf()   sculpted blob (skulls, eagles)
Medals face the viewer: x = right, y = up, h = towards you. Radius is about 1.
"""
import json, math, os
import bpy, numpy as np
from mathutils import Matrix, Vector
from PIL import Image, ImageDraw, ImageFilter
from scipy.spatial import Delaunay
import shapely
from shapely import affinity as A
from shapely.geometry import Polygon, MultiPolygon, Point, LineString, box, shape
from shapely.ops import unary_union as union
from fontTools.ttLib import TTFont
from fontTools.pens.recordingPen import DecomposingRecordingPen

HERE = os.path.dirname(os.path.abspath(__file__))
sin, cos, pi, tau = math.sin, math.cos, math.pi, math.tau
FRONT = Matrix.Rotation(pi / 2, 4, 'X')      # stands a flat medal up to face the camera

# ───────────────────────── materials ─────────────────────────
def hexc(h):
    c = [int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    return tuple(v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4 for v in c)

METALS = {  # colour, roughness
    'gold': ('#ffc64d', .24), 'silver': ('#e4e8ee', .24), 'bronze': ('#d08a4c', .3),
    'copper': ('#ee8d62', .24), 'golddark': ('#a8691c', .42), 'silverdark': ('#7d858f', .42),
    'bronzedark': ('#7a4320', .45), 'iron': ('#3a3a44', .38), 'black': ('#17141c', .22),
    'rosegold': ('#f7a694', .24), 'patina': ('#93c7b3', .5), 'whitegold': ('#ffe3a0', .22),
}
SWAP = {}   # metal -> metal used instead (picks.py makes gold / silver / bronze trophies with it)
def M(name):
    """'gold' etc. = metal, '#rrggbb' = glossy enamel, '#rrggbb/matte|glow|wood' = finish."""
    name = SWAP.get(name, name)
    if name in bpy.data.materials: return bpy.data.materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    if name in METALS:
        col, r = METALS[name]; b.inputs['Metallic'].default_value = 1
    else:
        col, _, fin = name.partition('/')
        r = {'': .22, 'matte': .75, 'glow': .4, 'wood': .5}[fin]
        if fin == '': b.inputs['Coat Weight'].default_value = .35
        if fin == 'glow':
            b.inputs['Emission Color'].default_value = (*hexc(col), 1)
            b.inputs['Emission Strength'].default_value = .7
    b.inputs['Base Color'].default_value = (*hexc(col), 1)
    b.inputs['Roughness'].default_value = r
    return m

def tex_mat(name, img, rough=.7):
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes['Principled BSDF']
    path = os.path.join(bpy.app.tempdir, name + '.png'); img.convert('RGB').save(path)
    im = bpy.data.images.load(path); im.pack()
    t = nt.nodes.new('ShaderNodeTexImage'); t.image = im
    nt.links.new(t.outputs['Color'], b.inputs['Base Color'])
    b.inputs['Roughness'].default_value = rough
    return m

# ───────────────────────── mesh basics ─────────────────────────
def obj(verts, faces, mat, smooth=True, uv=None, name='part'):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], [tuple(int(i) for i in f) for f in faces])
    me.materials.append(M(mat) if isinstance(mat, str) else mat)
    if uv is not None:
        l = me.uv_layers.new()
        for lp in me.loops: l.data[lp.index].uv = uv[lp.vertex_index]
    me.validate()
    if smooth: me.shade_smooth()
    o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o)
    return o

def place(o, loc=(0, 0, 0), rot=(0, 0, 0), s=1.0):
    from mathutils import Euler
    sc = Matrix.Diagonal((*(s if isinstance(s, (tuple, list)) else (s, s, s)), 1))
    T = Matrix.Translation(loc) @ Euler(rot).to_matrix().to_4x4() @ sc
    for p in (o if isinstance(o, (list, tuple)) else [o]):
        p.data.transform(T)
        if T.determinant() < 0: p.data.flip_normals()
    return o

def polys(g):
    if g.is_empty: return []
    if g.geom_type == 'Polygon': return [g]
    return [p for q in g.geoms for p in polys(q)] if hasattr(g, 'geoms') else []

def plate(g, h0, h1, mat, bevel=.012, stand=True):
    """Extrude a flat shape between heights h0 and h1, with softened edges."""
    cu = bpy.data.curves.new('p', 'CURVE'); cu.dimensions = '2D'; cu.fill_mode = 'BOTH'
    d = (h1 - h0) / 2; bevel = min(bevel, d * .95)
    cu.extrude = d - bevel; cu.bevel_depth = bevel; cu.bevel_resolution = 2
    g2 = g.buffer(-bevel, join_style=2, mitre_limit=3)          # shrink first, the bevel grows it back
    while bevel > .0008 and (len(polys(g2)) != len(polys(g)) or g2.area < g.area * .74):   # thin strokes get a finer bevel
        bevel *= .6; g2 = g.buffer(-bevel, join_style=2, mitre_limit=3)
    cu.bevel_depth = bevel; cu.extrude = d - bevel
    for p in polys(g2):
        p = shapely.geometry.polygon.orient(p.simplify(.0015))
        if p.area < 1e-5: continue
        for r in [p.exterior, *p.interiors]:
            pts = []
            for c in r.coords[:-1]:                                # near-duplicate points make spikes
                if not pts or math.dist(c, pts[-1]) > .002: pts.append(c)
            while len(pts) > 3 and math.dist(pts[0], pts[-1]) < .002: pts.pop()
            if len(pts) < 3: continue
            sp = cu.splines.new('POLY'); sp.points.add(len(pts) - 1)
            for q, c in zip(sp.points, pts): q.co = (c[0], c[1], 0, 1)
            sp.use_cyclic_u = True
    if not cu.splines: return None
    t = bpy.data.objects.new('t', cu); bpy.context.collection.objects.link(t)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(t.evaluated_get(dg)); bpy.data.objects.remove(t)
    me.materials.clear(); me.materials.append(M(mat) if isinstance(mat, str) else mat)
    me.transform(Matrix.Translation((0, 0, (h0 + h1) / 2)))
    if stand: me.transform(FRONT)
    o = bpy.data.objects.new('plate', me); bpy.context.collection.objects.link(o)
    me.shade_smooth(); me.set_sharp_from_angle(angle=.6)
    return o

def tri(p, step):
    """Fill one polygon with an even triangle grid. Returns points, triangles, n boundary."""
    p = p.simplify(step * .08)
    bd, rings = [], []
    for r in [p.exterior, *p.interiors]:
        r2 = shapely.segmentize(r, step); c = np.array(r2.coords)[:-1]
        rings.append((len(bd), len(c))); bd += list(c)
    x0, y0, x1, y1 = p.bounds
    gx, gy = np.meshgrid(np.arange(x0, x1, step), np.arange(y0, y1, step * .866))
    gx = gx + (np.arange(gx.shape[0]) % 2)[:, None] * step / 2
    q = np.c_[gx.ravel(), gy.ravel()]
    inner = p.buffer(-step * .45)
    if len(q) and not inner.is_empty: q = q[shapely.contains_xy(inner, q[:, 0], q[:, 1])]
    else: q = np.zeros((0, 2))
    V = np.vstack([np.array(bd), q]); T = Delaunay(V).simplices
    c = V[T].mean(1); T = T[shapely.contains_xy(p.buffer(1e-6), c[:, 0], c[:, 1])]
    a, b, d = V[T[:, 0]], V[T[:, 1]], V[T[:, 2]]
    cr = (b[:, 0] - a[:, 0]) * (d[:, 1] - a[:, 1]) - (b[:, 1] - a[:, 1]) * (d[:, 0] - a[:, 0])
    T = T[np.abs(cr) > 1e-9]; cr = cr[np.abs(cr) > 1e-9]
    T[cr < 0] = T[cr < 0][:, ::-1]
    return p, V, T, rings

def puff(g, h0, height, mat, step=.03, soft=None, stand=True, detail=None):
    """Pillow a flat shape: full height in the middle, rolling down at the edges.
    detail(x, y) may add extra relief. soft = how far in the roll-off reaches."""
    out = []
    for p in polys(g):
        p, V, T, _ = tri(p, step)
        if not len(T): continue
        d = shapely.distance(p.boundary, shapely.points(V)); k = soft or max(d.max(), 1e-4)
        t = np.clip(d / k, 0, 1); h = h0 + height * np.sqrt(np.clip(1 - (1 - t) ** 2, 0, 1))
        if detail: h = h + np.array([detail(x, y) for x, y in V]) * np.clip(t * 3, 0, 1)
        o = obj(np.c_[V, h], T, mat)
        if stand: o.data.transform(FRONT)
        out.append(o)
    return out

def lathe(prof, mat, n=72, smooth=2, cap=True, flute=None):
    """Spin a list of (radius, z) points round the vertical axis."""
    P = np.array(prof, float)
    for _ in range(smooth):                                   # corner-cut smoothing
        Q = [P[0]]
        for a, b in zip(P[:-1], P[1:]): Q += [a * .8 + b * .2, a * .2 + b * .8]
        P = np.array(Q + [P[-1]])
    th = np.linspace(0, tau, n, endpoint=False); V, F = [], []
    for r, z in P:
        for t in th:
            k = r * (flute(t, z) if flute else 1); V.append((k * cos(t), k * sin(t), z))
    m = len(P)
    for i in range(m - 1):
        for j in range(n):
            a, b = i * n + j, i * n + (j + 1) % n; F.append((a, b, b + n, a + n))
    if cap:
        if P[0][0] > 1e-4: F.append(tuple(range(n))[::-1])
        if P[-1][0] > 1e-4: F.append(tuple(range((m - 1) * n, m * n)))
    o = obj(V, F, mat); o.data.set_sharp_from_angle(angle=.7); return o

def radius_at(prof, smooth=2):
    P = np.array(prof, float)
    for _ in range(smooth):
        Q = [P[0]]
        for a, b in zip(P[:-1], P[1:]): Q += [a * .8 + b * .2, a * .2 + b * .8]
        P = np.array(Q + [P[-1]])
    i = np.argsort(P[:, 1], kind='stable'); return lambda z: float(np.interp(z, P[i, 1], P[i, 0]))

def wrap(g, rfn, h, mat, step=.05, bulge=0, turn=0, foot=-.03):
    """Bend a flat shape round a spun form. x runs round it (arc length at the
    shape's own height), y is height. x = 0 faces the camera."""
    out = []
    if isinstance(rfn, (int, float)): R = rfn; rfn = lambda z: R
    for p in polys(g):
        r0 = rfn(p.centroid.y)
        p, V, T, rings = tri(p, step)
        if not len(T): continue
        d = shapely.distance(p.boundary, shapely.points(V)); k = max(d.max(), 1e-4)
        def at(x, y, hh):
            a = x / r0 - pi / 2 + turn; r = rfn(y) + hh; return (r * cos(a), r * sin(a), y)
        n = len(V)
        W = [at(x, y, h + bulge * math.sqrt(max(0, 1 - (1 - min(1, q / k)) ** 2))) for (x, y), q in zip(V, d)]
        W += [at(x, y, foot) for x, y in V[:rings[-1][0] + rings[-1][1]]]
        F = [tuple(t) for t in T]
        for s, c in rings:
            for i in range(c):
                a, b = s + i, s + (i + 1) % c; F.append((b, a, a + n, b + n))
        o = obj(W, F, mat); o.data.set_sharp_from_angle(angle=.7); out.append(o)
    return out

def tube(pts, r, mat, closed=False, flat=1.0, res=4, smooth=True, stand=False):
    """Wire along 3D points. r is one radius or one per point; flat<1 squashes it to a band."""
    cu = bpy.data.curves.new('w', 'CURVE'); cu.dimensions = '3D'; cu.bevel_depth = 1; cu.bevel_resolution = res
    cu.use_fill_caps = True; cu.twist_mode = 'MINIMUM'
    n = len(pts); rs = r if hasattr(r, '__len__') else [r] * n
    sp = cu.splines.new('NURBS' if smooth else 'POLY'); sp.points.add(n - 1)
    for q, c, k in zip(sp.points, pts, rs): q.co = (*c, 1); q.radius = k
    sp.use_cyclic_u = closed
    if smooth: sp.order_u = 4; sp.use_endpoint_u = not closed; sp.resolution_u = 4
    t = bpy.data.objects.new('t', cu); bpy.context.collection.objects.link(t)
    me = bpy.data.meshes.new_from_object(t.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bpy.data.objects.remove(t)
    me.materials.clear(); me.materials.append(M(mat) if isinstance(mat, str) else mat)
    if flat != 1: me.transform(Matrix.Diagonal((1, 1, flat, 1)))
    if stand: me.transform(FRONT)
    me.shade_smooth(); me.set_sharp_from_angle(angle=1.0)
    o = bpy.data.objects.new('tube', me); bpy.context.collection.objects.link(o); return o

def ball(loc, r, mat, seg=20, stand=False):
    """r may be a single radius or (rx, ry, rz)."""
    rr = r if hasattr(r, '__len__') else (r, r, r); V, F = [], []; n, m = seg, max(6, seg // 2)
    for i in range(m + 1):
        a = pi * i / m
        for j in range(n): b = tau * j / n; V.append((sin(a) * cos(b), sin(a) * sin(b), cos(a)))
    for i in range(m):
        for j in range(n): F.append((i * n + j, (i + 1) * n + j, (i + 1) * n + (j + 1) % n, i * n + (j + 1) % n))
    o = obj(V, F, mat); o.data.transform(Matrix.Translation(loc) @ Matrix.Diagonal((*rr, 1)))
    if stand: o.data.transform(FRONT)
    return o

def block(loc, size, mat, bevel=.02, rot=0):
    x, y, z = size
    o = plate(box(-x / 2, -y / 2, x / 2, y / 2), -z / 2, z / 2, mat, bevel, stand=False)
    return place(o, loc, (0, 0, rot))

def sdf(fn, lo, hi, step, mat):
    """Sculpt: fn(X, Y, Z) is negative inside the form."""
    from skimage.measure import marching_cubes
    ax = [np.arange(a, b + step, step) for a, b in zip(lo, hi)]
    G = np.meshgrid(*ax, indexing='ij'); v, f, _, _ = marching_cubes(fn(*G), 0, spacing=(step,) * 3)
    return obj(v + np.array(lo), f[:, ::-1], mat)
def smin(a, b, k): h = np.clip(.5 + .5 * (b - a) / k, 0, 1); return b * (1 - h) + a * h - k * h * (1 - h)
def smax(a, b, k): return -smin(-a, -b, k)
def ell(X, Y, Z, c, r):
    q = np.sqrt(((X - c[0]) / r[0]) ** 2 + ((Y - c[1]) / r[1]) ** 2 + ((Z - c[2]) / r[2]) ** 2); return (q - 1) * min(r)
def seg(X, Y, Z, a, b, r0, r1):
    a, b = np.array(a, float), np.array(b, float); d = b - a
    t = np.clip(((X - a[0]) * d[0] + (Y - a[1]) * d[1] + (Z - a[2]) * d[2]) / (d @ d), 0, 1)
    return np.sqrt((X - a[0] - t * d[0]) ** 2 + (Y - a[1] - t * d[1]) ** 2 + (Z - a[2] - t * d[2]) ** 2) - (r0 + (r1 - r0) * t)

# ───────────────────────── lettering ─────────────────────────
_F = {}
def glyphs(font):
    if font not in _F:
        f = TTFont(f'{HERE}/fonts/{font}.ttf'); _F[font] = (f, f.getGlyphSet(), f.getBestCmap(), f['head'].unitsPerEm, {})
    return _F[font]
def glyph(font, ch):
    f, gs, cm, u, cache = glyphs(font)
    if ch in cache: return cache[ch]
    g = gs[cm.get(ord(ch), '.notdef')]; pen = DecomposingRecordingPen(gs); g.draw(pen); rings, cur = [], []
    for op, a in pen.value:
        if op == 'moveTo': cur = [a[0]]
        elif op == 'lineTo': cur.append(a[0])
        elif op == 'curveTo':
            p0 = cur[-1]
            for i in range(1, 7):
                t = i / 6; cur.append(tuple((1-t)**3*p0[k]+3*(1-t)**2*t*a[0][k]+3*(1-t)*t*t*a[1][k]+t**3*a[2][k] for k in (0, 1)))
        elif op == 'qCurveTo':
            off = list(a[:-1]); end = a[-1]
            for j, c in enumerate(off):
                e = end if j == len(off) - 1 else tuple((c[k] + off[j + 1][k]) / 2 for k in (0, 1)); p0 = cur[-1]
                for i in range(1, 6):
                    t = i / 5; cur.append(tuple((1-t)**2*p0[k]+2*(1-t)*t*c[k]+t*t*e[k] for k in (0, 1)))
        elif op in ('closePath', 'endPath') and len(cur) > 2: rings.append(cur); cur = []
    # counters (holes) run the opposite way to the letter's main outline
    ps = sorted((Polygon(r) for r in rings), key=lambda p: -p.area); res = Polygon()
    if ps:
        way = ps[0].exterior.is_ccw
        solid = union([p.buffer(0) for p in ps if p.exterior.is_ccw == way])
        holes = [p.buffer(0) for p in ps if p.exterior.is_ccw != way]
        res = solid.difference(union(holes)) if holes else solid
    cache[ch] = (A.scale(res, 1 / u, 1 / u, origin=(0, 0)), g.width / u); return cache[ch]
def capheight(font): return glyph(font, 'H')[0].bounds[3]

def text(s, font, size, width=None, track=0):
    """Straight line of lettering, centred on 0,0. size = height of a capital."""
    k = size / capheight(font); x, out = 0, []
    for ch in s:
        g, w = glyph(font, ch); out.append(A.translate(A.scale(g, k, k, origin=(0, 0)), x, 0)); x += w * k + track
    g = union(out); a, b, c, d = g.bounds
    if width and c - a > width: g = A.scale(g, width / (c - a), width / (c - a), origin=(0, 0)); a, b, c, d = g.bounds
    return A.translate(g, -(a + c) / 2, -(b + d) / 2)

def arc_text(s, font, size, r, bottom=False, track=.015, maxspan=2.6):
    """Lettering round a circle. r = baseline radius (top) or cap-line radius (bottom)."""
    k = size / capheight(font); W = [glyph(font, c)[1] * k + track for c in s]; tot = sum(W)
    span = tot / r; sq = min(1, maxspan / span); a = -tot * sq / 2 / r; out = []
    for ch, w in zip(s, W):
        g = A.translate(A.scale(glyph(font, ch)[0], k * sq, k, origin=(0, 0)), -w * sq / 2 + track * sq / 2, 0); th = a + w * sq / 2 / r
        if bottom: g = A.rotate(A.translate(g, 0, -r - size), math.degrees(th), origin=(0, 0))
        else: g = A.rotate(A.translate(g, 0, r), -math.degrees(th), origin=(0, 0))
        out.append(g); a += w * sq / r
    return union(out)

# ───────────────────────── 2D shape library ─────────────────────────
def circ(r, x=0, y=0): return Point(x, y).buffer(r, 32)
def ring(r1, r0): return circ(r1).difference(circ(r0))
def ellipse(rx, ry, x=0, y=0): return A.translate(A.scale(circ(1), rx, ry), x, y)
def mv(g, x=0, y=0, rot=0, s=1): return A.translate(A.rotate(A.scale(g, s, s, origin=(0, 0)), rot, origin=(0, 0)), x, y)
def flip(g): return A.scale(g, -1, 1, origin=(0, 0))
def rnd(g, r): return g.buffer(-r).buffer(2 * r).buffer(-r)
def soften(g, r): return g.buffer(r).buffer(-2 * r).buffer(r)
def line(pts, w): return LineString(pts).buffer(w / 2)
def rays(g, n, r=0): return [A.rotate(g, 360 * i / n, origin=(0, 0)) for i in range(n)]
def polar(f, n=180): return Polygon([(f(t) * sin(t), f(t) * cos(t)) for t in np.linspace(0, tau, n, endpoint=False)]).buffer(0)
def sym(right):
    """Mirror a list of right-hand points (top to bottom) into a closed shape."""
    return Polygon(right + [(-x, y) for x, y in reversed(right)]).buffer(0)
def smooth_poly(pts, n=3):
    P = np.array(pts, float)
    for _ in range(n): Q = np.roll(P, -1, 0); P = np.stack([P * .75 + Q * .25, P * .25 + Q * .75], 1).reshape(-1, 2)
    return Polygon(P).buffer(0)
def star(n=5, r=1, k=.382): return Polygon([((r if i % 2 == 0 else r * k) * sin(pi * i / n), (r if i % 2 == 0 else r * k) * cos(pi * i / n)) for i in range(2 * n)])
def heart(s=1):
    t = np.linspace(0, tau, 120, endpoint=False)
    return Polygon([(s * .0625 * 16 * sin(a) ** 3, s * .0625 * (13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a)) + .12 * s) for a in t]).buffer(0)
def leaf(l=1, w=.4): return Polygon([(w / 2 * sin(pi * t) ** .8, l * t) for t in np.linspace(0, 1, 16)] + [(-w / 2 * sin(pi * t) ** .8, l * t) for t in np.linspace(1, 0, 16)[1:-1]]).buffer(0)
def drop(r=1): return Polygon([(r * sin(t) * (sin(t / 2) ** 1.4), r * -1.15 * cos(t) * -1 + 0) for t in np.linspace(0, tau, 90, endpoint=False)]).buffer(0) if False else union([circ(r * .72, 0, -r * .35), Polygon([(-r * .66, -r * .08), (-r * .3, r * .55), (0, r), (r * .3, r * .55), (r * .66, -r * .08)])]).buffer(.05 * r).buffer(-.05 * r)
def snowflake(r=1, w=.07):
    arm = union([box(-w / 2, 0, w / 2, r)] + [line([(0, r * y), (sx * r * l, r * (y + l * .7))], w * .85) for y, l in ((.42, .3), (.66, .22)) for sx in (-1, 1)])
    return union(rays(arm, 6) + [circ(w * 1.6)])
def crescent(r=1, off=.42, r2=.86): return circ(r).difference(circ(r * r2, r * off, r * .12))
def hopleaf(s=1):
    lobes = union([mv(leaf(1.0, .52), 0, 0, a, k) for a, k in ((0, 1), (52, .82), (-52, .82), (104, .55), (-104, .55))])
    t = np.linspace(0, tau, 60); return A.scale(lobes.union(circ(.2)).buffer(.01), s, s, origin=(0, 0))
def shamrock(s=1, leaves=3):
    L = [mv(heart(.5), 0, .5, 0) for _ in range(1)][0]; L = A.translate(heart(.42), 0, .47)
    g = [A.rotate(L, a, origin=(0, 0)) for a in ((0, 118, -118) if leaves == 3 else (45, 135, -135, -45))]
    stem = line([(0, 0), (.04, -.35), (.16, -.72), (.24, -.9)], .17)
    return A.scale(union(g + [stem, circ(.12)]), s, s, origin=(0, 0))
def cloud(w=1): return A.scale(union([circ(.3, -.42, 0), circ(.42, -.05, .14), circ(.32, .38, .05), circ(.2, .7, -.08), circ(.2, -.74, -.08), box(-.74, -.28, .7, .02)]), w, w, origin=(0, 0))
def bat(s=1):
    wing = smooth_poly([(0, .18), (.12, .1), (.4, .34), (.62, .38), (1, .1), (.86, -.12), (.74, -.02), (.58, -.2), (.44, -.06), (.28, -.24), (.1, -.14), (0, -.3)], 1)
    b = union([wing, flip(wing), ellipse(.13, .26, 0, 0), circ(.12, 0, .22), Polygon([(-.12, .26), (-.09, .44), (-.02, .3)]), Polygon([(.12, .26), (.09, .44), (.02, .3)])])
    return A.scale(b, s, s, origin=(0, 0))
def wheat_grain(l=.16, w=.085): return leaf(l, w)

# reusable raised pieces (each draws straight onto the medal at height h)
def _T(g, x, y, s, rot=0): return mv(g, x, y, rot, s)
def pint(x, y, s, h, beer='#ffb52e', kind='pint', foam='#fff6e0', glass='whitegold', rot=0):
    """A little raised beer. kind: pint, tulip, stange, pilsner, mug, snifter."""
    P = {'pint': [(.36, .55), (.3, .1), (.27, -.6)], 'stange': [(.2, .75), (.2, -.75)],
         'pilsner': [(.33, .75), (.24, .1), (.14, -.6), (.14, -.66)], 'mug': [(.38, .55), (.38, -.6)],
         'tulip': [(.36, .62), (.3, .42), (.4, .05), (.36, -.2), (.2, -.38), (.07, -.46)],
         'snifter': [(.26, .55), (.36, .25), (.42, -.02), (.36, -.26), (.2, -.4), (.06, -.46)]}[kind]
    g = sym(P)
    if kind in ('tulip', 'snifter'):
        Q = np.array(P)
        for _ in range(3): Q = np.vstack([Q[:1], np.stack([Q[:-1] * .75 + Q[1:] * .25, Q[:-1] * .25 + Q[1:] * .75], 1).reshape(-1, 2), Q[-1:]])
        g = sym([tuple(q) for q in Q])
    if kind in ('tulip', 'snifter'):
        g2 = union([g, box(-.05, -.75, .05, -.4), rnd(box(-.27, -.84, .27, -.74), .03)])
    elif kind == 'pilsner': g2 = g.union(rnd(box(-.24, -.8, .24, -.64), .04))
    else: g2 = g.union(rnd(box(P[-1][0] * -1.08, P[-1][1] - .1, P[-1][0] * 1.08, P[-1][1] + .06), .03))
    if kind == 'mug':
        for sx in (1,): plate(_T(rnd(box(.3, -.38, .74, .36), .12).difference(rnd(box(.4, -.22, .6, .2), .08)), x, y, s, rot), h, h + .07 * s, glass, .02)
    top = P[0][1]
    plate(_T(g2.buffer(.055, join_style=1), x, y, s, rot), h, h + .06 * s + .01, glass)
    puff(_T(g.buffer(-.015).intersection(box(-1, -2, 1, top - .12)), x, y, s, rot), h + .06 * s, .07 * s, beer, step=.05 * s, soft=.12 * s)
    w = P[0][0]
    f = union([circ(.15, -w * .75, top), circ(.19, -w * .1, top + .06), circ(.15, w * .7, top), rnd(box(-w - .02, top - .2, w + .02, top + .03), .05)])
    puff(_T(f, x, y, s, rot), h + .06 * s, .14 * s, foam, step=.05 * s, soft=.12 * s)
    if kind == 'mug':
        for sx in (-.19, 0, .19): plate(_T(rnd(box(sx - .035, -.48, sx + .035, .26), .03), x, y, s, rot), h + .1 * s, h + .15 * s, glass, .01)

def hop(x, y, s, h, mat='#8fc244', leafm='#3f8a34', rot=0, leaves=True, rows=7):
    """A plump hop cone made of overlapping bracts, about 1.5 x s tall."""
    T = lambda g: _T(g, x, y, s, rot)
    if leaves:
        for a in (62, -62): puff(T(A.translate(A.rotate(leaf(.62, .36), a, origin=(0, 0)), 0, .58)), h, .06 * s, leafm, step=.05 * s)
        plate(T(line([(0, .6), (.02, .75), (.08, .9)], .07)), h, h + .06 * s, leafm)
    body = sym([(0, .66), (.24, .55), (.38, .28), (.39, 0), (.3, -.35), (.13, -.66), (0, -.8)]); body = soften(body, .05)
    puff(T(body.buffer(-.04)), h, .16 * s, mat, step=.06 * s)
    for i in range(rows):                                      # bottom rows first, upper overlap lower
        v = -.5 + i * .19; half = .36 * math.sqrt(max(0, 1 - ((v - .05) / .76) ** 2)); n = 3 if i % 2 else 2
        n = n + 1 if .32 < half else n; k = .62 + .38 * half / .36
        for j in range(n):
            u = (j - (n - 1) / 2) / max(1, (n - 1) / 2) * half * .82
            sc = Polygon([(-.15, .16), (-.17, 0), (-.1, -.15), (0, -.25), (.1, -.15), (.17, 0), (.15, .16), (0, .22)])
            sc = soften(A.rotate(A.scale(sc, k, 1, origin=(0, 0)), u * 75, origin=(0, 0)), .02)
            puff(T(A.translate(sc, u, v)), h + (.06 + .012 * i + .10 * (1 - (u / .42) ** 2)) * s, .075 * s, mat, step=.045 * s)

def wheat(x, y, s, h, mat='gold', rot=0, n=6, bend=0, awn=True):
    """An ear of grain on a stalk, 1 x s tall."""
    T = lambda g: _T(g, x, y, s, rot); bx = lambda v: bend * v * v
    plate(T(line([(bx(v), v) for v in np.linspace(0, .95, 10)], .035)), h, h + .03, mat)
    for i in range(n):
        v = .42 + i * .5 / n
        for sx in (-1, 1): puff(T(A.translate(A.rotate(wheat_grain(.2, .11), -sx * 28, origin=(0, 0)), bx(v) + sx * .025, v)), h + .015, .05 * s, mat, step=.03 * s)
        if awn:
            for sx in (-1, 1): plate(T(line([(bx(v) + sx * .09, v + .14), (bx(v) + sx * .2, v + .34)], .012)), h, h + .02, mat, .003)
    puff(T(A.translate(wheat_grain(.2, .11), bx(.92), .9)), h + .015, .05 * s, mat, step=.03 * s)

def wreath(r, h, mat, n=11, a0=25, a1=155, leafsize=.2, width=.42):
    """Laurel leaves up both sides."""
    for sx in (-1, 1):
        for i in range(n):
            t = math.radians(180 - (a0 + (a1 - a0) * i / (n - 1))) if sx > 0 else -math.radians(180 - (a0 + (a1 - a0) * i / (n - 1)))
            for d in (-1, 1):
                l = A.rotate(leaf(leafsize, leafsize * width), -math.degrees(t) + sx * 90 + d * 24, origin=(0, 0))
                puff(A.translate(l, r * sin(t), r * cos(t)), h, .035, mat, step=.03)

# ───────────────────────── ribbons ─────────────────────────
def cloth(img):
    """Add a light woven grain and stitched edges to a ribbon picture."""
    a = np.asarray(img.convert('RGB'), float); H, W = a.shape[:2]; y, x = np.mgrid[:H, :W]
    a *= (1 + .05 * np.sin(y * pi / 2) + .035 * np.sin(x * pi / 2))[..., None]
    e = np.minimum(x, W - 1 - x); a *= np.where(e < 5, .82, 1)[..., None]
    return Image.fromarray(np.clip(a, 0, 255).astype('uint8'))
RW, RH = 192, 640
def rib_stripes(*cs):
    """rib_stripes('#fff', 2, '#f00', 1 ...) = lengthwise stripes with relative widths."""
    im = Image.new('RGB', (RW, RH)); d = ImageDraw.Draw(im); tot = sum(cs[1::2]); x = 0
    for c, w in zip(cs[::2], cs[1::2]): d.rectangle([x, 0, x + w / tot * RW + 1, RH], fill=c); x += w / tot * RW
    return im
def rib_bands(*cs, w=36):
    """Stripes running straight across the ribbon, each w pixels tall."""
    im = Image.new('RGB', (RW, RH)); d = ImageDraw.Draw(im)
    for k in range(RH // w + 1): d.rectangle([0, k * w, RW, k * w + w - 1], fill=cs[k % len(cs)])
    return im
def rib_check(base, ov, n=4, edge=None):
    im = Image.new('RGB', (RW, RH), base); a = np.asarray(im, float); c = np.array([int(ov[i:i + 2], 16) for i in (1, 3, 5)]); w = RW / n / 2
    y, x = np.mgrid[:RH, :RW]; k = ((x // w) % 2 + (y // w) % 2) * .5; a = a * (1 - k[..., None]) + c * k[..., None]
    return Image.fromarray(a.astype('uint8'))
def rib_plaid(base, *lines):
    im = Image.new('RGB', (RW, RH), base); ov = Image.new('RGBA', (RW, RH)); d = ImageDraw.Draw(ov)
    P = RW / 2
    for pos, w, col, al in lines:
        c = tuple(int(col[i:i + 2], 16) for i in (1, 3, 5)) + (al,)
        for ax in (0, 1):
            L = Image.new('RGBA', (RW, RH)); e = ImageDraw.Draw(L)
            for k in range(-1, int(RH / P) + 1):
                q = (k + pos) * P; e.rectangle([q - w, 0, q + w, RH] if ax == 0 else [0, q - w, RW, q + w], fill=c)
            im = Image.alpha_composite(im.convert('RGBA'), L)
    return im.convert('RGB')
def rib_diag(*cs, w=30):
    a = np.zeros((RH, RW, 3)); y, x = np.mgrid[:RH, :RW]; k = ((x + y) // w % len(cs)).astype(int)
    pal = np.array([[int(c[i:i + 2], 16) for i in (1, 3, 5)] for c in cs]); return Image.fromarray(pal[k].astype('uint8'))
def rib_fade(*cs, across=False):
    pal = np.array([[int(c[i:i + 2], 16) for i in (1, 3, 5)] for c in cs], float); n = RW if across else RH; t = np.linspace(0, len(cs) - 1, n)
    v = np.stack([np.interp(t, range(len(cs)), pal[:, k]) for k in range(3)], 1).astype('uint8')
    return Image.fromarray(np.repeat(v[None] if across else v[:, None], RH if across else RW, 0 if across else 1))
def rib_motif(im, fn, every=.5, cols=1, size=26):
    """Scatter a small shapely motif [(shape, colour), ...] down the ribbon."""
    S = 3; im = im.resize((RW * S, RH * S)); d = ImageDraw.Draw(im); step = int(RW * every); r = 0
    for y in range(step // 2, RH + step, step):
        for c in range(cols):
            x = RW * (c + .5) / cols + (RW / cols / 2 if r % 2 and cols > 1 else 0)
            if x > RW - 8: continue
            for g, col in fn:
                for p in polys(g): d.polygon([((x + size * a) * S, (y - size * b) * S) for a, b in p.exterior.coords], fill=col)
        r += 1
    return im.resize((RW, RH), Image.LANCZOS)

def strip(fn, img, name, nu=10, nv=48, vlen=1.0):
    """Cloth strip: fn(u, v) -> (x, y, h), u and v both 0..1."""
    mat = tex_mat(name, cloth(img)); V, F, UV = [], [], []
    for i in range(nv + 1):
        for j in range(nu + 1): V.append(fn(j / nu, i / nv)); UV.append((j / nu, vlen * i / nv))
    k = nu + 1
    for i in range(nv):
        for j in range(nu): a = i * k + j; F.append((a, a + 1, a + 1 + k, a + k))
    o = obj(V, F, mat, uv=UV); m = o.modifiers.new('s', 'SOLIDIFY'); m.thickness = .025; m.offset = 0
    me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get())); o.data = me; o.modifiers.clear()
    me.transform(FRONT); return o

def bail(top, metal):
    """The little loop joining medal to ribbon."""
    t = np.linspace(0, tau, 24, endpoint=False)
    tube([(.095 * cos(a), top + .06 + .095 * sin(a), -.03) for a in t], .032, metal, closed=True, stand=True)
def tab(y0, top, metal, w=.17):
    """Little metal bridge from a heart's notch up to the loop."""
    plate(rnd(sym([(w * .6, top + .02), (w * .75, (y0 + top) / 2), (w * 1.5, y0 - .06)]), .02), -.15, .05, metal, .03)
def hang_neck(top, img, metal, w=.62, rise=1.45, spread=.62):
    """Style A: the two halves of a neck ribbon meeting in a V."""
    bail(top, metal); y0 = top + .17
    for k, sx in enumerate((-1, 1)):
        strip(lambda u, v, sx=sx, k=k: ((u - .5) * w + sx * spread * v, y0 + .06 + rise * v - .02 * sin(pi * u) , -.09 + k * .05 + .045 * sin(v * 5 + k * 2.2) * min(1, v * 3) + .03 * sin(pi * u)), img, f'ribbon{k}', vlen=.62)
    c = Polygon([(-w / 2 - .06, y0 + .17), (w / 2 + .06, y0 + .17), (w / 2 + .03, y0 + .02), (.12, y0 - .06), (-.12, y0 - .06), (-w / 2 - .03, y0 + .02)])
    plate(rnd(c, .02), -.14, .06, metal, .025)
def hang_bar(top, img, metal, w=.86, rise=1.1, orn=None):
    """Style B: a short ribbon on a pin bar, folded to a point."""
    bail(top, metal); y0 = top + .15; pt = .3
    def f(u, v):
        v2 = v * (rise + pt); k = min(1, .16 + .84 * v2 / pt); return ((u - .5) * w * k, y0 + v2, -.05 + .035 * sin(u * pi * 2) * k)
    strip(f, img, 'ribbon', nu=16, vlen=.5); Y = y0 + rise + pt
    plate(rnd(box(-w / 2 - .1, Y - .07, w / 2 + .1, Y + .1), .06), -.12, .06, metal, .03)
    for sx in (-1, 1): ball((sx * (w / 2 + .12), Y + .015, -.03), .085, metal, stand=True)
    if orn: orn(0, Y + .02)
def hang_tails(top, img, metal, w=.5, low=-1.0, length=.75, spread=.36, start=-.1, bow=None):
    """Style C: a tied bow on top with swallowtails falling behind the medal."""
    bail(top, metal); y0 = top + .27; bow = bow or img     # bow = different cloth for the bow itself
    for k, sx in enumerate((-1, 1)):
        def tail(u, v, sx=sx):
            t = 1 - v; y = start + (low - length - start) * t; notch = .16 * (1 - abs(2 * u - 1)) * max(0, t * 6 - 5)
            return ((u - .5) * w * (.7 + .3 * min(1, t * 2)) + sx * (.1 + spread * t), y + notch, -.3 + .04 * sin(t * 7 + sx))
        strip(tail, img, f'tail{k}', vlen=1)
        def loop(u, v, sx=sx):
            a = v * tau; r = sin(v * pi); wid = w * (.32 + .55 * r)
            return (sx * (.62 * sin(v * pi) ** .9), y0 + (u - .5) * wid + .1 * r, -.04 + .16 * cos(v * pi) * (.35 + r))
        strip(loop, bow, f'loop{k}', vlen=.6)
    def knot(u, v): return ((v - .5) * .24, y0 + (u - .5) * w * .5, .13 + .05 * cos((v - .5) * pi) + .03 * cos((u - .5) * pi))
    strip(knot, bow, 'knot', nv=8, vlen=.15)

# ───────────────────────── medal blanks ─────────────────────────
def coin(field, metal='gold', band=None, top=None, bottom=None, font='alfa-slab-one', R=1.0, inner=.74, size=.13, edge=None, letter=None, beads=0, maxspan=2.6):
    """Round medal: rim, optional lettering band, coloured middle. Middle surface is h=0."""
    plate(edge if edge is not None else circ(R + .05), -.14, .0, metal, .04)
    plate(ring(R + .02, R - .05), -.02, .075, metal, .03)
    if band:
        plate(ring(R - .045, inner + .02), -.02, .012, band, .003); plate(ring(inner + .035, inner - .015), -.02, .06, metal, .02)
        r = (R - .05 + inner + .035) / 2 - size / 2
        if top: plate(arc_text(top, font, size, r, maxspan=maxspan), .0, .05, letter or metal, .008)
        if bottom: plate(arc_text(bottom, font, size, r, bottom=True, maxspan=2.2), .0, .05, letter or metal, .008)
        if beads:
            for a in np.linspace(0, tau, beads, endpoint=False): ball(((R + .0) * sin(a), (R + .0) * cos(a), .06), .035, metal, 10, stand=True)
    plate(circ(inner if band else R - .04), -.02, .008, field, .002)
def shaped(g, field, metal='gold', rim=.06, depth=.14, high=.07):
    """Medal cut to any outline, with a raised metal rim. Middle surface is h=0."""
    plate(g, -depth, 0, metal, .035); plate(g.difference(g.buffer(-rim)), -.02, high, metal, .022); plate(g.buffer(-rim * .9), -.02, .008, field, .002)

# ───────────────────────── scene, render, export ─────────────────────────
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
def join_by_material(name):
    by = {}
    for o in list(bpy.context.scene.objects):
        if o.type == 'MESH': by.setdefault(o.data.materials[0].name, []).append(o)
    root = bpy.data.objects.new(name, None); bpy.context.collection.objects.link(root)
    for mn, os_ in by.items():
        with bpy.context.temp_override(active_object=os_[0], selected_editable_objects=os_, selected_objects=os_):
            if len(os_) > 1: bpy.ops.object.join()
        os_[0].name = f'{name}_{mn.strip("#").replace("/", "_")}'; os_[0].parent = root
    return root
def bounds():
    P = [o.matrix_world @ Vector(c) for o in bpy.context.scene.objects if o.type == 'MESH' for c in o.bound_box]
    return Vector([min(p[i] for p in P) for i in range(3)]), Vector([max(p[i] for p in P) for i in range(3)])
def studio(kind, size, samples):
    sc = bpy.context.scene; lo, hi = bounds(); c = (lo + hi) / 2
    w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True; nt = w.node_tree; bg = nt.nodes['Background']
    tc = nt.nodes.new('ShaderNodeTexCoord'); sp = nt.nodes.new('ShaderNodeSeparateXYZ'); r = nt.nodes.new('ShaderNodeValToRGB'); mp = nt.nodes.new('ShaderNodeMapRange')
    mp.inputs['From Min'].default_value = -1; nt.links.new(tc.outputs['Generated'], sp.inputs[0]); nt.links.new(sp.outputs['Z'], mp.inputs['Value'])
    nt.links.new(mp.outputs['Result'], r.inputs[0]); nt.links.new(r.outputs[0], bg.inputs[0])
    e = r.color_ramp.elements; e[0].position = 0; e[0].color = (.10, .07, .05, 1); e[1].position = 1; e[1].color = (1, .97, .9, 1)
    for p, col in ((.36, (.42, .33, .25, 1)), (.47, (1, .93, .82, 1)), (.60, (1, .96, .88, 1)), (.72, (.50, .46, .44, 1))): x = e.new(p); x.color = col
    bg.inputs[1].default_value = .75
    def light(loc, power, sz, col=(1, 1, 1)):
        l = bpy.data.lights.new('l', 'AREA'); l.energy = power; l.size = sz; l.color = col; o = bpy.data.objects.new('l', l); sc.collection.objects.link(o)
        o.location = c + Vector(loc); o.rotation_euler = (c - o.location).to_track_quat('-Z', 'Y').to_euler()
    light((-4, -5, 5), 420, 3, (1, .95, .86)); light((5, -4, 1.5), 130, 2.2, (.85, .92, 1)); light((1.5, 4, 5), 300, 2.5)
    cam = bpy.data.cameras.new('c'); co = bpy.data.objects.new('c', cam); sc.collection.objects.link(co); sc.camera = co
    d = Vector((-.17, -1, .10)) if kind == 'fest' else Vector((-.10, -1, .22)); co.location = c + d.normalized() * 16
    co.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler(); cam.type = 'ORTHO'
    q = co.rotation_euler.to_matrix().inverted(); P = [q @ (o.matrix_world @ v.co - c) for o in sc.objects if o.type == 'MESH' for v in o.data.vertices]
    xs, ys = [p.x for p in P], [p.y for p in P]; W, H = size
    co.location += q.inverted() @ Vector(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, 0)); cam.ortho_scale = max((max(ys) - min(ys)), (max(xs) - min(xs)) * H / W) * 1.05
    sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.samples = samples; sc.cycles.use_denoising = True; sc.cycles.max_bounces = 5
    if os.environ.get('THREADS'): sc.render.threads_mode = 'FIXED'; sc.render.threads = int(os.environ['THREADS'])
    sc.render.film_transparent = True; sc.render.resolution_x, sc.render.resolution_y = size; sc.render.resolution_percentage = 100
    sc.view_settings.view_transform = 'Khronos PBR Neutral'; sc.render.image_settings.file_format = 'PNG'; sc.render.image_settings.color_mode = 'RGBA'
def finish(name, kind, outdir, size=(640, 800), samples=48, glb=True):
    root = join_by_material(name); os.makedirs(outdir, exist_ok=True); nf = sum(len(o.data.polygons) for o in bpy.context.scene.objects if o.type == 'MESH')
    if glb: bpy.ops.export_scene.gltf(filepath=f'{outdir}/{name}.glb', export_format='GLB', export_apply=True, export_yup=True, export_image_format='JPEG', export_draco_mesh_compression_enable=False)
    studio(kind, size, samples); bpy.context.scene.render.filepath = f'{outdir}/{name}.png'; bpy.ops.render.render(write_still=True); return nf
