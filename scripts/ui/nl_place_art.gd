extends Control
## The chalk pictures and loading meters on the place loading screens
## (nl_place_loading.gd). One Control per picture: kind = "art" (the place, drawn
## in a 780 x 440 design space) or "meter" (352 wide). Everything animates off
## _t and fills off `progress` (0..1, how far the load is).
##
## The forest picture is YOUR map: the parchment shows where you've walked and
## what you've sketched from lookouts (ForestMapState), with the creeks, pond, springs and lookouts you've
## seen. Blank paper and "?" where you haven't been.

const NLS = preload("res://scripts/ui/nl_style.gd")

const CH := Color("FBF5F0")       # chalk
const SOFT := Color("CFE0E8")
const GOLD := Color("F2CF7E")
const PEACH := Color("F5B5A8")
const SKY := Color("A9D0E0")
const MINT := Color("9FD3B0")
const LAV := Color("B9A7E0")
const BERRY := Color("F4A6B8")
const WOOD := Color("8B5A3C")
const WORT := Color("E3A345")
const MASH := Color("D9B48C")
const BOARD := Color("2F5F78")
const PAPER := Color("EEDDB5")
const PINK := Color("45311C")      # map ink (brown)
const MAP_WATER := Color("3C6EA8")
const W := 3.5                     # chalk line width (design units)

var place: String = "brewery"
var kind: String = "art"
var progress: float = 0.0
var extra: Dictionary = {}

var _t: float = 0.0
var _s: float = 1.0                # design → pixels
var _rng := RandomNumberGenerator.new()
var _map_cells: Array = []         # forest: revealed cells as Rect2 (design units)
var _map_water: Array = []         # forest: [PackedVector2Array] creek bits you've seen
var _map_marks: Array = []         # forest: [kind, Vector2]
var _map_any: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	if place == "forest" and kind == "art":
		_read_forest_map()


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


# ── tiny drawing kit (all in design units) ───────────────────────────────────

func P(x: float, y: float) -> Vector2:
	return Vector2(x, y) * _s

func _line(a: Vector2, b: Vector2, c: Color = CH, w: float = W) -> void:
	draw_line(a * _s, b * _s, c, maxf(1.0, w * _s), true)

func _poly(pts: Array, c: Color = CH, w: float = W, closed: bool = true) -> void:
	var pv := PackedVector2Array()
	for p in pts:
		pv.append(Vector2(p) * _s)
	if closed and pv.size() > 0:
		pv.append(pv[0])
	draw_polyline(pv, c, maxf(1.0, w * _s), true)

func _fill(pts: Array, c: Color) -> void:
	var pv := PackedVector2Array()
	for p in pts:
		pv.append(Vector2(p) * _s)
	draw_colored_polygon(pv, c)

func _rect(r: Rect2, c: Color = CH, w: float = W, radius: float = 0.0, fill: Color = Color(0, 0, 0, 0)) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.draw_center = fill.a > 0.0
	sb.border_color = c
	sb.set_border_width_all(maxi(1, int(round(w * _s))) if w > 0.0 else 0)
	sb.set_corner_radius_all(int(radius * _s))
	sb.anti_aliasing = true
	draw_style_box(sb, Rect2(r.position * _s, r.size * _s))

func _circle(c: Vector2, r: float, col: Color = CH, w: float = W) -> void:
	draw_arc(c * _s, r * _s, 0.0, TAU, 40, col, maxf(1.0, w * _s), true)

func _dot(c: Vector2, r: float, col: Color) -> void:
	draw_circle(c * _s, r * _s, col)

func _dash(pts: Array, c: Color = CH, w: float = W, on: float = 10.0, off: float = 8.0) -> void:
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var d := a.distance_to(b)
		var k := 0.0
		while k < d:
			var e := minf(k + on, d)
			_line(a.lerp(b, k / d), a.lerp(b, e / d), c, w)
			k += on + off

func _text(p: Vector2, s: String, size: int, c: Color = SOFT, font: Font = null, center: bool = true) -> void:
	var f: Font = font if font else NLS.hand_font()
	var fs: int = maxi(8, int(size * _s))
	var x := p.x * _s
	if center:
		x -= f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5
	draw_string(f, Vector2(x, p.y * _s), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)

## A wisp of steam rising from (x, y), looping.
func _steam(x: float, y: float, phase: float, c: Color = SOFT) -> void:
	var k := fmod(_t / 2.6 + phase, 1.0)
	var a := sin(k * PI) * 0.8
	var yy := y - k * 44.0
	var pts := []
	for i in 7:
		var u := i / 6.0
		pts.append(Vector2(x + sin(u * TAU + _t) * 6.0, yy - u * 30.0))
	_poly(pts, Color(c, a), 2.5, false)

## A tank (rounded rectangle) with liquid `fill` of colour c.
func _tank(r: Rect2, fill: float, c: Color, label: String = "", stack: bool = false) -> void:
	if fill > 0.0:
		var h := r.size.y * fill
		_rect(Rect2(r.position.x + 3, r.end.y - h, r.size.x - 6, h - 3), Color(0, 0, 0, 0), 0.0, 18.0, c)
	_rect(r, CH, W, minf(22.0, r.size.x * 0.3))
	_line(Vector2(r.position.x + r.size.x * 0.2, r.end.y), Vector2(r.position.x + r.size.x * 0.15, r.end.y + 10))
	_line(Vector2(r.position.x + r.size.x * 0.8, r.end.y), Vector2(r.position.x + r.size.x * 0.85, r.end.y + 10))
	if stack:
		var sx := r.position.x + r.size.x * 0.62
		_rect(Rect2(sx - 7, r.position.y - 34, 14, 34), CH, W, 3.0)
	if label != "":
		_text(Vector2(r.get_center().x, r.end.y + 32), label, 15)

func _flame(cx: float, y: float) -> void:
	for i in 3:
		var fx := cx - 16.0 + i * 16.0
		var h := 16.0 + 5.0 * sin(_t * 9.0 + i * 2.0)
		_fill([Vector2(fx - 6, y), Vector2(fx, y - h), Vector2(fx + 6, y)], PEACH)

func _hop(c: Vector2, r: float = 9.0, col: Color = MINT) -> void:
	_fill([c + Vector2(0, -r * 1.3), c + Vector2(r, 0), c + Vector2(0, r * 1.4), c + Vector2(-r, 0)], Color(col, 0.35))
	_poly([c + Vector2(0, -r * 1.3), c + Vector2(r, 0), c + Vector2(0, r * 1.4), c + Vector2(-r, 0)], col, 2.0)
	_line(c + Vector2(-r * 0.7, -r * 0.4), c + Vector2(r * 0.7, -r * 0.4), col, 1.5)
	_line(c + Vector2(-r * 0.7, r * 0.4), c + Vector2(r * 0.7, r * 0.4), col, 1.5)

func _arrow(a: Vector2, b: Vector2) -> void:
	_dash([a, b], GOLD, 2.5, 6.0, 5.0)
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x)
	_line(b, b - d * 9.0 + n * 5.0, GOLD, 2.5)
	_line(b, b - d * 9.0 - n * 5.0, GOLD, 2.5)

func _loop(period: float, phase: float = 0.0) -> float:
	return fmod(_t / period + phase, 1.0)


# ── draw ─────────────────────────────────────────────────────────────────────

func _draw() -> void:
	if kind == "meter":
		_s = size.x / 352.0
		_draw_meter()
		return
	_s = minf(size.x / 780.0, size.y / 440.0)
	match place:
		"forest": _art_forest()
		"cave": _art_cave()
		"brewery": _art_brewery()
		"outside": _art_outside()
		"sour": _art_sour()
		"malt": _art_malt()
		"nursery": _art_nursery()
		"pellet": _art_pellet()
		"qa": _art_qa()
		"tanks": _art_tanks()
		"pantry": _art_pantry()
		"rival": _art_rival()
		"drive": _art_drive()
		_: _art_brewery()


# ── 1. forest: your own map ──────────────────────────────────────────────────
const MAP_RECT := Rect2(56, 56, 668, 348)

func _map_pt(p: Vector2) -> Vector2:
	return MAP_RECT.position + Vector2(p.x / 9800.0 * MAP_RECT.size.x, p.y / 6000.0 * MAP_RECT.size.y)

func _read_forest_map() -> void:
	var fm := get_node_or_null("/root/ForestMapState")
	if fm == null or not fm.has_method("cell_revealed"):
		return
	var any: bool = fm.has_any()
	_map_any = any
	if not any:
		return
	var cols := 82
	var rows := 50
	var cw := MAP_RECT.size.x / cols
	var chh := MAP_RECT.size.y / rows
	for y in rows:
		var run_start := -1
		for x in cols + 1:
			var on: bool = x < cols and fm.cell_revealed(Vector2i(x, y))
			if on and run_start < 0:
				run_start = x
			elif not on and run_start >= 0:
				_map_cells.append(Rect2(MAP_RECT.position.x + run_start * cw, MAP_RECT.position.y + y * chh, (x - run_start) * cw, chh + 0.5))
				run_start = -1
	# Creeks you've seen, in blue ink.
	var fg = load("res://scripts/forest/forest_ground.gd")
	if fg != null:
		var lines: Array = fg.lines()
		for l in lines:
			var pts: PackedVector2Array = l.pts
			var seg := PackedVector2Array()
			for q in pts:
				var seen_here: bool = fm.is_revealed(q)
				if seen_here:
					seg.append(_map_pt(q))
				elif seg.size() > 1:
					_map_water.append(seg)
					seg = PackedVector2Array()
				else:
					seg = PackedVector2Array()
			if seg.size() > 1:
				_map_water.append(seg)
	if fm.has_method("water_markers"):
		var wmk: Array = fm.water_markers()
		for m in wmk:
			var mp: Vector2 = m.get("pos", Vector2.ZERO)
			var k: String = str(m.get("kind", ""))
			var seen_m: bool = fm.is_revealed(mp)
			if seen_m and k != "creek":
				_map_marks.append([k, _map_pt(mp)])
	var ts = load("res://scripts/forest/trail_state.gd")
	if ts:
		var spots: Dictionary = ts.SPOTS
		for id in spots:
			var sp: Vector2 = spots[id].pos
			var seen_s: bool = fm.is_revealed(sp)
			if seen_s:
				_map_marks.append(["lookout", _map_pt(sp)])

func _star(c: Vector2, r: float, col: Color) -> void:
	var pts := []
	for i in 10:
		var a := -PI / 2.0 + i * PI / 5.0
		pts.append(c + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.45))
	_fill(pts, col)
	_poly(pts, PINK, 1.5)

func _art_forest() -> void:
	_rect(Rect2(40, 40, 700, 380), PINK, 2.0, 10.0, PAPER)
	if _map_any:
		for r in _map_cells:
			draw_rect(Rect2(r.position * _s, r.size * _s), Color(0.45, 0.6, 0.3, 0.28))
		for seg in _map_water:
			var pv := PackedVector2Array()
			for q in seg:
				pv.append(q * _s)
			draw_polyline(pv, MAP_WATER, maxf(1.0, 3.0 * _s), true)
		for m in _map_marks:
			var k: String = m[0]
			var p: Vector2 = m[1]
			if k == "lookout":
				_star(p, 9.0, GOLD)
			elif k == "pond" or k == "dam":
				draw_set_transform(p * _s, 0.0, Vector2(1.0, 0.6))
				draw_circle(Vector2.ZERO, 16.0 * _s, Color(MAP_WATER, 0.4))
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			else:
				_dot(p, 5.0, MAP_WATER)
	else:
		_text(Vector2(390, 240), "nothing sketched yet", 30, Color(PINK, 0.55), NLS.note_font())
	# "?" on blank paper, and the pen inking in.
	for q in [Vector2(650, 110), Vector2(110, 140), Vector2(640, 380), Vector2(300, 390)]:
		_text(q, "?", 30, Color(PINK, 0.3), NLS.note_font())
	var k2 := _loop(3.2)
	var pen := Vector2(lerpf(120.0, 640.0, k2), 330.0 + sin(k2 * TAU * 2.0) * 30.0)
	_dash([Vector2(120, 330), pen], PINK, 3.0, 9.0, 7.0)
	_text(Vector2(70, 84), "your map", 28, PINK, NLS.note_font(), false)
	_circle(Vector2(686, 92), 24.0, PINK, 2.0)
	_fill([Vector2(686, 72), Vector2(691, 92), Vector2(686, 112), Vector2(681, 92)], PINK)
	_text(Vector2(686, 62), "N", 18, PINK, NLS.note_font())


# ── 2. cave: headlamp over the tunnels ───────────────────────────────────────
func _art_cave() -> void:
	_rng.seed = 11
	for i in 60:
		var p := Vector2(_rng.randf_range(10, 760), _rng.randf_range(10, 420))
		_poly([p, p + Vector2(_rng.randf_range(10, 26), _rng.randf_range(-8, 8)), p + Vector2(_rng.randf_range(4, 20), _rng.randf_range(10, 20))], Color(SOFT, 0.2), 2.0)
	var beam := Vector2(390, 220) + Vector2(sin(_t * 0.9) * 170.0, cos(_t * 0.7) * 40.0)
	for i in 8:
		_dot(beam, 190.0 - i * 22.0, Color(1.0, 0.96, 0.85, 0.035))
	var tun := [Vector2(60, 380), Vector2(60, 300), Vector2(200, 300), Vector2(200, 180), Vector2(360, 180), Vector2(360, 260), Vector2(520, 260), Vector2(520, 120), Vector2(680, 120)]
	for i in range(tun.size() - 1):
		_line(tun[i], tun[i + 1], Color(CH, 0.15), 34.0)
	_dash(tun, CH, 3.0, 2.0, 9.0)
	_line(Vector2(200, 240), Vector2(120, 240), Color(CH, 0.15), 34.0)
	_line(Vector2(360, 180), Vector2(360, 90), Color(CH, 0.15), 34.0)
	_line(Vector2(360, 90), Vector2(460, 90), Color(CH, 0.15), 34.0)
	_circle(Vector2(620, 300), 54.0, LAV, 3.0)
	for i in 9:
		var a := i * 0.9
		var r := 14.0 + i * 4.0
		_dot(Vector2(620, 300) + Vector2(cos(a), sin(a)) * r, 3.0 + i % 3, Color(LAV, 0.35 + 0.5 * absf(sin(_t * 1.4 + i))))
	_text(Vector2(620, 380), "wild yeast cavern", 18, LAV)
	_dot(Vector2(60, 380), 9.0, PEACH)
	_text(Vector2(80, 402), "cave mouth", 20, PEACH, NLS.note_font(), false)


# ── 3. brewery: the brewhouse ────────────────────────────────────────────────
func _art_brewery() -> void:
	_tank(Rect2(70, 170, 120, 150), 0.6, MASH, "Mash tun")
	_tank(Rect2(250, 170, 120, 150), 0.4, WORT, "Lauter tun")
	_tank(Rect2(430, 160, 130, 160), 0.7, WORT, "Kettle", true)
	_flame(495, 340)
	for i in 3:
		_steam(489 + i * 10, 120, i * 0.33)
	_line(Vector2(190, 290), Vector2(250, 290), GOLD, 5.0)
	_line(Vector2(370, 290), Vector2(430, 290), GOLD, 5.0)
	for i in 2:
		var x := 610.0 + i * 80.0
		var f := 0.6 if i == 0 else 0.3
		_fill([Vector2(x, 260 - 90 * f), Vector2(x + 50, 260 - 90 * f), Vector2(x + 50, 260), Vector2(x + 25, 285), Vector2(x, 260)], Color(GOLD, 0.6))
		_poly([Vector2(x, 170), Vector2(x + 50, 170), Vector2(x + 50, 260), Vector2(x + 25, 285), Vector2(x, 260)])
	_dash([Vector2(30, 415), Vector2(760, 415)], SOFT, 3.0, 14.0, 10.0)


# ── 4. outside: the yard, the sun or moon where it really is ─────────────────
func _art_outside() -> void:
	var hour: int = int(extra.get("hour", 12))
	var night := hour < 6 or hour >= 20
	var arc_pts := []
	for i in 21:
		var a := PI - i * PI / 20.0
		arc_pts.append(Vector2(400, 240) + Vector2(cos(a) * 320.0, -sin(a) * 200.0))
	_dash(arc_pts, SOFT, 2.0, 4.0, 10.0)
	var dayk := clampf((float(hour) - 6.0) / 14.0, 0.0, 1.0)
	if night:
		dayk = clampf(fmod(float(hour) + 4.0, 24.0) / 10.0, 0.0, 1.0)
	var a2 := PI - dayk * PI
	var sun := Vector2(400, 240) + Vector2(cos(a2) * 320.0, -sin(a2) * 200.0)
	if night:
		_dot(sun, 24.0, SOFT)
		_dot(sun + Vector2(10, -6), 22.0, BOARD)
	else:
		_dot(sun, 26.0, GOLD)
	var hill := [Vector2(0, 300)]
	for i in 27:
		var x := i * 30.0
		hill.append(Vector2(x, 280 - 22.0 * sin(x / 130.0) - 10.0 * sin(x / 47.0)))
	hill.append(Vector2(780, 440))
	hill.append(Vector2(0, 440))
	_fill(hill, Color(MINT, 0.12))
	_poly(hill.slice(0, 28), MINT, 3.0, false)
	for i in 6:
		_dash([Vector2(80 + i * 14, 330 + i * 10), Vector2(340 + i * 20, 320 + i * 10)], GOLD, 3.0, 6.0, 8.0)
	for x in [90.0, 130.0, 170.0]:
		_line(Vector2(x, 380), Vector2(x, 250), WOOD, 4.0)
		_poly([Vector2(x, 380), Vector2(x + 8, 340), Vector2(x - 8, 300), Vector2(x + 6, 270), Vector2(x, 250)], MINT, 3.0, false)
	_poly([Vector2(470, 290), Vector2(470, 220), Vector2(540, 180), Vector2(610, 220), Vector2(610, 290)], CH, W, false)
	_rect(Rect2(525, 240, 30, 50))
	_poly([Vector2(580, 200), Vector2(580, 160), Vector2(594, 160), Vector2(594, 210)], CH, 3.0, false)
	_steam(587, 150, 0.0)
	_rect(Rect2(630, 230, 60, 60), SOFT, 3.0, 6.0)
	_text(Vector2(660, 312), "malt house", 16)
	var weather: String = str(extra.get("weather", ""))
	if weather == "Rainy":
		for i in 30:
			var rx := fmod(i * 53.0 + _t * 40.0, 780.0)
			var ry := fmod(i * 37.0 + _t * 260.0, 300.0)
			_line(Vector2(rx, ry), Vector2(rx - 4, ry + 12), Color(SKY, 0.6), 2.0)
	elif weather == "Snow":
		for i in 30:
			var sx := fmod(i * 53.0 + sin(_t + i) * 10.0, 780.0)
			var sy := fmod(i * 37.0 + _t * 40.0, 300.0)
			_dot(Vector2(sx, sy), 3.0, Color(CH, 0.8))


# ── 5. sour warehouse: coolship and the night air ────────────────────────────
func _art_sour() -> void:
	_rect(Rect2(70, 46, 300, 160), SOFT, 3.0, 6.0)
	for i in 7:
		_line(Vector2(80, 60 + i * 22), Vector2(360, 60 + i * 22), CH, 5.0)
	for k in 5:
		var u := _loop(4.5, k * 0.2)
		var o := Vector2(-40 + u * 200.0, u * 30.0)
		_poly([Vector2(110 + k * 60, 90 + k * 18) + o, Vector2(130 + k * 60, 80 + k * 18) + o, Vector2(150 + k * 60, 90 + k * 18) + o, Vector2(170 + k * 60, 80 + k * 18) + o], Color(LAV, sin(u * PI) * 0.8), 3.0, false)
	_text(Vector2(220, 236), "cave air coming in", 20, LAV, NLS.note_font())
	for k in 8:
		var u := _loop(3.2, k * 0.14)
		_dot(Vector2(150 + k * 55, 250 + u * 50.0), 2.5, Color(BERRY, sin(u * PI)))
	_poly([Vector2(80, 300), Vector2(560, 300), Vector2(540, 340), Vector2(100, 340)], CH, 4.0)
	_line(Vector2(92, 312), Vector2(548, 312), WORT, 10.0)
	for k in 5:
		_steam(140 + k * 90, 296, k * 0.2)
	_text(Vector2(320, 372), "coolship", 20)
	for k in 4:
		var c := Vector2(630 + (k % 2) * 70, 200 + int(k / 2.0) * 80)
		draw_set_transform(c * _s, 0.0, Vector2(1.0, 1.13))
		draw_circle(Vector2.ZERO, 30.0 * _s, Color(WOOD, 0.18))
		draw_arc(Vector2.ZERO, 30.0 * _s, 0.0, TAU, 32, WOOD, maxf(1.0, 4.0 * _s), true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		_line(c + Vector2(-26, -12), c + Vector2(26, -12), WOOD, 3.0)
		_line(c + Vector2(-26, 12), c + Vector2(26, 12), WOOD, 3.0)


# ── 6. malt house: steep, germinate, dry and kiln ────────────────────────────
func _art_malt() -> void:
	_tank(Rect2(40, 170, 110, 140), 0.65, SKY, "Steep")
	_rect(Rect2(200, 250, 190, 60), CH, W, 8.0)
	for k in 18:
		var c := Vector2(215 + (k % 9) * 20, 264 + int(k / 9.0) * 18)
		draw_set_transform(c * _s, 0.0, Vector2(1.0, 0.66))
		draw_circle(Vector2.ZERO, 6.0 * _s, GOLD)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var g := clampf(_loop(3.2, k * 0.05) * 2.0, 0.0, 1.0)
		_line(c + Vector2(5, 0), c + Vector2(5 + 10 * g, -5 * g), MINT, 2.0)
	_text(Vector2(295, 338), "Germinate", 15)
	_rect(Rect2(430, 220, 110, 90), CH, W, 8.0)
	for k in 4:
		_steam(450 + k * 24, 276, k * 0.25, PEACH)
	_flame(485, 322)
	_text(Vector2(485, 346), "Dry & Kiln", 15)
	_fill([Vector2(600, 230), Vector2(690, 230), Vector2(700, 320), Vector2(590, 320)], Color(GOLD, 0.18))
	_poly([Vector2(600, 230), Vector2(690, 230), Vector2(700, 320), Vector2(590, 320)])
	_text(Vector2(645, 282), "Malt", 18, GOLD)
	_arrow(Vector2(160, 270), Vector2(195, 270))
	_arrow(Vector2(395, 270), Vector2(425, 270))
	_arrow(Vector2(548, 270), Vector2(592, 270))


# ── 7. hop nursery: the greenhouse and a bine ────────────────────────────────
func _art_nursery() -> void:
	var house := [Vector2(60, 400), Vector2(60, 160), Vector2(390, 40), Vector2(720, 160), Vector2(720, 400)]
	_fill(house, Color(CH, 0.05 + 0.05 * sin(_t * 1.2)))
	_poly(house, CH, 4.0, false)
	for i in range(1, 6):
		var x := 60.0 + i * 110.0
		var top := 160.0 - (40.0 * i if i <= 3 else 40.0 * (6 - i))
		_line(Vector2(x, 400), Vector2(x, top), SOFT, 2.0)
	_line(Vector2(60, 280), Vector2(720, 280), SOFT, 2.0)
	_dash([Vector2(390, 70), Vector2(390, 400)], SOFT, 2.0, 4.0, 5.0)
	var g := clampf(_loop(5.0) * 1.3, 0.0, 1.0)
	var top_y := 400.0 - 320.0 * g
	var pts := []
	var y := 400.0
	while y >= top_y:
		pts.append(Vector2(390 + sin(y / 30.0) * 16.0, y))
		y -= 8.0
	if pts.size() > 1:
		_poly(pts, MINT, 5.0, false)
	for k in 7:
		var ly := 360.0 - k * 44.0
		if ly > top_y:
			var lx := 390.0 + (16.0 if k % 2 else -16.0)
			_fill([Vector2(lx, ly), Vector2(lx - 12, ly - 8), Vector2(lx - 6, ly - 20)], Color(MINT, 0.45))
	for k in 4:
		var cy := 330.0 - k * 60.0
		if cy > top_y + 20.0:
			_hop(Vector2(390 + (-22.0 if k % 2 else 22.0), cy), 8.0)
	var n: int = int(extra.get("seedlings", 4))
	n = clampi(n, 1, 6)
	var slots := [110.0, 200.0, 470.0, 560.0, 290.0, 650.0]
	for k in n:
		var x: float = slots[k]
		_rect(Rect2(x, 350, 70, 30), WOOD, 3.0, 4.0)
		_poly([Vector2(x + 20, 350), Vector2(x + 24, 336), Vector2(x + 20, 324)], MINT, 2.5, false)
		_poly([Vector2(x + 45, 350), Vector2(x + 41, 338), Vector2(x + 47, 326)], MINT, 2.5, false)


# ── 8. pelletizer: cones in, pellets out ─────────────────────────────────────
func _art_pellet() -> void:
	_poly([Vector2(40, 90), Vector2(200, 90), Vector2(150, 190), Vector2(90, 190)])
	for k in 4:
		_hop(Vector2(80 + k * 28, 125 + (k % 2) * 14), 8.0)
	_rect(Rect2(200, 210, 220, 24), CH, W, 12.0)
	for k in 6:
		var a := _t * 3.0
		var c := Vector2(215 + k * 38, 222)
		_circle(c, 6.0, SOFT, 2.0)
		_line(c, c + Vector2(cos(a), sin(a)) * 6.0, SOFT, 1.5)
	for k in 5:
		_steam(230 + k * 40, 200, k * 0.2, PEACH)
	_text(Vector2(310, 262), "kiln dry", 15)
	_rect(Rect2(450, 130, 120, 120), CH, W, 10.0)
	_circle(Vector2(510, 190), 34.0, SOFT, 3.0)
	for i in 8:
		var a := i * PI / 4.0 + _t
		_circle(Vector2(510, 190) + Vector2(cos(a), sin(a)) * 22.0, 4.0, SOFT, 2.0)
	_text(Vector2(510, 272), "mill + press", 15)
	for k in 6:
		var u := _loop(1.8, k * 0.17)
		var p := Vector2(500 + (k % 3) * 10, 250 + u * 70.0)
		_rect(Rect2(p, Vector2(6, 11)), Color(0, 0, 0, 0), 0.0, 3.0, Color(MINT, sin(u * PI)))
	_poly([Vector2(600, 300), Vector2(720, 300), Vector2(710, 410), Vector2(610, 410)])
	_text(Vector2(660, 350), "T90", 20, MINT)
	_arrow(Vector2(130, 196), Vector2(200, 220))
	_arrow(Vector2(425, 222), Vector2(446, 200))
	_arrow(Vector2(560, 262), Vector2(600, 318))


# ── 9. QA lab: yeast under the microscope ────────────────────────────────────
func _art_qa() -> void:
	_dot(Vector2(300, 220), 170.0, Color(SKY, 0.08))
	for i in 8:
		_line(Vector2(150 + i * 40, 70), Vector2(150 + i * 40, 370), Color(SOFT, 0.22), 1.5)
		_line(Vector2(130, 90 + i * 40), Vector2(470, 90 + i * 40), Color(SOFT, 0.22), 1.5)
	_circle(Vector2(300, 220), 180.0, CH, 5.0)
	_rng.seed = 5
	for k in 16:
		var a := _rng.randf() * TAU
		var d := _rng.randf() * 140.0
		var c := Vector2(300, 220) + Vector2(cos(a), sin(a)) * d
		var rot := _rng.randf() * PI
		draw_set_transform(c * _s, rot, Vector2(1.0, 0.75))
		draw_circle(Vector2.ZERO, 13.0 * _s, Color(GOLD, 0.25))
		draw_arc(Vector2.ZERO, 13.0 * _s, 0.0, TAU, 24, GOLD, maxf(1.0, 2.5 * _s), true)
		var b := clampf((_loop(3.2, k * 0.06) - 0.3) * 2.0, 0.0, 1.0)
		if b > 0.0:
			draw_arc(Vector2(15, 0) * _s, 6.0 * b * _s, 0.0, TAU, 16, GOLD, maxf(1.0, 2.0 * _s), true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var o := Vector2(560, 150)
	var wort: float = float(extra.get("wort", 3.0))
	var f := clampf(wort / 5.0, 0.05, 0.9)
	_rect(Rect2(o + Vector2(4, 210 - 160 * f), Vector2(102, 160 * f - 4)), Color(0, 0, 0, 0), 0.0, 10.0, Color(WORT, 0.5))
	_poly([o + Vector2(30, 0), o + Vector2(60, 0), o + Vector2(60, 30), o + Vector2(110, 90), o + Vector2(110, 210), o + Vector2(0, 210), o + Vector2(0, 90), o + Vector2(30, 30)])
	for k in 4:
		var u := _loop(2.0, k * 0.25)
		_circle(o + Vector2(25 + k * 20, 200 - u * 50.0), 3.0, Color(CH, sin(u * PI)), 1.5)
	_text(o + Vector2(55, 240), "starter wort", 15)


# ── 10. tank farm: the cone tanks ────────────────────────────────────────────
func _art_tanks() -> void:
	var fills := [0.8, 0.6, 0.9, 0.3, 0.0, 0.7]
	for i in 6:
		var x := 30.0 + i * 125.0
		var shape := [Vector2(x, 60), Vector2(x + 80, 60), Vector2(x + 80, 250), Vector2(x + 40, 300), Vector2(x, 250)]
		var f: float = fills[i]
		if f > 0.0:
			var top := 300.0 - 240.0 * f
			var body := [Vector2(x + 2, maxf(top, 62)), Vector2(x + 78, maxf(top, 62)), Vector2(x + 78, 250), Vector2(x + 40, 297), Vector2(x + 2, 250)]
			_fill(body, Color(WORT, 0.8))
		_poly(shape)
		_poly([Vector2(x + 60, 60), Vector2(x + 60, 36), Vector2(x + 86, 36), Vector2(x + 86, 60)], SOFT, 2.5, false)
		_rect(Rect2(x + 78, 60, 16, 22), SOFT, 2.0, 4.0)
		if f > 0.0:
			for j in 3:
				var u := _loop(1.6, j * 0.33 + i * 0.1)
				_circle(Vector2(x + 86, 76 - u * 40.0), 2.5, Color(CH, sin(u * PI)), 1.5)
	_dash([Vector2(10, 360), Vector2(770, 360)], SOFT, 3.0, 14.0, 10.0)


# ── 11. pantry: the OG's hidden room ─────────────────────────────────────────
func _art_pantry() -> void:
	for i in 3:
		_line(Vector2(60, 120 + i * 90), Vector2(500, 120 + i * 90), WOOD, 7.0)
	_line(Vector2(70, 90), Vector2(70, 380), WOOD, 6.0)
	_line(Vector2(490, 90), Vector2(490, 380), WOOD, 6.0)
	_rng.seed = 9
	var cols := [GOLD, PEACH, MINT, BERRY, SKY]
	for i in 3:
		var x := 90.0
		while x < 460.0:
			var w := float([26, 30, 34][_rng.randi() % 3])
			var h := float([34, 42, 48][_rng.randi() % 3])
			var c: Color = cols[_rng.randi() % cols.size()]
			var y := 120.0 + i * 90.0
			_rect(Rect2(x, y - h, w, h), CH, 2.5, 6.0, Color(c, 0.35))
			_rect(Rect2(x + 3, y - h - 6, w - 6, 7), Color(0, 0, 0, 0), 0.0, 2.0, CH)
			x += w + _rng.randf_range(8, 18)
	var swing := sin(_t * 2.1) * 0.1
	var pivot := Vector2(570, 40)
	var lamp := pivot + Vector2(sin(swing), cos(swing)) * 70.0
	_line(pivot, lamp, CH, 2.0)
	var glow := 0.08 + 0.04 * sin(_t * 4.0)
	_dot(lamp, 90.0, Color(GOLD, glow))
	_rect(Rect2(lamp + Vector2(-18, -10), Vector2(36, 56)), CH, 3.0, 8.0)
	_dot(lamp + Vector2(0, 18), 8.0, GOLD)
	var lx := 680.0
	_line(Vector2(lx, 170), Vector2(lx, 400), WOOD, 5.0)
	_line(Vector2(lx + 50, 170), Vector2(lx + 50, 400), WOOD, 5.0)
	for i in 6:
		_line(Vector2(lx, 190 + i * 40), Vector2(lx + 50, 190 + i * 40), WOOD, 4.0)
	_rect(Rect2(lx - 14, 146, 78, 20), CH, 3.0, 4.0)
	_text(Vector2(lx + 25, 432), "up to the valley", 20, SOFT, NLS.note_font())
	_dash([Vector2(30, 400), Vector2(660, 400)], WOOD, 4.0, 40.0, 6.0)


# ── 12. rival brewery ────────────────────────────────────────────────────────
func _art_rival() -> void:
	_poly([Vector2(140, 400), Vector2(140, 160), Vector2(560, 160), Vector2(560, 400)], CH, 4.0, false)
	_poly([Vector2(120, 160), Vector2(350, 70), Vector2(580, 160)], CH, 4.0, false)
	_rect(Rect2(300, 290, 100, 110), CH, W, 6.0)
	_rect(Rect2(180, 200, 90, 70), SOFT, 3.0)
	_rect(Rect2(430, 200, 90, 70), SOFT, 3.0)
	var lights := []
	for i in 21:
		var x := 140.0 + i * 21.0
		lights.append(Vector2(x, 176 + 20.0 * sin(float(i) / 20.0 * PI)))
	_poly(lights, SOFT, 1.5, false)
	for i in 10:
		var p: Vector2 = lights[mini(20, i * 2 + 1)]
		_dot(p, 5.0, Color(GOLD, 0.55 + 0.45 * sin(_t * 3.0 + i)))
	var nm: String = str(extra.get("name", ""))
	if nm == "":
		nm = "Their Brewery"
	_rect(Rect2(170, 108, 360, 48), PEACH, 3.0, 10.0, BOARD)
	_text(Vector2(350, 142), nm, 24 if nm.length() < 26 else 18, PEACH, NLS.header_font())
	var o := Vector2(600, 260)
	_poly([o + Vector2(0, 140), o + Vector2(30, 0), o + Vector2(110, 0), o + Vector2(140, 140)], WOOD, 4.0, false)
	_rect(Rect2(o + Vector2(22, 14), Vector2(96, 100)), CH, 2.0, 0.0, BOARD)
	for i in 3:
		_text(o + Vector2(30, 38 + i * 26), ["On tap", "today:", "come in!"][i], 15, CH, null, false)


# ── 13. deliveries: today's route ────────────────────────────────────────────
const ROUTE := [Vector2(40, 370), Vector2(220, 370), Vector2(220, 210), Vector2(490, 210), Vector2(490, 130), Vector2(670, 130), Vector2(670, 290), Vector2(580, 290)]

func _along(pts: Array, u: float) -> Vector2:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += Vector2(pts[i]).distance_to(pts[i + 1])
	var want := total * u
	for i in range(pts.size() - 1):
		var d := Vector2(pts[i]).distance_to(pts[i + 1])
		if want <= d:
			return Vector2(pts[i]).lerp(pts[i + 1], want / maxf(d, 0.001))
		want -= d
	return pts[pts.size() - 1]

func _art_drive() -> void:
	for i in 9:
		_line(Vector2(40 + i * 90, 30), Vector2(40 + i * 90, 410), Color(SOFT, 0.3), 10.0)
	for i in 5:
		_line(Vector2(30, 50 + i * 80), Vector2(760, 50 + i * 80), Color(SOFT, 0.3), 10.0)
	_rect(Rect2(300, 140, 160, 120), MINT, 3.0, 12.0, Color(MINT, 0.15))
	_text(Vector2(380, 206), "campus", 18, MINT)
	_dash(ROUTE, GOLD, 4.0, 10.0, 8.0)
	var stops := [Vector2(220, 290), Vector2(490, 170), Vector2(670, 210), Vector2(580, 290)]
	for i in stops.size():
		_dot(stops[i], 16.0, PEACH)
		_circle(stops[i], 16.0, CH, 2.0)
		_text(stops[i] + Vector2(0, 7), str(i + 1), 18, Color("22303A"))
	var van := _along(ROUTE, _loop(7.0))
	_rect(Rect2(van - Vector2(16, 10), Vector2(32, 20)), Color(0, 0, 0, 0), 0.0, 5.0, CH)
	_rect(Rect2(18, 350, 44, 34), CH, 3.0, 4.0)
	_text(Vector2(40, 406), "you", 14)


# ── the loading meters (352 wide) ────────────────────────────────────────────
func _draw_meter() -> void:
	var p := clampf(progress, 0.0, 1.0)
	match place:
		"forest":
			var trail := []
			for i in 30:
				var x := 10.0 + i * 11.0
				trail.append(Vector2(x, 22 + sin(x / 40.0) * 8.0))
			_dash(trail, SOFT, 3.0, 8.0, 7.0)
			var n := int(round(p * (trail.size() - 1)))
			if n >= 1:
				_poly(trail.slice(0, n + 1), GOLD, 5.0, false)
			_line(Vector2(334, 12), Vector2(346, 24), PEACH, 4.0)
			_line(Vector2(346, 12), Vector2(334, 24), PEACH, 4.0)
		"cave":
			_dash([Vector2(30, 0), Vector2(30, 140)], SOFT, 3.0, 4.0, 6.0)
			for i in 4:
				_text(Vector2(48, 16 + i * 36), "Floor %d" % (i + 1), 16, SOFT, null, false)
			var ly := 4.0 + p * 112.0
			_line(Vector2(30, 0), Vector2(30, ly), GOLD, 2.0)
			_rect(Rect2(20, ly, 20, 24), GOLD, 2.5, 5.0)
			_dot(Vector2(30, ly + 12), 5.0, Color(GOLD, 0.6 + 0.4 * sin(_t * 5.0)))
		"brewery":
			var top := 8.0
			var bot := 140.0
			var lvl := bot - (bot - top - 16.0) * p
			if bot - lvl > 2.0:   # a flat polygon fails to triangulate
				_fill([Vector2(14 + (bot - lvl) * 0.05, lvl), Vector2(86 - (bot - lvl) * 0.05, lvl), Vector2(82, bot), Vector2(18, bot)], GOLD)
			if p > 0.97:
				_rect(Rect2(12, lvl - 14, 76, 16), Color(0, 0, 0, 0), 0.0, 8.0, CH)
			_poly([Vector2(10, top), Vector2(18, bot), Vector2(82, bot), Vector2(90, top)], CH, 4.0, false)
		"outside":
			var arc := []
			for i in 21:
				var a := PI - i * PI / 20.0
				arc.append(Vector2(176, 70) + Vector2(cos(a) * 160.0, -sin(a) * 55.0))
			_dash(arc, SOFT, 3.0, 5.0, 8.0)
			var a2 := PI - p * PI
			_dot(Vector2(176, 70) + Vector2(cos(a2) * 160.0, -sin(a2) * 55.0), 12.0, GOLD)
			_text(Vector2(16, 94), "dawn", 15, SOFT, null, false)
			_text(Vector2(300, 94), "dusk", 15, SOFT, null, false)
		"sour":
			_poly([Vector2(10, 20), Vector2(330, 20), Vector2(316, 50), Vector2(24, 50)], CH, 3.0)
			_line(Vector2(18, 34), Vector2(18 + 304 * p, 34), WORT, 10.0)
		"malt":
			var names := ["steep", "germinate", "dry", "kiln"]
			for i in 4:
				var lit := p >= (i + 1) / 4.0   # the last one waits for the new place
				_rect(Rect2(4 + i * 87, 4, 80, 16), CH, 2.0, 8.0, GOLD if lit else Color(0, 0, 0, 0))
				_text(Vector2(44 + i * 87, 42), names[i], 15)
		"nursery":
			_dash([Vector2(20, 120), Vector2(20, 8)], SOFT, 2.0, 4.0, 5.0)
			var pts := []
			var y := 120.0
			while y >= 120.0 - 112.0 * p:
				pts.append(Vector2(20 + sin(y / 12.0) * 8.0, y))
				y -= 4.0
			if pts.size() > 1:
				_poly(pts, MINT, 4.0, false)
			var labels := ["seed", "sprout", "bine", "cones"]
			for i in 4:
				_text(Vector2(44, 120 - i * 34), labels[i], 15, SOFT, null, false)
		"pellet":
			_poly([Vector2(120, 4), Vector2(230, 4), Vector2(220, 104), Vector2(130, 104)], CH, 3.0)
			var h := 80.0 * p
			_rect(Rect2(132, 100 - h, 86, h), Color(0, 0, 0, 0), 0.0, 0.0, Color(MINT, 0.7))
		"qa":
			_text(Vector2(10, 50), str(int(round(p * 142.0))), 46, GOLD, NLS.title_font(), false)
			_text(Vector2(120, 42), "cells counted", 22, SOFT, NLS.note_font(), false)
		"tanks":
			for i in 9:
				var lit := p >= (i + 0.5) / 9.0
				_dot(Vector2(16 + i * 36, 16), 13.0, GOLD if lit else Color(0, 0, 0, 0))
				_circle(Vector2(16 + i * 36, 16), 13.0, CH, 3.0)
		"pantry":
			_rect(Rect2(2, 2, 348, 22), CH, 2.0, 11.0)
			_rect(Rect2(4, 4, 344 * p, 18), Color(0, 0, 0, 0), 0.0, 9.0, GOLD)
		"rival":
			_dash([Vector2(10, 40), Vector2(320, 40)], SOFT, 3.0, 12.0, 10.0)
			_dot(Vector2(330, 40), 9.0, PEACH)
			var vx := 4.0 + 276.0 * p
			_rect(Rect2(vx, 22, 44, 22), Color(0, 0, 0, 0), 0.0, 5.0, CH)
			_dot(Vector2(vx + 10, 46), 5.0, BOARD)
			_dot(Vector2(vx + 34, 46), 5.0, BOARD)
		"drive":
			for i in 4:
				var lit := p >= (i + 1) / 4.0   # the last one waits for the new place
				_rect(Rect2(i * 88, 4, 80, 30), CH, 2.0, 12.0, PEACH if lit else Color(0, 0, 0, 0))
				_text(Vector2(40 + i * 88, 26), "stop %d" % (i + 1), 16, Color("22303A") if lit else SOFT)
