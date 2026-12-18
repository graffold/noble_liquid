# forest_mountains.gd — the MOUNTAIN RANGE west of the still (user 12-02: "the
# still on the east side of the mountains … pathways to walk up the
# mountains"). Spawned by forest_scene_controller.gd (node "MountainRange").
#
# A N-S range between the forest's entrance side and the still. The still's
# hollow (still_valley.gd) is tucked into its EAST flank, still enclosed by its
# own ridge — the cave + the rockfall ravine stay the only ways in. The ravine
# now runs right through the range and comes out at its west foot.
#
# The rock is solid, except where TRAILS climb it (switchbacks you walk up):
#   • the PASS over the north end — a slower way between the west and east
#     sides of the forest;
#   • a spur from the pass up to the NORTH LOOKOUT;
#   • a trail from the west foot up to the SOUTH LOOKOUT.
# Standing on a lookout, the view opens up (the camera pulls way back). Wild
# herbs + berries grow along the trails.
extends Node2D

## The range's outline (scene coords), the foot all the way round.
const OUTLINE: Array = [
	Vector2(900, 4400), Vector2(1080, 4365), Vector2(1300, 4395), Vector2(1425, 4465),
	Vector2(1390, 4700), Vector2(1300, 4950), Vector2(1265, 5250), Vector2(1295, 5550),
	Vector2(1360, 5780), Vector2(1400, 5905),
	Vector2(760, 5905), Vector2(820, 5660), Vector2(790, 5450), Vector2(830, 5200),
	Vector2(800, 4950), Vector2(845, 4700), Vector2(815, 4520),
]
## Trails up the mountain (walkable through the rock), each a polyline.
const TRAILS: Dictionary = {
	"pass": {"name": "the pass over the range",
		"path": [Vector2(735, 4560), Vector2(880, 4515), Vector2(960, 4600), Vector2(1060, 4520),
			Vector2(1150, 4565), Vector2(1250, 4500), Vector2(1360, 4560), Vector2(1480, 4525)]},
	"north": {"name": "the north lookout trail",
		"path": [Vector2(1150, 4565), Vector2(1080, 4640), Vector2(1150, 4700), Vector2(1000, 4760)]},
	"south": {"name": "the south lookout trail",
		"path": [Vector2(735, 5330), Vector2(870, 5380), Vector2(820, 5460), Vector2(910, 5520), Vector2(960, 5610)]},
}
const LOOKOUTS: Dictionary = {
	"north": {"name": "North lookout", "pos": Vector2(1000, 4760)},
	"south": {"name": "South lookout", "pos": Vector2(960, 5610)},
}
const TRAIL_HALF := 46.0          # half a trail's walkable width
const CELL := 20.0                # collision raster
const LOOKOUT_R := 80.0
const LOOKOUT_ZOOM := 0.32

var _cam_zoom_before: Vector2 = Vector2.ZERO
var _at_lookout: String = ""

static func polygon() -> PackedVector2Array:
	return PackedVector2Array(OUTLINE)

static func _dist_to_path(p: Vector2, path: Array) -> float:
	var best := INF
	for i in path.size() - 1:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, path[i], path[i + 1])))
	return best

static func on_trail(p: Vector2) -> bool:
	for k in TRAILS:
		if _dist_to_path(p, TRAILS[k]["path"]) < TRAIL_HALF:
			return true
	for k in LOOKOUTS:
		if p.distance_to(LOOKOUTS[k]["pos"]) < LOOKOUT_R:
			return true
	return false

static func _valley():
	return load("res://scripts/forest/still_valley.gd")

## Solid rock (in the range, not on a trail, not in the still's ravine)?
static func in_rock(p: Vector2) -> bool:
	if not Geometry2D.is_point_in_polygon(p, polygon()):
		return false
	return not on_trail(p) and not _valley().in_pass(p)

## Anywhere on the range (rock or trail) — nothing generated grows here.
static func on_range(p: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(p, polygon())

func _ready() -> void:
	name = "MountainRange"
	z_index = -1   # ground: the player walks over the trails
	var body := StaticBody2D.new()
	body.name = "RangeRock"
	add_child(body)
	# the rock, rasterised into rows of solid runs (trails + the ravine left open)
	var bb := Rect2(OUTLINE[0], Vector2.ZERO)
	for p in OUTLINE:
		bb = bb.expand(p)
	var y: float = bb.position.y
	while y < bb.end.y:
		var x: float = bb.position.x
		var run_start := -1.0
		while x <= bb.end.x + CELL:
			var solid: bool = x <= bb.end.x and in_rock(Vector2(x + CELL * 0.5, y + CELL * 0.5))
			if solid and run_start < 0.0:
				run_start = x
			elif not solid and run_start >= 0.0:
				var cs := CollisionShape2D.new()
				var sh := RectangleShape2D.new()
				sh.size = Vector2(x - run_start, CELL)
				cs.shape = sh
				cs.position = Vector2((run_start + x) * 0.5, y + CELL * 0.5)
				body.add_child(cs)
				run_start = -1.0
			x += CELL
		y += CELL
	queue_redraw()

func _process(_delta: float) -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if pl == null or not (pl is Node2D):
		return
	var here := ""
	for k in LOOKOUTS:
		if (pl as Node2D).global_position.distance_to(LOOKOUTS[k]["pos"]) < LOOKOUT_R:
			here = k
	if here == _at_lookout:
		return
	var cam := get_viewport().get_camera_2d()
	if here != "" and cam:
		_cam_zoom_before = cam.zoom
		var tw := create_tween()
		tw.tween_property(cam, "zoom", Vector2(LOOKOUT_ZOOM, LOOKOUT_ZOOM), 1.2)
		var gm = get_node_or_null("/root/GameManager")
		if gm:
			gm.show_toast("%s — the whole forest spread out below you." % String(LOOKOUTS[here]["name"]), 3.0)
	elif here == "" and cam and _cam_zoom_before != Vector2.ZERO:
		var tw2 := create_tween()
		tw2.tween_property(cam, "zoom", _cam_zoom_before, 0.8)
		_cam_zoom_before = Vector2.ZERO
	_at_lookout = here

func _draw() -> void:
	var poly := polygon()
	# elevation bands: the foot, then contours stepping in toward the ridge
	var cols := [Color(0.27, 0.26, 0.23), Color(0.33, 0.32, 0.28), Color(0.4, 0.39, 0.35), Color(0.48, 0.47, 0.43), Color(0.56, 0.55, 0.5)]
	var layers: Array = [poly]
	for i in range(1, cols.size()):
		var inset: Array = Geometry2D.offset_polygon(poly, -55.0 * i, Geometry2D.JOIN_ROUND)
		if inset.is_empty():
			break
		layers.append(inset[0])
	for i in layers.size():
		draw_colored_polygon(layers[i], cols[i])
	# snow-dusted ridge line down the middle
	var ridge := PackedVector2Array([Vector2(1080, 4420), Vector2(1060, 4800), Vector2(1030, 5200), Vector2(1060, 5600), Vector2(1080, 5860)])
	draw_polyline(ridge, Color(0.78, 0.78, 0.76, 0.55), 6.0)
	# pines on the lower slopes
	for i in 70:
		var h: float = float(abs(hash([i, 991])) % 10000) / 10000.0
		var h2: float = float(abs(hash([i, 992])) % 10000) / 10000.0
		var p := Vector2(lerpf(760.0, 1425.0, h), lerpf(4380.0, 5900.0, h2))
		if not Geometry2D.is_point_in_polygon(p, poly) or on_trail(p) or _valley().in_pass(p):
			continue
		if layers.size() > 2 and Geometry2D.is_point_in_polygon(p, layers[2]):
			continue   # only on the lower slopes
		var s: float = 13.0 + 9.0 * h
		draw_colored_polygon(PackedVector2Array([p + Vector2(0, -s * 1.6), p + Vector2(s * 0.7, s * 0.4), p + Vector2(-s * 0.7, s * 0.4)]), Color(0.13, 0.25, 0.14))
	# the trails: packed dirt switchbacks with stone steps
	for k in TRAILS:
		var path := PackedVector2Array(TRAILS[k]["path"])
		draw_polyline(path, Color(0.22, 0.18, 0.12), TRAIL_HALF * 2.0 - 6.0)
		draw_polyline(path, Color(0.47, 0.38, 0.25), TRAIL_HALF * 2.0 - 22.0)
		for i in path.size() - 1:
			var a: Vector2 = path[i]
			var b: Vector2 = path[i + 1]
			var dir: Vector2 = (b - a).normalized()
			var n := Vector2(-dir.y, dir.x)
			var steps: int = int(a.distance_to(b) / 34.0)
			for s2 in steps:
				var c: Vector2 = a.lerp(b, (float(s2) + 0.5) / float(maxi(steps, 1)))
				draw_line(c - n * 22.0, c + n * 22.0, Color(0.36, 0.3, 0.2), 3.0)
	# the lookouts: a flat rock top with a cairn
	var font := ThemeDB.fallback_font
	for k in LOOKOUTS:
		var lp: Vector2 = LOOKOUTS[k]["pos"]
		draw_circle(lp, LOOKOUT_R - 8.0, Color(0.6, 0.59, 0.54))
		draw_circle(lp, LOOKOUT_R - 22.0, Color(0.66, 0.65, 0.6))
		for c in 4:
			draw_circle(lp + Vector2(0, -6.0 * c), 11.0 - 2.0 * c, Color(0.5, 0.49, 0.45))
		draw_string(font, lp + Vector2(-48, -LOOKOUT_R + 4), String(LOOKOUTS[k]["name"]).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.95, 0.92, 0.8))
	var pass_sign: Vector2 = TRAILS["pass"]["path"][0]
	draw_string(font, pass_sign + Vector2(-60, -40), "PASS OVER THE RANGE →", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.95, 0.9, 0.7))
