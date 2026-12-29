# exterior_icons.gd — small procedural icons for telling the farm buildings apart
# at a glance: a barley ear (malt) and a hop cone (hops). 128 px, transparent.
class_name ExteriorIcons
extends RefCounted

const S := 128
static var _cache: Dictionary = {}

static func get_icon(kind: String) -> ImageTexture:
	if _cache.has(kind):
		return _cache[kind]
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	if kind == "hop":
		_hop(img)
	elif kind == "sour":
		_sour(img)
	elif kind == "still":
		_still(img)
	else:
		_barley(img)
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_cache[kind] = t
	return t

static func _ellipse(img: Image, cx: float, cy: float, rx: float, ry: float, col: Color) -> void:
	for yy in range(int(cy - ry) - 1, int(cy + ry) + 2):
		if yy < 0 or yy >= S:
			continue
		var dy := (yy - cy) / ry
		if absf(dy) > 1.0:
			continue
		var hw := rx * sqrt(1.0 - dy * dy)
		for xx in range(int(cx - hw), int(cx + hw) + 1):
			if xx >= 0 and xx < S:
				img.set_pixel(xx, yy, img.get_pixel(xx, yy).blend(col))

static func _line(img: Image, a: Vector2, b: Vector2, w: float, col: Color) -> void:
	var n := int(a.distance_to(b)) + 1
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		_ellipse(img, p.x, p.y, w, w, col)

## The sour program: an oak barrel head-on (staves + hoops) with a drop over it.
static func _sour(img: Image) -> void:
	var oak := Color.html("#9a6236")
	var oak_dk := Color.html("#6a3e1f")
	var hoop := Color.html("#262626")
	_ellipse(img, 64, 74, 40, 46, oak_dk)
	_ellipse(img, 64, 74, 36, 43, oak)
	for k in [-24, -12, 0, 12, 24]:
		_line(img, Vector2(64 + k, 34), Vector2(64 + k, 114), 1.2, oak_dk)
	for yy in [46, 102]:
		_line(img, Vector2(30, yy), Vector2(98, yy), 3.0, hoop)
	var plum := Color.html("#c9a2dd")
	_ellipse(img, 64, 22, 11, 13, plum)
	_line(img, Vector2(64, 4), Vector2(64, 18), 5.0, plum)

static func _barley(img: Image) -> void:
	var dark := Color.html("#7a5a1c"); var grain := Color.html("#e3b54e"); var hi := Color.html("#f6d98a")
	_line(img, Vector2(64, 124), Vector2(64, 40), 2.2, dark)
	for i in 7:
		var y := 40.0 + i * 11.0
		for s in [-1.0, 1.0]:
			var x: float = 64.0 + s * 8.0
			_line(img, Vector2(x, y - 6), Vector2(x + s * 16, y - 26), 1.0, dark)   # awn
			_ellipse(img, x, y, 8.5, 11.0, dark)
			_ellipse(img, x, y, 6.8, 9.2, grain)
			_ellipse(img, x - s * 2.0, y - 3.0, 2.5, 4.0, hi)
	_ellipse(img, 64, 30, 6.5, 9.5, dark)
	_ellipse(img, 64, 30, 5.0, 8.0, grain)
	_line(img, Vector2(64, 22), Vector2(64, 4), 1.0, dark)

## A pot still: a round belly, a swan's neck and the arm down to the can.
static func _still(img: Image) -> void:
	var dark := Color.html("#5a2c14"); var cu := Color.html("#d98a52"); var hi := Color.html("#ffd0a0")
	_ellipse(img, 46, 84, 36, 32, dark)
	_ellipse(img, 46, 84, 32, 28, cu)
	_ellipse(img, 46, 48, 17, 17, dark)
	_ellipse(img, 46, 48, 13, 13, cu)
	for pair in [[7.0, dark], [4.0, cu]]:
		_line(img, Vector2(46, 34), Vector2(54, 20), pair[0], pair[1])
		_line(img, Vector2(54, 20), Vector2(84, 20), pair[0], pair[1])
		_line(img, Vector2(84, 20), Vector2(104, 72), pair[0], pair[1])
	_ellipse(img, 104, 94, 17, 22, dark)
	_ellipse(img, 104, 94, 13, 18, Color.html("#c9ced2"))
	_ellipse(img, 34, 74, 8, 11, hi)

static func _hop(img: Image) -> void:
	var dark := Color.html("#2f5a1a"); var g1 := Color.html("#78b845"); var g2 := Color.html("#5c9a32"); var hi := Color.html("#b5e07c")
	# leaf behind the cone
	_ellipse(img, 92, 34, 22, 14, dark)
	_ellipse(img, 92, 34, 19, 11, g2)
	_line(img, Vector2(74, 36), Vector2(110, 32), 1.0, dark)
	_line(img, Vector2(64, 20), Vector2(80, 6), 2.0, dark)   # stem
	# overlapping bracts, widest in the middle
	for r in 7:
		var t := (r + 0.5) / 7.0
		var y := 28.0 + r * 13.0
		var half := 8.0 + 22.0 * sin(PI * clampf(t * 1.05, 0.0, 1.0))
		var n := 2 if r == 0 or r == 6 else 3
		for k in n:
			var x := 64.0 + (k - (n - 1) / 2.0) * (half * 2.0 / maxf(n, 1))
			_ellipse(img, x, y, 13.0, 11.0, dark)
			_ellipse(img, x, y, 11.0, 9.0, g1 if (r + k) % 2 == 0 else g2)
			_ellipse(img, x - 3.0, y - 3.0, 4.0, 3.0, hi)
