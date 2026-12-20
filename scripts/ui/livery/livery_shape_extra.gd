# livery_shape_extra.gd
# Expanded flat 2D vinyls for the Livery / Label Maker: brewing kit, bar games,
# framing / can-design motifs, and character props. Same unit-space contract as
# LiveryShapeLibrary (points roughly in [-0.5, 0.5]).
class_name LiveryShapeExtra
extends RefCounted

const IDS := [
	"fermentor_vertical", "fermentor_horizontal", "brewhouse", "mash_paddle",
	"tri_clamp", "beer_mug", "pint_glass", "bottle", "can", "tap_fountain",
	"side_pull_tap", "cask", "bottle_opener", "bottle_cap",
	"dartboard", "dart", "cornhole_board", "cornhole_bags", "football", "hockey_sticks",
	"crest", "ribbon", "banner", "wheat_stalks", "hop_vines", "oak_leaves",
	"stripes_bold", "checker_band", "sunburst", "color_block", "beer_mascot",
	"celtic_knot", "flames", "mosaic_cave", "prohibition",
	"skull", "hop_head_skull", "eyeglasses", "safety_goggles", "hat", "hardhat",
]

const NAMES := {
	"fermentor_vertical": "Vertical Fermentor",
	"fermentor_horizontal": "Horizontal Fermentor",
	"brewhouse": "Brewhouse",
	"mash_paddle": "Mash Paddle",
	"tri_clamp": "Tri-Clamp",
	"beer_mug": "Beer Mug",
	"pint_glass": "Pint Glass",
	"bottle": "Bottle",
	"can": "Can",
	"tap_fountain": "Tap Fountain",
	"side_pull_tap": "Side-Pull Tap",
	"cask": "Cask",
	"bottle_opener": "Bottle Opener",
	"bottle_cap": "Bottle Cap",
	"dartboard": "Dartboard",
	"dart": "Dart",
	"cornhole_board": "Cornhole Board",
	"cornhole_bags": "Cornhole Bags",
	"football": "Football",
	"hockey_sticks": "Hockey Sticks",
	"crest": "Crest",
	"ribbon": "Ribbon",
	"banner": "Banner",
	"wheat_stalks": "Wheat Stalks",
	"hop_vines": "Hop Vines",
	"oak_leaves": "Oak Leaves",
	"stripes_bold": "Bold Stripes",
	"checker_band": "Checkerboard Band",
	"sunburst": "Sunburst Rays",
	"color_block": "Color-Block Splitter",
	"beer_mascot": "Beer Mascot",
	"celtic_knot": "Celtic Knot",
	"flames": "Flames",
	"mosaic_cave": "Cave Rock Mosaic",
	"prohibition": "Circle Slash",
	"skull": "Skull",
	"hop_head_skull": "Hop-Head Skull",
	"eyeglasses": "Eyeglasses",
	"safety_goggles": "Safety Goggles",
	"hat": "Hat",
	"hardhat": "Hardhat",
}


static func has(id: String) -> bool:
	return id in IDS


static func display_name(id: String) -> String:
	return str(NAMES.get(id, id.capitalize()))


static func polygons(id: String) -> Array:
	match id:
		"fermentor_vertical": return _fermentor_vertical()
		"fermentor_horizontal": return _fermentor_horizontal()
		"brewhouse": return _brewhouse()
		"mash_paddle": return _mash_paddle()
		"tri_clamp": return _tri_clamp()
		"beer_mug": return _beer_mug()
		"pint_glass": return [_pint_glass()]
		"bottle": return [_bottle()]
		"can": return _can()
		"tap_fountain": return _tap_fountain()
		"side_pull_tap": return _side_pull_tap()
		"cask": return _cask()
		"bottle_opener": return [_bottle_opener()]
		"bottle_cap": return [_bottle_cap()]
		"dartboard": return _dartboard()
		"dart": return _dart()
		"cornhole_board": return _cornhole_board()
		"cornhole_bags": return _cornhole_bags()
		"football": return [_football()]
		"hockey_sticks": return _hockey_sticks()
		"crest": return [_crest()]
		"ribbon": return _ribbon()
		"banner": return _banner()
		"wheat_stalks": return _wheat_stalks()
		"hop_vines": return _hop_vines()
		"oak_leaves": return _oak_leaves()
		"stripes_bold": return _stripes_bold()
		"checker_band": return _checker_band()
		"sunburst": return _sunburst()
		"color_block": return _color_block()
		"beer_mascot": return _beer_mascot()
		"celtic_knot": return _celtic_knot()
		"flames": return _flames()
		"mosaic_cave": return _mosaic_cave()
		"prohibition": return _prohibition()
		"skull": return _skull()
		"hop_head_skull": return _hop_head_skull()
		"eyeglasses": return _eyeglasses()
		"safety_goggles": return _safety_goggles()
		"hat": return _hat()
		"hardhat": return _hardhat()
		_:
			return []


static func _ngon(sides: int, r: float = 0.5, start: float = -PI / 2.0, c: Vector2 = Vector2.ZERO) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(sides):
		var a := start + TAU * float(i) / float(sides)
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts


static func _oval(c: Vector2, rx: float, ry: float, rot: float = 0.0, steps: int = 22) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(steps):
		var a := TAU * float(i) / float(steps)
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry).rotated(rot))
	return pts


static func _rect(x0: float, y0: float, x1: float, y1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])


static func _rot_rect(c: Vector2, w: float, h: float, ang: float) -> PackedVector2Array:
	var base := [Vector2(-w * 0.5, -h * 0.5), Vector2(w * 0.5, -h * 0.5), Vector2(w * 0.5, h * 0.5), Vector2(-w * 0.5, h * 0.5)]
	var out := PackedVector2Array()
	for p in base:
		out.append(c + (p as Vector2).rotated(ang))
	return out


# ── Brewing ──────────────────────────────────────────────────────────────────

static func _fermentor_vertical() -> Array:
	var body := PackedVector2Array()
	var n := 14
	for i in range(n + 1):
		var a := lerpf(PI, 0.0, float(i) / float(n))
		body.append(Vector2(cos(a) * 0.22, -0.34 + sin(a) * 0.10))
	body.append(Vector2(0.22, 0.18))
	for i in range(n + 1):
		var t := float(i) / float(n)
		body.append(Vector2(lerpf(0.22, 0.04, t), lerpf(0.18, 0.46, t)))
	for i in range(n, -1, -1):
		var t := float(i) / float(n)
		body.append(Vector2(lerpf(-0.22, -0.04, t), lerpf(0.18, 0.46, t)))
	body.append(Vector2(-0.22, 0.18))
	return [
		body,
		_rect(-0.05, -0.48, 0.05, -0.34),
		_oval(Vector2(0.0, -0.48), 0.07, 0.04),
		_rect(-0.28, 0.42, -0.18, 0.50),
		_rect(0.18, 0.42, 0.28, 0.50),
	]


static func _fermentor_horizontal() -> Array:
	return [
		_oval(Vector2(0.0, -0.02), 0.46, 0.22, 0.0, 28),
		_rect(-0.50, -0.06, -0.42, 0.02),
		_rect(0.42, -0.06, 0.50, 0.02),
		_rect(-0.28, 0.18, -0.20, 0.46),
		_rect(0.20, 0.18, 0.28, 0.46),
		_rect(-0.32, 0.44, -0.16, 0.50),
		_rect(0.16, 0.44, 0.32, 0.50),
	]


static func _brewhouse() -> Array:
	return [
		_rect(-0.46, 0.18, 0.46, 0.46),
		_oval(Vector2(-0.22, 0.02), 0.16, 0.20),
		_oval(Vector2(0.22, 0.02), 0.16, 0.20),
		_rect(-0.30, -0.28, -0.14, 0.02),
		_rect(0.14, -0.28, 0.30, 0.02),
		_rect(-0.08, -0.18, 0.08, 0.18),
		_rect(-0.04, -0.42, 0.04, -0.18),
	]


static func _mash_paddle() -> Array:
	return [
		_rot_rect(Vector2(0.0, 0.10), 0.08, 0.78, deg_to_rad(18.0)),
		_oval(Vector2(-0.12, -0.28), 0.16, 0.20, deg_to_rad(18.0)),
	]


static func _tri_clamp() -> Array:
	return [
		_ngon(3, 0.46, -PI / 2.0),
		_oval(Vector2(0.0, 0.04), 0.16, 0.16),
		_rect(-0.06, -0.50, 0.06, -0.28),
	]


static func _beer_mug() -> Array:
	var mug := PackedVector2Array([
		Vector2(-0.28, -0.28), Vector2(0.18, -0.28), Vector2(0.22, 0.42),
		Vector2(-0.32, 0.42),
	])
	var handle := PackedVector2Array()
	var n := 14
	for i in range(n + 1):
		var a := lerpf(-PI * 0.45, PI * 0.45, float(i) / float(n))
		handle.append(Vector2(0.22 + cos(a) * 0.20, 0.06 + sin(a) * 0.22))
	for i in range(n, -1, -1):
		var a := lerpf(-PI * 0.45, PI * 0.45, float(i) / float(n))
		handle.append(Vector2(0.22 + cos(a) * 0.10, 0.06 + sin(a) * 0.12))
	return [
		mug,
		handle,
		_oval(Vector2(-0.06, -0.30), 0.26, 0.10),
		_oval(Vector2(-0.18, -0.38), 0.10, 0.08),
		_oval(Vector2(0.04, -0.40), 0.11, 0.08),
	]


static func _pint_glass() -> PackedVector2Array:
	# Smooth nonic pint: rim, bulge, then a gentle taper into the base.
	var right: Array = []
	var steps := 20
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var y := lerpf(-0.50, 0.50, t)
		var w := 0.24
		w += 0.06 * sin(t * PI)
		if t > 0.72:
			w = lerpf(w, 0.18, (t - 0.72) / 0.28)
		right.append(Vector2(w, y))
	var pts := PackedVector2Array()
	for p in right:
		pts.append(p)
	for i in range(right.size() - 1, -1, -1):
		var p: Vector2 = right[i]
		pts.append(Vector2(-p.x, p.y))
	return pts


static func _bottle() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-0.08, -0.50), Vector2(0.08, -0.50), Vector2(0.08, -0.40),
		Vector2(0.10, -0.34), Vector2(0.10, -0.18), Vector2(0.22, -0.02),
		Vector2(0.22, 0.46), Vector2(0.16, 0.50), Vector2(-0.16, 0.50),
		Vector2(-0.22, 0.46), Vector2(-0.22, -0.02), Vector2(-0.10, -0.18),
		Vector2(-0.10, -0.34), Vector2(-0.08, -0.40),
	])


static func _can() -> Array:
	return [
		_rect(-0.22, -0.38, 0.22, 0.42),
		_oval(Vector2(0.0, -0.38), 0.22, 0.08),
		_oval(Vector2(0.0, 0.42), 0.22, 0.07),
		_oval(Vector2(0.0, -0.38), 0.08, 0.03),
	]


static func _tap_fountain() -> Array:
	return [
		_rect(-0.10, -0.08, 0.10, 0.46),
		_oval(Vector2(0.0, -0.08), 0.16, 0.10),
		_rect(-0.06, -0.42, 0.06, -0.08),
		_oval(Vector2(0.0, -0.44), 0.10, 0.08),
		_rect(0.06, -0.22, 0.34, -0.14),
		_rect(0.28, -0.14, 0.36, 0.10),
	]


static func _side_pull_tap() -> Array:
	return [
		_rect(-0.08, -0.04, 0.08, 0.46),
		_rect(-0.28, -0.10, 0.28, 0.02),
		_oval(Vector2(0.0, -0.10), 0.12, 0.08),
		_rot_rect(Vector2(0.22, -0.28), 0.10, 0.36, deg_to_rad(28.0)),
		_oval(Vector2(0.32, -0.44), 0.08, 0.08),
	]


static func _cask() -> Array:
	var body := PackedVector2Array()
	var n := 16
	for i in range(n + 1):
		var t := float(i) / float(n)
		var y := lerpf(-0.36, 0.36, t)
		var w := 0.28 + 0.10 * sin(t * PI)
		body.append(Vector2(w, y))
	for i in range(n, -1, -1):
		var t := float(i) / float(n)
		var y := lerpf(-0.36, 0.36, t)
		var w := 0.28 + 0.10 * sin(t * PI)
		body.append(Vector2(-w, y))
	return [
		body,
		_oval(Vector2(0.0, -0.36), 0.28, 0.08),
		_oval(Vector2(0.0, 0.36), 0.28, 0.08),
		_rect(-0.34, -0.06, 0.34, 0.02),
		_rect(-0.34, 0.10, 0.34, 0.18),
	]


static func _bottle_opener() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-0.10, -0.48), Vector2(0.10, -0.48), Vector2(0.12, -0.18),
		Vector2(0.28, -0.08), Vector2(0.22, 0.08), Vector2(0.10, 0.02),
		Vector2(0.08, 0.48), Vector2(-0.08, 0.48), Vector2(-0.10, 0.02),
		Vector2(-0.22, 0.08), Vector2(-0.28, -0.08), Vector2(-0.12, -0.18),
	])


static func _bottle_cap() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := 21
	for i in range(n):
		var a := -PI / 2.0 + TAU * float(i) / float(n)
		var r := 0.46 if i % 2 == 0 else 0.36
		pts.append(Vector2(cos(a), sin(a)) * r)
	return pts


# ── Bar games & sports ───────────────────────────────────────────────────────

static func _dartboard() -> Array:
	return [
		_ngon(40, 0.48),
		_ngon(40, 0.36),
		_ngon(40, 0.22),
		_ngon(40, 0.10),
	]


static func _dart() -> Array:
	return [
		PackedVector2Array([Vector2(-0.48, 0.0), Vector2(-0.18, -0.05), Vector2(-0.18, 0.05)]),
		_rect(-0.18, -0.035, 0.18, 0.035),
		PackedVector2Array([Vector2(0.18, -0.04), Vector2(0.46, -0.16), Vector2(0.34, 0.0), Vector2(0.46, 0.16), Vector2(0.18, 0.04)]),
	]


static func _cornhole_board() -> Array:
	return [
		PackedVector2Array([
			Vector2(-0.28, -0.48), Vector2(0.28, -0.48), Vector2(0.42, 0.48), Vector2(-0.42, 0.48),
		]),
		_oval(Vector2(0.0, -0.22), 0.10, 0.10),
	]


static func _cornhole_bags() -> Array:
	return [
		_rot_rect(Vector2(-0.16, 0.06), 0.28, 0.28, deg_to_rad(18.0)),
		_rot_rect(Vector2(0.18, -0.08), 0.28, 0.28, deg_to_rad(-12.0)),
	]


static func _football() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := 28
	for i in range(n):
		var a := TAU * float(i) / float(n)
		pts.append(Vector2(cos(a) * 0.46, sin(a) * 0.28))
	return pts


static func _hockey_sticks() -> Array:
	return [
		_rot_rect(Vector2(-0.06, -0.04), 0.08, 0.92, deg_to_rad(28.0)),
		_rot_rect(Vector2(0.06, -0.04), 0.08, 0.92, deg_to_rad(-28.0)),
		_rot_rect(Vector2(-0.28, 0.36), 0.28, 0.08, deg_to_rad(18.0)),
		_rot_rect(Vector2(0.28, 0.36), 0.28, 0.08, deg_to_rad(-18.0)),
		_oval(Vector2(0.0, 0.40), 0.10, 0.06),
	]


# ── Framing & can design ─────────────────────────────────────────────────────

static func _crest() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-0.40, -0.42), Vector2(-0.18, -0.50), Vector2(0.0, -0.40),
		Vector2(0.18, -0.50), Vector2(0.40, -0.42), Vector2(0.40, 0.02),
		Vector2(0.28, 0.28), Vector2(0.0, 0.50), Vector2(-0.28, 0.28),
		Vector2(-0.40, 0.02),
	])


static func _ribbon() -> Array:
	var band := PackedVector2Array()
	var steps := 18
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		band.append(Vector2(lerpf(-0.48, 0.48, t), -0.16 + sin(t * TAU) * 0.06))
	for i in range(steps, -1, -1):
		var t := float(i) / float(steps)
		band.append(Vector2(lerpf(-0.48, 0.48, t), 0.10 + sin(t * TAU) * 0.06))
	return [
		band,
		PackedVector2Array([Vector2(-0.48, -0.16), Vector2(-0.34, -0.02), Vector2(-0.48, 0.18), Vector2(-0.40, 0.02)]),
		PackedVector2Array([Vector2(0.48, -0.16), Vector2(0.34, -0.02), Vector2(0.48, 0.18), Vector2(0.40, 0.02)]),
	]


static func _banner() -> Array:
	return [
		PackedVector2Array([
			Vector2(-0.46, -0.22), Vector2(0.46, -0.22), Vector2(0.46, 0.18),
			Vector2(0.0, 0.08), Vector2(-0.46, 0.18),
		]),
		_rect(-0.50, -0.28, -0.42, 0.28),
		_rect(0.42, -0.28, 0.50, 0.28),
	]


static func _wheat_stalks() -> Array:
	var polys: Array = []
	for side: float in [-1.0, 1.0]:
		polys.append(_oval(Vector2(side * 0.16, 0.28), 0.02, 0.22, deg_to_rad(side * 12.0)))
		for r in range(5):
			var y := lerpf(-0.28, 0.18, float(r) / 4.0)
			polys.append(_oval(Vector2(side * 0.22, y), 0.05, 0.09, deg_to_rad(side * 28.0)))
			polys.append(_oval(Vector2(side * 0.10, y + 0.04), 0.045, 0.08, deg_to_rad(side * -18.0)))
	return polys


static func _hop_vines() -> Array:
	var polys: Array = []
	var steps := 20
	var vine := PackedVector2Array()
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		vine.append(Vector2(sin(t * TAU * 1.2) * 0.18, lerpf(-0.48, 0.48, t)))
	for i in range(steps, -1, -1):
		var t := float(i) / float(steps)
		vine.append(Vector2(sin(t * TAU * 1.2) * 0.18 + 0.04, lerpf(-0.48, 0.48, t)))
	polys.append(vine)
	for t: float in [0.18, 0.38, 0.58, 0.78]:
		var c := Vector2(sin(t * TAU * 1.2) * 0.18, lerpf(-0.48, 0.48, t))
		polys.append(_oval(c + Vector2(0.12, 0.0), 0.08, 0.11, deg_to_rad(20.0)))
		polys.append(_oval(c + Vector2(-0.12, 0.04), 0.07, 0.10, deg_to_rad(-16.0)))
	return polys


static func _oak_leaf(c: Vector2, ang: float, s: float) -> PackedVector2Array:
	var local := PackedVector2Array([
		Vector2(0.00, -0.50), Vector2(0.10, -0.34), Vector2(0.22, -0.30),
		Vector2(0.12, -0.16), Vector2(0.26, -0.08), Vector2(0.12, 0.04),
		Vector2(0.22, 0.16), Vector2(0.08, 0.22), Vector2(0.00, 0.42),
		Vector2(-0.08, 0.22), Vector2(-0.22, 0.16), Vector2(-0.12, 0.04),
		Vector2(-0.26, -0.08), Vector2(-0.12, -0.16), Vector2(-0.22, -0.30),
		Vector2(-0.10, -0.34),
	])
	var out := PackedVector2Array()
	for p in local:
		out.append(c + (p * s).rotated(ang))
	return out


static func _oak_leaves() -> Array:
	return [
		_oak_leaf(Vector2(-0.16, 0.04), deg_to_rad(-28.0), 0.72),
		_oak_leaf(Vector2(0.18, -0.02), deg_to_rad(24.0), 0.68),
		_oak_leaf(Vector2(0.00, 0.16), deg_to_rad(4.0), 0.58),
	]


static func _stripes_bold() -> Array:
	var polys: Array = []
	for i in range(4):
		var x := -0.50 + float(i) * 0.26
		polys.append(_rect(x, -0.50, x + 0.14, 0.50))
	return polys


static func _checker_band() -> Array:
	var polys: Array = []
	var cols := 6
	var rows := 2
	var cw := 1.0 / float(cols)
	var ch := 0.28
	for gy in range(rows):
		for gx in range(cols):
			if (gx + gy) % 2 == 0:
				var x := -0.50 + float(gx) * cw
				var y := -0.28 + float(gy) * ch
				polys.append(_rect(x, y, x + cw, y + ch))
	return polys


static func _sunburst() -> Array:
	var polys: Array = []
	var rays := 12
	for i in range(rays):
		var a := TAU * float(i) / float(rays)
		var dir := Vector2(cos(a), sin(a))
		var perp := Vector2(-dir.y, dir.x) * 0.045
		polys.append(PackedVector2Array([
			dir * 0.12 + perp, dir * 0.50 + perp * 0.4, dir * 0.50 - perp * 0.4, dir * 0.12 - perp,
		]))
	polys.append(_ngon(24, 0.14))
	return polys


static func _color_block() -> Array:
	return [
		PackedVector2Array([Vector2(-0.50, -0.50), Vector2(0.08, -0.50), Vector2(-0.08, 0.50), Vector2(-0.50, 0.50)]),
		PackedVector2Array([Vector2(0.16, -0.50), Vector2(0.50, -0.50), Vector2(0.50, 0.50), Vector2(0.00, 0.50)]),
	]


static func _beer_mascot() -> Array:
	return [
		_oval(Vector2(0.0, 0.06), 0.28, 0.30),
		_oval(Vector2(-0.10, 0.00), 0.05, 0.07),
		_oval(Vector2(0.10, 0.00), 0.05, 0.07),
		PackedVector2Array([Vector2(-0.10, 0.16), Vector2(0.10, 0.16), Vector2(0.06, 0.24), Vector2(-0.06, 0.24)]),
		_oval(Vector2(-0.22, -0.22), 0.10, 0.08),
		_oval(Vector2(0.22, -0.22), 0.10, 0.08),
		_rect(-0.16, -0.46, 0.16, -0.28),
		_oval(Vector2(0.0, -0.46), 0.18, 0.08),
	]


static func _celtic_knot() -> Array:
	# Two interlaced rounded bands — overlapping so outline union reads as one knot.
	var a := PackedVector2Array()
	var b := PackedVector2Array()
	var n := 36
	for i in range(n):
		var t := TAU * float(i) / float(n)
		a.append(Vector2(sin(t) * 0.34, sin(t * 2.0) * 0.22))
		b.append(Vector2(sin(t * 2.0) * 0.22, sin(t) * 0.34))
	# Thicken each loop into a ribbon by offsetting a second pass.
	return [_ribbonize(a, 0.07), _ribbonize(b, 0.07)]


static func _ribbonize(center: PackedVector2Array, half_w: float) -> PackedVector2Array:
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	var n := center.size()
	for i in range(n):
		var prev: Vector2 = center[(i - 1 + n) % n]
		var nxt: Vector2 = center[(i + 1) % n]
		var tang := (nxt - prev).normalized()
		var nrm := Vector2(-tang.y, tang.x) * half_w
		left.append(center[i] + nrm)
		right.append(center[i] - nrm)
	var out := PackedVector2Array()
	for p in left:
		out.append(p)
	for i in range(right.size() - 1, -1, -1):
		out.append(right[i])
	return out


static func _flames() -> Array:
	return [
		PackedVector2Array([
			Vector2(0.00, -0.50), Vector2(0.12, -0.18), Vector2(0.22, -0.28),
			Vector2(0.18, 0.04), Vector2(0.30, 0.10), Vector2(0.16, 0.28),
			Vector2(0.20, 0.46), Vector2(0.00, 0.32), Vector2(-0.20, 0.46),
			Vector2(-0.16, 0.28), Vector2(-0.30, 0.10), Vector2(-0.18, 0.04),
			Vector2(-0.22, -0.28), Vector2(-0.12, -0.18),
		]),
		PackedVector2Array([
			Vector2(0.00, -0.22), Vector2(0.08, 0.02), Vector2(0.00, 0.22), Vector2(-0.08, 0.02),
		]),
	]


static func _mosaic_cave() -> Array:
	# Irregular slate / marble / quartz / copper tiles, Cave Rock Mosaic style.
	return [
		PackedVector2Array([Vector2(-0.48, -0.46), Vector2(-0.10, -0.50), Vector2(-0.04, -0.18), Vector2(-0.46, -0.12)]),
		PackedVector2Array([Vector2(-0.06, -0.48), Vector2(0.28, -0.44), Vector2(0.22, -0.10), Vector2(-0.02, -0.16)]),
		PackedVector2Array([Vector2(0.30, -0.42), Vector2(0.50, -0.36), Vector2(0.46, -0.04), Vector2(0.24, -0.08)]),
		PackedVector2Array([Vector2(-0.50, -0.08), Vector2(-0.16, -0.14), Vector2(-0.12, 0.18), Vector2(-0.48, 0.22)]),
		PackedVector2Array([Vector2(-0.10, -0.12), Vector2(0.18, -0.06), Vector2(0.14, 0.22), Vector2(-0.14, 0.20)]),
		PackedVector2Array([Vector2(0.22, -0.04), Vector2(0.50, 0.00), Vector2(0.46, 0.28), Vector2(0.16, 0.24)]),
		PackedVector2Array([Vector2(-0.46, 0.26), Vector2(-0.08, 0.22), Vector2(-0.12, 0.50), Vector2(-0.50, 0.46)]),
		PackedVector2Array([Vector2(-0.04, 0.24), Vector2(0.26, 0.28), Vector2(0.20, 0.50), Vector2(-0.08, 0.48)]),
		PackedVector2Array([Vector2(0.28, 0.30), Vector2(0.50, 0.32), Vector2(0.48, 0.50), Vector2(0.22, 0.48)]),
	]


static func _prohibition() -> Array:
	# Ring + diagonal slash. Ring is a thick annulus approximated as one contour
	# with a slit so fill and outline both read as a circle-with-slash.
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	var n := 36
	for i in range(n):
		var a := TAU * float(i) / float(n)
		outer.append(Vector2(cos(a), sin(a)) * 0.48)
		inner.append(Vector2(cos(a), sin(a)) * 0.34)
	var ring := PackedVector2Array()
	for p in outer:
		ring.append(p)
	ring.append(outer[0])
	ring.append(inner[0])
	for i in range(inner.size() - 1, -1, -1):
		ring.append(inner[i])
	ring.append(inner[0])
	return [
		ring,
		_rot_rect(Vector2.ZERO, 0.12, 0.92, deg_to_rad(45.0)),
	]


# ── Characters & props ───────────────────────────────────────────────────────

static func _skull() -> Array:
	var cranium := PackedVector2Array()
	var n := 22
	for i in range(n + 1):
		var a := lerpf(PI, 0.0, float(i) / float(n))
		cranium.append(Vector2(cos(a) * 0.32, -0.06 - sin(a) * 0.34))
	# Eyes sit on the remade cranium; keep sockets above the jaw.
	cranium.append(Vector2(0.22, 0.10))
	cranium.append(Vector2(0.16, 0.22))
	cranium.append(Vector2(0.18, 0.38))
	cranium.append(Vector2(0.08, 0.34))
	cranium.append(Vector2(0.04, 0.44))
	cranium.append(Vector2(-0.04, 0.44))
	cranium.append(Vector2(-0.08, 0.34))
	cranium.append(Vector2(-0.18, 0.38))
	cranium.append(Vector2(-0.16, 0.22))
	cranium.append(Vector2(-0.22, 0.10))
	return [
		cranium,
		_oval(Vector2(-0.12, -0.08), 0.08, 0.10),
		_oval(Vector2(0.12, -0.08), 0.08, 0.10),
		PackedVector2Array([Vector2(0.00, 0.04), Vector2(0.06, 0.16), Vector2(-0.06, 0.16)]),
	]


static func _hop_cone(c: Vector2, s: float, ang: float) -> PackedVector2Array:
	return _oval(c, 0.09 * s, 0.15 * s, ang, 16)


static func _hop_head_skull() -> Array:
	# Signature hop-head: the skull crowned and composed with hop cones.
	var polys: Array = _skull()
	polys.append(_hop_cone(Vector2(0.00, -0.42), 1.05, 0.0))
	polys.append(_hop_cone(Vector2(-0.18, -0.34), 0.90, deg_to_rad(-28.0)))
	polys.append(_hop_cone(Vector2(0.18, -0.34), 0.90, deg_to_rad(28.0)))
	polys.append(_hop_cone(Vector2(-0.30, -0.16), 0.72, deg_to_rad(-50.0)))
	polys.append(_hop_cone(Vector2(0.30, -0.16), 0.72, deg_to_rad(50.0)))
	polys.append(_oval(Vector2(-0.22, -0.28), 0.10, 0.05, deg_to_rad(-40.0)))
	polys.append(_oval(Vector2(0.22, -0.28), 0.10, 0.05, deg_to_rad(40.0)))
	return polys


static func _eyeglasses() -> Array:
	return [
		_oval(Vector2(-0.20, 0.04), 0.18, 0.16),
		_oval(Vector2(0.20, 0.04), 0.18, 0.16),
		_rect(-0.06, 0.00, 0.06, 0.06),
		_rect(-0.50, -0.02, -0.36, 0.04),
		_rect(0.36, -0.02, 0.50, 0.04),
	]


static func _safety_goggles() -> Array:
	return [
		_oval(Vector2(-0.18, 0.02), 0.20, 0.16),
		_oval(Vector2(0.18, 0.02), 0.20, 0.16),
		_rect(-0.08, -0.04, 0.08, 0.06),
		_rect(-0.50, -0.08, 0.50, 0.00),
		_rect(-0.50, -0.04, -0.42, 0.10),
		_rect(0.42, -0.04, 0.50, 0.10),
	]


static func _hat() -> Array:
	return [
		_oval(Vector2(0.0, 0.22), 0.48, 0.12),
		PackedVector2Array([
			Vector2(-0.26, 0.18), Vector2(-0.22, -0.28), Vector2(0.22, -0.28), Vector2(0.26, 0.18),
		]),
		_rect(-0.26, 0.08, 0.26, 0.18),
	]


static func _hardhat() -> Array:
	var dome := PackedVector2Array()
	var n := 18
	for i in range(n + 1):
		var a := lerpf(PI, 0.0, float(i) / float(n))
		dome.append(Vector2(cos(a) * 0.34, 0.08 - sin(a) * 0.32))
	dome.append(Vector2(0.34, 0.16))
	dome.append(Vector2(-0.34, 0.16))
	return [
		dome,
		_oval(Vector2(0.0, 0.20), 0.48, 0.10),
		_rect(-0.06, -0.28, 0.06, 0.06),
	]
