# home_brewery.gd — YOUR brewery, in the same shape as an NpcBreweryCatalog entry, so the
# festival can be dressed for you like it is for any other host: your brewery colour on
# the cloth, your logo on the signs (your initials until you design one).
class_name HomeBrewery
extends RefCounted

const ID := "player"
const FRONT_Y := 422.0                  # south wall of the building before additions (outside.tscn)

static var _logo: Texture2D = null      # cropped picture of GameManager.brewery_logo
static var _logo_lum := 0.0             # how light it is, 0–1 (picks the plaque behind it)
static var _logo_hash := 0
static var _drawing := false

static func _gm():
	return Engine.get_main_loop().root.get_node_or_null("GameManager")

static func brewery_name() -> String:
	var gm = _gm()
	var n := str(gm.brewery_name).strip_edges() if gm else ""
	return n if n != "" else "Your brewery"

static func color() -> Color:
	var gm = _gm()
	return gm.brand_color if gm else Color(0.20, 0.34, 0.34)

static func entry() -> Dictionary:
	var gm = _gm()
	return {"id": ID, "name": brewery_name(), "brewer": str(gm.player_name) if gm else "You",
		"exterior": str(gm.bar_style) if gm else "rustic", "layout": "home", "taproom": [0, 0]}

## "Liquid Bliss" → "LB".
static func initials() -> String:
	var out := ""
	for w in brewery_name().split(" ", false):
		if w.to_lower() not in ["the", "and", "of", "&"]:
			out += w[0].to_upper()
	return out.left(3)

## Your logo as a picture, or null (none designed yet / no screen to draw on). Drawn once.
static func logo() -> Texture2D:
	var gm = _gm()
	if gm == null or (gm.brewery_logo.get("elements", []) as Array).is_empty() or DisplayServer.get_name() == "headless":
		return null
	while _drawing:
		await Engine.get_main_loop().process_frame
	var h: int = gm.brewery_logo.hash()
	if h == _logo_hash:
		return _logo
	_drawing = true
	var tex: Texture2D = await LiveryLogoLibrary.rasterize(gm.brewery_logo)
	_drawing = false
	_logo_hash = h
	_logo = null
	if tex == null:
		return null
	var img := tex.get_image()
	var used := img.get_used_rect()
	if used.size.x < 2 or used.size.y < 2:
		return null
	img = img.get_region(used)
	var sum := 0.0
	var n := 0.0
	for x in 40:
		for y in 40:
			var c := img.get_pixel(x * img.get_width() / 40, y * img.get_height() / 40)
			sum += c.get_luminance() * c.a
			n += c.a
	_logo_lum = sum / maxf(n, 0.001)
	img.generate_mipmaps()
	_logo = ImageTexture.create_from_image(img)
	return _logo

## Puts your logo on a blank round plaque (a Sprite2D, `r` = its radius in its own pixels).
static func dress_plaque(plaque: Sprite2D, r: float) -> void:
	var l := Label.new()
	l.text = initials()
	l.add_theme_font_size_override("font_size", int(r * (0.95 if l.text.length() < 3 else 0.7)))
	var ink := color()
	l.add_theme_color_override("font_color", ink if ink.get_luminance() < 0.5 else ink.darkened(0.55))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size = Vector2(r, r) * 2.0
	l.position = -Vector2(r, r)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plaque.add_child(l)
	var tex: Texture2D = await logo()
	if tex == null or not is_instance_valid(plaque):
		return
	l.queue_free()
	if _logo_lum > 0.62:                 # a light logo needs a dark plaque behind it
		var face := Node2D.new()
		var col := ink if ink.get_luminance() < 0.42 else Color("#26292e")
		face.draw.connect(func(): face.draw_circle(Vector2.ZERO, r * 0.875, col, true, -1.0, true))
		plaque.add_child(face)
	var s := Sprite2D.new()
	s.texture = tex
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var sz := tex.get_size()
	s.scale = Vector2.ONE * minf(r * 1.35 / maxf(sz.x, sz.y), r * 1.66 / sz.length())
	plaque.add_child(s)
