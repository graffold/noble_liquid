# forest_water_sprites.gd — the Blender-rendered water gear in the forest
# (tools/blender/forest_water/build.py → assets/forest/water/): spring pumps, batteries,
# the solar panel, the painted pipes and their signs, the path marker.
# Load it by path (no class_name): works before the editor has rescanned class names.
extends RefCounted

const DIR := "res://assets/forest/water/"
const DRAW_SCALE := 0.5          # rendered at 2x

static var _meta: Dictionary = {}
static var _tex: Dictionary = {}

static func meta(key: String) -> Dictionary:
	if _meta.is_empty():
		var f := FileAccess.open(DIR + "forest_water_meta.json", FileAccess.READ)
		var d = JSON.parse_string(f.get_as_text()) if f else null
		if d is Dictionary:
			_meta = d
	return _meta.get(key, {})

static func tex(key: String) -> Texture2D:
	if not _tex.has(key):
		var p := DIR + key + ".png"
		_tex[key] = load(p) if ResourceLoader.exists(p) else null
	return _tex[key]

## Draw a sprite with its ground point at `at`.
static func draw(ci: CanvasItem, key: String, at: Vector2) -> void:
	var m := meta(key)
	if m.is_empty() or tex(key) == null:
		return
	var an: Array = m.anchor
	ci.draw_texture_rect(tex(key), Rect2(at - Vector2(float(an[0]), float(an[1])) * DRAW_SCALE,
			Vector2(float(m.w), float(m.h)) * DRAW_SCALE), false)
