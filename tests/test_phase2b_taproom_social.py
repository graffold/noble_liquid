"""Phase 2B: taproom patron focus, comment log, and escalating catty social media."""

from __future__ import annotations

import re
from dataclasses import dataclass, field

from helpers import ROOT, read


# ── Spec algorithms (must match the GDScript helpers) ─────────────────────────

TIER_AT = (0, 3, 6, 10)


def remaining_patience(timer: float, max_patience: float) -> float:
    return max(max_patience - timer, 0.0)


def sort_by_urgency(rows: list[dict]) -> list[dict]:
    return sorted(rows, key=lambda r: (float(r["remain"]), int(r["id"])))


def wrap_index(index: int, count: int, delta: int) -> int:
    if count <= 0:
        return -1
    if index < 0:
        return 0 if delta >= 0 else count - 1
    return (index + delta) % count


def tier_for_count(count: int) -> int:
    n = max(count, 0)
    tier = 0
    for i, threshold in enumerate(TIER_AT):
        if n >= threshold:
            tier = i
    return min(tier, 3)


@dataclass
class CommentLog:
    entries: list[dict] = field(default_factory=list)
    seq: int = 0

    def append_comment(self, who: str, text: str) -> int:
        self.seq += 1
        self.entries.append({"id": self.seq, "who": who, "text": text, "crossed": False})
        return self.seq

    def cross_off(self, entry_id: int) -> bool:
        for entry in self.entries:
            if entry["id"] == entry_id:
                entry["crossed"] = True
                return True
        return False

    def unread_count(self) -> int:
        return sum(1 for entry in self.entries if not entry["crossed"])


def _parse_tier_at(src: str) -> tuple[int, ...]:
    match = re.search(r"const TIER_AT := \[([^\]]+)\]", src)
    assert match, "Cattiness.TIER_AT missing"
    return tuple(int(part.strip()) for part in match.group(1).split(","))


# ── Patron dropdown urgency + D-pad wrap ──────────────────────────────────────

def test_patron_dropdown_sorts_most_urgent_remaining_patience_first() -> None:
    rows = [
        {"id": 1, "remain": remaining_patience(20.0, 180.0), "badge": "T2"},
        {"id": 2, "remain": remaining_patience(170.0, 180.0), "badge": "T1"},
        {"id": 3, "remain": remaining_patience(90.0, 180.0), "badge": "B1"},
    ]
    ordered = sort_by_urgency(rows)
    assert [r["id"] for r in ordered] == [2, 3, 1]
    assert ordered[0]["remain"] < ordered[1]["remain"] < ordered[2]["remain"]

    focus = read("scripts/taproom/patron_focus.gd")
    hud = read("scripts/taproom/order_tickets_hud.gd")
    assert "static func sort_by_urgency" in focus
    assert "return a_remain < b_remain" in focus
    assert "PatronFocus.sort_by_urgency" in hud
    assert "remaining_patience" in hud
    assert "table_badge" in focus
    assert "seat_badge" in hud
    assert "patience_bar_color" in hud


def test_dpad_index_wrap_and_first_press_focus() -> None:
    assert wrap_index(-1, 0, 1) == -1
    assert wrap_index(-1, 3, 1) == 0
    assert wrap_index(-1, 3, -1) == 2
    assert wrap_index(0, 3, -1) == 2
    assert wrap_index(2, 3, 1) == 0
    assert wrap_index(1, 3, 1) == 2
    # Cycle a full loop and land back on the start.
    idx = 0
    for _ in range(3):
        idx = wrap_index(idx, 3, 1)
    assert idx == 0

    focus = read("scripts/taproom/patron_focus.gd")
    hud = read("scripts/taproom/order_tickets_hud.gd")
    assert "static func wrap_index" in focus
    assert "return posmod(index + delta, count)" in focus
    assert "PatronFocus.wrap_index" in hud
    assert "JOY_BUTTON_DPAD_UP" in hud
    assert "JOY_BUTTON_DPAD_DOWN" in hud
    assert "JOY_BUTTON_LEFT_SHOULDER" in hud
    assert "JOY_BUTTON_RIGHT_SHOULDER" in hud
    highlight = read("scripts/taproom/patron_highlight.gd")
    assert "draw_arc" in highlight
    assert "draw_colored_polygon" in highlight
    assert "DIM_ALPHA" in highlight


def test_shared_table_badges_are_assigned_on_spawn() -> None:
    spawner = read("scripts/taproom/customer_spawner.gd")
    customer = read("scripts/taproom/customer_base.gd")
    assert "_assign_seat_badge" in spawner
    assert 'return "T%d"' in spawner
    assert 'return "B%d"' in spawner
    assert "func set_seat_badge" in customer
    assert "func remaining_patience" in customer


# ── Comment log append + cross-off ────────────────────────────────────────────

def test_comment_log_appends_and_crosses_off() -> None:
    log = CommentLog()
    a = log.append_comment("T1 Regular", "Hazy IPA · Q82 · ★★★★☆ — Loved it.")
    b = log.append_comment("T1 Casual", "Hazy IPA · Q70 · ★★★☆☆ — It's fine, I guess.")
    c = log.append_comment("B2 Tourist", "Pilsner · Q40 · ★★☆☆☆ — Not happy with that pour.")
    assert [e["id"] for e in log.entries] == [a, b, c]
    assert log.unread_count() == 3
    assert log.cross_off(b) is True
    assert log.entries[1]["crossed"] is True
    assert log.entries[0]["crossed"] is False
    assert log.unread_count() == 2
    assert log.cross_off(99) is False

    state = read("scripts/taproom/comment_log_state.gd")
    ui = read("scripts/taproom/taproom_comment_log.gd")
    customer = read("scripts/taproom/customer_base.gd")
    scene = read("scripts/core/main_scene.gd")
    assert "func append_comment" in state
    assert "func cross_off" in state
    assert 'e["crossed"] = true' in state
    assert "toggle_cross" in ui
    assert "COMMENT LOG" in ui
    assert "taproom_comment_log" in ui
    assert "_log_serve_comment" in customer
    assert "append_comment" in customer
    assert "TaproomCommentLog" in scene


# ── Cattiness tier escalation ─────────────────────────────────────────────────

def test_cattiness_tiers_escalate_as_catty_count_increases() -> None:
    src = read("scripts/social/cattiness.gd")
    parsed = _parse_tier_at(src)
    assert parsed == TIER_AT

    assert tier_for_count(0) == 0
    assert tier_for_count(2) == 0
    assert tier_for_count(3) == 1
    assert tier_for_count(5) == 1
    assert tier_for_count(6) == 2
    assert tier_for_count(9) == 2
    assert tier_for_count(10) == 3
    assert tier_for_count(40) == 3

    # Later tiers must actually change the generated wording.
    mild = "Bold choice."
    snarky = "That's certainly a beer."
    spicy = "Imagine posting this unironically."
    unhinged = "Delete the brewery. We'll wait."
    assert mild in src and snarky in src and spicy in src and unhinged in src
    assert src.index(mild) < src.index(snarky) < src.index(spicy) < src.index(unhinged)

    feed = read("scripts/social/social_feed.gd")
    screen = read("scripts/ui/social_feed_screen.gd")
    assert "var catty_count: int = 0" in feed
    assert "Cattiness.pick_comment" in feed
    assert "Cattiness.reply_line" in feed
    assert "_note_catty()" in feed
    assert '"catty_count": catty_count' in feed
    assert "cattiness_tier" in feed
    assert "unhinged brewery beef" in screen


def test_phase_2b_does_not_touch_web_forest_or_beer_fest() -> None:
    # Guard: this slice is taproom + social only.
    assert (ROOT / "web/shell/noble.html").is_file()
    assert not (ROOT / "web/scripts/patron_focus.gd").exists()
    assert not (ROOT / "web/scripts/cattiness.gd").exists()
    forest = read("scripts/forest/forest_state.gd")
    fest = read("scripts/brewtown/fest_day.gd")
    assert "Cattiness" not in forest
    assert "TaproomCommentLog" not in fest
    assert "patron_focus" not in forest
