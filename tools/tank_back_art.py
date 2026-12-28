#!/usr/bin/env python3
"""Back views of the rendered tanks (a tank facing north, for back-to-back rows),
and the end manway on the horizontal lager tanks.

    pip install opencv-python-headless numpy scipy
    python tools/tank_back_art.py [key ...]        # no key = every FV + bright tank

The Blender source for the tanks isn't in this repo, so the back is worked out from
the front render and its zone passes instead of being drawn. The back of a tank is
plain (user: "backs of tanks do not have valves, they are empty of things"): every
fitting, plate and manway is lifted off and the bare shell, cone and weld seams
behind them are filled back in. Only the CIP and blow-off pipes go back on, swapped
left for right (user: "should still [have] the pipes (cip and blow) on the back view"). Shell, legs and floor shadow stay put, so the light
still comes from the same side. Writes <key>_back_{idle,lit,metal,mask,liquid}.png +
a "<key>_back" entry in the meta file (same fields). If the tanks are ever re-rendered,
a real back render can use the same names and the game won't know the difference.

Horizontal tanks (user: "the manway is on the end of the tank, not the middle part"):
the shell manway is lifted off the FRONT render too and the one rendered by
tools/blender/build_end_manway.py goes on the end cap (seen from behind, that end is on the other side). Done once per
tank; the meta flag "end_manway" marks it.
"""
import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import cv2
import numpy as np
from scipy.sparse import csr_matrix
from scipy.sparse.linalg import spsolve

ROOT = Path(__file__).resolve().parent.parent
SETS = [("fermentors", "fermentor_meta.json", "fv"), ("tanks", "tank_meta.json", "bbt")]
MANWAY = ROOT / "tools" / "blender" / "end_manway"
LAYERS = ["idle", "lit", "metal", "mask", "liquid"]
SHADED = ["idle", "lit", "metal"]


def read(p):
    im = cv2.imread(str(p), cv2.IMREAD_UNCHANGED)
    if im.ndim == 2:
        im = cv2.cvtColor(im, cv2.COLOR_GRAY2BGRA)
    if im.shape[2] == 3:
        im = cv2.cvtColor(im, cv2.COLOR_BGR2BGRA)
    return im


def write(p, a):
    cv2.imwrite(str(p), a, [cv2.IMWRITE_PNG_COMPRESSION, 9])


def grow(m, n):
    k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * n + 1, 2 * n + 1))
    return cv2.dilate(m.astype(np.uint8), k) > 0


def moved(m, dx, dy):
    M = np.float32([[1, 0, dx], [0, 1, dy]])
    return cv2.warpAffine(m.astype(np.uint8), M, (m.shape[1], m.shape[0]), flags=cv2.INTER_NEAREST) > 0


def to_lin(x):
    return np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)


def to_srgb(x):
    x = np.clip(x, 0, 1)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * np.maximum(x, 1e-9) ** (1 / 2.4) - 0.055)


def fill_span(out, span, im, ax, R):
    for x, (y0, y1) in span.items():
        out[y0: y1 + 1, x] = True
        if abs(x - ax) <= 0.24 * R:                       # behind the cone's valve it's all tank
            im["mask"][y0: y1 + 1, x, 0] = np.where(im["mask"][y0: y1 + 1, x, :3].max(axis=1) <= 90, 255, im["mask"][y0: y1 + 1, x, 0])
    # not the floor showing between the legs
    return out & ((im["mask"][..., 0] > 40) | (im["idle"][..., 3] > 245) | (im["mask"][..., :3].max(axis=2) > 90))


def body_shape(im, meta, lying=False, bbt=False):
    """The bare vessel (no pipes, no legs) as a filled silhouette, from the zone mask."""
    zone = (im["mask"][..., 1] > 90) | (im["mask"][..., 2] > 90)
    r, ax = meta["rect"], meta["anchor"][0]
    h, w = zone.shape
    out = np.zeros_like(zone)
    x0, x1 = r[0], r[2]
    low = meta["dump"][1]
    if lying:                                             # the rect leaves the end caps out
        half = (meta["cip3d"]["xe"] + meta["cip3d"]["hd"]) * meta["cip3d"]["ex"][0]
        x0, x1, low = ax - half, ax + half, r[3] + 1
    xs = range(max(int(np.ceil(x0)), 0), min(int(x1) + 1, w))
    span = {}
    for x in xs:
        ys = np.flatnonzero(zone[: int(low) + 1, x])
        if len(ys):
            span[x] = [ys[0], ys[-1]]
    if bbt:                                               # a dished bottom: legs stand in front of it
        green = np.flatnonzero(im["mask"][: int(r[3]) + 30, int(ax), 1] > 90)
        R = (x1 - x0) / 2
        for x in span:
            u = min(abs(x - ax) / R, 1.0)
            span[x][1] = int(green[-1] - R + R * np.sqrt(1 - u * u))
    elif not lying:                                       # the cone, straight on down behind its valve
        R = (x1 - x0) / 2
        u, v = zip(*[(abs(x - ax), span[x][1]) for x in span if 0.22 * R < abs(x - ax) < 0.5 * R])
        u, v = np.array(u), np.array(v, float)
        fine = np.ones(len(u), bool)
        for _ in range(10):                               # a sample valve on the cone isn't its edge
            k, tip = np.polyfit(u[fine], v[fine], 1)
            miss = abs(v - (k * u + tip))
            fine = miss <= max(1.5, np.percentile(miss, 55))
        for x in span:
            if abs(x - ax) <= 0.5 * R:
                span[x][1] = int(k * max(abs(x - ax), 0.03 * R) + tip)
    if not lying:                                         # the dome's outline, without arms and lugs on it
        R = (x1 - x0) / 2
        cols = np.array([x for x in span if abs(x - ax) < R - 1])
        arc = np.sqrt(1 - ((cols - ax) / R) ** 2)
        top = np.array([span[x][0] for x in cols], float)
        fine = np.ones(len(cols), bool)
        for _ in range(12):
            k, c = np.polyfit(arc[fine], top[fine], 1)
            miss = top - (k * arc + c)
            fine = abs(miss) < max(1.5, np.percentile(abs(miss), 60))
        for x, t in zip(cols, k * arc + c):
            span[x][0] = int(round(t))
        return fill_span(out, span, im, ax, R)
    mid = [x for x in span if r[0] + 14 < x < r[2] - 14]
    flat = [int(np.median([span[x][i] for x in mid])) for i in (0, 1)]
    for x in mid:                                         # small fittings poke out of the straight shell
        span[x] = list(flat)
    for x in span:                                        # an arm across the top edge: ask the other side
        twin = span.get(int(round(2 * ax - x)))
        out[min(span[x][0], twin[0]) if twin else span[x][0]: span[x][1] + 1, x] = True
    return out


def membrane(a, hole, body):
    """Smoothly stretch the shell's shading over `hole` (Laplace fill inside `body`)."""
    ys, xs = np.nonzero(hole)
    out = a.astype(np.float64).copy()
    if len(ys) == 0:
        return out
    idx = -np.ones(hole.shape, int)
    idx[ys, xs] = np.arange(len(ys))
    rows, cols, vals = [], [], []
    b = np.zeros((len(ys), a.shape[2]))
    diag = np.zeros(len(ys))
    h, w = hole.shape
    for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
        ny, nx = ys + dy, xs + dx
        ok = (ny >= 0) & (ny < h) & (nx >= 0) & (nx < w)
        ok[ok] &= body[ny[ok], nx[ok]]
        i = np.flatnonzero(ok)
        j = idx[ny[i], nx[i]]
        diag[i] += 1
        inner = j >= 0
        rows += list(i[inner]); cols += list(j[inner]); vals += [-1.0] * int(inner.sum())
        e = i[~inner]
        np.add.at(b, e, a[ny[e], nx[e]].astype(np.float64))
    diag += 1e-6
    A = csr_matrix((np.r_[vals, diag], (np.r_[rows, np.arange(len(ys))], np.r_[cols, np.arange(len(ys))])))
    for c in range(a.shape[2]):
        out[ys, xs, c] = spsolve(A.tocsc(), b[:, c])
    return out


def seams(im, body, lift, ax, lying):
    """Weld seams: (mask of what's visible, mask incl. the hidden parts, where to copy each
    hidden pixel's line from as (y, x) arrays)."""
    g = (im["mask"][..., 1] > 90) & body
    big = cv2.morphologyEx(g.astype(np.uint8), cv2.MORPH_OPEN, np.ones((11, 11), np.uint8)) > 0
    ring = g & ~grow(big, 3) & ~lift
    n, lab, st, _ = cv2.connectedComponentsWithStats(ring.astype(np.uint8), connectivity=8)
    for i in range(1, n):                                 # crumbs beside a fitting aren't a seam
        if st[i][3 if lying else 2] < 10:
            ring[lab == i] = False
    h, w = g.shape
    src = {}
    if lying:                                             # straight up-and-down seams
        for x in range(w):
            seen = np.flatnonzero(ring[:, x])
            room = np.flatnonzero(body[:, x] & ~lift[:, x])
            if len(seen) > 0.6 * max(len(room), 1) and len(room):
                for y in np.flatnonzero(body[:, x] & lift[:, x]):
                    src[(y, x)] = (seen[np.argmin(abs(seen - y))], x)
    else:                                                 # rings: half an ellipse each, fitted to what shows
        half = np.flatnonzero(body.any(axis=0))
        R = (half[-1] - half[0]) / 2
        n, lab, st, _ = cv2.connectedComponentsWithStats(ring.astype(np.uint8), connectivity=8)
        found = []
        for i in sorted(range(1, n), key=lambda i: -st[i][2]):
            ys, xs = np.nonzero(lab == i)
            bow = np.sqrt(np.maximum(R * R - (xs - ax) ** 2, 0)) - R
            if st[i][2] < 0.12 * R:
                continue
            k, c = np.polyfit(bow, ys, 1) if st[i][2] > 0.8 * R else (1.0, float(np.median(ys - bow)))
            if 0.6 < k < 1.3 and all(abs(c - q[1]) > 7 for q in found):
                found.append((k, c))
        yy, xx = np.nonzero(ring)
        for k, c in found:
            f = lambda x: k * (np.sqrt(np.maximum(R * R - (x - ax) ** 2, 0)) - R) + c
            on = abs(yy - f(xx)) < 4
            if not on.any():
                continue
            cols = np.unique(xx[on])
            for x in range(int(half[0]) + 2, int(half[-1]) - 1):
                y = int(round(float(f(x))))
                if not (0 <= y < h):
                    continue
                sx = int(cols[np.argmin(np.minimum(abs(cols - x), abs(2 * ax - cols - x) + 3))])
                sy = int(round(float(yy[on][xx[on] == sx].mean())))
                for d in (-1, 0, 1):
                    if 0 <= y + d < h and lift[y + d, x] and body[y + d, x] and ring[min(sy + d, h - 1), sx]:
                        src[(y + d, x)] = (sy + d, sx)
    full = ring.copy()
    for y, x in src:
        full[y, x] = True
    return ring, full, src


def bare(im, lift, body, ax, lying, straight=None, dome=None):
    """Every layer with `lift` taken off: shell filled back in, floor filled beside it."""
    ring, _full, src = seams(im, body, lift, ax, lying)
    off = lift & ~body
    out = {}
    for l in SHADED:
        a = im[l]
        hole = (lift | grow(ring, 2)) & body
        m = a[..., :3]
        if dome is not None:                              # the dome by itself: its dark rim would smear in
            m = membrane(m, hole & dome, dome)
            m = membrane(m, hole & ~dome, body)
        else:
            m = membrane(m, hole, body)
        line = a[..., :3].astype(np.float64) - m
        b = a.astype(np.float64).copy()
        sel = lift & body
        ghost = np.zeros_like(body)
        if straight:                                      # a lying shell is shaded the same all along
            x0, x1 = straight
            for y in np.flatnonzero(body[:, x0:x1].any(axis=1)):
                free = np.flatnonzero(~hole[y, x0:x1] & body[y, x0:x1])
                if len(free) <= 12 or np.median(a[y, x0 + free, 3]) < 128:
                    ghost[y, x0:x1] = hole[y, x0:x1]       # just past the shell's edge
                else:
                    m[y, x0:x1] = np.where(hole[y, x0:x1, None], np.median(a[y, x0 + free, :3], axis=0), m[y, x0:x1])
                    line[y, x0:x1] = a[y, x0:x1, :3] - np.median(a[y, x0 + free, :3], axis=0)
        b[sel, :3] = m[sel]
        b[sel, 3] = 255
        b[ghost] = 0
        near = {}
        for (y, x), (sy, sx) in src.items():              # the line + its soft edge either side
            for d in (-2, -1, 0, 1, 2):
                q = (y, x + d, sy, sx + d) if lying else (y + d, x, sy + d, sx)
                if sel[q[0], q[1]] if 0 <= q[0] < sel.shape[0] and 0 <= q[1] < sel.shape[1] else False:
                    if not lift[q[2], min(max(q[3], 0), sel.shape[1] - 1)]:
                        near[(q[0], q[1])] = (q[2], min(max(q[3], 0), sel.shape[1] - 1))
        for (y, x), (sy, sx) in near.items():
            b[y, x, :3] += line[sy, sx]
        out[l] = b
    # beside the tank: posts carry on straight down, floor shadow closes over softly
    al = im["idle"][..., 3]
    floor = ~body & ~lift & (al < 215)
    for l in SHADED:
        b = out[l]
        soft = membrane(b, off, off | floor)
        b[off] = soft[off]
        b[off & (b[..., 3] < 3)] = 0
        for x in np.flatnonzero(off.any(axis=0)):
            ys = np.flatnonzero(off[:, x])
            for run in np.split(ys, np.flatnonzero(np.diff(ys) > 1) + 1):
                y0, y1 = run[0] - 1, run[-1] + 1
                if y0 < 0 or y1 >= b.shape[0] or len(run) > 70 or body[y0, x] or body[y1, x]:
                    continue
                if al[y0, x] > 235 and al[y1, x] > 235:
                    t = ((run - y0) / (y1 - y0))[:, None]
                    b[run, x] = b[y0, x] * (1 - t) + b[y1, x] * t
    # zones are flat colours: shell / dome from the nearest bare pixel, seams put back
    z = im["mask"].copy()
    good = body & ~lift & ~grow(ring, 1) & (z[..., 1:3].max(axis=2) > 200) & (z[..., 0] < 40)
    _, idx = cv2.distanceTransformWithLabels((~good).astype(np.uint8), cv2.DIST_L2, 5, labelType=cv2.DIST_LABEL_PIXEL)
    lut = np.zeros((idx.max() + 1, 4), np.uint8)
    lut[idx[good]] = z[good]
    sel = lift & body
    z[sel] = lut[idx[sel]]
    for (y, x), (sy, sx) in src.items():
        z[y, x] = im["mask"][sy, sx]
    z[off, :3] = 0
    z[off, 3] = np.minimum(z[off, 3], out["idle"][off, 3])
    out["mask"] = z.astype(np.float64)
    out["liquid"] = im["liquid"].astype(np.float64)
    return out


def over(top, k, base):
    ta = top[..., 3:4] / 255.0 * k[..., None]
    ba = base[..., 3:4] / 255.0
    oa = ta + ba * (1 - ta)
    rgb = (top[..., :3] * ta + base[..., :3] * ba * (1 - ta)) / np.maximum(oa, 1e-4)
    return np.dstack([rgb, oa * 255])


def u8(a):
    return a.round().clip(0, 255).astype(np.uint8)


def fittings(im, meta, body, lying):
    """Everything that isn't bare shell, legs or floor shadow."""
    r = meta["rect"]
    h, w = body.shape
    rows, cols = np.arange(h)[:, None], np.arange(w)
    fit = im["mask"][..., 0] > 40
    alpha = im["idle"][..., 3]
    rgb = im["idle"][..., :3].astype(int)
    painted = im["mask"][..., :3].max(axis=2) > 40
    inner = cv2.erode(body.astype(np.uint8), np.ones((5, 5), np.uint8)) > 0
    plates = cv2.morphologyEx((inner & ~painted & (alpha > 200)).astype(np.uint8), cv2.MORPH_OPEN, np.ones((2, 2), np.uint8)) > 0
    solid = ~body & ~painted & (alpha > 200)
    high = solid & (rows < r[3] - (0 if lying else 25))       # vents, gauges, conduit: not the rear legs
    colour = (rgb.max(axis=2) - rgb.min(axis=2) > 28) & (alpha > 60) & ~painted
    near = grow(fit, 14) & ~body & (colour | (solid & (rgb.max(axis=2) > 95)))
    return fit | plates | high | near


def put_manway(out, key, meta, keep=None, turned=False):
    """The rendered end manway, on the right end cap (or the left one, seen from behind)."""
    pm = json.loads((MANWAY / "end_manway.json").read_text())[key]
    h, w = out["idle"].shape[:2]
    ax, ay = meta["anchor"]
    px, py = pm["anchor"]
    M = np.float32([[-1, 0, ax + px], [0, 1, ay - py]] if turned else [[1, 0, ax - px], [0, 1, ay - py]])
    k = np.ones((h, w)) if keep is None else np.where(keep, 0.0, 1.0)
    for l in SHADED + ["mask"]:
        t = cv2.warpAffine(read(MANWAY / f"{key}_{l}.png"), M, (w, h), flags=cv2.INTER_LINEAR).astype(np.float64)
        if turned and l == "metal":
            t[..., 1] = to_srgb(1.0 - to_lin(t[..., 1] / 255.0)) * 255
        out[l] = over(t, k, out[l])


def pipes(im, meta, body):
    """How much of each pixel is the CIP arm or the blow-off pipe: the two long fittings that
    run from the vessel out past its side."""
    r, ax = meta["rect"], meta["anchor"][0]
    h, w = body.shape
    fit = im["mask"][..., 0] > 40
    alpha = im["idle"][..., 3]
    rgb = im["idle"][..., :3].astype(int)
    colour = (rgb.max(axis=2) - rgb.min(axis=2) > 28) & (alpha > 60) & (im["mask"][..., :3].max(axis=2) <= 40)
    n, lab, st, _ = cv2.connectedComponentsWithStats(grow(fit, 2).astype(np.uint8), connectivity=8)
    keep = np.zeros_like(body)
    for side in (-1, 1):
        beside = ~body & ((np.arange(w) - ax) * side > 0)
        size = [0] + [int(((lab == i) & beside).sum()) for i in range(1, n)]
        keep |= lab == int(np.argmax(size))
    soft = np.where(keep & grow(fit, 1), im["mask"][..., 0] / 255.0, 0.0)
    handles = colour & grow(keep, 8) & ~body               # the valve levers and gauge are painted
    soft[handles] = 1.0
    # the gauge's face isn't painted either: a small hole in the pipe's outline
    n, lab, st, _ = cv2.connectedComponentsWithStats((~(soft > 0.3)).astype(np.uint8), connectivity=4)
    for i in range(1, n):
        if st[i][4] < 400 and (alpha[lab == i] > 200).mean() > 0.9 and not body[lab == i].any():
            soft[lab == i] = 1.0
    return soft * (alpha / 255.0)


def put_pipes(out, layers, soft, ax, body):
    """The pipes from the front render, swapped left for right, with a little shade under them."""
    h, w = body.shape
    M = np.float32([[-1, 0, 2 * ax], [0, 1, 0]])
    k = cv2.warpAffine(soft, M, (w, h), flags=cv2.INTER_LINEAR)
    shade = cv2.GaussianBlur(cv2.warpAffine(k, np.float32([[1, 0, 3], [0, 1, 5]]), (w, h)), (0, 0), 2.0) * body * 0.22
    for l in SHADED + ["mask"]:
        t = cv2.warpAffine(layers[l].astype(np.float64), M, (w, h), flags=cv2.INTER_LINEAR)
        if l == "metal":
            t[..., 1] = to_srgb(1.0 - to_lin(t[..., 1] / 255.0)) * 255
        elif l != "mask":
            out[l][..., :3] *= (1 - shade)[..., None]
        if l == "mask":
            t[..., 1:3] = 0
        t[..., 3] = np.where(k > 0, 255.0, 0.0)
        out[l] = over(t, k, out[l])


def end_manway(folder, key, meta):
    """Horizontal tanks: shell manway off, the rendered end manway on."""
    im = {l: read(folder / f"{key}_{l}.png") for l in LAYERS}
    body = body_shape(im, meta, True)
    fit = im["mask"][..., 0] > 40
    n, lab, st, _ = cv2.connectedComponentsWithStats((fit & body).astype(np.uint8), connectivity=8)
    r = meta["rect"]
    # the manway: the widest fitting wholly on the front of the shell
    on = [i for i in range(1, n) if st[i][0] > r[0] + 3 and st[i][0] + st[i][2] < r[2] - 3
          and st[i][1] > r[1] - 30 and 1.2 < st[i][2] / st[i][3] < 3.5]
    x, y, bw, bh, _a = st[max(on, key=lambda i: st[i][2])]
    door = np.zeros_like(body, np.uint8)
    cv2.ellipse(door, (int(x + bw / 2), int(y + bh / 2)), (int(bw / 2) + 7, int(bh / 2) + 8), 0, 0, 360, 1, -1)
    lift = ((door > 0) | moved(door, 6, 6)) & body
    out = bare(im, lift, body, meta["anchor"][0], True, (int(r[0]) + 14, int(r[2]) - 14))
    arms = grow(fittings(im, meta, body, True), 0) & ~body & (im["idle"][..., 3] > 200)
    put_manway(out, key, meta, keep=arms)                  # the blow-off arm hangs in front of it
    for l in SHADED + ["mask"]:
        write(folder / f"{key}_{l}.png", u8(out[l]))
    # the outlet was noted on the wrong side of the middle: put it on the valve in the picture
    low = fit & (np.arange(fit.shape[0])[:, None] > r[3] + 6)
    ys, xs = np.nonzero(low)
    meta["dump"] = [round(float(xs.min() + xs.max()) / 2, 1), round(float(ys.max()), 1)]
    meta["end_manway"] = True
    return meta


def back(folder, key, meta, front):
    im = {l: read(folder / f"{key}_{l}.png") for l in LAYERS}
    lying, bbt = key.startswith("fvh"), key.startswith("bbt")
    m = json.loads(json.dumps(meta))
    ax = m["anchor"][0]
    body = body_shape(im, m, lying, bbt)
    h, w = body.shape
    parts = fittings(im, m, body, lying)
    on = parts & body
    s = 5 if lying else int(np.clip(0.05 * (m["rect"][2] - m["rect"][0]), 4, 10))
    lift = grow(on, s) & body | moved(grow(on, s), s, s) & body | grow(parts, 2)
    dome = body & (np.arange(h)[:, None] < m["rect"][1] + (m["rect"][2] - m["rect"][0]) / 2)
    if not lying:                                          # and on the dome
        for d in range(0, int(0.16 * (m["rect"][2] - m["rect"][0])), 2):
            lift |= moved(grow(on & dome & (np.arange(h)[:, None] < m["rect"][1]), 4), 0, d) & cv2.erode(dome.astype(np.uint8), np.ones((9, 9), np.uint8)).astype(bool)
    if lying:                                              # the arms' shadows lie on the shell below them
        for d in range(0, int(0.3 * m["cip3d"]["R"] * m["cip3d"]["ex"][0]), 3):
            lift |= moved(grow(on, 4), 0, d) & body & (np.arange(h)[:, None] < m["rect"][3] - 12) \
                & (abs(np.arange(w) - ax) < (m["rect"][2] - m["rect"][0]) / 2 - 8)
    straight = (int(m["rect"][0]) + 14, int(m["rect"][2]) - 14) if lying else None
    out = bare(im, lift, body, ax, lying, straight, None if lying else cv2.erode(
        (dome & (cv2.morphologyEx((im["mask"][..., 1] > 90).astype(np.uint8), cv2.MORPH_CLOSE, np.ones((41, 41), np.uint8)) > 0)).astype(np.uint8),
        np.ones((15, 15), np.uint8)) > 0)
    if lying:
        put_manway(out, key, m, turned=True)
        m["dump"][0] = round(2 * ax - m["dump"][0], 2)
    put_pipes(out, front, pipes(front, m, body), ax, body)
    m["cip_port"][0] = round(2 * ax - m["cip_port"][0], 2)  # hoses still hook up on that side
    for l in LAYERS:
        write(folder / f"{key}_back_{l}.png", u8(out[l]))
    return m


def work(folder, key, meta):
    front = {l: read(folder / f"{key}_{l}.png") for l in LAYERS}   # before the end manway sits behind a pipe
    if key.startswith("fvh") and not meta.get("end_manway"):
        meta = end_manway(folder, key, meta)
    return meta, back(folder, key, meta, front)


def main():
    only = set(sys.argv[1:])
    for sub, name, prefix in SETS:
        folder = ROOT / "assets" / sub
        raw = (folder / name).read_bytes()
        eol = "\r\n" if b"\r\n" in raw else "\n"
        allm = json.loads(raw)
        jobs = [(folder, k, v) for k, v in allm.items()
                if k.startswith(prefix) and not k.endswith("_back")
                and not v.get("end_manway")            # done already: start from the original render again
                and (not only or k in only)]
        with ProcessPoolExecutor() as pool:
            for (_f, key, _m), (m, b) in zip(jobs, pool.map(work, *zip(*jobs)) if jobs else []):
                allm[key] = m
                allm[key + "_back"] = b
                print("made", key + "_back")
        text = json.dumps(allm, indent=1) + ("\n" if raw.endswith(b"\n") else "")
        (folder / name).write_text(text, newline=eol)


if __name__ == "__main__":
    main()
