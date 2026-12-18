class_name NLBubbleDivider
extends Control
## A row of chalk bubbles used as a divider line (Noble Liquid look).

@export var bubble_color: Color = Color("A9D0E0")

const SIZES := [4, 6, 9, 6, 4, 6, 9, 12, 9, 6, 4, 6, 4]
const GAP := 8.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(_width(), 16.0)


func _width() -> float:
	var w := 0.0
	for s in SIZES:
		w += float(s) + GAP
	return w - GAP


func _draw() -> void:
	var x := (size.x - _width()) * 0.5
	var cy := size.y * 0.5
	for i in SIZES.size():
		var r := float(SIZES[i]) * 0.5
		var c := Vector2(x + r, cy)
		if i % 2 == 0:
			draw_circle(c, r, bubble_color)
		else:
			draw_arc(c, r - 1.0, 0.0, TAU, 16, bubble_color, 2.0, true)
		x += float(SIZES[i]) + GAP
