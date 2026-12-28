#!/usr/bin/env python3
"""Draws the valley map: docs/design/valley_map.svg (then .png with --png).

    python tools/valley_map.py          # the SVG (opens in any browser)
    python tools/valley_map.py --png    # the PNG too (needs node + playwright)

The FOREST (trails, creeks, pond, mountain range) is read out of the game's own
scripts, so the map cannot drift from the forest you walk. Everything outside it
is the layout below: move a borough's corners and run it again.
tests/test_valley_map.py checks the rules in docs/design/valley_map.md.

Map units: x = east, y = south. Forest and farmyard share one scale (S); the
boroughs are schematic.
"""
import json
import math
import pathlib
import random
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "design" / "valley_map.svg"
W, H = 2400, 1600
S = 0.068                       # forest / yard pixels -> map units
FOREST_AT = (900, 520)          # the forest scene's north-west corner
FOREST_SIZE = (9660, 5880)

# ── the layout (edit me) ─────────────────────────────────────────────────────
BOROUGHS = {
    "Maple Meadows": [(250, 560), (420, 440), (640, 430), (800, 500), (898, 560), (898, 895), (945, 905), (972, 960),
                      (978, 1060), (990, 1200), (960, 1300), (760, 1330), (480, 1290), (280, 1160), (210, 860)],
    "Vista Point": [(930, 512), (960, 330), (1080, 200), (1280, 170), (1430, 250), (1500, 400), (1480, 512), (1200, 518)],
    "The Heights": [(1562, 520), (1620, 462), (1800, 452), (1930, 470), (1945, 600), (1935, 716), (1800, 724),
                    (1620, 716), (1562, 690)],
    "Clonewood": [(1958, 440), (2120, 400), (2290, 520), (2330, 760), (2280, 1000), (2120, 1120), (1940, 1090),
                  (1850, 960), (1850, 840), (1900, 748), (1958, 725), (1960, 600)],
    "Crystal Oasis": [(1150, 1010), (1230, 928), (1380, 928), (1440, 1000), (1455, 1130), (1440, 1245), (1300, 1262),
                      (1160, 1255), (1130, 1130)],
}
RIVERFRONT = [(1590, 830), (1760, 800), (1835, 870), (1835, 980), (1780, 1090), (1660, 1150), (1560, 1060), (1540, 930)]
MOUNTAIN = [(952, 895), (1000, 895), (1060, 960), (1115, 1050), (1120, 1160), (1080, 1245), (1020, 1250),
            (992, 1150), (980, 1050), (976, 960)]
LAKE = [(1040, 1350), (1150, 1268), (1300, 1266), (1440, 1252), (1560, 1235), (1700, 1270), (1770, 1380), (1650, 1500),
        (1400, 1535), (1180, 1500), (1050, 1430)]
# where each trail goes once it leaves the forest: id -> (borough, the way on)
TRAIL_ENDS = {
    "farm": ("Maple Meadows", [(850, 800), (790, 812), (700, 790)]),
    "vista": ("Vista Point", [(1165, 460), (1180, 385)]),
    "heights": ("The Heights", [(1585, 640), (1625, 640)]),
    "clonewood": ("Clonewood", [(1640, 742), (1780, 748), (1900, 760), (2010, 800)]),
    "oasis": ("Crystal Oasis", [(1284, 990), (1292, 1060)]),
}
ROADS = {
    "Ridge Road": [(691, 1050), (691, 900), (680, 740), (760, 560), (900, 430), (1080, 385), (1180, 385)],
    "Lake Road": [(691, 1050), (700, 1180), (820, 1272), (1000, 1290), (1110, 1262), (1190, 1205)],
    "Valley Road": [(1400, 1110), (1490, 1090), (1560, 980), (1640, 880), (1715, 800), (1716, 702)],
    "Skyline Road": [(1180, 385), (1330, 390), (1480, 430), (1580, 500), (1610, 555)],
    "Broad Street": [(1910, 555), (2010, 570), (2090, 640), (2100, 800), (2040, 940)],
}
RIVER = [(1557, 780), (1690, 782), (1800, 835), (1795, 950), (1715, 1075), (1650, 1180), (1610, 1275)]
FARM_CREEK = [(971, 925), (971, 1060), (985, 1200), (1040, 1300), (1090, 1360)]
OLD_OUTLET = [(1425, 929), (1452, 1050), (1462, 1160), (1480, 1300)]
FREIGHT = [(1637, 509), (1615, 470), (1700, 440), (1850, 436), (1960, 500), (2020, 640), (2040, 800)]
# brewery: (borough, map spot)
BREWERIES = [
    ("Lonely Cloud Brewing Co", "Maple Meadows", (400, 760)), ("Barn Again Brewing", "Maple Meadows", (530, 930)),
    ("Odd Chirping Brewing", "Maple Meadows", (640, 1130)),
    ("Multiple of Sins", "Vista Point", (1225, 370)), ("Quiet Hours", "Vista Point", (1370, 310)),
    ("Dangerous and Irresponsible", "Vista Point", (1040, 320)),
    ("Neon Bee Brewing", "The Heights", None), ("Single Cell Sharks", "The Heights", None),
    ("Tap & Copy Brewhouse", "The Heights", (1830, 662)), ("Small Batch, Big Talk", "The Heights", (1640, 600)),
    ("Local Twist Brewing", "Clonewood", (2070, 720)), ("Somebody Else's Beer Co", "Clonewood", (2120, 860)),
    ("Shift Change Brewing", "Clonewood", (2015, 845)), ("Some Last Name Brewing", "Clonewood", (2230, 760)),
    ("Science Beyond Its Limit Brewery", "Crystal Oasis", (1405, 1050)), ("Dock & Dunkel", "Crystal Oasis", (1400, 1215)),
    ("Moon Lit Path Brewery", "Crystal Oasis", (1290, 1228)), ("Velvet Rope Brewing", "Crystal Oasis", (1200, 1075)),
    ("Mostly Water Brewing Co", "Riverfront Commons", (1730, 960)),
]
CITY_C, CITY_K = (1760, 590), 0.234     # The Heights' real street grid: metres -> map
OASIS_C, OASIS_K = (1300, 1130), 0.47   # Crystal Oasis' real circuit
FARM = (780, 985)
CAVE = (984, 1002)


# ── the game's own data ──────────────────────────────────────────────────────
def _read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


def fmap(p):
    """forest-scene pixels -> map"""
    return FOREST_AT[0] + p[0] * S, FOREST_AT[1] + p[1] * S


def ymap(p):
    """farmyard (outside.tscn) pixels -> map: the yard's forest door IS the forest's exit"""
    ex, ey = fmap(forest_exit())
    return ex + (p[0] - 3300) * S, ey + (p[1] + 760) * S


def _vecs(text, cross=(0.0, 0.0)):
    out = []
    for m in re.finditer(r"Vector2\(([-\d.]+),\s*([-\d.]+)\)|CROSSROADS", text):
        out.append((float(m[1]), float(m[2])) if m[1] else cross)
    return out


def forest_exit():
    return _vecs(re.search(r"const FOREST_EXIT := (.*)", _read("scripts/forest/trail_state.gd"))[1])[0]


def trails():
    """{id: [forest-scene points]}, open and future."""
    t = _read("scripts/forest/trail_state.gd")
    cross = _vecs(re.search(r"const CROSSROADS := (.*)", t)[1])[0]
    body = t[t.index("const TRAILS"):t.index("const TRAIL_ORDER")]
    return {m[1]: _vecs(m[2], cross)
            for m in re.finditer(r'\n\t"(\w+)":\s*\{"?.*?"path": \[(.*?)\]', body, re.S)}


def creeks():
    t = _read("scripts/forest/forest_ground.gd")
    body = t[t.index("const CREEKS"):t.index("const POND")]
    return {m[1]: _vecs(m[2]) for m in re.finditer(r'"id": "(\w+)".*?"pts": \[(.*?)\]', body, re.S)}


def forest_range():
    t = _read("scripts/forest/forest_mountains.gd")
    return _vecs(t[t.index("const OUTLINE"):t.index("const TRAILS")])


def trail_exit(tid):
    """Where a borough's trail leaves the forest, on the map."""
    return fmap(trails()[tid][0])


# ── geometry ─────────────────────────────────────────────────────────────────
def smooth(pts, closed=False, n=10):
    """Catmull-Rom through the points."""
    k = len(pts)
    out = []
    for i in range(k if closed else k - 1):
        g = (lambda j: pts[j % k]) if closed else (lambda j: pts[max(0, min(k - 1, j))])
        a, b, c, d = g(i - 1), g(i), g(i + 1), g(i + 2)
        for s in range(n):
            t = s / n
            out.append(tuple(0.5 * (2 * b[q] + (c[q] - a[q]) * t + (2 * a[q] - 5 * b[q] + 4 * c[q] - d[q]) * t * t
                                    + (3 * b[q] - a[q] - 3 * c[q] + d[q]) * t ** 3) for q in (0, 1)))
    if not closed:
        out.append(tuple(pts[-1]))
    return out


def inside(p, poly):
    c = False
    for i, (x1, y1) in enumerate(poly):
        x2, y2 = poly[i - 1]
        if (y1 > p[1]) != (y2 > p[1]) and p[0] < (x2 - x1) * (p[1] - y1) / (y2 - y1) + x1:
            c = not c
    return c


def line_dist(p, pts):
    best = math.inf
    for a, b in zip(pts, pts[1:]):
        dx, dy = b[0] - a[0], b[1] - a[1]
        q = dx * dx + dy * dy
        t = 0 if q == 0 else max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / q))
        best = min(best, math.hypot(p[0] - a[0] - dx * t, p[1] - a[1] - dy * t))
    return best


def poly_dist(p, poly):
    return 0.0 if inside(p, poly) else line_dist(p, list(poly) + [poly[0]])


def centroid(poly):
    return sum(p[0] for p in poly) / len(poly), sum(p[1] for p in poly) / len(poly)


# ── drawing ──────────────────────────────────────────────────────────────────
def d(pts, closed=False):
    return "M" + "L".join(f"{x:.1f} {y:.1f}" for x, y in pts) + ("Z" if closed else "")


SYMBOLS = """
<g id="oak"><ellipse cx="2" cy="1" rx="8" ry="3" fill="#1b3342" opacity=".25"/><path d="M-1 0h3v-6h-3z" fill="#6b4a32"/><circle cy="-11" r="8" fill="#4f7d49"/><circle cx="-2" cy="-13" r="5" fill="#6b9a58"/></g>
<g id="pine"><ellipse cx="2" cy="1" rx="7" ry="2.5" fill="#1b3342" opacity=".25"/><path d="M-1 0h2.5v-4h-2.5z" fill="#5a3f2c"/><path d="M0-25L8-3H-8z" fill="#2f5d4a"/><path d="M0-25L1-3H-8z" fill="#437a5c"/></g>
<g id="maple"><ellipse cx="2" cy="1" rx="8" ry="3" fill="#1b3342" opacity=".25"/><path d="M-1 0h3v-6h-3z" fill="#6b4a32"/><circle cy="-11" r="8" fill="#c8693a"/><circle cx="-2" cy="-13" r="5" fill="#e08e4a"/></g>
<g id="barn"><ellipse cx="4" cy="1" rx="20" ry="4" fill="#1b3342" opacity=".25"/><path d="M-15 0v-13l5-7h10l5 7v13z" fill="#a83c2c"/><path d="M5 0v-13l-5-7h12l6 7v13z" fill="#86301f"/><path d="M-10 0v-9h10v9M-10-9l10 9M0-9l-10 9" fill="none" stroke="#f3e6cb" stroke-width="1.5"/><path d="M21 0v-21q4-6 8 0v21z" fill="#c9ced0"/></g>
<g id="tract"><path d="M-9 0v-8h18v8z" fill="#efe6d3"/><path d="M-11-8l5-7h12l5 7z" fill="#8d6b5c"/><path d="M-6 0v-5h4v5z" fill="#6a7f8c"/><path d="M2-6h4v3h-4z" fill="#6a7f8c"/></g>
<g id="cabin"><ellipse cx="3" cy="1" rx="14" ry="3" fill="#1b3342" opacity=".25"/><path d="M-11 0v-9L0-19 11-9V0z" fill="#d9c7a6"/><path d="M-14-8L0-21 14-8l-2 2L0-17-12-6z" fill="#4e5f6b"/><path d="M-3 0v-7h6v7z" fill="#6b4a32"/></g>
<g id="villa"><ellipse cx="3" cy="1" rx="17" ry="3" fill="#1b3342" opacity=".22"/><path d="M-15 0v-11h30V0z" fill="#fffaf0"/><path d="M-6-11v-7H8v7z" fill="#fffaf0"/><path d="M-17-11h11v-2h-9zM17-11H8v-2h7zM-8-18L1-23l9 5z" fill="#3a8b95"/><path d="M-11-7h4v4h-4zM-2-7h4v7h-4zM7-7h4v4H7zM-1-16h4v3h-4z" fill="#d9a447"/></g>
<g id="factory"><ellipse cx="6" cy="1" rx="28" ry="4" fill="#1b3342" opacity=".25"/><path d="M-24 0v-14l10-7v7l10-7v7l10-7v7h16V0z" fill="#9a6250"/><path d="M12-14v-24h7v24z" fill="#7a4a3c"/><path d="M12-34h7v4h-7z" fill="#f3e6cb"/><path d="M-19-8h6v4h-6zM-8-8h6v4h-6zM3-8h6v4H3z" fill="#f2cf7e"/></g>
<g id="ferris" fill="none" stroke="#a83c2c" stroke-width="2"><circle cy="-22" r="16" fill="#fbf5f0" fill-opacity=".6"/><path d="M-16-22h32M0-38v32M-11-33l22 22M11-33l-22 22M0-22L-9 0M0-22L9 0"/></g>
<g id="boat"><path d="M-9 0h18l-4 5h-10z" fill="#8b5a3c"/><path d="M0-1v-20l10 18z" fill="#fffaf0"/><path d="M-2-1v-15l-7 13z" fill="#f5b5a8"/></g>
<g id="peak"><path d="M-34 0L-6-52 4-40 34 0z" fill="#8a9399"/><path d="M-6-52L4-40 34 0H4L-8-22z" fill="#667178"/><path d="M-6-52L4-40 6-30 0-34-6-27-10-33-16-32z" fill="#fdfaf4"/></g>
"""


def build_svg():
    rng = random.Random(7)
    T, C = trails(), creeks()
    o = []
    add = o.append
    poly = {k: smooth(v, True) for k, v in BOROUGHS.items()}
    river_poly, mtn, lake = smooth(RIVERFRONT, True), smooth(MOUNTAIN, True), smooth(LAKE, True)
    fx, fy = FOREST_AT
    fw, fh = FOREST_SIZE[0] * S, FOREST_SIZE[1] * S
    forest = [(fx, fy), (fx + fw, fy), (fx + fw, fy + fh), (fx, fy + fh)]
    ways = {k: smooth(v) for k, v in ROADS.items()}

    # each trail as one line: its forest part + the way on to the borough
    lines = {k: [fmap(p) for p in v] for k, v in T.items()}
    for tid, (_b, on) in TRAIL_ENDS.items():
        lines[tid] = on[::-1] + lines[tid]
    lines["national"] = [(420, 40), (500, 180), (640, 330), (780, 490)] + lines["national"] + [(1590, 470), (1620, 380), (1750, 250), (1880, 40)]
    lines["farm"] += [(1134, 985), (1150, 1030)]
    lines = {k: smooth(v) for k, v in lines.items()}
    mill = smooth([fmap(p) for p in C["main"]] + RIVER[1:])
    headwater = smooth([(-10, 640), (150, 690), (420, 690), (600, 730), (780, 745), fmap(C["main"][0])])
    water = [mill, headwater, smooth(FARM_CREEK), smooth(OLD_OUTLET)] + [smooth([fmap(p) for p in C[k]]) for k in C if k != "main"]

    def circuit():
        t = _read("scripts/logistics/crystal_oasis.gd")
        body = t[t.index("const WAYPOINTS"):t.index("const SCALE_XZ")]
        pts = [(float(a), float(b)) for a, b in re.findall(r"Vector3\(([-\d. ]+),[-\d. ]+,([-\d. ]+)\)", body)]
        return smooth([(OASIS_C[0] + x * OASIS_K, OASIS_C[1] + z * OASIS_K) for x, z in pts], True)
    loop = circuit()
    h2 = json.loads(_read("assets/heights2/heights2.json"))

    def city(p):
        return CITY_C[0] + p[0] * CITY_K, CITY_C[1] + p[1] * CITY_K
    streets = [[city(p) for p in r] for kind in ("main", "local") for r in h2["roads"][kind]]
    ring = [city(p) for p in h2["ring"]]

    # ground
    add(f'<rect width="{W}" height="{H}" fill="#b9c79a"/>')
    for _ in range(260):
        x, y = rng.uniform(0, W), rng.uniform(0, H)
        add(f'<ellipse cx="{x:.0f}" cy="{y:.0f}" rx="{rng.uniform(30, 90):.0f}" ry="{rng.uniform(8, 22):.0f}" fill="{rng.choice(["#c4d0a4", "#aebd8e"])}" opacity=".5"/>')
    fills = {"Maple Meadows": "#dcc98a", "Vista Point": "#b7b3a0", "The Heights": "#c9b7a8", "Clonewood": "#c3d0a0", "Crystal Oasis": "#b5dccb"}
    for k, p in poly.items():
        add(f'<path d="{d(p, True)}" fill="{fills[k]}" stroke="#fbf5f0" stroke-width="6"/>')
        add(f'<path d="{d(p, True)}" fill="none" stroke="#1b3342" stroke-width="2.5" stroke-dasharray="3 7" stroke-linecap="round"/>')
    add(f'<path d="{d(river_poly, True)}" fill="#cbbf9f" stroke="#fbf5f0" stroke-width="4" stroke-dasharray="12 8"/>')

    # farm fields: rows inside Maple Meadows, clear of the yard and the roads
    crop = ["#e3b54a", "#cfa03c", "#8fae5a", "#a9bf69", "#d8c06a", "#b98f4b"]
    for gy in range(450, 1310, 62):
        for gx in range(230, 900, 92):
            c = (gx + 42, gy + 27)
            cor = [(gx + 4, gy + 3), (gx + 84, gy + 9), (gx + 80, gy + 55), (gx, gy + 49)]
            if not all(inside(q, poly["Maple Meadows"]) for q in cor) or any(line_dist(c, w) < 45 for w in list(ways.values()) + [lines["farm"]] + water[:2]):
                continue
            if 670 < c[0] < 1000 and 870 < c[1] < 1090 or math.hypot(c[0] - 470, c[1] - 1130) < 75 or rng.random() < .1:
                continue
            col = rng.choice(crop)
            add(f'<path d="{d(cor, True)}" fill="{col}"/>')
            for i in range(1, 7):
                a = (cor[0][0] + (cor[1][0] - cor[0][0]) * i / 7, cor[0][1] + 6 * i / 7)
                add(f'<path d="M{a[0]:.0f} {a[1]:.0f}l-4 46" stroke="#5c4a24" stroke-opacity=".28" stroke-width="3"/>')

    # forest floor, lake, water
    wob = []
    for a, b in zip(forest, forest[1:] + forest[:1]):
        for i in range(12):
            t = i / 12
            wob.append((a[0] + (b[0] - a[0]) * t + rng.uniform(-6, 6), a[1] + (b[1] - a[1]) * t + rng.uniform(-6, 6)))
    add(f'<path d="{d(smooth(wob, True, 5), True)}" fill="#6f955c"/>')
    add(f'<path d="{d(lake, True)}" fill="#4d93b3" stroke="#efe0b8" stroke-width="12"/><path d="{d(lake, True)}" fill="#4d93b3" stroke="#7fb8cc" stroke-width="5"/>')
    for _ in range(40):
        x, y = rng.uniform(1080, 1720), rng.uniform(1290, 1500)
        if inside((x, y), lake) and inside((x + 30, y), lake):
            add(f'<path d="M{x:.0f} {y:.0f}q8-5 15 0t15 0" fill="none" stroke="#a9d0e0" stroke-width="2"/>')
    for i, w in enumerate(water):
        add(f'<path d="{d(w)}" fill="none" stroke="#4d93b3" stroke-width="{10 if i == 0 else 5}" stroke-linecap="round" stroke-linejoin="round"/>')
    add(f'<path d="{d(smooth(RIVER))}" fill="none" stroke="#4d93b3" stroke-width="18" stroke-linecap="round"/>')
    px, py = fmap(_vecs(re.search(r"const POND := .*", _read("scripts/forest/forest_ground.gd"))[0])[0])
    add(f'<ellipse cx="{px:.0f}" cy="{py:.0f}" rx="23" ry="15" fill="#4d93b3"/>')

    # streets + roads + rail
    add('<g fill="none" stroke-linecap="round" stroke-linejoin="round">')
    for w in [d(v) for v in ways.values()] + [d(loop, True)]:
        add(f'<path d="{w}" stroke="#4a4038" stroke-width="13"/>')
    for w in [d(v) for v in ways.values()] + [d(loop, True)]:
        add(f'<path d="{w}" stroke="#f7ecd0" stroke-width="8"/>')
    for r in streets + [ring + ring[:1]]:
        add(f'<path d="{d(r)}" stroke="#f7ecd0" stroke-width="4"/>')
    fr = d(smooth(FREIGHT))
    add(f'<path d="{fr}" stroke="#3a3a3a" stroke-width="3"/><path d="{fr}" stroke="#3a3a3a" stroke-width="11" stroke-dasharray="2.5 9" stroke-linecap="butt"/>')
    look = {"farm": ("#7a4f24", "none"), "national": ("#fff4d2", "12 9"), "vista": ("#e4e0d4", "2 11"),
            "heights": ("#d8623a", "14 7"), "clonewood": ("#3a2d28", "4 7"), "oasis": ("#fffaf0", "none")}
    for k, (col, dash) in look.items():
        halo = "#1b3342" if k in ("national", "vista", "oasis") else "#f3e6cb"
        add(f'<path d="{d(lines[k])}" stroke="{halo}" stroke-opacity=".75" stroke-width="10"/>')
        add(f'<path d="{d(lines[k])}" stroke="{col}" stroke-width="5.5" stroke-dasharray="{dash}" stroke-linecap="{"butt" if k == "clonewood" else "round"}"/>')
    add('</g>')

    # pictures, back to front
    spots = []
    busy = list(ways.values()) + list(lines.values()) + water + [loop, smooth(FREIGHT)]
    labels = [(905, 622, 1150, 700), (1440, 742, 1552, 772), (300, 575, 660, 670), (1040, 215, 1370, 290), (2010, 440, 2270, 540), (1590, 985, 1690, 1050)]

    def free(p, gap, others=()):
        return (all(line_dist(p, b) > gap for b in busy) and not any(a - 8 < p[0] < c + 8 and b < p[1] < e + 14 for a, b, c, e in labels)
                and all(math.hypot(p[0] - q[0], (p[1] - q[1]) * 1.4) > q[2] for q in others))
    pins = []
    for i, (nm, _b, at) in enumerate(BREWERIES):
        if at is None:
            at = city(next(s for s in h2["stops"] if s["name"] == nm)["pos"])
        pins.append((at[0], at[1], i + 1))
    keep = [(x, y - 8, 24) for x, y, _ in pins]

    def scatter(kinds, where, n, gap, apart, scale=1.0, jitter=.15):
        got = []
        xs, ys = [p[0] for p in where], [p[1] for p in where]
        for _ in range(n):
            p = (rng.uniform(min(xs), max(xs)), rng.uniform(min(ys), max(ys)))
            if inside(p, where) and free(p, gap, keep + got):
                got.append((p[0], p[1], apart))
                spots.append((p[1], p[0], rng.choice(kinds), scale * rng.uniform(1 - jitter, 1 + jitter)))
        return got
    frange = [fmap(p) for p in forest_range()]
    # the range inside the forest runs straight on into the farm's mountain
    for x, y, s in [(975, 850, .5), (980, 885, .6), (985, 925, .75), (1022, 975, .95), (1060, 1035, 1.15), (1022, 1050, .85),
                    (1085, 1100, 1.05), (1042, 1125, 1.2), (1080, 1180, 1.1), (1035, 1200, .95), (1062, 1236, .75)]:
        spots.append((y, x, "peak", s))
        keep.append((x, y - 15, 30 * s))
    add(f'<path d="{d(frange, True)}" fill="#8f938c"/><path d="{d(mtn, True)}" fill="#8f938c"/>')
    north = [(fx, fy), (fx + fw, fy), (fx + fw, fy + fh * .5), (fx, fy + fh * .4)]
    south = [(fx, fy + fh * .4), (fx + fw, fy + fh * .5), (fx + fw, fy + fh), (fx, fy + fh)]
    scatter(["pine", "pine", "oak"], north, 1500, 10, 16)
    scatter(["oak", "oak", "maple", "pine"], south, 1500, 10, 17)
    scatter(["pine"], poly["Vista Point"], 260, 16, 34)
    scatter(["cabin"], poly["Vista Point"], 160, 20, 58, 1.0)
    scatter(["maple", "oak"], poly["Maple Meadows"], 50, 22, 60)
    scatter(["villa"], poly["Crystal Oasis"], 300, 17, 40, .95, .05)
    scatter(["oak"], poly["Crystal Oasis"], 90, 15, 30, .7)
    for x, y, s in [(2040, 790, 1.0), (2060, 850, .95), (1985, 900, 1.05), (2075, 905, .9), (1760, 930, 1.2)]:
        spots.append((y, x, "factory", s))
        keep.append((x, y - 8, 36))
    for gy in range(470, 1110, 34):             # Clonewood: the same house, over and over
        for gx in range(1880, 2330, 31):
            p = (gx, gy + 4)
            if inside(p, poly["Clonewood"]) and poly_dist(p, poly["The Heights"]) > 22 and free(p, 17, keep) and line_dist(p, poly["Clonewood"]) > 13:
                spots.append((p[1], p[0], "tract", 1.0))
    scatter(["tract", "oak"], river_poly, 90, 20, 40)
    for x, y, k, s in [(560, 830, "barn", 1.1), (330, 930, "barn", 1.0), (420, 1010, "barn", .9), (580, 1230, "barn", 1.0), (590, 520, "barn", .9),
                       (470, 1140, "ferris", 1.5), (1180, 1400, "boat", 1.1), (1530, 1330, "boat", 1.3), (1590, 1430, "boat", 1.0), (1390, 1470, "boat", 1.2)]:
        spots.append((y, x, k, s))
    for _ in range(90):                         # outside the boroughs: hills with a few trees
        p = (rng.uniform(20, W - 20), rng.uniform(30, H - 20))
        if not any(inside(p, q) for q in list(poly.values()) + [river_poly, mtn, lake, forest]) and p[1] < 1480 and free(p, 20) and not (p[0] > 1790 and p[1] > 1130) and not (p[0] < 700 and p[1] > 1330) and not (p[0] < 720 and p[1] < 250):
            spots.append((p[1], p[0], rng.choice(["pine", "oak", "oak"]), 1.0))
    for y, x, k, s in sorted(spots):
        add(f'<use href="#{k}" transform="translate({x:.1f} {y:.1f}) scale({s:.2f})"/>')

    # The Heights: blocks of buildings between its real streets, tallest downtown
    got, blocks = [], []
    for _ in range(2600):
        p = (rng.uniform(1614, 1906), rng.uniform(484, 698))
        if (inside(p, ring) and all(line_dist(p, r) > 6.5 for r in streets) and line_dist(p, ring) > 6 and not (1735 < p[0] < 1815 and 565 < p[1] < 622)
                and all(math.hypot(p[0] - x, p[1] - y - 8) > 21 for x, y, _ in pins) and all(abs(p[0] - q[0]) > 10 or abs(p[1] - q[1]) > 9 for q in got)):
            got.append(p)
            north_side = p[1] < 555
            blocks.append((p[1], p[0], rng.uniform(16, 36) if north_side else rng.uniform(8, 17)))
    for y, x, h in sorted(blocks):
        c = rng.choice([("#a5523f", "#7d3b2c"), ("#5f7686", "#46596a"), ("#d2b48c", "#a88a62"), ("#8b5a3c", "#694129"), ("#3d5a6c", "#2b4352")])
        add(f'<path d="M{x-5:.1f} {y:.1f}v{-h:.1f}h7v{h:.1f}z" fill="{c[0]}"/><path d="M{x+2:.1f} {y:.1f}v{-h:.1f}h3v{h:.1f}z" fill="{c[1]}"/>')
    add('<rect x="1738" y="568" width="74" height="50" rx="6" fill="#7fae67"/><path d="M1755 606v-15h40v15zM1752 591l23-13 23 13z" fill="#fbf5f0" stroke="#7d3b2c" stroke-width="1.5"/><path d="M1772 578v-15h6v15z" fill="#a5523f"/>')

    # the farmyard, at the forest's scale: yard, street, creek bridge, cave
    x0, y0 = ymap((220, -300))
    add(f'<rect x="{x0-6:.0f}" y="{y0-12:.0f}" width="262" height="112" rx="8" fill="#9cbf6b" stroke="#fbf5f0" stroke-width="5"/>')
    bx, by = ymap((4060, 725))
    add(f'<path d="M{bx-52:.0f} {by:.0f}h78" stroke="#8b5a3c" stroke-width="8"/>')
    add(f'<path d="M{CAVE[0]-2} {CAVE[1]+10}v-14q10-14 20 0v14z" fill="#1b2a33" stroke="#fbf5f0" stroke-width="2.5"/>')
    door = ymap((3300, -760))
    add(f'<path d="M{door[0]:.0f} {door[1]:.0f}Q{door[0]-6:.0f} 960 850 985" fill="none" stroke="#7a4f24" stroke-width="5" stroke-dasharray="7 5"/>')
    add('<use href="#barn" transform="translate(782 1012) scale(2.1)"/><use href="#barn" transform="translate(880 1008) scale(.95)"/>')

    # words
    def text(x, y, s, size=20, cls="b", fill="#1b3342", anchor="middle", halo="#fbf5f0", hw=5):
        s = s.replace("&", "&amp;")
        add(f'<text x="{x}" y="{y}" class="{cls}" font-size="{size}" fill="{fill}" text-anchor="{anchor}" stroke="{halo}" stroke-width="{hw}" paint-order="stroke" stroke-linejoin="round">{s}</text>')

    def place(x, y, name, sub):
        text(x, y, name, 40, "t", hw=8)
        text(x, y + 27, sub, 20, hw=6)
    place(480, 622, "Maple Meadows", "farmland, orchards, the fairgrounds")
    place(1205, 250, "Vista Point", "quiet ridge, artisans, cachet")
    place(1775, 395, "The Heights", "the city: college, bars, brewery row")
    place(2140, 487, "Clonewood", "suburbs and factories")
    place(1335, 1330, "Crystal Oasis", "lakefront money, country club up top")
    place(1028, 662, "The Forest", "a trail to each borough")
    text(1640, 1010, "Riverfront", 26, "t", hw=6)
    text(1640, 1036, "Commons", 26, "t", hw=6)
    text(1055, 1152, "The Mountain", 27, "t", hw=6)
    text(1024, 1024, "cave", 19, anchor="start")
    text(790, 1078, "YOUR BREWERY", 27, "t", "#a83c2c", hw=8)
    text(470, 1172, "Fairgrounds", 20)
    text(1420, 1420, "The Lake", 26, "t", "#fbf5f0", halo="#2f6f8f")
    text(1690, 812, "Mill Creek", 19, fill="#1f5f7d")

    def along(pts, s, off=-9, rev=False, start="50%", fill="#1b3342"):
        i = f"w{len(o)}"
        add(f'<path id="{i}" d="{d(pts[::-1] if rev else pts)}" fill="none"/><text class="b" font-size="19" fill="{fill}" stroke="#fbf5f0" stroke-width="5" paint-order="stroke" stroke-linejoin="round" text-anchor="middle" dy="{off}"><textPath href="#{i}" startOffset="{start}">{s}</textPath></text>')
    along(ways["Ridge Road"], "Ridge Road", start="66%")
    along(ways["Lake Road"], "Lake Road", 24, start="62%")
    along(ways["Valley Road"], "Valley Road", -10, start="33%")
    along(ways["Skyline Road"], "Skyline Road", -10, start="52%")
    along(lines["national"], "National Trail", -9, start="13%")
    along(lines["farm"], "Farm trail", -9, start="7%")
    along(lines["vista"], "Ridge trail", -9, start="55%")
    along(lines["heights"], "Bluff singletrack", -9, True, "68%")
    along(lines["clonewood"], "Old rail trail", 24, True, "53%")
    along(lines["oasis"], "Lakeshore promenade", -9, True, "50%")

    for x, y, n in pins:
        add(f'<path d="M{x:.0f} {y:.0f}l-9-13h18z" fill="#1b3342"/><circle cx="{x:.0f}" cy="{y-22:.0f}" r="14" fill="#1b3342" stroke="#f2cf7e" stroke-width="3"/>')
        text(round(x), round(y - 16), str(n), 17, fill="#fff4d2", halo="none", hw=0)

    # key: rival breweries
    add('<rect x="1802" y="1150" width="580" height="428" rx="14" fill="#1b3342" stroke="#f2cf7e" stroke-width="4"/>')
    text(1830, 1190, "The other 19 breweries", 28, "t", "#f2cf7e", "start", "none", 0)
    for i, (nm, _b, _a) in enumerate(BREWERIES):
        x, y = (1826, 1226 + i * 34) if i < 10 else (2130, 1226 + (i - 10) * 34)
        text(x + 22, y, str(i + 1), 18, "b", "#f2cf7e", "end", "none", 0)
        text(x + 32, y, nm.replace(" Beer Co", "").replace(" Brewing Co", "").replace(" Brewing", "").replace(" Brewery", "").replace(" Brewhouse", ""), 18, "b", "#fbf5f0", "start", "none", 0)

    # title + compass
    add('<rect x="28" y="28" width="330" height="116" rx="14" fill="#1b3342" stroke="#f2cf7e" stroke-width="4"/>')
    text(52, 84, "The Valley", 46, "t", "#f2cf7e", "start", "none", 0)
    text(52, 120, "Noble Liquid world map", 21, "b", "#fbf5f0", "start", "none", 0)
    add('<g transform="translate(130 1470)"><circle r="62" fill="#fbf5f0" stroke="#1b3342" stroke-width="4"/><path d="M0-52L12 0H-12z" fill="#a83c2c"/><path d="M0 52L12 0H-12z" fill="#1b3342"/><path d="M-52 0L0-9V9zM52 0L0-9V9z" fill="#8b5a3c"/></g>')
    text(130, 1398, "N", 28, "t")
    style = "<style>.t{font-family:'Zilla Slab',Rockwell,Georgia,serif;font-weight:700}.b{font-family:Outfit,'Trebuchet MS',Arial,sans-serif;font-weight:600}</style>"
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}">{style}<defs>{SYMBOLS}</defs>' + "\n".join(o) + "</svg>\n"


PNG_JS = """const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();
const p=await b.newPage({viewport:{width:%d,height:%d}});await p.goto('file://'+process.argv[1]);
await p.screenshot({path:process.argv[2]});await b.close()})()"""

if __name__ == "__main__":
    OUT.write_text(build_svg(), encoding="utf-8", newline="\n")
    print("wrote", OUT)
    if "--png" in sys.argv:
        png = OUT.with_suffix(".png")
        subprocess.run(["node", "-e", PNG_JS % (W, H), str(OUT), str(png)], check=True)
        print("wrote", png)
