# path_router.gd — finds the way for a path you build in the forest (user 12-23:
# "build path anywhere … go to the water source … around a tree not through it").
#
# The forest as a 20 px grid (AStarGrid2D). Blocked: every tree (standing or stump, it
# grows back), bush and rock with room for the path AND the pipes beside it, brambles,
# the mountains, the pond, the spring pumps' corner. Costly: under a tree's leaves, and
# creek water (so a path crosses the short way, where it gets a footbridge). Cheap: a
# path you've already built. The forest scene sets `world`; without it (tests, other
# scenes) only the lie of the land counts.
# Load it by path (no class_name): works before the editor has rescanned class names.
extends RefCounted

const CELL := 20.0
const COLS := 489
const ROWS := 300
const EDGE_MIN := Vector2(130.0, 130.0)
const EDGE_MAX := Vector2(9650.0, 5870.0)
const CLEAR := 48.0              # px from anything solid to the middle of the path
const CLEAR_TIGHT := 28.0        # …when there's no roomier way
const BUSH_CLEAR := 34.0
const W_PATH := 1.0
const W_GROUND := 2.0
const W_LEAVES := 14.0
const W_BROOK := 30.0
const W_DEEP := 50.0
const LEAVES_AT := Vector2(0, -56)   # a tree's leaves, from its trunk
const LEAVES_R := 100.0
const PULL_MAX := 480.0          # longest straight pull
const STEP := 60.0
const SPACING := 30.0            # px between the finished path's points

static var world: Node2D = null
static var _grids: Dictionary = {}   # clearance → AStarGrid2D

## Trees, creeks, crossings or your paths changed: look again next time.
static func forget() -> void:
	_grids.clear()

static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(clampi(floori(p.x / CELL), 0, COLS - 1), clampi(floori(p.y / CELL), 0, ROWS - 1))

static func _center(c: Vector2i) -> Vector2:
	return Vector2((c.x + 0.5) * CELL, (c.y + 0.5) * CELL)

static func _region(r: Rect2) -> Rect2i:
	var a := _cell(r.position)
	return Rect2i(a, _cell(r.end) - a + Vector2i.ONE)

## Solid things in the forest: [{rect, tree, bush}].
static func obstacles(w: Node2D = world) -> Array:
	var out: Array = []
	if w == null or not is_instance_valid(w):
		return out
	for n in w.get_children():
		if n.is_queued_for_deletion() or not (n is Node2D) or n is CharacterBody2D or n is ForestGround or str(n.name).begins_with("Wall"):
			continue
		if n is ForageNode:
			out.append({"rect": Rect2((n as Node2D).global_position, Vector2.ZERO), "tree": false, "bush": true})
			continue
		_solids(n, n is TreeNode, out)
	return out

static func _solids(n: Node, tree: bool, out: Array) -> void:
	if n is CharacterBody2D:
		return
	if n is StaticBody2D:
		for c in n.get_children():
			if c is CollisionShape2D and c.shape:
				out.append({"rect": c.global_transform * c.shape.get_rect(), "tree": tree, "bush": false})
			elif c is CollisionPolygon2D:
				out.append({"poly": c.global_transform * c.polygon, "tree": false, "bush": false})
		return
	for c in n.get_children():
		_solids(c, tree, out)

static func _grid(clear: float) -> AStarGrid2D:
	if _grids.has(clear):
		return _grids[clear]
	ForestGround.ensure_built()
	var g := AStarGrid2D.new()
	g.region = Rect2i(0, 0, COLS, ROWS)
	g.cell_size = Vector2(CELL, CELL)
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	g.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.update()
	g.fill_weight_scale_region(g.region, W_GROUND)
	var obs := obstacles()
	for o in obs:
		if o.tree:
			var at: Vector2 = (o.rect as Rect2).get_center() + LEAVES_AT
			var rr := _region(Rect2(at, Vector2.ZERO).grow(LEAVES_R))
			for x in range(rr.position.x, rr.end.x):
				for y in range(rr.position.y, rr.end.y):
					if _center(Vector2i(x, y)).distance_to(at) < LEAVES_R:
						g.set_point_weight_scale(Vector2i(x, y), W_LEAVES)
	var ts = ForestGround._node("/root/TrailState")
	if ts:
		for b in ts.built_paths:
			for p in Trails.unpack_points(b.pts):
				g.set_point_weight_scale(_cell(p), W_PATH)
	var bridges: Array = []
	for c in ForestGround.crossings():
		if str(c.kind) == "bridge":
			bridges.append(c)
	for k in ForestGround._water:
		var p := ForestGround._wcenter(k)
		var c := _cell(p)
		if absf(p.x - ForestGround.POND.c.x) < ForestGround.POND.rx + 40.0 and absf(p.y - ForestGround.POND.c.y) < ForestGround.POND.ry + 40.0:
			g.set_point_solid(c)
			continue
		var w := W_BROOK if int(ForestGround._water[k]) == ForestGround.BROOK else W_DEEP
		for b in bridges:
			if (b.pos as Vector2).distance_to(p) < 130.0 and absf((p - (b.pos as Vector2)).dot(b.tan)) < 14.0:
				w = W_GROUND
		g.set_point_weight_scale(c, w)
	for cy in ForestGround.ROWS:
		for cx in ForestGround.COLS:
			if ForestGround.ground_at_cell(Vector2i(cx, cy)) == ForestGround.G.THICKET:
				g.fill_solid_region(_region(Rect2(cx * ForestGround.GCELL, cy * ForestGround.GCELL, ForestGround.GCELL - 1.0, ForestGround.GCELL - 1.0)).intersection(g.region))
	for o in obs:
		if o.has("poly"):
			_solid_poly(g, o.poly, clear)
		else:
			g.fill_solid_region(_region((o.rect as Rect2).grow(BUSH_CLEAR if o.bush else clear)).intersection(g.region))
	if obs.is_empty():
		_solid_poly(g, load("res://scripts/forest/forest_mountains.gd").polygon(), clear)
	for w in Trails.SPRINGS:   # the pump, its battery and the solar panel stand here
		g.fill_solid_region(_region(Rect2((Trails.SPRINGS[w].pos as Vector2) + Vector2(-210, -80), Vector2(250, 120))))
	var lo := _cell(EDGE_MIN)
	var hi := _cell(EDGE_MAX)
	g.fill_solid_region(Rect2i(0, 0, lo.x, ROWS))
	g.fill_solid_region(Rect2i(hi.x + 1, 0, COLS - hi.x - 1, ROWS))
	g.fill_solid_region(Rect2i(0, 0, COLS, lo.y))
	g.fill_solid_region(Rect2i(0, hi.y + 1, COLS, ROWS - hi.y - 1))
	_grids[clear] = g
	return g

static func _solid_poly(g: AStarGrid2D, poly: PackedVector2Array, clear: float) -> void:
	for grown in Geometry2D.offset_polygon(poly, clear):
		var bb := Rect2(grown[0], Vector2.ZERO)
		for p in grown:
			bb = bb.expand(p)
		var r := _region(bb)
		for x in range(r.position.x, r.end.x):
			for y in range(r.position.y, r.end.y):
				if Geometry2D.is_point_in_polygon(_center(Vector2i(x, y)), grown):
					g.set_point_solid(Vector2i(x, y))

## The nearest open cell to `p` (within ~10 cells), or (-1,-1).
static func _open_near(g: AStarGrid2D, p: Vector2) -> Vector2i:
	var c := _cell(p)
	var best := Vector2i(-1, -1)
	var bd := INF
	for r in 11:
		for x in range(-r, r + 1):
			for y in range(-r, r + 1):
				if maxi(absi(x), absi(y)) != r:
					continue
				var n := c + Vector2i(x, y)
				if g.is_in_boundsv(n) and not g.is_point_solid(n) and _center(n).distance_to(p) < bd:
					bd = _center(n).distance_to(p)
					best = n
		if best.x >= 0:
			break
	return best

## The way from `a` to `b`: evenly spaced points, or empty if there's no way through.
static func route(a: Vector2, b: Vector2) -> PackedVector2Array:
	for clear in [CLEAR, CLEAR_TIGHT]:
		var g := _grid(clear)
		var ca := _open_near(g, a)
		var cb := _open_near(g, b)
		if ca.x < 0 or cb.x < 0:
			continue
		var ids := g.get_id_path(ca, cb)
		if not ids.is_empty():
			return _smooth(_pull(g, ids))
	return PackedVector2Array()

## Straighten the grid's steps wherever the straight line is just as clear.
static func _pull(g: AStarGrid2D, ids: Array[Vector2i]) -> PackedVector2Array:
	var out := PackedVector2Array([_center(ids[0])])
	var i := 0
	while i < ids.size() - 1:
		var j := i + 1
		var k := j
		while k < ids.size() and _center(ids[i]).distance_to(_center(ids[k])) <= PULL_MAX and _straight(g, _center(ids[i]), _center(ids[k])):
			j = k
			k += 1
		out.append(_center(ids[j]))
		i = j
	return out

static func _straight(g: AStarGrid2D, a: Vector2, b: Vector2) -> bool:
	var n := int(ceil(a.distance_to(b) / (CELL * 0.4)))
	for i in n + 1:
		var c := _cell(a.lerp(b, float(i) / maxf(n, 1)))
		if g.is_point_solid(c) or g.get_point_weight_scale(c) > W_GROUND:
			return false
	return true

static func _smooth(pts: PackedVector2Array) -> PackedVector2Array:
	var a := resample(pts, STEP)
	for it in 2:
		if a.size() < 3:
			break
		var b := PackedVector2Array([a[0]])
		for i in a.size() - 1:
			b.append(a[i].lerp(a[i + 1], 0.25))
			b.append(a[i].lerp(a[i + 1], 0.75))
		b.append(a[a.size() - 1])
		a = b
	return resample(a, SPACING)

## The same line with a point about every `step` px (corners kept).
static func resample(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	if pts.size() < 2:
		return pts
	var out := PackedVector2Array([pts[0]])
	for i in pts.size() - 1:
		var d := pts[i].distance_to(pts[i + 1])
		if d < step * 0.5 and i < pts.size() - 2 and out[out.size() - 1].distance_to(pts[i + 1]) < step * 0.75:
			continue
		var from := out[out.size() - 1]
		var n := maxi(1, int(ceil(from.distance_to(pts[i + 1]) / step)))
		for j in range(1, n + 1):
			out.append(from.lerp(pts[i + 1], float(j) / n))
	return out
