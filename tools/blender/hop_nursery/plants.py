"""Procedural plants for the hop nursery, at every growth stage.

One generator per plant habit (fruit tree, conifer, banana, papaya, rosette,
cane, vine on a trellis, shrub, bramble, low herb, flower) plus hops. A species
is a generator + a few numbers (size, leaf shape, fruit look), listed in SPECIES
under the same keys as scripts/data/fruit_database.gd.

Stages (what greenhouse_bed.gd shows):
  sprout   — a start just planted
  young    — a quarter of the way
  growing  — full-size leaves; flowers on flowering plants
  fruiting — unripe (green) fruit / buds
  ripe     — ready to pick
Hops (hop_breeding_art.gd): seedling, climbing, flowering, mature.
"""
from __future__ import annotations

import math

from mathutils import Matrix, Vector

import common as C

STAGES = ["sprout", "young", "growing", "fruiting", "ripe"]
HOP_STAGES = ["seedling", "climbing", "flowering", "mature"]
SIZE = {"sprout": 0.16, "young": 0.42, "growing": 0.78, "fruiting": 0.95, "ripe": 1.0}

V = Vector
UPV = V((0, 0, 1))


def _m():
    return {
        "bark": C.mat_basic("Bark", "#5d4632", rough=0.9, vcol=True, noise=0.3, noise_scale=30, bump=0.3),
        "stem": C.mat_basic("Stem", "#4f6b2c", rough=0.6, vcol=True),
        "petiole_red": C.mat_basic("PetioleRed", "#a32a35", rough=0.45, vcol=True, coat=0.2),
        "flower": C.mat_basic("Flower", "#ffffff", rough=0.5, vcol=True, sheen=0.3),
        "fruit": C.mat_basic("Fruit", "#ffffff", rough=0.35, vcol=True, coat=0.25),
        "fruit_matte": C.mat_basic("FruitMatte", "#ffffff", rough=0.75, vcol=True, sheen=0.4),
        "fruit_bumpy": C.mat_basic("FruitBumpy", "#ffffff", rough=0.45, vcol=True, bump=0.6, bump_scale=140),
        "dry": C.mat_basic("DryLeaf", "#a08a5a", rough=0.8, vcol=True),
        "spine": C.mat_basic("Spine", "#3a2a1c", rough=0.6),
        "wood": C.mat_basic("TrellisWood", "#8a6a48", rough=0.8, vcol=True, noise=0.2, noise_scale=5),
        "wire": C.mat_basic("Wire", "#9aa0a4", rough=0.3, metal=0.9),
    }


def _leafmat(spec):
    return C.mat_leaf("Leaf_" + spec.get("leaf_col", "#3f7a2c").lstrip("#") + str(spec.get("gloss", 0.5)),
                      spec.get("leaf_col", "#3f7a2c"), rough=spec.get("leaf_rough", 0.45),
                      gloss=spec.get("gloss", 0.5))


def lin(hexcol):
    return C.srgb(hexcol)


def mix(a, b, t):
    return tuple(a[i] * (1 - t) + b[i] * t for i in range(3))


def _ball(rng, shell=0.28):
    """Point in the unit ball, packed toward the surface (leafy crowns)."""
    while True:
        v = V((rng.random() * 2 - 1, rng.random() * 2 - 1, rng.random() * 2 - 1))
        if 0.05 < v.length <= 1.0:
            break
    return v.normalized() * (rng.random() ** shell)


def _rand_dir(rng, up_bias=0.3):
    a = rng.random() * math.tau
    z = up_bias + (rng.random() - 0.5) * 0.9
    return V((math.cos(a), math.sin(a), z)).normalized()


# ── fruit / flowers ──────────────────────────────────────────────────────────
def fruit_col(spec, stage, rng):
    ripe = lin(spec["fruit_col"])
    green = lin(spec.get("unripe_col", "#7c9a3c"))
    if stage == "ripe":
        c = ripe
        j = 0.12
    else:
        c = mix(green, ripe, 0.12)
        j = 0.08
    k = 1.0 + (rng.random() - 0.5) * j * 2
    return tuple(min(1.0, v * k) for v in c)


def add_fruit(mb, M, spec, stage, pos, rng, scale=1.0, hang=None):
    """One fruit at pos (its top hangs from pos)."""
    shape = spec.get("fruit_shape", "round")
    r = spec.get("fruit_r", 0.04) * scale * (0.85 if stage == "fruiting" else 1.0)
    r *= 0.85 + rng.random() * 0.3
    col = fruit_col(spec, stage, rng)
    mat = M[spec.get("fruit_mat", "fruit")]
    pos = V(pos)
    # short stalk
    c = pos - V((0, 0, r * 1.05))
    mb.tube([pos + V((0, 0, r * 0.2)), c + V((0, 0, r * 0.8))], [r * 0.08, r * 0.08], M["stem"], (0.8, 0.8, 0.6), sides=4,
            cap=False)
    tilt = Matrix.Rotation((rng.random() - 0.5) * 0.5, 3, "X") @ Matrix.Rotation(rng.random() * math.tau, 3, "Z")
    if shape == "round":
        mb.ellipsoid(c, (r, r, r * 0.95), mat, col, rot=tilt)
    elif shape == "oval":
        mb.ellipsoid(c - V((0, 0, r * 0.2)), (r * 0.8, r * 0.8, r * 1.2), mat, col, rot=tilt)
    elif shape == "pear":
        mb.ellipsoid(c - V((0, 0, r * 0.3)), (r, r, r * 1.3), mat, col, rot=tilt, taper=0.45)
    elif shape == "fig":
        mb.ellipsoid(c - V((0, 0, r * 0.1)), (r, r, r * 1.15), mat, col, rot=tilt, taper=0.6)
    elif shape == "mango":
        mb.ellipsoid(c - V((0, 0, r * 0.5)), (r * 0.8, r * 0.65, r * 1.35), mat, col,
                     rot=tilt @ Matrix.Rotation(0.3, 3, "Y"))
    elif shape == "lemon":
        mb.ellipsoid(c - V((0, 0, r * 0.2)), (r * 0.82, r * 0.82, r * 1.15), mat, col, rot=tilt)
        mb.ellipsoid(c - V((0, 0, r * 1.35)), (r * 0.18, r * 0.18, r * 0.16), mat, col)
    elif shape == "berry":
        mb.ellipsoid(c, (r, r, r * 0.9), mat, col, segs=7, rings=5)
    elif shape == "drupelet":          # blackberry / raspberry: a dome of beads
        for k in range(14):
            a = k * 2.39996
            h = (k / 13.0) * 2 - 1
            rr = math.sqrt(max(0.0, 1 - h * h))
            mb.ellipsoid(c + V((math.cos(a) * rr * r * 0.75, math.sin(a) * rr * r * 0.75, h * r * 0.9)),
                         (r * 0.38, r * 0.38, r * 0.38), mat, col, segs=6, rings=4)
    elif shape == "hip":
        mb.ellipsoid(c - V((0, 0, r * 0.2)), (r * 0.7, r * 0.7, r * 1.1), mat, col, rot=tilt)
    else:
        mb.ellipsoid(c, (r, r, r), mat, col, rot=tilt)


def add_cluster(mb, M, spec, stage, pos, rng, n=8, spread=0.05, scale=1.0, cone=True):
    """Grapes / blueberries / elderberries: n small fruits hanging from pos."""
    pos = V(pos)
    for k in range(n):
        if cone:
            t = k / max(n - 1, 1)
            a = k * 2.39996
            rr = spread * (1.0 - t * 0.7)
            p = pos + V((math.cos(a) * rr, math.sin(a) * rr, -t * spread * 2.2))
        else:   # flat umbel
            a = k * 2.39996
            rr = spread * math.sqrt((k + 0.5) / n)
            p = pos + V((math.cos(a) * rr, math.sin(a) * rr, -rr * 0.25))
        add_fruit(mb, M, dict(spec, fruit_shape="berry"), stage, p, rng, scale)


def add_flower(mb, M, pos, col, rng, r=0.025, petals=5, face=None, center="#f0c93a", cup=0.2):
    """A small open flower: petals around a centre, facing `face` (default up/out)."""
    pos = V(pos)
    face = (face or V((rng.random() - 0.5, rng.random() - 0.5 - 0.3, 1.0))).normalized()
    t, s, n = C.frame_from(face.orthogonal(), face)
    c = lin(col) if isinstance(col, str) else col
    for k in range(petals):
        a = math.tau * k / petals + rng.random() * 0.2
        d = (t * math.cos(a) + s * math.sin(a))
        mb.ellipsoid(pos + d * r * 0.6 + face * r * cup * 0.5, (r * 0.55, r * 0.32, r * 0.08), M["flower"], c,
                     rot=_basis(d, face), segs=7, rings=4)
    mb.ellipsoid(pos + face * r * 0.12, (r * 0.25, r * 0.25, r * 0.15), M["flower"], lin(center), segs=6, rings=4)


def _basis(xdir, zdir):
    x = V(xdir).normalized()
    z = V(zdir).normalized()
    y = z.cross(x).normalized()
    x = y.cross(z).normalized()
    return Matrix((x, y, z)).transposed()


# ── generators ───────────────────────────────────────────────────────────────
def gen_tree(mb, M, spec, stage, pos, rng):
    """Dwarf fruit tree: trunk, scaffold branches, a leafy crown, fruit/blossom."""
    f = SIZE[stage]
    L = _leafmat(spec)
    pos = V(pos)
    H = spec.get("h", 1.9) * f
    if stage == "sprout":
        top = pos + V((0, 0, 0.22))
        mb.tube([pos, top], [0.008, 0.005], M["bark"], (1, 1, 1), sides=5)
        for k in range(6):
            a = k * 2.4
            z = 0.08 + k * 0.025
            d = V((math.cos(a), math.sin(a), 0.5))
            C.add_leaf(mb, pos + V((0, 0, z)), d, spec.get("leaf_len", 0.09) * 0.7, spec.get("leaf_w", 0.035) * 0.7,
                       L, C.jitter_col(rng), spec.get("leaf_shape", "elliptic"), droop=0.1)
        return
    trunk_h = H * spec.get("trunk", 0.38)
    tr = spec.get("trunk_r", 0.045) * (0.4 + 0.6 * f)
    lean = V(((rng.random() - 0.5) * 0.08, (rng.random() - 0.5) * 0.08, 0))
    ttop = pos + V((0, 0, trunk_h)) + lean
    mb.tube([pos - V((0, 0, 0.02)), pos + V((0, 0, trunk_h * 0.5)) + lean * 0.4, ttop], [tr * 1.25, tr, tr * 0.85],
            M["bark"], (1, 1, 1), sides=8)
    crown_r = spec.get("crown", 0.65) * f
    crown_h = (H - trunk_h)
    cc = ttop + V((0, 0, crown_h * 0.5))
    # scaffold branches
    nb = spec.get("branches", 5)
    tips = []
    for k in range(nb):
        a = math.tau * k / nb + rng.random() * 0.5
        out = V((math.cos(a), math.sin(a), 0))
        p1 = ttop + out * crown_r * 0.35 + V((0, 0, crown_h * 0.25))
        p2 = ttop + out * crown_r * 0.8 + V((0, 0, crown_h * (0.55 + rng.random() * 0.3)))
        mb.tube([ttop, p1, p2], [tr * 0.7, tr * 0.45, tr * 0.15], M["bark"], (1, 1, 1), sides=6)
        tips.append(p2)
    # leaves in a shell around the crown centre
    nl = int(spec.get("leaves", 260) * 2.0 * (f ** 1.3))
    ll = spec.get("leaf_len", 0.11)
    lw = spec.get("leaf_w", 0.045)
    shape = spec.get("leaf_shape", "elliptic")
    lobed = spec.get("lobed")
    for _ in range(nl):
        d = _ball(rng)
        p = cc + V((d.x * crown_r, d.y * crown_r, d.z * crown_h * 0.55))
        ld = (d * 0.8 + V((rng.random() - 0.5, rng.random() - 0.5, 0.2 + rng.random() * 0.6))).normalized()
        if lobed:
            C.add_palmate(mb, p, ld, ll * (0.8 + rng.random() * 0.4), L, C.jitter_col(rng), lobes=lobed,
                          lobe_depth=spec.get("lobe_depth", 0.45), cup=0.1, droop=0.25)
        else:
            C.add_leaf(mb, p, ld, ll * (0.8 + rng.random() * 0.4), lw * (0.85 + rng.random() * 0.3), L,
                       C.jitter_col(rng), shape, droop=0.3, fold=0.2, nu=2, nv=5)
    if stage == "growing" and spec.get("blossom"):
        for _ in range(int(spec.get("blossoms", 40))):
            d = _rand_dir(rng, 0.25)
            p = cc + V((d.x * crown_r * 1.02, d.y * crown_r * 1.02, d.z * crown_h * 0.58))
            add_flower(mb, M, p, spec["blossom"], rng, r=spec.get("blossom_r", 0.022), face=d + V((0, -0.4, 0.6)))
    if stage in ("fruiting", "ripe"):
        nf = spec.get("fruits", 14)
        for _ in range(nf):
            d = _rand_dir(rng, -0.1)
            if d.y > 0.4:            # favour the camera side and the sides of the crown
                d.y = -d.y
            o = spec.get("fruit_out", 0.95)      # past 1 = clear of the leaves, easy to see
            p = cc + V((d.x * crown_r * o, d.y * crown_r * o, d.z * crown_h * (0.45 if o < 1 else 0.6 * o) - crown_h * 0.05))
            if spec.get("fruit_cluster"):
                add_cluster(mb, M, spec, stage, p, rng, n=spec["fruit_cluster"], spread=spec.get("cluster_spread", 0.03))
            else:
                add_fruit(mb, M, spec, stage, p, rng)


def gen_conifer(mb, M, spec, stage, pos, rng):
    """Spruce: tiers of drooping branches covered in needle sprays; spring tips."""
    f = SIZE[stage]
    pos = V(pos)
    H = spec.get("h", 1.8) * f
    L = _leafmat(spec)
    tip_mat = C.mat_leaf("SpruceTip", "#9ccc4a", rough=0.5)
    mb.tube([pos, pos + V((0, 0, H))], [0.035 * f + 0.006, 0.004], M["bark"], (1, 1, 1), sides=6)
    tiers = max(3, int(9 * f))
    for ti in range(tiers):
        tz = 0.12 * f + (H * 0.92 - 0.12 * f) * ti / max(tiers - 1, 1)
        reach = (0.62 * f) * (1.0 - ti / tiers) + 0.06
        nbr = 6 if ti < tiers - 1 else 4
        for k in range(nbr):
            a = math.tau * k / nbr + ti * 0.6 + rng.random() * 0.3
            out = V((math.cos(a), math.sin(a), -0.15))
            b0 = pos + V((0, 0, tz))
            b1 = b0 + out * reach
            mb.tube([b0, b1], [0.008, 0.002], M["bark"], (1, 1, 1), sides=4, cap=False)
            n = max(4, int(reach * 40))
            for j in range(n):
                t = (j + 1) / n
                p = b0.lerp(b1, t)
                for sgn in (-1, 1):
                    side = out.cross(UPV).normalized() * sgn
                    d = (side + out * 0.6 + V((0, 0, 0.25))).normalized()
                    C.add_leaf(mb, p, d, 0.06, 0.012, L, C.jitter_col(rng, 0.95, 0.1, 0.03), "lance", fold=0.1,
                               droop=0.1, nu=1, nv=3)
            if stage in ("fruiting", "ripe"):
                bright = stage == "ripe"
                if bright and "tips" in spec:       # the forest tree, part picked
                    bright = rng.random() < spec["tips"]
                C.add_leaf(mb, b1, out + V((0, 0, 0.3)), 0.07 if bright else 0.035, 0.03, tip_mat if bright else L,
                           (1, 1, 1), "ovate", fold=0.5, droop=0.0, nu=2, nv=4)


def gen_banana(mb, M, spec, stage, pos, rng):
    f = SIZE[stage]
    pos = V(pos)
    L = _leafmat(spec)
    H = spec.get("h", 1.5) * f
    r0 = 0.08 * f + 0.01
    stem_col = (0.75, 0.85, 0.55)
    top = pos + V((0, 0, H))
    mb.tube([pos - V((0, 0, 0.02)), pos + V((0, 0, H * 0.5)), top], [r0 * 1.2, r0, r0 * 0.75], M["stem"], stem_col, sides=10)
    nl = 3 if stage == "sprout" else int(6 + 4 * f)
    for k in range(nl):
        a = k * 2.39996 + rng.random() * 0.3
        rise = 0.85 - 0.75 * (k / nl)       # young leaves stand up, old ones arch out
        d = V((math.cos(a), math.sin(a), rise))
        llen = (1.05 * f + 0.12) * (0.75 + 0.25 * (k / nl))
        base = top - V((0, 0, 0.12 * f * (k % 3)))
        petiole = base + d.normalized() * llen * 0.18
        mb.tube([base, petiole], [0.016 * f + 0.004, 0.01 * f + 0.003], M["stem"], stem_col, sides=5)
        old = k == 0 and stage in ("fruiting", "ripe")
        tears = tuple(j for j in range(3, 22) if rng.random() < 0.18) if stage != "sprout" else ()
        C.add_leaf(mb, petiole, d, llen, llen * 0.22, M["dry"] if old else L,
                   C.jitter_col(rng, 1.0, 0.08), "paddle", fold=0.3, droop=0.75 if not old else 1.1, nu=3, nv=22,
                   tears=tears,
                   twist=(rng.random() - 0.5) * 0.3)
    if stage in ("fruiting", "ripe", "growing"):
        # bunch on a stalk bending out and down, with the purple bell below
        side = V((0.3, -0.85, 0)).normalized()
        s0 = top - V((0, 0, 0.02))
        s1 = s0 + side * 0.22 + V((0, 0, 0.05))
        s2 = s1 + side * 0.1 - V((0, 0, 0.35))
        s3 = s2 - V((0, 0, 0.35))
        mb.tube([s0, s1, s2, s3], [0.022, 0.02, 0.018, 0.012], M["stem"], stem_col, sides=6)
        mb.ellipsoid(s3 - V((0, 0, 0.06)), (0.045, 0.045, 0.1), M["fruit"], lin("#6a1f3a"), taper=0.5)
        if stage != "growing":
            col_stage = "ripe" if stage == "ripe" else "fruiting"
            for hand in range(6):
                hz = s1.lerp(s3, 0.08 + hand * 0.13)
                for k in range(9):
                    a = math.tau * k / 9 + hand * 0.3
                    if math.sin(a) > 0.55:         # leave the back of the stalk bare
                        continue
                    out = V((math.cos(a), math.sin(a), 0))
                    b0 = hz + out * 0.025
                    b1 = b0 + out * 0.09 + V((0, 0, 0.06))
                    b2 = b1 + out * 0.03 + V((0, 0, 0.09))
                    c = fruit_col(spec, col_stage, rng)
                    mb.tube([b0, b1, b2], [0.018, 0.022, 0.01], M["fruit"], c, sides=6)


def gen_papaya(mb, M, spec, stage, pos, rng):
    f = SIZE[stage]
    pos = V(pos)
    L = _leafmat(spec)
    H = spec.get("h", 1.8) * f
    r0 = 0.06 * f + 0.008
    top = pos + V((0, 0, H))
    mb.tube([pos - V((0, 0, 0.02)), top], [r0, r0 * 0.6], M["stem"], (0.72, 0.75, 0.6), sides=9)
    # leaf scars ring the trunk
    for k in range(int(10 * f)):
        z = H * (0.1 + 0.6 * k / max(int(10 * f), 1))
        mb.ellipsoid(pos + V((0, 0, z)), (r0 * 1.03, r0 * 1.03, 0.008), M["bark"], (0.8, 0.8, 0.7), segs=10, rings=3)
    nl = 4 if stage == "sprout" else int(7 + 6 * f)
    for k in range(nl):
        a = k * 2.39996
        rise = 0.9 - 1.0 * (k / nl)
        d = V((math.cos(a), math.sin(a), rise)).normalized()
        plen = (0.42 * f + 0.05) * (0.45 + 0.75 * rng.random())
        d = (d + V((0, 0, -0.25 * rng.random()))).normalized()
        p1 = top + d * plen
        mb.tube([top, top + d * plen * 0.5 + V((0, 0, 0.03)), p1], [0.008 * f + 0.002] * 3, M["stem"], (0.75, 0.8, 0.5),
                sides=5)
        C.add_palmate(mb, p1, (d + V((0, 0, -0.35))).normalized(), (0.42 * f + 0.06) * (0.8 + 0.4 * rng.random()), L,
                      C.jitter_col(rng), lobes=7, lobe_depth=0.42, cup=-0.05, droop=0.35, sinus=0.4, teeth_amt=0.08,
                      rings=4, segs=48, rng=rng)
    if stage in ("fruiting", "ripe"):
        for k in range(spec.get("fruits", 9)):
            a = k * 2.39996
            if math.sin(a) > 0.6:
                continue
            z = H * (0.72 + 0.18 * rng.random())
            p = pos + V((math.cos(a) * r0 * 1.2, math.sin(a) * r0 * 1.2, z))
            r = spec["fruit_r"] * (0.8 + rng.random() * 0.3)
            out = V((math.cos(a), math.sin(a), 0))
            mb.ellipsoid(p + out * r * 0.7 - V((0, 0, r * 0.6)), (r * 0.8, r * 0.8, r * 1.4), M["fruit"],
                         fruit_col(spec, stage, rng), rot=_basis(out.cross(UPV), UPV))
    elif stage == "growing":
        for k in range(10):
            a = k * 2.39996
            add_flower(mb, M, pos + V((math.cos(a) * r0 * 1.4, math.sin(a) * r0 * 1.4, H * 0.85)), "#fff6d8", rng,
                       r=0.02, face=V((math.cos(a), math.sin(a), 0.4)))


def gen_rosette(mb, M, spec, stage, pos, rng):
    """Pineapple / agave: stiff strap leaves from a crown; fruit or flower stalk."""
    f = SIZE[stage]
    pos = V(pos)
    L = _leafmat(spec)
    nl = int(spec.get("leaves", 28) * (0.35 + 0.65 * f))
    ll = spec.get("leaf_len", 0.6) * (0.25 + 0.75 * f)
    lw = spec.get("leaf_w", 0.04) * (0.4 + 0.6 * f)
    thick = spec.get("thick", False)
    for k in range(nl):
        a = k * 2.39996 + rng.random() * 0.15
        rise = 1.4 - 1.25 * (k / nl) + (rng.random() - 0.5) * 0.2
        d = V((math.cos(a), math.sin(a), rise)).normalized()
        base = pos + V((0, 0, 0.02 + 0.03 * f * (1 - k / nl)))
        C.add_leaf(mb, base, d, ll * (0.8 + 0.3 * (k / nl)), lw, L, C.jitter_col(rng, 1.0, 0.07), "strap" if not thick else "lance",
                   fold=0.55 if thick else 0.35, droop=spec.get("droop", 0.3), nu=2, nv=7)
        if thick:      # dark terminal spine
            tip = base + d * ll * (0.8 + 0.3 * (k / nl))
            mb.tube([tip - d * 0.03, tip + d * 0.025], [0.006, 0.001], M["spine"], sides=4, cap=False)
    kind = spec.get("rosette", "pineapple")
    if kind == "pineapple" and stage in ("growing", "fruiting", "ripe"):
        c = pos + V((0, 0, 0.16 * f + 0.06))
        if stage == "growing":
            mb.ellipsoid(c, (0.035, 0.035, 0.05), M["fruit_bumpy"], lin("#c8456a"))
        else:
            r = spec["fruit_r"]
            col = fruit_col(spec, stage, rng)
            mb.ellipsoid(c + V((0, 0, r * 0.6)), (r * 0.78, r * 0.78, r * 1.15), M["fruit_bumpy"], col)
            # leafy crown on top
            for k in range(14):
                a = k * 2.39996
                d = V((math.cos(a), math.sin(a), 2.2)).normalized()
                C.add_leaf(mb, c + V((0, 0, r * 1.7)), d, 0.11, 0.012, L, C.jitter_col(rng), "lance", fold=0.4,
                           droop=0.15, nu=1, nv=4)
    if kind == "agave" and stage in ("fruiting", "ripe"):
        # the quiote (flower stalk) starting — the cue the heart is ready
        h = 0.18 if stage == "fruiting" else 0.42
        mb.tube([pos, pos + V((0, 0, h * 0.6)), pos + V((0, 0, h))], [0.05, 0.04, 0.012], M["stem"], (0.7, 0.85, 0.6),
                sides=8)
        for k in range(8):
            z = h * (0.4 + 0.6 * k / 8)
            a = k * 2.4
            C.add_leaf(mb, pos + V((0, 0, z)), V((math.cos(a), math.sin(a), 1.5)), 0.05, 0.012, L, (1.1, 1.05, 0.9),
                       "lance", fold=0.3, droop=0.0, nu=1, nv=3)


def gen_cane(mb, M, spec, stage, pos, rng):
    """Sugarcane clump: jointed canes with long arching strap leaves."""
    f = SIZE[stage]
    pos = V(pos)
    L = _leafmat(spec)
    n = 2 if stage == "sprout" else int(3 + 4 * f)
    H = spec.get("h", 2.0) * f
    ripe = stage == "ripe"
    cane_col = lin("#b8a04a") if ripe else lin("#7f9a45")
    for k in range(n):
        a = k * 2.39996
        lean = V((math.cos(a) * 0.12, math.sin(a) * 0.12, 1.0)).normalized()
        b = pos + V((math.cos(a) * 0.05, math.sin(a) * 0.05, 0))
        h = H * (0.75 + 0.35 * rng.random())
        segs = max(2, int(h / 0.16))
        prev = b
        for s in range(segs):
            p = b + lean * h * (s + 1) / segs
            shade = 1.0 if s % 2 == 0 else 0.88
            mb.tube([prev, p], [0.017 * f + 0.004, 0.017 * f + 0.004], M["stem"],
                    tuple(v * shade for v in cane_col), sides=7)
            mb.ellipsoid(p, (0.02 * f + 0.005, 0.02 * f + 0.005, 0.006), M["stem"], (0.55, 0.5, 0.3), segs=7, rings=3)
            prev = p
        top = prev
        nl = 4 if stage == "sprout" else 7
        for j in range(nl):
            t = 0.5 + 0.5 * j / nl
            lb = b + lean * h * t
            d = V((math.cos(a + j * 2.1), math.sin(a + j * 2.1), 0.9 - 0.4 * (j / nl)))
            dry = ripe and j < 2
            C.add_leaf(mb, lb, d, (0.4 * f + 0.08), 0.024 * f + 0.008, M["dry"] if dry else L, C.jitter_col(rng),
                       "strap", fold=0.3, droop=0.9, nu=2, nv=9)
        if ripe and k % 2 == 0:
            # feathery tassel (the arrow)
            mb.tube([top, top + V((0, 0, 0.3))], [0.005, 0.003], M["stem"], (0.8, 0.8, 0.7), sides=4)
            for j in range(26):
                t = j / 26
                pp = top + V((0, 0, 0.12 + 0.22 * t))
                d = V((math.cos(j * 2.4) * 0.35, math.sin(j * 2.4) * 0.35, 1.0))
                mb.ellipsoid(pp + d * 0.03, (0.006, 0.006, 0.05 * (1 - t * 0.5)), M["fruit_matte"],
                             C.jitter_col(rng, 1.0, 0.08, 0.02) if False else lin("#d9cfc4"),
                             rot=_basis(d.cross(UPV) if d.cross(UPV).length > 0.01 else V((1, 0, 0)), d), segs=5,
                             rings=4)


def _trellis(mb, M, rng, width, height, y=0.3):
    for sx in (-1, 1):
        mb.box((sx * width / 2, y, height / 2), (0.04, 0.04, height), M["wood"], C.jitter_col(rng, 1, 0.1, 0.02))
    mb.box((0, y, height), (width + 0.06, 0.04, 0.04), M["wood"], C.jitter_col(rng, 1, 0.1, 0.02))
    for k in range(4):
        z = 0.25 + (height - 0.3) * k / 3
        mb.tube([V((-width / 2, y, z)), V((width / 2, y, z))], [0.003, 0.003], M["wire"], sides=4, cap=False)


def gen_vine(mb, M, spec, stage, pos, rng, trellis=None):
    """Passion fruit / grape / honeysuckle on wires; trellis is drawn once per bed."""
    f = SIZE[stage]
    pos = V(pos)
    L = _leafmat(spec)
    width, height, ty = trellis or (1.8, 1.7, 0.3)
    reach_h = height * min(1.0, f * 1.05)
    leaf_pts = []
    vine_mat = M["stem"] if spec.get("green_vine") else M["bark"]
    r_main = 0.012 * f + 0.004
    first = 0.3 + 0.25
    trunk_top = V((pos.x, ty - 0.03, min(first, 0.3 + reach_h)))
    mb.tube([pos, pos.lerp(trunk_top, 0.5) + V((0.02, 0, 0)), trunk_top], [r_main, r_main * 0.9, r_main * 0.8], vine_mat,
            (0.9, 0.9, 0.8), sides=5)
    leaf_pts += [pos.lerp(trunk_top, t) for t in (0.4, 0.7, 1.0)]
    wires = [0.25 + (height - 0.3) * k / 3 for k in range(4)]
    for wz in wires[1:]:
        if wz > 0.3 + reach_h:
            break
        for sgn in (-1, 1):
            span = width * 0.42 * min(1.0, f * 1.1) * (0.7 + 0.3 * rng.random())
            run = [V((pos.x + sgn * span * u, ty - 0.03, wz + math.sin(u * 7 + sgn) * 0.025)) for u in
                   (0.0, 0.2, 0.4, 0.6, 0.8, 1.0)]
            run[0] = trunk_top if wz == wires[1] else V((pos.x, ty - 0.03, wz))
            mb.tube(run, [r_main * 0.7] * len(run), vine_mat, (0.9, 0.9, 0.8), sides=4)
            leaf_pts += run[1:]
            leaf_pts += [V((p.x + (rng.random() - 0.5) * 0.1, p.y, p.z + 0.06 + rng.random() * 0.1)) for p in run[1:]]
        if wz != wires[-1]:
            mb.tube([V((pos.x, ty - 0.03, wz - 0.05)), V((pos.x, ty - 0.03, wz + 0.4))], [r_main * 0.7] * 2, vine_mat,
                    (0.9, 0.9, 0.8), sides=4)
    if stage == "sprout":
        leaf_pts = [pos + V((0, 0, 0.05 + 0.04 * k)) for k in range(4)]
    ll = spec.get("leaf_len", 0.12) * (0.6 + 0.4 * f)
    dens = spec.get("leaf_per", 3)
    for p in leaf_pts:
        for _ in range(dens):
            d = V(((rng.random() - 0.5) * 1.6, -0.6 - rng.random() * 0.5, (rng.random() - 0.2)))
            pp = p + V(((rng.random() - 0.5) * 0.08, -0.02, (rng.random() - 0.5) * 0.06))
            if spec.get("lobed"):
                C.add_palmate(mb, pp, d, ll * (0.8 + rng.random() * 0.4), L, C.jitter_col(rng), lobes=spec["lobed"],
                              lobe_depth=spec.get("lobe_depth", 0.4), cup=0.08, droop=0.2)
            else:
                C.add_leaf(mb, pp, d, ll, ll * 0.45, L, C.jitter_col(rng), spec.get("leaf_shape", "ovate"), droop=0.25,
                           nu=2, nv=5)
    front = [p for p in leaf_pts if p.z > 0.4]
    if not front:
        return
    if stage == "growing" or (stage == "ripe" and spec.get("harvest") == "flower"):
        k = spec.get("flowers", 10) * (2 if stage == "ripe" else 1)
        for _ in range(k):
            p = front[int(rng.random() * len(front))] + V((0, -0.06, 0))
            if spec.get("flower_kind") == "passion":
                add_flower(mb, M, p, "#f4f0ff", rng, r=0.045, petals=10, face=V((0, -1, 0.4)), center="#6b3a8a")
            elif spec.get("flower_kind") == "tube":
                for j in range(6):
                    a = j * 1.05
                    tip = p + V((math.cos(a) * 0.06, -0.03, math.sin(a) * 0.04 + 0.04))
                    col = lin("#fbf6e4") if j % 2 else lin(spec.get("blossom", "#f5e6a8"))
                    mb.tube([p, p.lerp(tip, 0.7), tip], [0.003, 0.006, 0.009], M["flower"], col, sides=5)
            else:
                add_flower(mb, M, p, spec.get("blossom", "#e8f0c8"), rng, r=0.012)
    if stage == "fruiting" and spec.get("harvest") == "flower":
        for _ in range(spec.get("flowers", 10)):
            p = front[int(rng.random() * len(front))] + V((0, -0.05, 0))
            mb.ellipsoid(p, (0.008, 0.008, 0.02), M["flower"], lin("#c9d79a"))
    if stage in ("fruiting", "ripe") and spec.get("harvest") != "flower":
        for _ in range(spec.get("fruits", 10)):
            p = front[int(rng.random() * len(front))] + V((0, -0.1, -0.05))
            if spec.get("fruit_cluster"):
                add_cluster(mb, M, spec, stage, p, rng, n=spec["fruit_cluster"], spread=spec.get("cluster_spread", 0.035))
            else:
                add_fruit(mb, M, spec, stage, p, rng)


def gen_shrub(mb, M, spec, stage, pos, rng):
    """Multi-stem bush (blueberry, serviceberry, elder, rose)."""
    f = SIZE[stage]
    pos = V(pos)
    L = _leafmat(spec)
    H = spec.get("h", 1.0) * f
    W = spec.get("w", 0.45) * f
    stems = 2 if stage == "sprout" else spec.get("stems", 6)
    tips = []
    for k in range(stems):
        a = k * 2.39996 + rng.random() * 0.4
        out = V((math.cos(a), math.sin(a), 0))
        h = H * (0.7 + 0.35 * rng.random())
        p1 = pos + out * W * 0.25 + V((0, 0, h * 0.5))
        p2 = pos + out * W * (0.5 + 0.3 * rng.random()) + V((0, 0, h * 0.85))
        mb.tube([pos, p1, p2], [0.009 * f + 0.003, 0.005 * f + 0.002, 0.002], M["bark"] if not spec.get("green_stem") else M["stem"],
                (1, 1, 1), sides=5)
        tips.append((p1, p2))
    ll = spec.get("leaf_len", 0.06) * (0.6 + 0.4 * f)
    lw = spec.get("leaf_w", 0.028) * (0.6 + 0.4 * f)
    nl = int(spec.get("leaves", 220) * (f ** 1.2)) + 6
    cc = pos + V((0, 0, H * 0.62))
    for _ in range(nl):
        d = _ball(rng, 0.35)
        p = cc + V((d.x * W * 1.05, d.y * W * 1.05, d.z * H * 0.5))
        ld = (d + V((rng.random() - 0.5, rng.random() - 0.5, 0.4))).normalized()
        if spec.get("compound"):
            # pinnate: a few leaflets along a midrib
            for j in range(spec["compound"]):
                off = ld * ll * 0.5 * j
                for sgn in (-1, 1):
                    side = ld.cross(UPV).normalized() * sgn
                    C.add_leaf(mb, p + off, (side + ld * 0.6).normalized(), ll * 0.7, lw * 0.8, L, C.jitter_col(rng),
                               spec.get("leaf_shape", "ovate"), droop=0.2, nu=1, nv=4)
        else:
            C.add_leaf(mb, p, ld, ll, lw, L, C.jitter_col(rng), spec.get("leaf_shape", "elliptic"), droop=0.25, nu=2, nv=4)
    harvest_flower = spec.get("harvest") == "flower"
    if stage == "growing" or (stage == "ripe" and harvest_flower) or (stage == "fruiting" and harvest_flower):
        n = spec.get("flowers", 18)
        for _ in range(n if stage != "fruiting" else n // 2):
            d = _rand_dir(rng, 0.5)
            p = cc + V((d.x * W, min(d.y, 0.2) * W, d.z * H * 0.45 + H * 0.05))
            if spec.get("umbel"):
                col = spec.get("blossom", "#f5f0dc") if stage != "fruiting" else "#cfd8a8"
                for j in range(22):
                    a = j * 2.39996
                    rr = 0.06 * math.sqrt((j + 0.5) / 22)
                    mb.ellipsoid(p + V((math.cos(a) * rr, math.sin(a) * rr, 0.01 - rr * 0.2)), (0.008, 0.008, 0.006),
                                 M["flower"], lin(col), segs=5, rings=3)
            else:
                add_flower(mb, M, p, spec.get("blossom", "#ffffff"), rng, r=spec.get("blossom_r", 0.015))
    if stage in ("fruiting", "ripe") and not harvest_flower:
        for _ in range(spec.get("fruits", 14)):
            d = _rand_dir(rng, 0.1)
            if d.y > 0.3:
                d.y = -d.y
            o = spec.get("fruit_out", 0.95)
            p = cc + V((d.x * W * o, d.y * W * o, d.z * H * (0.4 if o < 1 else 0.5 * o)))
            if spec.get("umbel"):
                add_cluster(mb, M, spec, stage, p, rng, n=18, spread=0.05, cone=False)
            elif spec.get("fruit_cluster"):
                add_cluster(mb, M, spec, stage, p, rng, n=spec["fruit_cluster"], spread=spec.get("cluster_spread", 0.025))
            else:
                add_fruit(mb, M, spec, stage, p, rng)


def gen_bramble(mb, M, spec, stage, pos, rng):
    """Blackberry / black raspberry: arching canes with trifoliate leaves."""
    f = SIZE[stage]
    pos = V(pos)
    L = _leafmat(spec)
    n = 2 if stage == "sprout" else int(4 + 5 * f)
    cane_mat = M["petiole_red"] if spec.get("red_cane") else M["stem"]
    leaf_pts = []
    for k in range(n):
        a = k * 2.39996 + rng.random() * 0.3
        out = V((math.cos(a), math.sin(a), 0))
        H = spec.get("h", 1.1) * f * (0.8 + 0.4 * rng.random())
        reach = 0.55 * f
        pts = []
        for s in range(8):
            t = s / 7
            z = H * math.sin(min(t * 1.6, math.pi * 0.95))  # rise then arch down
            pts.append(pos + out * reach * t + V((0, 0, max(z, 0.04))))
        mb.tube(pts, [0.008 * f + 0.002] * len(pts), cane_mat, (0.75, 0.6, 0.65), sides=5)
        leaf_pts += pts[2:] + [pts[i].lerp(pts[i + 1], 0.5) for i in range(1, len(pts) - 1)]
    ll = 0.08 * (0.6 + 0.4 * f)
    for p in leaf_pts:
        d = _rand_dir(rng, 0.4)
        base = p + d * 0.03
        for j, ang in enumerate((-0.9, 0.0, 0.9)):
            dd = (Matrix.Rotation(ang, 3, "Z") @ d).normalized()
            C.add_leaf(mb, base, dd, ll * (1.15 if j == 1 else 0.9), ll * 0.5, L, C.jitter_col(rng), "ovate",
                       droop=0.2, nu=2, nv=4)
    if stage == "growing":
        for _ in range(14):
            p = leaf_pts[int(rng.random() * len(leaf_pts))]
            add_flower(mb, M, p + V((0, -0.04, 0.02)), spec.get("blossom", "#f8f0f0"), rng, r=0.016)
    if stage in ("fruiting", "ripe"):
        for _ in range(spec.get("fruits", 20)):
            p = leaf_pts[int(rng.random() * len(leaf_pts))] + V(((rng.random() - 0.5) * 0.06, -0.05, -0.02))
            s = dict(spec)
            if stage == "fruiting" and rng.random() < 0.5:
                s["unripe_col"] = "#b5323a"      # blackberries go red before black
            add_fruit(mb, M, s, stage, p, rng)


def gen_herb(mb, M, spec, stage, pos, rng):
    """Low plants: strawberry, rhubarb, dandelion, violet."""
    f = SIZE[stage]
    pos = V(pos)
    L = _leafmat(spec)
    kind = spec.get("herb")
    nl = max(3, int(spec.get("leaves", 10) * (0.4 + 0.6 * f)))
    ll = spec.get("leaf_len", 0.1) * (0.4 + 0.6 * f)
    for k in range(nl):
        a = k * 2.39996 + rng.random() * 0.3
        rise = spec.get("rise", 0.6) * (1.2 - 0.6 * k / nl)
        d = V((math.cos(a), math.sin(a), rise)).normalized()
        plen = spec.get("petiole", 0.1) * (0.4 + 0.6 * f) * (0.8 + 0.4 * rng.random())
        tip = pos + d * plen
        pm = M["petiole_red"] if kind == "rhubarb" else M["stem"]
        pr = (0.018 if kind == "rhubarb" else 0.003) * (0.4 + 0.6 * f)
        if plen > 0.02:
            mb.tube([pos, pos + d * plen * 0.5 + V((0, 0, plen * 0.15)), tip], [pr, pr * 0.9, pr * 0.7], pm,
                    C.jitter_col(rng, 1, 0.1, 0.02), sides=6)
        ld = (d + V((0, 0, -0.35))).normalized()
        if kind == "strawberry":
            for ang in (-0.8, 0.0, 0.8):
                C.add_leaf(mb, tip, (Matrix.Rotation(ang, 3, "Z") @ ld), ll, ll * 0.6, L, C.jitter_col(rng), "ovate",
                           droop=0.15, fold=0.3, nu=2, nv=4, serr=0.2, rng=rng)
        elif kind in ("rhubarb", "violet"):
            C.add_palmate(mb, tip, ld, ll * (0.85 + 0.3 * rng.random()), L, C.jitter_col(rng),
                          lobes=spec.get("lobed", 1), lobe_depth=spec.get("lobe_depth", 0.1), cup=0.12,
                          droop=0.2, sinus=0.45)
        else:   # dandelion: toothed rosette lying flat
            C.add_leaf(mb, pos + V((0, 0, 0.01)), V((d.x, d.y, 0.12)), ll, ll * 0.16, L, C.jitter_col(rng), "lance",
                       droop=0.05, fold=0.15, nu=2, nv=7, serr=1.1, rng=rng)
    harvest_flower = spec.get("harvest") == "flower"
    if stage == "growing" or (harvest_flower and stage in ("fruiting", "ripe")):
        n = spec.get("flowers", 3) * (2 if stage == "ripe" else 1)
        for j in range(n):
            a = j * 2.39996 + 0.7
            h = spec.get("flower_h", 0.12) * (0.8 + 0.4 * rng.random())
            top = pos + V((math.cos(a) * 0.05, math.sin(a) * 0.05 - 0.02, h))
            mb.tube([pos, top], [0.0025, 0.002], M["stem"], (0.9, 0.95, 0.8), sides=4)
            if stage == "fruiting" and harvest_flower:
                mb.ellipsoid(top, (0.009, 0.009, 0.016), M["flower"], lin("#7f9a45"))
            elif kind == "dandelion":
                for q in range(18):
                    aa = q * 2.39996
                    rr = 0.04 * math.sqrt((q + 0.5) / 18)
                    mb.ellipsoid(top + V((math.cos(aa) * rr, math.sin(aa) * rr, 0.004)), (0.013, 0.006, 0.004),
                                 M["flower"], lin(spec["blossom"]), rot=Matrix.Rotation(aa, 3, "Z"), segs=5, rings=3)
            else:
                add_flower(mb, M, top, spec.get("blossom", "#ffffff"), rng, r=spec.get("blossom_r", 0.02),
                           face=V((0, -0.5, 1)), center=spec.get("center", "#f0c93a"))
    if kind == "strawberry" and stage in ("fruiting", "ripe"):
        for j in range(spec.get("fruits", 5)):
            a = j * 2.39996 + 0.3
            if math.sin(a) > 0.5:
                a += math.pi
            p = pos + V((math.cos(a) * 0.11, math.sin(a) * 0.11, 0.05))
            mb.tube([pos + V((0, 0, 0.06)), p + V((0, 0, 0.03)), p], [0.002] * 3, M["stem"], (0.9, 0.9, 0.8), sides=4)
            c = fruit_col(spec, stage, rng)
            mb.ellipsoid(p - V((0, 0, 0.018)), (0.016, 0.016, 0.022), M["fruit_bumpy"], c, taper=-0.35)
            for q in range(5):
                C.add_leaf(mb, p, V((math.cos(q * 1.26), math.sin(q * 1.26), 0.3)), 0.014, 0.006, L, (1, 1, 1), "lance",
                           droop=0.0, nu=1, nv=2)
    if kind == "rhubarb" and stage in ("fruiting", "ripe"):
        pass   # the thick red stalks are the crop — already drawn


def gen_hop(mb, M, stage, pos, twine_top, rng, leaf_mat, cone_mat):
    """A hop bine twining clockwise up its twine; leaves in opposite pairs."""
    pos = V(pos)
    twine_top = V(twine_top)
    frac = {"seedling": 0.0, "climbing": 0.42, "flowering": 0.9, "mature": 0.97}[stage]
    if stage == "seedling":
        for k in range(3):
            a = k * 2.1 + 0.4
            h = 0.06 + 0.06 * k
            mb.tube([pos, pos + V((0, 0, h))], [0.004, 0.003], M["stem"], (1, 1, 1), sides=4)
            for sgn in (-1, 1):
                d = V((math.cos(a) * sgn, math.sin(a) * sgn, 0.5))
                C.add_palmate(mb, pos + V((0, 0, h)), d, 0.045 + 0.01 * k, leaf_mat, C.jitter_col(rng), lobes=3,
                              lobe_depth=0.3, cup=0.1, droop=0.15, sinus=0.4)
        return
    axis = twine_top - pos
    top = pos + axis * frac
    n = int(60 * frac) + 8
    pts = []
    for i in range(n + 1):
        t = i / n
        p = pos.lerp(top, t)
        a = -t * frac * 34.0      # clockwise twining
        pts.append(p + V((math.cos(a) * 0.022, math.sin(a) * 0.022, 0)))
    # a second, younger bine on the same twine
    mb.tube(pts, [0.007] + [0.005] * (len(pts) - 2) + [0.002], M["stem"], (0.8, 0.85, 0.7), sides=5)
    nodes = int(13 * frac) + 3
    for k in range(nodes):
        t = (k + 0.6) / (nodes + 0.4)
        p = pos.lerp(top, t)
        a = k * 1.7
        size = 0.12 * (1.0 - 0.45 * t) + 0.03
        if t > 0.9:
            size *= 0.6
        for sgn in (-1, 1):
            d = V((math.cos(a) * sgn, math.sin(a) * sgn - 0.35, 0.15))
            C.add_palmate(mb, p, d, size * (0.8 + 0.4 * rng.random()), leaf_mat, C.jitter_col(rng, 1.0, 0.12),
                          lobes=3 if size > 0.08 else 1, lobe_depth=0.58, cup=0.06, droop=0.3, sinus=0.45,
                          teeth_amt=0.06, rng=rng)
        # side arms (laterals) in the upper half carry the flowers / cones
        if stage in ("flowering", "mature") and t > 0.4:
            for sgn in (-1, 1):
                d = V((math.cos(a + 0.8) * sgn, math.sin(a + 0.8) * sgn - 0.4, -0.2)).normalized()
                arm_end = p + d * 0.16
                mb.tube([p, arm_end], [0.003, 0.002], M["stem"], (0.8, 0.85, 0.7), sides=4, cap=False)
                C.add_palmate(mb, p + d * 0.08, d, 0.06, leaf_mat, C.jitter_col(rng), lobes=3, lobe_depth=0.4,
                              cup=0.05, droop=0.3, sinus=0.4)
                for c in range(3):
                    cp = p.lerp(arm_end, 0.4 + c * 0.25) - V((0, 0, 0.02 + 0.01 * c))
                    if stage == "flowering":
                        # spiky burrs: little pale tufts
                        for q in range(5):
                            dd = V((math.cos(q * 1.26), math.sin(q * 1.26), (q % 2) * 0.6 - 0.3))
                            mb.tube([cp, cp + dd * 0.012], [0.002, 0.0006], M["flower"], C.srgb("#e8edc4"), sides=3,
                                    cap=False)
                    else:
                        _hop_cone(mb, cp, cone_mat, rng)


def _hop_cone(mb, p, mat, rng):
    """A papery hop cone: overlapping bracts in a pointed oval."""
    col = C.jitter_col(rng, 1.0, 0.08, 0.04)
    h = 0.045
    rings = 5
    for r in range(rings):
        t = r / (rings - 1)
        z = -t * h
        rad = 0.016 * math.sin(math.pi * (0.25 + 0.7 * t)) + 0.004
        for k in range(5):
            a = k * 1.2566 + r * 0.63
            d = V((math.cos(a), math.sin(a), 0))
            mb.ellipsoid(p + V((0, 0, z)) + d * rad * 0.55, (rad * 0.7, rad * 0.5, h * 0.18), mat, col,
                         rot=_basis(d.cross(UPV), (d * 0.6 + V((0, 0, -0.8))).normalized()), segs=6, rings=3)


GENERATORS = {
    "tree": gen_tree, "conifer": gen_conifer, "banana": gen_banana, "papaya": gen_papaya,
    "rosette": gen_rosette, "cane": gen_cane, "vine": gen_vine, "shrub": gen_shrub,
    "bramble": gen_bramble, "herb": gen_herb,
}

# ── species ──────────────────────────────────────────────────────────────────
# n = plants per greenhouse bed. Colours are sRGB. fruit_col follows FruitDB.
SPECIES = {
    # tropicals (FruitDB "greenhouse")
    "sugarcane": dict(gen="cane", n=3, h=1.7, leaf_col="#5b8a32"),
    "agave": dict(gen="rosette", rosette="agave", n=2, leaves=22, leaf_len=0.55, leaf_w=0.07, thick=True, droop=0.05,
                  leaf_col="#7fa3a0", leaf_rough=0.7, gloss=0.3),
    "banana": dict(gen="banana", n=1, h=1.3, leaf_col="#4f8a2c", fruit_col="#f2d23c", unripe_col="#7fa03a"),
    "pineapple": dict(gen="rosette", rosette="pineapple", n=3, leaves=30, leaf_len=0.5, leaf_w=0.03, droop=0.45,
                      leaf_col="#5f7f48", fruit_col="#e0a23a", unripe_col="#6f8a3c", fruit_r=0.085),
    "mango": dict(gen="tree", n=2, h=1.9, crown=0.6, leaf_shape="lance", leaf_len=0.2, leaf_w=0.045, leaves=180,
                  leaf_col="#2f5f24", gloss=0.7, fruit_shape="mango", fruit_r=0.055, fruit_col="#f29a2e",
                  unripe_col="#6f9a3a", fruits=10, blossom="#f6e8b8", blossoms=30),
    "papaya": dict(gen="papaya", n=1, h=1.8, leaf_col="#4c8a34", fruit_col="#f08a3c", unripe_col="#5f8f3a", fruit_r=0.07,
                   fruits=10),
    "passion_fruit": dict(gen="vine", n=2, lobed=3, lobe_depth=0.55, leaf_len=0.13, leaf_col="#3f7a2c", green_vine=True,
                          flower_kind="passion", fruit_shape="oval", fruit_r=0.035, fruit_col="#6a2a5a",
                          unripe_col="#7aa03c", fruits=12),
    "guava": dict(gen="tree", n=2, h=1.7, crown=0.6, leaf_shape="elliptic", leaf_len=0.12, leaf_w=0.055, leaves=200,
                  leaf_col="#4f7f34", fruit_shape="round", fruit_r=0.04, fruit_col="#c9d96a", unripe_col="#6f9a3a",
                  fruits=14, blossom="#fbf8ee", blossoms=26),
    "fig": dict(gen="tree", n=2, h=1.7, crown=0.65, lobed=5, lobe_depth=0.55, leaf_len=0.2, leaves=90,
                leaf_col="#4a7f2c", fruit_shape="fig", fruit_r=0.032, fruit_col="#5e3550", unripe_col="#7f9a48",
                fruits=16, branches=4),
    "orange": dict(gen="tree", n=2, h=1.7, crown=0.62, leaf_shape="ovate", leaf_len=0.085, leaf_w=0.038, leaves=380,
                   leaf_col="#2a5a22", gloss=0.8, fruit_shape="round", fruit_r=0.04, fruit_col="#f58a1a",
                   unripe_col="#4f7f2c", fruits=16, blossom="#ffffff", blossoms=34),
    "lemon": dict(gen="tree", n=2, h=1.7, crown=0.6, leaf_shape="ovate", leaf_len=0.085, leaf_w=0.038, leaves=360,
                  leaf_col="#33622a", gloss=0.8, fruit_shape="lemon", fruit_r=0.036, fruit_col="#f6e04a",
                  unripe_col="#5f8a34", fruits=16, blossom="#fff4f8", blossoms=34),
    "apricot": dict(gen="tree", n=2, h=1.8, crown=0.62, leaf_shape="round", leaf_len=0.08, leaf_w=0.06, leaves=240,
                    leaf_col="#4a8030", fruit_shape="round", fruit_r=0.028, fruit_col="#f6a23e", unripe_col="#8aa848",
                    fruits=22, blossom="#fbe6ea", blossoms=50),
    "peach": dict(gen="tree", n=2, h=1.8, crown=0.62, leaf_shape="lance", leaf_len=0.13, leaf_w=0.028, leaves=260,
                  leaf_col="#4a7f2c", fruit_shape="round", fruit_r=0.036, fruit_col="#f59a5a", unripe_col="#9aae5a",
                  fruit_mat="fruit_matte", fruits=16, blossom="#f7b6c8", blossoms=50),
    # wild fruit (FruitDB "forest")
    "strawberry": dict(gen="herb", herb="strawberry", n=6, leaves=11, leaf_len=0.065, petiole=0.13, rise=0.9,
                       leaf_col="#3f7a2c", fruit_col="#d8202c", unripe_col="#c8d6a0", flowers=3, flower_h=0.09,
                       blossom="#ffffff", fruits=5),
    "serviceberry": dict(gen="shrub", n=2, h=1.3, w=0.5, leaf_shape="round", leaf_len=0.05, leaf_w=0.035,
                         leaf_col="#4f7f34", fruit_col="#5a2a5a", unripe_col="#c0473a", fruit_shape="berry",
                         fruit_r=0.011, fruit_cluster=6, fruits=16, blossom="#ffffff", flowers=24),
    "mulberry": dict(gen="tree", n=2, h=1.8, crown=0.62, lobed=3, lobe_depth=0.25, leaf_len=0.11, leaves=200,
                     leaf_col="#4a8030", fruit_shape="oval", fruit_r=0.019, fruit_col="#4a1238", unripe_col="#e8e2c0",
                     fruit_mat="fruit_bumpy", fruits=60),
    "rhubarb": dict(gen="herb", herb="rhubarb", n=2, leaves=9, leaf_len=0.34, petiole=0.28, rise=1.0, lobed=5,
                    lobe_depth=0.12, leaf_col="#4f7a2c"),
    "elderflower": dict(gen="shrub", n=2, h=1.4, w=0.55, compound=3, leaf_shape="lance", leaf_len=0.08, leaf_w=0.025,
                        leaves=90, leaf_col="#3f6f2c", umbel=True, harvest="flower", blossom="#f8f3dc", flowers=14),
    "dandelion": dict(gen="herb", herb="dandelion", n=8, leaves=10, leaf_len=0.15, petiole=0.0, harvest="flower",
                      leaf_col="#4f8a34", blossom="#f8c81a", flowers=4, flower_h=0.15),
    "spruce_tip": dict(gen="conifer", n=1, h=1.8, leaf_col="#2f4f2a", leaf_rough=0.7, gloss=0.3),
    "honeysuckle": dict(gen="vine", n=2, leaf_shape="ovate", leaf_len=0.085, leaf_per=7, leaf_col="#3f6f34",
                        flower_kind="tube", harvest="flower", blossom="#f7e6a6", flowers=26),
    "violet": dict(gen="herb", herb="violet", n=9, leaves=8, leaf_len=0.08, petiole=0.07, rise=0.8, lobed=1,
                   lobe_depth=0.0, leaf_col="#3f7a34", harvest="flower", blossom="#7a4ac8", blossom_r=0.024,
                   center="#f4f0e0", flowers=5, flower_h=0.1),
    "cherry": dict(gen="tree", n=2, h=1.9, crown=0.62, leaf_shape="ovate", leaf_len=0.1, leaf_w=0.042, leaves=240,
                   leaf_col="#3f7a2c", fruit_shape="round", fruit_r=0.021, fruit_col="#b8121f", unripe_col="#b6c464",
                   fruit_cluster=2, cluster_spread=0.02, fruits=38, blossom="#fff2f4", blossoms=60),
    "blackberry": dict(gen="bramble", n=2, h=1.0, leaf_col="#36662a", fruit_shape="drupelet", fruit_r=0.014,
                       fruit_col="#1c0f22", unripe_col="#9ab04a", blossom="#f8eef0", fruits=26),
    "black_raspberry": dict(gen="bramble", n=2, h=1.0, red_cane=True, leaf_col="#3f6f34", fruit_shape="drupelet",
                            fruit_r=0.011, fruit_col="#2e0f2e", unripe_col="#c0303a", blossom="#ffffff", fruits=28),
    "plum": dict(gen="tree", n=2, h=1.8, crown=0.62, leaf_shape="ovate", leaf_len=0.08, leaf_w=0.04, leaves=260,
                 leaf_col="#3f6f2c", fruit_shape="oval", fruit_r=0.028, fruit_col="#6a2a5e", unripe_col="#9ab04a",
                 fruit_mat="fruit_matte", fruits=22, blossom="#ffffff", blossoms=60),
    "blueberry": dict(gen="shrub", n=3, h=0.95, w=0.4, leaf_shape="elliptic", leaf_len=0.045, leaf_w=0.02,
                      leaves=260, leaf_col="#4a7a3a", fruit_col="#4a5aa8", unripe_col="#b6c48a", fruit_shape="berry",
                      fruit_r=0.009, fruit_cluster=7, fruit_mat="fruit_matte", fruits=16, blossom="#f8f0e8",
                      blossom_r=0.008, flowers=30),
    "apple": dict(gen="tree", n=2, h=1.9, crown=0.65, leaf_shape="ovate", leaf_len=0.09, leaf_w=0.045, leaves=260,
                  leaf_col="#3f7a2c", fruit_shape="round", fruit_r=0.04, fruit_col="#cf2a1e", unripe_col="#9ab84a",
                  fruits=14, blossom="#fde8ee", blossoms=50),
    "pear": dict(gen="tree", n=2, h=2.0, crown=0.55, leaf_shape="round", leaf_len=0.08, leaf_w=0.05, leaves=240,
                 leaf_col="#2f6a28", gloss=0.7, fruit_shape="pear", fruit_r=0.038, fruit_col="#d6cf4a",
                 unripe_col="#8ab04a", fruits=12, blossom="#ffffff", blossoms=50),
    "wild_grape": dict(gen="vine", n=2, lobed=5, lobe_depth=0.25, leaf_len=0.13, leaf_col="#4a7f2c",
                       fruit_col="#4a1e56", unripe_col="#8ab04a", fruit_shape="berry", fruit_r=0.012, fruit_cluster=16,
                       fruit_mat="fruit_matte", fruits=20, cluster_spread=0.04, blossom="#d8e0a0"),
    "elderberry": dict(gen="shrub", n=2, h=1.4, w=0.55, compound=3, leaf_shape="lance", leaf_len=0.08, leaf_w=0.025,
                       leaves=90, leaf_col="#3f6f2c", umbel=True, fruit_col="#2c1238", unripe_col="#8ab04a",
                       fruit_r=0.009, blossom="#f8f3dc", flowers=14, fruits=16),
    "pawpaw": dict(gen="tree", n=2, h=1.9, crown=0.55, leaf_shape="obovate", leaf_len=0.22, leaf_w=0.07, leaves=110,
                   leaf_col="#3f7a2c", fruit_shape="mango", fruit_r=0.045, fruit_col="#a8b84a", unripe_col="#5f8a34",
                   fruit_cluster=0, fruits=10, blossom="#6a1a2a", blossoms=20),
    "crabapple": dict(gen="tree", n=2, h=1.8, crown=0.62, leaf_shape="ovate", leaf_len=0.07, leaf_w=0.035, leaves=260,
                      leaf_col="#3f6a2c", fruit_shape="round", fruit_r=0.016, fruit_col="#e0502a",
                      unripe_col="#9ab04a", fruits=40, blossom="#f6a8c0", blossoms=70),
    "persimmon": dict(gen="tree", n=2, h=1.9, crown=0.6, leaf_shape="ovate", leaf_len=0.12, leaf_w=0.06, leaves=170,
                      leaf_col="#2f6a28", gloss=0.8, fruit_shape="round", fruit_r=0.038, fruit_col="#f2801e",
                      unripe_col="#8aa846", fruits=14, blossom="#f2ecc8", blossoms=20),
    "rose_hip": dict(gen="shrub", n=3, h=1.0, w=0.45, compound=3, leaf_shape="ovate", leaf_len=0.04, leaf_w=0.025,
                     leaves=110, leaf_col="#3f6a2c", fruit_shape="hip", fruit_r=0.014, fruit_col="#d8341a",
                     unripe_col="#8aa846", fruits=22, blossom="#f4a6c0", blossom_r=0.03, flowers=14),
}

# vines share one trellis per bed
TRELLIS = (1.8, 1.6, 0.28)


def bed_positions(n, rng, w=1.9, d=0.86):
    """Planting spots inside a greenhouse bed (bed-centre metres)."""
    if n == 1:
        return [V((0.0, 0.02, 0.0))]
    if n <= 3:
        xs = [(-0.5 + i / (n - 1)) * w * (0.62 if n == 2 else 0.7) for i in range(n)]
        return [V((x + (rng.random() - 0.5) * 0.04, (rng.random() - 0.5) * 0.06, 0)) for x in xs]
    rows = 2 if n < 7 else 3
    per = math.ceil(n / rows)
    pts = []
    for r in range(rows):
        y = (0.5 - (r + 0.5) / rows) * d * 0.8
        for i in range(per):
            if len(pts) >= n:
                break
            x = (-0.5 + (i + 0.5 + (0.25 if r % 2 else 0)) / per) * w * 0.85
            pts.append(V((x + (rng.random() - 0.5) * 0.05, y + (rng.random() - 0.5) * 0.05, 0)))
    return pts


def build_species(key, stage, soil_z, seed=0):
    """All of one species' plants for one greenhouse bed at one stage."""
    spec = SPECIES[key]
    rng = C.rng_for(key, seed)
    M = _m()
    mb = C.MB("Plants_" + key)
    gen = GENERATORS[spec["gen"]]
    pts = bed_positions(spec["n"], rng)
    if spec["gen"] == "vine":
        _trellis(mb, M, rng, TRELLIS[0], TRELLIS[1] + soil_z, TRELLIS[2])
    for i, p in enumerate(pts):
        prng = C.rng_for(key, stage, i, seed)
        base = V((p.x, p.y, soil_z))
        if spec["gen"] == "vine":
            base = V((p.x, TRELLIS[2] - 0.08, soil_z))
            gen(mb, M, spec, stage, base, prng, trellis=(TRELLIS[0], TRELLIS[1] + soil_z, TRELLIS[2]))
        else:
            gen(mb, M, spec, stage, base, prng)
    return mb.build()
