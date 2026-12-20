"""Quick Start + Fast / Medium / Detailed new-game setup flow."""

from __future__ import annotations

import json
import re

from helpers import ROOT, read

TITLE = "scripts/ui/title_screen.gd"
SETUP = "scripts/core/new_game_setup.gd"
TIER_PICKER = "scripts/ui/setup_tier_picker.gd"
MEDIUM = "scripts/ui/medium_setup_screen.gd"
SLOT_PICKER = "scripts/ui/slot_picker.gd"
MAIN = "scripts/core/main_scene.gd"
NAMING = "scripts/ui/brewery_naming_prompt.gd"
GAME_MANAGER = "scripts/core/game_manager.gd"
COMPUTER = "scripts/ui/computer_menu.gd"
SPRITES = "data/character_sprites.json"
SHAPES = "scripts/ui/livery/livery_shape_library.gd"

HAIR_IDS = {
    "bald", "buzz", "short", "long", "ponytail", "bun", "afro", "mohawk", "braids",
    "sidepart", "dreads", "bob", "pixie", "wavy", "highpony", "twintails", "spacebuns",
    "messy", "fade", "undercut", "curls", "receding", "locs", "lowpony", "looseknot",
}
HAT_IDS = {
    "none", "beanie", "flatcap", "brewcap", "hardhat", "bandana", "ushanka", "tophat",
    "pilgrim", "jester", "witch", "seedcap",
}
FACIAL_IDS = {"none", "stubble", "mustache", "goatee", "full", "chops"}
OUTFIT_IDS = {
    "apron", "tee", "striped", "flannel", "tank", "overalls", "vest", "hoodie",
    "blouse", "workjacket", "bibapron", "printshirt", "henley", "barncoat", "chefapron",
}
ACCESSORY_IDS = {
    "none", "glasses", "shades", "goggles", "earring", "chain", "pendant", "freckles", "towel",
}


def _quoted_strings(block: str) -> list[str]:
    return re.findall(r'"([^"]+)"', block)


def _const_block(src: str, name: str) -> str:
    match = re.search(
        rf"const {re.escape(name)}[^=]*=\s*(\[[\s\S]*?\n\])",
        src,
    )
    assert match, f"missing const {name}"
    return match.group(1)


def _dict_entries(block: str) -> list[dict[str, str]]:
    entries: list[dict[str, str]] = []
    for raw in re.finditer(r"\{([^{}]+)\}", block):
        body = raw.group(1)
        item: dict[str, str] = {}
        for key, value in re.findall(r'"(\w+)":\s*"([^"]*)"', body):
            item[key] = value
        if item:
            entries.append(item)
    return entries


def first_open_slot(occupied: list[bool]) -> int:
    """Mirror of NewGameSetup.first_open_slot: first empty index, else -1."""
    for i, taken in enumerate(occupied):
        if not taken:
            return i
    return -1


def test_title_screen_quick_start_is_first_tap_and_default_focus() -> None:
    title = read(TITLE)
    assert "Quick Start" in title
    assert "QuickStartButton" in title
    assert "func _on_quick_start" in title
    dress = title.split("_dress_chalkboard(", 1)[1]
    assert "quick_start_btn" in dress or "QuickStart" in dress
    # Quick Start is dressed first so it sits at the left of the tap row.
    call = re.search(r"_dress_chalkboard\(\[([^\]]+)\]\)", title)
    assert call, "title screen must dress the tap row"
    buttons = [part.strip() for part in call.group(1).split(",")]
    assert buttons[0] in {"quick_start_btn", "QuickStartButton"}
    assert "new_game_btn" in buttons
    assert "load_game_btn" in buttons
    assert any("preview" in b or "Brewery3D" in b for b in buttons)
    assert 'quick_start_btn.call_deferred("grab_focus")' in title or \
        'QuickStartButton").call_deferred("grab_focus")' in title or \
        "quick_start_btn.call_deferred(\"grab_focus\")" in title


def test_new_game_opens_fast_medium_detailed_chooser() -> None:
    title = read(TITLE)
    picker = read(TIER_PICKER)
    setup = read(SETUP)
    assert "setup_tier_picker" in title or "SetupTierPicker" in title
    assert "func _on_new_game" in title
    new_game = title.split("func _on_new_game", 1)[1].split("func ", 1)[0]
    assert "slot_picker.open(\"new\")" not in new_game
    assert "Fast (Instant Play)" in picker or "Fast (Instant Play)" in setup
    assert "Medium (Quick Essentials)" in picker or "Medium (Quick Essentials)" in setup
    assert "Detailed (Full Custom)" in picker or "Detailed (Full Custom)" in setup
    for tier_id in ("fast", "medium", "detailed"):
        assert f'"{tier_id}"' in setup
    assert "ui_cancel" in picker
    assert "grab_focus" in picker


def test_auto_slot_picks_first_empty_then_falls_back_when_full() -> None:
    setup = read(SETUP)
    title = read(TITLE)
    medium = read(MEDIUM)
    slot_picker = read(SLOT_PICKER)
    assert "func first_open_slot" in setup
    body = setup.split("func first_open_slot", 1)[1].split("func ", 1)[0]
    assert "SaveSystem.MAX_SLOTS" in body
    assert "slot_exists" in body
    assert "return -1" in body

    max_slots = 6
    assert first_open_slot([False] * max_slots) == 0
    assert first_open_slot([True, True, False, True, False, True]) == 2
    assert first_open_slot([True] * max_slots) == -1

    # Fast / Quick Start use the helper and only open the picker when every slot is taken.
    assert "first_open_slot" in title or "first_open_slot" in setup
    launch = setup
    assert "first_open_slot" in launch
    assert "slot_picker" in title or "slot_picker" in medium or 'open("new"' in slot_picker
    assert "MAX_SLOTS" in setup or "MAX_SLOTS" in title


def test_curated_starter_names_brewers_and_logos_are_valid() -> None:
    setup = read(SETUP)
    sprites = json.loads((ROOT / SPRITES).read_text(encoding="utf-8-sig"))
    shapes_src = read(SHAPES)
    shape_ids = set(re.findall(r'"([a-z_]+)"', shapes_src.split("const CATEGORIES", 1)[1].split("}", 1)[0]))

    names = _quoted_strings(_const_block(setup, "STARTER_BREWERY_NAMES"))
    assert len(names) >= 4
    assert all(name.strip() for name in names)
    assert len(set(names)) == len(names)

    brewers = _dict_entries(_const_block(setup, "STARTER_BREWER_PRESETS"))
    assert 4 <= len(brewers) <= 8
    for preset in brewers:
        assert preset.get("id")
        assert preset.get("label")
        assert preset.get("hairstyle") in HAIR_IDS
        assert preset.get("hat", "none") in HAT_IDS
        assert preset.get("facial_hair", "none") in FACIAL_IDS
        assert preset.get("outfit") in OUTFIT_IDS
        assert preset.get("accessory", "none") in ACCESSORY_IDS
        assert preset.get("body", "masc") in {"masc", "fem"}

    logos = _dict_entries(_const_block(setup, "STARTER_LOGO_PRESETS"))
    assert 4 <= len(logos) <= 8
    for preset in logos:
        assert preset.get("id")
        assert preset.get("label")
        shape = preset.get("shape")
        assert shape in shape_ids, f"unknown logo shape {shape}"

    # Sprite catalog still contains the ids the presets rely on.
    sprite_ids = set(re.findall(r'"id":\s*"([^"]+)"', json.dumps(sprites)))
    for preset in brewers:
        assert preset["hairstyle"] in sprite_ids
        assert preset["outfit"] in sprite_ids


def test_fast_and_medium_bypass_overlay_chain_detailed_keeps_it() -> None:
    setup = read(SETUP)
    main = read(MAIN)
    naming = read(NAMING)
    medium = read(MEDIUM)
    title = read(TITLE)

    assert "func skips_setup_overlays" in setup
    skip = setup.split("func skips_setup_overlays", 1)[1].split("func ", 1)[0]
    assert '"fast"' in skip and '"medium"' in skip
    assert "detailed" in skip

    assert "skip_setup_overlays" in read(GAME_MANAGER) or "new_game_setup_tier" in read(GAME_MANAGER)
    new_game_block = main.split("if GameManager.is_new_game:", 1)[1].split("Plan A:", 1)[0]
    assert "brewery_naming_prompt.gd" in new_game_block
    assert "skip_setup_overlays" in new_game_block or "skips_setup_overlays" in new_game_block
    assert "if skip_overlays:" in new_game_block

    # Detailed still chains naming → livery → character creator.
    assert "_open_logo_editor" in naming
    assert "_open_character_creator" in naming
    assert "character_creator.tscn" in naming
    assert "livery_editor.gd" in naming

    # Medium is a single compact screen, not the 8-tab creator.
    assert "Open the brewery" in medium
    assert "Surprise me" in medium
    assert "preview_texture" in medium
    assert "STARTER_BREWER_PRESETS" in medium or "brewer_presets" in medium
    assert "STARTER_LOGO_PRESETS" in medium or "logo_presets" in medium
    assert "character_creator.tscn" not in medium
    assert "livery_editor.gd" not in medium

    # Fast applies starters and launches without the naming prompt.
    assert "func apply_fast_defaults" in setup or "func apply_starters" in setup
    assert "apply_fast" in title or "TIER_FAST" in title or '"fast"' in title
    assert "save_game" in setup or "save_game" in main


def test_fast_and_medium_can_recustomize_later_in_game() -> None:
    computer = read(COMPUTER)
    assert "Rename" in computer and "brewery" in computer.lower()
    assert "livery_editor.gd" in computer
    assert "character_creator.tscn" in computer
    assert "brewery_name" in computer
    assert "brewery_logo" in computer
