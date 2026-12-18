# ROAD MAP of The Heights: are all the roads connected? (user 2026-11-02)
#   Godot --headless --path . -s res://tools/road_map.gd
# Rasterizes everything you drive on — campus + re-layout road ribbons (the scene's _segs), the district streets'
# asphalt (Mill + Main HB_Street meshes), the paved lots — at 2 m, flood-fills the connected networks, and draws
# them top-down: the MAIN network grey, any piece not joined to it in its own bright colour, dead ends as red
# dots, every delivery stop as a yellow square (magenta if its curb isn't on the main network).
# Writes bot_reports/road_map.png and prints a summary.
extends SceneTree

const CELL := 2.0
const OUT := "res://bot_reports/road_map.png"
const COLS := [Color(1, 0.3, 0.3), Color(0.3, 0.8, 1), Color(1, 0.6, 0.1), Color(0.6, 1, 0.3), Color(0.9, 0.4, 1),
	Color(1, 1, 0.3), Color(0.3, 1, 0.8), Color(1, 0.5, 0.7)]
var _s = null
var _f := 0
var x0 := 0.0
var z0 := 0.0
var W := 0
var H := 0
var road := PackedByteArray()

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.set("skip_dressing", true)
	root.add_child(_s)

func _idx(p: Vector2) -> int:
	var i := int((p.x - x0) / CELL)
	var j := int((p.y - z0) / CELL)
	if i < 0 or j < 0 or i >= W or j >= H:
		return -1
	return j * W + i

func _c(k: int) -> Vector2:
	return Vector2(x0 + (k % W + 0.5) * CELL, z0 + (k / W + 0.5) * CELL)

func _line(a: Vector2, b: Vector2, hw: float) -> void:
	var lo := a.min(b) - Vector2(hw, hw)
	var hi := a.max(b) + Vector2(hw, hw)
	for j in range(int((lo.y - z0) / CELL), int((hi.y - z0) / CELL) + 1):
		for i in range(int((lo.x - x0) / CELL), int((hi.x - x0) / CELL) + 1):
			if i < 0 or j < 0 or i >= W or j >= H: continue
			var k := j * W + i
			var c := _c(k)
			if Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) <= maxf(hw, CELL * 0.75):
				road[k] = 1

func _poly(poly: PackedVector2Array) -> void:
	var lo := poly[0]
	var hi := poly[0]
	for p in poly:
		lo = lo.min(p); hi = hi.max(p)
	for j in range(int((lo.y - z0) / CELL), int((hi.y - z0) / CELL) + 1):
		for i in range(int((lo.x - x0) / CELL), int((hi.x - x0) / CELL) + 1):
			if i < 0 or j < 0 or i >= W or j >= H: continue
			var k := j * W + i
			if Geometry2D.is_point_in_polygon(_c(k), poly):
				road[k] = 1

func _process(_d: float) -> bool:
	_f += 1
	if _f < 3:
		return false
	# bounds: the tight edge + the districts
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for loop in _s._plan.get("edge", []):
		for p in loop:
			lo = lo.min(Vector2(p[0], p[1])); hi = hi.max(Vector2(p[0], p[1]))
	for sg in _s._segs:
		lo = lo.min(sg[0]); hi = hi.max(sg[0])
	lo -= Vector2(30, 30); hi += Vector2(30, 30)
	x0 = lo.x; z0 = lo.y
	W = int((hi.x - lo.x) / CELL) + 1
	H = int((hi.y - lo.y) / CELL) + 1
	road.resize(W * H)
	road.fill(0)
	for sg in _s._segs:
		_line(sg[0], sg[1], float(sg[2]))
	for r in _s.paved:
		if r is Rect2:
			var rc : Rect2 = r
			_poly(PackedVector2Array([rc.position, Vector2(rc.end.x, rc.position.y), rc.end, Vector2(rc.position.x, rc.end.y)]))
		else:
			_poly(r)
	var dstreet := 0
	for d in [_s.mill, _s.main_st]:                     # district street asphalt, triangle by triangle
		for mi in d.find_children("HB_Street*", "MeshInstance3D", true, false):
			var m : Mesh = (mi as MeshInstance3D).mesh
			var xf : Transform3D = (mi as MeshInstance3D).global_transform
			for si in m.get_surface_count():
				var mat = m.surface_get_material(si)
				var mn := str(mat.resource_name) if mat else ""
				if not (mn.contains("asphalt") or mn.contains("road") or mn.contains("street")):
					continue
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
					_poly(tri)
					dstreet += 1
	# connected networks (8-connected flood fill)
	var comp := PackedInt32Array()
	comp.resize(W * H)
	comp.fill(-1)
	var sizes : Array = []
	for k in W * H:
		if road[k] == 0 or comp[k] >= 0: continue
		var id := sizes.size()
		var stack := [k]
		comp[k] = id
		var n := 0
		while not stack.is_empty():
			var c : int = stack.pop_back()
			n += 1
			var ci := c % W
			for dj in [-1, 0, 1]:
				for di in [-1, 0, 1]:
					var ni : int = ci + di
					var nk : int = c + dj * W + di
					if ni < 0 or ni >= W or nk < 0 or nk >= W * H: continue
					if road[nk] == 1 and comp[nk] < 0:
						comp[nk] = id
						stack.append(nk)
		sizes.append(n)
	var main := 0
	for i in sizes.size():
		if sizes[i] > sizes[main]: main = i
	# draw
	var img := Image.create(W, H, false, Image.FORMAT_RGB8)
	img.fill(Color(0.10, 0.12, 0.10))
	for loop in _s._plan.get("edge", []):
		for i in loop.size():
			var a := Vector2(loop[i][0], loop[i][1])
			var b := Vector2(loop[(i + 1) % loop.size()][0], loop[(i + 1) % loop.size()][1])
			for t in 40:
				var k := _idx(a.lerp(b, t / 40.0))
				if k >= 0: img.set_pixel(k % W, k / W, Color(0.3, 0.45, 0.3))
	var others := []
	for i in sizes.size():
		if i != main: others.append(i)
	others.sort_custom(func(a, b): return sizes[a] > sizes[b])
	var col_of := {}
	for n in others.size():
		col_of[others[n]] = COLS[n % COLS.size()]
	for k in W * H:
		if road[k] == 1:
			img.set_pixel(k % W, k / W, Color(0.78, 0.78, 0.78) if comp[k] == main else col_of[comp[k]])
	var dots := 0
	for e in _s.dead_ends():
		var k := _idx(e["w"])
		if k < 0: continue
		dots += 1
		_disc(img, k, 4, Color(1, 0.1, 0.1))
	var stops_bad := []
	var stops := 0
	for d in [_s.mill, _s.main_st] + _s.plan_areas:
		for nm in d.poi:
			var c3 : Vector3 = d.poi_curb(nm)
			var k := _idx(Vector2(c3.x, c3.z))
			if k < 0: continue
			stops += 1
			var ok := false
			for dj in range(-3, 4):
				for di in range(-3, 4):
					var kk := k + dj * W + di
					if kk >= 0 and kk < W * H and comp[kk] == main: ok = true
			_sq(img, k, 4, Color(1, 0.85, 0.1) if ok else Color(1, 0.1, 1))
			if not ok: stops_bad.append(nm)
	img.save_png(OUT)
	print("[road map] %d m x %d m, %d road cells, district street triangles %d" % [int(W * CELL), int(H * CELL), road.count(1), dstreet])
	print("[road map] networks: %d  (main %d cells)" % [sizes.size(), sizes[main]])
	for n in others.size():
		var i : int = others[n]
		var sx := Vector2.ZERO
		var cnt := 0
		for k in W * H:
			if comp[k] == i:
				sx += _c(k); cnt += 1
		var c2 := sx / cnt
		print("[road map]   separate piece #%d: %d cells (~%.0f m²) around world (%.0f, %.0f)  colour %s" % [n + 1, sizes[i], sizes[i] * CELL * CELL, c2.x, c2.y, col_of[i]])
	print("[road map] dead ends marked: %d; stops on the main network: %d of %d %s" % [dots, stops - stops_bad.size(), stops, ("" if stops_bad.is_empty() else "NOT: " + str(stops_bad))])
	if "probe" in OS.get_cmdline_user_args():
		var Rp := Vector2(-572, 196)
		for t in range(0, 140, 4):
			var q := Rp + Vector2(t, 0)
			var kq := _idx(q)
			print("[probe] x+%d road=%d comp=%d" % [t, road[kq], comp[kq]])
	print("[road map] wrote " + ProjectSettings.globalize_path(OUT))
	quit()
	return true

func _disc(img: Image, k: int, r: int, col: Color) -> void:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy <= r * r:
				var x : int = k % W + dx
				var y : int = k / W + dy
				if x >= 0 and y >= 0 and x < W and y < H: img.set_pixel(x, y, col)

func _sq(img: Image, k: int, r: int, col: Color) -> void:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var x : int = k % W + dx
			var y : int = k / W + dy
			if x >= 0 and y >= 0 and x < W and y < H:
				img.set_pixel(x, y, Color(0, 0, 0) if (absi(dx) == r or absi(dy) == r) else col)
