# still_valley.gd — the HOLLOW round the hidden still (user 11-25; reshaped
# 12-02: "the still sits in a hollow, mostly surrounded by mountain").
# Spawned by forest_scene_controller.gd at Moonshine.STILL_POS.
#
# A solid MOUNTAIN all round the still: from the hollow's cliff edge
# (Moonshine.VALLEY_RADIUS) out to an irregular outer foot (MOUNTAIN_OUTER ±,
# kept off the farm trail + the map's south edge). ONE narrow RAVINE cuts
# through it on the west (VALLEY_GAP_ANGLE). Its inner mouth is plugged by an
# old ROCKFALL grown over with brambles ("ValleyBrush", solid) — from the
# forest you can walk up the ravine to it, but it can only be cleared from the
# STILL SIDE (still_valley_gap.gd). The way in is the cave's back exit
# (cave_back_exit.gd, inside the hollow). Clearing the rockfall
# (MoonshineState.clear_valley_path) opens a real path — quicker, but now hikers
# can find the still.
extends Node2D

const MOUNTAIN_OUTER := 640.0      # the mountain's outer foot (± wobble)
const MOUNTAIN_WOBBLE := 70.0
const PASS_HALF := 70.0            # half the ravine's width
const PASS_LENGTH := 900.0         # from the still to the ravine's west mouth — through the whole range (forest_mountains.gd)
const TRAIL_KEEP := 110.0          # the mountain stops this far short of the farm trail
const MAP_BOTTOM := 5900.0         # …and of the forest's south edge
const CONTOUR_STEPS := 96

var _rocks: Array = []        # [{pos (local), r, shade}] for drawing (cliff-edge boulders)
var _brush_body: StaticBody2D = null
var _brush_col: CollisionShape2D = null
var _outline: PackedVector2Array = PackedVector2Array()   # the mountain (local coords), a C round the hollow

func _ms():
	return get_node_or_null("/root/MoonshineState")

static func _h(i: int, salt: int) -> float:
	return float(abs(hash([i, salt, 7741])) % 10000) / 10000.0

## Angle distance, wrapped to [0, PI].
static func _ang_dist(a: float, b: float) -> float:
	return absf(wrapf(a - b, -PI, PI))

static func _dist_to_path(p: Vector2, path: Array) -> float:
	var best := INF
	for i in path.size() - 1:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, path[i], path[i + 1])))
	return best

## The mountain's outer foot along angle `a` (from the still, scene coords' length).
static func outer_radius(a: float) -> float:
	# a lower, thinner ridge on the east; the bulk is west, where it runs into the range (forest_mountains.gd)
	var base: float = MOUNTAIN_OUTER - 90.0 - 120.0 * cos(a)
	var r: float = base + MOUNTAIN_WOBBLE * (0.75 - 0.25 * cos(a)) * (0.6 * sin(a * 3.0 + 0.7) + 0.4 * sin(a * 7.0 + 2.1))
	var trail: Array = Trails.TRAILS["farm"]["path"] if Trails.TRAILS.has("farm") else []
	var dir := Vector2(cos(a), sin(a))
	var rr := Moonshine.VALLEY_RADIUS + 60.0
	while rr < r:
		var p: Vector2 = Moonshine.STILL_POS + dir * rr
		if p.y > MAP_BOTTOM or (not trail.is_empty() and _dist_to_path(p, trail) < TRAIL_KEEP):
			break
		rr += 10.0
	return maxf(rr, Moonshine.VALLEY_RADIUS + 120.0)

## Is this scene point part of the mountain (solid rock, not the hollow or the ravine)?
static func in_mountain(p: Vector2) -> bool:
	var d: Vector2 = p - Moonshine.STILL_POS
	var r: float = d.length()
	if r < Moonshine.VALLEY_RADIUS - 20.0 or r > MOUNTAIN_OUTER + 120.0:
		return false
	var a: float = d.angle()
	if r > outer_radius(a):
		return false
	return not in_pass(p)

## Inside the ravine (the one way through the mountain)?
static func in_pass(p: Vector2) -> bool:
	var dir := Vector2(cos(Moonshine.VALLEY_GAP_ANGLE), sin(Moonshine.VALLEY_GAP_ANGLE))
	var d: Vector2 = p - Moonshine.STILL_POS
	var along: float = d.dot(dir)
	var across: float = absf(d.dot(Vector2(-dir.y, dir.x)))
	return along > 0.0 and along < PASS_LENGTH and across < PASS_HALF

## The mountain as one C-shaped polygon (local coords): outer foot round the
## long way, then the hollow's cliff edge back, the ravine left open.
static func mountain_polygon() -> PackedVector2Array:
	var g: float = Moonshine.VALLEY_GAP_ANGLE
	var r_in: float = Moonshine.VALLEY_RADIUS
	var half_in: float = asin(PASS_HALF / r_in)
	var half_o: float = asin(PASS_HALF / outer_radius(g))
	var pts := PackedVector2Array()
	for i in CONTOUR_STEPS + 1:
		# the outer foot, from just past the ravine all the way round
		var a: float = g + lerpf(half_o, TAU - half_o, float(i) / float(CONTOUR_STEPS))
		pts.append(Vector2(cos(a), sin(a)) * outer_radius(a))
	for i in CONTOUR_STEPS + 1:
		var t2: float = float(i) / float(CONTOUR_STEPS)
		var a2: float = g + lerpf(TAU - half_in, half_in, t2)
		pts.append(Vector2(cos(a2), sin(a2)) * r_in)
	return pts

## Boulders along the hollow's cliff edge (scene coords) — tests + art use it.
static func rock_positions() -> Array:
	var out: Array = []
	var step: float = (Moonshine.VALLEY_ROCK_R * 1.35) / Moonshine.VALLEY_RADIUS
	var n: int = int(ceil(TAU / step))
	for i in n:
		var a: float = TAU * float(i) / float(n)
		if _ang_dist(a, Moonshine.VALLEY_GAP_ANGLE) < Moonshine.VALLEY_GAP_HALF:
			continue
		out.append(Moonshine.STILL_POS + Vector2(cos(a), sin(a)) * Moonshine.VALLEY_RADIUS)
	return out

func _ready() -> void:
	name = "StillValley"
	position = Moonshine.STILL_POS
	z_index = -1   # ground: the player walks over it (forest_scene_controller.GROUND_Z)
	_outline = mountain_polygon()
	var rocks := StaticBody2D.new()
	rocks.name = "ValleyRocks"
	add_child(rocks)
	var poly := CollisionPolygon2D.new()
	poly.polygon = _outline
	rocks.add_child(poly)
	var i := 0
	for p in rock_positions():
		_rocks.append({"pos": p - Moonshine.STILL_POS, "r": Moonshine.VALLEY_ROCK_R * (1.0 + 0.35 * _h(i, 1)),
				"shade": 0.34 + 0.12 * _h(i, 2), "tilt": _h(i, 3)})
		i += 1
	# the rockfall + brambles plugging the ravine's inner mouth
	_brush_body = StaticBody2D.new()
	_brush_body.name = "ValleyBrush"
	_brush_col = CollisionShape2D.new()
	var bs := RectangleShape2D.new()
	bs.size = Vector2(90.0, 2.0 * PASS_HALF + 40.0)
	_brush_col.shape = bs
	_brush_body.position = Moonshine.valley_gap_pos() - Moonshine.STILL_POS
	_brush_body.rotation = Moonshine.VALLEY_GAP_ANGLE
	_brush_body.add_child(_brush_col)
	add_child(_brush_body)
	var gap := Area2D.new()
	gap.name = "ValleyGap"
	gap.set_script(load("res://scripts/forest/still_valley_gap.gd"))
	gap.position = Moonshine.valley_gap_pos() - Moonshine.STILL_POS
	add_child(gap)
	var ms = _ms()
	if ms:
		ms.changed.connect(_sync)
	_sync()

func is_open() -> bool:
	var ms = _ms()
	return ms != null and bool(ms.valley_opened)

func _sync() -> void:
	if _brush_col:
		_brush_col.set_deferred("disabled", is_open())
	queue_redraw()

## A copy of the outline pulled toward the ridge line (0 = foot, 1 = ridge).
func _band(k: float) -> PackedVector2Array:
	var n: int = CONTOUR_STEPS + 1
	var out := PackedVector2Array()
	for i in n:
		var o: Vector2 = _outline[i]
		var inner: Vector2 = _outline[2 * n - 1 - i]
		var ridge: Vector2 = inner.lerp(o, 0.45)
		out.append(o.lerp(ridge, k))
	for i in n:
		var inner2: Vector2 = _outline[n + i]
		var o2: Vector2 = _outline[n - 1 - i]
		var ridge2: Vector2 = inner2.lerp(o2, 0.45)
		out.append(inner2.lerp(ridge2, k))
	return out

func _draw() -> void:
	var gp: Vector2 = Moonshine.valley_gap_pos() - Moonshine.STILL_POS
	var out_dir := Vector2(cos(Moonshine.VALLEY_GAP_ANGLE), sin(Moonshine.VALLEY_GAP_ANGLE))
	var tang := Vector2(-out_dir.y, out_dir.x)
	# the ravine floor: loose gravel between the walls, out to the forest
	var r_out: float = PASS_LENGTH
	draw_colored_polygon(PackedVector2Array([gp + tang * PASS_HALF, gp + out_dir * (r_out - Moonshine.VALLEY_RADIUS) + tang * PASS_HALF,
			gp + out_dir * (r_out - Moonshine.VALLEY_RADIUS) - tang * PASS_HALF, gp - tang * PASS_HALF]), Color(0.36, 0.33, 0.28))
	for k in 14:
		draw_circle(gp + out_dir * (20.0 + 22.0 * k) + tang * (lerpf(-50.0, 50.0, _h(k, 21))), 5.0 + 3.0 * _h(k, 22), Color(0.46, 0.44, 0.4))
	# the mountain: dark foot, lighter slopes, a pale ridge — then the cliff edge
	if _outline.size() > 3:
		draw_colored_polygon(_outline, Color(0.27, 0.26, 0.23))
		draw_colored_polygon(_band(0.35), Color(0.34, 0.33, 0.29))
		draw_colored_polygon(_band(0.7), Color(0.42, 0.41, 0.37))
		draw_colored_polygon(_band(0.92), Color(0.52, 0.51, 0.47))
		# pines clinging to the lower slopes
		var n: int = CONTOUR_STEPS + 1
		for i in range(0, n, 3):
			var o: Vector2 = _outline[i]
			var inner: Vector2 = _outline[2 * n - 1 - i]
			var p: Vector2 = o.lerp(inner, 0.12 + 0.18 * _h(i, 31))
			if _h(i, 32) < 0.6:
				var s: float = 14.0 + 10.0 * _h(i, 33)
				draw_colored_polygon(PackedVector2Array([p + Vector2(0, -s * 1.6), p + Vector2(s * 0.7, s * 0.4), p + Vector2(-s * 0.7, s * 0.4)]), Color(0.13, 0.25, 0.14))
		# the hollow's cliff edge: a hard shadow line all round the inside
		var rim := PackedVector2Array()
		for i in n:
			rim.append(_outline[n + i])
		draw_polyline(rim, Color(0.12, 0.11, 0.1), 10.0)
		draw_polyline(rim, Color(0.6, 0.58, 0.52, 0.5), 2.0)
	# cliff-edge boulders
	for r in _rocks:
		var bp: Vector2 = r.pos
		var rad: float = r.r * 0.7
		var sh: float = r.shade
		draw_circle(bp + Vector2(5, 8), rad, Color(0.1, 0.1, 0.08, 0.45))
		draw_circle(bp, rad, Color(sh * 0.85, sh * 0.85, sh * 0.8))
		draw_circle(bp + Vector2(-rad * 0.3, -rad * 0.35), rad * 0.3, Color(sh + 0.15, sh + 0.15, sh + 0.13))
		if float(r.tilt) > 0.6:
			draw_circle(bp + Vector2(rad * 0.3, -rad * 0.45), rad * 0.3, Color(0.28, 0.42, 0.2))
	# the ravine's inner mouth
	if is_open():
		draw_line(gp - out_dir * 140.0, gp + out_dir * (r_out - Moonshine.VALLEY_RADIUS), Color(0.42, 0.33, 0.2), 60.0)
		draw_line(gp - out_dir * 140.0, gp + out_dir * (r_out - Moonshine.VALLEY_RADIUS), Color(0.5, 0.4, 0.25), 36.0)
		for k in 6:   # the rockfall, rolled to the sides
			var s2: float = -1.0 if k % 2 == 0 else 1.0
			draw_circle(gp + tang * s2 * (PASS_HALF - 12.0) + out_dir * (k * 30.0 - 40.0), 12.0, Color(0.45, 0.44, 0.4))
	else:
		# an old rockfall, grown over with brambles (cleared only from the still side)
		for k in 9:
			var t: float = lerpf(-PASS_HALF, PASS_HALF, _h(k, 41))
			var c: Vector2 = gp + tang * t + out_dir * lerpf(-20.0, 25.0, _h(k, 42))
			var rr: float = 22.0 + 10.0 * _h(k, 43)
			draw_circle(c + Vector2(4, 6), rr, Color(0.08, 0.08, 0.06, 0.5))
			draw_circle(c, rr, Color(0.44, 0.43, 0.39))
			draw_circle(c + Vector2(-rr * 0.3, -rr * 0.3), rr * 0.4, Color(0.56, 0.55, 0.5))
		for k in 16:
			var t2: float = lerpf(-PASS_HALF - 10.0, PASS_HALF + 10.0, _h(k, 11))
			var c2: Vector2 = gp + tang * t2 + out_dir * lerpf(-35.0, 35.0, _h(k, 12))
			var rb: float = 14.0 + 8.0 * _h(k, 14)
			draw_circle(c2, rb, Color(0.17, 0.27, 0.09, 0.9))
			draw_circle(c2 + Vector2(-rb * 0.25, -rb * 0.3), rb * 0.55, Color(0.27, 0.4, 0.14))
			if k % 3 == 0:
				draw_circle(c2 + Vector2(rb * 0.3, -rb * 0.1), 3.0, Color(0.55, 0.12, 0.15))
