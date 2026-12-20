extends Control
## Retro iris wipe. `amount` 0 is open, 1 is fully closed.

var amount := 0.0:
	set(value):
		amount = clampf(value, 0.0, 1.0)
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _draw() -> void:
	if amount <= 0.001:
		return
	var s := size
	var center := s * 0.5
	var max_r := center.length() + 8.0
	var radius := max_r * (1.0 - amount)
	var ink := Color("2A1810")
	# Warm umber wipe with a brass rim, never a cold grey fade.
	draw_rect(Rect2(Vector2.ZERO, s), Color(ink, 0.18 + amount * 0.82), true)
	if radius > 2.0:
		draw_circle(center, radius, Color(0, 0, 0, 0))
		# Punch the open iris by redrawing nothing; cover outside with rings.
		var steps := 18
		for i in steps:
			var r := radius + float(i) * ((max_r - radius) / float(steps) + 1.0)
			draw_arc(center, r, 0.0, TAU, 48, Color(ink, minf(1.0, amount + 0.15)), 10.0, true)
		draw_arc(center, radius, 0.0, TAU, 48, Color("F2CF7E"), 3.0, true)
