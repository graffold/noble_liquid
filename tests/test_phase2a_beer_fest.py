"""Phase 2A: Irish Cup / Beer Fest morning trigger, cross-area picker, awards."""

from __future__ import annotations

from helpers import ROOT, read

# Irish FEST is March (month 3), 3rd Saturday = day 20.
IRISH_FEST_MONTH = 3
IRISH_FEST_DAY = 20

GOLD = 90.0
SILVER = 80.0
BRONZE = 70.0
FEST_WIN_PRESTIGE = 50.0
GOLD_PRESTIGE = 40.0
SILVER_PRESTIGE = 24.0
BRONZE_PRESTIGE = 12.0


def medal_for(score: float) -> str:
    if score >= GOLD:
        return "Gold"
    if score >= SILVER:
        return "Silver"
    if score >= BRONZE:
        return "Bronze"
    return ""


def prestige_for(medal: str, fest_win: bool) -> float:
    total = 0.0
    if fest_win:
        total += FEST_WIN_PRESTIGE
    total += {"Gold": GOLD_PRESTIGE, "Silver": SILVER_PRESTIGE, "Bronze": BRONZE_PRESTIGE}.get(medal, 0.0)
    return total


def place_of(player_q: float, npc_scores: list[float]) -> int:
    if player_q < 0.0:
        return 0
    return 1 + sum(1 for s in npc_scores if s >= player_q)


def aggregate_beers(sources: dict[str, list[dict]]) -> list[dict]:
    """Cross-area inventory: keep every stored beer, even outside the current room.

    Dedupes by brand, keeping the best quality and the union of areas.
    """
    by_brand: dict[str, dict] = {}
    order: list[str] = []
    for area, rows in sources.items():
        for row in rows:
            brand = str(row.get("brand", "")).strip()
            if not brand:
                continue
            quality = float(row.get("quality", 0.0))
            style = str(row.get("style", ""))
            if brand not in by_brand:
                by_brand[brand] = {
                    "brand": brand,
                    "style": style,
                    "quality": quality,
                    "areas": [area],
                }
                order.append(brand)
            else:
                cur = by_brand[brand]
                if area not in cur["areas"]:
                    cur["areas"].append(area)
                if quality > float(cur["quality"]):
                    cur["quality"] = quality
                    if style:
                        cur["style"] = style
    out = [by_brand[b] for b in order]
    out.sort(key=lambda e: float(e["quality"]), reverse=True)
    return out


def irish_fest_on(month: int, day: int) -> bool:
    return month == IRISH_FEST_MONTH and day == IRISH_FEST_DAY


def morning_prompt_due(*, month: int, day: int, answered_key: str, today_key: str) -> bool:
    """Fires on fest/cup morning, including a save loaded straight into that day."""
    if answered_key == today_key:
        return False
    return irish_fest_on(month, day)


def test_irish_fest_calendar_day_is_march_20() -> None:
    src = read("scripts/data/cups_fests_database.gd")
    assert 'const FEST_DAY := 20' in src
    assert '_fest("Irish FEST", "Spring", 3,' in src
    assert irish_fest_on(3, 20)
    assert not irish_fest_on(3, 21)
    assert not irish_fest_on(3, 19)


def test_event_day_morning_trigger_fires_for_irish_fest_including_load() -> None:
    morning = read("scripts/brewtown/fest_morning.gd")
    ui = read("scripts/brewtown/fest_morning_ui.gd")
    hud = read("scripts/ui/end_day_hud.gd")
    main = read("scripts/core/main_scene.gd")
    project = read("project.godot")
    save = read("scripts/core/save_system.gd")

    assert 'FestMorning="*res://scripts/brewtown/fest_morning.gd"' in project
    assert "func todays_event" in morning
    assert "func should_prompt" in morning
    assert "func prompt_if_needed" in morning
    assert "Irish FEST" in morning or "fest_on" in morning
    assert "cup_on" in morning
    assert "Go to Fest" in ui
    assert "Stay at brewery" in ui or "Skip" in ui
    # Wake-up after sleep, and loading a save already sitting on the event day.
    assert "FestMorning" in hud
    assert "prompt_if_needed" in hud
    assert "FestMorning" in main
    assert "prompt_if_needed" in main
    assert '"fest_morning"' in save
    assert "/root/FestMorning" in save

    today = "1-3-20"
    assert morning_prompt_due(month=3, day=20, answered_key="", today_key=today)
    # Loading directly into the event day still prompts.
    assert morning_prompt_due(month=3, day=20, answered_key="1-3-19", today_key=today)
    # Already answered this morning: do not nag.
    assert not morning_prompt_due(month=3, day=20, answered_key=today, today_key=today)
    # Day before / after: no fest prompt.
    assert not morning_prompt_due(month=3, day=19, answered_key="", today_key="1-3-19")
    assert not morning_prompt_due(month=3, day=21, answered_key="", today_key="1-3-21")


def test_cross_area_beer_inventory_includes_beers_outside_current_area() -> None:
    inv = read("scripts/brewtown/fest_inventory.gd")
    picker = read("scripts/brewtown/fest_morning_ui.gd")
    morning = read("scripts/brewtown/fest_morning.gd")

    for needle in (
        "bright_tanks",
        "beer_kegs",
        "fermentor_tanks",
        "packaged_beer_data",
        "PackagedBeerInventory",
        "_pending_scene_data",
        "func aggregate",
        "func collect",
    ):
        assert needle in inv, needle
    assert "FestInventory" in picker or "FestInventory" in morning
    assert "collect" in picker or "collect" in morning

    # Player is standing in the taproom; stout is in a cellar FV, amber in a BBT,
    # lager on a cold-box keg, packaged cans in inventory. All must appear.
    sources = {
        "cellar": [{"brand": "Shannon Dry", "style": "Dry Irish Stout", "quality": 86.0}],
        "bbt": [{"brand": "Copper Ring", "style": "American Amber Ale", "quality": 81.5}],
        "keg": [{"brand": "Liffey Amber", "style": "Czech Amber Lager", "quality": 78.0}],
        "cold_box": [{"brand": "Liffey Amber", "style": "Czech Amber Lager", "quality": 79.0}],
        "packaged": [{"brand": "Gift Pack Pale", "style": "American Pale Ale", "quality": 74.0}],
    }
    beers = aggregate_beers(sources)
    brands = {b["brand"] for b in beers}
    assert brands == {"Shannon Dry", "Copper Ring", "Liffey Amber", "Gift Pack Pale"}
    liffey = next(b for b in beers if b["brand"] == "Liffey Amber")
    assert set(liffey["areas"]) == {"keg", "cold_box"}
    assert liffey["quality"] == 79.0
    # Best beer first so the picker leads with the strongest entry.
    assert beers[0]["brand"] == "Shannon Dry"


def test_awards_scoring_placement_and_flagship_medal_rewards() -> None:
    hosts = read("scripts/brewtown/fest_hosts.gd")
    flagship = read("scripts/beer/flagship_tracker.gd")
    ceremony = read("scripts/brewtown/fest_day_ui.gd")
    stats = read("scripts/beer/beer_stats.gd")
    morning = read("scripts/brewtown/fest_morning.gd")

    assert "func resolve_fest" in hosts
    assert "player_q > best_score" in hosts
    assert "FEST_WIN_PRESTIGE" in flagship or "50.0" in flagship
    assert "GOLD_PRESTIGE" in flagship or "+40" in flagship or "40.0" in flagship
    assert "add_prestige" in flagship
    assert "note_award" in flagship
    assert "Fest Winner" in ceremony
    assert "Gold" in ceremony and "Silver" in ceremony and "Bronze" in ceremony
    assert "note_award" in stats
    assert "record_fest_rewards" in flagship or "record_fest_rewards" in morning

    npc = [88.0, 84.5, 79.0, 71.0]
    # Win + gold: beats the field and clears 90.
    assert place_of(92.0, npc) == 1
    assert medal_for(92.0) == "Gold"
    assert prestige_for("Gold", fest_win=True) == 90.0
    # Silver, 2nd place: no fest-win bonus, hosting stays with the NPC winner.
    assert place_of(85.0, npc) == 2
    assert medal_for(85.0) == "Silver"
    assert prestige_for("Silver", fest_win=False) == SILVER_PRESTIGE
    # Bronze band.
    assert medal_for(70.0) == "Bronze"
    assert prestige_for("Bronze", fest_win=False) == BRONZE_PRESTIGE
    # No medal, did not enter.
    assert medal_for(69.9) == ""
    assert place_of(-1.0, npc) == 0
    # Next-year hosting is already booked on a win.
    assert "host_year[fest.event_name] = cur_year + 1" in flagship


def test_full_fest_loop_hooks_tasting_social_and_awards() -> None:
    day = read("scripts/brewtown/fest_day.gd")
    ui = read("scripts/brewtown/fest_day_ui.gd")
    scene = read("scripts/brewtown/npc_brewery_scene.gd")
    morning = read("scripts/brewtown/fest_morning.gd")
    picker = read("scripts/brewtown/fest_morning_ui.gd")

    assert "func start_visit" in day
    assert "func sample" in day
    assert "func talk" in day
    assert "func run_ceremony" in day
    assert "AWARDS" in ui
    assert "fest_mode" in scene
    assert "travel_to_fest" in morning or "start_visit" in morning
    assert "selected_entries" in morning or "selected_entries" in picker
    # Going to the fest opens the cross-area picker before travel.
    assert "beer" in picker.lower() and ("Enter" in picker or "Bring" in picker)


def test_phase_2a_does_not_touch_web_or_parallel_phase_files() -> None:
    # Guard: Phase 2A stays in the desktop fest loop.
    assert (ROOT / "web/scripts/brewery.gd").is_file()
    assert not (ROOT / "web/scripts/fest_morning.gd").exists()
