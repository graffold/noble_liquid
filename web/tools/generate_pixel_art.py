#!/usr/bin/env python3
"""Deterministic modern-retro pixel art for the Noble Liquid web teaser.

Every sprite is drawn on a small integer grid with colored outlines, multi-tone
shading, rim light, and a contact shadow. Room maps are baked from 16x16 tiles
so the Godot scene can stay tiny and nearest-neighbor crisp.
"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "sprites"
TILE = 16
ROOM = (960, 720)

# Warm palettes. Outlines are espresso or indigo, never pure black.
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
        if y % plank_h == plank_h - 1:
            t.hline(0, y, TILE, shade(base, -18))
    seam = 5 + (variant * 3) % 7
    t.vline(seam, 0, TILE, shade(base, -36))
    gx = 3 + (variant * 5) % 10
    t.p(gx, 3 + variant % 4, shade(base, -28))
    t.p(gx + 1, 4 + variant % 3, shade(base, 24))
    t.p(12 - variant, 11, shade(base, -22))
    t.p(2, 2 + variant, BRASS)
    t.p(13, 10, shade(BRASS, -20))
    if variant % 2 == 0:
        t.rect(7, 5, 3, 2, shade(base, -34))
        t.p(8, 5, shade(base, 18))
        t.p(9, 6, shade(base, -12))
    else:
        t.p(4, 12, shade(base, 20))
        t.p(10, 6, shade(base, -16))
    return t


def stone_tile(variant: int) -> Pix:
    t = Pix(TILE, TILE, SLATE_DK)
    colors = [SLATE, shade(SLATE, 14), shade(SLATE, -12), (78, 70, 88, 255)]
    ox = variant % 3
    oy = (variant * 2) % 3
    t.rect(1 + ox, 1, 6, 6, colors[variant % 4])
    t.rect(8, 2 + oy, 7, 5, colors[(variant + 1) % 4])
    t.rect(2, 8, 5, 6, colors[(variant + 2) % 4])
    t.rect(8, 9, 6, 5, colors[(variant + 3) % 4])
    t.hline(0, 0, TILE, INDIGO)
    t.vline(0, 0, TILE, INDIGO)
    if variant % 2 == 0:
        t.p(4, 4, MOSS)
        t.p(5, 5, shade(MOSS, 16))
        t.p(11, 12, shade(MOSS, -8))
    else:
        t.p(10, 6, shade(SLATE, -24))
        t.p(3, 12, shade(SLATE, 20))
    return t


def wall_face(kind: str) -> Pix:
    t = Pix(TILE, TILE)
    if kind == "hall":
        t.rect(0, 0, TILE, TILE, TERR)
        for y in range(0, TILE, 4):
            t.hline(0, y, TILE, shade(BRICK, -16))
            off = 0 if (y // 4) % 2 == 0 else 4
            for x in range(off, TILE, 8):
                t.vline(x, y, 4, shade(BRICK, -22))
                t.p(x + 2, y + 1, shade(TERR, 18))
        t.hline(0, 0, TILE, OAK_LT)
        t.hline(0, 1, TILE, OAK)
    elif kind == "cellar":
        t.rect(0, 0, TILE, TILE, SLATE_DK)
        t.rect(1, 1, 6, 6, SLATE)
        t.rect(8, 2, 7, 5, shade(SLATE, -10))
        t.rect(2, 8, 12, 6, shade(SLATE, 8))
        t.p(4, 3, MOSS)
        t.p(12, 11, shade(INDIGO, 20))
        t.hline(0, 0, TILE, INDIGO)
    else:
        t.rect(0, 0, TILE, TILE, WALNUT)
        for y in range(TILE):
            t.hline(0, y, TILE, shade(WALNUT, (y % 5) - 2))
        t.rect(0, 0, TILE, 3, EMERALD)
        t.hline(0, 3, TILE, BRASS)
        t.p(3, 8, GOLD)
        t.p(12, 10, shade(CHERRY, 20))
    return t


def wall_cap(kind: str) -> Pix:
    t = Pix(TILE, 8)
    if kind == "cellar":
        t.rect(0, 0, TILE, 8, shade(SLATE, 10))
        t.hline(0, 0, TILE, shade(SLATE, 28))
        t.hline(0, 7, TILE, INDIGO)
    elif kind == "tap":
        t.rect(0, 0, TILE, 8, OAK)
        t.hline(0, 0, TILE, OAK_LT)
        t.hline(0, 7, TILE, UMBER)
        t.p(4, 3, BRASS)
    else:
        t.rect(0, 0, TILE, 8, OAK_LT)
        t.hline(0, 0, TILE, HONEY)
        t.hline(0, 7, TILE, OAK_DK)
        t.p(8, 3, BRASS)
    return t


def bake_room(kind: str) -> Image.Image:
    canvas = Pix(ROOM[0], ROOM[1], UMBER)
    if kind == "hall":
        floors = [wood_tile(HONEY, i) for i in range(4)]
        wall = "hall"
    elif kind == "cellar":
        floors = [stone_tile(i) for i in range(4)]
        wall = "cellar"
    else:
        floors = [wood_tile(CHERRY, i, 8) for i in range(4)]
        wall = "tap"
    face = wall_face(wall)
    cap = wall_cap(wall)
    cols = ROOM[0] // TILE
    rows = ROOM[1] // TILE
    for ty in range(rows):
        for tx in range(cols):
            tile = floors[(tx * 3 + ty * 5 + (tx * ty) % 3) % 4]
            canvas.paste(tile, tx * TILE, ty * TILE)
    # 2.5D walls: cap, face, baseboard, cast shadow
    for tx in range(cols):
        canvas.paste(cap, tx * TILE, 0)
        canvas.paste(face, tx * TILE, 8)
        canvas.paste(face, tx * TILE, 24)
        canvas.rect(tx * TILE, 40, TILE, 3, UMBER if kind != "cellar" else INDIGO)
        for i in range(10):
            canvas.hline(tx * TILE, 43 + i, TILE, (42, 24, 18, 70 - i * 6))
    for ty in range(rows):
        canvas.paste(face, 0, ty * TILE)
        canvas.paste(face, ROOM[0] - TILE, ty * TILE)
        canvas.rect(TILE, ty * TILE, 4, TILE, (42, 24, 18, 50))
        canvas.rect(ROOM[0] - TILE - 4, ty * TILE, 4, TILE, (42, 24, 18, 50))
    for tx in range(cols):
        canvas.paste(face, tx * TILE, ROOM[1] - TILE)
        canvas.rect(tx * TILE, ROOM[1] - TILE - 3, TILE, 3, UMBER)
    # warm floor pools
    pools = {
        "hall": [(180, 220, AMBER), (520, 260, GOLD), (760, 200, COPPER_HI)],
        "cellar": [(160, 180, AMBER), (780, 200, AMBER), (480, 360, (120, 90, 160, 255))],
        "taproom": [(200, 180, AMBER), (540, 220, GOLD), (700, 420, COPPER_HI)],
    }[kind]
    overlay = Image.new("RGBA", ROOM, (0, 0, 0, 0))
    opx = overlay.load()
    for cx, cy, col in pools:
        for y in range(cy - 70, cy + 70):
            for x in range(cx - 90, cx + 90):
                if 0 <= x < ROOM[0] and 0 <= y < ROOM[1]:
                    d = ((x - cx) / 90) ** 2 + ((y - cy) / 70) ** 2
                    if d < 1:
                        a = int(48 * (1 - d))
                        opx[x, y] = (col[0], col[1], col[2], a)
    canvas.im.alpha_composite(overlay)
    # warm vignette, never grey
    vig = Image.new("RGBA", ROOM, (0, 0, 0, 0))
    vpx = vig.load()
    for y in range(ROOM[1]):
        for x in range(ROOM[0]):
            edge = min(x, y, ROOM[0] - 1 - x, ROOM[1] - 1 - y)
            if edge < 28:
                a = int((28 - edge) * 3.2)
                vpx[x, y] = (42, 22, 14, min(120, a))
    canvas.im.alpha_composite(vig)
    return canvas.im


def player_frame(facing: str, frame: int, idle: bool) -> Pix:
    p = Pix(32, 48)
    bob = 0 if idle else (1 if frame % 2 else 0)
    step = 0 if idle else ((frame % 4) - 1)
    p.shadow(16, 45, 10, 3)
    # legs and boots
    p.rect(11, 33 + bob, 4, 8, shade(OAK_DK, 8))
    p.rect(17, 33 + bob, 4, 8, shade(OAK_DK, 8))
    p.rect(10 + step, 40 + bob, 5, 4, BOOT)
    p.rect(17 - step, 40 + bob, 5, 4, BOOT)
    p.hline(10 + step, 40 + bob, 5, shade(BOOT, 18))
    # shirt and apron
    p.rect(9, 19 + bob, 14, 15, (92, 58, 42, 255))
    p.rect(10, 20 + bob, 12, 14, APRON)
    p.rect(11, 21 + bob, 10, 3, CREAM)
    p.vline(10, 20 + bob, 14, shade(APRON, -28))
    p.vline(21, 21 + bob, 12, shade(APRON, 12))
    p.rect(14, 25 + bob, 4, 6, OAK)
    p.p(15, 26 + bob, GOLD)
    # arms swing
    arm = 0 if idle else (1 if frame % 2 == 0 else -1)
    p.rect(6, 20 + bob + arm, 3, 9, SKIN)
    p.rect(23, 20 + bob - arm, 3, 9, SKIN)
    p.rect(6, 28 + bob + arm, 3, 2, SKIN_DK)
    # head
    p.rect(10, 8 + bob, 12, 11, SKIN)
    p.rect(11, 9 + bob, 10, 3, shade(SKIN, 18))
    p.rect(12, 17 + bob, 8, 2, SKIN_DK)
    # cap with brim
    p.rect(9, 5 + bob, 14, 5, (64, 40, 28, 255))
    p.rect(10, 4 + bob, 12, 3, HAIR)
    p.rect(8, 9 + bob, 16, 2, shade(HAIR, -8))
    p.p(15, 6 + bob, BRASS)
    # mug
    p.rect(22, 27 + bob, 5, 6, BRASS)
    p.rect(23, 28 + bob, 3, 3, GOLD)
    p.p(27, 29 + bob, BRASS)
    if facing == "down":
        p.rect(13, 12 + bob, 2, 2, INK)
        p.rect(18, 12 + bob, 2, 2, INK)
        p.p(13, 12 + bob, CREAM)
        p.p(18, 12 + bob, CREAM)
        p.hline(14, 16 + bob, 4, SKIN_DK)
    elif facing == "up":
        p.rect(10, 8 + bob, 12, 11, HAIR)
        p.rect(11, 7 + bob, 10, 4, shade(HAIR, 16))
        p.rect(12, 18 + bob, 8, 2, SKIN_DK)
        p.rect(9, 19 + bob, 14, 4, (92, 58, 42, 255))
    elif facing == "left":
        p.rect(10, 8 + bob, 11, 11, SKIN)
        p.rect(9, 5 + bob, 12, 5, HAIR)
        p.rect(8, 9 + bob, 8, 2, shade(HAIR, -8))
        p.rect(12, 12 + bob, 2, 2, INK)
        p.p(12, 12 + bob, CREAM)
        p.rect(7, 20 + bob + arm, 3, 9, SKIN)
        p.rect(20, 21 + bob, 3, 8, shade(SKIN, -12))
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
    # cylindrical copper bands
    for y in range(30, 74):
        for x in range(14, 66):
            nx = (x - 40) / 26
            if abs(nx) > 1:
                continue
            lit = int(28 * (1 - abs(nx + 0.35)))
            p.p(x, y, shade(COPPER, lit - 10))
    p.rect(14, 28, 52, 4, BRASS)
    p.rect(14, 72, 52, 4, shade(COPPER, -40))
    p.hline(16, 46, 48, shade(COPPER, -24))
    p.hline(16, 60, 48, shade(BRASS, -8))
    # rim, wort, animated foam
    p.rect(18, 20, 44, 10, shade(COPPER, 20))
    foam_y = 22 - (frame % 2)
    p.rect(22, foam_y + 2, 36, 7, AMBER)
    p.hline(24, foam_y + 3, 32, GOLD)
    for i in range(7):
        h = 3 + ((frame + i) % 3)
        p.rect(24 + i * 5, foam_y - h, 4, h + 2, CREAM)
        p.p(25 + i * 5, foam_y - h - 1, GOLD)
    # specular and gauge
    p.rect(20, 34, 4, 28, COPPER_HI)
    p.p(22, 36, CREAM)
    p.rect(64, 40, 10, 16, BRASS)
    p.rect(66, 42, 6, 10, shade(UMBER, 10))
    needle = 44 + (frame % 3)
    p.hline(67, needle, 4, GOLD)
    p.rect(6, 50, 10, 5, BRASS)
    p.rect(4, 48, 4, 10, shade(BRASS, -18))
    p.outline_opaque(INK)
    return p


def barrel(horizontal: bool = False) -> Pix:
    p = Pix(40, 48)
    p.shadow(20, 44, 14, 3)
    if horizontal:
        p.rect(4, 16, 32, 22, OAK)
        p.rect(6, 18, 28, 6, OAK_LT)
        p.rect(4, 16, 32, 3, INK)
        p.hline(4, 26, 32, IRON := (70, 70, 78, 255))
        p.hline(4, 34, 32, IRON)
        p.rect(18, 24, 4, 4, BRASS)
    else:
        for y in range(8, 40):
            for x in range(8, 32):
                nx = (x - 20) / 12
                if abs(nx) <= 1:
                    p.p(x, y, shade(OAK, int(22 * (1 - abs(nx + 0.3))) - 8))
        p.rect(10, 10, 4, 26, OAK_LT)
        p.hline(8, 14, 24, (78, 74, 82, 255))
        p.hline(8, 24, 24, (78, 74, 82, 255))
        p.hline(8, 34, 24, (78, 74, 82, 255))
        p.rect(18, 5, 4, 5, BRASS)
        p.p(19, 6, GOLD)
        p.p(20, 7, CREAM)
    p.outline_opaque(INK)
    return p


def keg() -> Pix:
    p = Pix(28, 36)
    p.shadow(14, 33, 10, 3)
    p.rect(6, 8, 16, 22, shade(SLATE, 8))
    p.rect(8, 10, 4, 18, shade(SLATE, 28))
    p.hline(6, 14, 16, BRASS)
    p.hline(6, 24, 16, BRASS)
    p.rect(12, 4, 4, 5, BRASS)
    p.outline_opaque(INK)
    return p


def sack() -> Pix:
    p = Pix(28, 32)
    p.shadow(14, 29, 10, 3)
    p.rect(6, 10, 16, 16, (196, 164, 96, 255))
    p.rect(8, 12, 5, 12, (220, 190, 120, 255))
    p.rect(7, 8, 14, 4, OAK)
    p.p(10, 16, OAK_DK)
    p.outline_opaque(INK)
    return p


def crate() -> Pix:
    p = Pix(32, 28)
    p.shadow(16, 25, 12, 3)
    p.rect(4, 8, 24, 16, OAK)
    p.rect(4, 8, 24, 3, OAK_LT)
    p.hline(4, 16, 24, OAK_DK)
    p.vline(16, 8, 16, OAK_DK)
    p.outline_opaque(INK)
    return p


def hops() -> Pix:
    p = Pix(28, 40)
    p.shadow(14, 37, 9, 3)
    p.rect(12, 18, 4, 16, OAK_DK)
    p.rect(6, 10, 16, 12, MOSS)
    p.rect(8, 8, 6, 6, shade(MOSS, 24))
    p.rect(14, 12, 7, 8, shade(MOSS, -10))
    p.p(10, 14, GOLD)
    p.p(17, 16, GOLD)
    p.outline_opaque(INK)
    return p


def chalkboard() -> Pix:
    p = Pix(64, 48)
    p.shadow(32, 44, 22, 3)
    p.rect(4, 4, 56, 36, OAK)
    p.rect(8, 8, 48, 28, (36, 64, 52, 255))
    p.hline(12, 14, 28, CREAM)
    p.hline(12, 20, 22, GOLD)
    p.hline(12, 26, 30, shade(CREAM, -20))
    p.outline_opaque(INK)
    return p


def scale() -> Pix:
    p = Pix(36, 40)
    p.shadow(18, 37, 12, 3)
    p.rect(8, 22, 20, 10, BRASS)
    p.rect(10, 24, 16, 3, GOLD)
    p.rect(16, 10, 4, 14, shade(BRASS, -10))
    p.rect(10, 8, 16, 4, OAK)
    p.outline_opaque(INK)
    return p


def desk() -> Pix:
    p = Pix(56, 32)
    p.shadow(28, 29, 20, 3)
    p.rect(4, 10, 48, 8, OAK_LT)
    p.rect(6, 18, 6, 10, OAK_DK)
    p.rect(44, 18, 6, 10, OAK_DK)
    p.rect(20, 6, 12, 6, CREAM)
    p.outline_opaque(INK)
    return p


def bar() -> Pix:
    p = Pix(160, 56)
    p.shadow(80, 52, 70, 4)
    p.rect(4, 16, 152, 28, EMERALD)
    p.rect(4, 16, 152, 6, shade(EMERALD, 22))
    p.rect(4, 40, 152, 4, BRASS)
    p.rect(8, 8, 144, 10, OAK)
    for x in (28, 56, 84, 112):
        p.rect(x, 4, 6, 12, BRASS)
        p.rect(x + 1, 2, 4, 4, AMBER)
    p.outline_opaque(INK)
    return p


def stool() -> Pix:
    p = Pix(24, 28)
    p.shadow(12, 25, 8, 3)
    p.rect(4, 8, 16, 5, VELVET)
    p.rect(6, 13, 3, 10, OAK_DK)
    p.rect(15, 13, 3, 10, OAK_DK)
    p.outline_opaque(INK)
    return p


def table_mugs() -> Pix:
    p = Pix(48, 32)
    p.shadow(24, 29, 18, 3)
    p.rect(4, 12, 40, 8, OAK)
    p.rect(10, 6, 8, 8, CREAM)
    p.rect(11, 5, 6, 2, GOLD)
    p.rect(28, 6, 8, 8, CREAM)
    p.rect(29, 5, 6, 2, GOLD)
    p.outline_opaque(INK)
    return p


def rug() -> Pix:
    p = Pix(96, 48)
    p.rect(0, 0, 96, 48, VELVET)
    p.rect(4, 4, 88, 40, shade(VELVET, 16))
    p.rect(8, 8, 80, 32, VELVET)
    for x in range(12, 84, 12):
        p.rect(x, 18, 6, 12, GOLD)
    p.outline_opaque(UMBER)
    return p


def window() -> Pix:
    p = Pix(48, 40)
    p.rect(2, 2, 44, 36, OAK)
    p.rect(6, 6, 16, 28, (232, 168, 72, 255))
    p.rect(26, 6, 16, 28, (196, 92, 64, 255))
    p.vline(23, 6, 28, OAK_DK)
    p.hline(6, 20, 36, OAK_DK)
    p.p(10, 10, CREAM)
    p.outline_opaque(INK)
    return p


def lantern(frame: int) -> Pix:
    p = Pix(24, 40)
    glow = GOLD if frame % 2 == 0 else AMBER
    p.rect(10, 2, 4, 6, OAK_DK)
    p.rect(6, 8, 12, 16, BRASS)
    p.rect(8, 10, 8, 12, glow)
    p.p(11, 14, CREAM)
    p.rect(7, 24, 10, 3, shade(BRASS, -16))
    p.outline_opaque(INK)
    return p


def candle(frame: int) -> Pix:
    p = Pix(16, 28)
    p.rect(6, 12, 4, 12, CREAM)
    p.rect(5, 22, 6, 3, BRASS)
    flame = GOLD if frame % 2 == 0 else AMBER
    p.rect(7, 6 + (frame % 2), 2, 6, flame)
    p.p(7, 5, CREAM)
    p.outline_opaque(INK)
    return p


def door(kind: str) -> Pix:
    p = Pix(48, 64)
    p.shadow(24, 60, 16, 3)
    trim = BRASS if kind != "cellar" else shade(SLATE, 20)
    body = OAK if kind != "cellar" else SLATE_DK
    p.rect(6, 10, 36, 48, body)
    p.rect(10, 16, 28, 38, shade(body, 18))
    p.rect(12, 18, 24, 16, shade(body, -8))
    p.rect(4, 6, 40, 8, trim)
    # arched lintel
    for x in range(8, 40):
        arch = abs(x - 24)
        p.p(x, 6 + arch // 6, shade(trim, 20))
        p.p(x, 7 + arch // 6, trim)
    p.rect(22, 34, 4, 5, GOLD)
    p.p(23, 35, CREAM)
    p.vline(14, 18, 34, shade(body, -16))
    p.vline(33, 18, 34, shade(body, 8))
    if kind == "cellar":
        p.rect(12, 14, 24, 18, INDIGO)
        p.rect(14, 16, 20, 14, (48, 36, 72, 255))
    p.outline_opaque(INDIGO if kind == "cellar" else INK)
    return p


def mat() -> Pix:
    p = Pix(40, 16)
    p.rect(0, 2, 40, 12, VELVET)
    p.rect(2, 4, 36, 8, shade(VELVET, 18))
    p.hline(4, 8, 32, GOLD)
    p.outline_opaque(UMBER)
    return p


def fermenter() -> Pix:
    p = Pix(40, 72)
    p.shadow(20, 68, 14, 3)
    p.rect(8, 10, 24, 52, shade(SLATE, 16))
    p.rect(10, 12, 6, 46, shade(SLATE, 36))
    p.rect(8, 10, 24, 6, BRASS)
    p.rect(16, 4, 8, 8, BRASS)
    p.rect(14, 30, 12, 10, AMBER)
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
    # blocky E
    p.rect(6, 4, 2, 8, INK)
    p.rect(6, 4, 8, 2, INK)
    p.rect(6, 7, 6, 2, INK)
    p.rect(6, 10, 8, 2, INK)
    p.outline_opaque(UMBER)
    return p


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    manifest: dict[str, object] = {"tile": TILE, "room": list(ROOM), "files": []}

    def keep(rel: str, im: Image.Image) -> None:
        save(im, rel)
        manifest["files"].append(rel)

    for kind in ("hall", "cellar", "taproom"):
        keep(f"rooms/{kind}.png", bake_room(kind))
        for i in range(4):
            tile = wood_tile(HONEY if kind == "hall" else CHERRY, i) if kind != "cellar" else stone_tile(i)
            keep(f"tiles/{kind}_floor_{i}.png", tile.im)
        keep(f"tiles/{kind}_wall.png", wall_face("tap" if kind == "taproom" else kind).im)

    for facing in ("down", "up", "left", "right"):
        for i in range(2):
            keep(f"player/idle_{facing}_{i}.png", player_frame(facing, i, True).im)
        for i in range(4):
            keep(f"player/walk_{facing}_{i}.png", player_frame(facing, i, False).im)

    for i in range(4):
        keep(f"props/mash_{i}.png", mash_tun(i).im)
        keep(f"props/lantern_{i}.png", lantern(i).im)
        keep(f"props/candle_{i}.png", candle(i).im)

    props = {
        "barrel": barrel(False),
        "barrel_h": barrel(True),
        "keg": keg(),
        "sack": sack(),
        "crate": crate(),
        "hops": hops(),
        "board": chalkboard(),
        "scale": scale(),
        "desk": desk(),
        "bar": bar(),
        "stool": stool(),
        "table": table_mugs(),
        "rug": rug(),
        "window": window(),
        "door_hall": door("hall"),
        "door_cellar": door("cellar"),
        "door_tap": door("tap"),
        "mat": mat(),
        "fermenter": fermenter(),
        "badge_bang": badge_bang(),
        "badge_e": badge_e(),
    }
    for name, pix in props.items():
        keep(f"props/{name}.png", pix.im)

    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    total = sum((OUT / rel).stat().st_size for rel in manifest["files"])
    print(f"wrote {len(manifest['files'])} sprites, {total} bytes")


if __name__ == "__main__":
    main()
