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
FOREST_AT = (1010, 330)          # the forest scene's north-west corner
FOREST_SIZE = (9660, 5880)

# ── the layout (edit me) ─────────────────────────────────────────────────────
# Each borough's heart. lands() grows it outward until it meets a neighbour, the woods, the mountain or the lake.
BOROUGHS = {
    "Maple Meadows": [(290, 480), (480, 400), (700, 400), (880, 450), (985, 560), (1000, 700), (1062, 725), (1080, 780),
                      (1086, 880), (1100, 1010), (1060, 1100), (860, 1150), (560, 1130), (330, 1010), (240, 760)],
    "Vista Point": [(1010, 318), (1000, 200), (1090, 90), (1270, 50), (1430, 80), (1520, 180), (1510, 300), (1270, 322)],
    "The Heights": [(1290, 772), (1400, 752), (1580, 750), (1692, 772), (1712, 900), (1705, 1055), (1580, 1084),
                    (1400, 1086), (1290, 1062), (1272, 900)],
    "Clonewood": [(1735, 770), (1850, 742), (2060, 750), (2250, 830), (2330, 980), (2290, 1130), (2110, 1215),
                  (1900, 1215), (1740, 1190), (1610, 1180), (1600, 1136), (1660, 1106), (1735, 1068), (1738, 900)],
    "Crystal Oasis": [(1130, 1130), (1210, 1108), (1340, 1106), (1470, 1106), (1550, 1145), (1560, 1230), (1520, 1330),
                      (1370, 1350), (1220, 1345), (1130, 1270)],
}
MOUNTAIN = [(1062, 705), (1110, 705), (1175, 765), (1222, 850), (1230, 960), (1195, 1050), (1135, 1062),
            (1104, 970), (1090, 860), (1086, 770)]
LAKE = [(1062, 1402), (1120, 1368), (1200, 1350), (1290, 1362), (1370, 1356), (1450, 1362), (1520, 1338), (1600, 1322),
        (1680, 1300), (1745, 1328), (1728, 1378), (1790, 1408), (1838, 1462), (1770, 1500), (1700, 1492), (1668, 1540),
        (1560, 1562), (1470, 1540), (1380, 1572), (1260, 1578), (1190, 1548), (1130, 1556), (1072, 1510), (1088, 1462),
        (1040, 1440)]
# The woods as drawn: the walkable forest (a rectangle in the game) plus the wild wood round it.
WOODS = [(1012, 640), (985, 540), (1020, 455), (1000, 380), (1090, 335), (1200, 352), (1300, 322), (1420, 340), (1510, 305),
         (1590, 215), (1720, 150), (1850, 175), (1960, 120), (2110, 165), (2180, 270), (2150, 390), (2200, 500),
         (2110, 600), (1980, 610), (1880, 690), (1760, 700), (1690, 742), (1580, 715), (1480, 745), (1380, 722),
         (1270, 748), (1180, 735), (1100, 722), (1030, 705)]
HILLS = [(1770, 215, .75), (1850, 235, 1.0), (1930, 195, .85), (2010, 230, 1.15), (2090, 265, .9), (1940, 285, 1.0),
         (2040, 325, 1.05), (2110, 370, .85)]
# where each trail goes once it leaves the forest: id -> (borough, the way on)
TRAIL_ENDS = {
    "farm": ("Maple Meadows", [(960, 610), (890, 622), (800, 600)]),
    "vista": ("Vista Point", [(1272, 270), (1280, 205)]),
    "heights": ("The Heights", [(1470, 765), (1480, 800)]),
    "clonewood": ("Clonewood", [(1620, 745), (1715, 742), (1780, 790), (1800, 880)]),
    "oasis": ("Crystal Oasis", [(1385, 742), (1300, 745), (1250, 790), (1254, 920), (1250, 1040), (1285, 1105), (1330, 1150)]),
}
ROADS = {
    "Ridge Road": [(801, 860), (801, 710), (800, 560), (870, 400), (985, 250), (1120, 195), (1280, 205)],
    "Lake Road": [(801, 860), (815, 990), (920, 1080), (1060, 1105), (1130, 1150), (1200, 1210), (1226, 1277)],
    "City Road": [(1060, 1105), (1140, 1108), (1205, 1070), (1250, 1000), (1340, 975)],
    "Harbor Road": [(1428, 1222), (1520, 1180), (1562, 1100), (1562, 1010)],
    "Broad Street": [(1640, 865), (1780, 870), (1910, 890), (1960, 980), (1940, 1090)],
}
RIVER = [(1667, 590), (1760, 600), (1850, 650), (1960, 690), (2120, 700), (2260, 740), (2420, 770)]
FARM_CREEK = [(1081, 735), (1081, 870), (1098, 1010), (1085, 1100), (1090, 1250), (1110, 1390)]
OLD_OUTLET = [(1535, 739), (1570, 742), (1640, 757), (1716, 772), (1722, 900), (1720, 1062), (1640, 1100), (1580, 1128),
              (1582, 1230), (1590, 1330)]
FREIGHT = [(1367, 819), (1345, 780), (1430, 768), (1600, 766), (1690, 790), (1760, 920), (1830, 1000), (1880, 1085)]
# brewery: (borough, map spot)
BREWERIES = [
    ("Lonely Cloud Brewing Co", "Maple Meadows", (430, 600)), ("Barn Again Brewing", "Maple Meadows", (600, 770)),
    ("Odd Chirping Brewing", "Maple Meadows", (740, 960)),
    ("Multiple of Sins", "Vista Point", (1330, 185)), ("Quiet Hours", "Vista Point", (1440, 160)),
    ("Dangerous and Irresponsible", "Vista Point", (1110, 170)),
    ("Neon Bee Brewing", "The Heights", None), ("Single Cell Sharks", "The Heights", None),
    ("Tap & Copy Brewhouse", "The Heights", (1560, 972)), ("Small Batch, Big Talk", "The Heights", (1370, 910)),
    ("Local Twist Brewing", "Clonewood", (1890, 960)), ("Somebody Else's Beer Co", "Clonewood", (2010, 1110)),
    ("Shift Change Brewing", "Clonewood", (1800, 1060)), ("Some Last Name Brewing", "Clonewood", (2150, 1010)),
    ("Science Beyond Its Limit Brewery", "Crystal Oasis", (1450, 1160)), ("Dock & Dunkel", "Crystal Oasis", (1455, 1310)),
    ("Moon Lit Path Brewery", "Crystal Oasis", (1330, 1318)), ("Velvet Rope Brewing", "Crystal Oasis", (1225, 1160)),
    ("Mostly Water Brewing Co", "Clonewood", (1720, 1150)),
]
CITY_C, CITY_K = (1490, 900), 0.234     # The Heights' real street grid: metres -> map
OASIS_C, OASIS_K = (1335, 1235), 0.47   # Crystal Oasis' real circuit
FARM = (890, 795)
CAVE = (1094, 812)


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


def wobble(x, y):
    """A smooth, repeatable -1..1 wobble across the map."""
    return (math.sin(x / 61 + 1.7 * math.sin(y / 83)) + math.sin(y / 47 + 1.3 * math.sin(x / 71) + 2) + .6 * math.sin((x + y) / 29)) / 2.6


GRID = 10


def reach(name, y):
    """How far a borough may grow into open land."""
    if name == "Maple Meadows":         # farmland runs on to the west and south, the hills stop it in the north
        return 70 + 330 * max(0, min(1, (y - 330) / 300))
    if name == "Clonewood" and y < 745:       # Mill Creek is its north side
        return 15
    return {"Vista Point": 75, "The Heights": 75, "Clonewood": 105, "Crystal Oasis": 80}[name]


def lands():
    """{(col, row): borough} on a GRID-sized raster; open country is left out."""
    solid = [smooth(q, True, 4) for q in (WOODS, LAKE, MOUNTAIN)]
    out = {}
    for row in range(-2, H // GRID + 2):
        for col in range(-2, W // GRID + 2):
            p = ((col + .5) * GRID, (row + .5) * GRID)
            if any(inside(p, q) for q in solid):
                continue
            w = (p[0] + 24 * wobble(*p), p[1] + 24 * wobble(p[1] + 500, p[0]))
            best = min((poly_dist(w, q), k) for k, q in BOROUGHS.items())
            if best[0] < reach(best[1], p[1]):
                out[col, row] = best[1]
    return out


def outlines(cells, name):
    """The smoothed borders round a borough's cells (long loops only)."""
    nxt = {}
    for (c, r), k in cells.items():
        if k != name:
            continue
        for there, a, b in (((c, r - 1), (c, r), (c + 1, r)), ((c + 1, r), (c + 1, r), (c + 1, r + 1)),
                            ((c, r + 1), (c + 1, r + 1), (c, r + 1)), ((c - 1, r), (c, r + 1), (c, r))):
            if cells.get(there) != name:
                nxt.setdefault(a, []).append(b)
    loops = []
    while nxt:
        a = first = next(iter(nxt))
        loop = []
        while a in nxt:
            loop.append((a[0] * GRID, a[1] * GRID))
            b = nxt[a].pop()
            if not nxt[a]:
                del nxt[a]
            a = b
            if a == first:
                break
        if len(loop) > 40:
            n = len(loop)
            for _ in range(2):
                loop = [tuple(sum(loop[(i + j) % n][q] for j in range(-3, 4)) / 7 for q in (0, 1)) for i in range(n)]
            loops.append(loop[::2])
    return sorted(loops, key=len, reverse=True)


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
<g id="hill"><path d="M-46 0Q-24-30 0-30T46 0z" fill="#9db27c"/><path d="M0-30Q24-30 46 0H14Q14-20 0-30z" fill="#8aa06c"/></g>
<g id="tuft" fill="none" stroke="#7f9763" stroke-width="2" stroke-linecap="round"><path d="M0 0v-8M-4 0l-3-6M4 0l3-6"/></g>
<g id="bloom"><circle r="2.4" fill="#fbf5f0"/><circle cx="8" cy="-4" r="2.4" fill="#f2cf7e"/><circle cx="-6" cy="-6" r="2.4" fill="#f5b5a8"/></g>
<g id="reed" fill="none" stroke="#6d7f45" stroke-width="2" stroke-linecap="round"><path d="M0 0v-15M-5 0l-2-11M5 0l2-12"/><path d="M0-15v5M7-12l-1 4" stroke="#7a4f24" stroke-width="4"/></g>
<g id="rock"><path d="M-10 0l3-8 8-3 8 6 2 5z" fill="#8f938c"/><path d="M1-11l8 6 2 5H3z" fill="#747a78"/></g>
<g id="peak"><path d="M-34 0L-6-52 4-40 34 0z" fill="#8a9399"/><path d="M-6-52L4-40 34 0H4L-8-22z" fill="#667178"/><path d="M-6-52L4-40 6-30 0-34-6-27-10-33-16-32z" fill="#fdfaf4"/></g>
"""


def build_svg():
    rng = random.Random(7)
    T, C = trails(), creeks()
    o = []
    add = o.append
    cells = lands()
    land = {k: outlines(cells, k) for k in BOROUGHS}
    poly = {k: v[0] for k, v in land.items()}

    def at_home(p, k):
        return cells.get((int(p[0] // GRID), int(p[1] // GRID))) == k
    mtn, lake, woods = smooth(MOUNTAIN, True), smooth(LAKE, True), smooth(WOODS, True)
    fx, fy = FOREST_AT
    fw, fh = FOREST_SIZE[0] * S, FOREST_SIZE[1] * S
    ways = {k: smooth(v) for k, v in ROADS.items()}

    # each trail as one line: its forest part + the way on to the borough
    lines = {k: [fmap(p) for p in v] for k, v in T.items()}
    for tid, (_b, on) in TRAIL_ENDS.items():
        lines[tid] = on[::-1] + lines[tid]
    lines["national"] = [(560, 20), (640, 130), (760, 270), (900, 360)] + lines["national"] + [(1740, 395), (1830, 420), (2000, 420), (2200, 430), (2420, 380)]
    lines["farm"] += [(1250, 790)]
    lines = {k: smooth(v) for k, v in lines.items()}
    mill = smooth([fmap(p) for p in C["main"]] + RIVER[1:])
    headwater = smooth([(-10, 450), (150, 500), (420, 500), (600, 540), (880, 552), fmap(C["main"][0])])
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
    fills = {"Maple Meadows": "#dcc98a", "Vista Point": "#b7b3a0", "The Heights": "#c9b7a8", "Clonewood": "#d2cdb6", "Crystal Oasis": "#b5dccb"}
    for k in poly:                              # soft edges, no drawn line
        ps = "".join(d(p, True) for p in land[k])
        add(f'<path d="{ps}" fill="none" stroke="{fills[k]}" stroke-width="22" stroke-linejoin="round" opacity=".45"/>')
    for k in poly:
        ps = "".join(d(p, True) for p in land[k])
        add(f'<path d="{ps}" fill="{fills[k]}" stroke="{fills[k]}" stroke-width="5"/>')

    # farm fields: a crooked patchwork over Maple Meadows, clear of the yard, the roads and the water
    crop = ["#e3b54a", "#cfa03c", "#8fae5a", "#a9bf69", "#d8c06a", "#b98f4b"]

    def corner(i, j):
        x, y = i * 88 + (j % 2) * 22, j * 60
        return x + 30 * wobble(x * 1.7, y), y + 24 * wobble(y * 1.9 + 300, x)

    def lerp(a, b, u):
        return a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u
    def field(q, small=False):
        c = centroid(q)
        whole, q = q, [lerp(v, c, .13 if small else .09) for v in q]
        tests = q + [lerp(q[n], q[(n + 1) % 4], .5) for n in range(4)]
        ok = (all(v[0] < 0 or at_home(v, "Maple Meadows") for v in tests)
              and not any(line_dist(v, w) < 15 for v in tests + [c] for w in list(ways.values()) + [lines["farm"]] + water[:3])
              and not any(770 < v[0] < 1110 and 680 < v[1] < 912 for v in tests) and math.hypot(c[0] - 500, c[1] - 1000) > 78)
        if not ok:
            if not small:               # no room for a whole field: try its quarters
                m = [lerp(whole[n], whole[(n + 1) % 4], .5) for n in range(4)]
                for n in range(4):
                    field([whole[n], m[n], c, m[n - 1]], True)
            return
        add(f'<path d="{d(q, True)}" fill="{rng.choice(crop)}" stroke="#7d8f4e" stroke-opacity=".5" stroke-width="2" stroke-linejoin="round"/>')
        rows = [(q[0], q[1], q[3], q[2]), (q[0], q[3], q[1], q[2])][rng.random() < .35]
        count = 4 if small else 7
        for n in range(1, count):
            a, b = lerp(rows[0], rows[1], n / count), lerp(rows[2], rows[3], n / count)
            add(f'<path d="{d([lerp(a, b, .06), lerp(a, b, .94)])}" stroke="#5c4a24" stroke-opacity=".28" stroke-width="3"/>')
    for j in range(4, 28):
        for i in range(-1, 14):
            field([corner(i, j), corner(i + 1, j), corner(i + 1, j + 1), corner(i, j + 1)])

    # forest floor, lake, water
    for grow, o_ in ((26, .35), (12, .6), (0, 1)):      # the trees thin out at the edge
        add(f'<path d="{d(woods, True)}" fill="#6f955c" stroke="#6f955c" stroke-width="{grow * 2}" opacity="{o_}"/>')
    add(f'<path d="{d(lake, True)}" fill="#4d93b3" stroke="#efe0b8" stroke-width="12"/><path d="{d(lake, True)}" fill="#4d93b3" stroke="#7fb8cc" stroke-width="5"/>')
    for _ in range(40):
        x, y = rng.uniform(1080, 1760), rng.uniform(1380, 1550)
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
    labels = [(1660, 480, 1920, 560), (320, 440, 700, 525), (1110, 78, 1430, 148), (1840, 760, 2110, 850), (1660, 735, 1800, 770)]

    def free(p, gap, others=(), wild=False):
        return ((wild and not inside(p, mtn) or not any(inside(p, q) for q in (woods, lake, mtn))) and all(line_dist(p, b) > gap for b in busy) and not any(a - 8 < p[0] < c + 8 and b < p[1] < e + 14 for a, b, c, e in labels)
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
    for x, y, s in [(x + 110, y - 190, s) for x, y, s in [(975, 850, .5), (980, 885, .6), (985, 925, .75), (1022, 975, .95),
                    (1060, 1035, 1.15), (1022, 1050, .85), (1085, 1100, 1.05), (1042, 1125, 1.2), (1080, 1180, 1.1),
                    (1035, 1200, .95), (1062, 1236, .75)]] + HILLS:
        spots.append((y, x, "peak", s))
        keep.append((x, y - 15, 30 * s))
    add(f'<path d="{d(frange, True)}" fill="#8f938c"/><path d="{d(mtn, True)}" fill="#8f938c"/>')
    trees = []
    for _ in range(5200):
        p = (rng.uniform(970, 2230), rng.uniform(105, 760))
        edge = line_dist(p, woods)
        if (inside(p, woods) or edge < 45 and rng.random() < .12) and free(p, 10, keep + trees, True):
            trees.append((p[0], p[1], 16))
            high = p[1] < 330 + fh * .42 or p[0] > 1800
            spots.append((p[1], p[0], rng.choice(["pine", "pine", "oak"] if high else ["oak", "oak", "maple", "pine"]), rng.uniform(.85, 1.15)))
    scatter(["pine"], poly["Vista Point"], 420, 14, 32)
    scatter(["cabin"], poly["Vista Point"], 260, 27, 56, 1.0)
    scatter(["rock"], poly["Vista Point"], 120, 14, 40, 1.0, .3)
    scatter(["maple", "oak"], poly["Maple Meadows"], 130, 18, 55)
    scatter(["villa"], poly["Crystal Oasis"], 420, 17, 40, .95, .05)
    scatter(["oak"], poly["Crystal Oasis"], 160, 15, 30, .7)
    for x, y, s in [(1880, 1080, 1.0), (1835, 1130, .95), (1910, 1150, 1.05), (1990, 1060, .9), (1680, 1135, 1.2)]:
        spots.append((y, x, "factory", s))
        keep.append((x, y - 8, 36))
    for gy in range(664, 1330, 34):             # Clonewood: the same house, over and over
        for gx in range(1590, 2400, 31):
            p = (gx, gy + 4)
            if all(at_home((p[0] + a, p[1] + b), "Clonewood") for a in (-16, 16) for b in (-12, 12)) and free(p, 17, keep):
                spots.append((p[1], p[0], "tract", 1.0))
    for x, y, k, s in [(640, 660, "barn", 1.1), (370, 760, "barn", 1.0), (460, 860, "barn", .9), (680, 1080, "barn", 1.0), (720, 470, "barn", .9),
                       (500, 1010, "ferris", 1.5), (1150, 1470, "boat", 1.1), (1610, 1400, "boat", 1.3), (1700, 1480, "boat", 1.0), (1300, 1540, "boat", 1.2)]:
        spots.append((y, x, k, s))
    # open country: mountains along the north, then groves, hills, meadow and reeds
    def wild(p):
        return (int(p[0] // GRID), int(p[1] // GRID)) not in cells and not (p[0] < 375 and p[1] < 160)
    big = []
    for _ in range(900):
        p = (rng.uniform(0, W), rng.uniform(50, 330))
        north = p[1] < 250 + 70 * wobble(p[0], 40) if p[0] < 1000 else p[0] > 1560 and (p[1] < 130 or p[0] > 2200)
        if north and wild(p) and all(wild((p[0] + a, p[1] - 10)) for a in (-40, 40)) and free(p, 34, big):
            big.append((p[0], p[1], 50))
            spots.append((p[1], p[0], "peak", rng.uniform(.65, 1.2)))
    for _ in range(500):
        p = (rng.uniform(0, W), rng.uniform(330, H))
        if wild(p) and all(wild((p[0] + a, p[1] - 8)) for a in (-50, 50)) and line_dist(p, lake) > 80 and free(p, 48, big):
            big.append((p[0], p[1], 84))
            spots.append((p[1] - 12, p[0], "hill", rng.uniform(.8, 1.35)))
    small = []
    for _ in range(9000):
        p = (rng.uniform(0, W), rng.uniform(10, H))
        if not wild(p) or not free(p, 14, small):
            continue
        shore = line_dist(p, lake) < 34
        grove = wobble(p[0] * .55 + 90, p[1] * .7) > .12 or p[1] < 330
        if shore and rng.random() < .6:
            k, gap = "reed", 13
        elif grove:
            k, gap = rng.choice(["pine", "pine", "oak"] if p[1] < 500 else ["oak", "oak", "maple", "pine"]), 19
        else:
            k, gap = rng.choice(["tuft", "tuft", "tuft", "bloom", "rock", "oak"]), 30
        small.append((p[0], p[1], gap))
        spots.append((p[1], p[0], k, rng.uniform(.85, 1.15)))
    for k in ("Maple Meadows", "Clonewood", "Vista Point"):       # hedgerow trees along the borders
        for q in poly[k][::3]:
            p = (q[0] + rng.uniform(-9, 9), q[1] + rng.uniform(-9, 9))
            if rng.random() < .5 and 0 < p[0] < W and 0 < p[1] < H and free(p, 14, keep + small):
                small.append((p[0], p[1], 17))
                spots.append((p[1], p[0], "pine" if k == "Vista Point" else rng.choice(["oak", "oak", "maple"]), .8))
    for y, x, k, s in sorted(spots):
        add(f'<use href="#{k}" transform="translate({x:.1f} {y:.1f}) scale({s:.2f})"/>')

    # The Heights: blocks of buildings between its real streets, tallest downtown
    got, blocks = [], []
    for _ in range(2600):
        p = (rng.uniform(1344, 1636), rng.uniform(794, 1008))
        if (inside(p, ring) and all(line_dist(p, r) > 6.5 for r in streets) and line_dist(p, ring) > 6 and not (1465 < p[0] < 1545 and 875 < p[1] < 932)
                and all(math.hypot(p[0] - x, p[1] - y - 8) > 21 for x, y, _ in pins) and all(abs(p[0] - q[0]) > 10 or abs(p[1] - q[1]) > 9 for q in got)):
            got.append(p)
            north_side = p[1] < 865
            blocks.append((p[1], p[0], rng.uniform(16, 36) if north_side else rng.uniform(8, 17)))
    for _ in range(2600):
        p = (rng.uniform(1200, 1760), rng.uniform(720, 1150))
        if (all(at_home((p[0] + a, p[1] + b), "The Heights") for a in (-10, 10) for b in (-22, 6)) and not inside(p, ring) and line_dist(p, ring) > 9 and free(p, 15)
                and not (1285 < p[0] < 1530 and 1000 < p[1] < 1095) and all(math.hypot(p[0] - q[0], p[1] - q[1]) > 17 for q in got)):
            got.append(p)
            blocks.append((p[1], p[0], rng.uniform(7, 14)))
    for y, x, h in sorted(blocks):
        c = rng.choice([("#a5523f", "#7d3b2c"), ("#5f7686", "#46596a"), ("#d2b48c", "#a88a62"), ("#8b5a3c", "#694129"), ("#3d5a6c", "#2b4352")])
        add(f'<path d="M{x-5:.1f} {y:.1f}v{-h:.1f}h7v{h:.1f}z" fill="{c[0]}"/><path d="M{x+2:.1f} {y:.1f}v{-h:.1f}h3v{h:.1f}z" fill="{c[1]}"/>')
    add('<g transform="translate(-270 310)"><rect x="1738" y="568" width="74" height="50" rx="6" fill="#7fae67"/><path d="M1755 606v-15h40v15zM1752 591l23-13 23 13z" fill="#fbf5f0" stroke="#7d3b2c" stroke-width="1.5"/><path d="M1772 578v-15h6v15z" fill="#a5523f"/></g>')

    # the farmyard, at the forest's scale: yard, street, creek bridge, cave
    x0, y0 = ymap((220, -300))
    add(f'<rect x="{x0-6:.0f}" y="{y0-12:.0f}" width="262" height="112" rx="8" fill="#9cbf6b" stroke="#fbf5f0" stroke-width="5"/>')
    bx, by = ymap((4060, 725))
    add(f'<path d="M{bx-52:.0f} {by:.0f}h78" stroke="#8b5a3c" stroke-width="8"/>')
    add(f'<path d="M{CAVE[0]-2} {CAVE[1]+10}v-14q10-14 20 0v14z" fill="#1b2a33" stroke="#fbf5f0" stroke-width="2.5"/>')
    door = ymap((3300, -760))
    add(f'<path d="M{door[0]:.0f} {door[1]:.0f}Q{door[0]-6:.0f} 770 960 795" fill="none" stroke="#7a4f24" stroke-width="5" stroke-dasharray="7 5"/>')
    add('<use href="#barn" transform="translate(1000 822) scale(2.1)"/><use href="#barn" transform="translate(925 818) scale(.95)"/>')

    # words
    def text(x, y, s, size=20, cls="b", fill="#1b3342", anchor="middle", halo="#fbf5f0", hw=5):
        s = s.replace("&", "&amp;")
        add(f'<text x="{x}" y="{y}" class="{cls}" font-size="{size}" fill="{fill}" text-anchor="{anchor}" stroke="{halo}" stroke-width="{hw}" paint-order="stroke" stroke-linejoin="round">{s}</text>')

    def place(x, y, name, sub):
        text(x, y, name, 40, "t", hw=8)
        text(x, y + 27, sub, 20, hw=6)
    place(510, 485, "Maple Meadows", "farmland, orchards, the fairgrounds")
    place(1270, 112, "Vista Point", "quiet ridge, artisans, cachet")
    place(1405, 1046, "The Heights", "the city: college and bars")
    place(1975, 800, "Clonewood", "suburbs and factories")
    place(1370, 1400, "Crystal Oasis", "lakefront money, country club up top")
    place(1790, 518, "The Forest", "a trail to each borough")
    text(1160, 955, "The Mountain", 27, "t", hw=6)
    text(1134, 834, "cave", 19, anchor="start")
    text(905, 890, "YOUR BREWERY", 27, "t", "#a83c2c", hw=8)
    text(500, 1042, "Fairgrounds", 20)
    text(1470, 1490, "The Lake", 26, "t", "#fbf5f0", halo="#2f6f8f")
    text(2130, 730, "Mill Creek", 19, fill="#1f5f7d")

    def along(pts, s, off=-9, rev=False, start="50%", fill="#1b3342"):
        i = f"w{len(o)}"
        add(f'<path id="{i}" d="{d(pts[::-1] if rev else pts)}" fill="none"/><text class="b" font-size="19" fill="{fill}" stroke="#fbf5f0" stroke-width="5" paint-order="stroke" stroke-linejoin="round" text-anchor="middle" dy="{off}"><textPath href="#{i}" startOffset="{start}">{s}</textPath></text>')
    along(ways["Ridge Road"], "Ridge Road", start="66%")
    along(ways["Lake Road"], "Lake Road", 24, start="45%")
    along(lines["national"], "National Trail", -9, start="13%")
    along(lines["farm"], "Farm trail", -9, start="7%")
    along(lines["vista"], "Ridge trail", -9, start="55%")
    along(lines["heights"], "Bluff singletrack", -9, True, "45%")
    along(lines["clonewood"], "Old rail trail", -9, True, "17%")
    along(lines["oasis"], "Lakeshore promenade", -9, True, "70%")

    for x, y, n in pins:
        add(f'<path d="M{x:.0f} {y:.0f}l-9-13h18z" fill="#1b3342"/><circle cx="{x:.0f}" cy="{y-22:.0f}" r="14" fill="#1b3342" stroke="#f2cf7e" stroke-width="3"/>')
        text(round(x), round(y - 16), str(n), 17, fill="#fff4d2", halo="none", hw=0)

    # key: rival breweries
    add('<rect x="232" y="1172" width="580" height="408" rx="14" fill="#1b3342" stroke="#f2cf7e" stroke-width="4"/>')
    text(260, 1212, "The other 19 breweries", 28, "t", "#f2cf7e", "start", "none", 0)
    for i, (nm, _b, _a) in enumerate(BREWERIES):
        x, y = (256, 1246 + i * 34) if i < 10 else (560, 1246 + (i - 10) * 34)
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
