# sour_equipment_art.gd — one piece of sour-warehouse equipment drawn from its
# Blender sprites (art work/sour warehouse 3d/build_sour_equipment.py →
# assets/sour_equipment/, the packaging-line house look: 30° ortho, heights ×0.739,
# floor 1:1, rendered at 2×, anchor pixel = the footprint centre = this node).
#
#   coolship    idle (empty) · hot (steaming wort, its first night) · run (next
#               morning: the wild yeast woke overnight — foam islands + bubbles)
#   foeder      idle (empty / quietly souring) · run (wild ferment: blow-off bubbling)
#   air_intake  idle · run (the cave air line is blowing: fan turns, lamp lit)
#   bottler750  idle · run (bottles walk the belt while the line runs)
#   bottle_pallet / pallet_stack   still props
#
# The state comes from the equipment itself: a sibling/parent with art_state(),
# or for the intake CaveAirline, for the bottler its CanningRun. Hides the flat
# placeholder rects on the body and moves its centred name tag below the art.
extends Node2D
class_name SourEquipmentArt

const DIR := "res://assets/sour_equipment/"
const META := DIR + "sour_equipment_meta.json"
## Real-size coolships + foeders, one set per brewhouse size ("foeder_15"…),
## from tools/blender/build_sour_vessels.py (user 12-21).
const VESSEL_META := DIR + "sour_vessels_meta.json"
const FPS := 10.0

@export var kind: String = "coolship"
## Half the footprint in game px (where the name tag goes, below the art).
@export var foot_half: Vector2 = Vector2(60, 40)

## Testing hook: "" = follow the game, else force "idle" / "hot" / "run".
var force_state: String = ""

static var _meta: Dictionary = {}
var _spr: Sprite2D
var _anchor := Vector2.ZERO
var _sets: Dictionary = {}          # state -> Array[Texture2D]
var _state := ""
var _t := 0.0
var _poll := 0.0

static func meta() -> Dictionary:
	if _meta.is_empty():
		for path in [META, VESSEL_META]:
			var f := FileAccess.open(path, FileAccess.READ)
			if f:
				var d = JSON.parse_string(f.get_as_text())
				if d is Dictionary:
					_meta.merge(d, true)
	return _meta

## The sized set for a vessel ("foeder_15"), or the plain kind if not drawn.
static func sized_kind(base: String, size_bbl: int) -> String:
	var k := "%s_%d" % [base, size_bbl]
	return k if meta().has(k) else base

## Swap to another sprite set (a coolship / foeder rebuilt at a new size).
func set_kind(k: String, half: Vector2) -> void:
	foot_half = half
	if k == kind and _spr != null:
		_hide_placeholders()
		return
	kind = k
	if _spr:
		_spr.queue_free()
		_spr = null
	_sets.clear()
	_state = ""
	_build()

## The drawn sprite's rectangle in global space (for walk-behind fading).
func art_rect() -> Rect2:
	if _spr == null or _spr.texture == null:
		return Rect2(global_position, Vector2.ZERO)
	var sz: Vector2 = _spr.texture.get_size() * _spr.global_scale
	# the render has a little empty margin round the machine — trim it
	return Rect2(_spr.global_position + sz * 0.08, sz * 0.84)

static func has_art() -> bool:
	return ResourceLoader.exists(DIR + "coolship_idle.png") and not meta().is_empty()

func _tex(n: String) -> Texture2D:
	var p := DIR + n + ".png"
	return load(p) if ResourceLoader.exists(p) else null

func _ready() -> void:
	name = "SourArt"
	_build()

func _build() -> void:
	var m: Dictionary = meta().get(kind, {})
	if m.is_empty():
		push_warning("SourEquipmentArt: no sprites for '%s'" % kind)
		return
	_anchor = Vector2(m.anchor[0], m.anchor[1])
	_spr = Sprite2D.new()
	_spr.centered = false
	_spr.scale = Vector2(0.5, 0.5)
	_spr.position = -_anchor * 0.5
	_spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_spr)
	if not m.has("frames"):
		_sets["idle"] = [_tex(kind)]
	else:
		_sets["idle"] = [_tex(kind + "_idle")]
		for st in ["run", "hot"]:
			var arr: Array = []
			for i in int(m.frames):
				var t := _tex("%s_%s_%d" % [kind, st, i])
				if t:
					arr.append(t)
			if not arr.is_empty():
				_sets[st] = arr
	_hide_placeholders()
	_apply(true)

## Placeholder rects off; the centred name tag moves under the footprint.
func _hide_placeholders() -> void:
	var body := get_parent()
	if body == null:
		return
	var nodes: Array = body.get_children()
	for ch in body.get_children():
		nodes.append_array(ch.get_children())          # e.g. Coolship/CoolshipInteract/WortFill
	for ch in nodes:
		if ch is ColorRect:
			(ch as CanvasItem).visible = false
			ch.set_meta("keep_hidden", true)
		elif ch is Label and (ch.name == "L" or ch.name == "Label") and ((ch as Control).offset_top < 0.0 or ch.has_meta("sour_tag")):
			var l := ch as Label
			l.set_meta("sour_tag", true)
			var w := maxf(l.offset_right - l.offset_left, 160.0)
			l.offset_left = -w / 2.0; l.offset_right = w / 2.0
			l.offset_top = foot_half.y + 6.0
			l.offset_bottom = foot_half.y + 6.0 + 48.0
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			if kind.begins_with("coolship") and foot_half.x > 200.0:
				# a big pan's front edge is behind the foeders: name it in its
				# top-left corner instead (user 12-21)
				l.offset_left = -foot_half.x + 14.0; l.offset_right = l.offset_left + w
				l.offset_top = -foot_half.y * 0.739 + 10.0; l.offset_bottom = l.offset_top + 48.0
				l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			l.add_theme_font_size_override("font_size", 11)
			l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
			l.add_theme_constant_override("outline_size", 4)
			l.z_index = 2

## The state the equipment is in right now.
func current_state() -> String:
	if force_state != "":
		return force_state
	match kind:
		"air_intake":
			var al = get_node_or_null("/root/CaveAirline")
			return "run" if al and al.is_active() else "idle"
		"bottler750":
			var r = get_parent().get("_run")
			return "run" if r != null and bool(r.get("is_running")) else "idle"
	var src := _state_source()
	if src:
		var s := String(src.call("visual_state"))
		match s:
			"hot": return "hot"
			"bubbling", "active": return "run"
	return "idle"

func _state_source() -> Object:
	var body := get_parent()
	if body == null:
		return null
	if body.has_method("visual_state"):
		return body
	for ch in body.get_children():
		if ch.has_method("visual_state"):
			return ch
	return null

func _apply(force := false) -> void:
	var s := current_state()
	if not _sets.has(s):
		s = "idle"
	if s == _state and not force:
		return
	_state = s
	_t = 0.0
	var arr: Array = _sets.get(s, [])
	if _spr and not arr.is_empty():
		_spr.texture = arr[0]

func _process(dt: float) -> void:
	if _spr == null:
		return
	_poll -= dt
	if _poll <= 0.0:
		_poll = 0.25
		_apply()
	var arr: Array = _sets.get(_state, [])
	if arr.size() > 1:
		_t += dt
		_spr.texture = arr[int(_t * FPS) % arr.size()]
