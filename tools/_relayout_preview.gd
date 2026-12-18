# Preview: NEW HEIGHTS (user 2026-11-07) - a separate test map, the old Heights stays. Scott's Addition (Brewery Row) on
# the north of the campus loop and Union Hill (Church Hill) on the west, both laid in rows that follow the loop; Main
# Street IS the loop on the south bend; the stadium at the south-east corner with its big lot curving along the loop.
# Godot --headless --path . -s res://tools/_relayout_preview.gd
extends SceneTree

const CELL := 2.0
const OUT := "res://bot_reports/relayout_preview.png"
var _s = null
var _f := 0
var x0 := 0.0
var z0 := 0.0
var W := 0
var H := 0
var img : Image

# the campus loop as a smooth frame: point, tangent, outward normal every FSTEP metres of wall
const FSTEP := 2.0
var FP := PackedVector2Array()
var FT := PackedVector2Array()
var FN := PackedVector2Array()
var FL := 0.0

const C_MILL := Color(0.62, 0.50, 0.38)
const C_MAIN := Color(0.92, 0.18, 0.18)
const C_ROAD := Color(0.55, 0.55, 0.55)
const C_NEWROAD := Color(0.72, 0.72, 0.70)
const C_MSROAD := Color(1.0, 0.45, 0.45)

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.set("skip_dressing", true)
	root.add_child(_s)

func _px(p: Vector2) -> Vector2i:
	return Vector2i(int((p.x - x0) / CELL), int((p.y - z0) / CELL))

func _dot(p: Vector2, r: int, c: Color) -> void:
	var q := _px(p)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy <= r * r and q.x + dx >= 0 and q.y + dy >= 0 and q.x + dx < W and q.y + dy < H:
				img.set_pixel(q.x + dx, q.y + dy, c)

func _seg(a: Vector2, b: Vector2, hw: float, c: Color) -> void:
	var L := a.distance_to(b)
	var t := 0.0
	while t <= L:
		_dot(a.lerp(b, t / maxf(L, 0.01)), maxi(1, int(hw / CELL)), c)
		t += CELL

func _fill(poly: PackedVector2Array, c: Color, outline_only := false) -> void:
	if outline_only:
		for i in poly.size():
			_seg(poly[i], poly[(i + 1) % poly.size()], 1.0, c)
		return
	var lo := poly[0]
	var hi := poly[0]
	for p in poly:
		lo = lo.min(p); hi = hi.max(p)
	for y in range(int(lo.y), int(hi.y) + 1, int(CELL)):
		for x in range(int(lo.x), int(hi.x) + 1, int(CELL)):
			var p := Vector2(x, y)
			if Geometry2D.is_point_in_polygon(p, poly):
				var q := _px(p)
				if q.x >= 0 and q.y >= 0 and q.x < W and q.y < H: img.set_pixel(q.x, q.y, c)

func _box_poly(c: Vector2, hx: float, hz: float, yaw: float) -> PackedVector2Array:
	var ax := Vector2(cos(yaw), -sin(yaw))
	var az := Vector2(sin(yaw), cos(yaw))
	return PackedVector2Array([c + ax * hx + az * hz, c - ax * hx + az * hz, c - ax * hx - az * hz, c + ax * hx - az * hz])

func _bowl(c: Vector2, hl: float, hw: float, ang: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var s := hl - hw
	for t in 17:
		var a := PI + PI * t / 16.0
		out.append(c + Vector2(cos(a) * hw, -s + sin(a) * hw).rotated(ang))
	for t in 17:
		var a := PI * t / 16.0
		out.append(c + Vector2(cos(a) * hw, s + sin(a) * hw).rotated(ang))
	return out

# ── loop frame ──────────────────────────────────────────────────────────────────────────────────────────────────────
func _build_frame(wall: PackedVector2Array) -> void:
	var cen := Vector2.ZERO
	for p in wall: cen += p
	cen /= wall.size()
	var n := wall.size()
	var carry := 0.0
	for i in n:
		var a := wall[i]
		var b := wall[(i + 1) % n]
		var L := a.distance_to(b)
		var t := carry
		while t < L:
			FP.append(a.lerp(b, t / L))
			t += FSTEP
		carry = t - L
	FL = FP.size() * FSTEP
	var m := FP.size()
	var K := 15                                      # ±30 m: the curve, not the wall's little kinks
	for i in m:
		var t := (FP[(i + K) % m] - FP[(i - K + m) % m]).normalized()
		FT.append(t)
	# smoothing the points too keeps every offset row clean
	var sp := PackedVector2Array()
	for i in m:
		var acc := Vector2.ZERO
		for k in range(-K, K + 1):
			acc += FP[(i + k + m) % m]
		sp.append(acc / (2 * K + 1))
	for i in m:
		var nm := Vector2(-FT[i].y, FT[i].x)
		if nm.dot(sp[i] - cen) < 0.0: nm = -nm
		FN.append(nm)
	# rows follow a SMOOTHED loop (±70 m) so streets don't copy every wobble of the wall; pushed out wherever the
	# smoothing cut inside the real wall, so nothing ends up on campus
	var K2 := 35
	var base := PackedVector2Array()
	for i in m:
		var acc := Vector2.ZERO
		for k in range(-K2, K2 + 1):
			acc += FP[(i + k + m) % m]
		var b := acc / (2 * K2 + 1)
		b += FN[i] * maxf(0.0, (FP[i] - b).dot(FN[i]))
		base.append(b)
	for i in m:
		var acc2 := Vector2.ZERO
		for k in range(-8, 9):
			acc2 += base[(i + k + m) % m]
		FP[i] = acc2 / 17.0
	print("[preview] loop frame: %.0f m round, %d samples" % [FL, m])

# ── export for Blender (user 2026-11-07: "build in Blender") — Godot world x / z ──────────────────────────────────
const EXPORT := "C:/Users/lsosb/Desktop/viben liquid bliss/art work/buildings 3d/new_heights/new_heights_layout.json"
var EX : Dictionary = {}

func _v(p: Vector2) -> Array:
	return [snappedf(p.x, 0.01), snappedf(p.y, 0.01)]

func _arc_pts(s0: float, s1: float, d: float, step := 6.0) -> Array:
	var out : Array = []
	var n := maxi(1, int(ceil(absf(s1 - s0) / step)))
	for k in n + 1:
		out.append(_v(_at(lerpf(s0, s1, float(k) / n), d)))
	return out

## a block / lot outline between arc s0..s1 and offsets d0..d1 (curved long sides, straight radial ends)
func _band_pts(s0: float, s1: float, d0: float, d1: float, step := 6.0) -> Array:
	var out : Array = _arc_pts(s0, s1, d0, step)
	var back : Array = _arc_pts(s1, s0, d1, step)
	out.append_array(back)
	return out

## a building lot for Blender: its front edge (on the street side), which way the street is, how deep it runs
func _lot(s0: float, s1: float, d_front: float, street_out: float, depth: float, extra := {}) -> Dictionary:
	var sm := (s0 + s1) * 0.5
	var nrm := FN[_fi(sm)] * street_out
	var e := {"p0": _v(_at(s0, d_front)), "p1": _v(_at(s1, d_front)), "out": _v(nrm), "depth": depth}
	e.merge(extra)
	return e

func _wrap(x: float) -> float:
	return fposmod(x + FL * 0.5, FL) - FL * 0.5

func _fi(s: float) -> int:
	return int(round(fposmod(s, FL) / FSTEP)) % FP.size()

## a point d metres out from the loop at arc length s
func _at(s: float, d: float) -> Vector2:
	var i := _fi(s)
	return FP[i] + FN[i] * d

func _s_of(p: Vector2) -> float:
	var bi := 0
	var bd := INF
	for i in FP.size():
		var dd := FP[i].distance_squared_to(p)
		if dd < bd: bd = dd; bi = i
	return bi * FSTEP

func _wall_d(p: Vector2) -> float:
	var i := int(_s_of(p) / FSTEP)
	return (p - FP[i]).dot(FN[i])

## a curve d out from the loop between s0 and s1 (drawn as a road)
func _arc_road(s0: float, s1: float, d: float, hw: float, c: Color) -> void:
	var s := s0
	var prev := _at(s0, d)
	while s < s1:
		s = minf(s + 6.0, s1)
		var q := _at(s, d)
		_seg(prev, q, hw, c)
		prev = q

## a building on the curve: frontage from arc s0 to s1 measured at offset d_in (its street side), depth along the normal
func _curve_bldg(s0: float, s1: float, d0: float, d1: float, c: Color) -> void:
	var poly := PackedVector2Array()
	var steps := maxi(1, int((s1 - s0) / 4.0))
	for k in steps + 1:
		poly.append(_at(lerpf(s0, s1, float(k) / steps), d0))
	for k in range(steps, -1, -1):
		poly.append(_at(lerpf(s0, s1, float(k) / steps), d1))
	_fill(poly, c)

## arc length at the loop that gives `metres` of frontage at offset d (the rows further out are longer on the convex bends)
func _ds_for(s: float, d: float, metres: float) -> float:
	var a := _at(s, d)
	var b := _at(s + 8.0, d)
	var scale := a.distance_to(b) / 8.0
	return metres / maxf(scale, 0.3)

func _process(_d: float) -> bool:
	_f += 1
	if _f < 3: return false
	var lo := Vector2(-950, -850)
	var hi := Vector2(900, 1150)
	x0 = lo.x; z0 = lo.y
	W = int((hi.x - lo.x) / CELL); H = int((hi.y - lo.y) / CELL)
	img = Image.create(W, H, false, Image.FORMAT_RGB8)
	img.fill(Color(0.10, 0.12, 0.10))
	var wall := PackedVector2Array()
	for p in _s._data["boundary"]:
		wall.append(_s._w(float(p[0]), float(p[1])))
	_fill(wall, Color(0.16, 0.22, 0.15))
	_build_frame(wall)

	# where the ring road runs (metres outside the wall)
	var ring_off := 0.0
	var rn := 0
	for r in _s._data["roads"]:
		if not (str(r["kind"]) in ["main", "major"]) or (r["pts"] as Array).size() < 200: continue
		for p in r["pts"]:
			var wp : Vector2 = _s._w(float(p[0]), float(p[1]))
			var d := _wall_d(wp)
			if d > 0.0 and d < 60.0:
				ring_off += d; rn += 1
	ring_off /= maxf(1, rn)
	print("[preview] ring road runs %.1f m outside the wall" % ring_off)

	# ── stadium spot first (south-east corner) so the districts know where to stop ──
	var si := 0
	for i in wall.size():
		if wall[i].x + wall[i].y > wall[si].x + wall[si].y: si = i
	var tng : Vector2 = (wall[(si + 4) % wall.size()] - wall[(si - 4 + wall.size()) % wall.size()]).normalized()
	if tng.y > 0.0: tng = -tng                                  # pointing NORTH, up the east side
	var s_se := _s_of(wall[si])
	var north_sign := 1.0 if FT[_fi(s_se)].dot(tng) > 0.0 else -1.0     # +s or -s goes north from the corner
	var meta := {"hl": 98.0, "hw": 72.0}
	var big_lot_end : float = s_se + north_sign * (meta["hl"] + 14.0 + 220.0)
	var small_lot_end : float = s_se - north_sign * (meta["hl"] + 12.0 + 60.0 + 70.0)

	# ── the old districts: their roads go (Brewery Row + Main Street are re-laid below) ──
	var md : Dictionary = _s.mill.data
	var mill_o := Vector2(_s.mill.position.x, _s.mill.position.z)
	var mill_rect := Rect2(mill_o + _s.mill.bbox.position, _s.mill.bbox.size).grow(20.0)
	var sd = null
	for a in _s.plan_areas:
		if a.area_name == "Stadium": sd = a
	var sd_rect : Rect2 = (sd.bbox as Rect2).grow(10.0)
	var wall_bottom := -INF
	for wp in wall: wall_bottom = maxf(wall_bottom, wp.y)

	# ── Brewery Row (Scott's Addition), re-laid: rows of blocks parallel to the loop ──
	# its span along the loop: from the west end of the current district to the east end, stopping before the big lot
	var mill_pts : Array = []
	var area := 0.0
	for bx in md["boxes"]:
		mill_pts.append(mill_o + Vector2(bx["c"][0], bx["c"][2]))
		area += 4.0 * float(bx["half"][0]) * float(bx["half"][2])
	var mcen := Vector2.ZERO
	for p in mill_pts: mcen += p
	mcen /= mill_pts.size()
	var sc := _s_of(mcen)
	var rmin := INF
	var rmax := -INF
	for p in mill_pts:
		var r := _wrap(_s_of(p) - sc)
		rmin = minf(rmin, r); rmax = maxf(rmax, r)
	var lim := _wrap(big_lot_end - sc)                          # the big lot's far end, relative to the district
	if lim > 0.0: rmax = minf(rmax, lim - 30.0)
	else: rmin = maxf(rmin, lim + 30.0)
	var front := ring_off + 12.0                                # shopfronts a sidewalk off the ring road
	const BLOCK_D := 58.0                                       # front row 24 + alley 10 + back row 24
	const ROW_ST := 16.0                                        # street between rows
	const CROSS := 12.0
	# how many blocks the row had, then ONE MORE block toward the stadium (user 2026-11-07: close the gap to the big lot)
	var n_old := 0
	var bq := sc + rmin
	while bq < sc + rmax - 30.0:
		bq = minf(bq + _ds_for(bq, front, 92.0), sc + rmax) + _ds_for(bq, front, CROSS)
		n_old += 1
	if lim > 0.0: rmax = lim - 8.0
	else: rmin = lim + 8.0
	var cross_s := _ds_for(sc, front, CROSS)
	var block_s := ((rmax - rmin) + cross_s) / float(n_old + 1) - cross_s     # arc length per block, evenly spread
	print("[preview] Brewery Row: %d blocks a row -> %d (up to the big lot), %.0f m of frontage each" % [n_old, n_old + 1, block_s])
	var span := rmax - rmin
	var per_row := span * 0.78 * 48.0
	var rows := clampi(int(round(area / per_row)), 1, 4)
	print("[preview] Brewery Row: %d buildings, %.0f m2 footprint over %.0f m of loop -> %d rows" % [md["boxes"].size(), area, span, rows])
	var widths := [26.0, 20.0, 32.0, 22.0, 28.0, 18.0, 30.0, 24.0]
	var wi := 0
	var n_new := 0
	var s_start := sc + rmin
	var s_end := sc + rmax
	var far := front + rows * (BLOCK_D + ROW_ST)
	for row in rows:
		var d_in := front + row * (BLOCK_D + ROW_ST)
		var d_out := d_in + BLOCK_D
		# cross streets are cut at the SAME arc positions on every row, so they run straight out from the loop
		var bs := s_start
		while bs < s_end - 30.0:
			var be := minf(bs + block_s, s_end)
			for side in 2:
				var dd0 : float = d_in if side == 0 else d_out - 24.0
				var dd1 : float = d_in + 24.0 if side == 0 else d_out
				var dref : float = dd0 if side == 0 else dd1           # the street edge it lines up on
				var s := bs
				while true:
					var w : float = widths[wi % widths.size()]
					wi += 1
					var ds := _ds_for(s, dref, w)
					if s + ds > be - _ds_for(s, dref, 10.0):              # the last lot takes what's left of the block
						ds = be - s
					if ds < _ds_for(s, dref, 12.0): break
					_curve_bldg(s, s + ds, dd0, dd1, C_MILL)
					n_new += 1
					s += ds + _ds_for(s, dref, 1.5)
					if s >= be - 1.0: break
			bs = be + _ds_for(be, front, CROSS)
	# its streets: a back street behind every row, cross streets straight out from the ring road
	for row in rows:
		_arc_road(s_start - 8.0, s_end + 8.0, front + row * (BLOCK_D + ROW_ST) + BLOCK_D + ROW_ST * 0.5, 4.5, C_NEWROAD)
	var bs2 := s_start
	var cuts : Array = [s_start - _ds_for(s_start, front, CROSS * 0.5)]
	while bs2 < s_end - 30.0:
		var be2 := minf(bs2 + block_s, s_end)
		cuts.append(be2 + _ds_for(be2, front, CROSS * 0.5))
		bs2 = be2 + _ds_for(be2, front, CROSS)
	for cs in cuts:
		_seg(_at(cs, ring_off), _at(cs, far - ROW_ST * 0.5), 4.5, C_NEWROAD)
	print("[preview] Brewery Row re-laid: %d buildings in %d rows, %d cross streets, %.0f m deep from the wall" % [n_new, rows, cuts.size(), far])
	# export: blocks between the cross streets (edges a sidewalk-width outside the building lines; the Blender district
	# builder fills every side with buildings), the streets, and where each Brewery Row POI goes. POIs are spread over
	# the front (ring road), the back streets and the cross streets (same rule as Church Hill: not all on one road)
	var mb : Array = []
	for row in rows:
		var d_in2 := front + row * (BLOCK_D + ROW_ST)
		for ci in range(cuts.size() - 1):
			var a3 : float = cuts[ci] + _ds_for(cuts[ci], d_in2, 3.6)
			var b3 : float = cuts[ci + 1] - _ds_for(cuts[ci + 1], d_in2, 3.6)
			if b3 - a3 < 20.0: continue
			mb.append({"row": row, "i": ci, "s0": a3, "s1": b3, "d0": d_in2 - 2.6, "d1": d_in2 + BLOCK_D + 2.6})
	var mill_names := ["The Foundry", "Extra Life", "The Spark Plug", "Pit Stop BBQ", "The Tap List", "The Millworks", "The Rooftop", "The Warehouse", "The Lot", "Neon Bee Brewing", "Single Cell Sharks"]
	var mill_sides := ["front", "cross", "back", "front", "back", "cross", "front", "back", "cross", "front", "back"]
	var mlots : Array = []
	var nbk := mb.size()
	for k in mill_names.size():
		var blk : Dictionary = mb[(k * 7 + 2) % nbk]                 # hop round the blocks so neighbours differ
		var sd2 : String = mill_sides[k]
		var cpt : Vector2
		var sm2 : float = (blk["s0"] + blk["s1"]) * 0.5
		match sd2:
			"front": cpt = _at(sm2, blk["d0"] + 8.0)
			"back": cpt = _at(sm2, blk["d1"] - 8.0)
			_: cpt = _at(blk["s1"] - _ds_for(blk["s1"], blk["d0"], 8.0), (blk["d0"] + blk["d1"]) * 0.5)
		mlots.append({"poi": mill_names[k], "role": "reserved" if "Brewing" in mill_names[k] or "Sharks" in mill_names[k] else "poi", "c": _v(cpt), "side": sd2})
	var mill_blocks : Array = []
	for b5 in mb:
		mill_blocks.append({"poly": _band_pts(b5["s0"], b5["s1"], b5["d0"], b5["d1"]), "row": b5["row"]})
	var mill_roads := {"main": [_arc_pts(s_start - 30.0, s_end + 30.0, ring_off)], "minor": []}
	for row in rows:
		mill_roads["minor"].append(_arc_pts(s_start - 8.0, s_end + 8.0, front + row * (BLOCK_D + ROW_ST) + BLOCK_D + ROW_ST * 0.5))
	for c6 in cuts:
		mill_roads["minor"].append([_v(_at(c6, ring_off)), _v(_at(c6, far - ROW_ST * 0.5))])
	EX["mill"] = {"blocks": mill_blocks, "lots": mlots, "roads": mill_roads}

	# ── Main Street IS the loop on the campus's south bend: inner shops back onto the wall, outer shops across ──
	var ms = _s.main_st
	var front_m := 0.0
	for bx in ms.data["boxes"]:
		front_m += float(bx["half"][0]) + float(bx["half"][2])       # ~ one frontage per building
	var ms_len := clampf(front_m * 0.5 * 1.1, 320.0, 560.0)
	var south_pt := wall[0]
	for p in wall:
		if p.y > south_pt.y: south_pt = p
	var s_mid := _s_of(south_pt)
	# keep its east end clear of the stadium's small lot
	var east_sign := -north_sign                                   # the small lot side
	var ms_a := s_mid - ms_len * 0.5
	var ms_b := s_mid + ms_len * 0.5
	var lot_rel := _wrap(small_lot_end - s_mid)
	if lot_rel > 0.0 and ms_b - s_mid > lot_rel:
		var sh := (ms_b - s_mid) - lot_rel
		ms_a -= sh; ms_b -= sh
	elif lot_rel < 0.0 and ms_a - s_mid < lot_rel:
		var sh2 := lot_rel - (ms_a - s_mid)
		ms_a += sh2; ms_b += sh2
	const IN_BACK := 3.0                                           # inner shops' backs, off the campus wall
	const SHOP_D := 22.0
	var ms_road := IN_BACK + SHOP_D + 5.0 + 5.0                    # sidewalk 5 + half the street 5
	var out_front := ms_road + 10.0
	var ms_widths := [16.0, 12.0, 20.0, 14.0, 18.0, 12.0, 22.0, 15.0]
	var mi := 0
	var shop_fronts : Array = []
	var ms_side_s : Array = []
	for side in 2:
		var dd0 : float = IN_BACK if side == 0 else out_front
		var dd1 : float = IN_BACK + SHOP_D if side == 0 else out_front + SHOP_D
		var dref : float = dd1 if side == 0 else dd0
		var s := ms_a
		var since_gap := 0.0
		while s < ms_b - 1.0:
			var w : float = ms_widths[mi % ms_widths.size()]
			mi += 1
			var ds := _ds_for(s, dref, w)
			if s + ds > ms_b: ds = ms_b - s
			if ds < _ds_for(s, dref, 9.0): break
			_curve_bldg(s, s + ds, dd0, dd1, C_MAIN)
			shop_fronts.append([s + ds * 0.5, dref + (4.0 if side == 0 else -4.0)])
			s += ds + _ds_for(s, dref, 1.0)
			since_gap += w
			if side == 1 and since_gap > 120.0 and s < ms_b - 60.0:  # a side street out from Main St every ~130 m
				_seg(_at(s + _ds_for(s, dref, 5.0), ms_road), _at(s + _ds_for(s, dref, 5.0), out_front + SHOP_D + 6.0), 4.5, C_NEWROAD)
				ms_side_s.append(s + _ds_for(s, dref, 5.0))
				s += _ds_for(s, dref, 11.0)
				since_gap = 0.0
	# Main Street itself, easing back onto the ring road's line at both ends
	var TAPER := 45.0
	var prev := _at(ms_a - TAPER, ring_off)
	var s3 := ms_a - TAPER
	while s3 < ms_b + TAPER:
		s3 += 4.0
		var d3 := ms_road
		if s3 < ms_a: d3 = lerpf(ring_off, ms_road, smoothstep(ms_a - TAPER, ms_a, s3))
		elif s3 > ms_b: d3 = lerpf(ms_road, ring_off, smoothstep(ms_b, ms_b + TAPER, s3))
		var q3 := _at(s3, d3)
		_seg(prev, q3, 6.0, C_MSROAD)
		prev = q3
	print("[preview] Main Street: %.0f m along the loop's south bend, road %.0f m off the wall, shop backs %.0f m off it" % [ms_len, ms_road, IN_BACK])
	# Main Street's back lane (behind the outer row). User 2026-11-07: at the STADIUM end it carries on and swings in to
	# the ring road beside the stadium (no dead end); the side streets now stop at it instead of running out to nowhere
	var d_lane := out_front + SHOP_D + 6.0
	var east_end := ms_b
	var west_end := ms_a
	if absf(_wrap(ms_a - s_se)) < absf(_wrap(ms_b - s_se)):
		east_end = ms_a; west_end = ms_b
	var esign := signf(east_end - west_end)
	var lane_pts : Array = []
	var nl := 60
	for k in nl + 1:                                                # west end -> east end along the lane
		lane_pts.append(_v(_at(lerpf(west_end - esign * 10.0, east_end, float(k) / nl), d_lane)))
	var j0 := east_end + esign * (TAPER - 30.0)                     # a long, gentle swing in to the ring (user: smooth roads)
	var j1 := east_end + esign * (TAPER + 95.0)
	for k in range(1, 81):
		var tk := float(k) / 80.0
		var sk := lerpf(east_end, j1, tk)
		var dk := d_lane
		if esign * (sk - j0) > 0.0: dk = lerpf(d_lane, ring_off, smoothstep(0.0, 1.0, (sk - j0) / (j1 - j0)))
		lane_pts.append(_v(_at(sk, dk)))
	for k in range(lane_pts.size() - 1):
		_seg(Vector2(lane_pts[k][0], lane_pts[k][1]), Vector2(lane_pts[k + 1][0], lane_pts[k + 1][1]), 3.0, C_NEWROAD)
	# export: the inner strip (wall side) as one block, the outer strip cut at the side streets; only the sides facing
	# Main Street get buildings (front_line), running the strip's full depth
	var ms_blocks : Array = [{"poly": _band_pts(ms_a, ms_b, 1.0, ms_road - 7.2), "side": "inner"}]
	var ocuts : Array = [ms_a] + ms_side_s + [ms_b]
	for k in range(ocuts.size() - 1):
		var oa : float = ocuts[k] + (_ds_for(ocuts[k], out_front, 4.5) if k > 0 else 0.0)
		var ob : float = ocuts[k + 1] - (_ds_for(ocuts[k + 1], out_front, 4.5) if k < ocuts.size() - 2 else 0.0)
		ms_blocks.append({"poly": _band_pts(oa, ob, ms_road + 7.2, out_front + SHOP_D + 2.0), "side": "outer"})
	var ms_line : Array = []
	var s7 := ms_a - TAPER
	while s7 <= ms_b + TAPER + 0.1:
		var d7 := ms_road
		if s7 < ms_a: d7 = lerpf(ring_off, ms_road, smoothstep(ms_a - TAPER, ms_a, s7))
		elif s7 > ms_b: d7 = lerpf(ms_road, ring_off, smoothstep(ms_b, ms_b + TAPER, s7))
		ms_line.append(_v(_at(s7, d7)))
		s7 += 6.0
	var ms_names := ["Campus Pub", "Olson's Corner Market", "The Bluffside", "Mama Rosa's", "The Vault", "Rexford Drug", "Main St Market", "Stadium Beer Depot"]
	var ms_lots : Array = []
	for k in ms_names.size():
		var tk := (k + 0.5) / ms_names.size()
		var inner := k % 2 == 0
		ms_lots.append({"poi": ms_names[k], "role": "poi", "c": _v(_at(lerpf(ms_a + 20.0, ms_b - 20.0, tk), (IN_BACK + SHOP_D - 6.0) if inner else (out_front + 6.0))), "side": "inner" if inner else "outer"})
	var ms_roads := {"main": [ms_line], "minor": [lane_pts]}
	for ss2 in ms_side_s:
		ms_roads["minor"].append([_v(_at(ss2, ms_road)), _v(_at(ss2, out_front + SHOP_D + 6.0))])
	EX["main"] = {"blocks": ms_blocks, "lots": ms_lots, "roads": ms_roads, "front_line": ms_line}

	# ── current roads (grey) minus everything re-laid ──
	for sg in _s._segs:
		var m : Vector2 = (sg[0] + sg[1]) * 0.5
		var hw := float(sg[2])
		if sd_rect.has_point(m): continue
		if m.y > wall_bottom + 40.0 and m.x > -500.0: continue      # the freed south: the old stadium + Main St roads
		if hw < 6.5 and mill_rect.has_point(m) and _wall_d(m) > 0.0: continue     # old Brewery Row streets
		var rs := _wrap(_s_of(m) - s_mid)
		var wd := _wall_d(m)
		if wd > 0.0 and wd < 40.0 and rs > ms_a - s_mid - TAPER and rs < ms_b - s_mid + TAPER: continue   # Main St carries the loop here
		# Union Hill moves onto the loop (user 2026-11-07): its old streets, its long road and BOTH roundabouts go;
		# the highway coming in from the west stays (it's re-joined to the loop below)
		if m.x < -380.0 and wd > 28.0:
			var dv : Vector2 = sg[1] - sg[0]
			continue                                                    # the empty western highway goes too (user 2026-11-07)
		_seg(sg[0], sg[1], hw, C_ROAD)

	# ── Union Hill (the Church Hill rowhouse neighbourhood), re-laid ON THE LOOP: two streets deep, no roundabouts ──
	# the highway used to meet the gateway roundabout; it now runs straight in to the loop as Union Hill's main cross street
	var hw_end := Vector2(-592.0, 0.0)
	var hw_best := INF
	for sg in _s._segs:
		for e in [sg[0], sg[1]]:
			var ev : Vector2 = e
			if ev.x < -592.0 and ev.x > -640.0 and ev.y > 170.0 and ev.y < 250.0 and absf(ev.x + 592.0) < hw_best:
				hw_best = absf(ev.x + 592.0); hw_end = ev
	var s_gate := _s_of(Vector2(-470.0, 160.0))
	var uh_houses := 0
	var uh_area = null
	for a in _s.plan_areas:
		if a.area_name == "Union Hill":
			uh_area = a
			uh_houses = a.data["boxes"].size()
	# room along the loop: between Main Street's west end and Scott's Addition's west end
	var lo_lim := -INF
	var hi_lim := INF
	for e2 in [ms_a - TAPER - 20.0, ms_b + TAPER + 20.0, s_start - 40.0, s_end + 40.0]:
		var r2 := _wrap(float(e2) - s_gate)
		if r2 < 0.0: lo_lim = maxf(lo_lim, r2)
		else: hi_lim = minf(hi_lim, r2)
	const UH_FRONT_GAP := 12.0                                      # stoops (up to 3.4 m) + sidewalk off the ring road
	const HOUSE_D := 12.0
	const UH_BLOCK_D := 40.0                                       # house 12 + yard 6 + alley 4 + yard 6 + house 12
	const UH_ST := 18.0                                            # 8 m street + sidewalks + stoops both sides
	const UH_BLOCK_L := 84.0
	const UH_CROSS := 14.0
	var uh_front := ring_off + UH_FRONT_GAP
	var uh_far := uh_front + 2.0 * (UH_BLOCK_D + UH_ST)
	# length needed: 4 faces of rowhouses (~6.3 m each) + cross streets + the church square
	var need := uh_houses * 6.3 / 4.0 * (UH_BLOCK_L + UH_CROSS) / UH_BLOCK_L + UH_BLOCK_L
	var u0 := maxf(lo_lim, -need * 0.5)
	var u1 := minf(hi_lim, u0 + need)
	u0 = maxf(lo_lim, u1 - need)
	var uh_s0 := s_gate + u0
	var uh_s1 := s_gate + u1
	# cross-street cuts: one exactly on the gateway (the highway's way in), the rest every block either side of it
	var ucuts : Array = [s_gate]
	var cs := s_gate
	while true:
		cs -= _ds_for(cs, uh_front, UH_BLOCK_L + UH_CROSS)
		if cs < uh_s0 + 30.0: break
		ucuts.push_front(cs)
	cs = s_gate
	while true:
		cs += _ds_for(cs, uh_front, UH_BLOCK_L + UH_CROSS)
		if cs > uh_s1 - 30.0: break
		ucuts.append(cs)
	var edges : Array = [uh_s0] + ucuts + [uh_s1]
	var hwid := [6.0, 6.0, 7.0, 5.0, 6.0, 7.0, 6.0, 5.0, 6.0]
	var hi2 := 0
	var n_uh := 0
	var uh_fronts : Array = []
	var C_UH := Color(0.62, 0.58, 0.52)
	var C_UH_STOP := Color(0.70, 0.52, 0.42)
	# Church Hill's stops are spread out (user 2026-11-07: not all on one road): one on the ring road out front, one on
	# each back street, one on a side street. "row,side,block" -> mid (middle of that block face) / end (corner house)
	var uh_nb := edges.size() - 1
	var church_bi := 0
	for bi in uh_nb:
		if absf(edges[bi] - s_gate) < 1.0: church_bi = bi
	var cl := func(i: int) -> int: return clampi(i, 1, uh_nb - 2)
	var uh_slots := {
		"0,0,%d" % cl.call(church_bi + 2): "mid",                  # front: on the ring road, two blocks past the church
		"0,1,%d" % cl.call(church_bi - 2): "mid",                  # back street 1
		"1,1,%d" % cl.call(church_bi + 1): "mid",                  # back street 2 (the outer one)
		"1,0,%d" % cl.call(church_bi - 1): "end",                  # a side street: the corner house
	}
	var uh_patios : Array = []
	var EX_uh : Dictionary = {"houses": [], "church": {}, "green": []}
	# the BUYABLE TAPROOM (user 2026-11-09): on the CORNER of the front-row block at the PARK end of Church Hill, facing
	# across the end cross street to the park (patio + rooftop bar get the view). Which end meets the park: the one
	# that does NOT meet Main Street.
	var near_ms := INF
	var park_at_s1 := true
	for ue2 in [uh_s0, uh_s1]:
		for me2 in [ms_a, ms_b]:
			if absf(_wrap(ue2 - me2)) < near_ms:
				near_ms = absf(_wrap(ue2 - me2)); park_at_s1 = ue2 != uh_s1
	var tap_bi : int = edges.size() - 2 if park_at_s1 else 0
	const TAP_PATIO := 6.0
	const TAP_DEPTH := 16.0
	const TAP_W := 21.0
	for row in 2:
		var d_in := uh_front + row * (UH_BLOCK_D + UH_ST)
		var d_out := d_in + UH_BLOCK_D
		for bi in range(edges.size() - 1):
			var bs3 : float = edges[bi] + (_ds_for(edges[bi], uh_front, UH_CROSS * 0.5) if bi > 0 else 0.0)
			var be3 : float = edges[bi + 1] - (_ds_for(edges[bi + 1], uh_front, UH_CROSS * 0.5) if bi < edges.size() - 2 else 0.0)
			if be3 - bs3 < 20.0: continue
			# the church square: the front-row block just past the gateway — church on the corner, green beside it
			if row == 0 and absf(edges[bi] - s_gate) < 1.0:
				_curve_bldg(bs3, be3, d_in, d_out, Color(0.30, 0.48, 0.28))
				var cm := bs3 + _ds_for(bs3, d_in, 4.0)
				_curve_bldg(cm, cm + _ds_for(cm, d_in, 18.0), d_in + 2.0, d_in + 34.0, Color(0.80, 0.74, 0.62))      # nave
				_curve_bldg(cm - _ds_for(cm, d_in, 3.0), cm + _ds_for(cm, d_in, 21.0), d_in + 20.0, d_in + 28.0, Color(0.80, 0.74, 0.62))   # transept
				EX_uh["church"] = _lot(cm, cm + _ds_for(cm, d_in, 18.0), d_in + 2.0, -1.0, 32.0)
				EX_uh["green"] = _band_pts(bs3, be3, d_in, d_out)
				uh_fronts.append([cm + _ds_for(cm, d_in, 9.0), d_in - 4.0])
				continue
			for side in 2:
				var dd0 : float = d_in if side == 0 else d_out - HOUSE_D
				var dd1 : float = d_in + HOUSE_D if side == 0 else d_out
				var dref : float = dd0 if side == 0 else dd1
				var slot : String = uh_slots.get("%d,%d,%d" % [row, side, bi], "")
				var face_end := be3
				if slot == "end":
					face_end = be3 - _ds_for(be3, dref, 16.0)
				var mid_s4 := (bs3 + be3) * 0.5
				var s4 := bs3
				if row == 0 and side == 0 and bi == tap_bi:
					# the taproom's corner: its patio (TAP_PATIO) on the park side, the building behind it
					var s_edge : float = be3 if park_at_s1 else bs3
					var inward : float = -1.0 if park_at_s1 else 1.0
					var s_front : float = s_edge + inward * _ds_for(s_edge, d_in, TAP_PATIO)
					var s_back : float = s_front + inward * _ds_for(s_front, d_in, TAP_DEPTH)
					if park_at_s1: face_end = minf(face_end, s_back - _ds_for(s_back, d_in, 1.0))
					else: s4 = maxf(s4, s_back + _ds_for(s_back, d_in, 1.0))
					_curve_bldg(minf(s_front, s_back), maxf(s_front, s_back), d_in + 0.5, d_in + 0.5 + TAP_W, Color(0.45, 0.62, 0.55))
					_curve_bldg(minf(s_front, s_edge), maxf(s_front, s_edge), d_in + 0.5, d_in + 0.5 + TAP_W, Color(0.90, 0.84, 0.68))
					var tdir : Vector2 = FT[_fi(s_front)] * (-inward)
					EX_uh["taproom"] = {"p0": _v(_at(s_front, d_in + 0.5)), "p1": _v(_at(s_front, d_in + 0.5 + TAP_W)), "out": _v(tdir), "depth": TAP_DEPTH, "patio": TAP_PATIO}
				while s4 < face_end - 1.0:
					var w : float = hwid[hi2 % hwid.size()]
					hi2 += 1
					if slot == "mid" and s4 + _ds_for(s4, dref, w) > mid_s4:
						w = 10.0                                            # the stop: a wider corner-shop house ...
					var ds := _ds_for(s4, dref, w)
					if s4 + ds > face_end: break
					if slot == "mid" and w == 10.0:
						# ... set back 5 m from the row, its PATIO out front is how the player spots it (Main St uses awnings)
						var pd0 : float = dd0 if side == 0 else dd1 - 5.0
						var pd1 : float = dd0 + 5.0 if side == 0 else dd1
						_curve_bldg(s4, s4 + ds, dd0 + 5.0 if side == 0 else dd0, dd1 if side == 0 else dd1 - 5.0, C_UH_STOP)
						uh_patios.append([s4 - _ds_for(s4, dref, 1.0), s4 + ds + _ds_for(s4, dref, 1.0), pd0, pd1])
						EX_uh["houses"].append(_lot(s4, s4 + ds, dd0 + 5.0 if side == 0 else dd1 - 5.0, -1.0 if side == 0 else 1.0, HOUSE_D, {"stop": uh_patios.size() - 1, "patio": _band_pts(s4 - _ds_for(s4, dref, 1.0), s4 + ds + _ds_for(s4, dref, 1.0), pd0, pd1, 2.0)}))
						slot = "done"
					else:
						_curve_bldg(s4, s4 + ds, dd0, dd1, C_UH)
						EX_uh["houses"].append(_lot(s4, s4 + ds, dref, -1.0 if side == 0 else 1.0, HOUSE_D))
					n_uh += 1
					s4 += ds + _ds_for(s4, dref, 0.4)                # rowhouses share walls (a hairline between them)
				if slot == "end":
					# the side-street stop: the block's end house, patio on the corner facing the cross street
					var e0 := be3 - _ds_for(be3, dref, 15.0)
					var e1 := be3 - _ds_for(be3, dref, 5.0)
					_curve_bldg(e0, e1, dd0, dd1, C_UH_STOP)
					uh_patios.append([e1, be3, dd0, dd1])
					var tdir := FT[_fi(e1)] * signf(be3 - e1)
					EX_uh["houses"].append({"p0": _v(_at(e1, dd0)), "p1": _v(_at(e1, dd1)), "out": _v(tdir), "depth": 10.0, "stop": uh_patios.size() - 1, "patio": _band_pts(e1, be3, dd0, dd1, 2.0)})
	for row in 2:
		_arc_road(uh_s0 - 6.0, uh_s1 + 6.0, uh_front + row * (UH_BLOCK_D + UH_ST) + UH_BLOCK_D + UH_ST * 0.5, 4.0, C_NEWROAD)
	# Church Hill's 2nd street runs on into Main Street's 2nd road (the lane behind its outer row) — user 2026-11-07
	var uh_end_s := uh_s0
	var ms_end_s := ms_a
	var bestd := INF
	for ue in [uh_s0, uh_s1]:
		for me in [ms_a, ms_b]:
			if absf(_wrap(ue - me)) < bestd:
				bestd = absf(_wrap(ue - me)); uh_end_s = ue; ms_end_s = me
	var dir_m := signf(_wrap(ms_end_s - uh_end_s))
	var link_a := uh_end_s - dir_m * 6.0                            # where Church Hill's back street ends
	var link_b := ms_end_s - dir_m * 10.0                           # where Main Street's lane starts
	var d_uh2 := uh_far - UH_ST * 0.5
	var d_ms2 := out_front + SHOP_D + 6.0
	var link_pts : Array = []
	var prevl := _at(link_a, d_uh2)
	link_pts.append(_v(prevl))
	for k in range(1, 41):
		var tl := k / 40.0
		var ql := _at(lerpf(link_a, link_b, tl), lerpf(d_uh2, d_ms2, smoothstep(0.0, 1.0, tl)))
		_seg(prevl, ql, 4.0, C_NEWROAD)
		link_pts.append(_v(ql))
		prevl = ql
	EX["uh_ms_link"] = link_pts
	for c4 in ucuts:
		_seg(_at(c4, ring_off), _at(c4, uh_far - UH_ST * 0.5), 4.0, C_NEWROAD)
	_seg(_at(uh_s0, ring_off), _at(uh_s0, uh_far - UH_ST * 0.5), 4.0, C_NEWROAD)
	_seg(_at(uh_s1, ring_off), _at(uh_s1, uh_far - UH_ST * 0.5), 4.0, C_NEWROAD)
	# the highway straight in along the gateway street
	# (the highway that came in here is gone: Union Hill's gateway street is just a cross street now)
	# the GAP between Union Hill's north end and Scott's Addition's west end, for filling
	var gap_a := uh_s1
	var gap_b := s_start
	if _wrap(gap_b - gap_a) < 0.0:
		gap_a = s_end; gap_b = uh_s0
	var gap_len := _wrap(gap_b - gap_a)
	if gap_len < 0.0:
		gap_len = -gap_len
		var t5 := gap_a; gap_a = gap_b; gap_b = t5
	# ── filling the gap (user 2026-11-07: "1 AND 5"): a PARK with a pond + farmers' market beside Union Hill, a RAIL YARD
	# + freight depot beside Scott's Addition (historically the rails are what built Scott's Addition) ──
	var scott_at_b : bool = absf(_wrap(gap_b - s_start)) < 2.0 or absf(_wrap(gap_b - s_end)) < 2.0
	# t = 0 at the Union Hill end, 1 at the Scott's end
	var gs := func(t: float) -> float:
		return gap_a + t * gap_len if scott_at_b else gap_b - t * gap_len
	var band := func(t0: float, t1: float, d0: float, d1: float, c: Color) -> void:
		var a5 : float = gs.call(t0)
		var b5 : float = gs.call(t1)
		_curve_bldg(minf(a5, b5), maxf(a5, b5), d0, d1, c)
	var g_front := ring_off + 8.0
	var g_back := uh_far                                            # the same depth as Union Hill
	var split := 0.45                                               # park 45 %, rail yard 55 %
	var C_GRASS := Color(0.30, 0.48, 0.28)
	var C_PATH := Color(0.78, 0.74, 0.62)
	var C_SHED := Color(0.55, 0.36, 0.26)
	var C_RAIL := Color(0.38, 0.33, 0.30)
	var stops2 : Array = []
	# PARK (Union Hill end): lawn, a pond in the middle, a loop path, the farmers' market sheds facing the ring road
	band.call(0.02, split - 0.02, g_front, g_back, C_GRASS)
	var pc_s : float = gs.call(split * 0.55)
	var pc := _at(pc_s, (g_front + g_back) * 0.5 + 6.0)
	var pond := PackedVector2Array()
	var tg := FT[_fi(pc_s)]
	var ng := FN[_fi(pc_s)]
	for k in 40:
		var a6 := TAU * k / 40.0
		var wob := 1.0 + 0.12 * sin(a6 * 3.0) + 0.06 * cos(a6 * 5.0)
		pond.append(pc + tg * cos(a6) * 62.0 * wob + ng * sin(a6) * 21.0 * wob)
	_fill(pond, Color(0.25, 0.45, 0.70))
	# a path round the pond (ring of dots ~12 m off its shore)
	for k in 60:
		var a7 := TAU * k / 60.0
		_dot(pc + tg * cos(a7) * 80.0 + ng * sin(a7) * 33.0, 1, C_PATH)
	# trees scattered round the edges (dots), not on the pond, the path or the market
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for k in 220:
		var tt := rng.randf_range(0.03, split - 0.03)
		var dd := rng.randf_range(g_front + 30.0, g_back - 4.0)
		var tp := _at(gs.call(tt), dd)
		var rel := tp - pc
		var e := pow(rel.dot(tg) / 86.0, 2) + pow(rel.dot(ng) / 38.0, 2)
		if e < 1.0: continue
		_dot(tp, 2, Color(0.18, 0.34, 0.18))
	# farmers' market: a row of open sheds along the ring road + a small car park beside them
	for k in 4:
		var t0 := 0.06 + k * 0.065
		band.call(t0, t0 + 0.05, g_front, g_front + 16.0, Color(0.85, 0.62, 0.30))
	band.call(0.33, split - 0.03, g_front, g_front + 22.0, Color(0.35, 0.35, 0.38))
	stops2.append(_at(gs.call(0.16), g_front - 4.0))
	# RAIL YARD (Scott's end): the freight depot + warehouses face the ring road, a yard road behind them,
	# then the tracks along the curve, and a turntable + roundhouse at the far end
	var y0 := split + 0.02
	var y1 := 0.98
	band.call(y0, y1, g_front, g_back, Color(0.30, 0.28, 0.25))                          # yard ballast
	band.call(y0 + 0.02, y0 + 0.22, g_front, g_front + 24.0, C_SHED)                      # the freight depot (long shed)
	band.call(y0 + 0.24, y0 + 0.33, g_front, g_front + 30.0, Color(0.62, 0.50, 0.38))     # a warehouse (Brewery Row style)
	band.call(y0 + 0.35, y0 + 0.44, g_front, g_front + 30.0, Color(0.62, 0.50, 0.38))
	stops2.append(_at(gs.call(y0 + 0.12), g_front - 4.0))
	for k in 6:                                                                            # loading docks on the depot's yard side
		var t8 := y0 + 0.03 + k * 0.03
		band.call(t8, t8 + 0.012, g_front + 24.0, g_front + 30.0, Color(0.45, 0.30, 0.22))
	var yard_rd := g_front + 38.0
	var ya : float = gs.call(y0)
	var yb : float = gs.call(y1)
	_arc_road(minf(ya, yb), maxf(ya, yb), yard_rd, 4.0, C_NEWROAD)
	var tracks_end := 0.80                                                                 # roundhouse beyond this
	for k in 6:
		var dtr := yard_rd + 12.0 + k * 9.0
		var ta : float = gs.call(y0 + 0.02)
		var tb : float = gs.call(tracks_end)
		var s9 := minf(ta, tb)
		var prev9 := _at(s9, dtr)
		while s9 < maxf(ta, tb):
			s9 += 4.0
			var q9 := _at(s9, dtr)
			_seg(prev9, q9, 1.0, Color(0.70, 0.66, 0.60))
			prev9 = q9
	# the turntable and a half-round roundhouse
	var tt_s : float = gs.call(0.89)
	var ttc := _at(tt_s, yard_rd + 34.0)
	var tt_t := FT[_fi(tt_s)]
	var tt_n := FN[_fi(tt_s)]
	var turn_t := PackedVector2Array()
	for k in 32:
		turn_t.append(ttc + Vector2(cos(TAU * k / 32.0), sin(TAU * k / 32.0)) * 14.0)
	_fill(turn_t, Color(0.55, 0.52, 0.48))
	var rh := PackedVector2Array()
	for k in 17:
		var a8 := PI * k / 16.0
		rh.append(ttc + (tt_t * cos(a8) + tt_n * sin(a8)) * 50.0)
	for k in range(16, -1, -1):
		var a8 := PI * k / 16.0
		rh.append(ttc + (tt_t * cos(a8) + tt_n * sin(a8)) * 26.0)
	_fill(rh, C_SHED)
	# the yard's lead track runs off the map past the roundhouse (the line to the rest of the world)
	_seg(_at(gs.call(tracks_end - 0.02), yard_rd + 21.0), ttc, 1.0, Color(0.70, 0.66, 0.60))
	_seg(ttc, ttc + tt_n * 420.0, 1.0, Color(0.70, 0.66, 0.60))
	# a cross street between the park and the yard, and the back road joining Union Hill's back street to Scott's
	var mid_s : float = gs.call(split)
	_seg(_at(mid_s, ring_off), _at(mid_s, g_back), 4.0, C_NEWROAD)
	var bk0 := uh_far - UH_ST * 0.5
	var bk1 := far - ROW_ST * 0.5
	var sa5 : float = gs.call(0.0)
	var prev10 := _at(sa5, bk0)
	for k in range(1, 101):
		var t10 := k / 100.0
		var q10 := _at(gs.call(t10), lerpf(bk0, bk1, smoothstep(0.55, 1.0, t10)))
		_seg(prev10, q10, 4.0, C_NEWROAD)
		prev10 = q10
	for p5 in stops2:
		_dot(p5, 4, Color(1.0, 0.85, 0.1))
	# export the park + rail yard pieces
	var sT := func(t0: float, t1: float) -> Array:
		var a9 : float = gs.call(t0)
		var b9 : float = gs.call(t1)
		return [minf(a9, b9), maxf(a9, b9)]
	var gx : Dictionary = {"sheds": [], "warehouses": [], "tracks": [], "trees": []}
	var r0 : Array = sT.call(0.02, split - 0.02)
	gx["park"] = _band_pts(r0[0], r0[1], g_front, g_back)
	var pond_pts : Array = []
	for p6 in pond: pond_pts.append(_v(p6))
	gx["pond"] = pond_pts
	var path_pts : Array = []
	for k in 48:
		var a7 := TAU * k / 48.0
		path_pts.append(_v(pc + tg * cos(a7) * 80.0 + ng * sin(a7) * 33.0))
	gx["path"] = path_pts
	rng.seed = 7
	for k in 220:
		var tt := rng.randf_range(0.03, split - 0.03)
		var dd := rng.randf_range(g_front + 30.0, g_back - 4.0)
		var tp := _at(gs.call(tt), dd)
		var rel := tp - pc
		if pow(rel.dot(tg) / 86.0, 2) + pow(rel.dot(ng) / 38.0, 2) >= 1.0: gx["trees"].append(_v(tp))
	for k in 4:
		var t0 := 0.06 + k * 0.065
		var rs2 : Array = sT.call(t0, t0 + 0.05)
		gx["sheds"].append(_lot(rs2[0], rs2[1], g_front + 2.0, -1.0, 14.0))
	var rcp : Array = sT.call(0.33, split - 0.03)
	gx["market_lot"] = _band_pts(rcp[0], rcp[1], g_front, g_front + 22.0)
	var ryd : Array = sT.call(y0, y1)
	gx["yard"] = _band_pts(ryd[0], ryd[1], g_front, g_back)
	var rdp : Array = sT.call(y0 + 0.02, y0 + 0.22)
	gx["depot"] = _lot(rdp[0], rdp[1], g_front + 2.0, -1.0, 22.0)
	for wr in [[y0 + 0.24, y0 + 0.33], [y0 + 0.35, y0 + 0.44]]:
		var rw : Array = sT.call(wr[0], wr[1])
		gx["warehouses"].append(_lot(rw[0], rw[1], g_front + 2.0, -1.0, 28.0))
	gx["yard_road"] = _arc_pts(ryd[0], ryd[1], yard_rd)
	var rtr : Array = sT.call(y0 + 0.02, tracks_end)
	for k in 6:
		gx["tracks"].append(_arc_pts(rtr[0], rtr[1], yard_rd + 12.0 + k * 9.0, 4.0))
	gx["lead"] = [_v(_at(gs.call(tracks_end - 0.02), yard_rd + 21.0)), _v(ttc), _v(ttc + tt_n * 420.0)]
	gx["turntable"] = {"c": _v(ttc), "r": 14.0, "t": _v(tt_t), "n": _v(tt_n), "rh_in": 26.0, "rh_out": 50.0}
	gx["cross"] = [_v(_at(mid_s, ring_off)), _v(_at(mid_s, g_back))]
	var back_pts : Array = []
	for k in range(0, 101, 2):
		var t10 := k / 100.0
		back_pts.append(_v(_at(gs.call(t10), lerpf(bk0, bk1, smoothstep(0.55, 1.0, t10)))))
	gx["back_road"] = back_pts
	gx["stops"] = [{"name": "Hill Park Farmers' Market", "at": _v(stops2[0])}, {"name": "Bluffside Freight Depot", "at": _v(stops2[1])}]
	EX["gap"] = gx
	print("[preview] gap filled: park + pond + farmers' market (%.0f m) beside Union Hill, rail yard + depot + roundhouse (%.0f m) beside Scott's" % [gap_len * split, gap_len * (1.0 - split)])
	# Union Hill's 4 stops on its front row
	# each stop: a patio pad (pavers + little tables), the stop marker on it
	for pt in uh_patios:
		_curve_bldg(pt[0], pt[1], pt[2], pt[3], Color(0.90, 0.84, 0.68))
		for k in 3:
			var tsx : float = lerpf(pt[0], pt[1], (k + 0.5) / 3.0)
			_dot(_at(tsx, (pt[2] + pt[3]) * 0.5), 1, Color(0.30, 0.22, 0.16))
		_dot(_at((pt[0] + pt[1]) * 0.5, (pt[2] + pt[3]) * 0.5), 3, Color(1.0, 0.85, 0.1))
	print("[preview] Church Hill stops: %d (slots %s)" % [uh_patios.size(), str(uh_slots)])
	var uh_streets : Array = []
	for row in 2:
		uh_streets.append(_arc_pts(uh_s0 - 6.0, uh_s1 + 6.0, uh_front + row * (UH_BLOCK_D + UH_ST) + UH_BLOCK_D + UH_ST * 0.5))
	for c8 in ucuts + [uh_s0, uh_s1]:
		uh_streets.append([_v(_at(c8, ring_off)), _v(_at(c8, uh_far - UH_ST * 0.5))])
	uh_streets.append(EX["uh_ms_link"])
	EX_uh["streets"] = uh_streets
	EX_uh["stop_names"] = ["The Steeple Tavern", "Parkside Bakehouse", "Circle Market", "Rowhouse Kitchen"]
	EX["church_hill"] = EX_uh
	print("[preview] Union Hill re-laid: %d rowhouses (was %d) in 2 rows along %.0f m of loop, %.0f m deep from the wall, church square at the gateway" % [n_uh, uh_houses, uh_s1 - uh_s0, uh_far])

	# ── the stadium at the south-east corner, the big lot curving along the loop north of it ──
	var nrm := Vector2(-tng.y, tng.x)
	if nrm.dot(wall[si]) < 0.0: nrm = -nrm
	var nb : Vector2 = wall[si] + nrm * (19.0 + 14.0 + meta["hw"])
	var turn := atan2(-tng.x, tng.y)
	_fill(_bowl(nb, meta["hl"], meta["hw"], turn), Color(0.25, 0.45, 0.95))
	var lot_yaw := atan2(-tng.y, tng.x)
	_curved_lot(wall, si, tng, meta["hl"] + 48.0, 186.0, 33.0, 163.0)     # starts past the rotunda's plaza
	# the SMALL lot (user 2026-11-07: "make it bigger to fill the space"): a band like the big lot, from the stadium's
	# south end to just short of where Main Street's back lane meets the ring road; driveways off the ring road
	# user 2026-11-07: the small lot LINES UP with the stadium's concrete apron — a rectangle square to the stadium, the
	# apron's width, straight off its south edge, as deep as it can go before the ring road / Main Street's back lane
	var ap_w : float = meta["hw"] + 12.0                            # the apron's half width (hb_stadium: HW + 12)
	var ap_s : float = meta["hl"] + 8.0                             # the apron's south edge from the bowl centre
	var lot_pt := func(x: float, y: float) -> Vector2:              # x across (+ = away from campus), y along (+ = north)
		return nb + nrm * x + tng * y
	var inner_x := -ap_w
	var dmin_in := INF
	for k in 11:
		dmin_in = minf(dmin_in, _wall_d(lot_pt.call(inner_x, -ap_s - 6.0 * k)))
	var too_near := func(p: Vector2) -> bool:
		if _wall_d(p) < ring_off + 9.0: return true                 # the ring road + a verge
		for q in lane_pts:
			if p.distance_to(Vector2(q[0], q[1])) < 14.0: return true
		for q in ms_line:
			if p.distance_to(Vector2(q[0], q[1])) < 22.0: return true
		return false
	var sdepth := 30.0
	while sdepth < 320.0:
		var bad := false
		for k in 13:
			var x := lerpf(inner_x, ap_w, k / 12.0)
			if too_near.call(lot_pt.call(x, -ap_s - (sdepth + 5.0))): bad = true; break
		if not bad:
			for x in [inner_x, ap_w]:
				if too_near.call(lot_pt.call(x, -ap_s - (sdepth + 5.0))): bad = true
		if bad: break
		sdepth += 5.0
	print("[preview] small lot: %.0f x %.0f m, square to the stadium apron (inner edge %.1f m off the wall)" % [2.0 * ap_w, sdepth, dmin_in])
	var s_in : Array = []
	var s_out : Array = []
	for k in 11:
		var y := -ap_s - 2.0 - (sdepth - 2.0) * k / 10.0
		s_in.append(_v(lot_pt.call(inner_x, y)))
		s_out.append(_v(lot_pt.call(ap_w, y)))
	var small_band : Array = s_in.duplicate()
	for k in range(s_out.size() - 1, -1, -1): small_band.append(s_out[k])
	var sbp := PackedVector2Array()
	for p9 in small_band: sbp.append(Vector2(p9[0], p9[1]))
	_fill(sbp, Color(0.35, 0.55, 1.0), true)
	var small_drives : Array = []
	for fr in [0.35, 0.8]:
		var pe : Vector2 = lot_pt.call(inner_x, -ap_s - 2.0 - (sdepth - 2.0) * fr)
		var pr := _at(_s_of(pe), ring_off)
		small_drives.append([_v(pr), _v(pe + (pe - pr).normalized() * 4.0)])
		_seg(pr, pe, 4.0, C_NEWROAD)
	var big_drives : Array = []
	for fr in [0.2, 0.55, 0.9]:
		var bd3 : float = s_se + north_sign * (meta["hl"] + 48.0 + 186.0 * fr)
		big_drives.append([_v(_at(bd3, ring_off)), _v(_at(bd3, 40.0))])
		_seg(_at(bd3, ring_off), _at(bd3, 40.0), 4.0, C_NEWROAD)

	# stops: Main Street's named shops spread along its shopfronts (yellow)
	var n_poi : int = ms.poi.size()
	for k in n_poi:
		var f : Array = shop_fronts[int((k + 0.5) * shop_fronts.size() / n_poi) % shop_fronts.size()]
		_dot(_at(f[0], f[1]), 4, Color(1.0, 0.85, 0.1))
	# export: the stadium pose + its lots, the ring road (Main Street carries it on the south bend), the campus wall
	var s_lot0 : float = s_se + north_sign * (meta["hl"] + 48.0)
	var s_lot1 : float = s_se + north_sign * (meta["hl"] + 14.0 + 220.0)
	EX["stadium"] = {"c": _v(nb), "axis": _v(tng), "hl": meta["hl"], "hw": meta["hw"],
		"big_lot": _band_pts(minf(s_lot0, s_lot1), maxf(s_lot0, s_lot1), 33.0, 163.0),
		"grove_band": _band_pts(minf(s_se + north_sign * (meta["hl"] + 4.0), s_lot0), maxf(s_se + north_sign * (meta["hl"] + 4.0), s_lot0), 33.0, 163.0, 3.0),     # the grove continues the big lot to the stadium (user 2026-11-07)
		"small_lot": small_band, "small_drives": small_drives, "big_drives": big_drives}
	var ring_pts : Array = []
	var sr := ms_b + TAPER
	while sr <= ms_b + TAPER + (FL - (ms_b - ms_a) - 2.0 * TAPER) + 0.1:
		ring_pts.append(_v(_at(sr, ring_off)))
		sr += 6.0
	EX["ring"] = ring_pts
	var wall_pts : Array = []
	for p8 in wall: wall_pts.append(_v(p8))
	EX["wall"] = wall_pts
	EX["note"] = "New Heights layout (Godot world x/z metres; Blender = (x, -z)). Written by tools/_relayout_preview.gd"
	DirAccess.make_dir_recursive_absolute(EXPORT.get_base_dir())
	var fx := FileAccess.open(EXPORT, FileAccess.WRITE)
	fx.store_string(JSON.stringify(EX))
	fx.close()
	print("[preview] exported layout -> " + EXPORT)
	img.save_png(OUT)
	print("[preview] wrote " + ProjectSettings.globalize_path(OUT))
	quit()
	return true

## a lot shaped like the campus loop: the band between offset_in and offset_out outside the wall, from arc length
## s0 to s0 + length along the wall (measured from wall[si] in the direction of tng)
func _curved_lot(wall: PackedVector2Array, si: int, tng: Vector2, s0: float, length: float, offset_in: float, offset_out: float) -> void:
	var start := _s_of(wall[si])
	var sign := 1.0 if FT[_fi(start)].dot(tng) > 0.0 else -1.0
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	var t := s0
	while t <= s0 + length:
		inner.append(_at(start + sign * t, offset_in))
		outer.append(_at(start + sign * t, offset_out))
		t += 4.0
	var poly := PackedVector2Array(inner)
	for k in range(outer.size() - 1, -1, -1):
		poly.append(outer[k])
	_fill(poly, Color(0.35, 0.55, 1.0), true)
	for r in range(1, 6):
		var fr := float(r) / 6.0
		for k in range(inner.size() - 1):
			_seg(inner[k].lerp(outer[k], fr), inner[k + 1].lerp(outer[k + 1], fr), 0.5, Color(0.30, 0.42, 0.70))
