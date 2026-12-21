"""Render the hop nursery art: greenhouse exterior, interior, beds, and every
plant at every growth stage.

Run with Blender (4.2+ / 5.x):
  blender -b --factory-startup -P tools/blender/hop_nursery/build.py -- [targets...] [--only key,key]
or with the `bpy` module from PyPI:
  python tools/blender/hop_nursery/build.py [targets...]

targets: beds plants hops exterior interior (default: all)
Sprites land in assets/hop_nursery/; each target writes <target>.json with the
sprite sizes and anchors (the pixel under the world origin), which
scripts/farming/nursery_art.gd reads.
"""
from __future__ import annotations

import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import common as C  # noqa: E402
import beds as B  # noqa: E402
import plants as P  # noqa: E402

OUT = os.path.abspath(os.path.join(HERE, "..", "..", "..", "assets", "hop_nursery"))
# shadows may fall this far around a bed (bed-centre metres)
SHADOW_RECT = (-2.4, -1.2, 3.4, 3.0)


def _args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    only = None
    targets = []
    i = 0
    while i < len(argv):
        if argv[i] == "--only":
            only = set(argv[i + 1].split(","))
            i += 2
            continue
        targets.append(argv[i])
        i += 1
    return targets or ["beds", "plants", "hops", "exterior", "interior"], only


def _log(*a):
    print("[nursery]", *a, flush=True)


def build_beds(meta):
    for key, fn in (("bed_greenhouse", B.build_gh_bed), ("bed_hop", B.build_hop_bed)):
        C.reset()
        fn()
        B.floor_catcher(*SHADOW_RECT)
        w, h, a = C.frame(shadow_rect=SHADOW_RECT)
        C.render(os.path.join(OUT, "beds", key + ".png"))
        meta.put(key, w, h, a)
        _log(key, w, h)


def build_plants(meta, only=None):
    for key in P.SPECIES:
        if only and key not in only:
            continue
        for stage in P.STAGES:
            t = time.time()
            C.reset()
            B.build_gh_bed(catcher=True)
            B.floor_catcher(*SHADOW_RECT)
            P.build_species(key, stage, B.GH_SOIL)
            w, h, a = C.frame(shadow_rect=SHADOW_RECT)
            C.render(os.path.join(OUT, "plants", "%s_%s.png" % (key, stage)))
            meta.put("%s_%s" % (key, stage), w, h, a)
            _log(key, stage, w, h, "%.1fs" % (time.time() - t))
        meta.save()


def build_hops(meta):
    from mathutils import Vector
    for slot, x in enumerate(B.HOP_SLOTS_X):
        for stage in P.HOP_STAGES:
            C.reset()
            B.build_hop_bed(catcher=True)
            B.floor_catcher(*SHADOW_RECT)
            M = P._m()
            mb = C.MB("Hop")
            leaf = C.mat_leaf("HopLeaf", "#3f7a2c")
            cone = C.mat_basic("HopCone", "#b8d46a", rough=0.6, vcol=True, sheen=0.3)
            tw = B.hop_twine_pts(x)
            P.gen_hop(mb, M, stage, Vector((x, 0, B.HOP_SOIL)), tw[1], C.rng_for("hop", slot, stage), leaf, cone)
            mb.build()
            w, h, a = C.frame(shadow_rect=SHADOW_RECT)
            key = "hop_%d_%s" % (slot, stage)
            C.render(os.path.join(OUT, "hops", key + ".png"))
            meta.put(key, w, h, a)
            _log(key, w, h)


def main():
    targets, only = _args()
    os.makedirs(OUT, exist_ok=True)
    for tgt in targets:
        meta = C.Meta(os.path.join(OUT, tgt + ".json"))
        t = time.time()
        if tgt == "beds":
            build_beds(meta)
        elif tgt == "plants":
            build_plants(meta, only)
        elif tgt == "hops":
            build_hops(meta)
        elif tgt == "exterior":
            import exterior as E
            E.build(meta, OUT)
        elif tgt == "interior":
            import interior as I
            I.build(meta, OUT)
        else:
            _log("unknown target", tgt)
            continue
        meta.save()
        _log("done", tgt, "%.0fs" % (time.time() - t))


if __name__ == "__main__":
    main()
