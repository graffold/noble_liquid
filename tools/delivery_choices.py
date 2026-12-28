#!/usr/bin/env python3
"""How many different ways are there to drive from one delivery stop to another?

    python tools/delivery_choices.py                  # Maple Meadows
    python tools/delivery_choices.py clonewood -v     # another borough, every trip listed

A delivery round is only fun if you can pick your way, so this tries every pair of stops in data/boroughs.json. A way
counts as different when less than 60% of it is road you'd also use on a better one, and it is at most 1.5 times as
long as the shortest. tests/test_delivery_choices.py keeps Maple Meadows from losing its choices.
"""
import heapq
import itertools
import math
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import borough_maps as bm  # noqa: E402

STOPS = ("home", "brewery", "bar", "shop")      # the kinds of place you deliver to (or start from)
STEP = 10.0          # metres between the points a road is cut into
SHARED = 0.6         # a way that shares more than this with a better one isn't a new way
LONGER = 1.5         # nobody picks a way more than this many times the shortest
MOST = 4


def delivers(spot):
    return spot["kind"] in STOPS and spot.get("deliver", True)


def _cut(pts):
    out = [tuple(pts[0])]
    for a, b in zip(pts, pts[1:]):
        n = max(1, round(math.dist(a, b) / STEP))
        out += [(a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n) for i in range(1, n + 1)]
    return out


def graph(b):
    """{point: {point: (metres, street name)}}: every street, joined wherever two of them meet or cross."""
    links = {}

    def join(p, q, name):
        d = math.dist(p, q)
        links.setdefault(p, {})[q] = (d, name)
        links.setdefault(q, {})[p] = (d, name)
    ways = [(r["name"], _cut(bm.line(r))) for r in bm.streets(b)]
    for name, pts in ways:
        for p, q in zip(pts, pts[1:]):
            if p != q:
                join(p, q, name)
    for (n1, a), (_n2, c) in itertools.combinations(ways, 2):
        near = sorted((math.dist(p, q), p, q) for p in a for q in c if math.dist(p, q) < 16)
        used = []
        for d, p, q in near:                      # one join at each place they meet
            if all(math.dist(p, u) > 60 for u in used):
                if d > 0:
                    join(p, q, n1)
                used.append(p)
    return links


def _path(links, start, end, worn):
    best, queue, came = {start: 0.0}, [(0.0, start)], {}
    while queue:
        d, p = heapq.heappop(queue)
        if p == end:
            break
        if d > best[p]:
            continue
        for q, (m, _n) in links[p].items():
            nd = d + m * worn.get(frozenset((p, q)), 1.0)
            if nd < best.get(q, 1e9):
                best[q], came[q] = nd, p
                heapq.heappush(queue, (nd, q))
    if end not in came:
        return []
    out = [end]
    while out[-1] != start:
        out.append(came[out[-1]])
    return out[::-1]


def ways_between(links, start, end):
    """The different ways to drive it, shortest first: [(metres, [street names], [points])]."""
    worn, found = {}, []
    for _try in range(14):
        pts = _path(links, start, end, worn)
        if not pts:
            break
        steps = {frozenset(s): links[s[0]][s[1]][0] for s in zip(pts, pts[1:])}
        for s in steps:
            worn[s] = worn.get(s, 1.0) * 1.5
        length = sum(steps.values())
        if found and length > found[0][0] * LONGER:
            continue
        if any(sum(m for s, m in steps.items() if s in old) > SHARED * length for _l, _n, _p, old in found):
            continue
        names = [k for k, _g in itertools.groupby(links[p][q][1] for p, q in zip(pts, pts[1:])) if k]
        found.append((length, names, pts, steps))
        if len(found) == MOST:
            break
    return [f[:3] for f in sorted(found, key=lambda f: f[0])]


def trips(b):
    """{(stop, stop): ways_between} for every pair more than a stone's throw apart."""
    links = graph(b)
    at = {s["name"]: min(links, key=lambda p, s=s: math.dist(p, s["at"])) for s in b["spots"] if delivers(s)}
    return {(m, n): ways_between(links, at[m], at[n]) for m, n in itertools.combinations(at, 2) if math.dist(at[m], at[n]) > 150}


def main(args):
    bid = next((a for a in args if not a.startswith("-")), "maple_meadows")
    all_trips = trips(bm.boroughs()[bid])
    count = [len(w) for w in all_trips.values()]
    print(f"{bid}: {len(all_trips)} trips. " + ", ".join(f"{count.count(k)} with {k} way{'s' * (k != 1)}" for k in range(MOST + 1) if k in count))
    for (m, n), ways in sorted(all_trips.items(), key=lambda t: len(t[1])):
        if "-v" in args or len(ways) < 2:
            print(f"  {m} to {n}: " + " | ".join(f"{w[0]:.0f} m by {', '.join(dict.fromkeys(w[1]))}" for w in ways))


if __name__ == "__main__":
    main(sys.argv[1:])
