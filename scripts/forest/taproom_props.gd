# taproom_props.gd — the baked things in a secret taproom (solar fridge, trash can,
# empties): assets/forest/taproom/, rendered by tools/blender/forest_taproom/build.py.
class_name TaproomProps
extends RefCounted

const ART_DIR := "res://assets/forest/taproom/"
static var _meta: Dictionary = {}
static var _tex: Dictionary = {}

static func _load() -> void:
	if not _meta.is_empty():
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(ART_DIR + "taproom_meta.json"))
	if not (d is Dictionary):
		return
	_meta = d
	for k in _meta:
		_tex[k] = load(ART_DIR + str(k) + ".png")

## Draw prop `key` with its ground point at `at`.
static func draw(ci: CanvasItem, key: String, at: Vector2) -> void:
	_load()
	var t: Texture2D = _tex.get(key)
	if t == null:
		return
	var m: Dictionary = _meta[key]
	ci.draw_texture_rect(t, Rect2(at - Vector2(float(m.anchor[0]), float(m.anchor[1])) * 0.5, Vector2(float(m.w), float(m.h)) * 0.5), false)
