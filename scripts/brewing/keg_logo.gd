extends RefCounted
## Brand logo for a brewery keg, made READABLE at keg size.
##
## A keg sticker is only ~5" tall — a few pixels in the brewery view — so the player's
## can/bottle label can't go on as-is. design_for_batch() picks the design, simplify()
## strips it down, finish_image() turns the raster into a bold, flat sticker:
##
##   1. SOURCE   the beer's recipe label (RecipeLibrary "livery"). Beers with no label
##               (the preloaded starter kegs, test beers) get starter_design(): a dark
##               badge with one bold icon picked from the style.
##   2. DROP     text smaller than MIN_TEXT_FRAC of the logo height (fine print, taglines,
##               ABV) and shapes under MIN_SHAPE_FRAC of the biggest shape (specks, dots).
##   3. CAP      keep the KEEP_MAX biggest pieces (in their original layer order).
##   4. FLATTEN  gradients → their first colour; thin outlines thickened.
##   5. POSTER   ≤ MAX_COLOURS flat colours, hard alpha edge, at STICKER_PX.
##   6. INK      a dark rim around the silhouette so it pops on steel (like the van glyphs).

const KEEP_MAX := 4
const MIN_TEXT_FRAC := 0.25      # letters must be ≥ 25% of the logo's height to survive
const MIN_SHAPE_FRAC := 0.18     # shapes < 18% of the biggest shape's size are dropped
const MIN_OUTLINE_PX := 14.0     # outline strokes (at the 512 px raster) thickened to this
const FLAT_BAND_PX := 512.0 * 0.8   # LiveryCanvas flat band height at the 512 raster
const STICKER_PX := 96           # final sticker size (longest side)
const MAX_COLOURS := 4
const INK := Color(0.02, 0.02, 0.04)

## Bold one-piece icons for beers without a designed label.
const STYLE_ICONS := {
	"pale_ale": "hop", "ipa": "hop", "hazy_ipa": "hop", "double_ipa": "hop",
	"blonde": "sun", "pilsner": "sun", "lager": "sun", "kolsch": "sun", "wheat": "barley",
	"porter": "moon", "stout": "moon", "amber": "leaf", "red": "leaf", "brown": "barrel",
}
const FALLBACK_ICONS := ["hop", "barley", "star", "sun", "moon", "leaf", "mountain", "anchor"]


## The (unsimplified) logo design for a keg's beer, or {} for an empty keg.
static func design_for_batch(batch: Dictionary) -> Dictionary:
	var beer: String = str(batch.get("recipe_name", ""))
	if beer == "" and not batch.has("label_color"):
		return {}
	var rl = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("RecipeLibrary") \
			if Engine.get_main_loop() is SceneTree else null
	if rl != null and beer != "" and not batch.get("starter", false):
		for r in rl.get_all_recipes():
			if r is Dictionary and str(r.get("name", "")) == beer:
				var liv = r.get("livery", {})
				if liv is Dictionary and not (liv.get("elements", []) as Array).is_empty():
					return liv
				break
	var lc: String = str(batch.get("label_color", ""))
	var brand: Color = Color(lc) if lc != "" and Color.html_is_valid(lc) else Color(0.83, 0.66, 0.2)
	return starter_design(str(batch.get("target_style", "")), beer, brand)


## A simple badge: dark disc in the brand's shade + one big light icon.
static func starter_design(style_id: String, beer_name: String, brand: Color) -> Dictionary:
	var icon: String = STYLE_ICONS.get(style_id, "")
	if icon == "":
		for key in STYLE_ICONS:
			if style_id.contains(str(key)):
				icon = STYLE_ICONS[key]
				break
	if icon == "":
		icon = FALLBACK_ICONS[absi(beer_name.hash()) % FALLBACK_ICONS.size()]
	var disc: Color = brand.darkened(0.62)
	var light: Color = brand.lightened(0.55) if brand.get_luminance() < 0.75 else Color(0.97, 0.93, 0.82)
	var badge := LiveryDesign.new_shape("circle")
	badge["size"] = 1.0; badge["size_x"] = 1.0; badge["size_y"] = 1.0
	badge["color"] = disc.to_html(true)
	var mark := LiveryDesign.new_shape(icon)
	mark["size"] = 0.66; mark["size_x"] = 0.66; mark["size_y"] = 0.66
	mark["color"] = light.to_html(true)
	return {"elements": [badge, mark]}


## How big an element reads, as a fraction of the logo band height.
static func _measure(el: Dictionary) -> float:
	match str(el.get("type", "shape")):
		"text":
			return float(el.get("font_size", 28)) / FLAT_BAND_PX
		"logo":
			return float(el.get("size", 0.6))
		_:
			var legacy: float = float(el.get("size", 0.28))
			return maxf(float(el.get("size_x", legacy)), float(el.get("size_y", legacy)))


## The keg-size version of a design (see the header for the rules).
static func simplify(design: Dictionary) -> Dictionary:
	var d: Dictionary = design.duplicate(true)
	var els: Array = d.get("elements", [])
	var biggest_shape: float = 0.0
	for el in els:
		if el is Dictionary and str(el.get("type", "shape")) != "text":
			biggest_shape = maxf(biggest_shape, _measure(el))
	var kept: Array = []      # [measure, index, element]
	for i in els.size():
		var el = els[i]
		if not (el is Dictionary):
			continue
		var m: float = _measure(el)
		var t: String = str(el.get("type", "shape"))
		if t == "text":
			if m < MIN_TEXT_FRAC:
				continue
		elif m < biggest_shape * MIN_SHAPE_FRAC:
			continue
		var e: Dictionary = (el as Dictionary).duplicate(true)
		e["gradient"] = false
		if t == "shape" and e.get("outline", false):
			e["outline_width"] = maxf(float(e.get("outline_width", 4.0)), MIN_OUTLINE_PX)
		if t == "logo" and e.get("design") is Dictionary:
			e["design"] = simplify(e["design"])
		kept.append([m, i, e])
	if kept.is_empty():
		# everything was fine print — keep the single biggest piece so the keg still has a mark
		var best := -1.0
		for i in els.size():
			if els[i] is Dictionary and _measure(els[i]) > best:
				best = _measure(els[i])
				kept = [[best, i, (els[i] as Dictionary).duplicate(true)]]
	kept.sort_custom(func(a, b): return a[0] > b[0])
	kept = kept.slice(0, KEEP_MAX)
	kept.sort_custom(func(a, b): return a[1] < b[1])     # back to layer order
	var out: Array = []
	for k in kept:
		out.append(k[2])
	d["elements"] = out
	return d


## Raster → flat sticker: shrink, hard alpha, ≤ MAX_COLOURS colours, ink rim.
static func finish_image(src: Image) -> ImageTexture:
	var img: Image = src.duplicate()
	img.convert(Image.FORMAT_RGBA8)
	var w: int = img.get_width()
	var h: int = img.get_height()
	if w <= 0 or h <= 0:
		return null
	var s: float = float(STICKER_PX) / float(maxi(w, h))
	var nw: int = maxi(int(round(w * s)), 4)
	var nh: int = maxi(int(round(h * s)), 4)
	img.resize(nw, nh, Image.INTERPOLATE_LANCZOS)

	# palette: the MAX_COLOURS most-used colours (4 levels per channel buckets)
	var buckets := {}
	for y in nh:
		for x in nw:
			var c: Color = img.get_pixel(x, y)
			if c.a < 0.5:
				continue
			var key: int = (int(c.r * 3.99) << 4) | (int(c.g * 3.99) << 2) | int(c.b * 3.99)
			if not buckets.has(key):
				buckets[key] = [0, Vector3.ZERO]
			buckets[key][0] += 1
			buckets[key][1] += Vector3(c.r, c.g, c.b)
	var keys: Array = buckets.keys()
	keys.sort_custom(func(a, b): return buckets[a][0] > buckets[b][0])
	var pal: Array = []
	for k in keys.slice(0, MAX_COLOURS):
		var sum: Vector3 = buckets[k][1] / float(buckets[k][0])
		pal.append(Color(sum.x, sum.y, sum.z))

	var rim: int = maxi(2, int(round(STICKER_PX * 0.04)))
	var out := Image.create(nw + rim * 2, nh + rim * 2, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	var solid := PackedByteArray()
	solid.resize(nw * nh)
	for y in nh:
		for x in nw:
			var c: Color = img.get_pixel(x, y)
			if c.a < 0.5 or pal.is_empty():
				continue
			solid[y * nw + x] = 1
			var best: Color = pal[0]
			var bd: float = 99.0
			for p in pal:
				var pc: Color = p
				var dd: float = (pc.r - c.r) * (pc.r - c.r) + (pc.g - c.g) * (pc.g - c.g) + (pc.b - c.b) * (pc.b - c.b)
				if dd < bd:
					bd = dd
					best = pc
			out.set_pixel(x + rim, y + rim, best)
	# ink rim: any empty pixel within `rim` of the silhouette
	for y in nh + rim * 2:
		for x in nw + rim * 2:
			if out.get_pixel(x, y).a > 0.5:
				continue
			var hit := false
			for dy in range(-rim, rim + 1):
				if hit:
					break
				var sy: int = y - rim + dy
				if sy < 0 or sy >= nh:
					continue
				for dx in range(-rim, rim + 1):
					var sx: int = x - rim + dx
					if sx < 0 or sx >= nw or dx * dx + dy * dy > rim * rim:
						continue
					if solid[sy * nw + sx] == 1:
						hit = true
						break
			if hit:
				out.set_pixel(x, y, INK)
	out.generate_mipmaps()
	return ImageTexture.create_from_image(out)
