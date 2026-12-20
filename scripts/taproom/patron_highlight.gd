extends Node2D
## Pulsing floor ring + overhead arrow on the focused taproom patron.
## Non-matching customers dim while a focus is active.

const PatronFocus := preload("res://scripts/taproom/patron_focus.gd")

var focused: Node = null
var _t: float = 0.0
var _dimmed: Array = []

func _ready() -> void:
	z_as_relative = false
	z_index = 80
	top_level = true

func set_focused(customer: Node) -> void:
	if focused == customer:
		_follow()
		return
	_restore_dims()
	focused = customer if customer != null and is_instance_valid(customer) else null
	_apply_dims()
	_follow()
	queue_redraw()

func clear() -> void:
	set_focused(null)

func _process(delta: float) -> void:
	_t += delta
	if focused != null and not is_instance_valid(focused):
		clear()
		return
	_follow()
	queue_redraw()

func _follow() -> void:
	if focused is Node2D:
		global_position = (focused as Node2D).global_position
		visible = true
	else:
		visible = false

func _apply_dims() -> void:
	_dimmed.clear()
	if focused == null or not is_inside_tree():
		return
	for n in get_tree().get_nodes_in_group("customers"):
		if n == focused or not (n is CanvasItem):
			continue
		var ci := n as CanvasItem
		_dimmed.append({"node": ci, "mod": ci.modulate})
		ci.modulate = Color(ci.modulate.r, ci.modulate.g, ci.modulate.b, PatronFocus.DIM_ALPHA)

func _restore_dims() -> void:
	for d in _dimmed:
		var n = d.get("node")
		if n != null and is_instance_valid(n):
			(n as CanvasItem).modulate = d.get("mod", Color.WHITE)
	_dimmed.clear()

func _exit_tree() -> void:
	_restore_dims()

func _draw() -> void:
	if focused == null or not is_instance_valid(focused):
		return
	var pulse: float = 0.55 + 0.45 * sin(_t * 6.0)
	var radius: float = 16.0 + 4.0 * pulse
	var ring := Color(1.0, 0.86, 0.32, 0.35 + 0.45 * pulse)
	draw_arc(Vector2(0, 10), radius, 0.0, TAU, 28, ring, 2.4, true)
	draw_arc(Vector2(0, 10), radius + 5.0, 0.0, TAU, 28, Color(1.0, 0.92, 0.55, 0.18 * pulse), 1.4, true)
	# Overhead arrow / glow
	var tip := Vector2(0, -62)
	var glow := Color(1.0, 0.9, 0.4, 0.35 + 0.4 * pulse)
	draw_circle(Vector2(0, -70), 7.0 + 2.0 * pulse, glow)
	var arrow := PackedVector2Array([
		tip + Vector2(-7, -10),
		tip + Vector2(7, -10),
		tip + Vector2(0, 2),
	])
	draw_colored_polygon(arrow, Color(1.0, 0.88, 0.28, 0.95))
