extends Control
## Chalk drawings for the short brew: scale, mash tun, and kettle.

const CHALK := Color("FBF5F0")
const GOLD := Color("F2CF7E")
const PEACH := Color("F5B5A8")
const SKY := Color("A9D0E0")

var kind := "scale":
	set(value):
		kind = value
		queue_redraw()

var amount := 0.0:
	set(value):
		amount = value
		queue_redraw()

var heat := 0.5:
	set(value):
		heat = value
		queue_redraw()

var boiling := false:
	set(value):
		boiling = value
		queue_redraw()

var hopped := false:
	set(value):
		hopped = value
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var s := size
	if s.x < 8.0 or s.y < 8.0:
		return
	match kind:
		"mash":
			_draw_mash(s)
		"kettle":
			_draw_kettle(s)
		_:
			_draw_scale(s)


func _draw_scale(s: Vector2) -> void:
	var cx := s.x * 0.5
	var line := maxf(3.0, s.x * 0.012)
	var dial := Vector2(cx, s.y * 0.30)
	draw_arc(dial, s.x * 0.16, PI, TAU, 28, CHALK, line, true)
	var needle := lerpf(PI, TAU, clampf(amount, 0.0, 1.0))
	draw_line(dial, dial + Vector2(cos(needle), sin(needle)) * s.x * 0.13, PEACH, line, true)
	draw_arc(dial, s.x * 0.19, lerpf(PI, TAU, 0.62), lerpf(PI, TAU, 0.82), 12, SKY, line + 2.0, true)
	var pan_y := s.y * 0.62
	var bowl := s.x * 0.22
	draw_arc(Vector2(cx, pan_y), bowl, 0.0, PI, 24, CHALK, line, true)
	draw_line(Vector2(cx - bowl, pan_y), Vector2(cx + bowl, pan_y), CHALK, line, true)
	var grain_h := s.y * 0.12 * clampf(amount, 0.0, 1.0)
	if grain_h > 1.0:
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx - bowl + 8.0, pan_y),
			Vector2(cx + bowl - 8.0, pan_y),
			Vector2(cx + bowl * 0.45, pan_y + grain_h),
			Vector2(cx - bowl * 0.45, pan_y + grain_h),
		]), GOLD)
	var base := s.y * 0.86
	draw_rect(Rect2(cx - s.x * 0.03, pan_y + bowl * 0.15, s.x * 0.06, base - pan_y - bowl * 0.15), CHALK)
	draw_rect(Rect2(cx - s.x * 0.26, base, s.x * 0.52, s.y * 0.045), CHALK)


func _draw_mash(s: Vector2) -> void:
	var line := maxf(3.0, s.x * 0.012)
	var left := s.x * 0.22
	var right := s.x * 0.78
	var top := s.y * 0.28
	var bot := s.y * 0.82
	draw_polyline(PackedVector2Array([
		Vector2(left, top), Vector2(left + s.x * 0.04, bot),
		Vector2(right - s.x * 0.04, bot), Vector2(right, top),
	]), CHALK, line, true)
	var fill_top := lerpf(bot - 8.0, top + s.y * 0.12, 0.72)
	draw_colored_polygon(PackedVector2Array([
		Vector2(left + s.x * 0.05, fill_top),
		Vector2(right - s.x * 0.05, fill_top),
		Vector2(right - s.x * 0.06, bot - 4.0),
		Vector2(left + s.x * 0.06, bot - 4.0),
	]), Color(GOLD, 0.85))
	var tx := s.x * 0.5
	draw_line(Vector2(tx, s.y * 0.12), Vector2(tx, fill_top + 8.0), CHALK, line, true)
	draw_circle(Vector2(tx, fill_top + 16.0), s.x * 0.035, PEACH)
	var merc := lerpf(fill_top, s.y * 0.16, clampf(heat, 0.0, 1.0))
	draw_line(Vector2(tx, fill_top + 8.0), Vector2(tx, merc), PEACH, line, true)
	var band_y1 := lerpf(fill_top, s.y * 0.16, 0.46)
	var band_y2 := lerpf(fill_top, s.y * 0.16, 0.70)
	draw_line(Vector2(tx + 16.0, band_y1), Vector2(tx + 16.0, band_y2), SKY, line + 4.0, true)


func _draw_kettle(s: Vector2) -> void:
	var line := maxf(3.0, s.x * 0.012)
	var left := s.x * 0.24
	var right := s.x * 0.76
	var top := s.y * 0.34
	var bot := s.y * 0.84
	draw_polyline(PackedVector2Array([
		Vector2(left, top), Vector2(left + s.x * 0.03, bot),
		Vector2(right - s.x * 0.03, bot), Vector2(right, top),
	]), CHALK, line, true)
	draw_line(Vector2(left - s.x * 0.04, top), Vector2(right + s.x * 0.04, top), CHALK, line, true)
	var wort_top := top + s.y * 0.16
	draw_colored_polygon(PackedVector2Array([
		Vector2(left + s.x * 0.05, wort_top),
		Vector2(right - s.x * 0.05, wort_top),
		Vector2(right - s.x * 0.05, bot - 4.0),
		Vector2(left + s.x * 0.05, bot - 4.0),
	]), GOLD)
	if boiling:
		for i in 5:
			var bx := lerpf(left + 16.0, right - 16.0, float(i) / 4.0)
			var by := wort_top - 8.0 - float((i * 7) % 18)
			draw_arc(Vector2(bx, by), 5.0 + float(i), 0.0, TAU, 10, CHALK, 1.5, true)
	if hopped:
		draw_circle(Vector2(s.x * 0.5, wort_top + 18.0), 8.0, Color("7FA36A"))
		draw_circle(Vector2(s.x * 0.42, wort_top + 28.0), 6.0, Color("7FA36A"))
