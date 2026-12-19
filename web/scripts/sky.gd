extends Control
## Chalkboard frame and the slow bubbles behind the pint.

const WOOD := Color("8B5A3C")
const SKY := Color("A9D0E0")

var _bubbles: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	for _i in 14:
		_bubbles.append({
			"x": randf(),
			"y": randf(),
			"r": randf_range(2.5, 7.0),
			"s": randf_range(0.03, 0.09),
		})


func _process(delta: float) -> void:
	for bubble in _bubbles:
		bubble.y = float(bubble.y) - float(bubble.s) * delta
		if float(bubble.y) < -0.04:
			bubble.y = 1.04
			bubble.x = randf()
	queue_redraw()


func _draw() -> void:
	var s := size
	var border := clampf(minf(s.x, s.y) * 0.018, 10.0, 18.0)
	draw_rect(Rect2(0, 0, s.x, border), WOOD)
	draw_rect(Rect2(0, s.y - border, s.x, border), WOOD)
	draw_rect(Rect2(0, 0, border, s.y), WOOD)
	draw_rect(Rect2(s.x - border, 0, border, s.y), WOOD)
	for bubble in _bubbles:
		var p := Vector2(float(bubble.x) * s.x, float(bubble.y) * s.y)
		draw_arc(p, float(bubble.r), 0.0, TAU, 12, Color(SKY, 0.35), 1.5, true)
