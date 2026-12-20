"""Playable web client parity with desktop Phases 1–3 and Quick Start.

These checks read the canvas/HTML bundle under web/. They do not edit Godot
desktop scripts, and they keep Crazy Castle / pizza / live-music leftovers out
of the hosted playable page.
"""

from __future__ import annotations

import re
from pathlib import Path

from helpers import ROOT, read

WEB = ROOT / "web"
INDEX = "web/index.html"
FORBIDDEN = (
    "crazy castle",
    "crazycastle",
    "pizza",
    "live music",
    "livemusic",
    "nintendo",
)
CACHE_BUST = "?v=8"
RELEASES = "https://github.com/graffold/noble_liquid/releases/latest"
BREW_TAP = "brew tap graffold/noble-liquid https://github.com/graffold/noble_liquid"
BREW_INSTALL = "brew install --cask noble-liquid"


def _web_text_files() -> list[Path]:
    skip = {".godot", "build", ".brotli-cache", ".wrangler"}
    out: list[Path] = []
    for path in WEB.rglob("*"):
        if not path.is_file():
            continue
        if any(part in skip for part in path.parts):
            continue
        if path.suffix.lower() in {".html", ".js", ".css", ".json", ".svg", ".txt", ".md"}:
            out.append(path)
    return out


def _bundle() -> str:
    chunks = [read(INDEX)]
    for path in sorted((WEB / "js").glob("*.js")):
        chunks.append(path.read_text(encoding="utf-8"))
    css = WEB / "css" / "play.css"
    if css.is_file():
        chunks.append(css.read_text(encoding="utf-8"))
    return "\n".join(chunks)


def test_playable_index_exists_with_cache_bust_v8() -> None:
    html = read(INDEX)
    assert 'id="game-canvas"' in html or 'id="play-canvas"' in html
    assert CACHE_BUST in html
    assert html.count(CACHE_BUST) >= 2
    assert "?v=7" not in html
    assert "?v=6" not in html
    assert 'src="js/' in html or "src='js/" in html


def test_quick_start_is_default_primary_and_setup_tiers_exist() -> None:
    html = read(INDEX)
    bundle = _bundle()
    assert 'id="btn-quick-start"' in html
    assert "Quick Start" in html
    assert 'id="btn-new-game"' in html
    assert "New Game" in html
    # Quick Start is the first / default primary action on the title card.
    title = html.split('id="title-screen"', 1)[1].split('id="setup-tier"', 1)[0]
    assert title.index("btn-quick-start") < title.index("btn-new-game")
    assert "Fast" in bundle and "Medium" in bundle and "Detailed" in bundle
    assert "Liquid Bliss" in bundle
    assert "Hearth Brewer" in bundle
    assert "Gold Hop" in bundle
    assert 'id="brand-panel"' in html
    assert "Rename" in bundle or "rename" in bundle.lower()


def test_phase1_brewing_equipment_and_tutorial_hooks() -> None:
    bundle = _bundle()
    html = read(INDEX)
    assert "269" in bundle
    assert "4.5" in bundle
    assert "Caustic" in bundle
    assert "PAA" in bundle
    assert "quality" in bundle.lower()
    assert 'id="tank-menu"' in html
    assert 'id="tank-menu-close"' in html
    assert 'id="brew-tutorial"' in html
    assert "FV" in bundle and "Filter" in bundle and "BBT" in bundle
    assert "partial" in bundle.lower() or "fillLevel" in bundle or "currentBbl" in bundle
    assert "green" in bundle.lower() and "red" in bundle.lower()
    assert "rotation" in bundle.lower() or "rotate" in bundle.lower()
    assert "Bottom" in bundle and "Middle" in bundle and "Top" in bundle
    assert "Sell Brewhouse" in bundle
    assert "Move Brewhouse" in bundle


def test_phase2_fest_taproom_and_forest_hooks() -> None:
    bundle = _bundle()
    html = read(INDEX)
    assert "Beer Fest" in bundle or "Irish FEST" in bundle
    assert "Flagship" in bundle
    assert "+50" in bundle and "+40" in bundle
    assert 'id="order-dropdown"' in html
    assert "T1" in bundle and "B2" in bundle
    assert "patience" in bundle.lower()
    assert 'id="comment-log"' in html
    assert "Catty" in bundle or "cattiness" in bundle.lower()
    assert "Bold choice." in bundle
    assert "Delete the brewery. We'll wait." in bundle
    assert 'id="forest-map"' in html
    assert "water_pump" in bundle or "water pump" in bundle.lower()
    assert "spring" in bundle.lower()
    assert "clearing" in bundle.lower() or "hidden taproom" in bundle.lower()


def test_phase3_breeding_cave_and_expansion_hooks() -> None:
    bundle = _bundle()
    html = read(INDEX)
    assert "Dr. Aris Thorne" in bundle
    assert "XX" in bundle and "XY" in bundle
    assert 'id="spider-graph"' in html
    assert "AA%" in bundle
    assert "X-Flavor" in bundle or "X-flavor" in bundle
    assert "+15% Citrus" in bundle
    assert 'id="cave-loops"' in html
    assert "Yeast" in bundle and "Airflow" in bundle and "CIP" in bundle
    assert "Dual-Outlet" in bundle
    assert "Automated Valves" in bundle
    assert "Dedicated Yeast Loop" in bundle
    assert "Hammered Copper Bar Top" in bundle
    assert "Prepare for Expansion" in bundle
    assert "$450" in bundle and "$150" in bundle and "$350" in bundle
    assert "Needs a" in bundle or "required BBL" in bundle or "lockReason" in bundle


def test_download_banner_points_at_latest_release_and_homebrew() -> None:
    html = read(INDEX)
    bundle = _bundle()
    assert RELEASES in html or RELEASES in bundle
    assert ".dmg" in bundle.lower() or "dmg" in html.lower()
    assert BREW_TAP in bundle
    assert BREW_INSTALL in bundle
    noble = read("web/shell/noble.html")
    assert RELEASES in noble
    assert BREW_TAP in noble
    assert BREW_INSTALL in noble


def test_classic_cozy_style_and_no_crazy_castle_leftovers() -> None:
    html = read(INDEX)
    css_path = WEB / "css" / "play.css"
    assert css_path.is_file()
    css = css_path.read_text(encoding="utf-8")
    for token in ("#1B3342", "#F2CF7E", "#8B5A3C", "#FBF5F0", "Zilla Slab", "Outfit"):
        assert token in html or token in css
    for path in _web_text_files():
        text = path.read_text(encoding="utf-8", errors="ignore").lower()
        for needle in FORBIDDEN:
            assert needle not in text, f"{path.relative_to(ROOT)} contains {needle!r}"


def test_web_js_files_are_present_for_syntax_checks() -> None:
    js_files = sorted((WEB / "js").glob("*.js"))
    assert js_files, "expected playable JS under web/js"
    names = {path.name for path in js_files}
    assert "app.js" in names
    html = read(INDEX)
    for path in js_files:
        assert path.name in html
        src = path.read_text(encoding="utf-8")
        assert "Crazy Castle" not in src
        # Basic parse: files must be non-empty modules or scripts.
        assert len(src.strip()) > 40
    # Cache-bust query is attached to every playable script tag.
    scripts = re.findall(r'<script[^>]+src="([^"]+)"', html)
    playable = [src for src in scripts if src.startswith("js/")]
    assert playable
    assert all(CACHE_BUST in src for src in playable)


def test_walking_brewer_npcs_controls_and_cozy_palette() -> None:
    html = read(INDEX)
    bundle = _bundle()
    css = (WEB / "css" / "play.css").read_text(encoding="utf-8")
    assert "?v=8" in html
    assert 'id="touch-pad"' in html
    assert 'id="touch-e"' in html
    assert "player" in bundle
    assert "freshPlayer" in bundle or "state.player" in bundle
    assert "WALK_SPEED" in bundle or "walkTo" in bundle
    assert "ArrowRight" in bundle and "KeyD" in bundle
    assert "WASD" in bundle or "KeyW" in bundle
    assert "walkTo" in bundle
    assert "interactNearest" in bundle
    assert "[E] Mash In" in bundle
    assert "[E] Serve" in bundle
    assert "[E] Cross Hops" in bundle
    assert "npcs" in bundle
    assert "Dr. Aris Thorne" in bundle
    assert "phase" in bundle and "celebrate" in bundle
    assert "T1" in bundle and "T4" in bundle and "B1" in bundle and "B2" in bundle
    for token in ("#C77A47", "#E0A03A", "#7A4A2C", "#F3E2C4", "#24382C", "copper", "oak", "lantern"):
        assert token in bundle or token in css
    assert "assets/floors/wood.png" in bundle
    assert "assets/stations/brewhouse.png" in bundle
    assert "fireflies" in bundle.lower() or "rgba(242, 207, 126" in bundle
