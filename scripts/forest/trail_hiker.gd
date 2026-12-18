# trail_hiker.gd — a little hiker walking a trail's path (cosmetic only).
# Busier trails (TrailState.hikers_today) get more of them.
extends Node2D

var path: Array = []
var speed: float = 40.0
var color: Color = Color(0.3, 0.5, 0.8)
var _seg: int = 0
var _t: float = 0.0
var _dir: int = 1

func _ready() -> void:
	if path.size() >= 2:
		position = path[_seg].lerp(path[_seg + 1], _t)

func _process(delta: float) -> void:
	if path.size() < 2:
		return
	var a: Vector2 = path[_seg]
	var b: Vector2 = path[_seg + 1]
	var len := maxf(a.distance_to(b), 1.0)
	_t += _dir * speed * delta / len
	if _t > 1.0:
		_t = 0.0
		_seg += 1
		if _seg >= path.size() - 1:
			_seg = path.size() - 2
			_t = 1.0
			_dir = -1   # turn around at the end of the trail
	elif _t < 0.0:
		_t = 1.0
		_seg -= 1
		if _seg < 0:
			_seg = 0
			_t = 0.0
			_dir = 1
	position = path[_seg].lerp(path[_seg + 1], _t)

func _draw() -> void:
	draw_circle(Vector2(0, -20), 5.0, Color(0.95, 0.8, 0.65))   # head
	draw_rect(Rect2(-5, -15, 10, 14), color)                     # jacket
	draw_rect(Rect2(-7, -14, 4, 10), color.darkened(0.4))        # pack
	draw_rect(Rect2(-4, -1, 3, 8), Color(0.25, 0.22, 0.2))
	draw_rect(Rect2(1, -1, 3, 8), Color(0.25, 0.22, 0.2))
