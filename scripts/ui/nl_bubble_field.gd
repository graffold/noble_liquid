class_name NLBubbleField
extends Control
## Faint chalk bubbles drifting up behind menus and mini games (Noble Liquid look).
## Fills its parent, never takes the mouse, keeps moving while the game is paused.

@export var bubble_color: Color = Color("A9D0E0")
@export var count: int = 22
@export var alpha: float = 0.45

var _b: Array = []   # each bubble: [x, y, radius, speed, sway phase]
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	for i in count:
		_b.append(_spawn(true))


func _area() -> Vector2:
	return size if size.x > 1.0 else get_viewport_rect().size


func _spawn(anywhere: bool) -> Array:
	var s := _area()
	var y: float = _rng.randf_range(0.0, s.y) if anywhere else s.y + 20.0
	return [_rng.randf_range(0.0, s.x), y, _rng.randf_range(3.0, 11.0),
		_rng.randf_range(18.0, 45.0), _rng.randf_range(0.0, TAU)]


func _process(delta: float) -> void:
	for b in _b:
		b[1] -= b[3] * delta
		b[4] += delta
		if b[1] < -20.0:
			var nb := _spawn(false)
			for k in 5:
				b[k] = nb[k]
	queue_redraw()


func _draw() -> void:
	var h := maxf(_area().y, 1.0)
	for b in _b:
		var fade := clampf(float(b[1]) / h, 0.0, 1.0)   # fade out near the top
		var c := bubble_color
		c.a = alpha * (0.25 + 0.75 * fade)
		var x: float = float(b[0]) + sin(float(b[4]) * 1.3) * 6.0
		draw_arc(Vector2(x, float(b[1])), float(b[2]), 0.0, TAU, 20, c, 2.0, true)
