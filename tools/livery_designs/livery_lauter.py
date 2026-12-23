# livery_lauter.py — the Lauter app's two logos as livery vinyls, three designs each.
from vk import *
from vk_text import word
from livery_brew import design, D

def _word(cx, cy, width, bubbly=0.012):
    """'lauter' in Nunito Black, softened so it reads round like the app logo."""
    w = word("lauter", 1.0, 900, 0.01)
    x0, y0, x1, y1 = w.bounds
    s = width / (x1 - x0)
    w = scale(move(w, -(x0 + x1) / 2, -(y0 + y1) / 2), s)
    w = w.buffer(bubbly, resolution=8)
    return move(w, cx, cy)

def _slits(area, step, slot, gap, th):
    x0, y0, x1, y1 = area.bounds
    out = []; row = 0; y = y0 + step / 2
    while y < y1:
        x = x0 - (row % 2) * (slot + gap) / 2
        while x < x1:
            out.append(rect(x, y - th / 2, x + slot, y + th / 2, th / 2.2))
            x += slot + gap
        y += step; row += 1
    return U(*out).intersection(area)

@design("lauter_plate", "A", "slotted plate, the word cut out")
def _():
    plate = rect(-0.5, -0.17, 0.5, 0.17, 0.07)
    w = _word(0, 0.005, 0.76)
    slits = _slits(rect(-0.44, -0.12, 0.44, 0.12, 0.0), 0.06, 0.08, 0.035, 0.022).difference(w.buffer(0.035))
    bolts = U(*[circ(x, y, 0.014) for x in (-0.44, -0.22, 0.0, 0.22, 0.44) for y in (-0.145, 0.145)])
    return finish(plate, U(w, slits, bolts))

@design("lauter_plate", "B", "round false bottom, the word across it")
def _():
    plate = circ(0, 0, 0.48)
    w = _word(0, 0.0, 0.7)
    slits = _slits(circ(0, 0, 0.38), 0.065, 0.08, 0.035, 0.024).difference(w.buffer(0.04))
    rim = cut(arc_pts(0, 0, 0.42, 0, 360, 72), 0.02)
    bolts = U(*[circ(0.45 * math.cos(a * math.pi / 6), 0.45 * math.sin(a * math.pi / 6), 0.013) for a in range(12)])
    return finish(plate, U(w, slits, rim))

@design("lauter_plate", "C", "chunky badge: slits above and below the word")
def _():
    plate = rect(-0.5, -0.22, 0.5, 0.22, 0.1)
    w = _word(0, 0.0, 0.8, 0.016)
    top = _slits(rect(-0.4, -0.18, 0.4, -0.115, 0.0), 0.05, 0.1, 0.04, 0.026)
    bot = _slits(rect(-0.4, 0.115, 0.4, 0.18, 0.0), 0.05, 0.1, 0.04, 0.026)
    return finish(plate, U(w, top, bot))


def _pint(top=-0.08, bot=0.48, wt=0.24, wb=0.18):
    return poly([(-wt, top), (wt, top), (wb, bot), (-wb, bot)], 0.03)

def _chat(cx, cy, w, h, tail_x, tail_dir=-1):
    bub = rect(cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2, h * 0.42)
    tail = poly([(tail_x, cy + h / 2 - 0.02), (tail_x + tail_dir * 0.14, cy + h / 2 + 0.12), (tail_x + tail_dir * -0.05, cy + h / 2 - 0.02)])
    return U(bub, tail)

def _dots(cx, cy, sp, r):
    return U(*[circ(cx + (i - 1) * sp, cy, r) for i in range(3)])

@design("lauter_pint", "A", "foam head is the chat bubble, three dots")
def _():
    glass = _pint()
    chat = _chat(0, -0.26, 0.76, 0.34, -0.02, -1)
    gap = cut([(-0.3, -0.07), (0.3, -0.07)], GAP)
    bub = U(circ(-0.07, 0.2, 0.028), circ(0.06, 0.32, 0.024), circ(0.0, 0.1, 0.02))
    return finish(U(glass, chat), U(gap.difference(chat.buffer(-0.01)), _dots(0, -0.26, 0.17, 0.05), bub, chat.boundary.buffer(GAP / 2).intersection(glass)))

@design("lauter_pint", "B", "fat foamy bubble, scalloped edge")
def _():
    glass = _pint(-0.02, 0.48, 0.25, 0.19)
    chat = U(rect(-0.4, -0.46, 0.4, -0.08, 0.16), scallops(-0.36, 0.36, -0.08, 0.075, 5), poly([(-0.2, -0.06), (-0.3, 0.06), (-0.1, -0.06)]))
    dots = _dots(0, -0.28, 0.2, 0.06)
    sep = chat.boundary.buffer(GAP / 2).intersection(glass)
    return finish(U(glass, chat), U(dots, sep, circ(0.05, 0.25, 0.03), circ(-0.06, 0.36, 0.024)))

@design("lauter_pint", "C", "pint with a chat bubble popping out beside it")
def _():
    glass = move(_pint(-0.22, 0.48, 0.22, 0.16), -0.14, 0)
    foam = scallops(-0.36, 0.08, -0.24, 0.07, 3)
    chat = _chat(0.24, -0.33, 0.48, 0.26, 0.12, -1)
    dots = _dots(0.24, -0.33, 0.12, 0.035)
    return finish(U(glass, foam, chat), U(dots, cut([(-0.36, -0.15), (0.08, -0.15)]), circ(-0.16, 0.15, 0.026), circ(-0.1, 0.3, 0.022)))

LAUTER_ORDER = ["lauter_plate", "lauter_pint"]
LAUTER_NAMES = {"lauter_plate": "Lauter logo (plate)", "lauter_pint": "Lauter pint (typing)"}
