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

var _rocks: Array = []        # [{pos (local), r}] for drawing (cliff-edge boulders)
var _brush_body: StaticBody2D = null
var _brush_col: CollisionShape2D = null
var _path: Line2D = null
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
		_rocks.append({"pos": p - Moonshine.STILL_POS, "r": Moonshine.VALLEY_ROCK_R * (1.0 + 0.35 * _h(i, 1))})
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
	# the way in once it's cleared: a beaten path down the ravine
	var out_dir := Vector2(cos(Moonshine.VALLEY_GAP_ANGLE), sin(Moonshine.VALLEY_GAP_ANGLE))
	_path = TrailArt.strip_line("singletrack", PackedVector2Array([out_dir * (Moonshine.VALLEY_RADIUS - 150.0), out_dir * (PASS_LENGTH + 20.0)]))
	if _path:
		add_child(_path)
	_sync()

func is_open() -> bool:
	var ms = _ms()
	return ms != null and bool(ms.valley_opened)

func _sync() -> void:
	if _brush_col:
		_brush_col.set_deferred("disabled", is_open())
	if _path:
		_path.visible = is_open()
	queue_redraw()

const TUFT := Color(0.5, 0.62, 0.38)   # the baked grass is near-white

## The rock itself is in the range's picture (forest_mountains.gd); this adds the
## boulders round the hollow's edge and whatever is in the ravine's mouth.
func _draw() -> void:
	ForestGround.art_load()
	var gp: Vector2 = Moonshine.valley_gap_pos() - Moonshine.STILL_POS
	var out_dir := Vector2(cos(Moonshine.VALLEY_GAP_ANGLE), sin(Moonshine.VALLEY_GAP_ANGLE))
	var tang := Vector2(-out_dir.y, out_dir.x)
	var items: Array = []   # [pos, sprite, scale, tint?]
	for i in _rocks.size():
		var r: Dictionary = _rocks[i]
		items.append([r.pos, "rock_b_%d" % (i % 4), float(r.r) / 50.0])
	for side in [-1.0, 1.0]:   # loose rock at the ravine's far mouth
		for k in 5:
			items.append([out_dir * (PASS_LENGTH - 40.0 + 24.0 * k) + tang * side * (PASS_HALF - 14.0 * _h(k, 51)), "rock_s_%d" % (k % 6), 1.0 + 0.6 * _h(k, 52)])
	for k in 34:   # grass and a few ferns, thicker round the edge
		var at := Vector2.from_angle(k * 2.39996) * lerpf(150.0, Moonshine.VALLEY_RADIUS - 62.0, sqrt(_h(k, 61)))
		if absf(at.y) < PASS_HALF and at.x < 0.0:
			continue
		var tuft: bool = k % 5 != 0
		if tuft or ForestGround._season() != 0:
			items.append([at, ("grass_s_%d" if tuft else "fern_%d") % (k % 3), 0.9 + 0.3 * _h(k, 62), TUFT if tuft else Color.WHITE])
	if is_open():
		for k in 8:   # the rockfall, rolled to the sides
			var s2: float = -1.0 if k % 2 == 0 else 1.0
			items.append([gp + tang * s2 * (PASS_HALF - 6.0) + out_dir * (k * 26.0 - 50.0), "rock_s_%d" % (k % 6), 1.1 + 0.5 * _h(k, 43)])
	else:
		# an old rockfall, grown over with brambles (cleared only from the still side)
		for k in 9:
			items.append([gp + tang * lerpf(-PASS_HALF, PASS_HALF, (k + 0.5) / 9.0) + out_dir * lerpf(-20.0, 25.0, _h(k, 42)),
					"rock_b_%d" % (k % 4), 0.8 + 0.4 * _h(k, 43)])
		for k in 9:
			items.append([gp + tang * lerpf(-PASS_HALF, PASS_HALF, _h(k, 11)) + out_dir * lerpf(-35.0, 35.0, _h(k, 12)),
					"bramble_%d" % (k % 3), 0.55 + 0.25 * _h(k, 14)])
	items.sort_custom(func(a, b): return a[0].y < b[0].y)
	for it in items:
		ForestGround._sprite(self, it[1], it[0], it[3] if it.size() > 3 else Color.WHITE, it[2])
