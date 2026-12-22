# fest_look.gd — how YOUR festival looks: the tents, banners, gate sign and stage curtain
# you design in the livery editor. A piece you haven't designed is plain: your brewery
# colour with your logo. Kept in GameManager.fest_look { piece → LiveryDesign dict }.
class_name FestLook
extends RefCounted

const SHADER := preload("res://scripts/brewtown/fest_cloth.gdshader")
## piece → what it's called, the prop it's printed on, the part of that prop's picture the
## design covers (px), and the size of the drawing area in the editor (same shape).
const PIECES := {
	"tent": {"title": "Tents", "prop": "tent_print", "area": Rect2(66, 58, 368, 162), "size": Vector2(560, 246)},
	"flag": {"title": "Banners", "prop": "flag", "area": Rect2(123, 48, 77, 208), "size": Vector2(140, 378)},
	"arch": {"title": "Gate sign", "prop": "arch", "area": Rect2(189, 58, 502, 90), "size": Vector2(560, 100)},
	"stage": {"title": "Stage curtain", "prop": "stage", "area": Rect2(160, 99, 800, 230), "size": Vector2(560, 161)},
}
const CREAM := "f6efdfff"

static var _art: Dictionary = {}         # piece → {hash, tex}
static var _busy: Dictionary = {}

static func _root() -> Node:
	return Engine.get_main_loop().root

## You can design these once you've won the right to host a FEST.
static func unlocked() -> bool:
	var ft = _root().get_node_or_null("FlagshipTracker")
	return ft != null and not (ft.host_year as Dictionary).is_empty()

static func design(piece: String) -> Dictionary:
	var gm = _root().get_node_or_null("GameManager")
	return (gm.fest_look as Dictionary).get(piece, {}) if gm else {}

static func has(piece: String) -> bool:
	return not design(piece).is_empty()

## What the editor opens with the first time: your colour, your logo (or name), a few stripes.
static func starter(piece: String) -> Dictionary:
	var gm = _root().get_node_or_null("GameManager")
	var d := LiveryDesign.new()
	d.base_color = HomeBrewery.color()
	var sz: Vector2 = PIECES[piece]["size"]
	var ink := CREAM if d.base_color.get_luminance() < 0.55 else "2b2420ff"
	var stripe := func(u: float, v: float, w: float, h: float):         # w, h as shares of the piece
		var el := LiveryDesign.new_shape("square")
		el.merge({"u": u, "v": v, "size_x": w * sz.x / sz.y, "size_y": h, "size_locked": false, "color": ink}, true)
		d.elements.append(el)
	var name_at := func(u: float, v: float, room: float, px: float):
		var t := HomeBrewery.brewery_name()
		var font := LiveryFontLibrary.get_font("serif" if "serif" in LiveryFontLibrary.keys() else "sans")
		while px > 9.0 and font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x > sz.x * room:
			px -= 1.0
		var el := LiveryDesign.new_text(t, px)
		el.merge({"u": u, "v": v, "color": ink, "font": "serif" if "serif" in LiveryFontLibrary.keys() else "sans"}, true)
		d.elements.append(el)
	var logo: Dictionary = gm.brewery_logo if gm else {}
	var has_logo := not (logo.get("elements", []) as Array).is_empty()
	var logo_at := func(u: float, v: float, h: float):
		var el := LiveryDesign.new_logo(HomeBrewery.brewery_name(), logo)
		el.merge({"u": u, "v": v, "size": h}, true)
		d.elements.append(el)
	match piece:
		"tent":
			for i in [1, 6]:
				stripe.call((i + 0.5) / 8.0, 0.5, 1.0 / 8.0, 1.0)
			if has_logo:
				logo_at.call(0.5, 0.45, 0.6)
			else:
				name_at.call(0.5, 0.5, 0.42, 52.0)
		"flag":
			stripe.call(0.5, 0.18, 1.0, 0.03)
			stripe.call(0.5, 0.7, 1.0, 0.03)
			if has_logo:
				logo_at.call(0.5, 0.44, 0.24)
			else:
				var el := LiveryDesign.new_text(HomeBrewery.initials(), 58.0)
				el.merge({"u": 0.5, "v": 0.44, "color": ink}, true)
				d.elements.append(el)
		"arch":
			name_at.call(0.5, 0.62, 0.7, 40.0)
		"stage":
			if has_logo:
				logo_at.call(0.14, 0.42, 0.42)
				logo_at.call(0.86, 0.42, 0.42)
			name_at.call(0.5, 0.36, 0.5, 38.0)          # above the drums
	return d.to_dict()

## The design as a picture (its artwork; the cloth colour is separate). Null when headless.
static func _picture(piece: String) -> Texture2D:
	var d := design(piece)
	if d.is_empty() or DisplayServer.get_name() == "headless":
		return null
	while _busy.has(piece):
		await Engine.get_main_loop().process_frame
	var h := d.hash()
	if _art.has(piece) and _art[piece]["hash"] == h:
		return _art[piece]["tex"]
	_busy[piece] = true
	var tex: Texture2D = await LiveryLogoLibrary.rasterize_cloth(d, PIECES[piece]["size"])
	_busy.erase(piece)
	_art[piece] = {"hash": h, "tex": tex}
	return tex

static func cloth_material(piece: String, pic_size: Vector2, base: Color, art: Texture2D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	var a: Rect2 = PIECES[piece]["area"]
	m.set_shader_parameter("area", Vector4(a.position.x / pic_size.x, a.position.y / pic_size.y, a.size.x / pic_size.x, a.size.y / pic_size.y))
	m.set_shader_parameter("base", base)
	m.set_shader_parameter("art", art)
	return m

## Prints your design on a prop made by BreweryVenue._prop (nothing happens without one).
static func dress(prop: Node2D, piece: String) -> void:
	if not has(piece):
		return
	var cloth := prop.get_node_or_null("Cloth") as Sprite2D
	if cloth == null:
		return
	var base := LiveryDesign.from_dict(design(piece)).base_color
	cloth.modulate = base                       # right colour at once, artwork a moment later
	var tex: Texture2D = await _picture(piece)
	if tex == null or not is_instance_valid(cloth):
		return
	cloth.modulate = Color.WHITE
	cloth.material = cloth_material(piece, cloth.texture.get_size(), base, tex)

## Opens the livery editor on one piece. `done` is called with true (saved) or false.
static func open_editor(piece: String, host: Node, done := Callable()) -> CanvasLayer:
	var ed: CanvasLayer = load("res://scripts/ui/livery/livery_editor.gd").new()
	ed.setup_cloth(piece, design(piece) if has(piece) else starter(piece))
	ed.design_saved.connect(func(d: Dictionary):
		_root().get_node("GameManager").fest_look[piece] = d
		if done.is_valid():
			done.call(true))
	ed.canceled.connect(func():
		if done.is_valid():
			done.call(false))
	host.add_child(ed)
	return ed

static func reset(piece: String) -> void:
	_root().get_node("GameManager").fest_look.erase(piece)
