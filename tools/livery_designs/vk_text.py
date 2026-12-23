# vk_text.py — turn a word into shapely geometry from one of the game's own fonts.
import os
from fontTools.ttLib import TTFont
from fontTools.pens.basePen import BasePen
from fontTools.varLib.instancer import instantiateVariableFont
from shapely.geometry import Polygon
from shapely.ops import unary_union
from shapely import affinity

NUNITO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "fonts", "Nunito-Variable.ttf")
_cache = {}


class _Flat(BasePen):
    def __init__(self, gs, steps=10):
        super().__init__(gs)
        self.rings, self.cur, self.steps = [], [], steps
    def _moveTo(self, p): self.cur = [p]
    def _lineTo(self, p): self.cur.append(p)
    def _curveToOne(self, a, b, c):
        p0 = self.cur[-1]
        for i in range(1, self.steps + 1):
            t = i / self.steps; u = 1 - t
            self.cur.append((u**3*p0[0] + 3*u*u*t*a[0] + 3*u*t*t*b[0] + t**3*c[0], u**3*p0[1] + 3*u*u*t*a[1] + 3*u*t*t*b[1] + t**3*c[1]))
    def _qCurveToOne(self, a, b):
        p0 = self.cur[-1]
        for i in range(1, self.steps + 1):
            t = i / self.steps; u = 1 - t
            self.cur.append((u*u*p0[0] + 2*u*t*a[0] + t*t*b[0], u*u*p0[1] + 2*u*t*a[1] + t*t*b[1]))
    def _closePath(self):
        if len(self.cur) >= 3: self.rings.append(self.cur)
        self.cur = []
    _endPath = _closePath


def _font(weight):
    if weight not in _cache:
        f = TTFont(NUNITO)
        _cache[weight] = instantiateVariableFont(f, {"wght": weight})
    return _cache[weight]


def word(text, height=1.0, weight=900, spacing=0.0):
    """The word as geometry, y DOWN, baseline at y=0, x-height-ish sized to `height` per em."""
    f = _font(weight)
    gs = f.getGlyphSet(); cmap = f.getBestCmap(); upm = f["head"].unitsPerEm
    x = 0.0; parts = []
    for ch in text:
        gn = cmap[ord(ch)]
        pen = _Flat(gs); gs[gn].draw(pen)
        # even-odd: rings with holes; build by symmetric difference
        g = None
        for r in pen.rings:
            p = Polygon([(x + px, -py) for px, py in r]).buffer(0)
            g = p if g is None else g.symmetric_difference(p)
        if g is not None: parts.append(g)
        x += gs[gn].width + spacing * upm
    g = unary_union(parts)
    return affinity.scale(g, height / upm, height / upm, origin=(0, 0))
