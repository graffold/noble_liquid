# water_pipes.gd — the pipes from the forest springs, along your paths to the brewery
# (user 12-23: "I want players to see the pipes … easy for player to know which water
# source it is"). Each water has its own paint (Trails.PIPE_PAINT), arrows showing the
# way it flows, and a sign with its name and symbol every so often. Pipes on the same
# path run side by side, each keeping to its own lane.
# Also draws the marker for a path you're laying out, and the way it would go.
extends Node2D

const Sprites := preload("res://scripts/forest/forest_water_sprites.gd")
const Router := preload("res://scripts/forest/path_router.gd")
const LANE := {"round": 21.0, "soft": -21.0, "gypsum": 34.0}   # px to the side of the path's middle
const PIPE_W := 17.0
const PUMP_AT := Vector2(-100, 12)       # from the spring (water_spring.gd draws the pump there)
const SIGN_EVERY := 620.0
const SIGN_FIRST := {"round": 150.0, "soft": 250.0, "gypsum": 350.0}   # from the brewery end, so they don't stack up
const SIGN_OUT := 46.0
const WALL_X := 84.0                 # the brewery side of the forest
const DOOR_GAP := 48.0               # px the pipes keep off the door
const PREVIEW_TICK := 0.35
const PREVIEW_WALKING := 1000.0       # a longer way than this is only worked out once you stop (it takes a moment)

var _drawn := ""
var _preview := PackedVector2Array()
var _preview_ok := false
var _preview_t := 0.0
var _preview_at := Vector2.INF
var _was_at := Vector2.INF
var _signs: Array = []               # [{key, pos}]

func _ts():
	return get_node_or_null("/root/TrailState")

func _ready() -> void:
	name = "WaterPipes"
	z_index = -1   # ground: the player walks over them
	var ts = _ts()
	if ts:
		ts.changed.connect(refresh)
	refresh()

func refresh() -> void:
	var ts = _ts()
	_preview_at = Vector2.INF
	queue_redraw()
	var key := str(hash(ts.pipe_routes)) if ts else ""
	if key == _drawn:
		return
	_drawn = key
	_signs.clear()
	for c in get_children():
		remove_child(c)
		c.queue_free()
	var trees: Array = Router.obstacles()
	for w in Trails.SPRINGS:
		if ts.pipe_routes.has(w):
			_lay(str(w), Trails.unpack_points(ts.pipe_routes[w]), trees)

## The pipe's own line: out of the pump, then along its lane beside the path.
static func pipe_line(w: String, route: PackedVector2Array) -> PackedVector2Array:
	if route.size() < 2:
		return PackedVector2Array()
	var art := TrailArt.new()
	art.points = Array(route)
	var out: PackedVector2Array = art._offset(LANE[w])
	art.free()
	# start where the path passes the pump, not at its very end
	var pump: Vector2 = (Trails.SPRINGS[w].pos as Vector2) + PUMP_AT
	var from := 0
	for i in mini(out.size() - 2, 16):
		if absf(out[i].x - pump.x) + out[i].distance_to(pump) * 0.3 < absf(out[from].x - pump.x) + out[from].distance_to(pump) * 0.3:
			from = i
	out = out.slice(from)
	if out[0].y > pump.y + 20.0 and absf(out[0].x - pump.x) > 12.0:
		out.insert(0, Vector2(pump.x, out[0].y))
	out.insert(0, pump)
	# …and at the brewery end into the wall beside the door: lanes to the south go under it, north over it
	var door := Trails.FOREST_EXIT
	if LANE[w] > 0.0:
		out.append(Vector2(out[out.size() - 1].x, door.y + LANE[w] + DOOR_GAP * 0.5))
	else:
		while out.size() > 3 and out[out.size() - 1].distance_to(door) < DOOR_GAP - LANE[w]:
			out.remove_at(out.size() - 1)
	out.append(Vector2(WALL_X, out[out.size() - 1].y))
	return out

func _lay(w: String, route: PackedVector2Array, trees: Array) -> void:
	var line := pipe_line(w, route)
	if line.size() < 2:
		return
	var shade := Line2D.new()
	shade.name = "PipeShade_%s" % w
	shade.points = line
	shade.position = Vector2(3, 4)
	shade.width = 12.0
	shade.default_color = Color(0.05, 0.08, 0.05, 0.3)
	shade.joint_mode = Line2D.LINE_JOINT_ROUND
	shade.show_behind_parent = true
	add_child(shade)
	var pipe := Line2D.new()
	pipe.name = "Pipe_%s" % w
	pipe.points = line
	pipe.width = PIPE_W
	pipe.texture = Sprites.tex("pipe_" + w)
	pipe.texture_mode = Line2D.LINE_TEXTURE_TILE
	pipe.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	pipe.joint_mode = Line2D.LINE_JOINT_ROUND
	pipe.show_behind_parent = true
	add_child(pipe)
	# signs, counted from the brewery end
	var next: float = SIGN_FIRST[w]
	var gone := 0.0
	for i in range(route.size() - 1, 0, -1):
		var seg := route[i].distance_to(route[i - 1])
		gone += seg
		if gone < next or seg < 0.1:
			continue
		var side := (route[i] - route[i - 1]).normalized().orthogonal() * signf(LANE[w])
		var at := route[i] + side * SIGN_OUT + Vector2(side.x * 36.0, maxf(side.y, 0.0) * 50.0)
		if _sign_fits(at, trees):
			_signs.append({"key": "tag_" + w, "pos": at})
			next = gone + SIGN_EVERY

func _sign_fits(at: Vector2, trees: Array) -> bool:
	var board := Rect2(at + Vector2(-36, -48), Vector2(72, 52))
	for s in _signs:
		if (s.pos as Vector2).distance_to(at) < 90.0:
			return false
	for o in trees:
		if o.has("rect") and (o.rect as Rect2).grow(12.0).intersects(board):
			return false
	return not ForestGround.water_near(at, 20.0)

func _process(delta: float) -> void:
	var ts = _ts()
	if ts == null or ts.path_marker == Vector2.INF:
		if not _preview.is_empty():
			_preview = PackedVector2Array()
			queue_redraw()
		return
	_preview_t -= delta
	var player := get_parent().get_node_or_null("Player") as Node2D
	if _preview_t > 0.0 or player == null or player.global_position.distance_to(_preview_at) < 24.0:
		return
	_preview_t = PREVIEW_TICK
	var walking := player.global_position.distance_to(_was_at) > 2.0
	_was_at = player.global_position
	if walking and _was_at.distance_to(ts.path_marker) > PREVIEW_WALKING:
		return
	_preview_at = player.global_position
	var plan: Dictionary = ts.plan_path_from_marker(_preview_at)
	_preview = plan.get("pts", PackedVector2Array())
	_preview_ok = str(plan.why) == ""
	queue_redraw()

func _draw() -> void:
	for s in _signs:
		Sprites.draw(self, s.key, s.pos)
	var ts = _ts()
	if ts == null or ts.path_marker == Vector2.INF:
		return
	var col := Color(1.0, 0.9, 0.55, 0.9) if _preview_ok else Color(0.95, 0.5, 0.4, 0.9)
	for p in _preview:
		draw_circle(p, 5.0, Color(0.1, 0.08, 0.04, 0.45))
		draw_circle(p, 3.5, col)
	Sprites.draw(self, "stake", ts.path_marker)
