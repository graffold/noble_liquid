# skill_tree_hub_view.gd — one "level" of the department map: a center hub
# with a handful of colored nodes radiating around it, styled after the
# reference "residents map" the layout was modeled on. Click a spoke and the
# owning screen decides whether that drills deeper or opens an actual tree.
#
# Reusable for every level of both nav trees (see skill_tree_nav_data.gd) —
# call show_level() again with new keys to redraw as a different level.
#
# No class_name — instantiated via preload() by path, same reason as the
# other new UI scripts here (see skill_tree_canvas.gd's header).
extends Control

signal spoke_activated(key: String)

const NavData := preload("res://scripts/data/skill_tree_nav_data.gd")

const RADIUS := 250.0
const NODE_SIZE := Vector2(168, 60)
const CENTER_RADIUS := 46.0
const FALLBACK_COLOR := Color(0.55, 0.50, 0.45)
const COL_LINE := Color(1.0, 1.0, 1.0, 0.18)
const COL_TEXT := Color(0.97, 0.95, 0.91)

var _center_label: String = ""
var _last_keys: Array = []
var _last_base_color = null
var _spoke_centers: Array = []   # Vector2, parallel to _last_keys — for the connector lines


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(func(): show_level(_center_label, _last_keys, _last_base_color))


## `base_color`: null to color each spoke by its own department (used at the
## root level, where every key IS a department name); pass a Color to tint
## every spoke the same hue instead (used once you're inside a department).
func show_level(center_label: String, keys: Array, base_color = null) -> void:
	_center_label = center_label
	_last_keys = keys
	_last_base_color = base_color

	for c in get_children():
		c.queue_free()
	_spoke_centers.clear()

	var center := size / 2.0
	var n := keys.size()
	for i in range(n):
		var key: String = String(keys[i])
		var col: Color = base_color if base_color != null else NavData.DEPARTMENT_COLORS.get(key, FALLBACK_COLOR)
		col = col.lightened(clampf(i * 0.035, 0.0, 0.22))

		var angle: float = (TAU / max(n, 1)) * i - PI / 2.0
		var node_center: Vector2 = center + Vector2(cos(angle), sin(angle)) * RADIUS
		_spoke_centers.append(node_center)

		var b := Button.new()
		b.text = key
		b.position = node_center - NODE_SIZE / 2.0
		b.size = NODE_SIZE
		b.focus_mode = Control.FOCUS_NONE
		b.clip_text = true
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_size_override("font_size", 14)
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_corner_radius_all(14)
		sb.set_content_margin_all(6)
		sb.border_color = col.lightened(0.35)
		sb.set_border_width_all(2)
		for state in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(state, sb)
		b.add_theme_color_override("font_color", COL_TEXT)
		b.add_theme_color_override("font_color_hover", COL_TEXT)
		b.pressed.connect(_on_spoke_pressed.bind(key))
		add_child(b)

	queue_redraw()


func _on_spoke_pressed(key: String) -> void:
	spoke_activated.emit(key)


func _draw() -> void:
	var center := size / 2.0
	for p in _spoke_centers:
		draw_line(center, p, COL_LINE, 2.0, true)
	draw_circle(center, CENTER_RADIUS, Color(0.16, 0.14, 0.12))
	draw_arc(center, CENTER_RADIUS, 0, TAU, 48, Color(0.95, 0.75, 0.30, 0.7), 2.0, true)
	_draw_centered_text(center, _center_label, 13)


func _draw_centered_text(center: Vector2, text: String, font_size: int) -> void:
	var font := ThemeDB.fallback_font
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, CENTER_RADIUS * 1.8, font_size)
	var pos := center - text_size / 2.0
	pos.y += text_size.y * 0.75
	draw_multiline_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, CENTER_RADIUS * 1.8, font_size, -1, COL_TEXT)
