#!/usr/bin/env python3
"""Copy a lean subset of Noble Liquid brewery art into web/assets.

The hosted page must stay self-contained and well under Cloudflare's 25 MiB
per-file cap, so this script downscales station sprites and slices a few
walk frames instead of shipping the full character or campus packs.
"""

from __future__ import annotations

import shutil
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT
DST = Path(__file__).resolve().parents[1] / "assets"


def _open(rel: str) -> Image.Image:
    return Image.open(SRC / rel).convert("RGBA")


def _save(im: Image.Image, rel: str) -> None:
    path = DST / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path, "PNG", optimize=True)
    print(f"  {path.relative_to(DST.parent)}  {im.size[0]}x{im.size[1]}  {path.stat().st_size} B")


def _fit(im: Image.Image, max_w: int, max_h: int) -> Image.Image:
    scale = min(max_w / im.width, max_h / im.height, 1.0)
    if scale >= 0.999:
        return im
    size = (max(1, int(im.width * scale)), max(1, int(im.height * scale)))
    return im.resize(size, Image.Resampling.LANCZOS)


def _key_black(im: Image.Image, thresh: int = 14) -> Image.Image:
    pix = im.load()
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = pix[x, y]
            if r <= thresh and g <= thresh and b <= thresh:
                pix[x, y] = (0, 0, 0, 0)
    return im


def _crop_alpha(im: Image.Image, pad: int = 2) -> Image.Image:
    bbox = im.getbbox()
    if not bbox:
        return im
    l, t, r, b = bbox
    l = max(0, l - pad)
    t = max(0, t - pad)
    r = min(im.width, r + pad)
    b = min(im.height, b + pad)
    return im.crop((l, t, r, b))


def _copy_fit(src: str, dest: str, max_w: int, max_h: int, key_black: bool = False) -> None:
    im = _open(src)
    if key_black:
        im = _key_black(im)
        im = _crop_alpha(im)
    _save(_fit(im, max_w, max_h), dest)


def _slice_walk(src: str, dest_prefix: str, frames: int = 4, height: int = 96) -> None:
    sheet = _key_black(_open(src))
    fw = sheet.width // 8
    chosen = [0, 2, 4, 6][:frames]
    for i, col in enumerate(chosen):
        cell = sheet.crop((col * fw, 0, (col + 1) * fw, sheet.height))
        cell = _crop_alpha(cell, pad=1)
        scale = height / cell.height
        size = (max(1, int(cell.width * scale)), height)
        cell = cell.resize(size, Image.Resampling.NEAREST)
        _save(cell, f"{dest_prefix}_{i}.png")


def main() -> None:
    if DST.exists():
        shutil.rmtree(DST)
    DST.mkdir(parents=True)

    print("floors / walls")
    _copy_fit("assets/brewery/floor/floor_flake_epoxy.png", "floors/epoxy.png", 256, 256)
    _copy_fit("assets/taproom/floor/wood_floor.png", "floors/wood.png", 256, 256)
    _copy_fit("assets/taproom/wall/wall_pub.png", "walls/pub.png", 240, 276)

    print("stations")
    _copy_fit("assets/brewhouse/brewhouse_5bbl.png", "stations/brewhouse.png", 420, 280, key_black=True)
    _copy_fit("assets/fermentors/fv_15_idle.png", "stations/fermentor.png", 120, 240, key_black=True)
    _copy_fit("assets/brewhouse/fv_5bbl.png", "stations/unitank.png", 140, 220, key_black=True)
    _copy_fit("assets/tanks/bbt_15_idle.png", "stations/bright_tank.png", 120, 180, key_black=True)
    _copy_fit("assets/cold/hops/hop_scale_south.png", "stations/scale.png", 96, 116, key_black=True)
    _copy_fit("assets/malting/sack_a.png", "stations/sack.png", 72, 96, key_black=True)
    _copy_fit("assets/taproom/bar/bar_pub.png", "stations/bar.png", 520, 64, key_black=True)
    _copy_fit("assets/taproom/bar/stool_pub.png", "stations/stool.png", 56, 72, key_black=True)
    _copy_fit("assets/taproom/backbar/small_bay.png", "stations/backbar.png", 220, 240, key_black=True)
    _copy_fit("assets/taproom/backbar/bay_bg.png", "stations/bay.png", 140, 268, key_black=True)
    _copy_fit("assets/taproom/backbar/faucet.png", "stations/faucet.png", 48, 64, key_black=True)
    _copy_fit("assets/taproom/backbar/handle_body.png", "stations/tap_handle.png", 36, 72, key_black=True)
    _copy_fit("assets/taproom/wall/decor/chalkboard.png", "stations/chalkboard.png", 220, 140, key_black=True)
    _copy_fit("assets/taproom/patio/door_pub.png", "stations/door.png", 96, 128, key_black=True)
    _copy_fit("assets/glassware/nonic_pint.png", "stations/pint.png", 72, 124, key_black=True)
    _copy_fit("assets/brewery/desk/desk_oak.png", "stations/desk.png", 180, 60, key_black=True)

    print("player")
    for facing in ("front", "side", "back"):
        _copy_fit(f"art/characters/baked/brad_{facing}.png", f"player/idle_{facing}.png", 48, 96)
    _slice_walk("art/characters/poses/brad_walk_front.png", "player/walk_front")
    _slice_walk("art/characters/poses/brad_walk_side.png", "player/walk_side")
    _slice_walk("art/characters/poses/brad_walk_back.png", "player/walk_back")

    total = sum(p.stat().st_size for p in DST.rglob("*.png"))
    print(f"total png bytes: {total}")


if __name__ == "__main__":
    main()
