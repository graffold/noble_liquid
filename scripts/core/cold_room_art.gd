# cold_room_art.gd — the cold box's look ("A: stainless walk-in", picked 11-08).
#
# Everything is drawn from the LIVE cold_rect + door gaps + unit count, so when the
# player extends the room (any direction) or adds doors / cooling units, BreweryBuild
# just rebuilds and this redraws to match. Two instances:
#   layer "walls" — insulated stainless panel walls (top caps with seams), the south
#                   wall's 3/4 front face + diamond-plate kick plate, and the
#                   stainless door frames with PVC strip curtains. Drawn at the
#                   BuildingInteriorGeo level (below people).
#   layer "roof"  — frosted glass roof + the Blender-rendered ceiling evaporators
#                   (assets/cold/cooling_unit.png) above everything; fades to a
#                   ghost while the player is inside the room so it never gets in
#                   the way. Shows ghost "missing unit" slots + a warning when the
#                   room is under-cooled.
# Collision is NOT here — BreweryBuild still adds the wall bodies.
extends Node2D

const T := 10.0            # wall top-cap thickness (drawn outward from the room edge)
const F := 18.0            # south wall front-face height (3/4 view)
const SEAM := 40.0         # insulated panel width
const UNIT_TEX := "res://assets/cold/cooling_unit.png"
const UNIT_SCALE := 0.5    # sprite is rendered at 2x (109.4 px/m)
const ROOF_INSIDE_A := 0.12

const C_CAP   := Color(0.80, 0.83, 0.87)
const C_EDGE  := Color(0.40, 0.44, 0.49)
const C_FACE  := Color(0.68, 0.72, 0.76)
const C_SEAM  := Color(0.52, 0.56, 0.61)
const C_KICK  := Color(0.56, 0.59, 0.63)
const C_STRIP := Color(0.72, 0.88, 1.0, 0.42)

var layer := "walls"
var room := Rect2()
var doors: Dictionary = {}       # side(int 0=N,1=E,2=S,3=W) -> door centre along that side
var door_gap := 90.0
var units := 1
var units_needed := 1

var _roof_a := 1.0
var _unit_tex: Texture2D = null
var _player: Node2D = null

func _ready() -> void:
	# Turned taproom view (TaproomView, camera faces east): the south front face is
	# edge-on and the glass roof would show the inside lying sideways, so the roof
	# closes into a solid insulated ceiling instead.
	var tv := get_node_or_null("/root/TaproomView")
	if tv and tv.has_signal("view_swapped"):
		tv.view_swapped.connect(func(_t): queue_redraw())
	if layer == "roof":
		if ResourceLoader.exists(UNIT_TEX):
			_unit_tex = load(UNIT_TEX)
		set_process(true)
	else:
		set_process(false)

func _process(dt: float) -> void:
	if _player == null or not is_instance_valid(_player):
		var sc := get_tree().current_scene
		_player = sc.find_child("Player", true, false) as Node2D if sc else null
	# Driving the forklift, the Player node is hidden and parked where they got
	# in — track the forklift instead so the roof ghosts the same as on foot.
	var watch: Node2D = _player
	var pm = get_node_or_null("/root/PlayerMover")
	if pm != null and pm.get("active_forklift") != null and is_instance_valid(pm.active_forklift):
		watch = pm.active_forklift as Node2D
	var inside := watch != null and room.grow(-2.0).has_point(watch.global_position)
	var target := ROOF_INSIDE_A if inside else 1.0
	var a := move_toward(_roof_a, target, dt * 4.0)
	if not is_equal_approx(a, _roof_a):
		_roof_a = a
		queue_redraw()

func _draw() -> void:
	if room.size.x <= 0.0:
		return
	if layer == "walls":
		_draw_walls()
		_draw_doors()
	elif _turned():
		_draw_ceiling()
	else:
		_draw_roof()
		_draw_units()

# ── walls ────────────────────────────────────────────────────────────────────
## [start, end] spans of one side with the door gap (if any) cut out.
func _spans(a0: float, a1: float, side: int) -> Array:
	if not doors.has(side):
		return [[a0, a1]]
	var c: float = doors[side]
	return [[a0, c - door_gap * 0.5], [c + door_gap * 0.5, a1]]

func _draw_walls() -> void:
	var top := room.position.y - T
	var bot := room.end.y
	var left := room.position.x - T
	var right := room.end.x
	for s in _spans(left, right + T, 0):
		_cap_h(s[0], s[1], top)
	for s in _spans(top, bot + T, 3):
		_cap_v(left, s[0], s[1])
	for s in _spans(top, bot + T, 1):
		_cap_v(right, s[0], s[1])
	var turned := _turned()
	for s in _spans(left, right + T, 2):
		_cap_h(s[0], s[1], bot)
		if not turned:
			_face(s[0], s[1], bot + T)

func _cap_h(x0: float, x1: float, y: float) -> void:
	if x1 - x0 <= 1.0: return
	draw_rect(Rect2(x0, y, x1 - x0, T), C_CAP)
	draw_rect(Rect2(x0, y, x1 - x0, 1.5), C_EDGE)
	draw_rect(Rect2(x0, y + T - 1.5, x1 - x0, 1.5), C_EDGE)
	var a := x0 + SEAM
	while a < x1 - 2.0:
		draw_rect(Rect2(a, y + 1.5, 1.0, T - 3.0), C_SEAM)
		a += SEAM

func _cap_v(x: float, y0: float, y1: float) -> void:
	if y1 - y0 <= 1.0: return
	draw_rect(Rect2(x, y0, T, y1 - y0), C_CAP)
	draw_rect(Rect2(x, y0, 1.5, y1 - y0), C_EDGE)
	draw_rect(Rect2(x + T - 1.5, y0, 1.5, y1 - y0), C_EDGE)
	var a := y0 + SEAM
	while a < y1 - 2.0:
		draw_rect(Rect2(x + 1.5, a, T - 3.0, 1.0), C_SEAM)
		a += SEAM

## The south wall's visible front (3/4 view): panel seams + diamond-plate kick plate.
func _face(x0: float, x1: float, y: float) -> void:
	if x1 - x0 <= 1.0: return
	draw_rect(Rect2(x0, y, x1 - x0, F), C_FACE)
	var x := x0 + SEAM
	while x < x1 - 1.0:
		draw_rect(Rect2(x, y, 1.0, F - 5.0), C_SEAM)
		x += SEAM
	draw_rect(Rect2(x0, y + F - 5.0, x1 - x0, 5.0), C_KICK)
	var kx := x0 + 2.0
	while kx < x1 - 2.0:
		draw_circle(Vector2(kx, y + F - 2.5), 0.9, C_KICK.lightened(0.25))
		kx += 4.0
	draw_rect(Rect2(x0, y + F, x1 - x0, 2.0), Color(0, 0, 0, 0.25))

# ── doors: stainless frame + PVC strip curtain (any side) ─────────────────────
func _draw_doors() -> void:
	for side in doors:
		var c: float = doors[side]
		var g0 := c - door_gap * 0.5
		var frame := C_CAP.darkened(0.1)
		var n := 10
		match int(side):
			2:   # south — curtain hangs over the wall cap + front face
				var y := room.end.y
				var fh := 0.0 if _turned() else F
				draw_rect(Rect2(g0 - 7, y - 2, 7, T + fh + 2), frame)
				draw_rect(Rect2(g0 + door_gap, y - 2, 7, T + fh + 2), frame)
				draw_rect(Rect2(g0 - 7, y - 4, door_gap + 14, 5), C_EDGE)
				for i in n:
					var sx := g0 + i * door_gap / n
					draw_rect(Rect2(sx, y, door_gap / n + 1.5, T + fh), C_STRIP)
					draw_rect(Rect2(sx, y, 1.0, T + fh), Color(1, 1, 1, 0.55))
				draw_circle(Vector2(c, y - 9), 2.6, Color(0.3, 0.95, 0.4))
			0:
				var y0 := room.position.y - T
				draw_rect(Rect2(g0 - 7, y0 - 2, 7, T + 4), frame)
				draw_rect(Rect2(g0 + door_gap, y0 - 2, 7, T + 4), frame)
				for i in n:
					var sx := g0 + i * door_gap / n
					draw_rect(Rect2(sx, y0, door_gap / n + 1.5, T), C_STRIP)
					draw_rect(Rect2(sx, y0, 1.0, T), Color(1, 1, 1, 0.55))
			_:   # east / west
				var x := room.end.x if int(side) == 1 else room.position.x - T
				draw_rect(Rect2(x - 2, g0 - 7, T + 4, 7), frame)
				draw_rect(Rect2(x - 2, g0 + door_gap, T + 4, 7), frame)
				for i in n:
					var sy := g0 + i * door_gap / n
					draw_rect(Rect2(x, sy, T, door_gap / n + 1.5), C_STRIP)
					draw_rect(Rect2(x, sy, T, 1.0), Color(1, 1, 1, 0.55))

# ── roof + cooling units ──────────────────────────────────────────────────────
func _draw_roof() -> void:
	var a := _roof_a
	draw_rect(room, Color(0.88, 0.95, 1.0, 0.22 * a))
	var bays := maxi(2, int(round(room.size.x / 88.0)))
	var m := room.size.x / bays
	for i in range(1, bays):
		var mx := room.position.x + i * m
		draw_line(Vector2(mx, room.position.y), Vector2(mx, room.end.y), Color(1, 1, 1, 0.55 * a), 2.0)
	var o := 60.0
	while o < room.size.x + room.size.y:   # soft diagonal glass reflections
		var p0 := room.position + Vector2(o, 0)
		var p1 := room.position + Vector2(o - 60, 60)
		if p0.x <= room.end.x and p1.x >= room.position.x:
			draw_line(p0, p1, Color(1, 1, 1, 0.16 * a), 6.0)
		o += 110.0
	draw_rect(room, Color(1, 1, 1, 0.6 * a), false, 2.0)

## Slots for `count` ceiling units spread evenly over the room: as many per row as
## fit across the width, extra rows further in. Row 0 hangs off the north wall.
func unit_slots(count: int) -> Array:
	var out: Array = []
	if count <= 0: return out
	var usz := _unit_size()
	var per_row := maxi(1, int(floor((room.size.x - 20.0) / (usz.x + 24.0))))
	var rows := ceili(float(count) / per_row)
	var row_h := room.size.y / rows
	var k := 0
	for r in rows:
		var in_row := mini(per_row, count - k)
		for c in in_row:
			var cx := room.position.x + (c + 0.5) * room.size.x / in_row
			var y := room.position.y + 4.0 + r * row_h
			out.append(Rect2(cx - usz.x * 0.5, y, usz.x, usz.y))
			k += 1
	return out

func _unit_size() -> Vector2:
	if _unit_tex: return _unit_tex.get_size() * UNIT_SCALE
	return Vector2(161, 47)

func _draw_units() -> void:
	var a := clampf(_roof_a, 0.18, 1.0)
	var slots := unit_slots(maxi(units, units_needed))
	for i in slots.size():
		var r: Rect2 = slots[i]
		if i < units:
			draw_rect(Rect2(r.position + Vector2(10, 34), r.size * Vector2(0.9, 0.6)), Color(0, 0, 0, 0.16 * a))
			if _unit_tex:
				draw_texture_rect(_unit_tex, r, false, Color(1, 1, 1, a))
			else:
				draw_rect(r, Color(0.86, 0.88, 0.9, a))
		else:
			# missing unit: dashed warm outline + "+" where it should hang
			var wc := Color(1.0, 0.62, 0.25, 0.9 * a)
			_dashed_rect(r.grow(-6), wc)
			var ctr := r.get_center()
			draw_line(ctr - Vector2(8, 0), ctr + Vector2(8, 0), wc, 2.0)
			draw_line(ctr - Vector2(0, 8), ctr + Vector2(0, 8), wc, 2.0)
	if units < units_needed:
		var msg := "Under-cooled: %d / %d cooling units" % [units, units_needed]
		var font := ThemeDB.fallback_font
		var fs := 13
		var ts := font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var at := Vector2(room.get_center().x - ts.x * 0.5, room.end.y - 34.0)
		draw_rect(Rect2(at - Vector2(6, ts.y - 2), ts + Vector2(12, 8)), Color(0.08, 0.05, 0.03, 0.75 * maxf(a, 0.6)))
		draw_string(font, at, msg, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.72, 0.38, maxf(a, 0.6)))

func _dashed_rect(r: Rect2, c: Color) -> void:
	var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]
	for i in 4:
		draw_dashed_line(pts[i], pts[i + 1], c, 2.0, 6.0)

# ── turned taproom view ───────────────────────────────────────────────────────
func _turned() -> bool:
	var tv := get_node_or_null("/root/TaproomView")
	return tv != null and bool(tv.get("turned"))

## Solid walk-in ceiling (insulated stainless panels, seams running east–west so they
## read as rows down the turned screen). Still ghosts while the player is inside.
func _draw_ceiling() -> void:
	var a := _roof_a
	draw_rect(room, Color(C_CAP.darkened(0.04), a))
	var y := room.position.y + SEAM
	while y < room.end.y - 2.0:
		draw_rect(Rect2(room.position.x, y, room.size.x, 1.0), Color(C_SEAM, a))
		draw_rect(Rect2(room.position.x, y + 1.0, room.size.x, 1.0), Color(1, 1, 1, 0.35 * a))
		y += SEAM
	# a soft shadow along the east edge (the side away from the camera) + rim
	draw_rect(Rect2(room.end.x - 6.0, room.position.y, 6.0, room.size.y), Color(0, 0, 0, 0.12 * a))
	draw_rect(room, Color(C_EDGE, a), false, 2.0)
	if units < units_needed:      # keep the warning readable: drawn upright on screen
		var tv := get_node_or_null("/root/TaproomView")
		var ang: float = float(tv.get("angle")) if tv else 0.0
		var msg := "Under-cooled: %d / %d cooling units" % [units, units_needed]
		var font := ThemeDB.fallback_font
		var fs := 13
		var ts := font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		draw_set_transform(room.get_center(), ang, Vector2.ONE)
		draw_rect(Rect2(Vector2(-ts.x * 0.5 - 6, -ts.y), ts + Vector2(12, 8)), Color(0.08, 0.05, 0.03, 0.75 * maxf(a, 0.6)))
		draw_string(font, Vector2(-ts.x * 0.5, 0), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.72, 0.38, maxf(a, 0.6)))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
