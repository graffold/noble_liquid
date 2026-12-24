# taproom_service_sign.gd — A flippable sign on the wall next to the bar.
#
# Click it to toggle how the taproom serves guests:
#   TABLE SERVICE  → parties sit and wait; you (the "waiter") visit each table.
#   ORDER AT BAR   → a party's spokesperson comes UP to the bar to order.
# Flip to TABLE SERVICE when it's slow (nicer, you have time to walk); flip to
# ORDER AT BAR when it's packed (everyone comes to you — faster to serve a crowd).
#
# The state lives on GameManager.taproom_order_at_bar. Created in code by
# main_scene when the taproom opens (frees on close). We hit-test the click in
# _input (world-space rect) rather than an Area2D, so overlapping bar interaction
# areas can't steal it — the same pattern the customers + vessels use.
extends Node2D
class_name TaproomServiceSign

const W: float = 158.0
const H: float = 52.0

func _ready() -> void:
	add_to_group("pad_y_target")   # pad Y flips it (the mouse clicks)
	z_index = 70
	queue_redraw()

func _draw() -> void:
	var at_bar := _order_at_bar()
	# Wooden plaque with a rope-ish border.
	draw_rect(Rect2(-W * 0.5, -H * 0.5, W, H), Color(0.28, 0.17, 0.09), true)
	draw_rect(Rect2(-W * 0.5, -H * 0.5, W, H), Color(0.86, 0.70, 0.42), false, 2.0)

	var f := ThemeDB.fallback_font
	var title: String = "ORDER AT BAR" if at_bar else "TABLE SERVICE"
	var tcol: Color = Color(0.97, 0.82, 0.42) if at_bar else Color(0.55, 0.92, 0.66)
	draw_string(f, Vector2(-W * 0.5 + 6, -6), title,
		HORIZONTAL_ALIGNMENT_CENTER, W - 12, 16, tcol)
	draw_string(f, Vector2(-W * 0.5 + 6, 16), "click to flip",
		HORIZONTAL_ALIGNMENT_CENTER, W - 12, 11, Color(0.80, 0.78, 0.70))

func _input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if get_viewport().is_input_handled():
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("is_open") and (ms.is_open() or ms.pointer_over_ui()):
		return   # a menu is up — don't flip through it
	# Local space: the sign hangs in the turned taproom (TaproomView).
	if not Rect2(-W * 0.5, -H * 0.5, W, H).has_point(get_local_mouse_position()):
		return
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("toggle_taproom_service"):
		gm.toggle_taproom_service()
	queue_redraw()
	get_viewport().set_input_as_handled()

func _order_at_bar() -> bool:
	var gm = get_node_or_null("/root/GameManager")
	return gm != null and gm.get("taproom_order_at_bar") == true

## Pad Y (PadUI._use_y_target): flip the sign when standing near it.
func pad_y_range() -> float:
	return 110.0

func pad_y_use() -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("toggle_taproom_service"):
		gm.toggle_taproom_service()
	queue_redraw()
