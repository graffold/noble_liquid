"""Character kit: split the brewer into a base body plus swappable parts, build new block-style
hair / hats / boots that fit him, and make outfit colourways of the body texture.
Run: blender -b brewer.blend -P build_kit.py -- <outdir>"""
import bpy, bmesh, sys, os, math
import numpy as np
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

OUT = sys.argv[sys.argv.index("--") + 1]
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(5)
sc = bpy.context.scene
vl = bpy.context.view_layer

base = bpy.data.objects["Brewer"]
NAMES = list(base["part_names"])
part = np.zeros(len(base.data.polygons), np.int32)
base.data.attributes["part"].data.foreach_get("value", part)
ID = {n: i for i, n in enumerate(NAMES)}

def coll(name):
    c = bpy.data.collections.get(name) or bpy.data.collections.new(name)
    if c.name not in sc.collection.children:
        sc.collection.children.link(c)
    return c

def split(name, keep, collection):
    """Copy of the base keeping only faces whose part is in keep."""
    me = base.data.copy(); me.name = name
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if part[f.index] not in keep], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); coll(collection).objects.link(o)
    return o

body = split("Body_Brewer", [ID[n] for n in ("projection", "pants", "skin", "skin_inner", "scalp")], "Body")
hair_spiky = split("Hair_Spiky", [ID["hair"]], "Hair")
sc.collection.objects.unlink(base)

# ---- fitting measurements
bco = np.array([v.co for v in body.data.vertices])
band = bco[(bco[:, 2] > 1.46) & (bco[:, 2] < 1.56)]                 # headband ring
HX, HY = (band[:, 0].min() + band[:, 0].max()) / 2, (band[:, 1].min() + band[:, 1].max()) / 2
print(f"head centre {HX:.3f} {HY:.3f}")
_, _, _, LSPLAY = base["legs"]
# each leg: local frame (x out to the side, -y toward the toes, z up), centred on the shin box
# measured from the mesh (the base is re-centred after its legs are built)
pants_v = {v for p in base.data.polygons if part[p.index] == ID["pants"] for v in p.vertices}
pv = np.array([base.data.vertices[i].co for i in pants_v])
shin = pv[pv[:, 2] < 0.1]                       # the shin boxes' bottom corners (box is symmetric)
LEG_XF, LEG_C = [], []
for s, m in ((-1, shin[:, 0] < shin[:, 0].mean()), (1, shin[:, 0] >= shin[:, 0].mean())):
    c = shin[m].mean(0)
    LEG_C.append(c)
    LEG_XF.append(Matrix.Translation((c[0], c[1], 0)) @ Matrix.Rotation(math.radians(-s * LSPLAY), 4, "Z"))
LCX = float(np.mean([c[0] for c in LEG_C]))
print("shin centres", [np.round(c[:2], 3) for c in LEG_C], "stored", list(base["legs"]))

def srgb(hx):
    return np.array([int(hx[i:i + 2], 16) / 255 for i in (1, 3, 5)])

def pick(pal, n, t=None):
    """n colours from a dark->light palette: random per block, or by t in 0..1 plus jitter."""
    P = np.array([srgb(h) for h in pal])
    if t is None:
        return P[rng.integers(0, len(P), n)]
    i = np.clip((t + rng.uniform(-0.18, 0.18, n)) * len(P), 0, len(P) - 1).astype(int)
    return P[i]

# ---- block mesh builder
SHADE = {(2, 1): 1.08, (2, -1): 0.62, (0, 1): 0.9, (0, -1): 0.86, (1, 1): 0.82, (1, -1): 0.94}
FACES = [(0, 1, [(1, 0, 0), (1, 1, 0), (1, 1, 1), (1, 0, 1)]), (0, -1, [(0, 0, 0), (0, 0, 1), (0, 1, 1), (0, 1, 0)]),
         (1, 1, [(0, 1, 0), (0, 1, 1), (1, 1, 1), (1, 1, 0)]), (1, -1, [(0, 0, 0), (1, 0, 0), (1, 0, 1), (0, 0, 1)]),
         (2, 1, [(0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1)]), (2, -1, [(0, 0, 0), (0, 1, 0), (1, 1, 0), (1, 0, 0)])]

def blocks(name, collection, cell, lo, hi, fn, copies=(Matrix(),)):
    """fn(P (N,3) block centres) -> (filled bool (N,), rgb (N,3) sRGB). Blocks align to a grid of
    size cell; the result is placed once per matrix in copies (e.g. once per leg)."""
    i0 = np.floor(np.array(lo) / cell).astype(int); i1 = np.ceil(np.array(hi) / cell).astype(int)
    ax = [np.arange(a, b) for a, b in zip(i0, i1)]
    I, J, K = np.meshgrid(*ax, indexing="ij")
    P = (np.stack([I, J, K], -1).reshape(-1, 3) + 0.5) * cell
    filled, rgb = fn(P)
    F = filled.reshape(I.shape); C = rgb.reshape(I.shape + (3,))
    Fp = np.pad(F, 1)
    corners, cols = [], []
    for axis, sgn, cs in FACES:
        nb = np.roll(Fp, -sgn, axis=axis)[1:-1, 1:-1, 1:-1]
        idx = np.argwhere(F & ~nb)
        corners.append((idx[:, None, :] + np.array(cs)[None]).reshape(-1, 3))
        c = C[idx[:, 0], idx[:, 1], idx[:, 2]] * SHADE[(axis, sgn)]
        cols.append(np.repeat(np.clip(c, 0, 1), 4, axis=0))
    corners = np.concatenate(corners); cols = np.concatenate(cols)
    uniq, inv = np.unique(corners, axis=0, return_inverse=True)
    v0 = (uniq + i0) * cell
    faces0 = inv.reshape(-1, 4)
    verts, faces = [], []
    for k, M in enumerate(copies):
        Mn = np.array(M)
        verts.append(v0 @ Mn[:3, :3].T + Mn[:3, 3])
        faces.append(faces0 + k * len(v0))
    verts = np.concatenate(verts); faces = np.concatenate(faces)
    cols = np.tile(cols, (len(copies), 1))
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts.tolist(), [], faces.tolist())
    attr = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    rgba = np.concatenate([cols, np.ones((len(cols), 1))], 1).astype(np.float32)
    attr.data.foreach_set("color_srgb", rgba.ravel())
    o = bpy.data.objects.new(name, me); coll(collection).objects.link(o)
    print(f"{name}: {int(F.sum())} blocks, {len(me.polygons)} faces")
    return o

def ell(P, c, r):
    return np.sqrt((((P - np.array(c)) / np.array(r)) ** 2).sum(1))

# ---- hair, built off the body surface (signed distance to the scalp/head)
bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
def head_sd(P):
    sd = np.full(len(P), 9.0)
    for n, p in enumerate(P):
        if p[2] < 1.15:
            continue
        loc, nrm, _, d = bvh.find_nearest(Vector(p), 0.12)
        if loc is not None:
            sd[n] = (Vector(p) - loc).dot(nrm)
    return sd

HAIR_LO, HAIR_HI = (HX - 0.45, HY - 0.45, 1.15), (HX + 0.45, HY + 0.6, 1.9)
def hair_region(P, back_y, low_z):
    """Where hair may grow: everywhere above the hairline (1.47 m); below that only behind the
    ears. These styles are for the bodies without goggles."""
    x, y, z = P.T
    return (z > 1.47) | ((z > low_z) & (y > back_y))

def head_dome(P):
    """Normalised distance from a tidy head shape (the leftover scalp is lumpy, old hair blob).
    Flatter at the front, where the forehead is, than at the back of the skull."""
    ry = np.where(P[:, 1] < HY, 0.285, 0.37)
    return np.sqrt(((P[:, 0] - HX) / 0.3) ** 2 + ((P[:, 1] - HY) / ry) ** 2 + ((P[:, 2] - 1.47) / 0.27) ** 2)

def choppy(P, size):
    """0..1 per hair clump (a few blocks wide), so the outer surface steps in and out."""
    q = np.floor(P / size)
    return np.modf(np.abs(np.sin(q[:, 0] * 12.9898 + q[:, 1] * 78.233 + q[:, 2] * 37.719) * 43758.5))[0]

def short_hair(P):
    e = head_dome(P)
    x, y, z = P.T
    fill = (e > 0.96) & (e < 1.04 + 0.1 * choppy(P, 0.06)) & hair_region(P, HY + 0.13, 1.28)
    # choppy fringe dipping onto the forehead
    fill |= (e > 0.96) & (e < 1.1) & (z > 1.43) & (z < 1.47) & (y < HY - 0.15) & (choppy(P, 0.06) > 0.55)
    t = np.clip((z - 1.3) / 0.45, 0, 1)
    return fill, pick(["#2e1a0c", "#3c2210", "#4a2c16", "#58361c", "#664022"], len(P), t)

def ponytail(P):
    e = head_dome(P)
    x, y, z = P.T
    # slicked back: a thin shell, with the hair gathered into a tail behind
    shell = (e > 0.96) & (e < 1.04 + 0.05 * choppy(P, 0.06)) & hair_region(P, HY + 0.13, 1.36)
    a, b = np.array([HX, HY + 0.42, 1.47]), np.array([HX, HY + 0.56, 0.98])
    ba = b - a
    h = np.clip(((P - a) @ ba) / (ba @ ba), 0, 1)
    tail = np.linalg.norm(P - (a + h[:, None] * ba), axis=1) < 0.072 - 0.03 * h
    root = np.linalg.norm(P - np.array([HX, HY + 0.36, 1.47]), axis=1) < 0.075
    tail |= root
    tie = tail & (z > 1.40) & (z < 1.44)
    t = np.clip((z - 1.0) / 0.8, 0, 1)
    rgb = pick(["#5a1e0c", "#742a12", "#8e3818", "#a8461e", "#c05628"], len(P), t)
    rgb[tie] = srgb("#1c1a18")
    return shell | tail, rgb

hair_short = blocks("Hair_Short", "Hair", 0.03, HAIR_LO, HAIR_HI, short_hair)
hair_tail = blocks("Hair_Ponytail", "Hair", 0.03, HAIR_LO, HAIR_HI, ponytail)

# ---- hats (centred on the headband ring, sitting just above the goggles)
HAT_LO, HAT_HI = (HX - 0.7, HY - 0.75, 1.5), (HX + 0.7, HY + 0.75, 1.98)
def flat_cap(P):
    x, y, z = P.T
    r = ell(P[:, :2], (HX, HY + 0.01), (0.39, 0.42))
    top = 1.62 + 0.14 * np.sqrt(np.clip(1 - r ** 2, 0, 1)) - 0.05 * np.clip(-(y - HY) / 0.42, 0, 1)
    crown = (r <= 1) & (z >= 1.55) & (z <= top)
    brim_r = ell(P[:, :2], (HX, HY - 0.30), (0.32, 0.26))
    brim = (brim_r <= 1) & (y < HY - 0.25) & (z >= 1.55) & (z <= 1.58)
    rgb = pick(["#33302c", "#3e3a35", "#4a4640", "#56514a"], len(P))
    rgb[brim] *= 0.85
    btn = (r < 0.08) & (z > top - 0.03)
    rgb[btn] = srgb("#26231f")
    return crown | brim, rgb

def beanie(P):
    x, y, z = P.T
    # snug knit dome: upright sides, rounded top, folded cuff just over the headband
    dome = (ell(P, (HX, HY, 1.5), (0.365, 0.395, 0.37)) <= 1) & (z >= 1.545)
    cuff = (ell(P[:, :2], (HX, HY), (0.385, 0.415)) <= 1) & (z >= 1.545) & (z <= 1.63)
    pom = ell(P, (HX, HY, 1.9), (0.075, 0.075, 0.07)) <= 1
    ang = np.arctan2(y - HY, x - HX)
    rib = (np.floor((ang + math.pi) / (2 * math.pi) * 40) % 2).astype(bool)
    rgb = pick(["#8a1c1a", "#9e2420", "#b02e26", "#c03a2e"], len(P))
    rgb[rib] *= 0.82
    rgb[cuff & ~rib] *= 1.08
    rgb[pom] = pick(["#d8d0c0", "#e6dece", "#f2eadc"], int(pom.sum()))
    return dome | cuff | pom, rgb

def straw_hat(P):
    x, y, z = P.T
    r = ell(P[:, :2], (HX, HY), (0.62, 0.65))
    z0 = 1.58 + 0.035 * np.clip((r - 0.78) / 0.22, 0, 1)            # brim edge curls up
    brim = (r <= 1) & (z >= z0) & (z <= z0 + 0.03)
    hgt = np.clip((z - 1.58) / 0.24, 0, 1)
    taper = 1 - 0.12 * hgt
    rc = np.sqrt(((x - HX) / (0.37 * taper)) ** 2 + ((y - HY) / (0.40 * taper)) ** 2)
    crown = (rc <= 1) & (z >= 1.58) & (z <= 1.82)
    crown &= ~((z > 1.78) & (np.abs(x - HX) < 0.06))                # pinched crease on top
    ribbon = (ell(P[:, :2], (HX, HY), (0.39, 0.42)) <= 1) & (z >= 1.6) & (z <= 1.655)
    weave = (np.floor(P / 0.025).astype(int).sum(1) % 2).astype(bool)
    rgb = pick(["#b88a3c", "#c89a48", "#d8ac58", "#e6c070"], len(P))
    rgb[weave] *= 0.88
    rgb[ribbon] = pick(["#3a2214", "#46291a", "#52301e"], int(ribbon.sum()))
    return brim | crown | ribbon, rgb

hat_cap = blocks("Hat_FlatCap", "Hats", 0.025, HAT_LO, HAT_HI, flat_cap)
hat_beanie = blocks("Hat_Beanie", "Hats", 0.025, HAT_LO, HAT_HI, beanie)
hat_straw = blocks("Hat_Straw", "Hats", 0.025, HAT_LO, HAT_HI, straw_hat)

# ---- footwear: built once in a leg's own frame (x out, -y toward the toes, z up) on 2 cm blocks,
# then placed on both legs. The shin is 0.176 x 0.208 m, so a 10 x 12 block shaft wraps it snugly.
def foot_shape(L, toe_top=0.10):
    """Shared last: sole + foot with a rounded toe. Returns (sole, foot, x, y, z)."""
    x, y, z = L.T
    ax = np.abs(x)
    rounded = ~((y < -0.22) & (ax > 0.06)) & ~((y < -0.20) & (ax > 0.08))
    sole = (ax < 0.1) & (y > -0.26) & (y < 0.13) & (z < 0.04) & rounded
    foot = (ax < 0.1) & (y > -0.24) & (y < 0.12) & (z > 0.04) & (z < 0.12) & rounded
    foot &= ~((y < -0.16) & (z > toe_top))                             # toe slopes down
    return sole, foot, x, y, z

def shaft_shape(x, y, z, top):
    return (np.abs(x) < 0.1) & (np.abs(y) < 0.12) & (z > 0.04) & (z < top)

def collar_shape(x, y, z, z0, z1):
    return (np.abs(x) < 0.12) & (np.abs(y) < 0.14) & (z > z0) & (z < z1)

def work_boots(L):
    sole, foot, x, y, z = foot_shape(L)
    shaft = shaft_shape(x, y, z, 0.22)
    cuff = collar_shape(x, y, z, 0.2, 0.26)
    rgb = pick(["#3a2213", "#442918", "#4e301c", "#583720"], len(L))
    toe = foot & (y < -0.12)
    rgb[toe] = pick(["#9a5220", "#a85c24", "#b6662a"], len(L))[toe]
    rgb[cuff] = pick(["#7a4c26", "#86552b", "#925e30"], len(L))[cuff]
    laces = shaft & (y < -0.1) & (np.abs(x) < 0.04) & (z > 0.12) & (z < 0.2) & (np.floor(z / 0.02) % 2 == 0)
    rgb[laces] = srgb("#c49a62")
    rgb[sole] = pick(["#181210", "#201814"], len(L))[sole]
    return sole | foot | shaft | cuff, rgb

def wellies(L):
    sole, foot, x, y, z = foot_shape(L, toe_top=0.12)
    shaft = shaft_shape(x, y, z, 0.34)
    rim = collar_shape(x, y, z, 0.32, 0.36)
    rgb = pick(["#2e5a2a", "#356630", "#3c7036"], len(L))
    rgb[rim] = pick(["#244a21", "#2a5226"], len(L))[rim]
    toe = foot & (y < -0.14)
    rgb[toe] *= 1.12
    rgb[sole] = pick(["#141412", "#1c1c18"], len(L))[sole]
    return sole | foot | shaft | rim, rgb

def sneakers(L):
    sole, foot, x, y, z = foot_shape(L)
    collar = collar_shape(x, y, z, 0.04, 0.14) & (np.abs(x) < 0.1) & (np.abs(y) < 0.12)
    rgb = pick(["#e2e0d8", "#eceae2", "#f4f2ec"], len(L))
    stripe = (foot | collar) & (np.abs(x) > 0.06) & (z > 0.06) & (z < 0.08) & (y > -0.18) & (y < 0.08)
    rgb[stripe] = pick(["#b02a22", "#c0342a"], len(L))[stripe]
    laces = foot & (np.abs(x) < 0.04) & (y > -0.18) & (y < -0.08) & (z > 0.08)
    rgb[laces] = pick(["#2e3a5a", "#384668"], len(L))[laces]
    rgb[sole] = pick(["#f0ead8", "#e8e2d0"], len(L))[sole]
    rgb[sole & (z < 0.02)] = pick(["#8a6a44", "#7a5c3a"], len(L))[sole & (z < 0.02)]
    return sole | foot | collar, rgb

BOOT_LO, BOOT_HI = (-0.14, -0.28, 0), (0.14, 0.16, 0.4)
boots_work = blocks("Boots_Work", "Boots", 0.02, BOOT_LO, BOOT_HI, work_boots, LEG_XF)
boots_well = blocks("Boots_Wellies", "Boots", 0.02, BOOT_LO, BOOT_HI, wellies, LEG_XF)
boots_sneak = blocks("Boots_Sneakers", "Boots", 0.02, BOOT_LO, BOOT_HI, sneakers, LEG_XF)

# ---- bake the new block parts to small textures (glTF/Godot need image textures)
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 1
sc.render.bake.margin = 4

def finish_mat(m, img):
    nt = m.node_tree; nt.nodes.clear()
    tex = nt.nodes.new("ShaderNodeTexImage"); tex.image = img; tex.interpolation = "Closest"
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.85; bsdf.inputs["Specular IOR Level"].default_value = 0.15
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"]); nt.links.new(bsdf.outputs[0], out.inputs[0])

def bake_blocks(o, size=512):
    for x in vl.objects:
        x.select_set(False)
    vl.objects.active = o; o.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")
    img = bpy.data.images.new(o.name + "_albedo", size, size, alpha=False)
    m = bpy.data.materials.new(o.name + "_mat"); m.use_nodes = True
    nt = m.node_tree; nt.nodes.clear()
    ca = nt.nodes.new("ShaderNodeVertexColor"); ca.layer_name = "Col"
    em = nt.nodes.new("ShaderNodeEmission"); out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(ca.outputs[0], em.inputs[0]); nt.links.new(em.outputs[0], out.inputs[0])
    tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = img; nt.nodes.active = tn
    o.data.materials.clear(); o.data.materials.append(m)
    bpy.ops.object.bake(type="EMIT")
    img.filepath_raw = os.path.join(OUT, img.name + ".png"); img.file_format = "PNG"; img.save()
    finish_mat(m, img)
    o.select_set(False)

for o in (hair_short, hair_tail, hat_cap, hat_beanie, hat_straw, boots_work, boots_well, boots_sneak):
    bake_blocks(o)

# ---- outfits: recolour the body texture by region
alb_img = body.data.materials[0].node_tree.nodes["Image Texture"].image if "Image Texture" in body.data.materials[0].node_tree.nodes \
    else next(n.image for n in body.data.materials[0].node_tree.nodes if n.type == "TEX_IMAGE")
TW, TH = alb_img.size

def bake_map(o, emit_builder, name):
    img = bpy.data.images.new(name, TW, TH, alpha=False, float_buffer=True)
    img.colorspace_settings.name = "Non-Color"
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; nt.nodes.clear()
    em = nt.nodes.new("ShaderNodeEmission"); out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(emit_builder(nt), em.inputs[0]); nt.links.new(em.outputs[0], out.inputs[0])
    tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = img; nt.nodes.active = tn
    keep = list(o.data.materials)
    o.data.materials.clear(); o.data.materials.append(m)
    for x in vl.objects:
        x.select_set(False)
    vl.objects.active = o; o.select_set(True)
    sc.render.bake.margin = 0
    bpy.ops.object.bake(type="EMIT")
    o.data.materials.clear()
    for k in keep:
        o.data.materials.append(k)
    o.select_set(False)
    return np.array(img.pixels[:], np.float32).reshape(TH, TW, 4)[..., :3]

def pos_socket(nt):
    g = nt.nodes.new("ShaderNodeNewGeometry")
    add = nt.nodes.new("ShaderNodeVectorMath"); add.operation = "ADD"
    add.inputs[1].default_value = (1, 1, 0)                         # keep values positive
    nt.links.new(g.outputs["Position"], add.inputs[0]); return add.outputs[0]

def part_socket(nt):
    a = nt.nodes.new("ShaderNodeAttribute"); a.attribute_name = "part"; a.attribute_type = "GEOMETRY"
    d = nt.nodes.new("ShaderNodeMath"); d.operation = "DIVIDE"; d.inputs[1].default_value = 16
    nt.links.new(a.outputs["Fac"], d.inputs[0]); return d.outputs[0]

POS = bake_map(body, pos_socket, "pos_map") - np.array([1, 1, 0])
PART = np.round(bake_map(body, part_socket, "part_map")[..., 0] * 16).astype(int)
covered = np.abs(POS).sum(-1) > 1e-4
alb = np.array(alb_img.pixels[:], np.float32).reshape(TH, TW, 4)[..., :3].copy()
r, g, b = alb[..., 0], alb[..., 1], alb[..., 2]
lum = 0.3 * r + 0.59 * g + 0.11 * b
sat = (alb.max(-1) - alb.min(-1)) / np.maximum(alb.max(-1), 1e-4)
X, Y, Z = POS[..., 0], POS[..., 1], POS[..., 2]
proj = covered & (PART == ID["projection"])

# Clothes are repainted per 2.5 cm block (one colour per block, like the rest of the model) so
# patterns read cleanly. Each texel is first sorted by its own colour, then every block takes the
# majority. Skin, the medallion, rivets and the black cord/wristbands are left alone.
CELL_T = 0.025
zone = proj & (Z > 0.36) & (Z < 1.13)                        # below the chin, above the legs
metal = zone & (sat < 0.18) & (lum > 0.3)
gold = zone & (r > 0.6) & (g > 0.45) & (b < 0.35) & (g > r * 0.72)
cord = zone & (lum < 0.09) & (sat < 0.35) & (Z > 0.98)         # the medallion's cord
fixed = metal | gold | cord                                   # never repainted
green = zone & ~fixed & (g > r * 0.85) & (g > b * 1.08)
skin_t = zone & ~fixed & ~green & (r > g) & (sat < 0.66) & (lum > 0.32)   # leather is more saturated
vote = zone & ~fixed
pants = covered & (PART == ID["pants"])
ci = np.floor(POS / CELL_T).astype(np.int64)
KEY = ((ci[..., 0] + 500) * 1000 + (ci[..., 1] + 500)) * 1000 + ci[..., 2]

def cells(mask):
    """Per-block grouping of the texels in mask: (inverse index, block mean lum, block keys)."""
    uk, inv = np.unique(KEY[mask], return_inverse=True)
    n = np.bincount(inv)
    return inv, np.bincount(inv, weights=lum[mask]) / n, uk, n

# each block takes the majority of skin / shirt / leather among its texels
inv_c, _, _, n_c = cells(vote)
f_green = np.bincount(inv_c, weights=green[vote]) / n_c
f_skin = np.bincount(inv_c, weights=skin_t[vote]) / n_c
cls = np.where(f_skin >= np.maximum(f_green, 1 - f_green - f_skin), 1,
               np.where(f_green >= 1 - f_green - f_skin, 2, 3))[inv_c]
klass = np.zeros(zone.shape, np.int8); klass[vote] = cls
# arms: above the sleeve hem it's all sleeve; below it (forearm, wristband, hand) stays as drawn
arm = zone & (np.abs(X - LCX) > 0.25)
klass[arm & (Z > 0.84) & ~fixed] = 2
klass[arm & (Z <= 0.84) & (klass != 2)] = 0                   # green hem blocks still count as sleeve
klass[arm & (Z <= 0.74)] = 0
shirt = klass == 2
leather = klass == 3
print("texels: shirt", int(shirt.sum()), "leather", int(leather.sum()), "pants", int(pants.sum()))

def cell_xyz(keys):
    k = keys.copy(); z = k % 1000; k //= 1000; y = k % 1000 - 500; x = k // 1000 - 500
    return x, y, z

def paint(img, mask, spec):
    """Repaint mask block by block. spec: ("solid", pal) or ("check", light, mid, dark, size)."""
    inv, bl, keys, _ = cells(mask)
    lo, hi = np.percentile(bl, 5), np.percentile(bl, 95)
    t = np.clip((bl - lo) / max(hi - lo, 1e-4), 0, 0.999)          # folds: darker blocks
    jit = np.random.default_rng(11).uniform(-0.12, 0.12, len(keys))
    if spec[0] == "solid":
        P = np.array([srgb(h) for h in spec[1]])
        col = P[np.clip(((t + jit) * len(P)).astype(int), 0, len(P) - 1)]
    else:
        _, light, mid, dark, size = spec
        x, y, z = cell_xyz(keys)
        u = (np.floor((x + y) / size) % 2).astype(bool)             # vertical bands, wrap the sides
        v = (np.floor(z / size) % 2).astype(bool)
        pals = [np.array([srgb(h) for h in p]) for p in (light, mid, dark)]
        which = np.where(u & v, 2, np.where(u | v, 1, 0))
        col = np.zeros((len(keys), 3))
        pick_i = np.random.default_rng(12).integers(0, 9, len(keys))
        for w_, P in enumerate(pals):
            m = which == w_
            col[m] = P[pick_i[m] % len(P)]
        col *= (0.78 + 0.32 * t)[:, None]
    img[mask] = col[inv]

# Goggles and their headband belong to the brewer only. Other bodies get them flattened back to
# the head shape below them, painted as forehead skin in front and short hair round the sides.
# up the front of the face: eyes 1.30-1.36, a strip of forehead, then dark fringe from 1.40,
# the black band ~1.46 and the goggles above it
BAND_Z = (1.395, 1.85)
DX, DY = (-0.272, 0.282), (-0.262, 0.352)                       # head profile just under the band
head_tex = proj | (covered & (PART == ID["scalp"]))
front = (Y - HY < -0.18) & (np.abs(X - HX) < 0.25)
# forehead skin up to a natural hairline; everything else round the top is short dark hair
forehead = head_tex & front & (Z > BAND_Z[0]) & (Z < 1.47)
scalp_hair = head_tex & (Z > 1.36) & ~(front & (Z < 1.47))

def no_goggles_mesh(src):
    me = src.data.copy()
    bpart = np.zeros(len(me.polygons), np.int32)
    me.attributes["part"].data.foreach_get("value", bpart)
    ears = {v for p in me.polygons if bpart[p.index] in (ID["skin"], ID["skin_inner"]) for v in p.vertices}
    for v in me.vertices:
        if v.index in ears or not (BAND_Z[0] < v.co.z < BAND_Z[1]):
            continue
        v.co.x = HX + min(max(v.co.x - HX, DX[0]), DX[1])
        v.co.y = HY + min(max(v.co.y - HY, DY[0]), DY[1])
    return me

OUTFITS = {   # shirt, apron/straps, trousers, keeps goggles
    "Brewer": (("solid", ["#3a4a1a", "#465820", "#526626", "#5e742c"]),
               ("solid", ["#62340f", "#743f14", "#874b1a", "#9a5720", "#ac6428"]), None, True),
    "Overalls": (("solid", ["#c6bea8", "#d2cab4", "#ded7c2", "#e8e2ce"]),
                 ("solid", ["#203660", "#284270", "#304e80", "#3a5a90"]),
                 ("solid", ["#1c3058", "#243a66", "#2c4674", "#345282"]), False),
    "Flannel": (("check", ["#a8261e", "#b42c22", "#c03428"], ["#5a1614", "#661a16"], ["#1c1414", "#241a18"], 3),
                ("solid", ["#2a2a2e", "#323236", "#3a3a40", "#44444a"]),
                ("solid", ["#6a5c40", "#766848", "#827452", "#8e805c"]), False),
}
body_mat = body.data.materials[0]
bodies = {}
plain_head = None
for name, (sh, lea, pa, goggles) in OUTFITS.items():
    img = alb.copy()
    paint(img, shirt, sh)
    paint(img, leather, lea)
    if pa:
        paint(img, pants, pa)
    if not goggles:
        paint(img, forehead, ("solid", ["#e89c56", "#eea660", "#f2ae68", "#f6b670"]))   # face's own tone
        paint(img, scalp_hair, ("solid", ["#3a2414", "#462c18", "#52341d", "#5e3c22"]))
    im = bpy.data.images.new("body_" + name.lower() + "_albedo", TW, TH, alpha=False)
    im.pixels.foreach_set(np.concatenate([img, np.ones((TH, TW, 1), np.float32)], -1).ravel())
    im.filepath_raw = os.path.join(OUT, im.name + ".png"); im.file_format = "PNG"; im.save()
    m = body_mat.copy(); m.name = "Body_" + name
    finish_mat(m, im)
    if goggles:
        o = body
    else:
        if plain_head is None:
            plain_head = no_goggles_mesh(body)
        o = body.copy(); o.data = plain_head.copy(); o.name = "Body_" + name
        coll("Body").objects.link(o)
    o.data.materials.clear(); o.data.materials.append(m)
    bodies[name] = o

# ---- previews: a few combinations, one character per image
for eng in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
    try:
        sc.render.engine = eng; break
    except TypeError:
        pass
sc.world = bpy.data.worlds.new("W"); sc.world.use_nodes = True
bg = next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs[0].default_value = (0.25, 0.25, 0.25, 1)
try:
    sc.view_settings.view_transform = "Standard"
except TypeError:
    pass
for nm, rot, e in (("Key", (45, 0, -30), 2.6), ("Fill", (70, 0, 150), 0.9)):
    l = bpy.data.lights.new(nm, "SUN"); l.energy = e
    lo_ = bpy.data.objects.new(nm, l); lo_.rotation_euler = [math.radians(a) for a in rot]
    sc.collection.objects.link(lo_)
cd = bpy.data.cameras.new("Cam"); cd.type = "ORTHO"; cd.ortho_scale = 2.25
cam = bpy.data.objects.new("Cam", cd); sc.collection.objects.link(cam); sc.camera = cam
sc.render.resolution_x, sc.render.resolution_y = 700, 900

PARTS = [o for c in ("Body", "Hair", "Hats", "Boots") for o in coll(c).objects]
def show(names):
    for o in PARTS:
        o.hide_render = o.hide_viewport = o.name not in names
COMBOS = {
    "brewer": ["Body_Brewer", "Hair_Spiky", "Boots_Work"],
    "farmer": ["Body_Overalls", "Hat_Straw", "Boots_Wellies"],
    "lumberjack": ["Body_Flannel", "Hat_Beanie", "Boots_Work"],
    "barkeep": ["Body_Overalls", "Hair_Ponytail", "Boots_Sneakers"],
    "regular": ["Body_Flannel", "Hat_FlatCap", "Boots_Sneakers"],
    "shorthair": ["Body_Flannel", "Hair_Short", "Boots_Wellies"],
}
for name, parts in COMBOS.items():
    show(parts)
    for view, loc in (("34", (5, -6.5, 3.1)), ("front", (0, -8, 0.95)), ("back", (-4, 7, 2.2))):
        look = Vector((0, 0, 0.95))
        cam.location = loc
        cam.rotation_euler = (look - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(OUT, f"combo_{name}_{view}.png")
        bpy.ops.render.render(write_still=True)

# ---- save kit: default look visible; export every part on its own
show(COMBOS["brewer"])
for o in PARTS:
    o.hide_viewport = False
    o.hide_set(o.name not in COMBOS["brewer"])
for im in bpy.data.images:
    if im.source == "GENERATED" and im.has_data and not im.name.endswith("_map"):
        im.pack()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "brewer_kit.blend"))
for o in PARTS:
    for x in vl.objects:
        x.select_set(False)
    o.hide_set(False); o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "parts", o.name.lower() + ".glb"),
                              use_selection=True, export_cameras=False, export_lights=False)
# the default look as one file: the brewer the game already uses
for x in vl.objects:
    x.select_set(x.name in COMBOS["brewer"])
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "brewer.glb"), use_selection=True,
                          export_cameras=False, export_lights=False)
print("done")
