from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def godot_value(text: str, key: str) -> str | None:
    match = re.search(rf"^{re.escape(key)}=(.*)$", text, re.MULTILINE)
    if not match:
        return None
    return match.group(1).strip()


def parse_cask(text: str) -> dict[str, str]:
    version = re.search(r'version\s+"([^"]+)"', text)
    url = re.search(r'url\s+"([^"]+)"', text)
    app = re.search(r'app\s+"([^"]+)"', text)
    name = re.search(r'name\s+"([^"]+)"', text)
    return {
        "version": version.group(1) if version else "",
        "url": url.group(1) if url else "",
        "app": app.group(1) if app else "",
        "name": name.group(1) if name else "",
    }


def css_font_sizes(html: str) -> list[tuple[str, int]]:
    sizes: list[tuple[str, int]] = []
    for match in re.finditer(r"([^{}]+)\{([^{}]+)\}", html):
        selector = " ".join(match.group(1).split())
        body = match.group(2)
        for size in re.finditer(r"font-size:\s*(\d+)px", body):
            sizes.append((selector, int(size.group(1))))
    return sizes
