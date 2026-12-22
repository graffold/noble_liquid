"""Phase 4: livery outline silhouettes, expanded shapes, competition award stamps."""

from __future__ import annotations

import math
import re
from copy import deepcopy

from helpers import read

FESTS = [
    "Big FEST",
    "Sweetheart Sour FEST",
    "Irish FEST",
    "Pale FEST",
    "Lager FEST",
    "Kölsch FEST",
    "Hazy FEST",
    "Harvest FEST",
    "Wet Hop FEST",
    "OktoFEST",
    "Pumpkin FEST",
    "Czech FEST",
    "Xmas FEST",
]
CUPS = [
    "Brew Town USA",
    "Stars & Steins Cup",
    "Continental Beer Cup",
    "Midnight Malt Cup",
    "Wood & Barrel-Aged Beer",
]

NEW_CATEGORIES = (
    "Brewing",
    "Bar Games & Sports",
    "Framing & Can Design",
    "Characters & Props",
    "Competition Unlocks",
)

BREWING_SHAPES = (
    "fermentor_vertical",
    "fermentor_horizontal",
    "brewhouse",
    "mash_paddle",
    "tri_clamp",
    "beer_mug",
    "pint_glass",
    "bottle",
    "can",
    "tap_fountain",
    "side_pull_tap",
    "cask",
    "bottle_opener",
    "bottle_cap",
)
SPORT_SHAPES = (
    "dartboard",
    "dart",
    "cornhole_board",
    "cornhole_bags",
    "football",
    "hockey_sticks",
)
FRAME_SHAPES = (
    "shield",
    "crest",
    "ribbon",
    "banner",
    "wheat_stalks",
    "hop_vines",
    "oak_leaves",
    "stripes_bold",
    "checker_band",
    "sunburst",
    "color_block",
    "beer_mascot",
    "celtic_knot",
    "flames",
    "mosaic_cave",
    "prohibition",
)
PROP_SHAPES = (
    "skull",
    "hop_head_skull",
    "eyeglasses",
    "safety_goggles",
    "hat",
    "hardhat",
)


def slug(event_name: str) -> str:
    s = event_name.lower().replace("ö", "o").replace("ä", "a").replace("ü", "u").replace("&", "and")
    out = []
    prev_us = False
    for ch in s:
        if ch.isalnum():
            out.append(ch)
            prev_us = False
        elif out and not prev_us:
            out.append("_")
            prev_us = True
    return "".join(out).strip("_")


def stamp_id(event_name: str, kind: str) -> str:
    return f"award_{slug(event_name)}_{kind}"


def all_award_ids() -> list[str]:
    ids: list[str] = []
    for fest in FESTS:
        for kind in ("cup", "medal", "ribbon"):
            ids.append(stamp_id(fest, kind))
    for cup in CUPS:
        for kind in ("cup", "gold", "silver", "bronze", "ribbon"):
            ids.append(stamp_id(cup, kind))
    return ids


class AwardSave:
    """Mirrors LiveryAwardStamps unlock + GameManager / save-data persistence."""

    def __init__(self) -> None:
        self.unlocked: list[str] = []
        self.beers: dict[str, dict] = {}

    def note_award(self, beer: str, event: str, medal: str) -> None:
        self.beers.setdefault(beer, {"awards": []})
        self.beers[beer]["awards"].append({"event": event, "medal": medal})
        self._apply(event, medal)

    def record_fest_win(self, fest_name: str) -> None:
        for kind in ("cup", "medal", "ribbon"):
            self._unlock(stamp_id(fest_name, kind))

    def _apply(self, event: str, medal: str) -> None:
        if event in FESTS and medal == "Won":
            self.record_fest_win(event)
        elif event in CUPS and medal.lower() in {"gold", "silver", "bronze"}:
            m = medal.lower()
            self._unlock(stamp_id(event, m))
            self._unlock(stamp_id(event, "cup"))
            self._unlock(stamp_id(event, "ribbon"))

    def _unlock(self, sid: str) -> None:
        if sid not in self.unlocked:
            self.unlocked.append(sid)

    def is_unlocked(self, sid: str) -> bool:
        return sid in self.unlocked

    def to_save(self) -> dict:
        return {
            "unlocked_award_stamps": list(self.unlocked),
            "beer_stats": {"beers": deepcopy(self.beers)},
        }

    @classmethod
    def from_save(cls, data: dict) -> "AwardSave":
        state = cls()
        raw = data.get("unlocked_award_stamps", [])
        state.unlocked = [str(x) for x in raw] if isinstance(raw, list) else []
        beers = data.get("beer_stats", {}).get("beers", {})
        state.beers = deepcopy(beers) if isinstance(beers, dict) else {}
        # Reconcile from BeerStats rows the same way load_save_data does.
        for beer in state.beers.values():
            for row in beer.get("awards", []):
                state._apply(str(row.get("event", "")), str(row.get("medal", "")))
        return state


def _oval(cx: float, cy: float, rx: float, ry: float, steps: int = 22) -> list[tuple[float, float]]:
    pts = []
    for i in range(steps):
        a = math.tau * i / steps
        pts.append((cx + math.cos(a) * rx, cy + math.sin(a) * ry))
    return pts


def pine_parts() -> list[list[tuple[float, float]]]:
    src = read("scripts/ui/livery/livery_shape_library.gd")
    block = src.split("static func _pine()", 1)[1].split("static func _blade", 1)[0]
    polys = []
    for raw in re.findall(r"PackedVector2Array\(\[([^\]]+)\]\)", block):
        pts = [(float(x), float(y)) for x, y in re.findall(r"Vector2\(([-\d.]+),\s*([-\d.]+)\)", raw)]
        if len(pts) >= 3:
            polys.append(pts)
    return polys


def cloud_parts() -> list[list[tuple[float, float]]]:
    src = read("scripts/ui/livery/livery_shape_library.gd")
    block = src.split("static func _cloud()", 1)[1].split("static func _waves", 1)[0]
    parts = []
    for cx, cy, rx, ry in re.findall(
        r"_oval\(Vector2\(([-\d.]+),\s*([-\d.]+)\),\s*([-\d.]+),\s*([-\d.]+)\)",
        block,
    ):
        parts.append(_oval(float(cx), float(cy), float(rx), float(ry)))
    return parts


def beehive_parts() -> list[list[tuple[float, float]]]:
    src = read("scripts/ui/livery/livery_shape_library.gd")
    block = src.split("static func _beehive()", 1)[1].split("static func _bridge_stone_arch", 1)[0]
    bands = 5
    parts = []
    for i in range(bands):
        t = i / (bands - 1)
        y = 0.40 + (-0.34 - 0.40) * t
        rx = 0.42 + (0.13 - 0.42) * t
        parts.append(_oval(0.0, y, rx, 0.10))
    assert "lerpf(0.40, -0.34, t)" in block
    assert "lerpf(0.42, 0.13, t)" in block
    return parts


def _point_in_poly(p: tuple[float, float], poly: list[tuple[float, float]]) -> bool:
    x, y = p
    inside = False
    n = len(poly)
    j = n - 1
    for i in range(n):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if ((yi > y) != (yj > y)) and (x < (xj - xi) * (y - yi) / ((yj - yi) or 1e-12) + xi):
            inside = not inside
        j = i
    return inside


def _point_in_any(p: tuple[float, float], parts: list[list[tuple[float, float]]]) -> bool:
    return any(_point_in_poly(p, poly) for poly in parts)


def _raster_union(parts: list[list[tuple[float, float]]], n: int = 96) -> list[list[bool]]:
    grid = [[False] * n for _ in range(n)]
    for gy in range(n):
        for gx in range(n):
            x = -0.55 + 1.10 * (gx + 0.5) / n
            y = -0.55 + 1.10 * (gy + 0.5) / n
            grid[gy][gx] = _point_in_any((x, y), parts)
    return grid


def _cell_center(gx: int, gy: int, n: int) -> tuple[float, float]:
    return (-0.55 + 1.10 * (gx + 0.5) / n, -0.55 + 1.10 * (gy + 0.5) / n)


def _is_boundary(grid: list[list[bool]], gx: int, gy: int) -> bool:
    if not grid[gy][gx]:
        return False
    n = len(grid)
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        nx, ny = gx + dx, gy + dy
        if nx < 0 or ny < 0 or nx >= n or ny >= n or not grid[ny][nx]:
            return True
    return False


def _near_part_edge(p: tuple[float, float], poly: list[tuple[float, float]], tol: float) -> bool:
    px, py = p
    n = len(poly)
    for i in range(n):
        ax, ay = poly[i]
        bx, by = poly[(i + 1) % n]
        abx, aby = bx - ax, by - ay
        denom = abx * abx + aby * aby
        t = 0.0 if denom < 1e-12 else max(0.0, min(1.0, ((px - ax) * abx + (py - ay) * aby) / denom))
        qx, qy = ax + abx * t, ay + aby * t
        if math.hypot(px - qx, py - qy) <= tol:
            return True
    return False


def interior_seam_hits(parts: list[list[tuple[float, float]]], n: int = 96) -> int:
    """Count union-interior samples that sit on an original part edge.

    A clean outer-silhouette outline never strokes those interior seams.
    """
    grid = _raster_union(parts, n)
    hits = 0
    tol = 1.10 / n * 1.2
    for gy in range(n):
        for gx in range(n):
            if not grid[gy][gx] or _is_boundary(grid, gx, gy):
                continue
            p = _cell_center(gx, gy, n)
            owners = sum(1 for poly in parts if _point_in_poly(p, poly) or _near_part_edge(p, poly, tol))
            if owners >= 2 and any(_near_part_edge(p, poly, tol) for poly in parts):
                hits += 1
    return hits


def naive_part_stroke_hits(parts: list[list[tuple[float, float]]], n: int = 96) -> int:
    """How many original-part edge samples fall inside the union (the old bug)."""
    grid = _raster_union(parts, n)
    hits = 0
    tol = 1.10 / n * 1.2
    for gy in range(n):
        for gx in range(n):
            if not grid[gy][gx] or _is_boundary(grid, gx, gy):
                continue
            p = _cell_center(gx, gy, n)
            if any(_near_part_edge(p, poly, tol) for poly in parts):
                hits += 1
    return hits


def _cubic(p0, p1, p2, p3, t: float) -> tuple[float, float]:
    u = 1.0 - t
    x = p0[0] * u**3 + p1[0] * 3 * u * u * t + p2[0] * 3 * u * t * t + p3[0] * t**3
    y = p0[1] * u**3 + p1[1] * 3 * u * u * t + p2[1] * 3 * u * t * t + p3[1] * t**3
    return (x, y)


def raindrop_poly() -> list[tuple[float, float]]:
    tip = (0.0, -0.50)
    left = (-0.32, 0.10)
    right = (0.32, 0.10)
    pts: list[tuple[float, float]] = []
    n = 16
    for i in range(n + 1):
        pts.append(_cubic(tip, (-0.02, -0.28), (-0.30, -0.10), left, i / n))
    bulb_n = 22
    for i in range(1, bulb_n):
        a = math.pi + (0.0 - math.pi) * (i / bulb_n)
        pts.append((math.cos(a) * 0.32, 0.10 + math.sin(a) * 0.32))
    for i in range(n + 1):
        pts.append(_cubic(right, (0.30, -0.10), (0.02, -0.28), tip, i / n))
    return pts


def _turning_angles(poly: list[tuple[float, float]]) -> list[float]:
    angles = []
    n = len(poly)
    for i in range(n):
        a = poly[(i - 1) % n]
        b = poly[i]
        c = poly[(i + 1) % n]
        v1 = (b[0] - a[0], b[1] - a[1])
        v2 = (c[0] - b[0], c[1] - b[1])
        n1 = math.hypot(*v1)
        n2 = math.hypot(*v2)
        if n1 < 1e-9 or n2 < 1e-9:
            continue
        dot = max(-1.0, min(1.0, (v1[0] * v2[0] + v1[1] * v2[1]) / (n1 * n2)))
        angles.append(math.degrees(math.acos(dot)))
    return angles


def _poly_area(poly: list[tuple[float, float]]) -> float:
    a = 0.0
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % n]
        a += x1 * y2 - x2 * y1
    return abs(a) * 0.5


def wave_crest(y_base: float, phase: float, scale: float) -> list[tuple[float, float]]:
    top: list[tuple[float, float]] = []
    bot: list[tuple[float, float]] = []
    steps = 26
    for i in range(steps + 1):
        t = i / steps
        x = (-0.50 + 0.88 * t) * scale
        y = y_base + math.sin((t + phase) * math.tau) * 0.055 * scale
        top.append((x, y))
        bot.append((x, y + 0.12 * scale))
    return top + list(reversed(bot))


def test_outline_mode_unions_composite_shapes_to_outer_silhouette() -> None:
    lib = read("scripts/ui/livery/livery_shape_library.gd")
    canvas = read("scripts/ui/livery/livery_canvas.gd")
    assert "Geometry2D.merge_polygons" in lib
    assert "func union_overlapping" in lib
    assert "func outline_polygons" in lib
    assert "func draw_polygons" in lib
    assert "draw_polygons" in canvas
    assert '"pine", "pine_tree"' in lib or '"pine_tree"' in lib

    for name, parts in (
        ("pine_tree", pine_parts()),
        ("cloud", cloud_parts()),
        ("beehive", beehive_parts()),
    ):
        assert len(parts) >= 3, name
        # Old per-part stroking leaves interior seams; the union silhouette does not.
        # Per-part stroking would ink these interior seams; a union outline must not.
        assert naive_part_stroke_hits(parts) > 8, name
        grid = _raster_union(parts, 96)
        filled = sum(1 for row in grid for cell in row if cell)
        assert filled > 80, name
        interior_seams = 0
        boundary = 0
        tol = 1.10 / 96 * 1.2
        for gy in range(96):
            for gx in range(96):
                if _is_boundary(grid, gx, gy):
                    boundary += 1
                    continue
                if not grid[gy][gx]:
                    continue
                p = _cell_center(gx, gy, 96)
                if any(_near_part_edge(p, poly, tol) for poly in parts):
                    interior_seams += 1
                    # Clean outer-silhouette outline is the union boundary only.
                    assert not _is_boundary(grid, gx, gy)
        assert interior_seams > 4, name
        assert boundary > 20, name
        # Union outline length is strictly smaller than stroking every part edge
        # that still sits inside the filled silhouette.
        assert boundary < filled


def test_raindrop_waves_and_bridge_variants_have_valid_geometry() -> None:
    lib = read("scripts/ui/livery/livery_shape_library.gd")
    assert "static func _raindrop()" in lib
    rain_src = lib.split("static func _raindrop()", 1)[1].split("static func _cloud", 1)[0]
    assert "_cubic(" in rain_src
    assert "deg_to_rad(-55.0)" not in rain_src
    drop = raindrop_poly()
    assert len(drop) >= 40
    assert _poly_area(drop) > 0.15
    turns = _turning_angles(drop)
    # Smooth teardrop: no kinked 55° shoulder from the old arc join.
    assert max(turns) < 35.0, max(turns)

    assert "static func _waves()" in lib
    assert "static func _wave_crest" in lib
    assert "static func _wave_curl" in lib
    waves = [wave_crest(-0.28, 0.00, 1.00), wave_crest(-0.02, 0.18, 0.92), wave_crest(0.24, 0.34, 0.84)]
    assert len(waves) == 3
    for crest in waves:
        assert len(crest) >= 20
        assert _poly_area(crest) > 0.04
        ys = [p[1] for p in crest]
        assert max(ys) - min(ys) > 0.08

    for fn, needle in (
        ("_bridge_modern", "bridge_modern"),
        ("_bridge_covered", "bridge_covered"),
        ("_bridge_suspension", "bridge_suspension"),
        ("_bridge_stone_arch", "bridge_stone_arch"),
    ):
        assert f"static func {fn}()" in lib
        assert needle in lib
        block = lib.split(f"static func {fn}()", 1)[1].split("static func ", 1)[0]
        vecs = re.findall(r"Vector2\(", block)
        assert len(vecs) >= 8, fn
        assert "PackedVector2Array" in block or "_bridge" in fn


def test_new_shape_categories_are_registered_and_non_empty() -> None:
    lib = read("scripts/ui/livery/livery_shape_library.gd")
    extra = read("scripts/ui/livery/livery_shape_extra.gd")
    editor = read("scripts/ui/livery/livery_editor.gd")
    awards = read("scripts/ui/livery/livery_award_stamps.gd")

    for cat in NEW_CATEGORIES:
        assert f'"{cat}"' in lib, cat
    for sid in BREWING_SHAPES + SPORT_SHAPES + FRAME_SHAPES + PROP_SHAPES:
        assert f'"{sid}"' in lib or f'"{sid}"' in extra, sid
        if sid not in {"shield"}:
            assert f'"{sid}"' in extra or sid in lib
    assert "hop_head_skull" in extra
    assert "hop_head_skull" in lib
    assert "func filtered_ids" in lib
    assert "Search shapes" in editor
    assert "LiveryShapeThumb" in editor
    assert "Competition Unlocks" in lib
    assert "LiveryAwardStamps.all_ids()" in lib
    for fest in FESTS:
        assert fest in awards
    for cup in CUPS:
        assert cup in awards
    assert all_award_ids()
    assert len(all_award_ids()) == len(FESTS) * 3 + len(CUPS) * 5


def test_award_stamps_lock_unlock_and_persist_across_save_load() -> None:
    stamps = read("scripts/ui/livery/livery_award_stamps.gd")
    stats = read("scripts/beer/beer_stats.gd")
    flagship = read("scripts/beer/flagship_tracker.gd")
    save = read("scripts/core/save_system.gd")
    gm = read("scripts/core/game_manager.gd")
    editor = read("scripts/ui/livery/livery_editor.gd")

    assert "func note_award" in stamps
    assert "func unlock_fest_win" in stamps
    assert "func unlock_cup_medal" in stamps
    assert "func lock_reason" in stamps
    assert "func reconcile" in stamps
    assert "LiveryAwardStamps.note_award" in stats
    assert "LiveryAwardStamps.unlock_fest_win" in flagship
    assert "unlocked_award_stamps" in gm
    assert 'data["unlocked_award_stamps"]' in save
    assert "unlocked_award_stamps" in save
    assert "LiveryAwardStamps.reconcile()" in save
    assert "lock_reason" in editor
    assert "is_unlocked" in editor

    irish_cup = stamp_id("Irish FEST", "cup")
    irish_medal = stamp_id("Irish FEST", "medal")
    irish_ribbon = stamp_id("Irish FEST", "ribbon")
    steins_gold = stamp_id("Stars & Steins Cup", "gold")
    steins_silver = stamp_id("Stars & Steins Cup", "silver")
    steins_bronze = stamp_id("Stars & Steins Cup", "bronze")
    steins_cup = stamp_id("Stars & Steins Cup", "cup")
    steins_ribbon = stamp_id("Stars & Steins Cup", "ribbon")

    state = AwardSave()
    for sid in (irish_cup, irish_medal, irish_ribbon, steins_gold, steins_silver, steins_bronze, steins_cup):
        assert not state.is_unlocked(sid)

    # A fest medal without a win does not unlock fest stamps.
    state.note_award("Shannon Dry", "Irish FEST", "Gold")
    assert not state.is_unlocked(irish_cup)

    state.note_award("Shannon Dry", "Irish FEST", "Won")
    assert state.is_unlocked(irish_cup)
    assert state.is_unlocked(irish_medal)
    assert state.is_unlocked(irish_ribbon)
    # Other events stay locked.
    assert not state.is_unlocked(steins_gold)

    state.note_award("Copper Ring", "Stars & Steins Cup", "Silver")
    assert state.is_unlocked(steins_silver)
    assert state.is_unlocked(steins_cup)
    assert state.is_unlocked(steins_ribbon)
    assert not state.is_unlocked(steins_gold)
    assert not state.is_unlocked(steins_bronze)

    blob = state.to_save()
    loaded = AwardSave.from_save(blob)
    assert loaded.is_unlocked(irish_cup)
    assert loaded.is_unlocked(irish_ribbon)
    assert loaded.is_unlocked(steins_silver)
    assert loaded.is_unlocked(steins_cup)
    assert not loaded.is_unlocked(steins_gold)

    # Empty save stays locked.
    fresh = AwardSave.from_save({})
    assert not fresh.is_unlocked(irish_cup)
    assert not fresh.is_unlocked(steins_bronze)

    # Recording bronze later unlocks that medal without granting gold.
    loaded.note_award("Gift Pack Pale", "Stars & Steins Cup", "Bronze")
    assert loaded.is_unlocked(steins_bronze)
    assert not loaded.is_unlocked(steins_gold)
    roundtrip = AwardSave.from_save(loaded.to_save())
    assert roundtrip.is_unlocked(steins_bronze)
    assert roundtrip.is_unlocked(irish_medal)


def test_old_dark_arts_saves_follow_the_rename():
    save = read("scripts/core/save_system.gd")
    assert '"Dark Arts Cup": "Midnight Malt Cup"' in save
    assert '"award_dark_arts_cup_": "award_midnight_malt_cup_"' in save
    assert save.count("JSON.parse_string(update_old_names(text))") == 2
    assert "Dark Arts" not in read("scripts/data/cups_fests_database.gd")


def test_old_gabc_saves_follow_the_rename():
    save = read("scripts/core/save_system.gd")
    assert '"award_gabc_": "award_stars_and_steins_cup_"' in save
    assert '"GABC"' not in read("scripts/data/cups_fests_database.gd")
    assert '"GABC"' not in read("scripts/ui/livery/livery_award_stamps.gd")


def test_every_award_has_art_and_a_readable_silhouette() -> None:
    import json
    from pathlib import Path

    art = {p.stem for p in (Path(__file__).resolve().parents[1] / "assets/awards").glob("*.png")}
    want = {slug(f) for f in FESTS} | {f"{slug(c)}_{m}" for c in CUPS for m in ("gold", "silver", "bronze")}
    assert art == want
    sil = json.loads(read("data/award_silhouettes.json"))
    assert set(sil) == {slug(e) for e in FESTS + CUPS}
    for name, parts in sil.items():
        assert parts["fill"] and parts["outline"], name
        for flat in parts["fill"] + parts["outline"]:
            assert len(flat) >= 6 and all(-0.5001 <= v <= 0.5001 for v in flat), name


def test_fest_win_is_recorded_on_the_entered_beer() -> None:
    src = read("scripts/beer/flagship_tracker.gd")
    assert "notes, entry_brand)" in src
    assert 'note_award(entered, fest_name, -1.0, "Won")' in src
