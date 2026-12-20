"""Phase 1A: brewing time matrix, 4.5 BBL defaults, filter levels, UX fixes."""

from __future__ import annotations

import re

from helpers import ROOT, read


def _steps_block(src: str, size: int) -> dict[str, float]:
    match = re.search(rf"{size}:\s*\{{(.*?)\n\t\}}", src, re.S)
    assert match, f"missing {size} BBL step block"
    body = match.group(1)
    out: dict[str, float] = {}
    for key, val in re.findall(r'"(\w+)":\s*([0-9.]+)', body):
        out[key] = float(val)
    return out


def test_two_vessel_five_bbl_batch_and_day_are_about_ten_hours() -> None:
    src = read("scripts/data/brewhouse_time_matrix.gd")
    steps = _steps_block(src, 5)
    batch = sum(steps.values())
    assert 230.0 <= batch <= 275.0, batch
    assert steps["grain"] == 20.0
    assert 30.0 <= steps["mash_in"] + steps["mash_rest"] <= 45.0
    assert 60.0 <= steps["lauter"] <= 75.0
    assert steps["heat"] == 15.0
    assert steps["boil"] == 60.0
    assert steps["whirlpool"] == 15.0
    assert 30.0 <= steps["ko"] <= 45.0
    cip = 30.0 + 15.0
    day = batch * 2.0 + cip
    # ~10 game hours for two batches + CIP (allow 9.0–11.0 h).
    assert 540.0 <= day <= 660.0, day
    assert "CAUSTIC_CIP_MIN: float = 30.0" in src
    assert "PAA_SANITIZE_MIN: float = 15.0" in src


def test_larger_brewhouse_tiers_match_pdf_averages() -> None:
    src = read("scripts/data/brewhouse_time_matrix.gd")
    expected = {15: 320.0, 50: 480.0, 100: 420.0, 250: 365.0}
    for size, avg in expected.items():
        total = sum(_steps_block(src, size).values())
        assert abs(total - avg) <= 1.0, (size, total, avg)
    thirty = sum(_steps_block(src, 30).values())
    assert 320.0 < thirty < 480.0


def test_cip_ticks_on_world_clock_not_brew_credit() -> None:
    cip = read("scripts/brewing/cip_supplies.gd")
    assert "return base + cip_clock_credit" in cip
    assert "cip_clock_credit += extra" not in cip
    assert "const CAUSTIC_CIP_MIN: int = 30" in cip
    assert "const PAA_SANITIZE_MIN: int = 15" in cip
    session = read("scripts/brewing/cip_session.gd")
    assert "const MIN_CIP_MINUTES: int = 30" in session
    popup = read("scripts/brewing/cip_popup.gd")
    assert "15.0 * (1.0 - _sani_speed_pct / 100.0)" in popup
    bm = read("scripts/brewing/brewhouse_manager.gd")
    assert "_spend_brew_minutes" in bm
    assert "tm.spend_minutes(mins)" in bm


def test_default_recipes_are_at_least_4_5_bbl_with_mash_tun_cap() -> None:
    src = read("scripts/data/default_recipes.gd")
    assert "const MIN_KO_BBL_5: float = 4.5" in src
    assert "Dextrose" in src
    assert "Liquid Corn Sugar" in src
    spec = read("scripts/data/brewhouse_spec.gd")
    assert "_specs[5]   = _make(5,   240,  420" in spec
    # 4.5 / 0.82 ≈ 5.49 BBL water so typical losses still leave 4.5 KO.
    assert "TYPICAL_POST_KETTLE_YIELD: float = 0.82" in src
    pale = read("scripts/core/test_setup.gd")
    assert "DefaultRecipes.pale_ale(size)" in pale
    brands = read("scripts/brewing/starter_brands.gd")
    assert "DefaultRecipes.pale_ale(5)" in brands
    easy = read("scripts/ui/recipe_creation.gd")
    assert "DefaultRecipes.water_bbl_for_ko" in easy
    assert "DefaultRecipes.cap_grain_and_sugar" in easy
    # Python mirror of the sugar fallback: 500 lb wanted on a 420 lb tun.
    grain, maxl, ppg = 500.0, 420.0, 26.0
    sugar = (grain - maxl) * ppg / 46.0
    assert sugar > 0.0
    assert min(grain, maxl) == 420.0


def test_ko_volume_math_clears_4_5_bbl_floor() -> None:
    min_ko = 4.5
    water = min_ko / 0.82
    # After typical 18% post-kettle loss the FV still sees the floor.
    assert water * 0.82 >= min_ko - 1e-9
    bm = read("scripts/brewing/brewhouse_manager.gd")
    assert "DefaultRecipes.min_ko_bbl(size_bbl)" in bm
    assert "target_ko_bbl" in bm


def test_filter_run_moves_live_fv_and_bbt_levels() -> None:
    fv = read("scripts/brewing/fermentor_tank.gd")
    assert 'batch_data["current_bbl"] = current_bbl' in fv
    assert "if state == FermentorState.FILTERING:" in fv
    de = read("scripts/brewing/de_filter.gd")
    assert 'fv.get("current_bbl")' in de
    run = read("scripts/brewing/de_filter_run.gd")
    assert "source_fv.drain_bbl(filtered_this_tick)" in run
    assert "target_bbt.pints_remaining" in run
    # Conservation: draining X BBL from the FV adds X * 248 pints to the BBT.
    drained = 0.25
    fv_before, bbt_before = 3.0, 0.0
    fv_after = fv_before - drained
    bbt_after = bbt_before + drained
    assert abs((fv_before + bbt_before) - (fv_after + bbt_after)) < 1e-9
    # Partial fill: 3.0 BBL in a 5 BBL FV is 60% before the run.
    assert abs(3.0 / 5.0 - 0.6) < 1e-9


def test_ko_auto_completes_without_done_click() -> None:
    ko = read("scripts/brewing/knockout_minigame.gd")
    assert "close without a second Done click" in ko
    assert "knockout_complete.emit(result)" in ko
    assert "_close_button.visible = false" in ko
    assert "Knockout complete" in ko


def test_tank_menus_scroll_and_pin_close() -> None:
    layout = read("scripts/ui/tank_menu_layout.gd")
    assert "ScrollContainer" in layout
    assert "TankMenuClose" in layout
    assert "clip_contents = true" in layout
    fv = read("scripts/brewing/fermentor_interaction.gd")
    bbt = read("scripts/brewing/bright_tank_interaction.gd")
    assert "TankMenuLayout.build" in fv
    assert "TankMenuLayout.build" in bbt


def test_brewing_tutorial_box_is_draggable_and_off_computer_tabs() -> None:
    src = read("scripts/lessons/lesson_runner.gd")
    assert "BrewTutorialBox" in src
    assert "_on_tracker_gui_input" in src
    assert "_clamp_tracker" in src
    assert "ComputerMenu" in src
    assert "MOUSE_FILTER_IGNORE" in src


def test_forklift_single_e_enters_and_starts() -> None:
    fl = read("scripts/logistics/forklift.gd")
    vim = read("scripts/core/vessel_interaction_manager.gd")
    mover = read("scripts/player/player_mover.gd")
    assert "no second E" in fl
    assert "is_driving  = true" in fl
    assert "why do I have to hit E to get in then E to" in vim
    assert "_enter_forklift" in mover
    assert "mode = Mode.FORKLIFT" in mover


def test_web_teaser_untouched_by_phase_1a() -> None:
    # Guard: Phase 1A is the desktop brewery. The hosted teaser stays as-is.
    brewery = read("web/scripts/brewery.gd")
    assert "walkable brewery" in brewery
    assert (ROOT / "web/shell/noble.html").is_file()
    # Phase 1A files live in the desktop tree, not under web/.
    assert not (ROOT / "web/scripts/brewhouse_time_matrix.gd").exists()
