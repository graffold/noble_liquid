# EMPTY SPACE BOT (user 2026-11-02: "find empty spaces and make them feel less empty"):
#   Godot --path . -s res://tools/empty_space_bot.gd             measure + WRITE a fill plan (NOT headless:
#   Godot --path . -s res://tools/empty_space_bot.gd -- check    measure only   headless MultiMeshes report every
#   instance at the origin, so trees / houses / props would be invisible to the bot)
# Rasterizes (4 m) everything standing in The Heights driving zone — roads + lots, buildings, houses, trees, lamps,
# rocks, district blocks, drapes (fields, farm, courts, park) — measures how far every patch of ground inside the
# tight edge is from anything, and finds the EMPTY pockets (>= EMPTY_M from anything). Map -> bot_reports/
# empty_space.png (pink = empty), report -> bot_reports/empty_space.md.
# Fill: plans clusters in each pocket — groves, shrub + flower meadows, rock groups, and picnic / bench spots near
# a road — written to data/campus/empty_fill.json, which heights_campus.gd builds (_build_empty_fill).
extends SceneTree

const CELL := 4.0
const EMPTY_M := 18.0                  # where a lawn starts to feel bare from the car (30 m left only 2% once trees counted)
const FILL := "res://data/campus/empty_fill.json"
const PNG := "res://bot_reports/empty_space.png"
const REPORT := "res://bot_reports/empty_space.md"
var _s = null
var _f := 0
var x0 := 0.0
var z0 := 0.0
var W := 0
var H := 0
var inside := PackedByteArray()
var occ := PackedByteArray()      # 1 = something stands here
var road := PackedByteArray()     # 1 = road / lot
var _rng := RandomNumberGenerator.new()

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_s)

func _idx(p: Vector2) -> int:
	var i := int((p.x - x0) / CELL)
	var j := int((p.y - z0) / CELL)
	if i < 0 or j < 0 or i >= W or j >= H: return -1
	return j * W + i

func _c(k: int) -> Vector2:
	return Vector2(x0 + (k % W + 0.5) * CELL, z0 + (k / W + 0.5) * CELL)

func _disc(arr: PackedByteArray, p: Vector2, r: float) -> void:
	var n := int(ceil(r / CELL))
	var k0 := _idx(p)
	if k0 < 0: return
	for dj in range(-n, n + 1):
		for di in range(-n, n + 1):
			var k := k0 + dj * W + di
			if k >= 0 and k < W * H and _c(k).distance_to(p) <= r + CELL * 0.5:
				arr[k] = 1

func _poly(arr: PackedByteArray, poly: PackedVector2Array) -> void:
	var lo := poly[0]
	var hi := poly[0]
	for p in poly:
		lo = lo.min(p); hi = hi.max(p)
	var ck := _idx((lo + hi) * 0.5)                        # always the square it stands in (small props fell between grid points)
	if ck >= 0: arr[ck] = 1
	if (hi - lo).length() < CELL:
		_disc(arr, (lo + hi) * 0.5, CELL * 0.5)
		return
	for j in range(int((lo.y - z0) / CELL), int((hi.y - z0) / CELL) + 1):
		for i in range(int((lo.x - x0) / CELL), int((hi.x - x0) / CELL) + 1):
			if i < 0 or j < 0 or i >= W or j >= H: continue
			if Geometry2D.is_point_in_polygon(_c(j * W + i), poly):
				arr[j * W + i] = 1

func _line(arr: PackedByteArray, a: Vector2, b: Vector2, hw: float) -> void:
	var L := a.distance_to(b)
	var t := 0.0
	while t <= L:
		_disc(arr, a.lerp(b, t / maxf(L, 0.01)), hw)
		t += CELL

func _tris(mi: MeshInstance3D) -> void:
	var m : Mesh = mi.mesh
	var xf : Transform3D = mi.global_transform
	for si in m.get_surface_count():
		var arr : Array = m.surface_get_arrays(si)
		var v : PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ix = arr[Mesh.ARRAY_INDEX]
		var n : int = ix.size() if ix != null and ix.size() > 0 else v.size()
		for t in range(0, n, 3):
			var tri := PackedVector2Array()
			for q in 3:
				var vi : int = ix[t + q] if ix != null and ix.size() > 0 else t + q
				var w : Vector3 = xf * v[vi]
				tri.append(Vector2(w.x, w.z))
			_poly(occ, tri)

func _process(_d: float) -> bool:
	_f += 1
	if _f < 4: return false
	var check := "check" in OS.get_cmdline_user_args()
	_rng.seed = 4242
	var edge : Array = _s._plan.get("edge", [])
	var loops : Array = []
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for loop in edge:
		var pl := PackedVector2Array()
		for p in loop:
			pl.append(Vector2(p[0], p[1])); lo = lo.min(pl[-1]); hi = hi.max(pl[-1])
		loops.append(pl)
	loops.sort_custom(func(a, b): return a.size() > b.size())
	x0 = lo.x - 20; z0 = lo.y - 20
	W = int((hi.x - lo.x + 40) / CELL) + 1
	H = int((hi.y - lo.y + 40) / CELL) + 1
	for arr in [inside, occ, road]:
		arr.resize(W * H); arr.fill(0)
	for k in W * H:
		var c := _c(k)
		if Geometry2D.is_point_in_polygon(c, loops[0]):
			var hole := false
			for li in range(1, loops.size()):
				if Geometry2D.is_point_in_polygon(c, loops[li]): hole = true
			inside[k] = 0 if hole else 1
	# roads + lots
	for sg in _s._segs:
		_line(road, sg[0], sg[1], float(sg[2]))
	for r in _s.paved:
		if r is Rect2:
			var rc : Rect2 = r
			_poly(road, PackedVector2Array([rc.position, Vector2(rc.end.x, rc.position.y), rc.end, Vector2(rc.position.x, rc.end.y)]))
		else:
			_poly(road, r)
	for k in W * H:
		if road[k] == 1: occ[k] = 1
	# everything standing
	var n_items := 0
	var n_fill := 0
	for gi in _s.find_children("Fill_*", "", true, false):
		if n_fill < 4 and gi is MultiMeshInstance3D: print("[empty bot]   fill ", gi.name, " x", (gi as MultiMeshInstance3D).multimesh.instance_count, " first at ", (gi as MultiMeshInstance3D).multimesh.get_instance_transform(0).origin, " visible ", gi.is_visible_in_tree())
		n_fill += 1
	print("[empty bot] fill nodes seen: ", n_fill, "  first prop at ", (JSON.parse_string(FileAccess.get_file_as_string(FILL)) as Dictionary)["props"][0]["p"] if FileAccess.file_exists(FILL) else "-")
	for gi in _s.find_children("*", "GeometryInstance3D", true, false):
		var g := gi as GeometryInstance3D
		if not g.is_visible_in_tree(): continue
		if g is MeshInstance3D:
			var mi := g as MeshInstance3D
			if mi.material_override == _s._grass_mat or str(mi.name).begins_with("Roads_") or mi.mesh == null: continue
			var ab : AABB = mi.global_transform * mi.get_aabb()
			if ab.size.x * ab.size.z > 160000.0: continue           # the terrain / ground sheets
			if ab.size.y < 1.0 and ab.size.x * ab.size.z > 400.0 and mi.mesh.get_faces().size() < 60000:
				_tris(mi)                                         # flat features: lots, fields, district streets
			else:
				_poly(occ, PackedVector2Array([Vector2(ab.position.x, ab.position.z), Vector2(ab.end.x, ab.position.z),
					Vector2(ab.end.x, ab.end.z), Vector2(ab.position.x, ab.end.z)]))
			n_items += 1
		elif g is MultiMeshInstance3D:
			var mm : MultiMesh = (g as MultiMeshInstance3D).multimesh
			if mm == null or mm.mesh == null: continue
			var mab : AABB = mm.mesh.get_aabb()
			var gx : Transform3D = g.global_transform
			for i in mm.instance_count:
				var xf : Transform3D = gx * mm.get_instance_transform(i)
				var ab2 : AABB = xf * mab
				_poly(occ, PackedVector2Array([Vector2(ab2.position.x, ab2.position.z), Vector2(ab2.end.x, ab2.position.z),
					Vector2(ab2.end.x, ab2.end.z), Vector2(ab2.position.x, ab2.end.z)]))
				n_items += 1
	# distance from anything (chamfer)
	var dist := PackedFloat32Array()
	dist.resize(W * H)
	for k in W * H:
		dist[k] = 0.0 if occ[k] == 1 else 1e9
	_chamfer(dist)
	var total := 0
	var empty := 0
	for k in W * H:
		if inside[k] == 1 and occ[k] == 0:
			total += 1
			if dist[k] >= EMPTY_M: empty += 1
	# pockets
	var comp := PackedInt32Array()
	comp.resize(W * H); comp.fill(-1)
	var pockets : Array = []
	for k in W * H:
		if inside[k] == 0 or dist[k] < EMPTY_M or comp[k] >= 0: continue
		var id := pockets.size()
		var stack := [k]
		comp[k] = id
		var cells := []
		while not stack.is_empty():
			var c : int = stack.pop_back()
			cells.append(c)
			for off in [-1, 1, -W, W]:
				var nk : int = c + off
				if nk < 0 or nk >= W * H or comp[nk] >= 0 or inside[nk] == 0 or dist[nk] < EMPTY_M: continue
				if absi((nk % W) - (c % W)) > 1: continue
				comp[nk] = id
				stack.append(nk)
		var s := Vector2.ZERO
		for c in cells: s += _c(c)
		pockets.append({"cells": cells, "c": s / cells.size()})
	pockets.sort_custom(func(a, b): return a["cells"].size() > b["cells"].size())
	var lines := ["# Empty Space Bot", "", "Inside the drivable edge: %.2f km² of open ground; %.1f%% of it is %d m+ from anything (%d pockets). %d things counted." % [
		total * CELL * CELL / 1e6, 100.0 * empty / maxf(1, total), int(EMPTY_M), pockets.size(), n_items], "", "## Biggest empty pockets", ""]
	for p in pockets.slice(0, 15):
		lines.append("- %6.0f m²  around world (%.0f, %.0f)  %s" % [p["cells"].size() * CELL * CELL, p["c"].x, p["c"].y, _where(p["c"])])
	print("[empty bot] %.1f%% of open ground is %d m+ from anything; %d pockets (%d things counted)" % [100.0 * empty / maxf(1, total), int(EMPTY_M), pockets.size(), n_items])
	for p in pockets.slice(0, 8):
		print("[empty bot]   %6.0f m² at (%.0f, %.0f) %s" % [p["cells"].size() * CELL * CELL, p["c"].x, p["c"].y, _where(p["c"])])
	_save_png(dist, comp)
	if not check:
		var props := _plan_fill(pockets, dist)
		var f := FileAccess.open(FILL, FileAccess.WRITE)
		f.store_string(JSON.stringify({"written_by": "tools/empty_space_bot.gd", "props": props}))
		f.close()
		lines += ["", "Fill plan: %d props written to %s" % [props.size(), FILL]]
		print("[empty bot] wrote %d props to %s" % [props.size(), FILL])
	var rf := FileAccess.open(REPORT, FileAccess.WRITE)
	rf.store_string("\n".join(lines))
	rf.close()
	quit()
	return true

func _where(c: Vector2) -> String:
	var inside_campus := Geometry2D.is_point_in_polygon(_s._to_map(c), PackedVector2Array(_s._bound_poly)) if not _s._bound_poly.is_empty() else false
	if inside_campus: return "(inside the campus)"
	for a in _s.plan_areas:
		if (a.bbox as Rect2).grow(30.0).has_point(c): return "(by %s)" % a.area_name
	for d in [[_s.mill, "Brewery Row"], [_s.main_st, "Main Street"]]:
		if d[0] and Rect2(d[0].bbox.position + Vector2(d[0].position.x, d[0].position.z), d[0].bbox.size).grow(40.0).has_point(c):
			return "(by %s)" % d[1]
	return "(open ground)"

func _chamfer(dist: PackedFloat32Array) -> void:
	var d1 := CELL
	var d2 := CELL * 1.4142
	for j in H:
		for i in W:
			var k := j * W + i
			if i > 0: dist[k] = minf(dist[k], dist[k - 1] + d1)
			if j > 0:
				dist[k] = minf(dist[k], dist[k - W] + d1)
				if i > 0: dist[k] = minf(dist[k], dist[k - W - 1] + d2)
				if i < W - 1: dist[k] = minf(dist[k], dist[k - W + 1] + d2)
	for j in range(H - 1, -1, -1):
		for i in range(W - 1, -1, -1):
			var k := j * W + i
			if i < W - 1: dist[k] = minf(dist[k], dist[k + 1] + d1)
			if j < H - 1:
				dist[k] = minf(dist[k], dist[k + W] + d1)
				if i < W - 1: dist[k] = minf(dist[k], dist[k + W + 1] + d2)
				if i > 0: dist[k] = minf(dist[k], dist[k + W - 1] + d2)

## clusters on a ~32 m lattice through every pocket: a grove, a meadow of shrubs + flowers, a rock group, or —
## within 70 m of a road — a picnic / bench spot. Every prop keeps 5 m+ off anything that already stands there.
func _plan_fill(pockets: Array, dist: PackedFloat32Array) -> Array:
	var props : Array = []
	var anchors : Array = []
	for p in pockets:
		for c in p["cells"]:
			var cc := _c(c)
			if int(floor(cc.x / 32.0)) % 1 == 0:
				var ok := true
				for a in anchors:
					if (a as Vector2).distance_to(cc) < 24.0: ok = false
				if ok: anchors.append(cc)
	for a in anchors:
		var near_road := 1e9
		for sg in _s._segs:
			near_road = minf(near_road, Geometry2D.get_closest_point_to_segment(a, sg[0], sg[1]).distance_to(a))
			if near_road < 70.0: break
		var roll := _rng.randf()
		var kind := "grove" if roll < 0.45 else ("meadow" if roll < 0.75 else ("rocks" if roll < 0.85 else "picnic"))
		if kind == "picnic" and near_road >= 70.0: kind = "grove"
		match kind:
			"grove":
				for i in _rng.randi_range(6, 11):
					_put(props, dist, "tree_leafy" if _rng.randf() < 0.65 else "tree_pine", a, 11.0, _rng.randf_range(0.8, 1.35))
				for i in _rng.randi_range(4, 8):
					_put(props, dist, "shrub", a, 13.0, _rng.randf_range(0.7, 1.3))
			"meadow":
				for i in _rng.randi_range(8, 14):
					_put(props, dist, "flowers", a, 12.0, _rng.randf_range(0.8, 1.4))
				for i in _rng.randi_range(3, 6):
					_put(props, dist, "shrub", a, 12.0, _rng.randf_range(0.8, 1.2))
				_put(props, dist, "tree_leafy", a, 6.0, _rng.randf_range(1.1, 1.5))
			"rocks":
				for i in _rng.randi_range(3, 6):
					_put(props, dist, "rock", a, 6.0, _rng.randf_range(0.6, 1.6))
				for i in _rng.randi_range(3, 5):
					_put(props, dist, "shrub", a, 9.0, _rng.randf_range(0.7, 1.1))
			"picnic":
				_put(props, dist, "tree_leafy", a, 2.0, 1.5)
				for i in 3:
					_put(props, dist, "picnic", a, 8.0, 1.0)
				_put(props, dist, "bench", a, 9.0, 1.0)
				for i in _rng.randi_range(3, 5):
					_put(props, dist, "shrub", a, 12.0, _rng.randf_range(0.8, 1.2))
	return props

func _put(props: Array, dist: PackedFloat32Array, kind: String, at: Vector2, spread: float, scale: float) -> void:
	for _try in 6:
		var p := at + Vector2.from_angle(_rng.randf() * TAU) * sqrt(_rng.randf()) * spread
		var k := _idx(p)
		if k < 0 or inside[k] == 0 or dist[k] < 6.0: continue
		var clash := false
		for q in props:
			if Vector2(q["p"][0], q["p"][1]).distance_to(p) < (3.2 if kind.begins_with("tree") else 1.6): clash = true
		if clash: continue
		props.append({"k": kind, "p": [snappedf(p.x, 0.1), snappedf(p.y, 0.1)], "yaw": snappedf(_rng.randf() * TAU, 0.01), "s": snappedf(scale, 0.01)})
		return

func _save_png(dist: PackedFloat32Array, comp: PackedInt32Array) -> void:
	var img := Image.create(W, H, false, Image.FORMAT_RGB8)
	img.fill(Color(0.08, 0.09, 0.08))
	for k in W * H:
		var col := Color(0.08, 0.09, 0.08)
		if inside[k] == 1:
			col = Color(0.30, 0.45, 0.28)
			if occ[k] == 1: col = Color(0.55, 0.55, 0.52)
			if road[k] == 1: col = Color(0.78, 0.78, 0.78)
			if occ[k] == 0 and dist[k] >= EMPTY_M:
				col = Color(1.0, 0.25, 0.65).lerp(Color(1.0, 0.0, 0.4), clampf((dist[k] - EMPTY_M) / 60.0, 0.0, 1.0))
		img.set_pixel(k % W, k / W, col)
	img.resize(W * 2, H * 2, Image.INTERPOLATE_NEAREST)
	img.save_png(PNG)
