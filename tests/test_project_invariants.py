"""Regression tests for export and project-settings bugs that already shipped."""

from __future__ import annotations

import re
import subprocess

from helpers import ROOT, godot_value, read


def test_macos_etc2_astc_and_blender_import_flags() -> None:
    project = read("project.godot")
    presets = read("export_presets.cfg")
    assert godot_value(project, "textures/vram_compression/import_etc2_astc") == "true"
    assert godot_value(project, "import/blender/enabled") == "false"
    mac = presets.split('name="macOS"', 1)[1].split('name="Web"', 1)[0]
    assert "texture_format/etc2_astc=true" in mac


def test_project_name_matches_macos_bundle_and_release_workflow() -> None:
    project = read("project.godot")
    assert godot_value(project, "config/name") == '"Noble Liquid"'
    workflow = read(".github/workflows/release.yml")
    cask = read("Casks/noble-liquid.rb")
    assert 'Noble Liquid.app' in workflow
    assert 'app "Noble Liquid.app"' in cask
    assert "Noble Liquid (Copy for DC)" not in project


def test_project_has_a_stampable_game_version() -> None:
    project = read("project.godot")
    assert godot_value(project, "config/version") == '"dev"'
    assert 'GameUpdater="*res://scripts/core/game_updater.gd"' in project


def test_export_presets_keep_scratch_trees_out_of_desktop_packs() -> None:
    presets = read("export_presets.cfg")
    for needle in ("tools/*", "bot_reports/*", "_ai_temp/*", "_backup_*/*", "web/*"):
        assert presets.count(needle) >= 4


def test_project_settings_are_in_the_order_godot_saves_them() -> None:
    """Godot sorts the [sections] on save. Out of order, it rewrites the file on
    every computer that opens the project, and GitHub Desktop refuses to pull."""
    sections = re.findall(r"^\[(\w+)\]$", read("project.godot"), re.M)
    assert sections == sorted(sections)


def test_godots_own_cache_is_not_in_git() -> None:
    """Godot rewrites .godot/ every time it opens, so tracking it blocks pulls."""
    tracked = subprocess.run(
        ["git", "ls-files", ".godot"], cwd=ROOT, capture_output=True, text=True, check=True
    ).stdout
    assert tracked == ""
