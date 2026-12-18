# top_wall_cap.gd
# Fills the space ABOVE the brewery's top edge (user 12-08). While the Brew Day
# bar is up the camera may scroll a little past the room's top
# (main_scene.refresh_camera_top) so nothing hides under the bar; this paints
# that strip instead of leaving the grey void:
#   • above the building (core room + any north expansion) → the building's back
#     wall seen from above: brown brick courses, a light lip, a shadow onto the floor;
#   • OUTSIDE there is no wall (user: "it's showing a wall that is outside"):
#     above the patio lawn the grass simply carries on (same lawn tile, lined up
#     with the real lawn in taproom-room coords so there's no seam), and above the
#     taproom's east wall strip that wall's top runs on up in its flat colour.
# Sits behind everything (z -3) so upright top-wall art (glass sink, glass shelf,
# taps) still draws over it. Hidden in the turned taproom view, which has its own
# back-wall face (TaproomBackWall).
extends Node2D
class_name TopWallCap

## How far above the room it reaches (covers any zoom / bar stacking).
const REACH := 600.0
const BRICK_H := 10.0
const BRICK_W := 24.0

const WALL_FILL := Color(0.30, 0.24, 0.19)
const WALL_MORTAR := Color(0.22, 0.17, 0.13)
## = patio_area.gd's building-wall-top colour (the dark strip east of the taproom)
const WALLTOP_FILL := Color(0.24, 0.20, 0.17)
const LIP := Color(1, 1, 1, 0.10)
const SHADOW := Color(0, 0, 0, 0.35)
const LAWN_TEX := "res://assets/taproom/patio/floor/lawn.png"

## [[Rect2, kind]] — what the cap sits on. kind: "wall" (building), "lawn",
## or "fill" (anything else in view; only used where nothing else is).
var _bases: Array = []
var _key: String = ""
var _room: Node2D = null          # World/Taproom — the lawn's own coordinates
var _lawn_tex: Texture2D = null

static func ensure(main: Node) -> TopWallCap:
	var world := main.get_node_or_null("World")
	if world == null:
		return null
	var cap := world.get_node_or_null("TopWallCap") as TopWallCap
	if cap == null:
		cap = TopWallCap.new()
		cap.name = "TopWallCap"
		cap.z_index = -3
		cap.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		cap.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		world.add_child(cap)
		world.move_child(cap, 0)
	cap._room = main.get_node_or_null("World/Taproom") as Node2D
	return cap

## bases: Array of [Rect2, kind]. Redraws only when they change.
func set_bases(bases: Array) -> void:
	var k := str(bases)
	if k == _key:
		return
	_key = k
	_bases = bases
	queue_redraw()

func _process(_delta: float) -> void:
	var tv := get_node_or_null("/root/TaproomView")
	visible = not (tv != null and bool(tv.get("turned")))

func _draw() -> void:
	if _bases.is_empty():
		return
	# Column by column: the cap comes down to the TOP of whatever is highest there.
	var xs: Array = []
	for b in _bases:
		var r: Rect2 = b[0]
		xs.append(r.position.x)
		xs.append(r.end.x)
	xs.sort()
	var cols: Array = []   # [x0, x1, top_y, kind]
	for i in range(xs.size() - 1):
		var x0: float = xs[i]
		var x1: float = xs[i + 1]
		if x1 - x0 < 0.5:
			continue
		var mid: float = (x0 + x1) * 0.5
		var top := INF
		var kind := ""
		var fill_top := INF
		for b in _bases:
			var r: Rect2 = b[0]
			if mid < r.position.x or mid > r.end.x:
				continue
			if b[1] == "fill":
				fill_top = minf(fill_top, r.position.y)
			elif r.position.y < top:
				top = r.position.y
				kind = b[1]
		if top == INF and fill_top < INF:
			top = fill_top
			kind = "fill"
		if top < INF:
			if not cols.is_empty() and is_equal_approx(cols[-1][2], top) and cols[-1][3] == kind \
					and is_equal_approx(cols[-1][1], x0):
				cols[-1][1] = x1
			else:
				cols.append([x0, x1, top, kind])
	for c in cols:
		match String(c[3]):
			"wall": _draw_brick(c[0], c[1], c[2])
			"lawn": _draw_lawn(c[0], c[1], c[2])
			_: draw_rect(Rect2(c[0], c[2] - REACH, c[1] - c[0], REACH), WALLTOP_FILL, true)

## The building's back wall from above.
func _draw_brick(x0: float, x1: float, bottom: float) -> void:
	var top: float = bottom - REACH
	draw_rect(Rect2(x0, top, x1 - x0, REACH), WALL_FILL, true)
	# Courses counted up from the bottom edge so they line up along the room.
	var row := 0
	var y: float = bottom - BRICK_H
	while y > top:
		draw_line(Vector2(x0, y), Vector2(x1, y), WALL_MORTAR, 1.0)
		var off: float = BRICK_W * 0.5 if row % 2 == 1 else 0.0
		var x: float = floorf(x0 / BRICK_W) * BRICK_W + off
		while x < x1:
			if x > x0:
				draw_line(Vector2(x, y), Vector2(x, y + BRICK_H), WALL_MORTAR, 1.0)
			x += BRICK_W
		row += 1
		y -= BRICK_H
	# The lip (top edge of the wall) and its shadow falling onto the room.
	draw_rect(Rect2(x0, bottom - 3.0, x1 - x0, 2.0), LIP, true)
	draw_rect(Rect2(x0, bottom - 1.0, x1 - x0, 1.0), SHADOW, true)

## More of the patio lawn: same tile, UVs from the taproom room's coordinates
## exactly as patio_area.gd lays the real lawn (uv = room px × 2), so it's seamless.
func _draw_lawn(x0: float, x1: float, bottom: float) -> void:
	if _lawn_tex == null and ResourceLoader.exists(LAWN_TEX):
		_lawn_tex = load(LAWN_TEX)
	var pts := PackedVector2Array([Vector2(x0, bottom - REACH), Vector2(x1, bottom - REACH),
		Vector2(x1, bottom + 1.0), Vector2(x0, bottom + 1.0)])
	if _lawn_tex == null or _room == null or not is_instance_valid(_room):
		draw_colored_polygon(pts, Color(0.30, 0.45, 0.20))
		return
	var uvs := PackedVector2Array()
	for p in pts:
		uvs.append(_room.to_local(to_global(p)) * 2.0)
	# draw_colored_polygon UVs are 0..1 of the texture; the room UVs are in pixels.
	var ts: Vector2 = _lawn_tex.get_size()
	for i in uvs.size():
		uvs[i] = uvs[i] / ts
	draw_colored_polygon(pts, Color.WHITE, uvs, _lawn_tex)
