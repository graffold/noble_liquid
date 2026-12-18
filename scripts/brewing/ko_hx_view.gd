# ko_hx_view.gd — two-stage plate heat exchanger diagram for the KO panel.
#
# Port layout (matches real brewery HX):
#   wort IN  top-left        wort OUT  bottom-right
#   coolant IN top-right     coolant OUT bottom-left  (per stage)
#   Stage 1 = cold water (→ HLT)   Stage 2 = glycol (→ glycol return)
#   Water and glycol run on separate lines and never mix.
#
# A temperature ribbon runs down the wort side and out to the outlet
# thermometer: each tweak shows as a new colour sliding toward the outlet
# (KnockoutSim's conveyor). No times are shown — the player watches it settle.
extends Control
class_name KoHxView

const RIBBON_CELLS := 40
const WATER := Color(0.22, 0.54, 0.87)
const WATER_WARM := Color(0.85, 0.35, 0.19)
const GLYCOL := Color(0.11, 0.62, 0.46)
const GLYCOL_WARM := Color(0.36, 0.79, 0.65)
const STEEL := Color(0.83, 0.82, 0.78)
const FRAME := Color(0.37, 0.37, 0.35)
const IDLE := Color(0.53, 0.53, 0.50, 0.35)

var _sim: KnockoutSim = null
var _target: float = 68.0
var _t: float = 0.0


func setup(sim: KnockoutSim, target_f: float) -> void:
	_sim = sim
	_target = target_f
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	if _sim == null:
		return
	var W: float = size.x
	var H: float = size.y
	var font: Font = ThemeDB.fallback_font
	var fs: int = 11
	var hx := Rect2(W * 0.34, 6.0, W * 0.30, H - 12.0)
	var mid_y: float = hx.position.y + hx.size.y * 0.5
	var moving: bool = _sim.pump > 0.0
	var water_on: bool = _sim.water_gpm() > 0.0
	var gly_on: bool = _sim.glycol_gpm() > 0.0

	# Port rows
	var y_wort_in: float = hx.position.y + 10.0
	var y_water_in: float = hx.position.y + 22.0
	var y_water_out: float = mid_y - 8.0
	var y_gly_in: float = mid_y + 12.0
	var y_gly_out: float = hx.end.y - 6.0
	var y_wort_out: float = hx.end.y - 18.0
	var x_out_gauge: float = minf(W - 70.0, hx.end.x + W * 0.10)

	# ── Coolant lines (separate, never mixed) ──
	_pipe(Vector2(W - 4.0, y_water_in), Vector2(hx.end.x, y_water_in), WATER, water_on)
	_pipe(Vector2(hx.position.x, y_water_out), Vector2(4.0, y_water_out),
		(WATER_WARM if moving else WATER) if water_on else IDLE, water_on)
	_pipe(Vector2(W - 4.0, y_gly_in), Vector2(hx.end.x, y_gly_in), GLYCOL, gly_on)
	_pipe(Vector2(hx.position.x, y_gly_out), Vector2(4.0, y_gly_out),
		(GLYCOL_WARM if moving else GLYCOL) if gly_on else IDLE, gly_on)

	# ── Wort in (top-left) / out (bottom-right) ──
	var beer := Color(0.77, 0.48, 0.17)
	_pipe(Vector2(4.0, y_wort_in), Vector2(hx.position.x, y_wort_in), beer, moving)
	_pipe(Vector2(x_out_gauge, y_wort_out), Vector2(W - 4.0, y_wort_out),
		KnockoutSim.temp_color(_sim.outlet_temp_f, _target) if moving else IDLE, moving)

	# ── HX body: frame plates + two stages ──
	draw_rect(Rect2(hx.position.x - 5.0, hx.position.y - 3.0, 5.0, hx.size.y + 6.0), FRAME)
	draw_rect(Rect2(hx.end.x, hx.position.y - 3.0, 5.0, hx.size.y + 6.0), FRAME)
	draw_rect(hx, STEEL)
	var px: float = hx.position.x + 14.0
	while px < hx.end.x - 2.0:
		draw_line(Vector2(px, hx.position.y), Vector2(px, hx.end.y), STEEL.darkened(0.15), 1.0)
		px += 7.0
	draw_rect(Rect2(hx.position.x, mid_y - 1.5, hx.size.x, 3.0), FRAME.darkened(0.3))
	_label(font, "1  WATER", Vector2(hx.get_center().x, (hx.position.y + mid_y) * 0.5), fs, Color(0.05, 0.27, 0.49), true)
	_label(font, "2  GLYCOL", Vector2(hx.get_center().x, (mid_y + hx.end.y) * 0.5), fs, Color(0.03, 0.31, 0.25), true)

	# ── Temperature ribbon: inlet (top-left) → down → across → outlet gauge ──
	var path := PackedVector2Array([
		Vector2(hx.position.x - 2.0, y_wort_in),
		Vector2(hx.position.x + 7.0, y_wort_in),
		Vector2(hx.position.x + 7.0, y_wort_out),
		Vector2(hx.end.x, y_wort_out),
		Vector2(x_out_gauge - 16.0, y_wort_out),
	])
	draw_polyline(path, Color(0.53, 0.53, 0.50, 0.45), 9.0)
	var temps: PackedFloat32Array = _sim.ribbon(RIBBON_CELLS)
	for i in range(RIBBON_CELLS):
		var a: Vector2 = _along(path, float(i) / RIBBON_CELLS)
		var b: Vector2 = _along(path, float(i + 1) / RIBBON_CELLS)
		draw_line(a, b, KnockoutSim.temp_color(temps[i], _target), 6.0)

	# ── Outlet thermometer (spinning ring while a change is on the way) ──
	var gc := Vector2(x_out_gauge, y_wort_out)
	draw_circle(gc, 14.0, Color(0.12, 0.11, 0.10))
	draw_arc(gc, 14.0, 0, TAU, 28, Color(0.8, 0.8, 0.75), 1.5)
	if _sim.change_incoming():
		var start: float = fmod(_t * 5.0, TAU)
		for k in range(6):
			var a0: float = start + k * TAU / 6.0
			draw_arc(gc, 18.0, a0, a0 + 0.55, 6, Color(0.94, 0.62, 0.15), 2.0)
	var ang: float = deg_to_rad(-120.0 + clampf((_sim.outlet_temp_f - 20.0) / 200.0, 0.0, 1.0) * 240.0)
	draw_line(gc, gc + Vector2(sin(ang), -cos(ang)) * 10.0, Color(0.95, 0.95, 0.9), 1.5)

	# ── Labels ──
	var lc := Color(0.78, 0.74, 0.66)
	_label(font, "Wort in 200°", Vector2(4.0, y_wort_in - 8.0), fs, lc, false)
	_label(font, "To HLT %d°" % roundi(_sim.water_out_temp_f), Vector2(4.0, y_water_out - 8.0), fs, lc, false)
	_label(font, "Glycol return %d°" % roundi(_sim.glycol_out_temp_f), Vector2(4.0, y_gly_out - 8.0), fs, lc, false)
	_label_right(font, "Water in %d°" % roundi(_sim.cold_water_temp_f), Vector2(W - 4.0, y_water_in - 8.0), fs, lc)
	_label_right(font, "Glycol in %d°" % roundi(KnockoutSim.GLYCOL_TEMP_F), Vector2(W - 4.0, y_gly_in - 8.0), fs, lc)
	var out_txt: String = ("Out %d°" % roundi(_sim.outlet_temp_f)) if moving or _sim.outlet_temp_f < 199.0 else "Out --"
	_label_right(font, out_txt, Vector2(W - 4.0, y_wort_out - 10.0), fs + 1,
		KnockoutSim.temp_color(_sim.outlet_temp_f, _target))


func _pipe(a: Vector2, b: Vector2, col: Color, flowing: bool) -> void:
	draw_line(a, b, Color(0.53, 0.53, 0.50, 0.35), 8.0)
	if not flowing:
		draw_line(a, b, Color(col.r, col.g, col.b, 0.45), 3.0)
		return
	var L: float = a.distance_to(b)
	if L < 1.0:
		return
	var u: Vector2 = (b - a) / L
	var s: float = fmod(_t * 40.0, 10.0) - 10.0
	while s < L:
		var s0: float = maxf(s, 0.0)
		var s1: float = minf(s + 6.0, L)
		if s1 > s0:
			draw_line(a + u * s0, a + u * s1, col, 3.5)
		s += 10.0


func _along(path: PackedVector2Array, f: float) -> Vector2:
	var total: float = 0.0
	for i in range(path.size() - 1):
		total += path[i].distance_to(path[i + 1])
	var s: float = clampf(f, 0.0, 1.0) * total
	for i in range(path.size() - 1):
		var l: float = path[i].distance_to(path[i + 1])
		if s <= l or i == path.size() - 2:
			return path[i].lerp(path[i + 1], clampf(s / maxf(l, 0.001), 0.0, 1.0))
		s -= l
	return path[path.size() - 1]


func _label(font: Font, txt: String, pos: Vector2, fs: int, col: Color, centered: bool) -> void:
	var w: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var p: Vector2 = pos + Vector2(-w * 0.5 if centered else 0.0, fs * 0.35 if centered else 0.0)
	draw_string(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _label_right(font: Font, txt: String, pos: Vector2, fs: int, col: Color) -> void:
	var w: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, pos - Vector2(w, 0.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
