extends Control
## The pint. `fill` runs from 0 (empty) to 1 (a full glass with a foam head).

const CHALK := Color("FBF5F0")
const GOLD := Color("F2CF7E")
const PEACH := Color("F5B5A8")

var fill := 0.0:
	set(value):
		fill = value
		queue_redraw()

var _fizz: Array = []
var _round := StyleBoxFlat.new()


func _ready() -> void:
	_round.anti_aliasing = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for _i in 8:
		_fizz.append([randf(), randf(), randf_range(2.0, 4.5)])


func _draw() -> void:
	var g := size
	if g.x < 4.0:
		return
	var sx := g.x / 230.0
	var sy := g.y / 380.0
	var top := 150.0 * sy
	var bot := 360.0 * sy
	var gl := 28.0 * sx
	var gr := 196.0 * sx
	var inset := 12.0 * sx
	var yf := lerpf(bot, top + 28.0 * sy, fill)

	_round.set_corner_radius_all(int(maxf(6.0, 8.0 * sx)))
	_round.bg_color = PEACH
	draw_style_box(_round, Rect2(46.0 * sx, 8.0 * sy, 16.0 * sx, 70.0 * sy))
	_round.bg_color = CHALK
	draw_style_box(_round, Rect2(22.0 * sx, 70.0 * sy, 120.0 * sx, 22.0 * sy))
	draw_rect(Rect2(108.0 * sx, 88.0 * sy, 16.0 * sx, 22.0 * sy), CHALK)

	if fill > 0.02 and fill < 0.98:
		draw_line(Vector2(116.0 * sx, 110.0 * sy), Vector2(116.0 * sx, yf), Color(GOLD, 0.95), maxf(6.0, 8.0 * sx))

	if fill > 0.0:
		draw_colored_polygon(PackedVector2Array([
			Vector2(_left(yf, top, bot, gl, inset), yf),
			Vector2(_right(yf, top, bot, gr, inset), yf),
			Vector2(gr - inset, bot),
			Vector2(gl + inset, bot),
		]), GOLD)
		for bit in _fizz:
			var rise := fmod(fill * 1.4 + float(bit[1]), 1.0)
			var bx := lerpf(gl + inset + 8.0, gr - inset - 8.0, float(bit[0]))
			var by := bot - 8.0 - rise * maxf(bot - yf - 10.0, 0.0)
			draw_arc(Vector2(bx, by), float(bit[2]) * sx, 0.0, TAU, 12, Color(CHALK, 1.0 - rise), 1.6, true)
		var foam := 22.0 * sy * minf(1.0, fill / 0.85)
		var y2 := yf - foam
		draw_colored_polygon(PackedVector2Array([
			Vector2(_left(y2, top, bot, gl, inset), y2),
			Vector2(_right(y2, top, bot, gr, inset), y2),
			Vector2(_right(yf, top, bot, gr, inset), yf),
			Vector2(_left(yf, top, bot, gl, inset), yf),
		]), CHALK)
		if fill > 0.45:
			var x := _left(y2, top, bot, gl, inset) + 14.0 * sx
			while x < _right(y2, top, bot, gr, inset) - 10.0 * sx:
				draw_circle(Vector2(x, y2 + 2.0), 10.0 * sx, CHALK)
				x += 22.0 * sx

	var line := maxf(4.0, 5.0 * sx)
	draw_polyline(PackedVector2Array([
		Vector2(gl, top), Vector2(gl + inset, bot),
		Vector2(gr - inset, bot), Vector2(gr, top),
	]), CHALK, line, true)
	draw_arc(Vector2(gr + 6.0 * sx, top + 70.0 * sy), 34.0 * sx, -PI * 0.55, PI * 0.55, 20, CHALK, line, true)


func _left(y: float, top: float, bot: float, gl: float, inset: float) -> float:
	return lerpf(gl + inset, gl, (bot - y) / (bot - top))


func _right(y: float, top: float, bot: float, gr: float, inset: float) -> float:
	return lerpf(gr - inset, gr, (bot - y) / (bot - top))
