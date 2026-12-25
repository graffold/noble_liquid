"""Regression tests for export and project-settings bugs that already shipped."""

from __future__ import annotations

import re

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
