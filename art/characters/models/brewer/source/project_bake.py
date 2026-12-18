"""Take the front-facing figure from the generated white mesh and texture it by projecting the
reference sheet (front / side / back views), with per-view visibility, then bake to a UV texture.
Run: blender -b --factory-startup -P project_bake.py -- <white_mesh.glb> <ref image> <outdir>"""
import bpy, bmesh, sys, os, math
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

SRC, REF, OUT = sys.argv[sys.argv.index("--") + 1:]
os.makedirs(OUT, exist_ok=True)
TEX = 2048
HEIGHT = 1.8
# image-space boxes (px, top-left origin) of each figure, ground shadow excluded: (left, right, top, bottom)
IMG_FIG = {"front": (138, 520, 165, 886), "side": (611, 942, 165, 886), "back": (1006, 1381, 166, 888)}
SPLIT = (-0.34, 0.31)   # mesh x gaps between the three generated figures

for o in list(bpy.data.objects):
    bpy.data.objects.remove(o)
bpy.ops.import_scene.gltf(filepath=SRC)
src = next(o for o in bpy.data.objects if o.type == "MESH")
for o in list(bpy.data.objects):
    if o is not src:
        bpy.data.objects.remove(o)
src.data.transform(src.matrix_world); src.matrix_world.identity()

def extract(name, lo, hi):
    """Copy of the source keeping only vertices with lo < x < hi."""
    me = src.data.copy(); me.name = name
    bm = bmesh.new(); bm.from_mesh(me)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not (lo < v.co.x < hi)], context="VERTS")
    bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
    return o

fig = extract("Brewer", -10, SPLIT[0])
side_ref = extract("side_ref", SPLIT[0], SPLIT[1])
back_ref = extract("back_ref", SPLIT[1], 10)
bpy.data.objects.remove(src)

def bounds(o):
    c = np.array([v.co for v in o.data.vertices])
    return c.min(axis=0), c.max(axis=0)

# ---- reference with the grey background replaced by the nearest figure colour, so projections
# that land slightly outside a silhouette pick up the edge colour instead of grey
src_im = bpy.data.images.load(REF); W, H = src_im.size
px = np.array(src_im.pixels[:], np.float32).reshape(H, W, 4)   # row 0 = bottom
bgc = np.median(px[:, :40, :3], axis=1)
fg = np.abs(px[:, :, :3] - bgc[:, None, :]).max(axis=2) > 28 / 255
fg[: H - 888, :] = False                     # ground shadow below the feet
fg[H - 110:, 1200:] = False                  # "Made with AI" badge
def shift(a, dy, dx):
    return np.roll(np.roll(a, dy, axis=0), dx, axis=1)
for _ in range(2):                           # drop the anti-aliased grey rim
    fg &= shift(fg, 1, 0) & shift(fg, -1, 0) & shift(fg, 0, 1) & shift(fg, 0, -1)
# the drawing also darkens a few pixels along every silhouette; surfaces turning away from a view
# would pick that up as an outline, so colour comes only from pixels well inside the figure
# grey details inside the figure (silver medallion, eye whites) look like background: only
# background connected to the image border counts as outside
outside = ~fg & np.zeros_like(fg)
outside[0, :] = outside[-1, :] = outside[:, 0] = outside[:, -1] = True
outside &= ~fg
for _ in range(2000):
    grown = outside | shift(outside, 1, 0) | shift(outside, -1, 0) | shift(outside, 0, 1) | shift(outside, 0, -1)
    grown &= ~fg
    if (grown == outside).all():
        break
    outside = grown
core = ~outside
for _ in range(5):
    core &= shift(core, 1, 0) & shift(core, -1, 0) & shift(core, 0, 1) & shift(core, 0, -1)
core &= ~outside
col = np.where(core[..., None], px[:, :, :3], 0)
known = core.copy()
for _ in range(120):                         # grow edge colours outward
    acc = np.zeros_like(col); cnt = np.zeros(known.shape, np.float32)
    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)):
        k = shift(known, dy, dx)
        acc += np.where(k[..., None], shift(col, dy, dx), 0); cnt += k
    grow = ~known & (cnt > 0)
    col[grow] = acc[grow] / cnt[grow][:, None]
    known |= grow
px[:, :, :3] = np.where(known[..., None], col, px[:, :, :3])
im = bpy.data.images.new("ref_filled", W, H, alpha=False)
im.pixels.foreach_set(px.ravel())
im.filepath_raw = os.path.join(OUT, "ref_filled.png"); im.file_format = "PNG"; im.save()

# ---- mapping: mesh coords -> image uv for each view
mn, mx = bounds(fig)
print("fig bounds", mn, mx)

def lin(a0, a1, p0, p1):
    """Linear map a -> pixel with a0->p0, a1->p1; returns (scale, offset)."""
    s = (p1 - p0) / (a1 - a0)
    return s, p0 - s * a0

maps = {}
def view(name, ax, flip):
    l, r, t, b = IMG_FIG[name]
    a0, a1 = (mx[ax], mn[ax]) if flip else (mn[ax], mx[ax])
    su, ou = lin(a0, a1, l, r)
    sv, ov = lin(mx[2], mn[2], t, b)
    return (ax, su, ou, sv, ov)
maps["front"] = view("front", 0, False)   # camera at -y, +x to the right
maps["back"] = view("back", 0, True)      # camera at +y, +x to the left

# The side drawing's stride differs from the mesh's, so a whole-body fit misplaces it. Fit it per
# horizontal band instead (head, torso) from silhouette extents, and don't use it on the legs.
co = np.array([v.co for v in fig.data.vertices])
_, _, sv_, ov_ = view("side", 1, False)[1:]
row_of = lambda z: sv_ * z + ov_            # mesh z -> reference pixel row
vrow = row_of(co[:, 2])
def band_fit(fig_key, ax, r0, r1, flip):
    l, r, _, _ = IMG_FIG[fig_key]
    sub = fg[H - 1 - r1:H - r0, l:r + 1]     # fg rows are bottom-up
    cols = np.where(sub.sum(axis=0) > 2)[0]
    il, ir = l + cols.min(), l + cols.max()
    vs = co[(vrow >= r0) & (vrow <= r1), ax]
    a0, a1 = np.percentile(vs, 0.5), np.percentile(vs, 99.5)
    su, ou = lin(a1, a0, il, ir) if flip else lin(a0, a1, il, ir)
    print(f"{fig_key} band {r0}-{r1}: image cols {il}-{ir}, mesh {'xyz'[ax]} {a0:.3f}..{a1:.3f}")
    return (ax, su, ou, sv_, ov_)
# The head is fitted on its own in every view: the swinging arms skew a whole-body fit there.
maps["front_head"] = band_fit("front", 0, 165, 440, False)
maps["back_head"] = band_fit("back", 0, 166, 440, True)
# reference side faces screen-left: camera at +x, -y on the left. The unseen -x side reuses the
# same y -> column map: projecting through the body already mirrors it, so no extra flip.
maps["sideR_head"] = band_fit("side", 1, 165, 440, False)
maps["sideL_head"] = band_fit("side", 1, 165, 440, False)
maps["sideR_torso"] = band_fit("side", 1, 430, 690, False)
maps["sideL_torso"] = band_fit("side", 1, 430, 690, False)

# ---- anatomy fixes: the generator gave flat head sides (no ears) and legs lined up one behind
# the other ending in round pads. Add ears where the reference draws them, and replace everything
# below the apron with two legs side by side wearing proper boots. Dimensions are in final metres.
from mathutils import Matrix
S_ = HEIGHT / (mx[2] - mn[2])                       # original units -> metres
F2O = (Matrix.Translation(((mn[0] + mx[0]) / 2, (mn[1] + mx[1]) / 2, mn[2]))
       @ Matrix.Diagonal((1 / S_, 1 / S_, 1 / S_, 1)))
LEG_CUT = 0.36
PART_MATS = ["pants", "boot", "cuff", "toe", "sole", "skin", "skin_inner"]  # slots 1.. (0 = projection)
HAIR_SLOT = len(PART_MATS) + 1
SCALP_SLOT = HAIR_SLOT + 1
# kept on the saved mesh so the kit builder can split the model into swappable parts
PART_NAMES = ["projection"] + PART_MATS + ["hair", "scalp"]

bm = bmesh.new(); bm.from_mesh(fig.data)
# material slots don't exist yet, so record which part each face belongs to in an attribute
part_layer = bm.faces.layers.int.new("part")
bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < mn[2] + LEG_CUT / S_], context="VERTS")
# the cut leaves a few slivers hanging off the apron edge: drop small loose pieces
bm.verts.ensure_lookup_table()
seen, small = set(), []
for v in bm.verts:
    if v in seen:
        continue
    comp, stack = [], [v]
    seen.add(v)
    while stack:
        a = stack.pop(); comp.append(a)
        for e in a.link_edges:
            b = e.other_vert(a)
            if b not in seen:
                seen.add(b); stack.append(b)
    if len(comp) < 40:
        small += comp
bmesh.ops.delete(bm, geom=small, context="VERTS")
# and thin triangles dangling from the cut edge
low_edge = mn[2] + (LEG_CUT + 0.06) / S_
slivers = [f for f in bm.faces if f.calc_area() < 1e-6 or
           (max(v.co.z for v in f.verts) < low_edge and f.calc_area() / max(f.calc_perimeter(), 1e-9) ** 2 < 0.012)]
bmesh.ops.delete(bm, geom=slivers, context="FACES")
print("removed", len(small), "loose verts,", len(slivers), "sliver faces")

def block(x0, x1, y0, y1, z0, z1, slot, xf=Matrix(), bevel=0.008):
    """Bevelled box (final metres, transformed by xf) added to bm with the given material slot."""
    res = bmesh.ops.create_cube(bm, size=1.0)
    vs = res["verts"]
    m = F2O @ xf @ Matrix.Translation(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)) \
        @ Matrix.Diagonal((x1 - x0, y1 - y0, z1 - z0, 1))
    bmesh.ops.transform(bm, matrix=m, verts=vs)
    faces = list({f for v in vs for f in v.link_faces})
    edges = list({e for f in faces for e in f.edges})
    res = bmesh.ops.bevel(bm, geom=edges, offset=bevel / S_, segments=1, affect="EDGES", profile=0.5)
    # tag the whole bevelled box (its own island) with the part
    start = res["faces"][0]
    island, stack = {start}, [start]
    while stack:
        f = stack.pop()
        for e in f.edges:
            for g in e.link_faces:
                if g not in island:
                    island.add(g); stack.append(g)
    for f in island:
        f[part_layer] = slot

# ears: rows/cols read off the reference sheet (front: x extent, side: y extent)
def inv(m, u):            # image column -> mesh coordinate along the view's axis
    return (u - m[2]) / m[1]
row_z = lambda r: (r - maps["front"][4]) / maps["front"][3]
ez_top, ez_mid, ez_bot = row_z(325), row_z(372), row_z(386)
ey0, ey1 = sorted((inv(maps["sideR_head"], 757), inv(maps["sideR_head"], 802)))
co0 = np.array([v.co for v in bm.verts])
band = co0[(co0[:, 2] < ez_top) & (co0[:, 2] > ez_bot) & (co0[:, 1] > ey0) & (co0[:, 1] < ey1)]
C0 = np.array([(mn[0] + mx[0]) / 2, (mn[1] + mx[1]) / 2, mn[2]])
to_final = lambda p: (np.asarray(p) - C0) * S_
# The generator made each ear a flat ridge on the side of the head (about y -0.10..0.0 m,
# z 1.27..1.45 m in final units). Flatten that ridge into the head, then build a pixel-block ear in
# its place, using blocks the size of the face's pixels.
EAR_C = 0.02 / S_                      # 2 cm blocks, aligned to a world grid like the shader's snap
EAR_D = [  # outward depth in blocks; rows top->bottom, cols front->back (0 = empty)
    [0, 2, 2, 2, 0],    # rounded top of the rim
    [1, 2, 1, 2, 3],
    [1, 1, 1, 1, 3],    # back column stands out further: the ear flares away from the head
    [1, 1, 1, 2, 3],    # antihelix ridge inside the bowl
    [0, 1, 1, 2, 3],
    [0, 2, 1, 2, 2],
    [0, 1, 2, 2, 0],
    [0, 0, 1, 1, 0],    # lobe
]
EAR_RED = {(2, 1), (2, 2), (3, 1), (3, 2), (4, 1), (4, 2), (5, 2)}   # recessed inner bowl
bm.verts.ensure_lookup_table()
vf = to_final(np.array([v.co for v in bm.verts]))
hb = vf[(vf[:, 2] > 1.25) & (vf[:, 2] < 1.45)]
hcx = (hb[:, 0].min() + hb[:, 0].max()) / 2
in_y = (vf[:, 1] > -0.11) & (vf[:, 1] < 0.01)
in_z = (vf[:, 2] > 1.26) & (vf[:, 2] < 1.46)
ear_vox = {}
for side in (-1, 1):
    rel = side * (vf[:, 0] - hcx)
    near = (rel > 0) & in_z & ~in_y & (vf[:, 1] > -0.2) & (vf[:, 1] < 0.12)
    plane = np.percentile(rel[near], 90)                     # head surface beside the ear
    ridge = (rel > plane + 0.02) & in_z & in_y
    # place it where the side drawing paints the ear, so the block ear covers the painted one
    yc = float(np.mean(to_final(np.array([[0, ey0, 0], [0, ey1, 0]]))[:, 1]))
    zb = float(to_final((0, 0, ez_bot))[2])
    print(f"ear {side:+d}: ridge verts {int(ridge.sum())}, head plane {plane:.3f}, "
          f"ear centre y {yc:.3f}, bottom z {zb:.3f}")
    ear_y = (vf[:, 1] > yc - 0.07) & (vf[:, 1] < yc + 0.07)
    for i in np.where((rel > plane) & in_z & (in_y | ear_y))[0]:   # flatten the old ridge
        bm.verts[i].co.x = (hcx + side * plane) / S_ + C0[0]
    I0 = round(((hcx + side * plane) / S_ + C0[0]) / EAR_C)
    J0 = round(((yc - 0.05) / S_ + C0[1]) / EAR_C)
    K0 = round((zb / S_ + C0[2]) / EAR_C)
    for r, row in enumerate(EAR_D):
        for c, d in enumerate(row):
            if not d:
                continue
            for layer in range(-1, d + 1):                  # layers -1/0 sit inside the head
                i = I0 + layer - 1 if side > 0 else I0 - layer
                red = (r, c) in EAR_RED and layer == d
                ear_vox[(i, J0 + c, K0 + len(EAR_D) - 1 - r)] = 7 if red else 6
FACES6 = [((1, 0, 0), [(1, 0, 0), (1, 1, 0), (1, 1, 1), (1, 0, 1)]),
          ((-1, 0, 0), [(0, 0, 0), (0, 0, 1), (0, 1, 1), (0, 1, 0)]),
          ((0, 1, 0), [(0, 1, 0), (0, 1, 1), (1, 1, 1), (1, 1, 0)]),
          ((0, -1, 0), [(0, 0, 0), (1, 0, 0), (1, 0, 1), (0, 0, 1)]),
          ((0, 0, 1), [(0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1)]),
          ((0, 0, -1), [(0, 0, 0), (0, 1, 0), (1, 1, 0), (1, 0, 0)])]
ecache = {}
def ev(p):
    if p not in ecache:
        ecache[p] = bm.verts.new((p[0] * EAR_C, p[1] * EAR_C, p[2] * EAR_C))
    return ecache[p]
for (i, j, k), slot in ear_vox.items():
    for n, corners in FACES6:
        if (i + n[0], j + n[1], k + n[2]) in ear_vox:
            continue
        f = bm.faces.new([ev((i + a, j + b, k + c)) for a, b, c in corners])
        f[part_layer] = slot

# legs: centred under the torso (cx), hip-width apart, toes turned out slightly
cx = (np.mean(co0[(co0[:, 2] > mn[2] + 0.6 / S_) & (co0[:, 2] < mn[2] + 1.0 / S_), 0])
      - (mn[0] + mx[0]) / 2) * S_
cy = -0.02
fig["legs"] = [float(cx), cy, 0.13, 6.0]   # centre x/y, half spacing, splay degrees (for the kit)
block(cx - 0.2, cx + 0.2, cy - 0.17, cy + 0.17, 0.32, 0.44, 1, bevel=0.01)   # hips under the apron
for s in (-1, 1):
    xf = Matrix.Translation((cx + s * 0.13, cy, 0)) @ Matrix.Rotation(math.radians(-s * 6), 4, "Z")
    block(-0.095, 0.095, -0.11, 0.11, 0.30, 0.46, 1, xf)          # baggy thigh (top in apron)
    block(-0.088, 0.088, -0.104, 0.104, 0.04, 0.31, 1, xf)        # shin (to the ankle, for low shoes)
    block(-0.093, 0.093, -0.108, 0.108, 0.285, 0.305, 1, xf, 0.004)  # knee crease
    block(-0.108, 0.108, -0.115, 0.115, 0.19, 0.25, 3, xf)        # folded boot cuff
    block(-0.1, 0.1, -0.08, 0.125, 0.04, 0.20, 2, xf)             # boot shaft / heel
    block(-0.104, 0.104, -0.24, 0.115, 0.035, 0.125, 2, xf)       # foot
    block(-0.108, 0.108, -0.235, -0.11, 0.035, 0.14, 4, xf, 0.012)   # toe cap, stepped round:
    block(-0.096, 0.096, -0.255, -0.13, 0.035, 0.12, 4, xf, 0.01)    #   front step
    block(-0.086, 0.086, -0.225, -0.125, 0.135, 0.155, 4, xf, 0.008) #   top step
    block(-0.11, 0.11, -0.26, 0.13, 0.0, 0.04, 5, xf, 0.006)      # sole
    block(-0.108, 0.108, 0.04, 0.135, 0.0, 0.055, 5, xf, 0.006)   # heel block
bm.to_mesh(fig.data); bm.free(); fig.data.update()

# ---- per-vertex view weights with occlusion
X_, Y_ = Vector((1, 0, 0)), Vector((0, 1, 0))
DIRS = {"front": -Y_, "back": Y_, "front_head": -Y_, "back_head": Y_, "sideR_head": X_,
        "sideL_head": -X_, "sideR_torso": X_, "sideL_torso": -X_}
ramp = lambda a, b, x: np.clip((x - a) / (b - a), 0, 1)
VIEWS = list(maps)

def compute_weights():
    me = fig.data
    vrow = row_of(np.array([v.co.z for v in me.vertices]))
    head_m = 1 - ramp(425, 450, vrow)
    torso_m = ramp(425, 450, vrow) * (1 - ramp(600, 700, vrow))
    leg_m = ramp(600, 700, vrow)
    zone = {"front": 1 - head_m, "back": 1 - head_m, "front_head": head_m, "back_head": head_m,
            "sideR_head": head_m, "sideL_head": head_m, "sideR_torso": torso_m, "sideL_torso": torso_m}
    bvh = BVHTree.FromObject(fig, bpy.context.evaluated_depsgraph_get())
    wts = np.zeros((len(me.vertices), len(VIEWS)), np.float32)
    eps = 0.002
    for i, v in enumerate(me.vertices):
        n = v.normal
        for j, k in enumerate(VIEWS):
            d = DIRS[k]
            f = n.dot(d)
            if f <= 0:
                continue
            hit = bvh.ray_cast(v.co + n * eps + d * eps, d)
            vis = 0.0 if hit[0] is not None else 1.0
            wts[i, j] = (vis + 0.02) * f ** 3
    for j, k in enumerate(VIEWS):
        # sides are only seen at a glance in the reference
        wts[:, j] *= zone[k] * (0.8 if k.startswith("side") else 1.0)
    # on the legs, side faces take the front/back silhouette edge colour (trousers, boots are plain)
    wts[:, 0] += 0.06 * leg_m
    wts[:, 1] += 0.06 * leg_m
    return wts

wts = compute_weights()

# ---- hair: the generated hair is soft blobs. Find it by its projected colour (gold), re-voxelise
# it into stepped blocks like the reference, and add spiky tufts on top.
from mathutils.kdtree import KDTree
me = fig.data
co = np.array([v.co for v in me.vertices])
acc = np.zeros((len(co), 3))
for j, k in enumerate(VIEWS):
    ax, su, ou, sv, ov = maps[k]
    u = np.clip((su * co[:, ax] + ou).astype(int), 0, W - 1)
    r = np.clip((sv * co[:, 2] + ov).astype(int), 0, H - 1)
    acc += wts[:, j:j + 1] * px[H - 1 - r, u, :3]
pc = acc / (wts.sum(axis=1, keepdims=True) + 1e-6)
hairv = ((pc[:, 0] > 0.5) & (pc[:, 1] > 0.33) & (pc[:, 2] < 0.32) & (pc[:, 0] - pc[:, 2] > 0.3)
         & (co[:, 2] > mn[2] + 1.45 / S_))
nf = len(me.polygons)
fverts = [p.vertices[:] for p in me.polygons]
hairf = np.array([hairv[list(fv)].mean() >= 0.5 for fv in fverts])
print("hair verts", int(hairv.sum()), "hair faces", int(hairf.sum()))

CELL = 0.038 / S_                                  # block size, ~3.8 cm (reference's hair chunks)
cell = CELL
zmin_h = co[hairv, 2].min() - 2 * cell
# Solid block volume: grid cells (aligned to multiples of `cell`) whose centre lies within a
# couple of blocks inside the hair surface, or just outside it, and whose nearest surface is hair.
bvh_h = BVHTree.FromObject(fig, bpy.context.evaluated_depsgraph_get())
# everything that isn't hair (goggles, headband, face) keeps a clear gap so the hair sits behind it
bvh_o = BVHTree.FromPolygons([v.co for v in me.vertices],
                             [p.vertices[:] for p in me.polygons if not hairf[p.index]])
hco = co[hairv]
lo = np.floor((hco.min(axis=0) - 2 * cell) / cell).astype(int)
hi = np.ceil((hco.max(axis=0) + 2 * cell) / cell).astype(int)
vox = set()
for i in range(lo[0], hi[0]):
    for j in range(lo[1], hi[1]):
        for k in range(max(lo[2], int(zmin_h / cell)), hi[2]):
            p = Vector(((i + 0.5) * cell, (j + 0.5) * cell, (k + 0.5) * cell))
            loc, nrm, idx, dist = bvh_h.find_nearest(p)
            if loc is None or not hairf[idx]:
                continue
            if bvh_o.find_nearest(p, 0.5 * cell)[0] is not None:
                continue
            sd = (p - loc).dot(nrm)                  # < 0 inside the surface
            if -2.8 * cell < sd < 0.4 * cell:
                vox.add((i, j, k))
print("hair blocks", len(vox))
# spiky tufts: short stacks on the upper blocks, leaning outward like the reference clumps
rng = np.random.default_rng(3)
va = np.array(sorted(vox))
ci, cj = va[:, 0].mean(), va[:, 1].mean()
tops = [v for v in vox if (v[0], v[1], v[2] + 1) not in vox]
ztop = np.percentile([t[2] for t in tops], 50)
cand = [t for t in tops if t[2] >= ztop]
for t in [cand[n] for n in rng.choice(len(cand), size=min(30, len(cand)), replace=False)]:
    dx, dy = t[0] - ci, t[1] - cj
    d = math.hypot(dx, dy) or 1.0
    ox, oy = round(dx / d), round(dy / d)
    for s in range(1, int(rng.integers(2, 4))):
        lean = s // 2
        vox.add((t[0] + ox * lean, t[1] + oy * lean, t[2] + s))

bm = bmesh.new(); bm.from_mesh(me)
part_layer = bm.faces.layers.int["part"]
bm.faces.ensure_lookup_table()
# the old blobs drop just under the blocks, where they only plug gaps from inside
sink = {v for f in bm.faces if hairf[f.index] for v in f.verts}
for v in sink:
    v.co -= v.normal * 2.0 * cell
for f in bm.faces:
    if hairf[f.index]:
        f[part_layer] = SCALP_SLOT     # short dark hair: what shows under hats or other hair parts
FACES6 = [((1, 0, 0), [(1, 0, 0), (1, 1, 0), (1, 1, 1), (1, 0, 1)]),
          ((-1, 0, 0), [(0, 0, 0), (0, 0, 1), (0, 1, 1), (0, 1, 0)]),
          ((0, 1, 0), [(0, 1, 0), (0, 1, 1), (1, 1, 1), (1, 1, 0)]),
          ((0, -1, 0), [(0, 0, 0), (1, 0, 0), (1, 0, 1), (0, 0, 1)]),
          ((0, 0, 1), [(0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1)]),
          ((0, 0, -1), [(0, 0, 0), (0, 1, 0), (1, 1, 0), (1, 0, 0)])]
vcache = {}
def gv(p):
    if p not in vcache:
        vcache[p] = bm.verts.new((p[0] * cell, p[1] * cell, p[2] * cell))
    return vcache[p]
for (i, j, k) in vox:
    for (n, corners) in FACES6:
        if (i + n[0], j + n[1], k + n[2]) in vox:
            continue
        f = bm.faces.new([gv((i + a, j + b, k + c)) for a, b, c in corners])
        f[part_layer] = HAIR_SLOT
bm.normal_update()
bm.to_mesh(me); bm.free(); me.update()
zs_ = [v[2] for v in vox]
HAIR_Z = (min(zs_) * cell, (max(zs_) + 1) * cell)

wts = compute_weights()
wattrs = []
for a in range(0, len(VIEWS), 4):
    block = np.zeros((len(me.vertices), 4), np.float32)
    block[:, :min(4, len(VIEWS) - a)] = wts[:, a:a + 4]
    attr = me.color_attributes.new(f"ViewW{a // 4}", "FLOAT_COLOR", "POINT")
    attr.data.foreach_set("color", block.ravel())
    wattrs.append(attr.name)
print("verts", len(me.vertices), "unseen", int((wts.sum(axis=1) < 0.05).sum()))

# ---- projection material
mat = bpy.data.materials.new("Projection"); mat.use_nodes = True
nt = mat.node_tree; nt.nodes.clear()
N = nt.nodes.new; L = nt.links.new
tc = N("ShaderNodeTexCoord"); sep = N("ShaderNodeSeparateXYZ"); L(tc.outputs["Object"], sep.inputs[0])
wsock = {}
for a, name in enumerate(wattrs):
    ca = N("ShaderNodeVertexColor"); ca.layer_name = name
    sepw = N("ShaderNodeSeparateColor"); L(ca.outputs["Color"], sepw.inputs[0])
    chans = [sepw.outputs[0], sepw.outputs[1], sepw.outputs[2], ca.outputs["Alpha"]]
    for c, k in enumerate(VIEWS[a * 4:a * 4 + 4]):
        wsock[k] = chans[c]

def madd(sock, a, b):
    m = N("ShaderNodeMath"); m.operation = "MULTIPLY_ADD"
    L(sock, m.inputs[0]); m.inputs[1].default_value = a; m.inputs[2].default_value = b
    return m.outputs[0]

acc, wsum = None, None
for k, (ax, a, b, c, d) in maps.items():
    u = madd(sep.outputs[ax], a / W, b / W)
    v = madd(sep.outputs[2], -c / H, 1 - d / H)     # pixel row -> uv v (bottom-up)
    comb = N("ShaderNodeCombineXYZ"); L(u, comb.inputs[0]); L(v, comb.inputs[1])
    tex = N("ShaderNodeTexImage"); tex.image = im; tex.interpolation = "Closest"; tex.extension = "EXTEND"
    L(comb.outputs[0], tex.inputs[0])
    sc_ = N("ShaderNodeVectorMath"); sc_.operation = "SCALE"
    L(tex.outputs["Color"], sc_.inputs[0]); L(wsock[k], sc_.inputs["Scale"])
    if acc is None:
        acc, wsum = sc_.outputs[0], wsock[k]
    else:
        add = N("ShaderNodeVectorMath"); add.operation = "ADD"
        L(acc, add.inputs[0]); L(sc_.outputs[0], add.inputs[1]); acc = add.outputs[0]
        ws = N("ShaderNodeMath"); ws.operation = "ADD"
        L(wsum, ws.inputs[0]); L(wsock[k], ws.inputs[1]); wsum = ws.outputs[0]
safe = N("ShaderNodeMath"); safe.operation = "MAXIMUM"; L(wsum, safe.inputs[0]); safe.inputs[1].default_value = 1e-4
inv = N("ShaderNodeMath"); inv.operation = "DIVIDE"; inv.inputs[0].default_value = 1.0; L(safe.outputs[0], inv.inputs[1])
norm = N("ShaderNodeVectorMath"); norm.operation = "SCALE"; L(acc, norm.inputs[0]); L(inv.outputs[0], norm.inputs["Scale"])
emit = N("ShaderNodeEmission"); L(norm.outputs[0], emit.inputs[0])
outn = N("ShaderNodeOutputMaterial"); L(emit.outputs[0], outn.inputs[0])
bake_img = bpy.data.images.new("brewer_albedo", TEX, TEX, alpha=False)
bake_node = N("ShaderNodeTexImage"); bake_node.image = bake_img
nt.nodes.active = bake_node
me.materials.clear(); me.materials.append(mat)

# rebuilt legs/boots: per-voxel mottled shades sampled from the reference's palette
PAL = {
    "pants": ["#2c1f15", "#35261a", "#3e2d1f", "#473424", "#513c2a"],
    "boot":  ["#2e1c10", "#3a2415", "#462c1a", "#52341f"],
    "cuff":  ["#5e3a1c", "#6e4421", "#7e4e27", "#8e582c"],
    "toe":   ["#7a4016", "#8c4a1a", "#9e541f", "#b05f24"],
    "sole":  ["#1c130b", "#271a0f", "#332214"],
}
def lin_rgb(hx):
    c = [int(hx[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    return [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c] + [1]

def vox_mat(name, cols, cell_o, smin, smax, hz=None):
    """One shade per grid block, lit like the reference: bright tops, darker sides and
    undersides, optionally darker towards the bottom of the height range hz."""
    m = bpy.data.materials.new(name); m.use_nodes = True
    t = m.node_tree; t.nodes.clear(); NN = t.nodes.new; HL = t.links.new
    geo = NN("ShaderNodeNewGeometry")
    half = NN("ShaderNodeVectorMath"); half.operation = "SCALE"
    half.inputs["Scale"].default_value = -0.5 * cell_o       # step inside the block
    HL(geo.outputs["Normal"], half.inputs[0])
    cen = NN("ShaderNodeVectorMath"); cen.operation = "ADD"
    HL(geo.outputs["Position"], cen.inputs[0]); HL(half.outputs[0], cen.inputs[1])
    snap = NN("ShaderNodeVectorMath"); snap.operation = "SNAP"; snap.inputs[1].default_value = (cell_o,) * 3
    HL(cen.outputs[0], snap.inputs[0])
    wn = NN("ShaderNodeTexWhiteNoise"); wn.noise_dimensions = "3D"; HL(snap.outputs[0], wn.inputs["Vector"])
    rp = NN("ShaderNodeValToRGB"); rp.color_ramp.interpolation = "CONSTANT"
    els = rp.color_ramp.elements
    while len(els) < len(cols):
        els.new(0.5)
    for i, hx in enumerate(cols):
        els[i].position = i / len(cols); els[i].color = lin_rgb(hx)
    HL(wn.outputs["Value"], rp.inputs[0])
    nsep = NN("ShaderNodeSeparateXYZ"); HL(geo.outputs["Normal"], nsep.inputs[0])
    shade = NN("ShaderNodeMapRange"); shade.inputs["From Min"].default_value = -1
    shade.inputs["To Min"].default_value = smin; shade.inputs["To Max"].default_value = smax
    HL(nsep.outputs[2], shade.inputs["Value"])
    fac = shade.outputs[0]
    if hz is not None:
        psep = NN("ShaderNodeSeparateXYZ"); HL(geo.outputs["Position"], psep.inputs[0])
        hgt = NN("ShaderNodeMapRange")
        hgt.inputs["From Min"].default_value, hgt.inputs["From Max"].default_value = hz
        hgt.inputs["To Min"].default_value = 0.6; hgt.inputs["To Max"].default_value = 1.0
        HL(psep.outputs[2], hgt.inputs["Value"])
        mul = NN("ShaderNodeMath"); mul.operation = "MULTIPLY"
        HL(fac, mul.inputs[0]); HL(hgt.outputs[0], mul.inputs[1]); fac = mul.outputs[0]
    col = NN("ShaderNodeVectorMath"); col.operation = "SCALE"
    HL(rp.outputs[0], col.inputs[0]); HL(fac, col.inputs["Scale"])
    em = NN("ShaderNodeEmission"); HL(col.outputs[0], em.inputs[0])
    o_ = NN("ShaderNodeOutputMaterial"); HL(em.outputs[0], o_.inputs[0])
    bn = NN("ShaderNodeTexImage"); bn.image = bake_img; t.nodes.active = bn
    return m

# ears: skin tones taken from the reference's ears, red-orange in the bowl
VOX_PAL = {"skin": ["#e48e5a", "#ec9a64", "#f2a66e"], "skin_inner": ["#bc4e2e", "#c85a34"]}
for name in PART_MATS:
    if name in VOX_PAL:
        me.materials.append(vox_mat("Part_" + name, VOX_PAL[name], EAR_C, 0.62, 1.04))
        continue
    pm = bpy.data.materials.new("Part_" + name); pm.use_nodes = True
    pn = pm.node_tree; pn.nodes.clear(); NN = pn.nodes.new
    t = NN("ShaderNodeTexCoord")
    snap = NN("ShaderNodeVectorMath"); snap.operation = "SNAP"
    snap.inputs[1].default_value = (0.03 / S_,) * 3            # ~3 cm voxels
    pn.links.new(t.outputs["Object"], snap.inputs[0])
    wn = NN("ShaderNodeTexWhiteNoise"); wn.noise_dimensions = "3D"
    pn.links.new(snap.outputs[0], wn.inputs["Vector"])
    ramp = NN("ShaderNodeValToRGB"); ramp.color_ramp.interpolation = "CONSTANT"
    cols = PAL[name]; els = ramp.color_ramp.elements
    while len(els) < len(cols):
        els.new(0.5)
    for i, hx in enumerate(cols):
        els[i].position = i / len(cols); els[i].color = lin_rgb(hx)
    pn.links.new(wn.outputs["Value"], ramp.inputs[0])
    em = NN("ShaderNodeEmission"); pn.links.new(ramp.outputs[0], em.inputs[0])
    o_ = NN("ShaderNodeOutputMaterial"); pn.links.new(em.outputs[0], o_.inputs[0])
    bn = NN("ShaderNodeTexImage"); bn.image = bake_img; pn.nodes.active = bn
    me.materials.append(pm)

# hair blocks: one gold shade per block, painted light like the reference (bright tops, darker
# sides, dark undersides and roots)
me.materials.append(vox_mat("Part_hair", ["#d8901c", "#e6a422", "#f0b42c", "#f8c63a", "#ffd650"],
                            cell, 0.35, 1.08, HAIR_Z))
me.materials.append(vox_mat("Part_scalp", ["#3a2414", "#462c18", "#52341d", "#5e3c22"], EAR_C, 0.55, 1.05))
parts_idx = np.zeros(len(me.polygons), np.int32)
me.attributes["part"].data.foreach_get("value", parts_idx)
me.polygons.foreach_set("material_index", parts_idx)
print("faces per slot", np.bincount(parts_idx))

# ---- UVs + bake
vl = bpy.context.view_layer
for o in bpy.data.objects:
    o.select_set(False)
vl.objects.active = fig; fig.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.002)
bpy.ops.object.mode_set(mode="OBJECT")
sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"; sc.cycles.samples = 1
sc.render.bake.margin = 6
# the reference is sRGB display colour: bake it through untouched
bake_img.colorspace_settings.name = "sRGB"
bpy.ops.object.bake(type="EMIT")
bake_img.filepath_raw = os.path.join(OUT, "brewer_albedo.png"); bake_img.file_format = "PNG"
bake_img.save()
print("baked")

# ---- final material, cleanup, scale to height, ground it
nt.nodes.clear()
tex = N("ShaderNodeTexImage"); tex.image = bake_img; tex.interpolation = "Closest"
bsdf = N("ShaderNodeBsdfPrincipled"); bsdf.inputs["Roughness"].default_value = 0.85
bsdf.inputs["Specular IOR Level"].default_value = 0.15   # matte: no shiny streaks on flat tops
outn = N("ShaderNodeOutputMaterial")
L(tex.outputs["Color"], bsdf.inputs["Base Color"]); L(bsdf.outputs[0], outn.inputs[0])
mat.name = "BrewerMat"
me.materials.clear(); me.materials.append(mat)
me.polygons.foreach_set("material_index", np.zeros(len(me.polygons), np.int32))
fig["part_names"] = PART_NAMES
for name in wattrs:
    me.color_attributes.remove(me.color_attributes[name])
for o in (side_ref, back_ref):
    bpy.data.objects.remove(o)
mn, mx = bounds(fig)
s = HEIGHT / (mx[2] - mn[2])
me.transform(__import__("mathutils").Matrix.Diagonal((s, s, s, 1)) @ __import__("mathutils").Matrix.Translation(
    (-(mn[0] + mx[0]) / 2, -(mn[1] + mx[1]) / 2, -mn[2])))
me.update()
bake_img.pack()
fig.select_set(False)          # no selection outline when the file is opened in Blender
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "brewer.blend"))
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "brewer.glb"), export_cameras=False, export_lights=False)
print("done", fig.dimensions)
