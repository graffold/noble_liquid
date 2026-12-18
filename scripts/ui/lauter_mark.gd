extends Control
## Lauter's app symbol: a pint whose foam head is a speech bubble, typing "...".
## (12-17) From the "Noble Liquid Style Options" canvas, symbol idea 1.
## Drawn in code so it stays sharp at any size and the dots can bob.
## Size it with custom_minimum_size (square works best).

const BEER  := Color("E9AE48")
const FOAM  := Color("FFFDF7")
const LINE  := Color("2F3A24")   # Hop Garden text green-black
const DOTS  := Color("2F3A24")

@export var animate: bool = true
@export var line_color: Color = LINE

var _t: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(animate)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	# Design units are 100 x 100, centred in the control.
	var side: float = minf(size.x, size.y)
	if side <= 1.0:
		return
	var s: float = side / 100.0
	var o := Vector2((size.x - side) * 0.5, (size.y - side) * 0.5)
	var P := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * s

	# The pint.
	var pint := PackedVector2Array([P.call(31, 46), P.call(69, 46), P.call(65, 93), P.call(35, 93)])
	draw_colored_polygon(pint, BEER)
	# Bubbles rising through the beer.
	for i in 3:
		var ph: float = fmod(_t * 0.45 + i * 0.33, 1.0)
		var bx: float = [43.0, 56.0, 48.0][i]
		var by: float = lerpf(88.0, 54.0, ph)
		var a: float = sin(ph * PI)
		draw_arc(P.call(bx, by), (1.8 + i * 0.4) * s, 0.0, TAU, 14, Color(FOAM, a), 1.6 * s, true)
	var closed := pint.duplicate()
	closed.append(pint[0])
	draw_polyline(closed, line_color, 4.0 * s, true)

	# The foam head is a speech bubble (rounded rectangle plus a tail).
	var sb := StyleBoxFlat.new()
	sb.bg_color = FOAM
	sb.set_corner_radius_all(int(19.0 * s))
	sb.border_color = line_color
	sb.set_border_width_all(maxi(1, int(round(2.0 * s))))
	sb.anti_aliasing = true
	draw_style_box(sb, Rect2(P.call(14, 6), Vector2(72, 40) * s))
	var tail := PackedVector2Array([P.call(44, 44), P.call(24, 60), P.call(31, 44)])
	draw_colored_polygon(tail, FOAM)
	draw_polyline(PackedVector2Array([P.call(44, 46), P.call(24, 60), P.call(31, 46)]), line_color, 2.0 * s, true)

	# Typing dots.
	for i in 3:
		var bob: float = 0.0
		if animate:
			var ph: float = fmod(_t / 1.4 - i * 0.13, 1.0)
			if ph < 0.6:
				bob = -5.0 * sin(ph / 0.6 * PI)
		draw_circle(P.call(36.0 + i * 14.0, 27.0 + bob), 4.6 * s, DOTS)
