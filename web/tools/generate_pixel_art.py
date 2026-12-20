#!/usr/bin/env python3
"""Deterministic modern-retro pixel art for the Noble Liquid vertical slice.

Every sprite is drawn on a small integer grid with colored outlines, multi-tone
shading, rim light, and a contact shadow. The 3-floor cutaway building is baked
once so Godot can stay nearest-neighbor crisp and the web pack stays tiny.
"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "sprites"
TILE = 16
BUILDING = (1280, 720)

INK = (42, 24, 18, 255)
INDIGO = (28, 22, 48, 255)
CREAM = (251, 245, 240, 255)
GOLD = (242, 207, 126, 255)
BRASS = (212, 154, 62, 255)
COPPER = (184, 92, 48, 255)
COPPER_HI = (232, 156, 92, 255)
AMBER = (232, 148, 48, 255)
OAK = (138, 90, 60, 255)
OAK_DK = (92, 52, 32, 255)
OAK_LT = (184, 124, 78, 255)
HONEY = (196, 138, 72, 255)
TERR = (156, 72, 52, 255)
BRICK = (132, 62, 48, 255)
UMBER = (58, 32, 22, 255)
MOSS = (62, 92, 58, 255)
SLATE = (72, 78, 92, 255)
SLATE_DK = (42, 46, 62, 255)
CHERRY = (122, 52, 42, 255)
WALNUT = (96, 54, 36, 255)
EMERALD = (36, 92, 72, 255)
VELVET = (122, 36, 48, 255)
SKIN = (232, 184, 142, 255)
SKIN_DK = (196, 132, 96, 255)
HAIR = (92, 52, 36, 255)
APRON = (236, 220, 196, 255)
BOOT = (62, 38, 28, 255)
STONE = (118, 96, 78, 255)
STONE_DK = (78, 60, 48, 255)
NIGHT = (36, 28, 48, 255)
FOAM = (255, 244, 210, 255)


class Pix:
    def __init__(self, w: int, h: int, fill: tuple[int, int, int, int] = (0, 0, 0, 0)) -> None:
        self.w = w
        self.h = h
        self.im = Image.new("RGBA", (w, h), fill)
        self.px = self.im.load()

    def p(self, x: int, y: int, c: tuple[int, int, int, int]) -> None:
        if 0 <= x < self.w and 0 <= y < self.h:
            self.px[x, y] = c

    def get(self, x: int, y: int) -> tuple[int, int, int, int]:
        if 0 <= x < self.w and 0 <= y < self.h:
            return self.px[x, y]
        return (0, 0, 0, 0)

    def rect(self, x: int, y: int, w: int, h: int, c: tuple[int, int, int, int]) -> None:
        for yy in range(y, y + h):
            for xx in range(x, x + w):
                self.p(xx, yy, c)

    def hline(self, x: int, y: int, w: int, c: tuple[int, int, int, int]) -> None:
        for xx in range(x, x + w):
            self.p(xx, y, c)

    def vline(self, x: int, y: int, h: int, c: tuple[int, int, int, int]) -> None:
        for yy in range(y, y + h):
            self.p(x, yy, c)

    def outline_opaque(self, color: tuple[int, int, int, int] = INK) -> None:
        marks: list[tuple[int, int]] = []
        for y in range(self.h):
            for x in range(self.w):
                if self.get(x, y)[3] == 0:
                    continue
                for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                    if self.get(x + dx, y + dy)[3] == 0:
                        marks.append((x + dx, y + dy))
        for x, y in marks:
            if self.get(x, y)[3] == 0:
                self.p(x, y, color)

    def shadow(self, cx: int, cy: int, rx: int, ry: int, color: tuple[int, int, int, int] = (42, 24, 18, 90)) -> None:
        for y in range(cy - ry, cy + ry + 1):
            for x in range(cx - rx, cx + rx + 1):
                if ((x - cx) / max(rx, 1)) ** 2 + ((y - cy) / max(ry, 1)) ** 2 <= 1.0:
                    if self.get(x, y)[3] == 0:
                        self.p(x, y, color)

    def paste(self, other: "Pix", x: int, y: int) -> None:
        self.im.alpha_composite(other.im, (x, y))
        self.px = self.im.load()


def save(im: Image.Image, rel: str) -> None:
    path = OUT / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path, "PNG", optimize=True)


def shade(c: tuple[int, int, int, int], delta: int) -> tuple[int, int, int, int]:
    return (
        max(0, min(255, c[0] + delta)),
        max(0, min(255, c[1] + delta)),
        max(0, min(255, c[2] + delta)),
        c[3],
    )


def wood_tile(base: tuple[int, int, int, int], variant: int, plank_h: int = 8) -> Pix:
    t = Pix(TILE, TILE)
    for y in range(TILE):
        row = y // plank_h
        tone = shade(base, ((variant * 9 + row * 13) % 23) - 11)
        t.hline(0, y, TILE, tone)
        if y % plank_h == 0:
            t.hline(0, y, TILE, shade(base, -42))
        if y % plank_h == 1:
            t.hline(0, y, TILE, shade(base, 22))
    seam = 5 + (variant * 3) % 7
    t.vline(seam, 0, TILE, shade(base, -36))
    t.p(3 + variant, 6, BRASS)
    return t


def stone_tile(variant: int) -> Pix:
    t = Pix(TILE, TILE, STONE_DK)
    colors = [STONE, shade(STONE, 14), shade(STONE, -12), shade(STONE, 6)]
    t.rect(1, 1, 6, 6, colors[variant % 4])
    t.rect(8, 2, 7, 5, colors[(variant + 1) % 4])
    t.rect(2, 8, 5, 6, colors[(variant + 2) % 4])
    t.rect(8, 9, 6, 5, colors[(variant + 3) % 4])
    t.hline(0, 0, TILE, UMBER)
    t.vline(0, 0, TILE, UMBER)
    if variant % 2 == 0:
        t.p(4, 4, MOSS)
    return t


def brick_tile(variant: int) -> Pix:
    t = Pix(TILE, TILE, TERR)
    for y in range(0, TILE, 4):
        t.hline(0, y, TILE, shade(BRICK, -16))
        off = 0 if (y // 4) % 2 == 0 else 4
        for x in range(off, TILE, 8):
            t.vline(x, y, 4, shade(BRICK, -22))
            t.p(x + 2, y + 1, shade(TERR, 18))
    if variant % 2:
        t.p(11, 9, shade(TERR, 22))
    return t


def bake_building() -> Image.Image:
    canvas = Pix(BUILDING[0], BUILDING[1], NIGHT)
    # Night street frame around the cutaway.
    for y in range(BUILDING[1]):
        for x in range(BUILDING[0]):
            if x < 18 or x >= BUILDING[0] - 18 or y < 18 or y >= BUILDING[1] - 18:
                canvas.p(x, y, shade(NIGHT, (x + y) % 7 - 3))
    # Brick shell.
    brick = brick_tile(0)
    for ty in range(1, BUILDING[1] // TILE - 1):
        canvas.paste(brick, 16, ty * TILE)
        canvas.paste(brick, BUILDING[0] - 32, ty * TILE)
    for tx in range(1, BUILDING[0] // TILE - 1):
        canvas.paste(brick, tx * TILE, 16)
        canvas.paste(brick, tx * TILE, BUILDING[1] - 32)

    floors = (
        (40, 200, "stage"),
        (248, 430, "taproom"),
        (478, 680, "cellar"),
    )
    for top, walk, kind in floors:
        _paint_floor(canvas, top, walk, kind)

    # Roof sign band.
    canvas.rect(340, 18, 600, 24, OAK_DK)
    canvas.rect(348, 22, 584, 16, GOLD)
    canvas.hline(348, 22, 584, CREAM)

    # Stair wells left and right.
    for x in (52, 1192):
        canvas.rect(x, 40, 36, 660, shade(OAK_DK, -8))
        for y in range(48, 690, 10):
            canvas.rect(x + 4, y, 28, 4, OAK_LT)
            canvas.hline(x + 4, y, 28, HONEY)
        canvas.vline(x + 2, 40, 660, BRASS)
        canvas.vline(x + 33, 40, 660, BRASS)

    # Warm floor pools.
    overlay = Image.new("RGBA", BUILDING, (0, 0, 0, 0))
    opx = overlay.load()
    pools = [
        (280, 140, VELVET),
        (640, 130, GOLD),
        (980, 150, AMBER),
        (300, 360, GOLD),
        (640, 350, AMBER),
        (980, 370, COPPER_HI),
        (300, 600, AMBER),
        (640, 590, COPPER),
        (980, 610, GOLD),
    ]
    for cx, cy, col in pools:
        for y in range(cy - 70, cy + 70):
            for x in range(cx - 90, cx + 90):
                if 0 <= x < BUILDING[0] and 0 <= y < BUILDING[1]:
                    d = ((x - cx) / 90) ** 2 + ((y - cy) / 70) ** 2
                    if d < 1:
                        a = int(42 * (1 - d))
                        opx[x, y] = (col[0], col[1], col[2], a)
    canvas.im.alpha_composite(overlay)
    return canvas.im


def _paint_floor(canvas: Pix, top: int, walk: int, kind: str) -> None:
    left, right = 48, 1232
    if kind == "cellar":
        wall = STONE_DK
        floor_tiles = [stone_tile(i) for i in range(4)]
        beam = OAK_DK
    elif kind == "taproom":
        wall = WALNUT
        floor_tiles = [wood_tile(HONEY, i) for i in range(4)]
        beam = OAK
    else:
        wall = shade(VELVET, -28)
        floor_tiles = [wood_tile(CHERRY, i) for i in range(4)]
        beam = VELVET
    canvas.rect(left, top, right - left, walk - top + 18, wall)
    # Ceiling beams / arches.
    for x in range(left, right, 64):
        canvas.rect(x, top, 10, 18, beam)
        if kind == "cellar":
            for i in range(28):
                canvas.p(x + 10 + i, top + 18 + abs(i - 14) // 2, STONE)
                canvas.p(x + 10 + i, top + 19 + abs(i - 14) // 2, shade(STONE, 12))
    # Back-wall details.
    if kind == "cellar":
        for x in range(140, 1100, 110):
            canvas.rect(x, top + 40, 8, 70, BRASS)
            canvas.rect(x + 8, top + 48, 70, 6, COPPER)
        canvas.rect(180, walk - 70, 90, 70, shade(STONE, -8))
        canvas.rect(980, walk - 64, 80, 64, shade(STONE, 8))
    elif kind == "taproom":
        canvas.rect(left, top + 22, right - left, 8, EMERALD)
        canvas.hline(left, top + 30, right - left, BRASS)
        for x in (200, 340, 860, 1020):
            canvas.rect(x, top + 48, 36, 48, shade(AMBER, -10))
            canvas.rect(x + 4, top + 52, 28, 40, GOLD)
            canvas.vline(x + 18, top + 52, 40, OAK_DK)
        canvas.rect(700, top + 48, 120, 90, BRICK)
        canvas.rect(724, top + 74, 72, 52, shade(UMBER, 10))
        canvas.rect(736, top + 86, 48, 28, AMBER)
    else:
        canvas.rect(left + 20, top + 20, 70, walk - top - 20, VELVET)
        canvas.rect(right - 90, top + 20, 70, walk - top - 20, shade(VELVET, -16))
        for x in range(left + 24, left + 86, 10):
            canvas.vline(x, top + 24, walk - top - 30, shade(VELVET, 18))
        canvas.rect(420, top + 28, 440, 16, OAK_DK)
        canvas.rect(470, walk - 32, 340, 24, shade(CHERRY, -10))
        canvas.hline(470, walk - 32, 340, GOLD)
    # Floor boards fill the walk band so each floor reads as a room, not a ledge.
    cols = (right - left) // TILE
    floor_top = walk - 56
    rows = max(1, (walk + 18 - floor_top) // TILE)
    for ty in range(rows):
        for tx in range(cols):
            tile = floor_tiles[(tx * 3 + ty * 5) % 4]
            canvas.paste(tile, left + tx * TILE, floor_top + ty * TILE)
    canvas.rect(left, walk + 22, right - left, 10, UMBER)
    canvas.hline(left, floor_top, right - left, shade(beam, 16))


def player_frame(facing: str, frame: int, idle: bool) -> Pix:
    p = Pix(32, 48)
    bob = 0 if idle else (1 if frame % 2 else 0)
    step = 0 if idle else ((frame % 4) - 1)
    p.shadow(16, 45, 10, 3)
    p.rect(11, 33 + bob, 4, 8, shade(OAK_DK, 8))
    p.rect(17, 33 + bob, 4, 8, shade(OAK_DK, 8))
    p.rect(10 + step, 40 + bob, 5, 4, BOOT)
    p.rect(17 - step, 40 + bob, 5, 4, BOOT)
    p.rect(9, 19 + bob, 14, 15, (92, 58, 42, 255))
    p.rect(10, 20 + bob, 12, 14, APRON)
    p.rect(11, 21 + bob, 10, 3, CREAM)
    p.rect(14, 25 + bob, 4, 6, OAK)
    p.p(15, 26 + bob, GOLD)
    arm = 0 if idle else (1 if frame % 2 == 0 else -1)
    p.rect(6, 20 + bob + arm, 3, 9, SKIN)
    p.rect(23, 20 + bob - arm, 3, 9, SKIN)
    p.rect(10, 8 + bob, 12, 11, SKIN)
    p.rect(11, 9 + bob, 10, 3, shade(SKIN, 18))
    p.rect(9, 5 + bob, 14, 5, (64, 40, 28, 255))
    p.rect(10, 4 + bob, 12, 3, HAIR)
    p.rect(8, 9 + bob, 16, 2, shade(HAIR, -8))
    p.p(15, 6 + bob, BRASS)
    p.rect(22, 27 + bob, 5, 6, BRASS)
    p.rect(23, 28 + bob, 3, 3, GOLD)
    if facing == "down":
        p.rect(13, 12 + bob, 2, 2, INK)
        p.rect(18, 12 + bob, 2, 2, INK)
        p.hline(14, 16 + bob, 4, SKIN_DK)
    elif facing == "up":
        p.rect(10, 8 + bob, 12, 11, HAIR)
        p.rect(11, 7 + bob, 10, 4, shade(HAIR, 16))
        p.rect(9, 19 + bob, 14, 4, (92, 58, 42, 255))
    elif facing == "left":
        p.rect(10, 8 + bob, 11, 11, SKIN)
        p.rect(9, 5 + bob, 12, 5, HAIR)
        p.rect(12, 12 + bob, 2, 2, INK)
        p.rect(7, 20 + bob + arm, 3, 9, SKIN)
        p.rect(21, 28 + bob, 4, 5, BRASS)
    elif facing == "right":
        left = player_frame("left", frame, idle)
        out = Pix(32, 48)
        out.im = left.im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        out.px = out.im.load()
        return out
    p.outline_opaque(INK)
    return p


def mash_tun(frame: int) -> Pix:
    p = Pix(80, 88)
    p.shadow(40, 82, 30, 5)
    for y in range(30, 74):
        for x in range(14, 66):
            nx = (x - 40) / 26
            if abs(nx) > 1:
                continue
            lit = int(28 * (1 - abs(nx + 0.35)))
            p.p(x, y, shade(COPPER, lit - 10))
    p.rect(14, 28, 52, 4, BRASS)
    p.rect(14, 72, 52, 4, shade(COPPER, -40))
    p.rect(18, 20, 44, 10, shade(COPPER, 20))
    foam_y = 22 - (frame % 2)
    p.rect(22, foam_y + 2, 36, 7, AMBER)
    p.hline(24, foam_y + 3, 32, GOLD)
    for i in range(7):
        h = 3 + ((frame + i) % 3)
        p.rect(24 + i * 5, foam_y - h, 4, h + 2, CREAM)
        p.p(25 + i * 5, foam_y - h - 1, GOLD)
    p.rect(20, 34, 4, 28, COPPER_HI)
    p.outline_opaque(INK)
    return p


def barrel(horizontal: bool = False) -> Pix:
    p = Pix(40, 48)
    p.shadow(20, 44, 14, 3)
    if horizontal:
        p.rect(4, 16, 32, 22, OAK)
        p.rect(6, 18, 28, 6, OAK_LT)
        p.hline(4, 26, 32, (70, 70, 78, 255))
        p.hline(4, 34, 32, (70, 70, 78, 255))
        p.rect(18, 24, 4, 4, BRASS)
    else:
        for y in range(8, 40):
            for x in range(8, 32):
                nx = (x - 20) / 12
                if abs(nx) <= 1:
                    p.p(x, y, shade(OAK, int(22 * (1 - abs(nx + 0.3))) - 8))
        p.hline(8, 14, 24, (78, 74, 82, 255))
        p.hline(8, 24, 24, (78, 74, 82, 255))
        p.hline(8, 34, 24, (78, 74, 82, 255))
        p.rect(18, 5, 4, 5, BRASS)
    p.outline_opaque(INK)
    return p


def oven(frame: int) -> Pix:
    p = Pix(96, 80)
    p.shadow(48, 74, 36, 4)
    p.rect(8, 18, 80, 54, BRICK)
    p.rect(12, 22, 72, 46, shade(BRICK, -12))
    for y in range(22, 68, 6):
        p.hline(12, y, 72, shade(BRICK, -20))
    p.rect(24, 34, 48, 30, UMBER)
    glow = AMBER if frame % 2 == 0 else GOLD
    p.rect(30, 40, 36, 20, glow)
    p.rect(36, 44, 24, 12, CREAM if frame % 3 == 0 else COPPER_HI)
    p.rect(8, 12, 80, 8, OAK)
    p.outline_opaque(INK)
    return p


def tapwall() -> Pix:
    p = Pix(120, 64)
    p.shadow(60, 60, 48, 3)
    p.rect(4, 10, 112, 44, EMERALD)
    p.rect(4, 10, 112, 6, shade(EMERALD, 22))
    p.rect(4, 48, 112, 6, BRASS)
    for x in (18, 42, 66, 90):
        p.rect(x, 4, 8, 16, BRASS)
        p.rect(x + 2, 2, 4, 4, AMBER)
        p.rect(x + 1, 18, 6, 10, GOLD)
    p.outline_opaque(INK)
    return p


def soundboard() -> Pix:
    p = Pix(72, 48)
    p.shadow(36, 44, 26, 3)
    p.rect(4, 10, 64, 30, SLATE_DK)
    p.rect(8, 14, 56, 22, shade(SLATE, 8))
    for x in (14, 26, 38, 50):
        p.rect(x, 16, 6, 16, BRASS)
        p.rect(x + 1, 20, 4, 4, GOLD)
    p.rect(10, 6, 52, 6, OAK)
    p.outline_opaque(INK)
    return p


def door(kind: str) -> Pix:
    p = Pix(40, 64)
    p.shadow(20, 60, 14, 3)
    if kind == "brass":
        trim, body = BRASS, OAK
    elif kind == "crimson":
        trim, body = shade(VELVET, 30), VELVET
    else:
        trim, body = GOLD, OAK_DK
    p.rect(4, 8, 32, 50, body)
    p.rect(8, 14, 24, 40, shade(body, 18))
    p.rect(2, 4, 36, 8, trim)
    p.rect(18, 34, 4, 5, GOLD)
    if kind == "brass":
        # ★1 pair badge
        p.rect(14, 16, 12, 10, GOLD)
        p.p(20, 14, GOLD)
        p.p(18, 18, INK)
        p.p(22, 18, INK)
        p.rect(19, 20, 2, 4, INK)
    elif kind == "crimson":
        # ♦2 pair badge
        p.rect(15, 16, 10, 10, CREAM)
        p.p(20, 14, CREAM)
        p.p(20, 27, CREAM)
        p.rect(18, 18, 4, 6, VELVET)
    p.outline_opaque(INK)
    return p


def stairs() -> Pix:
    p = Pix(36, 64)
    for i in range(8):
        y = 4 + i * 7
        p.rect(4, y, 28, 5, OAK_LT)
        p.hline(4, y, 28, HONEY)
        p.rect(4, y + 5, 28, 2, OAK_DK)
    p.vline(2, 2, 60, BRASS)
    p.vline(33, 2, 60, BRASS)
    p.outline_opaque(INK)
    return p


def person(kind: str, frame: int) -> Pix:
    p = Pix(28, 44)
    p.shadow(14, 41, 9, 3)
    bob = frame % 2
    if kind == "inspector":
        coat, hat = SLATE, SLATE_DK
        accent = GOLD
    elif kind == "rival":
        coat, hat = (48, 72, 120, 255), (28, 40, 72, 255)
        accent = CREAM
    elif kind == "guitar":
        coat, hat = VELVET, HAIR
        accent = GOLD
    elif kind == "brassman":
        coat, hat = OAK, HAIR
        accent = BRASS
    elif kind == "keys":
        coat, hat = EMERALD, HAIR
        accent = CREAM
    else:
        coat, hat = shade(VELVET, -10), INDIGO
        accent = (245, 181, 168, 255)
    p.rect(9, 30 + bob, 4, 8, shade(OAK_DK, 8))
    p.rect(15, 30 + bob, 4, 8, shade(OAK_DK, 8))
    p.rect(8, 37 + bob, 5, 3, BOOT)
    p.rect(15, 37 + bob, 5, 3, BOOT)
    p.rect(7, 16 + bob, 14, 15, coat)
    p.rect(9, 8 + bob, 10, 9, SKIN)
    p.rect(8, 5 + bob, 12, 5, hat)
    p.rect(11, 11 + bob, 2, 2, INK)
    p.rect(16, 11 + bob, 2, 2, INK)
    if kind == "inspector":
        p.rect(18, 18 + bob, 8, 10, CREAM)
        p.hline(19, 21 + bob, 6, INK)
        p.rect(4, 20 + bob, 4, 8, accent)
    elif kind == "rival":
        p.rect(6, 16 + bob, 16, 4, accent)
        p.rect(20, 22 + bob, 6, 8, BRASS)
    elif kind == "guitar":
        p.rect(18, 20 + bob, 8, 12, OAK)
        p.rect(20, 18 + bob, 3, 6, OAK_LT)
    elif kind == "brassman":
        p.rect(18, 18 + bob, 8, 6, BRASS)
        p.rect(24, 16 + bob, 3, 10, GOLD)
    elif kind == "keys":
        p.rect(4, 24 + bob, 20, 6, CREAM)
        p.rect(6, 25 + bob, 2, 4, INK)
        p.rect(12, 25 + bob, 2, 4, INK)
    p.outline_opaque(INK)
    return p


def trap(kind: str) -> Pix:
    if kind == "keg":
        p = Pix(28, 40)
        p.rect(12, 0, 4, 10, BRASS)
        p.rect(6, 10, 16, 22, shade(SLATE, 8))
        p.hline(6, 16, 16, BRASS)
        p.hline(6, 26, 16, BRASS)
    elif kind == "flour":
        p = Pix(28, 40)
        p.rect(12, 0, 4, 10, OAK)
        p.rect(6, 10, 16, 20, (196, 164, 96, 255))
        p.rect(8, 12, 5, 14, (220, 190, 120, 255))
    else:
        p = Pix(28, 40)
        p.rect(12, 0, 4, 10, OAK_DK)
        p.rect(6, 10, 16, 18, OAK)
        p.rect(8, 14, 12, 10, HONEY)
    p.outline_opaque(INK)
    return p


def lantern(frame: int) -> Pix:
    p = Pix(24, 40)
    glow = GOLD if frame % 2 == 0 else AMBER
    p.rect(10, 2, 4, 6, OAK_DK)
    p.rect(6, 8, 12, 16, BRASS)
    p.rect(8, 10, 8, 12, glow)
    p.p(11, 14, CREAM)
    p.outline_opaque(INK)
    return p


def badge_bang() -> Pix:
    p = Pix(16, 20)
    p.rect(2, 1, 12, 12, GOLD)
    p.rect(6, 13, 4, 4, GOLD)
    p.rect(7, 4, 2, 5, INK)
    p.p(7, 10, INK)
    p.outline_opaque(UMBER)
    return p


def badge_e() -> Pix:
    p = Pix(28, 16)
    p.rect(1, 1, 26, 14, GOLD)
    p.rect(6, 4, 2, 8, INK)
    p.rect(6, 4, 8, 2, INK)
    p.rect(6, 7, 6, 2, INK)
    p.rect(6, 10, 8, 2, INK)
    p.outline_opaque(UMBER)
    return p


def badge_a() -> Pix:
    p = Pix(28, 16)
    p.rect(1, 1, 26, 14, GOLD)
    p.rect(10, 4, 8, 2, INK)
    p.rect(9, 6, 2, 6, INK)
    p.rect(17, 6, 2, 6, INK)
    p.rect(10, 8, 8, 2, INK)
    p.outline_opaque(UMBER)
    return p


def flyer() -> Pix:
    p = Pix(28, 36)
    p.rect(3, 2, 22, 30, CREAM)
    p.rect(5, 4, 18, 8, VELVET)
    p.hline(6, 16, 16, OAK)
    p.hline(6, 20, 12, GOLD)
    p.hline(6, 24, 14, OAK_DK)
    p.outline_opaque(INK)
    return p


def pizza() -> Pix:
    p = Pix(28, 20)
    p.rect(4, 6, 20, 10, HONEY)
    p.rect(6, 8, 16, 6, AMBER)
    p.p(10, 10, VELVET)
    p.p(16, 11, EMERALD)
    p.outline_opaque(INK)
    return p


def pint() -> Pix:
    p = Pix(16, 24)
    p.rect(3, 6, 10, 14, GOLD)
    p.rect(3, 4, 10, 4, FOAM)
    p.rect(12, 10, 3, 6, CREAM)
    p.outline_opaque(INK)
    return p


def switch_box() -> Pix:
    p = Pix(28, 36)
    p.rect(4, 6, 20, 24, OAK)
    p.rect(8, 10, 12, 8, GOLD)
    p.rect(12, 20, 4, 8, BRASS)
    p.outline_opaque(INK)
    return p


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    manifest: dict[str, object] = {"tile": TILE, "building": list(BUILDING), "files": []}

    def keep(rel: str, im: Image.Image) -> None:
        save(im, rel)
        manifest["files"].append(rel)

    keep("rooms/building.png", bake_building())
    for facing in ("down", "up", "left", "right"):
        for i in range(2):
            keep(f"player/idle_{facing}_{i}.png", player_frame(facing, i, True).im)
        for i in range(4):
            keep(f"player/walk_{facing}_{i}.png", player_frame(facing, i, False).im)

    for i in range(4):
        keep(f"props/mash_{i}.png", mash_tun(i).im)
        keep(f"props/lantern_{i}.png", lantern(i).im)
        keep(f"props/oven_{i}.png", oven(i).im)

    for kind in ("inspector", "rival", "guitar", "brassman", "keys", "patron"):
        for i in range(2):
            keep(f"props/{kind}_{i}.png", person(kind, i).im)

    props = {
        "barrel": barrel(False),
        "barrel_h": barrel(True),
        "tapwall": tapwall(),
        "soundboard": soundboard(),
        "door_brass": door("brass"),
        "door_crimson": door("crimson"),
        "door_plain": door("plain"),
        "stairs": stairs(),
        "trap_keg": trap("keg"),
        "trap_flour": trap("flour"),
        "trap_sandbag": trap("sandbag"),
        "badge_bang": badge_bang(),
        "badge_e": badge_e(),
        "badge_a": badge_a(),
        "flyer": flyer(),
        "pizza": pizza(),
        "pint": pint(),
        "switch": switch_box(),
    }
    for name, pix in props.items():
        keep(f"props/{name}.png", pix.im)

    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    total = sum((OUT / rel).stat().st_size for rel in manifest["files"])
    print(f"wrote {len(manifest['files'])} sprites, {total} bytes")


if __name__ == "__main__":
    main()
