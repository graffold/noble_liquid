"""Headless browser soak of the exported Noble Liquid web build.

Skipped when web/build is missing so CI can stay Godot-free. After
`./web/export_web.sh`, this walks ladders, warp doors, and the new verbs.
"""

from __future__ import annotations

import threading
import time
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "web" / "build"
FLOOR_Y = {"stage": 200.0, "taproom": 430.0, "cellar": 680.0}

pytest.importorskip("playwright.sync_api")
from playwright.sync_api import sync_playwright  # noqa: E402


def _build_ready() -> bool:
    return (BUILD / "index.html").is_file() and (BUILD / "index.wasm").is_file()


pytestmark = pytest.mark.skipif(not _build_ready(), reason="web/build export missing")


class _Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(BUILD), **kwargs)

    def log_message(self, format, *args):
        return

    def end_headers(self):
        if self.path.endswith(".wasm"):
            self.send_header("Content-Type", "application/wasm")
        super().end_headers()


def _serve() -> tuple[ThreadingHTTPServer, int]:
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), _Handler)
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    return httpd, httpd.server_address[1]


def _maybe_decode_wasm() -> None:
    wasm = BUILD / "index.wasm"
    raw = wasm.read_bytes()
    if raw[:4] == b"\x00asm":
        return
    import brotli

    wasm.write_bytes(brotli.decompress(raw))


def _state(page) -> dict:
    return page.evaluate("() => window.NobleLiquid || {}")


def _wait_ready(page, timeout: float = 25.0) -> dict:
    deadline = time.time() + timeout
    while time.time() < deadline:
        st = _state(page)
        if st.get("ready"):
            return st
        time.sleep(0.08)
    raise AssertionError("Noble Liquid never published a ready state")


def _hold(page, key: str, seconds: float) -> None:
    page.keyboard.down(key)
    time.sleep(seconds)
    page.keyboard.up(key)


def _assert_sane(st: dict, errors: list[str]) -> None:
    y = float(st.get("y") or 0)
    x = float(st.get("x") or 0)
    assert 40.0 <= x <= 1240.0, f"x escaped the building: {st}"
    if st.get("on_ladder"):
        assert 190.0 <= y <= 690.0, f"ladder y out of range: {st}"
        return
    nearest = min(abs(y - fy) for fy in FLOOR_Y.values())
    assert nearest <= 3.0, f"brewer left a floor without a ladder: {st}"
    assert not errors, errors


def _climb_until_floor(page, key: str, floor_y: float, timeout: float = 3.0) -> dict:
    deadline = time.time() + timeout
    page.keyboard.down(key)
    try:
        while time.time() < deadline:
            st = _state(page)
            y = float(st.get("y") or 0)
            if abs(y - floor_y) <= 20.0:
                return st
            if key == "s" and y >= floor_y:
                return st
            if key == "w" and y <= floor_y:
                return st
            time.sleep(0.05)
    finally:
        page.keyboard.up(key)
    return _state(page)


def _walk_to_x(page, target: float, timeout: float = 4.0) -> dict:
    deadline = time.time() + timeout
    while time.time() < deadline:
        st = _state(page)
        x = float(st.get("x") or 0)
        if abs(x - target) <= 18.0:
            return st
        _hold(page, "a" if x > target else "d", 0.12)
    return _state(page)


@pytest.fixture(scope="module")
def game_page():
    _maybe_decode_wasm()
    httpd, port = _serve()
    errors: list[str] = []
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True, args=["--use-gl=swiftshader", "--ignore-gpu-blocklist"])
        page = browser.new_page(viewport={"width": 1280, "height": 720})
        page.on("pageerror", lambda err: errors.append(str(err)))
        page.goto(f"http://127.0.0.1:{port}/index.html", wait_until="load")
        _wait_ready(page)
        page.errors = errors  # type: ignore[attr-defined]
        page.port = port  # type: ignore[attr-defined]
        yield page
        browser.close()
    httpd.shutdown()


def test_ladder_climb_dismount_and_floors(game_page) -> None:
    page = game_page
    page.keyboard.press("e")
    time.sleep(0.2)
    hide = page.locator("#dialog-toggle")
    if hide.count() and hide.is_visible():
        hide.click()
        time.sleep(0.1)
    x0 = float(_state(page).get("x") or 0)
    _hold(page, "d", 0.35)
    x1 = float(_state(page).get("x") or 0)
    assert abs(x1 - x0) > 10, "keyboard died after dialog chrome"

    st = _walk_to_x(page, 70.0, timeout=5.0)
    assert abs(float(st["x"]) - 70.0) <= 36.0, st
    # Grab from a forgiving offset, then climb to the stage.
    _hold(page, "d", 0.08)
    st = _climb_until_floor(page, "w", 200.0)
    _assert_sane(st, page.errors)
    assert st.get("on_ladder") or abs(float(st["y"]) - 200.0) <= 4.0, st

    # Mid-ladder Left/Right must not dump the brewer into the gap.
    if st.get("on_ladder") and abs(float(st["y"]) - 200.0) > 30:
        y_mid = float(st["y"])
        _hold(page, "d", 0.2)
        mid = _state(page)
        assert mid.get("on_ladder"), mid
        assert abs(float(mid["y"]) - y_mid) < 40.0, mid
        st = _climb_until_floor(page, "w", 200.0)

    _hold(page, "d", 0.28)
    time.sleep(0.12)
    st = _state(page)
    _assert_sane(st, page.errors)
    assert abs(float(st["y"]) - 200.0) <= 3.0, f"stage dismount failed: {st}"
    assert not st.get("on_ladder")

    st = _walk_to_x(page, 70.0)
    st = _climb_until_floor(page, "s", 430.0)
    if st.get("on_ladder"):
        _hold(page, "a", 0.28)
    time.sleep(0.12)
    st = _state(page)
    _assert_sane(st, page.errors)
    assert abs(float(st["y"]) - 430.0) <= 4.0, st

    st = _walk_to_x(page, 70.0)
    st = _climb_until_floor(page, "s", 680.0)
    if st.get("on_ladder"):
        _hold(page, "d", 0.28)
    time.sleep(0.12)
    st = _state(page)
    _assert_sane(st, page.errors)
    assert abs(float(st["y"]) - 680.0) <= 4.0, st

    st = _walk_to_x(page, 1210.0, timeout=6.0)
    st = _climb_until_floor(page, "w", 430.0)
    if st.get("on_ladder"):
        _hold(page, "a", 0.28)
    time.sleep(0.12)
    st = _state(page)
    _assert_sane(st, page.errors)
    assert abs(float(st["y"]) - 430.0) <= 4.0, st


def test_warp_door_enters_on_up(game_page) -> None:
    page = game_page
    page.goto(f"http://127.0.0.1:{page.port}/index.html?shot=day", wait_until="load")
    _wait_ready(page)
    time.sleep(0.25)
    st = _walk_to_x(page, 260.0, timeout=3.0)
    floor_before = st.get("room")
    _hold(page, "a", 0.35)
    time.sleep(0.2)
    walked = _state(page)
    assert walked.get("room") == floor_before or walked.get("transitioning"), walked
    _walk_to_x(page, 260.0)
    page.keyboard.press("w")
    time.sleep(0.45)
    st = _state(page)
    _assert_sane(st, page.errors)
    assert st.get("room") != floor_before or st.get("transitioning"), f"Up did not enter warp door: {st}"


def test_mash_pour_slide_keg_and_micros(game_page) -> None:
    page = game_page
    page.goto(f"http://127.0.0.1:{page.port}/index.html?shot=day", wait_until="load")
    _wait_ready(page)
    time.sleep(0.2)
    page.keyboard.press("e")
    time.sleep(0.15)
    st = _state(page)
    assert st.get("micro") == "mash", st
    for _ in range(10):
        page.keyboard.press("a")
        time.sleep(0.05)
        page.keyboard.press("d")
        time.sleep(0.05)
    deadline = time.time() + 1.6
    while time.time() < deadline:
        page.keyboard.press(" ")
        time.sleep(0.08)
        if not _state(page).get("micro"):
            break
    st = _state(page)
    assert st.get("micro") in ("", None), st
    _assert_sane(st, page.errors)

    page.goto(f"http://127.0.0.1:{page.port}/index.html?shot=pour", wait_until="load")
    _wait_ready(page)
    time.sleep(0.2)
    page.keyboard.down(" ")
    for _ in range(6):
        time.sleep(0.12)
        page.keyboard.press("Shift")
    page.keyboard.up(" ")
    time.sleep(0.35)
    st = _state(page)
    assert st.get("holding_pint") or st.get("micro") in ("", None, "pour"), st

    page.goto(f"http://127.0.0.1:{page.port}/index.html?shot=slide", wait_until="load")
    _wait_ready(page)
    time.sleep(0.25)
    assert _state(page).get("holding_pint")
    page.keyboard.press("Shift")
    time.sleep(0.7)
    st = _state(page)
    assert not st.get("holding_pint"), st
    _assert_sane(st, page.errors)

    page.goto(f"http://127.0.0.1:{page.port}/index.html?shot=keg", wait_until="load")
    _wait_ready(page)
    time.sleep(0.25)
    _walk_to_x(page, 960.0, timeout=3.0)
    page.keyboard.press("Shift")
    time.sleep(0.3)
    st = _state(page)
    _assert_sane(st, page.errors)

    page.goto(f"http://127.0.0.1:{page.port}/index.html?shot=pizza", wait_until="load")
    _wait_ready(page)
    time.sleep(0.2)
    assert _state(page).get("micro") == "pizza"
    _hold(page, "d", 0.2)
    _hold(page, "a", 0.2)
    time.sleep(0.8)
    page.keyboard.press(" ")
    time.sleep(0.2)
    assert _state(page).get("micro") in ("", None)

    page.goto(f"http://127.0.0.1:{page.port}/index.html?shot=sound", wait_until="load")
    _wait_ready(page)
    time.sleep(0.2)
    st = _state(page)
    assert st.get("micro") == "sound"
    seq = st.get("sound_seq") or ["a", "b", "1"]
    keymap = {"a": " ", "b": "Shift", "1": "1", "2": "2"}
    for note in seq:
        page.keyboard.press(keymap.get(str(note), " "))
        time.sleep(0.08)
    time.sleep(0.2)
    st = _state(page)
    assert st.get("micro") in ("", None), st
    assert page.errors == []
