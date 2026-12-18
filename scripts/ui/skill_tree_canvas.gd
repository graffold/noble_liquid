# skill_tree_canvas.gd — draws ONE skill tree: root, branch headers,
# connector lines, and a clickable button per skill node, at the exact
# layout SkillTreeDatabase stores for it (pulled straight from the reference
# art, pixel-for-pixel). Reusable — call set_tree(key) to switch trees.
#
# Put this inside a ScrollContainer: trees run up to ~1200x1600px, bigger
# than most screens.
#
# No class_name here on purpose — this file is instantiated via preload()
# below rather than by type name, so it works even before the editor has
# re-scanned the filesystem for new global script classes.
extends Control

signal node_focused(id: String)   # hovered OR clicked — a detail panel can listen

const COL_LOCKED_BG      := Color(0.20, 0.19, 0.18)
const COL_LOCKED_BORDER  := Color(0.34, 0.32, 0.30)
const COL_LOCKED_TEXT    := Color(0.52, 0.50, 0.46)
const COL_AVAILABLE_RING := Color(1.0, 0.92, 0.55)
const COL_TEXT_ON_FILL   := Color(0.97, 0.95, 0.91)
const COL_ROOT_FILL      := Color(0.227, 0.157, 0.109)   # matches the art's --brown-900
const COL_TRUNK_LINE     := Color(0.60, 0.56, 0.48, 0.6)

var tree_key: String = ""
var subject_id: String = ""     # "" = player; an employee id = that employee's own JobX progress
var _nodes: Array = []
var _meta: Dictionary = {}
var _buttons: Dictionary = {}   # node id -> Button
var _node_by_id: Dictionary = {}


## Call before set_tree() — picks whose unlock progress this canvas reads
## and writes ("" for the player, an employee id for their Job tree).
func set_subject(id: String) -> void:
	subject_id = id


func set_tree(key: String) -> void:
	tree_key = key
	_nodes = SkillTreeDatabase.tree_nodes(key)
	_meta = SkillTreeDatabase.tree_layout(key)
	_node_by_id.clear()
	for n in _nodes:
		_node_by_id[n["id"]] = n
	custom_minimum_size = Vector2(float(_meta.get("canvas_w", 1200)), float(_meta.get("canvas_h", 600)))
	size = custom_minimum_size
	_rebuild_buttons()
	queue_redraw()


## Re-applies locked/available/unlocked styling to every node without
## rebuilding the buttons — call after SkillTreeProgress changes.
func refresh_states() -> void:
	for id in _buttons:
		_style_button(_buttons[id], _node_by_id.get(id, {}))
	queue_redraw()


func _rebuild_buttons() -> void:
	for c in _buttons.values():
		c.queue_free()
	_buttons.clear()
	for n in _nodes:
		var b := Button.new()
		b.position = Vector2(float(n["x"]), float(n["y"]))
		b.size = Vector2(float(n["w"]), float(n["h"]))
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.tooltip_text = String(n.get("effect_text", ""))
		if n["shape"] == "circle":
			b.text = str(n["tier"])
			b.add_theme_font_size_override("font_size", 20)
			b.clip_text = true
		else:
			b.text = String(n.get("name", n.get("effect_text", "")))
			b.add_theme_font_size_override("font_size", 11)
			b.clip_text = true
			b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.pressed.connect(_on_node_pressed.bind(n["id"]))
		b.mouse_entered.connect(_on_node_hover.bind(n["id"]))
		add_child(b)
		_buttons[n["id"]] = b
		_style_button(b, n)


func _style_button(b: Button, n: Dictionary) -> void:
	if n.is_empty():
		return
	var id: String = n["id"]
	var unlocked: bool = SkillTreeProgress.is_unlocked(id, subject_id)
	var available: bool = (not unlocked) and SkillTreeProgress.can_unlock(id, subject_id)
	var base_color := Color(String(n.get("color", "#7A6350")))
	var radius: int = int(float(n["w"])) / 2 if n["shape"] == "circle" else 12

	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(4)
	var font_color := COL_TEXT_ON_FILL
	if unlocked:
		sb.bg_color = base_color
		sb.border_color = Color.WHITE
		sb.set_border_width_all(2)
	elif available:
		sb.bg_color = base_color.darkened(0.15)
		sb.border_color = COL_AVAILABLE_RING
		sb.set_border_width_all(3)
	else:
		sb.bg_color = COL_LOCKED_BG
		sb.border_color = COL_LOCKED_BORDER
		sb.set_border_width_all(1)
		font_color = COL_LOCKED_TEXT

	for state in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_color_override("font_color", font_color)
	b.add_theme_color_override("font_color_hover", font_color)
	b.add_theme_color_override("font_color_pressed", font_color)


func _on_node_pressed(id: String) -> void:
	node_focused.emit(id)
	if SkillTreeProgress.try_unlock(id, subject_id):
		refresh_states()


func _on_node_hover(id: String) -> void:
	node_focused.emit(id)


func _draw() -> void:
	var root: Dictionary = _meta.get("root", {})
	var root_center := Vector2.ZERO
	var have_root := not root.is_empty()
	if have_root:
		root_center = Vector2(float(root["x"]) + float(root["w"]) / 2.0, float(root["y"]) + float(root["h"]) / 2.0)

	# connector lines first, so nodes/labels draw on top
	for n in _nodes:
		var to_c := Vector2(float(n["x"]) + float(n["w"]) / 2.0, float(n["y"]) + float(n["h"]) / 2.0)
		var prereqs: Array = n.get("prereq_ids", [])
		var line_color := Color(String(n.get("color", "#7A6350")))
		if prereqs.is_empty():
			var from_c = _trunk_anchor(n)
			if from_c != null:
				draw_line(from_c, to_c, COL_TRUNK_LINE, 2.0, true)
		else:
			for pid in prereqs:
				var pn: Dictionary = _node_by_id.get(pid, {})
				if pn.is_empty():
					continue
				var from_c2 := Vector2(float(pn["x"]) + float(pn["w"]) / 2.0, float(pn["y"]) + float(pn["h"]) / 2.0)
				draw_line(from_c2, to_c, line_color, 3.0, true)

	# root
	if have_root:
		draw_circle(root_center, float(root["w"]) / 2.0, COL_ROOT_FILL)
		_draw_centered_text(root_center, String(root.get("text", "")), 14)

	# branch headers
	for br in _meta.get("branches", []):
		var bpos := Vector2(float(br["x"]), float(br["y"]))
		var bsize := Vector2(float(br["w"]), float(br["h"]))
		draw_rect(Rect2(bpos, bsize), Color(String(br.get("color", "#7A6350"))), true)
		_draw_centered_text(bpos + bsize / 2.0, String(br.get("name", "")), 10)


## Nearest branch header center to a node with no prereqs (its "trunk" line
## origin), falling back to the tree root when there are no branch headers
## (e.g. TaproomEvents' diamond layout).
func _trunk_anchor(n: Dictionary):
	var nc := Vector2(float(n["x"]) + float(n["w"]) / 2.0, float(n["y"]) + float(n["h"]) / 2.0)
	var best = null
	var best_d := INF
	for br in _meta.get("branches", []):
		var bc := Vector2(float(br["x"]) + float(br["w"]) / 2.0, float(br["y"]) + float(br["h"]) / 2.0)
		var d: float = bc.distance_to(nc)
		if d < best_d:
			best_d = d
			best = bc
	if best != null:
		return best
	var root: Dictionary = _meta.get("root", {})
	if not root.is_empty():
		return Vector2(float(root["x"]) + float(root["w"]) / 2.0, float(root["y"]) + float(root["h"]) / 2.0)
	return null


func _draw_centered_text(center: Vector2, text: String, font_size: int) -> void:
	var font := ThemeDB.fallback_font
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	var pos := center - text_size / 2.0
	pos.y += text_size.y * 0.75
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, COL_TEXT_ON_FILL)
