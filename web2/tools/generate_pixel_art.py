#!/usr/bin/env python3
"""Deterministic Game Boy Color / Zelda-style pixel art for Noble Liquid web2.

Sprites are drawn on a 16px tile grid with colored outlines, multi-tone
shading, rim light, and a contact shadow. Characters use 16x24 proportions.
The palette is the warm GBC/GBA brewery set from the earlier pixel-art slice,
adapted to the craft-brewery world only.
"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "sprites"
TILE = 16
CHAR_W = 16
CHAR_H = 24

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
MOSS_LT = (92, 132, 72, 255)
GRASS = (72, 124, 64, 255)
GRASS_DK = (48, 88, 46, 255)
GRASS_LT = (112, 156, 78, 255)
DIRT = (132, 92, 52, 255)
DIRT_DK = (96, 64, 36, 255)
SLATE = (72, 78, 92, 255)
SLATE_DK = (42, 46, 62, 255)
STEEL = (176, 188, 196, 255)
STEEL_DK = (112, 124, 136, 255)
STEEL_HI = (220, 228, 232, 255)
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
LIME = (168, 164, 148, 255)
LIME_DK = (112, 108, 96, 255)
NIGHT = (36, 28, 48, 255)
FOAM = (255, 244, 210, 255)
WATER = (72, 140, 168, 255)
WATER_HI = (140, 196, 212, 255)
WATER_DK = (40, 88, 112, 255)
PINE = (36, 84, 52, 255)
PINE_DK = (24, 56, 36, 255)
HOP = (88, 140, 52, 255)
HOP_LT = (148, 188, 72, 255)
LAB = (232, 236, 240, 255)
LAB_DK = (176, 184, 196, 255)
PIPE_CU = (196, 112, 56, 255)
PIPE_BL = (72, 168, 212, 255)
PIPE_GN = (64, 168, 112, 255)
RUG = (140, 48, 44, 255)
RUG_DK = (96, 32, 32, 255)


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


def wood_tile(base: tuple[int, int, int, int], variant: int, plank_h: int = 4) -> Pix:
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


def limestone_tile(variant: int) -> Pix:
    t = Pix(TILE, TILE, LIME_DK)
    colors = [LIME, shade(LIME, 12), shade(LIME, -14), shade(LIME, 4)]
    t.rect(1, 1, 7, 6, colors[variant % 4])
    t.rect(9, 2, 6, 5, colors[(variant + 1) % 4])
    t.rect(2, 8, 6, 6, colors[(variant + 2) % 4])
    t.rect(9, 9, 6, 5, colors[(variant + 3) % 4])
    t.hline(0, 0, TILE, shade(LIME_DK, -16))
    t.vline(0, 0, TILE, shade(LIME_DK, -16))
    if variant % 2 == 0:
        t.p(5, 5, MOSS)
        t.p(11, 10, MOSS_LT)
    return t


def grass_tile(variant: int) -> Pix:
    t = Pix(TILE, TILE, GRASS)
    for y in range(TILE):
        for x in range(TILE):
            n = (x * 3 + y * 5 + variant * 7) % 11
            if n == 0:
                t.p(x, y, GRASS_DK)
            elif n == 1:
                t.p(x, y, GRASS_LT)
    t.p(2 + variant, 4, HOP)
    t.p(11, 9 + (variant % 3), GRASS_LT)
    t.p(6, 13, GRASS_DK)
    return t


def dirt_tile(variant: int) -> Pix:
    t = Pix(TILE, TILE, DIRT)
    for y in range(TILE):
        for x in range(TILE):
            n = (x * 5 + y * 3 + variant * 11) % 9
            if n == 0:
                t.p(x, y, DIRT_DK)
            elif n == 2:
                t.p(x, y, shade(DIRT, 16))
    t.hline(0, 0, TILE, shade(DIRT_DK, -8))
    return t


def water_tile(variant: int) -> Pix:
    t = Pix(TILE, TILE, WATER)
    for y in range(TILE):
        wave = WATER_HI if (y + variant) % 4 == 0 else WATER
        t.hline(0, y, TILE, wave if y % 2 == 0 else WATER_DK if y % 5 == 0 else WATER)
    t.p(3 + variant, 4, WATER_HI)
    t.p(10, 11, CREAM)
    return t


def rug_tile(variant: int) -> Pix:
    t = Pix(TILE, TILE, RUG)
    t.rect(1, 1, 14, 14, shade(RUG, 12 if variant % 2 == 0 else -8))
    t.rect(3, 3, 10, 10, RUG_DK)
    t.rect(5, 5, 6, 6, GOLD)
    t.p(7, 7, CREAM)
    t.hline(0, 0, TILE, UMBER)
    t.vline(0, 0, TILE, UMBER)
    return t


def wall_timber() -> Pix:
    t = Pix(TILE, TILE, WALNUT)
    t.rect(0, 0, TILE, 3, OAK_DK)
    t.hline(0, 3, TILE, HONEY)
    t.rect(0, 12, TILE, 4, OAK_DK)
    t.vline(4, 3, 9, OAK)
    t.vline(11, 3, 9, OAK)
    t.p(7, 7, BRASS)
    return t


def wall_cave() -> Pix:
    t = limestone_tile(1)
    t.rect(0, 0, TILE, 4, shade(LIME_DK, -10))
    t.p(3, 6, MOSS)
    t.p(12, 9, MOSS_LT)
    return t


def player_frame(facing: str, frame: int, idle: bool) -> Pix:
    p = Pix(CHAR_W, CHAR_H)
    bob = 0 if idle else (1 if frame % 2 else 0)
    step = 0 if idle else ((frame % 4) - 1)
    p.shadow(8, 22, 5, 2)
    # legs / boots
    p.rect(5, 16 + bob, 2, 4, shade(OAK_DK, 8))
    p.rect(9, 16 + bob, 2, 4, shade(OAK_DK, 8))
    p.rect(4 + (1 if step > 0 else 0), 20 + bob, 3, 2, BOOT)
    p.rect(9 - (1 if step < 0 else 0), 20 + bob, 3, 2, BOOT)
    # torso + apron
    p.rect(4, 10 + bob, 8, 7, (92, 58, 42, 255))
    p.rect(5, 11 + bob, 6, 6, APRON)
    p.rect(6, 11 + bob, 4, 2, CREAM)
    p.rect(7, 13 + bob, 2, 3, OAK)
    p.p(7, 14 + bob, GOLD)
    arm = 0 if idle else (1 if frame % 2 == 0 else -1)
    p.rect(2, 11 + bob + (1 if arm > 0 else 0), 2, 5, SKIN)
    p.rect(12, 11 + bob + (1 if arm < 0 else 0), 2, 5, SKIN)
    # head + brewer cap
    p.rect(5, 4 + bob, 6, 6, SKIN)
    p.rect(6, 5 + bob, 4, 2, shade(SKIN, 18))
    p.rect(4, 2 + bob, 8, 3, (64, 40, 28, 255))
    p.rect(5, 1 + bob, 6, 2, HAIR)
    p.rect(3, 4 + bob, 10, 1, shade(HAIR, -8))
    p.p(8, 2 + bob, BRASS)
    p.rect(12, 13 + bob, 2, 3, BRASS)
    p.p(12, 14 + bob, GOLD)
    if facing == "down":
        p.p(6, 7 + bob, INK)
        p.p(9, 7 + bob, INK)
        p.hline(7, 9 + bob, 2, SKIN_DK)
    elif facing == "up":
        p.rect(5, 4 + bob, 6, 6, HAIR)
        p.rect(6, 3 + bob, 4, 2, shade(HAIR, 16))
        p.rect(4, 10 + bob, 8, 2, (92, 58, 42, 255))
    elif facing == "left":
        p.rect(5, 4 + bob, 5, 6, SKIN)
        p.rect(4, 2 + bob, 6, 3, HAIR)
        p.p(6, 7 + bob, INK)
        p.rect(2, 11 + bob + (1 if arm > 0 else 0), 2, 5, SKIN)
        p.rect(11, 13 + bob, 2, 3, BRASS)
    elif facing == "right":
        left = player_frame("left", frame, idle)
        out = Pix(CHAR_W, CHAR_H)
        out.im = left.im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        out.px = out.im.load()
        return out
    p.outline_opaque(INK)
    return p


def npc_frame(kind: str, facing: str, frame: int, idle: bool) -> Pix:
    p = Pix(CHAR_W, CHAR_H)
    bob = 0 if idle else (frame % 2)
    step = 0 if idle else ((frame % 4) - 1)
    p.shadow(8, 22, 5, 2)
    if kind == "thorne":
        coat, hat, hair = LAB, shade(HAIR, 20), shade(HAIR, 24)
        pants = SLATE_DK
        accent = SLATE
    elif kind == "patron_b":
        coat, hat, hair = EMERALD, INDIGO, (48, 36, 28, 255)
        pants = shade(OAK_DK, 8)
        accent = GOLD
    elif kind == "patron_c":
        coat, hat, hair = VELVET, (72, 40, 32, 255), (120, 64, 40, 255)
        pants = shade(OAK_DK, 8)
        accent = CREAM
    else:
        coat, hat, hair = shade(OAK, -8), INDIGO, HAIR
        pants = shade(OAK_DK, 8)
        accent = (245, 181, 168, 255)
    p.rect(5, 16 + bob, 2, 4, pants)
    p.rect(9, 16 + bob, 2, 4, pants)
    p.rect(4 + (1 if step > 0 else 0), 20 + bob, 3, 2, BOOT)
    p.rect(9 - (1 if step < 0 else 0), 20 + bob, 3, 2, BOOT)
    p.rect(4, 10 + bob, 8, 7, coat)
    p.rect(5, 11 + bob, 6, 2, shade(coat, 18))
    if kind == "thorne":
        p.vline(8, 11 + bob, 5, LAB_DK)
        p.rect(5, 15 + bob, 6, 1, SLATE)
    p.rect(2, 11 + bob, 2, 5, SKIN if kind != "thorne" else LAB)
    p.rect(12, 11 + bob, 2, 5, SKIN if kind != "thorne" else LAB)
    p.rect(5, 4 + bob, 6, 6, SKIN)
    p.rect(6, 5 + bob, 4, 2, shade(SKIN, 16))
    p.rect(4, 2 + bob, 8, 3, hair)
    p.rect(5, 1 + bob, 6, 2, hat)
    if facing == "down":
        p.p(6, 7 + bob, INK)
        p.p(9, 7 + bob, INK)
        p.hline(7, 9 + bob, 2, SKIN_DK)
        if kind == "thorne":
            p.hline(5, 7 + bob, 2, SLATE)
            p.hline(9, 7 + bob, 2, SLATE)
            p.p(8, 7 + bob, SLATE)
            p.p(6, 7 + bob, CREAM)
            p.p(9, 7 + bob, CREAM)
    elif facing == "up":
        p.rect(5, 4 + bob, 6, 6, hair)
        p.rect(4, 2 + bob, 8, 3, hat)
    elif facing == "left":
        p.rect(5, 4 + bob, 5, 6, SKIN)
        p.rect(4, 2 + bob, 6, 3, hair)
        p.p(6, 7 + bob, INK)
        if kind == "thorne":
            p.hline(5, 7 + bob, 3, SLATE)
            p.p(6, 7 + bob, CREAM)
    elif facing == "right":
        left = npc_frame(kind, "left", frame, idle)
        out = Pix(CHAR_W, CHAR_H)
        out.im = left.im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        out.px = out.im.load()
        return out
    if kind != "thorne":
        p.p(8, 13 + bob, accent)
    p.outline_opaque(INK)
    return p


def mash_tun(frame: int) -> Pix:
    p = Pix(32, 40)
    p.shadow(16, 37, 12, 2)
    for y in range(12, 32):
        for x in range(4, 28):
            nx = (x - 16) / 12
            if abs(nx) > 1:
                continue
            lit = int(28 * (1 - abs(nx + 0.35)))
            p.p(x, y, shade(COPPER, lit - 10))
    p.rect(4, 11, 24, 2, BRASS)
    p.rect(4, 31, 24, 2, shade(COPPER, -40))
    p.rect(6, 7, 20, 5, shade(COPPER, 20))
    foam_y = 8 - (frame % 2)
    p.rect(8, foam_y + 1, 16, 3, AMBER)
    p.hline(9, foam_y + 1, 14, GOLD)
    for i in range(4):
        h = 2 + ((frame + i) % 3)
        p.rect(9 + i * 4, foam_y - h, 3, h + 1, CREAM)
        p.p(10 + i * 4, foam_y - h - 1, GOLD)
    p.rect(7, 14, 2, 12, COPPER_HI)
    p.outline_opaque(INK)
    return p


def boil_kettle() -> Pix:
    p = Pix(32, 40)
    p.shadow(16, 37, 12, 2)
    for y in range(10, 32):
        for x in range(5, 27):
            nx = (x - 16) / 11
            if abs(nx) <= 1:
                p.p(x, y, shade(COPPER, int(24 * (1 - abs(nx + 0.3))) - 6))
    p.rect(5, 9, 22, 2, BRASS)
    p.rect(5, 31, 22, 2, shade(COPPER, -36))
    p.rect(14, 4, 4, 6, BRASS)
    p.rect(12, 3, 8, 2, GOLD)
    p.rect(8, 16, 3, 10, COPPER_HI)
    p.rect(22, 18, 6, 3, BRASS)
    p.outline_opaque(INK)
    return p


def tank(kind: str, fill: int) -> Pix:
    p = Pix(24, 36)
    p.shadow(12, 33, 9, 2)
    body = STEEL if kind != "filter" else shade(HONEY, 10)
    hi = STEEL_HI if kind != "filter" else CREAM
    dk = STEEL_DK if kind != "filter" else OAK
    for y in range(6, 30):
        for x in range(4, 20):
            nx = (x - 12) / 8
            if abs(nx) <= 1:
                p.p(x, y, shade(body, int(18 * (1 - abs(nx + 0.35))) - 4))
    p.rect(4, 5, 16, 2, hi)
    p.rect(4, 29, 16, 2, dk)
    p.rect(10, 2, 4, 4, BRASS)
    fill_h = max(0, min(20, fill * 5))
    if fill_h:
        liquid = AMBER if kind != "bbt" else GOLD
        p.rect(6, 28 - fill_h, 12, fill_h, liquid)
        p.hline(6, 28 - fill_h, 12, FOAM)
    p.rect(6, 10, 2, 14, hi)
    if kind == "fv":
        p.rect(10, 16, 4, 3, BRASS)
    elif kind == "bbt":
        p.rect(18, 14, 4, 3, BRASS)
    p.outline_opaque(INK)
    return p


def barrel(horizontal: bool = False) -> Pix:
    p = Pix(20, 24)
    p.shadow(10, 22, 7, 2)
    if horizontal:
        p.rect(2, 8, 16, 11, OAK)
        p.rect(3, 9, 14, 3, OAK_LT)
        p.hline(2, 13, 16, (70, 70, 78, 255))
        p.hline(2, 17, 16, (70, 70, 78, 255))
        p.rect(9, 12, 2, 2, BRASS)
    else:
        for y in range(4, 20):
            for x in range(4, 16):
                nx = (x - 10) / 6
                if abs(nx) <= 1:
                    p.p(x, y, shade(OAK, int(22 * (1 - abs(nx + 0.3))) - 8))
        p.hline(4, 7, 12, (78, 74, 82, 255))
        p.hline(4, 12, 12, (78, 74, 82, 255))
        p.hline(4, 17, 12, (78, 74, 82, 255))
        p.rect(9, 2, 2, 3, BRASS)
    p.outline_opaque(INK)
    return p


def tapwall() -> Pix:
    p = Pix(48, 32)
    p.shadow(24, 30, 20, 2)
    p.rect(2, 8, 44, 20, OAK)
    p.rect(2, 8, 44, 3, OAK_LT)
    p.rect(2, 25, 44, 3, BRASS)
    p.rect(4, 4, 40, 5, WALNUT)
    for x in (8, 18, 28, 38):
        p.rect(x, 2, 4, 8, BRASS)
        p.rect(x + 1, 1, 2, 2, AMBER)
        p.rect(x, 10, 4, 6, GOLD)
    p.outline_opaque(INK)
    return p


def table() -> Pix:
    p = Pix(24, 20)
    p.shadow(12, 18, 9, 2)
    p.rect(2, 4, 20, 8, OAK)
    p.rect(3, 5, 18, 3, OAK_LT)
    p.rect(4, 12, 3, 6, OAK_DK)
    p.rect(17, 12, 3, 6, OAK_DK)
    p.outline_opaque(INK)
    return p


def stool() -> Pix:
    p = Pix(12, 16)
    p.shadow(6, 14, 4, 1)
    p.rect(2, 4, 8, 3, OAK_LT)
    p.rect(3, 7, 2, 6, OAK_DK)
    p.rect(7, 7, 2, 6, OAK_DK)
    p.outline_opaque(INK)
    return p


def chalkboard() -> Pix:
    p = Pix(28, 24)
    p.rect(1, 1, 26, 18, OAK)
    p.rect(3, 3, 22, 14, (36, 52, 44, 255))
    p.hline(5, 6, 14, CREAM)
    p.hline(5, 9, 10, GOLD)
    p.hline(5, 12, 16, CREAM)
    p.rect(12, 19, 4, 4, OAK_DK)
    p.outline_opaque(INK)
    return p


def door(kind: str) -> Pix:
    p = Pix(16, 24)
    p.shadow(8, 22, 6, 1)
    trim, body = (BRASS, OAK) if kind == "timber" else (GOLD, OAK_DK)
    p.rect(2, 3, 12, 19, body)
    p.rect(4, 6, 8, 14, shade(body, 18))
    p.rect(1, 1, 14, 3, trim)
    p.rect(10, 12, 2, 2, GOLD)
    p.outline_opaque(INK)
    return p


def stairs() -> Pix:
    p = Pix(16, 24)
    for i in range(6):
        y = 2 + i * 3
        p.rect(2, y, 12, 2, OAK_LT)
        p.hline(2, y, 12, HONEY)
        p.rect(2, y + 2, 12, 1, OAK_DK)
    p.vline(1, 1, 22, BRASS)
    p.vline(14, 1, 22, BRASS)
    p.outline_opaque(INK)
    return p


def lantern(frame: int) -> Pix:
    p = Pix(12, 20)
    glow = GOLD if frame % 2 == 0 else AMBER
    if frame % 4 == 3:
        glow = CREAM
    p.rect(5, 1, 2, 3, OAK_DK)
    p.rect(3, 4, 6, 8, BRASS)
    p.rect(4, 5, 4, 6, glow)
    p.p(5, 7, CREAM)
    p.outline_opaque(INK)
    return p


def hop_trellis(stage: int) -> Pix:
    p = Pix(16, 32)
    p.shadow(8, 30, 6, 1)
    p.vline(3, 2, 28, OAK_DK)
    p.vline(12, 2, 28, OAK_DK)
    p.hline(3, 4, 10, OAK)
    p.hline(3, 14, 10, OAK)
    p.hline(3, 24, 10, OAK)
    if stage >= 1:
        p.rect(6, 22, 4, 6, HOP)
    if stage >= 2:
        p.rect(5, 12, 6, 12, HOP)
        p.p(7, 14, HOP_LT)
        p.p(9, 18, HOP_LT)
    if stage >= 3:
        p.rect(4, 4, 8, 20, HOP)
        p.rect(6, 6, 4, 4, HOP_LT)
        p.p(5, 10, GOLD)
        p.p(10, 16, GOLD)
        p.p(7, 22, HOP_LT)
    p.outline_opaque(INK)
    return p


def raised_bed(watered: bool) -> Pix:
    p = Pix(24, 16)
    p.rect(1, 4, 22, 10, OAK)
    p.rect(3, 6, 18, 6, DIRT_DK if watered else DIRT)
    if watered:
        p.p(6, 8, WATER)
        p.p(12, 9, WATER_HI)
        p.p(17, 8, WATER)
    p.p(8, 7, HOP)
    p.p(14, 8, HOP_LT)
    p.outline_opaque(INK)
    return p


def breeding_bench() -> Pix:
    p = Pix(32, 20)
    p.shadow(16, 18, 12, 2)
    p.rect(2, 6, 28, 8, OAK)
    p.rect(3, 7, 26, 3, OAK_LT)
    p.rect(4, 14, 3, 4, OAK_DK)
    p.rect(25, 14, 3, 4, OAK_DK)
    p.rect(8, 3, 6, 4, HOP)
    p.rect(18, 3, 6, 4, HOP_LT)
    p.p(10, 4, GOLD)
    p.outline_opaque(INK)
    return p


def water_pump() -> Pix:
    p = Pix(16, 24)
    p.shadow(8, 22, 6, 1)
    p.rect(5, 10, 6, 12, STONE)
    p.rect(6, 11, 4, 4, WATER)
    p.rect(4, 6, 8, 5, SLATE)
    p.rect(11, 4, 3, 8, BRASS)
    p.rect(10, 3, 5, 2, GOLD)
    p.outline_opaque(INK)
    return p


def well() -> Pix:
    p = Pix(20, 20)
    p.shadow(10, 18, 8, 2)
    p.rect(3, 8, 14, 10, STONE)
    p.rect(5, 10, 10, 6, WATER_DK)
    p.rect(6, 11, 8, 3, WATER)
    p.rect(2, 6, 16, 3, OAK)
    p.vline(4, 2, 6, OAK_DK)
    p.vline(15, 2, 6, OAK_DK)
    p.hline(4, 2, 12, OAK)
    p.outline_opaque(INK)
    return p


def pine_tree() -> Pix:
    p = Pix(16, 32)
    p.shadow(8, 30, 6, 1)
    p.rect(7, 22, 3, 8, OAK_DK)
    p.rect(3, 14, 10, 10, PINE)
    p.rect(4, 8, 8, 8, shade(PINE, 12))
    p.rect(5, 3, 6, 7, PINE)
    p.p(7, 5, GRASS_LT)
    p.p(6, 12, MOSS_LT)
    p.outline_opaque(INK)
    return p


def wild_hop() -> Pix:
    p = Pix(16, 20)
    p.vline(8, 4, 14, HOP)
    p.rect(4, 6, 4, 3, HOP_LT)
    p.rect(9, 9, 4, 3, HOP)
    p.p(7, 5, GOLD)
    p.outline_opaque(INK)
    return p


def forage_plant() -> Pix:
    p = Pix(12, 12)
    p.rect(5, 6, 2, 5, GRASS_DK)
    p.rect(3, 3, 6, 4, GRASS_LT)
    p.p(5, 2, GOLD)
    p.outline_opaque(INK)
    return p


def pipe_tile(color: tuple[int, int, int, int], horiz: bool) -> Pix:
    p = Pix(TILE, TILE)
    if horiz:
        p.rect(0, 6, TILE, 4, color)
        p.hline(0, 6, TILE, shade(color, 28))
        p.hline(0, 9, TILE, shade(color, -28))
    else:
        p.rect(6, 0, 4, TILE, color)
        p.vline(6, 0, TILE, shade(color, 28))
        p.vline(9, 0, TILE, shade(color, -28))
    return p


def pipe_loop(color: tuple[int, int, int, int]) -> Pix:
    p = Pix(24, 24)
    p.rect(4, 4, 16, 4, color)
    p.rect(4, 16, 16, 4, color)
    p.rect(4, 4, 4, 16, color)
    p.rect(16, 4, 4, 16, color)
    p.hline(4, 4, 16, shade(color, 28))
    p.outline_opaque(INK)
    return p


def cave_rock() -> Pix:
    p = Pix(16, 16)
    p.rect(2, 6, 12, 8, LIME_DK)
    p.rect(4, 4, 8, 4, LIME)
    p.p(6, 8, MOSS)
    p.outline_opaque(INK)
    return p


def pint() -> Pix:
    p = Pix(12, 16)
    p.rect(3, 5, 6, 9, GOLD)
    p.rect(3, 3, 6, 3, FOAM)
    p.rect(9, 7, 2, 4, CREAM)
    p.outline_opaque(INK)
    return p


def badge_bang() -> Pix:
    p = Pix(12, 16)
    p.rect(2, 1, 8, 9, GOLD)
    p.rect(5, 10, 2, 3, GOLD)
    p.rect(5, 3, 2, 4, INK)
    p.p(5, 8, INK)
    p.outline_opaque(UMBER)
    return p


def badge_e() -> Pix:
    p = Pix(20, 12)
    p.rect(1, 1, 18, 10, GOLD)
    p.rect(5, 3, 2, 6, INK)
    p.rect(5, 3, 8, 2, INK)
    p.rect(5, 5, 6, 2, INK)
    p.rect(5, 7, 8, 2, INK)
    p.outline_opaque(UMBER)
    return p


def badge_a() -> Pix:
    p = Pix(20, 12)
    p.rect(1, 1, 18, 10, GOLD)
    p.rect(8, 3, 4, 2, INK)
    p.rect(7, 5, 2, 4, INK)
    p.rect(11, 5, 2, 4, INK)
    p.rect(8, 6, 4, 2, INK)
    p.outline_opaque(UMBER)
    return p


def medal(kind: str) -> Pix:
    p = Pix(16, 16)
    if kind == "gold":
        metal, ribbon = GOLD, VELVET
    elif kind == "silver":
        metal, ribbon = STEEL_HI, SLATE
    else:
        metal, ribbon = COPPER, OAK_DK
    p.rect(6, 1, 4, 5, ribbon)
    p.rect(4, 6, 8, 8, metal)
    p.rect(6, 8, 4, 4, CREAM)
    p.p(7, 9, metal)
    p.outline_opaque(INK)
    return p


def trophy() -> Pix:
    p = Pix(16, 20)
    p.rect(4, 2, 8, 8, GOLD)
    p.rect(5, 3, 6, 3, CREAM)
    p.rect(2, 4, 2, 4, BRASS)
    p.rect(12, 4, 2, 4, BRASS)
    p.rect(7, 10, 2, 4, BRASS)
    p.rect(4, 14, 8, 3, OAK)
    p.rect(5, 17, 6, 2, OAK_DK)
    p.outline_opaque(INK)
    return p


def banner() -> Pix:
    p = Pix(128, 40, (0, 0, 0, 0))
    p.rect(2, 2, 124, 36, OAK_DK)
    p.rect(4, 4, 120, 32, WALNUT)
    p.rect(6, 6, 116, 28, GOLD)
    p.hline(6, 6, 116, CREAM)
    ink = INK

    def blit_letter(ox: int, oy: int, rows: list[str]) -> None:
        for y, row in enumerate(rows):
            for x, ch in enumerate(row):
                if ch == "#":
                    p.rect(ox + x * 2, oy + y * 2, 2, 2, ink)

    glyphs = {
        "N": ["#.#", "###", "###", "#.#", "#.#"],
        "O": ["###", "#.#", "#.#", "#.#", "###"],
        "B": ["##.", "#.#", "##.", "#.#", "##."],
        "L": ["#..", "#..", "#..", "#..", "###"],
        "E": ["###", "#..", "##.", "#..", "###"],
        "I": ["###", ".#.", ".#.", ".#.", "###"],
        "Q": ["###", "#.#", "#.#", "###", "..#"],
        "U": ["#.#", "#.#", "#.#", "#.#", "###"],
        "D": ["##.", "#.#", "#.#", "#.#", "##."],
    }
    word = "NOBLE LIQUID"
    x = 10
    for ch in word:
        if ch == " ":
            x += 6
            continue
        blit_letter(x, 14, glyphs[ch])
        x += 9
    p.rect(8, 10, 4, 4, HOP)
    p.rect(116, 10, 4, 4, HOP_LT)
    p.outline_opaque(UMBER)
    return p


def sack() -> Pix:
    p = Pix(16, 16)
    p.rect(3, 4, 10, 10, (196, 164, 96, 255))
    p.rect(5, 6, 6, 6, (220, 190, 120, 255))
    p.rect(6, 2, 4, 3, OAK)
    p.outline_opaque(INK)
    return p


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    manifest: dict[str, object] = {
        "tile": TILE,
        "character": [CHAR_W, CHAR_H],
        "files": [],
    }

    def keep(rel: str, im: Image.Image) -> None:
        save(im, rel)
        manifest["files"].append(rel)

    for facing in ("down", "up", "left", "right"):
        for i in range(2):
            keep(f"player/idle_{facing}_{i}.png", player_frame(facing, i, True).im)
        for i in range(4):
            keep(f"player/walk_{facing}_{i}.png", player_frame(facing, i, False).im)

    for kind in ("patron_a", "patron_b", "patron_c", "thorne"):
        folder = "npc"
        for facing in ("down", "up", "left", "right"):
            for i in range(2):
                keep(f"{folder}/{kind}_idle_{facing}_{i}.png", npc_frame(kind, facing, i, True).im)
            for i in range(4):
                keep(f"{folder}/{kind}_walk_{facing}_{i}.png", npc_frame(kind, facing, i, False).im)

    for i in range(3):
        keep(f"props/mash_{i}.png", mash_tun(i).im)
    keep("props/kettle.png", boil_kettle().im)
    for fill in range(5):
        keep(f"props/fv_{fill}.png", tank("fv", fill).im)
        keep(f"props/filter_{fill}.png", tank("filter", fill).im)
        keep(f"props/bbt_{fill}.png", tank("bbt", fill).im)
    keep("props/barrel.png", barrel(False).im)
    keep("props/barrel_h.png", barrel(True).im)
    keep("props/tapwall.png", tapwall().im)
    keep("props/table.png", table().im)
    keep("props/stool.png", stool().im)
    keep("props/chalkboard.png", chalkboard().im)
    keep("props/door_timber.png", door("timber").im)
    keep("props/door_plain.png", door("plain").im)
    keep("props/stairs.png", stairs().im)
    for i in range(4):
        keep(f"props/lantern_{i}.png", lantern(i).im)
    for stage in range(4):
        keep(f"props/hop_{stage}.png", hop_trellis(stage).im)
    keep("props/bed.png", raised_bed(False).im)
    keep("props/bed_wet.png", raised_bed(True).im)
    keep("props/bench.png", breeding_bench().im)
    keep("props/pump.png", water_pump().im)
    keep("props/well.png", well().im)
    keep("props/pine.png", pine_tree().im)
    keep("props/wild_hop.png", wild_hop().im)
    keep("props/plant.png", forage_plant().im)
    keep("props/pipe_copper_h.png", pipe_tile(PIPE_CU, True).im)
    keep("props/pipe_copper_v.png", pipe_tile(PIPE_CU, False).im)
    keep("props/pipe_blue_h.png", pipe_tile(PIPE_BL, True).im)
    keep("props/pipe_blue_v.png", pipe_tile(PIPE_BL, False).im)
    keep("props/pipe_green_h.png", pipe_tile(PIPE_GN, True).im)
    keep("props/pipe_green_v.png", pipe_tile(PIPE_GN, False).im)
    keep("props/loop_copper.png", pipe_loop(PIPE_CU).im)
    keep("props/loop_blue.png", pipe_loop(PIPE_BL).im)
    keep("props/loop_green.png", pipe_loop(PIPE_GN).im)
    keep("props/rock.png", cave_rock().im)
    keep("props/pint.png", pint().im)
    keep("props/sack.png", sack().im)
    keep("props/badge_bang.png", badge_bang().im)
    keep("props/badge_e.png", badge_e().im)
    keep("props/badge_a.png", badge_a().im)
    keep("props/medal_gold.png", medal("gold").im)
    keep("props/medal_silver.png", medal("silver").im)
    keep("props/medal_bronze.png", medal("bronze").im)
    keep("props/trophy.png", trophy().im)
    keep("ui/banner.png", banner().im)

    for i in range(4):
        keep(f"tiles/wood_{i}.png", wood_tile(HONEY, i).im)
        keep(f"tiles/timber_{i}.png", wood_tile(OAK, i, 8).im)
        keep(f"tiles/stone_{i}.png", stone_tile(i).im)
        keep(f"tiles/lime_{i}.png", limestone_tile(i).im)
        keep(f"tiles/grass_{i}.png", grass_tile(i).im)
        keep(f"tiles/dirt_{i}.png", dirt_tile(i).im)
        keep(f"tiles/water_{i}.png", water_tile(i).im)
        keep(f"tiles/rug_{i}.png", rug_tile(i).im)
    keep("tiles/wall_timber.png", wall_timber().im)
    keep("tiles/wall_cave.png", wall_cave().im)
    keep("tiles/wall_stone.png", stone_tile(2).im)

    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    total = sum((OUT / rel).stat().st_size for rel in manifest["files"])
    print(f"wrote {len(manifest['files'])} sprites, {total} bytes")


if __name__ == "__main__":
    main()
