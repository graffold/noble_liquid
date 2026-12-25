"""Cask, installer, and GitHub release asset names must stay aligned."""

from __future__ import annotations

import os
import re
import shutil
import subprocess
from pathlib import Path

from hypothesis import given, settings
from hypothesis import strategies as st

from helpers import ROOT, parse_cask, read

ASSET_MAC = "NobleLiquid-macOS.zip"
ASSET_MAC_DMG = "NobleLiquid-macOS.dmg"
ASSET_LINUX = "NobleLiquid-linux.tar.gz"
ASSET_WINDOWS = "NobleLiquid-windows.zip"
ASSETS = (ASSET_MAC, ASSET_LINUX, ASSET_WINDOWS)
BREW_SH = "https://brew.sh/"
BREW_TAP = "brew tap graffold/noble-liquid https://github.com/graffold/noble_liquid"
BREW_INSTALL = "brew install --cask noble-liquid"
BREW_UPDATE = "brew update && brew upgrade --cask noble-liquid"
CURL_INSTALL = "curl -fsSL https://raw.githubusercontent.com/graffold/noble_liquid/main/install.sh | bash"


def test_cask_url_and_app_match_release_assets() -> None:
    cask = parse_cask(read("Casks/noble-liquid.rb"))
    cask_text = read("Casks/noble-liquid.rb")
    assert re.fullmatch(r"\d+\.\d+\.\d+", cask["version"])
    assert cask["url"] == (
        "https://github.com/graffold/noble_liquid/releases/download/"
        f"v#{'{'}version{'}'}/{ASSET_MAC_DMG}"
    )
    assert cask["app"] == "Noble Liquid.app"
    assert cask["name"] == "Noble Liquid"
    assert "sha256 :no_check" in cask_text
    assert "postflight_steps" in cask_text
    assert "postflight do" not in cask_text
    assert "com.apple.quarantine" in cask_text
    assert "{{appdir}}/Noble Liquid.app" in cask_text
    assert "must_succeed: false" in cask_text


def test_homebrew_is_documented_for_mac_install_and_update() -> None:
    readme = read("README.md")
    play = readme.split("## Play", 1)[1].split("## ", 1)[0]
    workflow = read(".github/workflows/release.yml")
    body = workflow.split("          body: |", 1)[1].split("  bump-cask:", 1)[0]
    settings = read("scripts/ui/settings_menu.gd")
    for text in (play, body):
        assert BREW_SH in text
        assert BREW_TAP in text
        assert BREW_INSTALL in text
        assert BREW_UPDATE in text
        assert CURL_INSTALL in text
        assert "Auto-update" in text
    assert "[Homebrew](https://brew.sh/)" in play
    assert "[Homebrew](https://brew.sh/)" in body
    assert BREW_UPDATE in settings
    assert 'OS.get_name() == "macOS"' in settings


def test_installer_and_workflow_agree_on_asset_filenames() -> None:
    install = read("install.sh")
    workflow = read(".github/workflows/release.yml")
    for asset in ASSETS:
        assert asset in install
        assert asset in workflow
    assert ASSET_MAC_DMG in workflow
    assert "package-dmg" in workflow
    assert "hdiutil create" in workflow
    assert 'ln -s /Applications "$STAGE/Applications"' in workflow
    assert "needs: [export, package-dmg]" in workflow
    assert "NobleLiquid.x86_64" in workflow
    assert "NobleLiquid.exe" in workflow
    assert 'grep -q "Noble Liquid.app"' in workflow
    assert "[skip ci]" in workflow
    assert "GITHUB_REF_NAME#v" in workflow
    assert "Stamp release version" in workflow
    assert "config/version=" in workflow
    assert 'codesign --force --deep --sign -' in workflow
    assert "APPLE_CERTIFICATE_P12" in workflow
    assert "APPLE_CERTIFICATE_PASSWORD" in workflow
    assert "APPLE_ID" in workflow
    assert "APPLE_APP_SPECIFIC_PASSWORD" in workflow
    assert "APPLE_TEAM_ID" in workflow
    assert "notarytool submit" in workflow
    assert "stapler staple" in workflow
    assert "NobleLiquid-macOS-unsigned.zip" in workflow
    assert "ditto -c -k --keepParent" in workflow


def _export_job(workflow: str) -> str:
    return workflow.split("  package-dmg:", 1)[0]


def _step_script(workflow: str, step_name: str) -> str:
    after = workflow.split(f"- name: {step_name}", 1)[1]
    run = after.split("run: |", 1)[1]
    lines: list[str] = []
    for line in run.splitlines():
        if line.startswith("          "):
            lines.append(line[10:])
        elif line.strip() == "":
            lines.append("")
        else:
            break
    return "\n".join(lines).strip() + "\n"


def test_container_export_job_run_steps_are_posix_sh() -> None:
    """Godot-ci container jobs run `sh -e`, which is dash on this image."""
    export = _export_job(read(".github/workflows/release.yml"))
    assert "[[" not in export
    assert "pipefail" not in export
    stamp = _step_script(read(".github/workflows/release.yml"), "Stamp release version")
    assert "set -eu" in stamp
    assert "case " in stamp


def _run_stamp(tmp_path: Path, github_ref: str, github_ref_name: str) -> subprocess.CompletedProcess[str]:
    shutil.copy(ROOT / "project.godot", tmp_path / "project.godot")
    shutil.copy(ROOT / "export_presets.cfg", tmp_path / "export_presets.cfg")
    script = tmp_path / "stamp.sh"
    script.write_text(
        _step_script(read(".github/workflows/release.yml"), "Stamp release version"),
        encoding="utf-8",
    )
    env = os.environ.copy()
    env["GITHUB_REF"] = github_ref
    env["GITHUB_REF_NAME"] = github_ref_name
    return subprocess.run(
        ["dash", "-e", str(script)],
        cwd=tmp_path,
        env=env,
        check=False,
        capture_output=True,
        text=True,
    )


def test_stamp_release_version_runs_under_dash(tmp_path: Path) -> None:
    tagged = _run_stamp(tmp_path, "refs/tags/v0.1.8", "v0.1.8")
    assert tagged.returncode == 0, tagged.stderr
    assert 'config/version="0.1.8"' in (tmp_path / "project.godot").read_text(encoding="utf-8")
    presets = (tmp_path / "export_presets.cfg").read_text(encoding="utf-8")
    assert 'application/short_version="0.1.8"' in presets
    assert 'application/version="0.1.8"' in presets

    dispatched = _run_stamp(tmp_path, "refs/heads/main", "main")
    assert dispatched.returncode == 0, dispatched.stderr
    assert 'config/version="dev"' in (tmp_path / "project.godot").read_text(encoding="utf-8")
    presets = (tmp_path / "export_presets.cfg").read_text(encoding="utf-8")
    assert 'application/short_version="dev"' in presets
    assert 'application/version="dev"' in presets


@given(st.sampled_from(ASSETS), st.from_regex(r"[0-9]+\.[0-9]+\.[0-9]+", fullmatch=True))
@settings(max_examples=25, deadline=None)
def test_release_download_urls_are_well_formed(asset: str, version: str) -> None:
    url = f"https://github.com/graffold/noble_liquid/releases/download/v{version}/{asset}"
    assert url.startswith("https://github.com/graffold/noble_liquid/releases/download/v")
    assert url.endswith(asset)
    assert " " not in url
    assert cask_version_token_present()


def cask_version_token_present() -> bool:
    return "v#{version}" in read("Casks/noble-liquid.rb")
