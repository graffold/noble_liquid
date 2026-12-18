# exterior_textures.gd — procedural 256 px material textures for the brewery
# exterior (siding, roofs, masonry, metals). Ported from the exterior mockup page
# so the in-game look matches what the user approved. Generated once per key and
# cached; keys look like "corten", "seam:#3d4247", "shingle:#3b3c3e".
class_name ExteriorTextures
extends RefCounted

const S := 256
static var _cache: Dictionary = {}

static func get_tex(key: String) -> ImageTexture:
	if _cache.has(key):
		return _cache[key]
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var parts := key.split(":", true, 1)
	var name: String = parts[0]
	var arg: String = parts[1] if parts.size() > 1 else ""
	_draw(img, name, arg, rng)
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t

# ── helpers ─────────────────────────────────────────────────────────────────
static func _c(hex: String) -> Color:
	return Color.html(hex)

static func _shade(c: Color, f: float) -> Color:
	return Color(clampf(c.r * f, 0, 1), clampf(c.g * f, 0, 1), clampf(c.b * f, 0, 1), c.a)

static func _rect(img: Image, x: float, y: float, w: float, h: float, col: Color) -> void:
	# wraps horizontally/vertically so patterns tile seamlessly
	var x0 := int(floor(x)); var y0 := int(floor(y))
	var x1 := int(ceil(x + w)); var y1 := int(ceil(y + h))
	for oy in [-S, 0, S]:
		for ox in [-S, 0, S]:
			var a := Rect2i(x0 + ox, y0 + oy, x1 - x0, y1 - y0).intersection(Rect2i(0, 0, S, S))
			if a.size.x > 0 and a.size.y > 0:
				if col.a >= 0.999:
					img.fill_rect(a, col)
				else:
					for yy in range(a.position.y, a.end.y):
						for xx in range(a.position.x, a.end.x):
							img.set_pixel(xx, yy, img.get_pixel(xx, yy).blend(col))

static func _ellipse(img: Image, cx: float, cy: float, rx: float, ry: float, col: Color) -> void:
	for yy in range(int(cy - ry), int(cy + ry) + 1):
		var dy := (yy - cy) / ry
		if absf(dy) > 1.0:
			continue
		var hw := rx * sqrt(1.0 - dy * dy)
		_rect(img, cx - hw, yy, hw * 2.0, 1, col)

static func _sine_v(img: Image, period: float, a: Color, b: Color) -> void:
	for x in S:
		var v := 0.5 + 0.5 * sin(x / period * TAU)
		img.fill_rect(Rect2i(x, 0, 1, S), a.lerp(b, v))

static func _blocks(img: Image, rng: RandomNumberGenerator, face: String, mortar: String, bw: int, bh: int, stack: bool, vary: float = 0.15) -> void:
	img.fill(_c(mortar))
	var y := 0
	while y < S:
		var off := 0 if stack or (y / bh) % 2 == 0 else bw / 2
		var x := -bw
		while x < S:
			_rect(img, x + off + 2, y + 2, bw - 4, bh - 4, _shade(_c(face), 1.0 - vary / 2.0 + rng.randf() * vary))
			x += bw
		y += bh

static func _bb(img: Image, base: String, batten: String, hi: String) -> void:
	img.fill(_c(base))
	for x in range(0, S, 32):
		_rect(img, x + 27, 0, 5, S, _c(batten))
		_rect(img, x + 26, 0, 1, S, _c(hi))

static func _lap(img: Image, rng: RandomNumberGenerator, c: String, hi: String, lo: String, h: int = 16) -> void:
	for y in range(0, S, h):
		_rect(img, 0, y, S, h, _shade(_c(c), 0.88 + rng.randf() * 0.22))
		_rect(img, 0, y, S, 2, _c(hi))
		_rect(img, 0, y + h - 1, S, 1, _c(lo))

static func _specks(img: Image, rng: RandomNumberGenerator, n: int, cols: Array, w: float = 2, h: float = 2) -> void:
	for i in n:
		_rect(img, rng.randf() * S, rng.randf() * S, w, h, cols[rng.randi() % cols.size()])

# ── materials ───────────────────────────────────────────────────────────────
static func _draw(img: Image, name: String, arg: String, rng: RandomNumberGenerator) -> void:
	match name:
		"barnwood":
			var cs := ["#8f8c85", "#7d7a74", "#99958d", "#86837c", "#918d84"]
			for x in range(0, S, 32):
				_rect(img, x, 0, 32, S, _c(cs[rng.randi() % cs.size()]))
				for k in 4:
					_rect(img, x + 4 + rng.randf() * 24, 0, 1, S, Color(0.24, 0.23, 0.21, 0.25))
				_rect(img, x + 28, 0, 4, S, _c("#5d5b56"))
				_rect(img, x + 27, 0, 1, S, _c("#a5a19a"))
		"bbBlack": _bb(img, "#2b2d30", "#1a1b1d", "#3d4044")
		"bbGrey": _bb(img, "#8b9095", "#6c7176", "#a6abb0")
		"redBarn":
			for x in range(0, S, 32):
				_rect(img, x, 0, 32, S, _shade(_c("#8e2f25"), 0.88 + rng.randf() * 0.2))
			_specks(img, rng, 300, [Color(0.9, 0.82, 0.78, 0.08)], 1, 6)
			for x in range(0, S, 32):
				_rect(img, x + 27, 0, 5, S, _c("#62201a"))
				_rect(img, x + 26, 0, 1, S, _c("#b04a3e"))
		"galv": _sine_v(img, 16, Color8(140, 148, 155), Color8(220, 226, 230))
		"corr": _sine_v(img, 16, Color8(150, 157, 163), Color8(225, 229, 233))
		"galvRust":
			_sine_v(img, 16, Color8(140, 148, 155), Color8(220, 226, 230))
			for i in 40:
				var x := rng.randf() * S; var w := 3 + rng.randf() * 10; var h := 30 + rng.randf() * 120; var y := rng.randf() * S
				for k in 8:
					_rect(img, x, y + h * k / 8.0, w, h / 8.0, Color(0.59, 0.29, 0.12, 0.55 * (1.0 - k / 8.0)))
		"corten":
			_sine_v(img, 16, Color8(112, 52, 26), Color8(176, 94, 48))
			_specks(img, rng, 900, [Color(0.24, 0.1, 0.04, 0.25), Color(0.82, 0.51, 0.27, 0.2)], 3, 2)
		"contRed": _sine_v(img, 24, Color8(110, 46, 30), Color8(150, 64, 42))
		"contSlate": _sine_v(img, 24, Color8(66, 80, 90), Color8(92, 106, 116))
		"block": _blocks(img, rng, "#b1afa9", "#86847f", 64, 32, false)
		"blockWhite": _blocks(img, rng, "#ebe7dd", "#cfcabf", 64, 32, false, 0.06)
		"blockGreen": _blocks(img, rng, "#2e5644", "#22402f", 64, 32, false, 0.08)
		"blockCharcoal": _blocks(img, rng, "#4c5054", "#34373a", 128, 64, true, 0.08)
		"blockTan":
			_blocks(img, rng, "#b89c72", "#8e7754", 64, 32, false, 0.18)
			_specks(img, rng, 800, [Color(0.31, 0.24, 0.12, 0.15)])
		"limestone": _blocks(img, rng, "#e2d6bb", "#b5a98f", 96, 40, false, 0.1)
		"stone":
			img.fill(_c("#5f5a53"))
			var cs := ["#9b958a", "#857f75", "#a8a295", "#7c766c", "#938d81", "#8a8478"]
			for y in range(0, S, 34):
				var x := -rng.randf() * 30
				while x < S:
					var w := 34 + rng.randf() * 46
					_rect(img, x + 3, y + 3, w - 6, 28, _c(cs[rng.randi() % cs.size()]))
					x += w
		"riverRock":
			img.fill(_c("#5e5346"))
			var cs := ["#8a7560", "#a08b72", "#6f6a62", "#9c9384", "#7d6650", "#b3a48c"]
			for i in 150:
				_ellipse(img, rng.randf() * S, rng.randf() * S, 7 + rng.randf() * 12, 5 + rng.randf() * 8, _c(cs[rng.randi() % cs.size()]))
		"slate":
			img.fill(_c("#2c2f33"))
			var cs := ["#4a4f55", "#5a5f66", "#3d4247", "#6a6e73", "#545a60"]
			var y := 0
			while y < S:
				var h := 6 + rng.randi() % 8
				var x := -rng.randf() * 60
				while x < S:
					var w := 30 + rng.randf() * 80
					_rect(img, x, y, w - 2, h - 1, _c(cs[rng.randi() % cs.size()]))
					x += w
				y += h
		"boardConcrete":
			for y in range(0, S, 24):
				_rect(img, 0, y, S, 24, _shade(_c("#a6a49f"), 0.92 + rng.randf() * 0.12))
				_rect(img, 0, y + 23, S, 1, Color(0, 0, 0, 0.12))
			for y in range(36, S, 96):
				for x in range(32, S, 64):
					_ellipse(img, x, y, 3, 3, _c("#6f6d69"))
		"timber":
			for x in range(0, S, 24):
				_rect(img, x, 0, 24, S, _shade(_c("#523726"), 0.85 + rng.randf() * 0.3))
				_rect(img, x + 22, 0, 2, S, _c("#2f2017"))
		"tudor":
			img.fill(_c("#e6dcc3"))
			_specks(img, rng, 600, [Color(0.47, 0.39, 0.27, 0.07)], 3, 3)
			var tb := _c("#3a2618")
			for x in range(0, S, 64):
				_rect(img, x, 0, 10, S, tb)
			_rect(img, 0, 0, S, 10, tb)
			_rect(img, 0, 124, S, 10, tb)
			for x in range(0, S, 128):
				for k in 114:
					var t := k / 114.0
					_rect(img, x + 10 + t * 54, 124 - t * 114, 8, 8, tb)
					_rect(img, x + 74 + t * 54, 10 + t * 114, 8, 8, tb)
		"cedar": _lap(img, rng, "#c98a46", "#e0a35e", "#7d4c1f")
		"blonde": _lap(img, rng, "#dcbd86", "#ebd2a3", "#a5834f")
		"pallet":
			var cs := ["#9a7a55", "#b08d62", "#7d5f40", "#a88a68", "#c2a27a", "#8c6b4a"]
			for y in range(0, S, 14):
				var x := -rng.randf() * 80
				while x < S:
					var w := 60 + rng.randf() * 120
					_rect(img, x, y, w, 13, _c(cs[rng.randi() % cs.size()]))
					_rect(img, x + w - 1, y, 1, 13, _c("#3e2d1d"))
					x += w
				_rect(img, 0, y + 13, S, 1, _c("#4a3826"))
		"charred":
			for x in range(0, S, 24):
				_rect(img, x, 0, 24, S, _shade(_c("#242220"), 0.85 + rng.randf() * 0.3))
				_rect(img, x + 23, 0, 1, S, _c("#121110"))
			_specks(img, rng, 500, [_c("#3a3632"), _c("#151413")], 4, 1)
		"ebony":
			for x in range(0, S, 16):
				_rect(img, x, 0, 16, S, _shade(_c("#1c1917"), 0.85 + rng.randf() * 0.3))
				_rect(img, x + 15, 0, 1, S, _c("#0b0a09"))
			for x in range(0, S, 64):
				_rect(img, x + 62, 0, 2, S, _c("#c9a03a"))
		"marble":
			img.fill(_c("#ece9e4"))
			for i in 14:
				var x := rng.randf() * S; var y := rng.randf() * S
				var a := 0.15 + rng.randf() * 0.25
				for k in 5:
					var nx := x + (rng.randf() - 0.3) * 60; var ny := y + (rng.randf() - 0.5) * 60
					for s in 30:
						var t := s / 30.0
						_rect(img, lerpf(x, nx, t), lerpf(y, ny, t), 1.5, 1.5, Color(0.43, 0.43, 0.45, a))
					x = nx; y = ny
			var g := _c("#c9a03a")
			_rect(img, 0, 0, S, 3, g); _rect(img, 0, 0, 3, S, g); _rect(img, 0, 126, S, 3, g); _rect(img, 126, 0, 3, S, g)
		"decoSteel":
			img.fill(_c("#171717"))
			for y in range(0, S, 128):
				_rect(img, 0, y + 40, S, 4, _c("#c9a03a")); _rect(img, 0, y + 50, S, 2, _c("#c9a03a")); _rect(img, 0, y + 58, S, 1, _c("#c9a03a"))
			for x in range(0, S, 64):
				_rect(img, x, 0, 1, S, Color(1, 1, 1, 0.05))
		"rivetSteel":
			img.fill(_c("#3b3f43"))
			for x in range(0, S, 64):
				_rect(img, x + 62, 0, 2, S, _c("#2c2f33"))
			for y in range(0, S, 128):
				_rect(img, 0, y + 56, S, 14, _c("#24272a")); _rect(img, 0, y + 56, S, 2, _c("#7e878e"))
				for x in range(8, S, 16):
					_ellipse(img, x, y + 63, 2.2, 2.2, _c("#aab2b8"))
		"copper":
			# weathered copper: mostly verdigris in slightly varied panels, the odd bronze one,
			# streaks running down each panel
			for y in range(0, S, 32):
				for x in range(0, S, 64):
					var p := rng.randf()
					var base := "#5f9d88" if p > 0.45 else ("#6f9a80" if p > 0.08 else "#9a6a48")
					_rect(img, x, y, 64, 32, _shade(_c(base), 0.92 + rng.randf() * 0.14))
					for k in 6:
						_rect(img, x + rng.randf() * 62, y, 2, 14 + rng.randf() * 18, Color(0.38, 0.62, 0.53, 0.35))
					_rect(img, x + 62, y, 2, 32, _c("#3d6457")); _rect(img, x, y + 31, 64, 1, _c("#45705f"))
		"zinc":
			img.fill(_c("#868c91"))
			for y in range(0, S, 32):
				var off := 48 if (y / 32) % 2 == 1 else 0
				for x in range(-96, S, 96):
					_rect(img, x + off + 1.5, y + 1.5, 93, 29, _shade(_c("#b6bbbf"), 0.94 + rng.randf() * 0.1))
		"emerald":
			img.fill(_c("#0f3528"))
			for y in range(0, S, 32):
				var off := 32 if (y / 32) % 2 == 1 else 0
				for x in range(-64, S, 64):
					_rect(img, x + off + 2, y + 2, 60, 28, _shade(_c("#1e5e48"), 0.85 + rng.randf() * 0.3))
					_rect(img, x + off + 6, y + 5, 24, 4, Color(0.47, 0.78, 0.63, 0.35))
		"panel":
			img.fill(_c("#e2e6e9"))
			for y in range(0, S, 64):
				_rect(img, 0, y + 62, S, 2, _c("#aeb6bc")); _rect(img, 0, y, S, 1, _c("#f7f9fa"))
		"slats":
			var c := _c(arg) if arg != "" else _c("#9aa1a7")
			img.fill(c)
			for y in range(0, S, 12):
				_rect(img, 0, y + 10, S, 2, _shade(c, 0.7))
		"seam":
			var c := _c(arg)
			img.fill(c)
			for x in range(0, S, 32):
				_rect(img, x + 30, 0, 2, S, _shade(c, 1.45))
				_rect(img, x + 32, 0, 1, S, _shade(c, 0.7))
		"shingle":
			var c := _c(arg)
			img.fill(_shade(c, 0.6))
			for y in range(0, S, 16):
				var off := 16 if (y / 16) % 2 == 1 else 0
				for x in range(-32, S, 32):
					_rect(img, x + off + 1, y + 1, 30, 14, _shade(c, 0.85 + rng.randf() * 0.35))
		"brick":
			img.fill(_c("#b8a998"))
			for y in range(0, S, 16):
				var off := 20 if (y / 16) % 2 == 1 else 0
				for x in range(-40, S, 40):
					_rect(img, x + off + 1.5, y + 1.5, 37, 13, _shade(_c("#8e3d2c"), 0.8 + rng.randf() * 0.35))
		"grainbed":                     # a bed of kernels: base colour from arg
			var g := _c(arg) if arg != "" else _c("#c9a96a")
			img.fill(_shade(g, 0.72))
			for i in 2600:
				var x := rng.randf() * S; var y := rng.randf() * S
				var k := _shade(g, 0.8 + rng.randf() * 0.45)
				_ellipse(img, x, y, 2.6, 1.6, k)
				_rect(img, x - 1, y - 1, 1.5, 1, _shade(k, 1.25))
		"gravel":
			img.fill(_c("#6d6b67"))
			_specks(img, rng, 3000, [_c("#5a5854"), _c("#82807b"), _c("#77746f"), _c("#8f8c86")])
		"concrete":
			img.fill(_c("#bdbab3"))
			_specks(img, rng, 900, [Color(1, 1, 1, 0.12), Color(0, 0, 0, 0.07)])
		_:
			img.fill(Color.MAGENTA)
