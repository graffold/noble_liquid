extends SceneTree
# The Heights re-layout (user-approved 2026-11-01): measures open space + stop-to-stop drive distances, draws the
# plan to user://heights_plan.png and WRITES res://data/campus/heights_plan.json (Union Hill, stadium, campus pocket
# features, the tight edge, new roads + stops) for heights_campus.gd. World metres, campus centre = origin.
#   Godot --headless --path . -s res://tools/heights_plan_gen.gd

const ROOT := "res://"
const OUT := "user://"
const CELL := 4.0
const ROAD_HW := {"main": 7.0, "major": 7.0, "minor": 4.5}
# cell kinds
const EMPTY := 0
const ROAD := 1
const BLD := 2
const WATER := 3
const DIST := 4     # district paving / street ground (between boxes)
const TREES := 5
const PLAZA := 6    # patio/lawn/field/amphitheatre zones that belong to a building
const OUTSIDE := 9

var cx := 512.0
var cy := 384.0
var x0w := 0.0
var z0w := 0.0
var W := 0
var H := 0
var kind := PackedByteArray()
var names := []   # building name per cell index for BLD (sparse dict)
var bname := {}
var ox0 := 0.0
var oz0 := 0.0
var old_rect := Rect2()
var plan_pois := {}
var uh_names := []
var st_names := []
var outline := []
var CF := 1.0          # campus shrink factor (1 = as built); pass -- f=0.8
var raw_boundary := []

func _w(mx: float, my: float) -> Vector2:
	return Vector2((mx - cx) * 3.0, (my - cy) * 3.0)

func _read(p: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(ROOT + p))

func _idx(x: float, z: float) -> int:
	var i := int((x - x0w) / CELL)
	var j := int((z - z0w) / CELL)
	if i < 0 or j < 0 or i >= W or j >= H:
		return -1
	return j * W + i

func _cell_c(k: int) -> Vector2:
	return Vector2(x0w + (k % W + 0.5) * CELL, z0w + (k / W + 0.5) * CELL)

func _fill_poly(poly: PackedVector2Array, v: int, only_over := [EMPTY], tag := "") -> void:
	var mn := poly[0]
	var mx := poly[0]
	for p in poly:
		mn = mn.min(p)
		mx = mx.max(p)
	for j in range(int((mn.y - z0w) / CELL), int((mx.y - z0w) / CELL) + 1):
		for i in range(int((mn.x - x0w) / CELL), int((mx.x - x0w) / CELL) + 1):
			if i < 0 or j < 0 or i >= W or j >= H:
				continue
			var k := j * W + i
			if not (kind[k] in only_over):
				continue
			if Geometry2D.is_point_in_polygon(_cell_c(k), poly):
				kind[k] = v
				if tag != "":
					bname[k] = tag

func _stamp_line(a: Vector2, b: Vector2, hw: float, v: int) -> void:
	var mn := a.min(b) - Vector2(hw, hw)
	var mx := a.max(b) + Vector2(hw, hw)
	for j in range(int((mn.y - z0w) / CELL), int((mx.y - z0w) / CELL) + 1):
		for i in range(int((mn.x - x0w) / CELL), int((mx.x - x0w) / CELL) + 1):
			if i < 0 or j < 0 or i >= W or j >= H:
				continue
			var k := j * W + i
			if kind[k] == BLD or kind[k] == OUTSIDE:
				continue
			var c := _cell_c(k)
			if Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) <= max(hw, CELL * 0.6):
				kind[k] = v

func _initialize() -> void:
	var d := _read("data/campus/heights_campus_drive.json")
	cx = d["centre"][0]
	cy = d["centre"][1]
	var hg : Dictionary = d["height_grid"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("f="): CF = float(a.substr(2))
	raw_boundary = d["boundary"]
	var dists := []
	for p in ["assets/heights_campus/mill/mill_district.json", "assets/heights_campus/main/main_district.json"]:
		dists.append(_read(p))
	# bounds = campus terrain square ∪ districts (+40 m), like _build_bounds
	var half := (int(hg["n"]) - 1) * 0.5 * float(hg["step"]) * 3.0
	var mn := Vector2(-half, -half)
	var mx := Vector2(half, half)
	for md in dists:
		var o := _dorig(md)
		var bb : Array = md["bbox"]
		mn = mn.min(o + Vector2(bb[0], bb[1]) - Vector2(40, 40))
		mx = mx.max(o + Vector2(bb[2], bb[3]) + Vector2(40, 40))
	x0w = mn.x
	z0w = mn.y
	ox0 = mn.x       # the user's drawing is in pixels of the OLD map (2 m / px from this corner)
	oz0 = mn.y
	mn.x -= 200.0    # room west for Union Hill
	x0w = mn.x
	W = int((mx.x - mn.x) / CELL) + 1
	H = int((mx.y - mn.y) / CELL) + 1
	kind.resize(W * H)
	kind.fill(EMPTY)
	old_rect = Rect2(Vector2(ox0, oz0), mx - Vector2(ox0, oz0))
	var rep := []
	rep.append("TODAY the drivable area is %.0f m x %.0f m = %.2f km²" % [old_rect.size.x, old_rect.size.y, old_rect.get_area() / 1e6])

	# campus wall boundary -> what's inside campus
	var bpoly := PackedVector2Array()
	for p in d["boundary"]:
		bpoly.append(_sw(p[0], p[1]))
	var campus_area := 0.0
	for k in W * H:
		if Geometry2D.is_point_in_polygon(_cell_c(k), bpoly):
			campus_area += CELL * CELL
	rep.append("Inside the campus wall: %.2f km²" % (campus_area / 1e6))

	# buildings
	var bpolys := {}                                # building name -> its part polygons (for the clash check)
	for b in d["buildings"]:
		var sh := _bshift(b)                        # each building moves as one piece, keeping its size
		bpolys[b["name"]] = []
		for p in b["parts"]:
			var poly := PackedVector2Array()
			if p.has("poly"):
				for q in p["poly"]:
					poly.append(_w(q[0], q[1]) + sh)
			elif p.has("r"):
				for t in 16:
					var a := TAU * t / 16.0
					poly.append(_w(p["c"][0] + cos(a) * p["r"], p["c"][1] + sin(a) * p["r"]) + sh)
			else:
				var ang := deg_to_rad(float(p.get("a", 0.0)))
				for v in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
					var q := Vector2(v.x * p["w"] * 0.5, v.y * p["h"] * 0.5).rotated(ang)
					poly.append(_w(p["c"][0] + q.x, p["c"][1] + q.y) + sh)
			bpolys[b["name"]].append(poly)
			_fill_poly(poly, BLD, [EMPTY], b["name"])
	# district buildings (boxes) + paving (slabs)
	for md in dists:
		var o := _dorig(md)
		for bx in md["boxes"]:
			var c := o + Vector2(bx["c"][0], bx["c"][2])
			var yaw := float(bx["yaw"])
			var poly := PackedVector2Array()
			for v in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var lx : float = v.x * bx["half"][0]
				var lz : float = v.y * bx["half"][2]
				poly.append(c + Vector2(lx * cos(yaw) + lz * sin(yaw), -lx * sin(yaw) + lz * cos(yaw)))
			_fill_poly(poly, BLD, [EMPTY], str(bx.get("tag", "district")))
		for key in md["slabs"]:
			var poly := PackedVector2Array()
			for p in md["slabs"][key]:
				poly.append(o + Vector2(p[0], p[1]))
			_fill_poly(poly, DIST, [EMPTY])
	# roads
	for r in d["roads"]:
		var hw : float = ROAD_HW.get(r["kind"], 4.5)
		var pts : Array = r["pts"]
		for t in range(pts.size() - 1):
			_stamp_line(_sw(pts[t][0], pts[t][1]), _sw(pts[t + 1][0], pts[t + 1][1]), hw, ROAD)
	_clash_check(d, bpolys, bpoly, rep)
	# pond: grid nodes within 45 units of (611,325) below -1.6
	var n := int(hg["n"])
	for gj in n:
		for gi in n:
			var mxp : float = float(hg["x0"]) + gi * float(hg["step"])
			var myp : float = float(hg["y0"]) + gj * float(hg["step"])
			if Vector2(mxp, myp).distance_to(Vector2(611, 325)) <= 45 and float(hg["h"][gj][gi]) < -1.6:
				var c := _w(mxp, myp) + _w(611, 325) * (CF - 1.0)   # the pond moves, keeps its size
				for oj in [-1, 0, 1]:
					for oi in [-1, 0, 1]:
						var k := _idx(c.x + oi * 2.5, c.y + oj * 2.5)
						if k >= 0 and kind[k] == EMPTY:
							kind[k] = WATER
	# zones
	for b in d["buildings"]:
		var zsh := _bshift(b)
		for z in b["zones"]:
			var poly := PackedVector2Array()
			for p in z["poly"]:
				# groves/forest (no building) shrink with the campus; a building's patios move with it
				poly.append(_sw(p[0], p[1]) if b["parts"].is_empty() else _w(p[0], p[1]) + zsh)
			if poly.size() < 3:
				continue
			_fill_poly(poly, TREES if z["type"] in ["grove", "forest"] else PLAZA, [EMPTY], b["name"])

	_add_plan(d, dists, bpoly, rep)

	# ── tallies ──
	var cnt := {}
	for k in W * H:
		cnt[kind[k]] = cnt.get(kind[k], 0) + 1
	var tot := float(W * H - cnt.get(OUTSIDE, 0))
	var lbl := {EMPTY: "Open grass (nothing on it)", ROAD: "Roads & paths", BLD: "Buildings", WATER: "Pond",
		DIST: "District paving / sidewalks", TREES: "Forest & tree groves", PLAZA: "Building patios/lawns/fields"}
	rep.append("")
	rep.append("WHAT COVERS THE GROUND (whole area):")
	for kk in [EMPTY, TREES, ROAD, BLD, PLAZA, DIST, WATER]:
		var c : int = cnt.get(kk, 0)
		rep.append("  %-30s %5.1f%%  (%.2f km²)" % [lbl[kk], 100.0 * c / tot, c * CELL * CELL / 1e6])

	# distance (BFS, chamfer-ish) from every cell to the nearest building / road / district / plaza
	var dist := PackedFloat32Array()
	dist.resize(W * H)
	dist.fill(1e9)
	var q := []
	for k in W * H:
		if kind[k] in [ROAD, BLD, DIST, PLAZA, WATER]:
			dist[k] = 0.0
			q.append(k)
	# 2-pass chamfer distance transform
	var d1 := CELL
	var d2 := CELL * 1.4142
	for j in H:
		for i in W:
			var k := j * W + i
			if i > 0: dist[k] = min(dist[k], dist[k - 1] + d1)
			if j > 0:
				dist[k] = min(dist[k], dist[k - W] + d1)
				if i > 0: dist[k] = min(dist[k], dist[k - W - 1] + d2)
				if i < W - 1: dist[k] = min(dist[k], dist[k - W + 1] + d2)
	for j in range(H - 1, -1, -1):
		for i in range(W - 1, -1, -1):
			var k := j * W + i
			if i < W - 1: dist[k] = min(dist[k], dist[k + 1] + d1)
			if j < H - 1:
				dist[k] = min(dist[k], dist[k + W] + d1)
				if i < W - 1: dist[k] = min(dist[k], dist[k + W + 1] + d2)
				if i > 0: dist[k] = min(dist[k], dist[k + W - 1] + d2)
	var bands := [[0, 25], [25, 50], [50, 100], [100, 200], [200, 1e9]]
	var bc := [0, 0, 0, 0, 0]
	var inside_far := 0
	var inside_open := 0
	for k in W * H:
		if kind[k] == EMPTY or kind[k] == TREES:
			for b in bands.size():
				if dist[k] >= bands[b][0] and dist[k] < bands[b][1]:
					bc[b] += 1
			if Geometry2D.is_point_in_polygon(_cell_c(k), bpoly):
				inside_open += 1
				if dist[k] >= 50:
					inside_far += 1
	rep.append("")
	rep.append("HOW FAR OPEN GROUND IS FROM ANYTHING (a building, road, patio or the pond):")
	for b in bands.size():
		rep.append("  %4s-%-4s m away: %5.1f%% of the whole area" % [str(bands[b][0]), "∞" if bands[b][1] > 1e8 else str(bands[b][1]), 100.0 * bc[b] / tot])
	rep.append("  Inside the campus wall: %.0f%% of the open/tree ground is 50 m+ from anything" % (100.0 * inside_far / max(inside_open, 1)))

	# biggest empty blobs (>= 50 m from anything), named by nearest building
	var seen := {}
	var blobs := []
	var bcells := []
	for k in bname:
		bcells.append(k)
	for k in W * H:
		if seen.has(k) or not (kind[k] in [EMPTY, TREES]) or dist[k] < 50:
			continue
		var stack := [k]
		seen[k] = true
		var size := 0
		var sum := Vector2.ZERO
		var trees := 0
		while not stack.is_empty():
			var c : int = stack.pop_back()
			size += 1
			sum += _cell_c(c)
			if kind[c] == TREES: trees += 1
			for off in [-1, 1, -W, W]:
				var nk : int = c + off
				if nk < 0 or nk >= W * H or seen.has(nk): continue
				if abs((nk % W) - (c % W)) > 1: continue
				if kind[nk] in [EMPTY, TREES] and dist[nk] >= 50:
					seen[nk] = true
					stack.append(nk)
		blobs.append({"size": size, "c": sum / size, "trees": trees})
	blobs.sort_custom(func(a, b): return a["size"] > b["size"])
	rep.append("")
	rep.append("BIGGEST DEAD ZONES (ground 50 m+ from anything; area counted from that 50 m line inward):")
	for b in blobs.slice(0, 8):
		var best := ""
		var bd := 1e9
		for k in bcells:
			var dd : float = _cell_c(k).distance_to(b["c"])
			if dd < bd:
				bd = dd
				best = bname[k]
		var c : Vector2 = b["c"]
		var where := ("inside campus" if Geometry2D.is_point_in_polygon(c, bpoly) else "outside the wall")
		rep.append("  %6.0f m²  near %-26s (%.0f m away, %s, %d%% trees)  world (%.0f, %.0f)" % [b["size"] * CELL * CELL, best, bd, where, 100 * b["trees"] / b["size"], c.x, c.y])

	# ── drive distances between delivery stops (Dijkstra on road/district/plaza cells, grass x3 cost) ──
	var pois := {}
	for md in dists:
		var o := _dorig(md)
		for nm in md["poi"]:
			var p : Array = md["poi"][nm]["pos"]
			var out : Array = md["poi"][nm]["out"]
			pois[nm] = o + Vector2(p[0], p[2]) + Vector2(out[0], out[2]) * 6.0
	var spawn := _sw(470, 335)
	pois["(campus spawn)"] = spawn
	for nm in plan_pois:
		pois[nm] = plan_pois[nm]
	var pn := pois.keys()
	var cost := PackedFloat32Array()
	cost.resize(W * H)
	for k in W * H:
		match kind[k]:
			ROAD, DIST: cost[k] = 1.0
			PLAZA, EMPTY: cost[k] = 4.0
			TREES: cost[k] = 8.0
			_: cost[k] = 1e6
	var route := {}
	for a in pn:
		route[a] = _dijkstra(_idx(pois[a].x, pois[a].y), cost, pois, pn)
	# zone summary
	var mill_names : Array = dists[0]["poi"].keys()
	var main_names : Array = dists[1]["poi"].keys()
	var within := func(ns: Array) -> Array:
		var s := []
		for a in ns:
			for b in ns:
				if a < b: s.append(route[a][b])
		s.sort()
		return s
	var cross := []
	for a in mill_names:
		for b in main_names:
			cross.append(route[a][b])
	cross.sort()
	var mw : Array = within.call(mill_names)
	var sw : Array = within.call(main_names)
	rep.append("")
	rep.append("DRIVE DISTANCE BETWEEN STOPS (by road; at an average 35 mph ≈ 15.6 m/s):")
	rep.append("  Brewery Row ↔ Brewery Row: median %.0f m (%.0f s), max %.0f m" % [mw[mw.size() / 2], mw[mw.size() / 2] / 15.6, mw.back()])
	rep.append("  Main St ↔ Main St:         median %.0f m (%.0f s), max %.0f m" % [sw[sw.size() / 2], sw[sw.size() / 2] / 15.6, sw.back()])
	rep.append("  Brewery Row ↔ Main St:     median %.0f m (%.0f s), min %.0f, max %.0f m" % [cross[cross.size() / 2], cross[cross.size() / 2] / 15.6, cross[0], cross.back()])
	var ss := []
	for a in pn:
		if a != "(campus spawn)": ss.append(route["(campus spawn)"][a])
	ss.sort()
	rep.append("  Spawn → a stop:            median %.0f m (%.0f s), max %.0f m" % [ss[ss.size() / 2], ss[ss.size() / 2] / 15.6, ss.back()])
	# straight-line vs road for the cross trip (detour factor)
	var sl := []
	for a in mill_names:
		for b in main_names:
			sl.append(route[a][b] / max(pois[a].distance_to(pois[b]), 1.0))
	sl.sort()
	rep.append("  Road vs straight line, Row ↔ Main: median %.2fx" % sl[sl.size() / 2])
	# extent of all stops vs the area
	var pmn := Vector2(1e9, 1e9)
	var pmx := -pmn
	for nm in pn:
		if nm == "(campus spawn)": continue
		pmn = pmn.min(pois[nm])
		pmx = pmx.max(pois[nm])
	rep.append("")
	rep.append("All 19 stops fit in a box %.0f m x %.0f m" % [pmx.x - pmn.x, pmx.y - pmn.y])
	rep.append("Brewery Row centre → Main St centre (straight line): %.0f m" % _dorig(dists[0]).distance_to(_dorig(dists[1])))

	var pair := func(A: Array, B: Array) -> Array:
		var s := []
		for a in A:
			for b in B:
				if a != b and route[a][b] > 0: s.append(route[a][b])
		s.sort()
		return s
	rep.append("")
	rep.append("NEW STOPS (by road, 35 mph):")
	for row in [["Union Hill ↔ Union Hill", uh_names, uh_names], ["Union Hill ↔ Main St", uh_names, main_names],
			["Union Hill ↔ Brewery Row", uh_names, mill_names], ["Stadium ↔ Main St", st_names, main_names],
			["Stadium ↔ Brewery Row", st_names, mill_names], ["Union Hill ↔ Stadium", uh_names, st_names],
			["Campus stop ↔ Brewery Row", campus_names, mill_names], ["Campus stop ↔ Main St", campus_names, main_names]]:
		var s : Array = pair.call(row[1], row[2])
		if s.is_empty():
			rep.append("  %-26s (no route)" % row[0])
		else:
			rep.append("  %-26s median %.0f m (%.0f s), min %.0f, max %.0f m" % [row[0], s[s.size() / 2], s[s.size() / 2] / 15.6, s[0], s.back()])
	var txt := "\n".join(rep)
	print(txt)
	var f := FileAccess.open(OUT + "heights_plan.txt", FileAccess.WRITE)
	f.store_string(txt)
	f.close()
	_save_png(dist, pois)
	_export(bpoly)
	quit()

func _dijkstra(src: int, cost: PackedFloat32Array, pois: Dictionary, pn: Array) -> Dictionary:
	var g := PackedFloat32Array()
	g.resize(W * H)
	g.fill(1e12)
	g[src] = 0.0
	# simple binary heap
	var heap := [[0.0, src]]
	var targets := {}
	for nm in pn:
		targets[_idx(pois[nm].x, pois[nm].y)] = nm
	var res := {}
	var offs := [[-1, 0, 1.0], [1, 0, 1.0], [0, -1, 1.0], [0, 1, 1.0], [-1, -1, 1.414], [1, -1, 1.414], [-1, 1, 1.414], [1, 1, 1.414]]
	var dlen := PackedFloat32Array()   # true metres along the cheapest path
	dlen.resize(W * H)
	dlen.fill(0.0)
	while not heap.is_empty():
		var top = _pop(heap)
		var k : int = top[1]
		if top[0] > g[k]: continue
		if targets.has(k) and not res.has(targets[k]):
			res[targets[k]] = dlen[k]
			if res.size() == targets.size(): break
		var i := k % W
		var j := k / W
		for o in offs:
			var ni : int = i + o[0]
			var nj : int = j + o[1]
			if ni < 0 or nj < 0 or ni >= W or nj >= H: continue
			var nk := nj * W + ni
			var c : float = cost[nk]
			if c >= 1e6: continue
			var ng : float = g[k] + c * o[2] * CELL
			if ng < g[nk]:
				g[nk] = ng
				dlen[nk] = dlen[k] + o[2] * CELL
				_push(heap, [ng, nk])
	for nm in pn:
		if not res.has(nm): res[nm] = -1.0
	return res

func _push(h: Array, it: Array) -> void:
	h.append(it)
	var i := h.size() - 1
	while i > 0:
		var p := (i - 1) / 2
		if h[p][0] <= h[i][0]: break
		var t = h[p]; h[p] = h[i]; h[i] = t
		i = p

func _pop(h: Array):
	var top = h[0]
	var last = h.pop_back()
	if not h.is_empty():
		h[0] = last
		var i := 0
		while true:
			var l := 2 * i + 1
			var r := l + 1
			var m := i
			if l < h.size() and h[l][0] < h[m][0]: m = l
			if r < h.size() and h[r][0] < h[m][0]: m = r
			if m == i: break
			var t = h[m]; h[m] = h[i]; h[i] = t
			i = m
	return top

func _save_png(dist: PackedFloat32Array, pois: Dictionary) -> void:
	var img := Image.create(W, H, false, Image.FORMAT_RGB8)
	for k in W * H:
		var col := Color(0.3, 0.6, 0.3)
		if kind[k] == OUTSIDE:
			col = Color(0.16, 0.16, 0.18)
		match kind[k]:
			ROAD: col = Color(0.25, 0.25, 0.25)
			BLD: col = Color(0.75, 0.45, 0.3)
			WATER: col = Color(0.3, 0.5, 0.9)
			DIST: col = Color(0.55, 0.55, 0.55)
			PLAZA: col = Color(0.85, 0.8, 0.6)
			FILL: col = Color(1.0, 0.6, 0.15)
			TREES: col = Color(0.1, 0.35, 0.15)
			EMPTY:
				col = Color(0.55, 0.8, 0.45)
		if featcol.has(k):
			col = featcol[k]
		if kind[k] in [EMPTY, TREES] and dist[k] >= 50:
			var t : float = clamp((dist[k] - 50.0) / 150.0, 0.0, 1.0)
			col = col.lerp(Color(1.0, 0.15, 0.6), 0.45 + 0.4 * t)
		img.set_pixel(k % W, k / W, col)
	for nm in pois:
		var k := _idx(pois[nm].x, pois[nm].y)
		for oy in range(-3, 4):
			for ox in range(-3, 4):
				var px : int = k % W + ox
				var py : int = k / W + oy
				if px >= 0 and py >= 0 and px < W and py < H:
					img.set_pixel(px, py, Color(1, 0.95, 0) if nm != "(campus spawn)" else Color(0, 1, 1))
	img.resize(W * 2, H * 2, Image.INTERPOLATE_NEAREST)
	img.save_png(OUT + "heights_plan.png")
	var R := P(62, 505)
	var a := (R + Vector2(-300, -90) - Vector2(x0w, z0w)) / CELL * 2.0
	var crop := img.get_region(Rect2i(int(a.x), int(a.y), int(400 / CELL * 2), int(380 / CELL * 2)))
	crop.resize(crop.get_width() * 3, crop.get_height() * 3, Image.INTERPOLATE_NEAREST)
	crop.save_png(OUT + "heights_plan_unionhill.png")







# ── the proposed layout (user's marked map, 2026-11-01) ─────────────────────
const STADIUM_WEST := true

func P(px: float, py: float) -> Vector2:          # pixel on the old dead-zone map -> world metres
	return Vector2(ox0 + px * 2.0, oz0 + py * 2.0)

func _rect(c: Vector2, hx: float, hz: float) -> PackedVector2Array:
	return PackedVector2Array([c + Vector2(-hx, -hz), c + Vector2(hx, -hz), c + Vector2(hx, hz), c + Vector2(-hx, hz)])

func _ellipse(c: Vector2, rx: float, rz: float, n := 32) -> PackedVector2Array:
	var out := PackedVector2Array()
	for t in n:
		var a := TAU * t / n
		out.append(c + Vector2(cos(a) * rx, sin(a) * rz))
	return out

func _bowl(c: Vector2, half_len: float, half_w: float) -> PackedVector2Array:   # rounded-end stadium shape, long axis N-S
	var out := PackedVector2Array()
	var r := half_w
	var s := half_len - r
	for t in 17:
		var a := PI + PI * t / 16.0
		out.append(c + Vector2(cos(a) * r, -s + sin(a) * r))
	for t in 17:
		var a := PI * t / 16.0
		out.append(c + Vector2(cos(a) * r, s + sin(a) * r))
	return out

func _path(pts: Array, hw: float) -> void:
	out_roads.append({"kind": "major" if hw >= 6.5 else "street", "pts": pts.duplicate()})
	for t in range(pts.size() - 1):
		_stamp_line(pts[t], pts[t + 1], hw, ROAD)

func _chamfer(seed: PackedByteArray) -> PackedFloat32Array:
	var dist := PackedFloat32Array()
	dist.resize(W * H)
	for k in W * H:
		dist[k] = 0.0 if seed[k] else 1e9
	var d1 := CELL
	var d2 := CELL * 1.4142
	for j in H:
		for i in W:
			var k := j * W + i
			if i > 0: dist[k] = min(dist[k], dist[k - 1] + d1)
			if j > 0:
				dist[k] = min(dist[k], dist[k - W] + d1)
				if i > 0: dist[k] = min(dist[k], dist[k - W - 1] + d2)
				if i < W - 1: dist[k] = min(dist[k], dist[k - W + 1] + d2)
	for j in range(H - 1, -1, -1):
		for i in range(W - 1, -1, -1):
			var k := j * W + i
			if i < W - 1: dist[k] = min(dist[k], dist[k + 1] + d1)
			if j < H - 1:
				dist[k] = min(dist[k], dist[k + W] + d1)
				if i < W - 1: dist[k] = min(dist[k], dist[k + W + 1] + d2)
				if i > 0: dist[k] = min(dist[k], dist[k + W - 1] + d2)
	return dist

func _add_plan(d: Dictionary, dists: Array, bpoly: PackedVector2Array, rep: Array) -> void:
	rep.append("")
	rep.append("PROPOSED LAYOUT:")
	# ── STADIUM: mid-size (~15k) bowl, N-S, across a tailgate lot from Stadium Beer Depot ──
	var mo := _dorig(dists[1])
	var uh_sh := _attach_shift(P(62, 505))            # Union Hill follows the west wall in
	var main_sh := _attach_shift(_w(dists[1]["origin_map"][0], dists[1]["origin_map"][1]))
	var mid_sh := (uh_sh + main_sh) * 0.5             # the stadium + long road sit between the two
	var dp : Array = dists[1]["poi"]["Stadium Beer Depot"]["pos"]
	var depot : Vector2 = mo + Vector2(dp[0], dp[2])
	var main_east := depot.x + 30.0                 # back wall of the Main St east side
	var lot_w := 115.0
	var bowl_hw := 72.0
	var bowl_hl := 98.0
	var sc := Vector2(main_east + 25.0 + lot_w + 12.0 + bowl_hw, P(0, 715).y)
	var lot_area := lot_w * 220.0 + 80.0 * 170.0
	if STADIUM_WEST:
		# inside the Union Hill <-> Main St loop: big tailgate lot W (off the long road), lot E (off a Main St side street)
		var main_west := mo.x + 10.0                # back wall of the Main St WEST side
		# user 2026-11-01: ONE big main lot + ONE small lot, so the two read differently at a glance
		sc = Vector2(-250.0, 680.0) + mid_sh
		var main_w := 130.0                         # MAIN lot (tailgating), off the long road: 130 x 240 m (Blender: entry plaza)
		var main_h := 240.0
		var small_w := 60.0                         # small lot by the concessions gate, off Main St: 60 x 80 m
		var small_h := 80.0
		var wl := Vector2(sc.x - bowl_hw - 40.0 - main_w * 0.5, sc.y)   # 40 m plaza: the rotunda entrance faces the lot
		var el := Vector2(sc.x + bowl_hw + 12.0 + small_w * 0.5, sc.y)
		_fill_poly(_rect(wl, main_w * 0.5, main_h * 0.5), DIST, [EMPTY, TREES])
		_fill_poly(_rect(el, small_w * 0.5, small_h * 0.5), DIST, [EMPTY, TREES])
		_fill_poly(_bowl(sc, bowl_hl, bowl_hw), BLD, [EMPTY, TREES, DIST], "Stadium")
		_path([Vector2(-530.0 + mid_sh.x, sc.y), Vector2(wl.x - main_w * 0.5, sc.y)], 7.0)              # long road -> main lot
		_path([Vector2(el.x + small_w * 0.5, sc.y), Vector2(main_west + 40.0, sc.y)], 7.0)    # small lot -> Main St
		_path([Vector2(wl.x, sc.y - main_h * 0.5), Vector2(sc.x + bowl_hw + 12.0, sc.y - main_h * 0.5), Vector2(sc.x + bowl_hw + 12.0, sc.y - small_h * 0.5)], 6.0)   # road round the north end
		plan_pois["Stadium: concessions gate"] = Vector2(sc.x + bowl_hw + 7.0, sc.y)
		plan_pois["Stadium: tailgate lot"] = wl + Vector2(0, -60)
		out_stadium = {"c": sc, "hl": bowl_hl, "hw": bowl_hw, "lots": [{"c": wl, "half": Vector2(main_w, main_h) * 0.5, "kind": "main"}, {"c": el, "half": Vector2(small_w, small_h) * 0.5, "kind": "small"}]}
		lot_area = main_w * main_h + small_w * small_h
		rep.append("  Main lot %.0f x %.0f m (~%d cars), small lot %.0f x %.0f m (~%d cars)" % [main_w, main_h, int(main_w * main_h / 28.0), small_w, small_h, int(small_w * small_h / 28.0)])
	else:
		_fill_poly(_rect(Vector2(main_east + 25.0 + lot_w * 0.5, sc.y), lot_w * 0.5, 110.0), DIST, [EMPTY, TREES])         # west tailgate lot
		_fill_poly(_rect(Vector2(sc.x + bowl_hw + 14.0 + 40.0, sc.y + 30.0), 40.0, 85.0), DIST, [EMPTY, TREES])            # east overflow lot
		_fill_poly(_bowl(sc, bowl_hl, bowl_hw), BLD, [EMPTY, TREES, DIST], "Stadium")
		_path([Vector2(depot.x - 12.0, sc.y), Vector2(main_east + 25.0, sc.y)], 7.0)                                         # Main St -> lot
		_path([Vector2(main_east + 25.0 + lot_w, sc.y - 110.0), Vector2(sc.x + bowl_hw + 14.0, sc.y - 110.0), Vector2(sc.x + bowl_hw + 14.0, sc.y + 115.0)], 6.0)   # ring road round the bowl
		plan_pois["Stadium: concessions gate"] = Vector2(sc.x - bowl_hw - 7.0, sc.y)
		plan_pois["Stadium: tailgate lot"] = Vector2(main_east + 25.0 + lot_w * 0.5, sc.y - 60.0)
	st_names = ["Stadium: concessions gate", "Stadium: tailgate lot"]
	rep.append("  Stadium bowl %.0f m x %.0f m (110 x 49 m field inside, ~15k seats) centred world (%.0f, %.0f); lots %.0f m² (~%d cars)" % [bowl_hw * 2, bowl_hl * 2, sc.x, sc.y, lot_area, int(lot_area / 28.0)])

	# ── UNION HILL, after the user's Church Hill map: a SKEWED grid (numbered streets run NE-SW at -48°, cross
	# streets ESE at +29°, not square), the park NW of the circle, the avenue W from the circle along the park,
	# long narrow rowhouse blocks, a church + little green at the bottom. Circle = where "N 22nd" meets the avenue.
	var R := P(62, 505) + uh_sh
	var d1 := Vector2.from_angle(deg_to_rad(-48.0))     # numbered streets
	var d2 := Vector2.from_angle(deg_to_rad(29.0))      # cross streets
	var b_lines := [0.0]                                # numbered streets (offsets along d2), uneven spacing; b=0 runs through the circle
	for s in [58, 66, 52, 72, 60, 64]:
		b_lines.append(b_lines.back() + s)
	for s in [62, 54, 70, 60, 66, 58]:
		b_lines.push_front(b_lines.front() - s)
	a_lines = [0.0]                                     # cross streets (offsets along d1): short, long and very long blocks
	for s in [70, 120, 55, 95, 140, 65, 105]:
		a_lines.append(a_lines.back() + s)
	for s in [85, 130, 60, 110, 75, 150, 90]:
		a_lines.push_front(a_lines.front() - s)
	var shw := 5.5                                      # street half width
	var depth := 11.0                                   # rowhouse depth behind the kerb
	var inv := Transform2D(d1, d2, Vector2.ZERO).affine_inverse()
	var near_campus : Array = Geometry2D.offset_polygon(bpoly, 22.0)
	var region := PackedVector2Array([R + Vector2(8, 14), R + Vector2(-80, 20), R + Vector2(-275, 34), R + Vector2(-285, 175),
		R + Vector2(-190, 262), R + Vector2(60, 262), R + Vector2(60, 14)])
	var park := PackedVector2Array([R + Vector2(-150, -66), R + Vector2(-40, -66), R + Vector2(-16, -44), R + Vector2(-6, -12),
		R + Vector2(-82, 6), R + Vector2(-150, -32)])
	var mnr := R + Vector2(-290, -70)
	var mxr := R + Vector2(65, 265)
	for j in range(int((mnr.y - z0w) / CELL), int((mxr.y - z0w) / CELL) + 1):
		for i in range(int((mnr.x - x0w) / CELL), int((mxr.x - x0w) / CELL) + 1):
			var k := j * W + i
			if kind[k] != EMPTY and kind[k] != TREES: continue
			var c := _cell_c(k)
			var nc := false
			for poly in near_campus:
				if Geometry2D.is_point_in_polygon(c, poly): nc = true
			if nc: continue
			if Geometry2D.is_point_in_polygon(c, park):
				kind[k] = PLAZA
				bname[k] = "Union Hill park"
				continue
			if not Geometry2D.is_point_in_polygon(c, region): continue
			var ab : Vector2 = inv * (c - R)            # skewed coords: x along d1, y along d2
			var sk := sin(deg_to_rad(77.0))             # true distance to a line = skew offset * sin(angle between)
			# irregular grid (user 2026-11-01): uneven street spacing, and some cross streets left out per band, so
			# blocks come in different lengths
			var band := 0
			while band < b_lines.size() - 2 and ab.y > b_lines[band + 1]: band += 1
			var db : float = min(abs(ab.y - b_lines[band]), abs(ab.y - b_lines[band + 1])) * sk   # nearest numbered street
			var da := 1e9                                                                          # nearest cross street in this band
			for li in a_lines.size():
				if _cross_on(band, li):
					da = min(da, abs(ab.x - a_lines[li]) * sk)
			if db <= shw or da <= shw:
				kind[k] = ROAD
			elif db <= shw + depth:                     # houses face the numbered streets (long sides)
				kind[k] = BLD
				bname[k] = "Union Hill rowhouses"
			elif da <= shw + depth * 0.6:
				kind[k] = BLD
				bname[k] = "Union Hill rowhouses"
			else:
				kind[k] = PLAZA                         # back yards / alleys
	# a second roundabout in the MIDDLE of Union Hill, on the street crossing nearest the neighbourhood's centre
	var want := R + Vector2(-125, 135)
	var mid := want
	var md := 1e9
	for bi in range(1, b_lines.size() - 1):
		for li in a_lines.size():
			if not (_cross_on(bi, li) or _cross_on(bi - 1, li)): continue
			var p : Vector2 = R + d1 * a_lines[li] + d2 * b_lines[bi]
			if p.distance_to(want) < md:
				md = p.distance_to(want)
				mid = p
	_fill_poly(_ellipse(mid, 19.0, 19.0), ROAD, [PLAZA, BLD, ROAD])
	_fill_poly(_ellipse(mid, 7.5, 7.5), PLAZA, [ROAD], "Union Hill middle roundabout")
	out_rings.append({"c": mid, "r_out": 19.0, "r_in": 7.5})
	rep.append("  Union Hill middle roundabout at world (%.0f, %.0f)" % [mid.x, mid.y])
	# the avenue: W from the circle along the park's south edge, out of the map
	_path([R, R + Vector2(-82, 12), R + Vector2(-200, 26), R + Vector2(-330, 36)], 7.0)
	_fill_poly(_ellipse(R, 20.0, 20.0), ROAD, [EMPTY, TREES, PLAZA, BLD])
	_fill_poly(_ellipse(R, 8.0, 8.0), PLAZA, [ROAD], "Union Hill circle")
	out_rings.append({"c": R, "r_out": 20.0, "r_in": 8.0})
	# the church + its little green square at the foot of the hill
	var ch := R + Vector2(10, 228)
	_fill_poly(_rect(ch, 24.0, 14.0), PLAZA, [EMPTY, TREES, ROAD, BLD], "church green")
	_fill_poly(_rect(ch + Vector2(-10, 0), 9.0, 6.0), BLD, [PLAZA], "St. church")
	var gz1 := R.y + 262.0
	var best := Vector2.ZERO
	var bd := 1e9
	for r in d["roads"]:
		if r["kind"] == "minor" or (r["pts"] as Array).size() <= 2: continue   # not a 2-point stub: it may lead nowhere (road map 2026-11-02)
		var pts : Array = r["pts"]
		for t in range(pts.size() - 1):
			var q := Geometry2D.get_closest_point_to_segment(R, _sw(pts[t][0], pts[t][1]), _sw(pts[t + 1][0], pts[t + 1][1]))
			if q.distance_to(R) < bd:
				bd = q.distance_to(R)
				best = q
	_path([R, best], 6.0)
	var main_tip := mo + Vector2(-200.0, 262.0)                     # SW end of Main St
	# the long road leaves past the church, down to Main St
	var long_road := [ch + Vector2(30, 0), ch + Vector2(40, 34), P(107, 795) + mid_sh, P(147, 845) + mid_sh, main_tip]
	_path(long_road, 6.0)
	var road_len := 0.0
	for t in range(long_road.size() - 1):
		road_len += long_road[t].distance_to(long_road[t + 1])
	# stops, placed where the map has them (relative to the circle), snapped to the nearest street cell
	var spots := {"UH: corner market (by the circle)": R + Vector2(-18, 32),
		"UH: pub (SW, like Patrick Henry's spot)": R + Vector2(-60, 118),
		"UH: restaurant (cross street)": R + Vector2(-170, 120),
		"UH: bakery-cafe (avenue, by the park)": R + Vector2(-200, 26)}
	uh_names = []
	for nm in spots:
		var p : Vector2 = spots[nm]
		var bestk := -1
		var bdd := 1e9
		for j in range(-8, 9):
			for i in range(-8, 9):
				var k := _idx(p.x + i * CELL, p.y + j * CELL)
				if k >= 0 and kind[k] == ROAD and _cell_c(k).distance_to(p) < bdd:
					bdd = _cell_c(k).distance_to(p)
					bestk = k
		plan_pois[nm] = _cell_c(bestk) if bestk >= 0 else p
		uh_names.append(nm)
	uh_geo = {"R": R, "d1": d1, "d2": d2, "b_lines": b_lines, "shw": shw, "depth": depth, "region": region, "park": park,
		"near": near_campus, "mid": mid, "ch": ch, "spots": spots}
	var cells := 0
	for k in bname:
		if str(bname[k]).begins_with("Union Hill"): cells += 1
	rep.append("  Union Hill: skewed Church Hill grid (streets at -48° / +29°), park NW of the circle, ~%.0f m² of rowhouses+park; circle at world (%.0f, %.0f)" % [cells * CELL * CELL, R.x, R.y])
	rep.append("  Spur from the roundabout to the campus ring road: %.0f m (needs a new gate in the wall)" % bd)
	rep.append("  Long road Union Hill -> Main St: %.0f m" % road_len)

	# ── TIGHT BOUNDARY: everything within ~50 m of a feature, gaps under ~120 m closed ──
	var seed := PackedByteArray()
	seed.resize(W * H)
	for k in W * H:
		seed[k] = 1 if (kind[k] in [ROAD, BLD, DIST, PLAZA, WATER, TREES] or Geometry2D.is_point_in_polygon(_cell_c(k), bpoly)) else 0
	var df := _chamfer(seed)
	var outside := PackedByteArray()
	outside.resize(W * H)
	for k in W * H:
		outside[k] = 0 if df[k] <= 110.0 else 1
		if k % W == 0 or k % W == W - 1 or k / W == 0 or k / W == H - 1:
			outside[k] = 1                        # map edge counts as outside so the closing can't run off the map
	var dout := _chamfer(outside)
	var keep := 0
	for k in W * H:
		if dout[k] <= 60.0 and seed[k] == 0:
			kind[k] = OUTSIDE
		else:
			keep += 1
	rep.append("  NEW drivable area (tight edge, 50 m margin): %.2f km²  (today %.2f km², %.0f%% smaller)" % [keep * CELL * CELL / 1e6, old_rect.get_area() / 1e6, 100.0 - 100.0 * keep * CELL * CELL / old_rect.get_area()])
	if TRIM_PINK:
		_trim_pink(bpoly, rep)

var a_lines := []

## Is cross street li drawn in band bi? Leaving some out per band gives the long blocks.
func _cross_on(bi: int, li: int) -> bool:
	return (bi * 7 + li * 3) % 5 != 0 and (bi + li * 2) % 7 != 3

const FILL := 7     # campus lawn pockets that can't be cut out (inside the ring road) -> need filling
const TRIM_PINK := true

## Cut every dead-zone cell (50 m+ from anything) outside the campus wall; inside the wall, flag it FILL.
func _trim_pink(bpoly: PackedVector2Array, rep: Array) -> void:
	var seed := PackedByteArray()
	seed.resize(W * H)
	for k in W * H:
		seed[k] = 1 if kind[k] in [ROAD, BLD, DIST, PLAZA, WATER] else 0
	var df := _chamfer(seed)
	var cut := 0
	var fill := 0
	var keep := 0
	for k in W * H:
		if kind[k] in [EMPTY, TREES] and df[k] >= 50.0:
			if Geometry2D.is_point_in_polygon(_cell_c(k), bpoly):
				kind[k] = FILL
				fill += 1
			else:
				kind[k] = OUTSIDE
				cut += 1
		if kind[k] != OUTSIDE:
			keep += 1
	rep.append("  PINK REMOVED: cut %.2f km² outside the wall -> drivable area %.2f km² (today %.2f km², %.0f%% smaller)" % [cut * CELL * CELL / 1e6, keep * CELL * CELL / 1e6, old_rect.get_area() / 1e6, 100.0 - 100.0 * keep * CELL * CELL / old_rect.get_area()])
	rep.append("  Lawn pockets inside the campus that can't be cut (shown orange): %.3f km²" % (fill * CELL * CELL / 1e6))
	_fill_pockets(rep)

# ── campus shrink (user 2026-11-01: "pull buildings closer") ────────────────
func _sw(mx: float, my: float) -> Vector2:        # a campus point pulled toward the centre by CF (roads, wall, groves)
	return _w(cx + (mx - cx) * CF, cy + (my - cy) * CF)

func _bshift(b: Dictionary) -> Vector2:            # world shift for a whole building (moves, keeps its size)
	var s := Vector2.ZERO
	var n := 0
	for p in b["parts"]:
		if p.has("c"):
			s += Vector2(p["c"][0], p["c"][1])
			n += 1
		elif p.has("poly"):
			for q in p["poly"]:
				s += Vector2(q[0], q[1])
				n += 1
	if n == 0:
		return Vector2.ZERO
	var c := s / n
	return _w(c.x, c.y) * (CF - 1.0)

func _attach_shift(wpt: Vector2) -> Vector2:       # something outside the wall follows the nearest wall point in
	var best := Vector2.ZERO
	var bd := 1e18
	for p in raw_boundary:
		var q := _w(p[0], p[1])
		if q.distance_squared_to(wpt) < bd:
			bd = q.distance_squared_to(wpt)
			best = q
	return best * (CF - 1.0)

func _dorig(md: Dictionary) -> Vector2:
	var o := _w(md["origin_map"][0], md["origin_map"][1])
	return o + _attach_shift(o)

## Do any two campus buildings now touch (with a 6 m gap for a walk), or a building sit on the ring road?
func _clash_check(d: Dictionary, bpolys: Dictionary, bpoly: PackedVector2Array, rep: Array) -> void:
	var names := bpolys.keys()
	var grown := {}
	for nm in names:
		grown[nm] = []
		for poly in bpolys[nm]:
			for g in Geometry2D.offset_polygon(poly, 3.0):
				grown[nm].append(g)
	var clashes := []
	for i in names.size():
		for j in range(i + 1, names.size()):
			var hit := false
			for a in grown[names[i]]:
				for b in grown[names[j]]:
					if not Geometry2D.intersect_polygons(a, b).is_empty():
						hit = true
			if hit:
				clashes.append("%s / %s" % [names[i], names[j]])
	var ring := []
	for r in d["roads"]:
		if r["kind"] == "minor": continue
		var pts : Array = r["pts"]
		for nm in names:
			if nm in ring: continue
			for poly in bpolys[nm]:
				for v in poly:
					for t in range(pts.size() - 1):
						var a := _sw(pts[t][0], pts[t][1])
						var b := _sw(pts[t + 1][0], pts[t + 1][1])
						if Geometry2D.get_closest_point_to_segment(v, a, b).distance_to(v) < ROAD_HW[r["kind"]] + 3.0:
							if not (nm in ring): ring.append(nm)
	var ring_area := 0.0
	for k in W * H:
		if Geometry2D.is_point_in_polygon(_cell_c(k), bpoly):
			ring_area += CELL * CELL
	rep.append("CAMPUS SHRINK f=%.2f: inside the wall %.2f km²; building clashes: %d %s; on the ring road: %d %s" % [CF, ring_area / 1e6, clashes.size(), str(clashes), ring.size(), str(ring)])

# ── fill the campus lawn pockets with features (user 2026-11-01, instead of pulling buildings in) ──
var featcol := {}       # cell -> render colour override
const FEATURES := {
	# nearest-building keyword -> [feature, kind, colour, stop name or ""]
	"Student Union": ["Faculty & visitor lot + Student Union loading dock", DIST, Color(0.6, 0.6, 0.62), "Campus: Student Union dock"],
	"Admissions": ["Visitor lot + campus info kiosk", DIST, Color(0.6, 0.6, 0.62), ""],
	"Residence": ["Dorm lot + tennis/basketball courts", DIST, Color(0.35, 0.55, 0.75), ""],
	"Dorm Groves": ["Intramural fields", PLAZA, Color(0.45, 0.85, 0.55), ""],
	"Dining": ["Campus farm + Saturday farmers' market lot", PLAZA, Color(0.8, 0.65, 0.3), "Campus: farmers' market"],
	"Fieldhouse": ["Practice fields", PLAZA, Color(0.45, 0.85, 0.55), ""],
	"Library": ["Reading garden + arboretum", TREES, Color(0.2, 0.5, 0.3), ""],
	"Chapel": ["Memorial garden", TREES, Color(0.2, 0.5, 0.3), ""],
	"Observatory": ["Dark-sky lawn + telescope pads", PLAZA, Color(0.5, 0.45, 0.7), ""],
	"North Forest": ["Forest trailhead lot", DIST, Color(0.6, 0.6, 0.62), ""],
}
const FALLBACK := ["Food-truck plaza", DIST, Color(0.9, 0.5, 0.4), "Campus: food-truck plaza"]
const OPEN := ["(left open: lawn)", PLAZA, Color(0.68, 0.9, 0.55), ""]
const BY_RANK := [
	["Intramural fields (W, by the dorm groves)", PLAZA, Color(0.3, 0.75, 0.45), ""],
	["Faculty lot + Student Union loading dock (E)", DIST, Color(0.6, 0.6, 0.62), "Campus: Student Union dock"],
	["Campus farm + Saturday farmers' market lot (S)", PLAZA, Color(0.85, 0.65, 0.25), "Campus: farmers' market"],
	["(left open: lawn, SW)", PLAZA, Color(0.68, 0.9, 0.55), ""],
	["(left open: meadow by the forest)", PLAZA, Color(0.68, 0.9, 0.55), ""],
	["Tennis + basketball courts (N, by Brewery Row)", DIST, Color(0.35, 0.55, 0.8), ""],
	["(left open: lawn, far N)", PLAZA, Color(0.68, 0.9, 0.55), ""],
]

func _fill_pockets(rep: Array) -> void:
	var bcells := []
	for k in bname:
		if kind[k] == BLD or str(bname[k]) in ["Dorm Groves", "North Forest"]:
			bcells.append(k)
	var seen := {}
	var pockets := []
	for k in W * H:
		if kind[k] != FILL or seen.has(k): continue
		var stack := [k]
		seen[k] = true
		var cells := []
		while not stack.is_empty():
			var c : int = stack.pop_back()
			cells.append(c)
			for off in [-1, 1, -W, W]:
				var nk : int = c + off
				if nk < 0 or nk >= W * H or seen.has(nk) or kind[nk] != FILL: continue
				if abs((nk % W) - (c % W)) > 1: continue
				seen[nk] = true
				stack.append(nk)
		var s := Vector2.ZERO
		for c in cells: s += _cell_c(c)
		pockets.append({"cells": cells, "c": s / cells.size()})
	pockets.sort_custom(func(a, b): return a["cells"].size() > b["cells"].size())
	rep.append("")
	rep.append("CAMPUS POCKETS -> FEATURES:")
	var used := {}
	var n := 0
	for p in pockets:
		var area : float = p["cells"].size() * CELL * CELL
		var near := ""
		var bd := 1e9
		for k in bcells:
			var dd : float = _cell_c(k).distance_to(p["c"])
			if dd < bd:
				bd = dd
				near = bname[k]
		if area < 600.0:                            # slivers: plant trees
			for c in p["cells"]:
				kind[c] = TREES
			continue
		# hand-picked per pocket (largest first); user: leave some of the spaces open
		var f : Array = BY_RANK[n] if n < BY_RANK.size() else OPEN
		n += 1
		for c in p["cells"]:
			kind[c] = f[1]
			featcol[c] = f[2]
		out_features.append({"type": f[0], "cells": p["cells"], "stop": f[3]})
		var c0 : Vector2 = p["c"]
		if f[3] != "":
			var stop : String = f[3] if not plan_pois.has(f[3]) else "%s %d" % [f[3], n]
			plan_pois[stop] = c0
			campus_names.append(stop)
		rep.append("  %d. %-52s %6.0f m²  near %-22s world (%.0f, %.0f)%s" % [n, f[0], area, near, c0.x, c0.y, ("  STOP" if f[3] != "" else "")])

var campus_names := []

# ── export: the plan as vectors for the game (res://data/campus/heights_plan.json) ──────────────────────────
var out_roads := []
var out_rings := []
var out_stadium := {}
var out_features := []
var uh_geo := {}
const PLAN_JSON := "res://data/campus/heights_plan.json"
# plan stop -> the venue name the game uses (VenueAccounts.NAMED). Original names, not the real Church Hill shops.
const VENUE := {
	"UH: corner market (by the circle)": "Circle Market",
	"UH: pub (SW, like Patrick Henry's spot)": "The Steeple Tavern",
	"UH: restaurant (cross street)": "Rowhouse Kitchen",
	"UH: bakery-cafe (avenue, by the park)": "Parkside Bakehouse",
	"Campus: Student Union dock": "Student Union Dock",
	"Campus: farmers' market": "Campus Farmers' Market",
}
const STADIUM_VENUE := "Bluffside Stadium Concessions"

func _v(p: Vector2) -> Array:
	return [snappedf(p.x, 0.01), snappedf(p.y, 0.01)]

func _vs(pts: Array) -> Array:
	var out := []
	for p in pts:
		out.append(_v(p))
	return out

func _inside_uh(p: Vector2) -> bool:
	if not Geometry2D.is_point_in_polygon(p, uh_geo["region"]) or Geometry2D.is_point_in_polygon(p, uh_geo["park"]):
		return false
	for poly in uh_geo["near"]:
		if Geometry2D.is_point_in_polygon(p, poly):
			return false
	if _church_rect().grow(4.0).has_point(p):          # no street runs through the church + its green
		return false
	return true

## St. Alban's in the game: front on the green's south edge, facing south, ~36 m deep (heights_plan_area.gd)
func _church_rect() -> Rect2:
	var ch : Vector2 = uh_geo["ch"]
	return Rect2(Vector2(ch.x - 26.0, ch.y + 14.0 - 37.0), Vector2(52.0, 38.0))

## user 2026-11-02 "make sure the roads connect": every Union Hill road end that meets nothing is joined to the
## nearest point on another road (the long road in by the church, grid streets cut by the park / the edge).
func _link_dead_ends(roads: Array) -> void:
	var zone : Array = Geometry2D.offset_polygon(uh_geo["region"], 25.0)
	var polys : Array = []
	for r in roads:
		var pts : Array = []
		for p in r["pts"]:
			pts.append(Vector2(p[0], p[1]))
		polys.append(pts)
	var links := 0
	for i in polys.size():
		var pts : Array = polys[i]
		if pts.size() < 2 or (pts[0] as Vector2).distance_to(pts.back()) < 1.0:
			continue
		for e in [pts[0], pts.back()]:
			var inside := false
			for z in zone:
				if Geometry2D.is_point_in_polygon(e, z): inside = true
			if not inside:
				continue
			var best := Vector2.INF
			var bd := 1e9
			var joined := false
			for j in polys.size():
				if j == i: continue
				var pj : Array = polys[j]
				for k in range(pj.size() - 1):
					var q := Geometry2D.get_closest_point_to_segment(e, pj[k], pj[k + 1])
					var dd := q.distance_to(e)
					if dd < 9.0:
						joined = true
					if dd < bd:
						bd = dd
						best = q
			if joined or bd > 90.0:
				continue
			# don't link straight through the church
			var hit := false
			for t in 11:
				if _church_rect().has_point((e as Vector2).lerp(best, t / 10.0)): hit = true
			if hit:
				continue
			roads.append({"kind": "street", "pts": _vs([e, best])})
			polys.append([e, best])
			links += 1
	print("[plan] Union Hill: linked %d dead-end street ends" % links)

## the runs of a straight line (o + t*dir, t in [t0,t1]) that lie inside Union Hill, as 2-point segments
func _runs(o: Vector2, dir: Vector2, t0: float, t1: float) -> Array:
	var out := []
	var start := INF
	var t := t0
	while t <= t1 + 0.01:
		var ins := _inside_uh(o + dir * t)
		if ins and start == INF:
			start = t
		if (not ins or t + 2.0 > t1 + 0.01) and start != INF:
			var e := t if ins else t - 2.0
			if e - start >= 10.0:
				out.append([o + dir * start, o + dir * e])
			start = INF
		t += 2.0
	return out

func _export(bpoly: PackedVector2Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2611
	var R : Vector2 = uh_geo["R"]
	var d1 : Vector2 = uh_geo["d1"]
	var d2 : Vector2 = uh_geo["d2"]
	var bl : Array = uh_geo["b_lines"]
	var shw : float = uh_geo["shw"]
	var depth : float = uh_geo["depth"]
	var sk := sin(deg_to_rad(77.0))
	var n1 := Vector2(-d1.y, d1.x)                        # perpendicular to the numbered streets
	var roads := []
	for r in out_roads:
		roads.append({"kind": r["kind"], "pts": _vs(r["pts"])})
	for ring in out_rings:                                # roundabouts = a closed street ring round the island
		var pts := []
		var rc : float = (ring["r_out"] + ring["r_in"]) * 0.5
		for t in 29:
			pts.append(ring["c"] + Vector2.from_angle(TAU * t / 28.0) * rc)
		roads.append({"kind": "ring", "hw": (ring["r_out"] - ring["r_in"]) * 0.5, "pts": _vs(pts), "island": _v(ring["c"]), "island_r": ring["r_in"]})
	# Union Hill streets: numbered streets (constant b, along d1) + cross streets (constant a, along d2) per band
	for b in bl:
		for seg in _runs(R + d2 * b, d1, -700.0, 700.0):
			roads.append({"kind": "street", "pts": _vs(seg)})
	for bi in range(bl.size() - 1):
		for li in a_lines.size():
			if not _cross_on(bi, li): continue
			var o : Vector2 = R + d1 * a_lines[li] + d2 * bl[bi]
			for seg in _runs(o, d2, 0.0, bl[bi + 1] - bl[bi]):
				roads.append({"kind": "street", "pts": _vs(seg)})
	# the user's blue roads (marked on the road map, 2026-11-02), relative to the circle R + the middle roundabout
	var uh_mid : Vector2 = uh_geo["mid"]
	uh_extra = [
		[R + Vector2(-114, 34), R + Vector2(-124, 62), R + Vector2(-130, 92), R + Vector2(-126, 128), uh_mid + Vector2(0, -12)],   # avenue -> middle roundabout (curve)
		[R + Vector2(50, 120), R + Vector2(56, 156), R + Vector2(60, 190)],                                                  # east edge -> the long road
		[R + Vector2(-26, 226), R + Vector2(-16, 244), R + Vector2(-8, 260)]]                                               # the south diagonal
	for pts in uh_extra:
		roads.append({"kind": "street", "pts": _vs(pts)})
	_link_dead_ends(roads)
	# rowhouses: both long sides of every block, units 5.5-7.5 m wide, 2-3 storeys, painted-brick colours
	var houses := []
	var yaw := atan2(-d1.y, d1.x)                         # local +X along d1 (district box convention)
	var avoid := [[uh_geo["mid"], 27.0], [R, 28.0], [uh_geo["ch"], 30.0]]
	for bi in range(bl.size() - 1):
		var active := []
		for li in a_lines.size():
			if _cross_on(bi, li): active.append(a_lines[li])
		for side in [0, 1]:
			var b : float = (bl[bi] + (shw + depth * 0.5) / sk) if side == 0 else (bl[bi + 1] - (shw + depth * 0.5) / sk)
			var street_b : float = bl[bi] if side == 0 else bl[bi + 1]
			for k in range(active.size() - 1):
				var a : float = active[k] + (shw + 1.5) / sk
				var a_end : float = active[k + 1] - (shw + 1.5) / sk
				while a < a_end - 5.0:
					var w := rng.randf_range(5.5, 7.5)
					if a + w > a_end: w = a_end - a
					var c : Vector2 = R + d1 * (a + w * 0.5) + d2 * b
					var ok := _inside_uh(c)
					for av in avoid:
						if c.distance_to(av[0]) < av[1]: ok = false
					if _near_extra(c, shw + depth * 0.5 + 0.8): ok = false        # the user's new blue roads run here
					if ok:
						var face : Vector2 = n1 if n1.dot((R + d1 * (a + w * 0.5) + d2 * street_b) - c) > 0 else -n1
						houses.append({"c": _v(c), "half": [snappedf(w * 0.5 - 0.15, 0.01), snappedf(depth * 0.5, 0.01)], "yaw": snappedf(yaw, 0.0001),
							"h": snappedf(rng.randf_range(7.5, 11.5), 0.1), "col": rng.randi() % 6, "out": _v(face)})
					a += w
	_frontage_houses(houses, roads, rng, yaw, shw, depth, avoid)
	_infill_rows(houses, roads, rng, shw, depth, avoid)
	# Union Hill stops: the rowhouse nearest each planned spot becomes the shop (taller, its own colour)
	var pois := {}
	for spot in uh_geo["spots"]:
		var p : Vector2 = uh_geo["spots"][spot]
		var bi := -1
		var bd := 1e9
		for i in houses.size():
			if houses[i].has("tag"): continue
			var dd := Vector2(houses[i]["c"][0], houses[i]["c"][1]).distance_to(p)
			if dd < bd:
				bd = dd
				bi = i
		var h : Dictionary = houses[bi]
		var nm : String = VENUE[spot]
		h["tag"] = nm
		h["h"] = 12.5
		h["col"] = 6
		var hc := Vector2(h["c"][0], h["c"][1])
		var out := Vector2(h["out"][0], h["out"][1])
		pois[nm] = {"pos": _v(hc + out * h["half"][1]), "out": _v(out)}
	var union_hill := {"houses": houses, "park": _vs(uh_geo["park"]), "pois": pois,
		"church": {"c": _v(uh_geo["ch"] + Vector2(-10, 0)), "half": [9.0, 6.0], "h": 14.0, "steeple": 30.0},
		"green": _vs(_rect(uh_geo["ch"], 24.0, 14.0))}
	# stadium
	var sc : Vector2 = out_stadium["c"]
	var stadium := {"c": _v(sc), "hl": out_stadium["hl"], "hw": out_stadium["hw"], "lots": [], "pois": {}}
	for lot in out_stadium["lots"]:
		stadium["lots"].append({"c": _v(lot["c"]), "half": _v(lot["half"]), "kind": lot["kind"]})
	stadium["pois"][STADIUM_VENUE] = {"pos": _v(sc + Vector2(out_stadium["hw"], 0)), "out": [1.0, 0.0],
		"box": {"c": _v(sc), "half": [out_stadium["hw"], out_stadium["hl"]], "h": 18.0}}
	stadium["tailgate"] = _v(out_stadium["lots"][0]["c"])
	# campus pocket features (outline polygons) + their stops at the edge nearest a road
	var feats := []
	var cpois := {}
	for f in out_features:
		var cells : Array = f["cells"]
		var mask := {}
		for c in cells: mask[c] = true
		var loops := _contours(mask)
		if loops.is_empty(): continue
		loops.sort_custom(func(x, y): return x.size() > y.size())
		var poly := _rdp_loop(loops[0], 3.0)
		var type := "lawn"
		var t : String = f["type"]
		if t.contains("Intramural"): type = "fields"
		elif t.contains("farm"): type = "farm"
		elif t.contains("lot"): type = "lot"
		elif t.contains("courts"): type = "courts"
		feats.append({"type": type, "label": t, "poly": _vs(poly)})
		if f["stop"] != "":
			# a pocket is 50 m+ from every road by definition: find the road cell nearest its EDGE, and lay a short
			# driveway from that road to the pocket so the stop's curb is on tarmac
			var best := Vector2.ZERO
			var road := Vector2.ZERO
			var bd := 1e9
			var edge_cells := []
			for c in cells:
				for off in [-1, 1, -W, W]:
					if not mask.has(c + off):
						edge_cells.append(c)
						break
			var road_cells := []
			for k in W * H:
				if kind[k] == ROAD and Geometry2D.is_point_in_polygon(_cell_c(k), bpoly):
					road_cells.append(k)
			for c in edge_cells:
				var cc := _cell_c(c)
				for k in road_cells:
					var dd := _cell_c(k).distance_squared_to(cc)
					if dd < bd:
						bd = dd
						best = cc
						road = _cell_c(k)
			roads.append({"kind": "street", "pts": _vs([road, best])})
			var out := (road - best).normalized()
			var nm : String = VENUE[f["stop"]]
			var big : bool = type == "lot"
			var half := Vector2(7.0, 4.0) if big else Vector2(5.0, 3.0)
			cpois[nm] = {"pos": _v(best), "out": _v(out),
				"box": {"c": _v(best - out * (half.y + 0.5)), "half": _v(half), "yaw": snappedf(atan2(out.x, out.y), 0.0001), "h": 5.0 if big else 3.6}}
	# the tight edge: loops round everything kept; trees outside, an invisible wall just outside the line
	var keep := {}
	for k in W * H:
		if kind[k] != OUTSIDE: keep[k] = true
	var edge := []
	var trees := []
	var walls := []
	for lp in _contours(keep):
		if lp.size() < 12: continue
		var poly := _rdp_loop(lp, 5.0)
		edge.append(_vs(poly))
		for i in poly.size():
			var a : Vector2 = poly[i]
			var b : Vector2 = poly[(i + 1) % poly.size()]
			var seg := b - a
			if seg.length() < 0.5: continue
			var n := Vector2(-seg.y, seg.x).normalized()
			var mid := (a + b) * 0.5
			var kk := _idx(mid.x + n.x * 6.0, mid.y + n.y * 6.0)
			if kk >= 0 and keep.has(kk): n = -n           # n points OUT of the drivable area
			walls.append([_v(a + n * 2.0), _v(b + n * 2.0)])
			var s := 0.0
			while s < seg.length():
				for row in [7.0, 15.0, 24.0]:
					var p : Vector2 = a + seg.normalized() * (s + rng.randf_range(-2.0, 2.0)) + n * (row + rng.randf_range(-2.5, 2.5))
					var pk := _idx(p.x, p.y)
					if pk >= 0 and not keep.has(pk):
						trees.append(_v(p))
				s += 8.0
	var data := {"version": 1, "note": "tools/heights_plan_gen.gd — The Heights re-layout approved 2026-11-01",
		"roads": roads, "union_hill": union_hill, "stadium": stadium,
		"campus": {"features": feats, "pois": cpois}, "edge": edge, "edge_trees": trees, "edge_walls": walls}
	var f := FileAccess.open(PLAN_JSON, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	print("[plan] wrote %s: %d roads, %d rowhouses, %d campus features, %d edge loops, %d edge trees, stops %s" % [PLAN_JSON,
		roads.size(), houses.size(), feats.size(), edge.size(), trees.size(), str(pois.keys() + stadium["pois"].keys() + cpois.keys())])

## outline loops of a cell set (cell index -> true), as world points round the cell corners
func _contours(mask: Dictionary) -> Array:
	var nxt := {}                                       # corner key -> [next corner keys]
	var add := func(a: Vector2i, b: Vector2i):
		if not nxt.has(a): nxt[a] = []
		nxt[a].append(b)
	for k in mask:
		var i : int = k % W
		var j : int = k / W
		if not mask.has(k - W) or j == 0: add.call(Vector2i(i, j), Vector2i(i + 1, j))
		if not mask.has(k + 1) or i == W - 1: add.call(Vector2i(i + 1, j), Vector2i(i + 1, j + 1))
		if not mask.has(k + W) or j == H - 1: add.call(Vector2i(i + 1, j + 1), Vector2i(i, j + 1))
		if not mask.has(k - 1) or i == 0: add.call(Vector2i(i, j + 1), Vector2i(i, j))
	var loops := []
	for s in nxt.keys():
		while not nxt[s].is_empty():
			var loop := []
			var cur : Vector2i = s
			while true:
				var lst : Array = nxt[cur]
				if lst.is_empty(): break
				var nx : Vector2i = lst.pop_back()
				loop.append(Vector2(x0w + cur.x * CELL, z0w + cur.y * CELL))
				cur = nx
				if cur == s: break
			if loop.size() >= 3:
				loops.append(loop)
	return loops

func _rdp(pts: Array, eps: float) -> Array:
	if pts.size() < 3: return pts
	var a : Vector2 = pts[0]
	var b : Vector2 = pts.back()
	var bi := 0
	var bd := 0.0
	for i in range(1, pts.size() - 1):
		var dd : float = Geometry2D.get_closest_point_to_segment(pts[i], a, b).distance_to(pts[i])
		if dd > bd:
			bd = dd
			bi = i
	if bd <= eps: return [a, b]
	var l := _rdp(pts.slice(0, bi + 1), eps)
	var r := _rdp(pts.slice(bi), eps)
	l.pop_back()
	return l + r

func _rdp_loop(loop: Array, eps: float) -> Array:
	var far := 0
	for i in loop.size():
		if loop[i].distance_to(loop[0]) > loop[far].distance_to(loop[0]): far = i
	var l := _rdp(loop.slice(0, far + 1), eps)
	var r := _rdp(loop.slice(far) + [loop[0]], eps)
	l.pop_back()
	r.pop_back()
	return l + r

var uh_extra : Array = []
func _near_extra(c: Vector2, d: float) -> bool:
	for pts in uh_extra:
		for k in range(pts.size() - 1):
			if Geometry2D.get_closest_point_to_segment(c, pts[k], pts[k + 1]).distance_to(c) < d:
				return true
	return false

## rowhouses lining both sides of the curved blue road (the user: "you might need new buildings to fit along the
## new roads") — the approved Union Hill variants, facing the road, wherever nothing else stands
func _frontage_houses(houses: Array, roads: Array, rng: RandomNumberGenerator, _grid_yaw: float, shw: float, depth: float, avoid: Array) -> void:
	var added := 0
	var pts : Array = uh_extra[0]
	for k in range(pts.size() - 1):
		var a : Vector2 = pts[k]
		var b : Vector2 = pts[k + 1]
		var t := (b - a).normalized()
		var n := Vector2(-t.y, t.x)
		var L := a.distance_to(b)
		for side in [-1.0, 1.0]:
			var s := 4.0
			while s < L - 4.0:
				var w := rng.randf_range(5.5, 7.5)
				var c : Vector2 = a + t * (s + w * 0.5) + n * float(side) * (shw + depth * 0.5)
				var ok := _inside_uh(c) or Geometry2D.is_point_in_polygon(c, uh_geo["region"])
				for av in avoid:
					if c.distance_to(av[0]) < av[1]: ok = false
				for h in houses:
					if Vector2(h["c"][0], h["c"][1]).distance_to(c) < 8.0: ok = false
				for r in roads:                                   # not on top of any other street
					var rp : Array = r["pts"]
					for q in range(rp.size() - 1):
						var pa := Vector2(rp[q][0], rp[q][1])
						var pb := Vector2(rp[q + 1][0], rp[q + 1][1])
						if pa.distance_to(a) < 0.5 and pb.distance_to(b) < 0.5: continue
						if Geometry2D.get_closest_point_to_segment(c, pa, pb).distance_to(c) < shw + depth * 0.5 - 0.5:
							ok = false
				if ok:
					var face : Vector2 = -n * float(side)
					houses.append({"c": _v(c), "half": [snappedf(w * 0.5 - 0.15, 0.01), snappedf(depth * 0.5, 0.01)],
						"yaw": snappedf(atan2(-t.y, t.x), 0.0001), "h": snappedf(rng.randf_range(7.5, 11.5), 0.1),
						"col": rng.randi() % 6, "out": _v(face)})
					added += 1
				s += w
	print("[plan] Union Hill: %d rowhouses along the new curved road" % added)

## the user's BLUE marks on the Union Hill aerial (2026-11-02, "put houses or buildings"): a short row of three
## rowhouses at each, facing the nearest street (relative to the circle R, like the blue roads)
func _infill_rows(houses: Array, roads: Array, rng: RandomNumberGenerator, shw: float, depth: float, avoid: Array) -> void:
	var R : Vector2 = uh_geo["R"]
	var added := 0
	for mark in [R + Vector2(-165, 142), R + Vector2(22, 121), R + Vector2(-91, 241)]:
		# nearest street to the mark
		var bq := Vector2.ZERO
		var bt := Vector2.RIGHT
		var bd := 1e9
		for r in roads:
			var rp : Array = r["pts"]
			for q in range(rp.size() - 1):
				var pa := Vector2(rp[q][0], rp[q][1])
				var pb := Vector2(rp[q + 1][0], rp[q + 1][1])
				var cq := Geometry2D.get_closest_point_to_segment(mark, pa, pb)
				if cq.distance_to(mark) < bd and pa.distance_to(pb) > 1.0:
					bd = cq.distance_to(mark)
					bq = cq
					bt = (pb - pa).normalized()
		var n := Vector2(-bt.y, bt.x)
		if n.dot(mark - bq) < 0: n = -n
		for k in [-1, 0, 1]:
			var w := rng.randf_range(5.8, 7.2)
			var c : Vector2 = bq + bt * (float(k) * 7.0) + n * (shw + depth * 0.5)
			var ok := true
			for av in avoid:
				if c.distance_to(av[0]) < av[1]: ok = false
			for h in houses:
				if Vector2(h["c"][0], h["c"][1]).distance_to(c) < 6.5: ok = false
			for r in roads:
				var rp2 : Array = r["pts"]
				for q in range(rp2.size() - 1):
					if Geometry2D.get_closest_point_to_segment(c, Vector2(rp2[q][0], rp2[q][1]), Vector2(rp2[q + 1][0], rp2[q + 1][1])).distance_to(c) < shw + depth * 0.5 - 0.5:
						ok = false
			if ok:
				houses.append({"c": _v(c), "half": [snappedf(w * 0.5 - 0.15, 0.01), snappedf(depth * 0.5, 0.01)],
					"yaw": snappedf(atan2(-bt.y, bt.x), 0.0001), "h": snappedf(rng.randf_range(7.5, 11.5), 0.1),
					"col": rng.randi() % 6, "out": _v(-n)})
				added += 1
	print("[plan] Union Hill: %d infill rowhouses at the blue marks" % added)
