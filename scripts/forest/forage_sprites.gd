# forage_sprites.gd — the Blender-rendered plants you can pick in the forest
# (tools/blender/forest_forage/build.py → assets/forest/forage/). Everything the still
# can use: fruit trees, bushes and flowers, herbs, potatoes, wild yeast, wild saplings.
#   <fruit>_ripe / _some / _leaf / _bloom / _fall / _bare,  sapling_<fruit>_leaf / _ripe / _dead
# Load it by path (no class_name): works before the editor has rescanned class names.
extends RefCounted

const DIR := "res://assets/forest/forage/"
const DRAW_SCALE := 0.5          # rendered at 2x
const OUTLINE_SHADER := "res://scripts/forest/pick_outline.gdshader"

static var _meta: Dictionary = {}
static var _tex: Dictionary = {}

static func meta(key: String) -> Dictionary:
	if _meta.is_empty():
		var f := FileAccess.open(DIR + "forage_meta.json", FileAccess.READ)
		var d = JSON.parse_string(f.get_as_text()) if f else null
		if d is Dictionary:
			_meta = d
	return _meta.get(key, {})

static func has(key: String) -> bool:
	return not meta(key).is_empty() and tex(key) != null

static func tex(key: String) -> Texture2D:
	if not _tex.has(key):
		var p := DIR + key + ".png"
		_tex[key] = load(p) if ResourceLoader.exists(p) else null
	return _tex[key]

## Where the sprite lands when its ground point is at the origin.
static func rect(key: String, s: float = 1.0) -> Rect2:
	var m := meta(key)
	if m.is_empty():
		return Rect2()
	var k := DRAW_SCALE * s
	var an: Array = m.anchor
	return Rect2(-Vector2(float(an[0]), float(an[1])) * k, Vector2(float(m.w), float(m.h)) * k)

## Draw `key` with its ground point at `at`.
static func draw(ci: CanvasItem, key: String, at: Vector2 = Vector2.ZERO, s: float = 1.0) -> void:
	var t := tex(key)
	if t == null:
		return
	var r := rect(key, s)
	r.position += at
	ci.draw_texture_rect(t, r, false)

## A fresh material for the gold edge (its "strength" says whether you can pick it).
static func outline_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(OUTLINE_SHADER)
	return m
