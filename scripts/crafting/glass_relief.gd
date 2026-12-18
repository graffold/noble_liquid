class_name GlassRelief
extends RefCounted
## Turns the player's brewery logo (the vinyl-shape design, rasterized by
## LiveryLogoLibrary) into an EMBOSSED clear-glass texture: the logo is raised IN
## the glass itself — no colour, just light catching its edges, the way the
## Blender glass renders do it (art work/glasses 3d/custom_glasses.py).
##
## Height = coverage × vinyl brightness, so each stacked vinyl sits at its own
## level and keeps its edges; a soft blur rounds the edges like pressed glass;
## then a top-left light gives white highlights + soft dark shading.

const RES := 384

static func make(logo: Texture2D, depth: float = 1.0) -> ImageTexture:
	if logo == null:
		return null
	var img: Image = logo.get_image()
	if img == null:
		return null
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var s: float = float(RES) / float(maxi(img.get_width(), img.get_height()))
	var w: int = maxi(8, int(img.get_width() * s))
	var h: int = maxi(8, int(img.get_height() * s))
	img.resize(w, h, Image.INTERPOLATE_BILINEAR)
	var src: PackedByteArray = img.get_data()
	var ht := PackedFloat32Array()
	ht.resize(w * h)
	for i in range(w * h):
		var a: float = src[i * 4 + 3] / 255.0
		var lum: float = (0.2126 * src[i * 4] + 0.7152 * src[i * 4 + 1] + 0.0722 * src[i * 4 + 2]) / 255.0
		ht[i] = a * (0.55 + 0.45 * lum)
	ht = _blur(_blur(ht, w, h, 1), w, h, 2)
	var out := PackedByteArray()
	out.resize(w * h * 4)
	var k: float = 3.2 * depth
	for y in range(h):
		for x in range(w):
			var i: int = y * w + x
			var a0: float = ht[maxi(y - 1, 0) * w + maxi(x - 1, 0)]
			var a1: float = ht[mini(y + 1, h - 1) * w + mini(x + 1, w - 1)]
			var d: float = (a0 - a1) * k          # >0 faces the light
			var body: float = clampf(ht[i] * 1.5, 0.0, 1.0) * 0.07   # thicker glass: faint sheen
			var o: int = i * 4
			if d > 0.0:
				out[o] = 255; out[o + 1] = 255; out[o + 2] = 255
				out[o + 3] = int(clampf(d + body, 0.0, 0.95) * 255.0)
			else:
				var dk: float = clampf(-d * 0.75, 0.0, 0.6)
				var t: float = dk / maxf(dk + body, 0.0001)   # blend shade ↔ sheen
				var c: int = int(lerpf(255.0, 18.0, t))
				out[o] = c; out[o + 1] = int(lerpf(255.0, 24.0, t)); out[o + 2] = int(lerpf(255.0, 34.0, t))
				out[o + 3] = int(clampf(dk + body, 0.0, 0.8) * 255.0)
	return ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out))

## Separable box blur, radius r.
static func _blur(src: PackedFloat32Array, w: int, h: int, r: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(w * h)
	var n: float = float(r * 2 + 1)
	for y in range(h):
		for x in range(w):
			var acc := 0.0
			for dx in range(-r, r + 1):
				acc += src[y * w + clampi(x + dx, 0, w - 1)]
			tmp[y * w + x] = acc / n
	var dst := PackedFloat32Array()
	dst.resize(w * h)
	for y in range(h):
		for x in range(w):
			var acc := 0.0
			for dy in range(-r, r + 1):
				acc += tmp[clampi(y + dy, 0, h - 1) * w + x]
			dst[y * w + x] = acc / n
	return dst

## Normalise saved etch modes: every old logo style ("colored", "embedded"
## outline, "engraved") is now the one embossed-in-the-glass style.
static func normalize_mode(mode: String) -> String:
	return "none" if mode == "none" or mode == "" else "embossed"
