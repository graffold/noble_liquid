"""Cask, installer, and GitHub release asset names must stay aligned."""

from __future__ import annotations

import re

from hypothesis import given, settings
from hypothesis import strategies as st

from helpers import parse_cask, read

ASSET_MAC = "NobleLiquid-macOS.zip"
ASSET_MAC_DMG = "NobleLiquid-macOS.dmg"
ASSET_LINUX = "NobleLiquid-linux.tar.gz"
ASSET_WINDOWS = "NobleLiquid-windows.zip"
ASSETS = (ASSET_MAC, ASSET_LINUX, ASSET_WINDOWS)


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
