class_name NLPourGlass
extends Control
const NLS = preload("res://scripts/ui/nl_style.gd")
## The start page's looping pour (Noble Liquid look): a tap fills a pint, the
## foam head builds, bubbles fizz, then it fades and pours again.

const CYCLE := 6.0
const TOP := 170.0
const BOT := 376.0
const GL := 22.0     # glass top-left x
const GR := 182.0    # glass top-right x
const INSET := 10.0  # how much narrower the glass is at the bottom

var _t: float = 0.0
var _bubbles: Array = []   # [x fraction, phase, radius]
var _round: StyleBoxFlat = null


func _ready() -> void:
	custom_minimum_size = Vector2(230, 380)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 9:
		_bubbles.append([randf(), randf(), randf_range(2.5, 5.0)])
	_round = StyleBoxFlat.new()
	_round.set_corner_radius_all(10)
	_round.anti_aliasing = true


func _process(delta: float) -> void:
	_t = fmod(_t + delta, CYCLE)
	queue_redraw()


func _left_x(y: float) -> float:
	return lerpf(GL + INSET, GL, (BOT - y) / (BOT - TOP))


func _right_x(y: float) -> float:
	return lerpf(GR - INSET, GR, (BOT - y) / (BOT - TOP))


func _draw() -> void:
	var p := _t / CYCLE
	var chalk := NLS.CHALK

	# Tap: handle, faucet bar, spout
	_round.bg_color = NLS.PEACH
	draw_style_box(_round, Rect2(34.0, 0.0, 18.0, 74.0))
	_round.bg_color = chalk
	draw_style_box(_round, Rect2(16.0, 66.0, 110.0, 24.0))
	draw_rect(Rect2(88.0, 84.0, 18.0, 26.0), chalk)

	# How full / how visible this moment of the loop is
	var fill := 0.0
	if p >= 0.60:
		fill = 0.72
	elif p > 0.10:
		fill = 0.72 * (p - 0.10) / 0.50
	var alpha := 1.0
	if p > 0.88:
		alpha = clampf(1.0 - (p - 0.88) / 0.08, 0.0, 1.0)
	var yf := BOT - (BOT - TOP) * fill

	# Stream from the spout
	if p > 0.08 and p < 0.62:
		var sa := clampf(minf((p - 0.08) / 0.04, (0.62 - p) / 0.04), 0.0, 1.0)
		draw_line(Vector2(97.0, 110.0), Vector2(97.0, yf), Color(NLS.GOLD, sa), 10.0)

	if fill > 0.0 and alpha > 0.0:
		# Beer
		draw_colored_polygon(PackedVector2Array([
			Vector2(_left_x(yf), yf), Vector2(_right_x(yf), yf),
			Vector2(GR - INSET, BOT), Vector2(GL + INSET, BOT)]), Color(NLS.GOLD, alpha))
		# Bubbles rising through it
		for b in _bubbles:
			var rise := fmod(_t * 0.35 + float(b[1]), 1.0)
			var bx := lerpf(GL + INSET + 10.0, GR - INSET - 10.0, float(b[0]))
			var by := BOT - 6.0 - rise * maxf(BOT - yf - 12.0, 0.0)
			draw_arc(Vector2(bx, by), float(b[2]), 0.0, TAU, 14, Color(chalk, alpha * (1.0 - rise)), 2.0, true)
		# Foam head with a bumpy top
		var fh := 24.0 * minf(1.0, fill / 0.72)
		var y2 := yf - fh
		draw_colored_polygon(PackedVector2Array([
			Vector2(_left_x(y2), y2), Vector2(_right_x(y2), y2),
			Vector2(_right_x(yf), yf), Vector2(_left_x(yf), yf)]), Color(chalk, alpha))
		if fill > 0.5:
			var x := _left_x(y2) + 16.0
			while x < _right_x(y2) - 12.0:
				draw_circle(Vector2(x, y2 + 2.0), 12.0, Color(chalk, alpha))
				x += 26.0

	# Glass and mug handle
	draw_polyline(PackedVector2Array([
		Vector2(GL, TOP), Vector2(GL + INSET, BOT),
		Vector2(GR - INSET, BOT), Vector2(GR, TOP)]), chalk, 5.0, true)
	draw_arc(Vector2(GR - 2.0, TOP + 80.0), 36.0, -PI * 0.5, PI * 0.5, 24, chalk, 5.0, true)
