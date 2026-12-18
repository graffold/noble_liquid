# Campus wall tests:  Godot --headless --path . -s res://tools/_wall_test.gd
#   GROUND  every piece: its foundation reaches below the lowest ground under it (no floating), and the wall above
#           ground is not buried by more than 0.6 m (its top still shows)
#   GATES   drive in through every opening from the ring road: the car must get through
#   SOLID   drive straight at the wall away from any opening: the car must be stopped
extends SceneTree
var _s = null
var _fails := 0

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.skip_dressing = true
	root.add_child(_s)
	_run()

func _wait(n: int) -> void:
	for i in n: await physics_frame

func _cum() -> Array:
	var L : Array = _s._wall_line
	var cum := [0.0]
	for i in L.size(): cum.append(cum[i] + (L[(i + 1) % L.size()] - L[i]).length())
	return cum

func _drive_through(p: Vector2, inward: Vector2, frames: int):
	var start : Vector2 = p - inward * 15.0
	_s._spawn_van(Vector3(start.x, _s._hworld(start.x, start.y), start.y), atan2(-inward.x, -inward.y))
	await _wait(20)
	Input.action_press("gas")
	await _wait(frames)
	Input.action_release("gas")
	var vp : Vector3 = _s._van.global_position
	return (Vector2(vp.x, vp.z) - p).dot(inward)          # metres past the wall line (+ = got in)

func _run() -> void:
	await _wait(5)
	var cen : Vector2 = _s._w(_s._cx, _s._cy)
	# GROUND
	var bad := 0; var worst_float := 0.0; var worst_bury := 0.0
	for pc in _s.wall_pieces:
		var org : Vector3 = pc[1]; var dir : Vector2 = pc[2]; var L : float = pc[3]
		var lo := INF
		for t in [0.0, 0.25, 0.5, 0.75, 1.0]:
			for side in [-0.5, 0.5]:
				var q : Vector2 = Vector2(org.x, org.z) + dir * L * t + Vector2(-dir.y, dir.x) * side
				lo = minf(lo, _s._hworld(q.x, q.y))
		var fl : float = (org.y - 2.5) - lo                       # foundation bottom above the lowest ground = floating
		var bu : float = 0.0
		var mid : Vector2 = Vector2(org.x, org.z) + dir * L * 0.5
		bu = _s._hworld(mid.x, mid.y) - org.y                     # ground above the piece's base at its middle
		worst_float = maxf(worst_float, fl); worst_bury = maxf(worst_bury, bu)
		if fl > 0.0 or bu > 0.6:
			bad += 1
	print("[wall] GROUND: %d pieces, %d bad, worst float %.2f m, worst bury %.2f m" % [_s.wall_pieces.size(), bad, maxf(worst_float, 0.0), worst_bury])
	if bad > 0: _fails += 1
	# GATEWAYS: arch level on its two pillars, and high over the road (intrados 5.2 m + elliptical rise above the base)
	var gw_bad := 0
	for ar in _s.wall_arches:
		var org : Vector3 = ar[0]; var dir : Vector2 = ar[1]; var L : float = ar[2]
		var rise : float = minf(L * 0.28, 4.6)
		var minclear := INF
		for k in 21:
			var t := float(k) / 20.0
			var q : Vector2 = Vector2(org.x, org.z) + dir * L * t
			var under : float = org.y + 5.2 + rise * sin(PI * t) * 0.0 + rise * sqrt(maxf(0.0, 1.0 - pow(2.0 * t - 1.0, 2.0)))
			if t > 0.15 and t < 0.85:                                # the driven part of the opening
				minclear = minf(minclear, under - _s._hworld(q.x, q.y))
		# both pillars at the arch's base (same level), neither floating
		var pil := 0
		for pc in _s.wall_pieces:
			if pc[0] == "gate_pillar" and absf(pc[1].y - org.y) < 0.01 and (Vector2(pc[1].x, pc[1].z) - Vector2(org.x, org.z)).length() < L + 3.0:
				pil += 1
		var ok := minclear >= 4.5 and pil >= 2
		if not ok: gw_bad += 1
		print("[wall] GATEWAY span %.1f m: clearance over the road %.1f m, pillars at the arch's level %d  %s" % [L, minclear, pil, "ok" if ok else "FAIL"])
	if gw_bad > 0: _fails += 1
	# GATES
	var cum := _cum()
	for g in _s.wall_gaps:
		var p : Vector2 = _s._wall_point(cum, (g[0] + g[1]) * 0.5)
		var inward : Vector2 = (cen - p).normalized()
		var got : float = await _drive_through(p, inward, 320)
		var ok := got > 8.0
		print("[wall] GATE at %s (%.0f m wide): car ended %.1f m inside  %s" % [str(p.snapped(Vector2(1, 1))), g[1] - g[0], got, "ok" if ok else "FAIL"])
		if not ok: _fails += 1
	# SOLID: midway between two openings
	if _s.wall_gaps.size() >= 2:
		for gi in [0, 2]:
			var a : float = _s.wall_gaps[gi][1]; var b : float = _s.wall_gaps[(gi + 1) % _s.wall_gaps.size()][0]
			if b < a: b += cum[cum.size() - 1]
			var p : Vector2 = _s._wall_point(cum, (a + b) * 0.5)
			var inward : Vector2 = (cen - p).normalized()
			var got : float = await _drive_through(p, inward, 320)
			var ok := got < 0.5
			print("[wall] SOLID at %s: car ended %.1f m past the wall line  %s" % [str(p.snapped(Vector2(1, 1))), got, "ok" if ok else "FAIL"])
			if not ok: _fails += 1
	print("[wall] RESULT: %s" % ("ALL PASS" if _fails == 0 else "%d FAILS" % _fails))
	quit()
