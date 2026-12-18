# barrel_bulldog.gd — Barrel Transfer Bulldog (end of line, bidirectional)
# Seals into a barrel's bung hole to FILL or EMPTY it. Like a keg coupler, but
# works both directions: fill an empty barrel for aging, or pull aged beer back
# out to a bright tank. One port (the line in/out).
extends ConnectablePart
class_name BarrelBulldog

## The barrel (BarrelPallet) + slot this bulldog is seated in, if any.
var attached_barrel: Node = null
var attached_barrel_index: int = -1

const BODY_W: float = 14.0
const BODY_H: float = 16.0

func _ready() -> void:
	part_key = "barrel_bulldog"
	super._ready()

func _raw_port_positions() -> Array:
	# Single line in/out at the top.
	return [Vector2(0, -(BODY_H / 2.0 + PORT_RADIUS))]

func _draw_part() -> void:
	var hw: float = BODY_W / 2.0
	var hh: float = BODY_H / 2.0

	# Bung shaft (tapered plug that seats into the barrel head)
	var shaft := Rect2(-hw * 0.55, 0.0, BODY_W * 0.55, hh + 4.0)
	draw_rect(shaft, PART_COLOR.darkened(0.15), true)
	draw_rect(shaft, PART_COLOR.darkened(0.35), false, 1.0)

	# Body (the fitting head where the line clamps on)
	var body := Rect2(-hw, -hh, BODY_W, BODY_H - 4.0)
	draw_rect(body, PART_COLOR, true)
	draw_rect(body, PART_COLOR.darkened(0.3), false, 1.5)

	# Two small arrows (↑↓) to signal it fills AND empties.
	var ac := Color(0.85, 0.80, 0.45)
	draw_line(Vector2(-3, -hh + 3), Vector2(-3, -hh + 9), ac, 1.2)   # up shaft
	draw_line(Vector2(-3, -hh + 3), Vector2(-5, -hh + 5), ac, 1.2)   # up head
	draw_line(Vector2(-3, -hh + 3), Vector2(-1, -hh + 5), ac, 1.2)
	draw_line(Vector2(3, -hh + 9), Vector2(3, -hh + 3), ac, 1.2)     # down shaft
	draw_line(Vector2(3, -hh + 9), Vector2(1, -hh + 7), ac, 1.2)     # down head
	draw_line(Vector2(3, -hh + 9), Vector2(5, -hh + 7), ac, 1.2)
