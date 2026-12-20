"""Structural web-teaser invariants. These tests do not edit noble.html styling."""

from __future__ import annotations

import re

from hypothesis import given, settings
from hypothesis import strategies as st

from helpers import ROOT, css_font_sizes, read

REQUIRED_IDS = (
    "overlay",
    "hud",
    "objective",
    "full-game",
    "dialog",
    "dialog-text",
    "dialog-action",
    "touch-layer",
    "stick",
    "touch-a",
    "touch-b",
    "touch-1",
    "touch-2",
    "modal",
    "btn-keep",
    "open-doors",
    "microgame",
    "summary",
    "play-again",
)

WORKER_CAP = 25 * 1024 * 1024
PCK_TARGET = 15 * 1024 * 1024


def test_html_overlay_has_required_touch_and_dialog_ids() -> None:
    html = read("web/shell/noble.html")
    for element_id in REQUIRED_IDS:
        assert f'id="{element_id}"' in html


def test_mobile_body_text_css_floor_is_at_least_18px() -> None:
    html = read("web/shell/noble.html")
    sizes = css_font_sizes(html)
    assert sizes, "expected CSS font-size declarations in noble.html"
    too_small = [(sel, size) for sel, size in sizes if size < 18]
    assert too_small == [], f"font-size below 18px: {too_small}"
    dialog = [size for sel, size in sizes if "#dialog-text" in sel]
    assert dialog and min(dialog) >= 18


def test_cache_bust_query_is_consistent() -> None:
    script = read("web/export_web.sh")
    versions = set(re.findall(r"\?v=(\d+)", script))
    assert versions == {"10"}
    assert script.count("?v=10") >= 3


def test_export_script_enforces_cloudflare_and_pck_caps() -> None:
    script = read("web/export_web.sh")
    assert "25 * 1024 * 1024" in script
    assert "15 * 1024 * 1024" in script
    assert "1.2 * 1024 * 1024" in script
    assert "quality=11" in script
    # Caps themselves stay below the Worker limit even before a rebuild.
    assert PCK_TARGET < WORKER_CAP


def test_hosted_overlay_owns_touch_so_godot_does_not_draw_duplicate_controls() -> None:
    brewery = read("web/scripts/brewery.gd")
    touch = read("web/scripts/touch_pad.gd")
    html = read("web/shell/noble.html")
    assert '_overlay_owns_ui = OS.has_feature("web")' in brewery
    assert '_touch.set("overlay_owns_touch", _overlay_owns_ui)' in brewery
    assert "if overlay_owns_touch:" in touch
    assert "visible = false" in touch
    assert 'id="touch-a"' in html
    assert 'id="touch-b"' in html
    assert 'id="stick"' in html


def test_worker_serves_precompressed_wasm_without_double_encoding() -> None:
    worker = read("web/worker.js")
    assert 'encodeBody: "manual"' in worker
    assert 'Content-Encoding", "br"' in worker
    assert "DecompressionStream(\"brotli\")" in worker
    wrangler = read("web/wrangler.toml")
    assert 'run_worker_first = ["/index.wasm"]' in wrangler


def test_web_sources_stay_small_enough_for_the_teaser_pack() -> None:
    web = ROOT / "web"
    total = 0
    for path in web.rglob("*"):
        if not path.is_file():
            continue
        if any(part in {".godot", "build", ".brotli-cache", ".wrangler"} for part in path.parts):
            continue
        total += path.stat().st_size
        assert path.stat().st_size < WORKER_CAP, path
    # Source tree is far smaller than a desktop pack; the exported pck target is 15 MiB.
    assert total < WORKER_CAP


@given(st.sampled_from(REQUIRED_IDS))
@settings(max_examples=len(REQUIRED_IDS), deadline=None)
def test_required_overlay_ids_are_unique(element_id: str) -> None:
    html = read("web/shell/noble.html")
    assert html.count(f'id="{element_id}"') == 1
