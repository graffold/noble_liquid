# Campus wall checks: where roads end vs the wall line; openings; pieces floating / buried.
extends SceneTree
var _s = null
var _f := 0
func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_s)
func _physics_process(_d: float) -> bool:
	_f += 1
	if _f < 3:
		return false
	var cen := Vector2(_s._cx, _s._cy)
	var bnd : Array = _s._data["boundary"]
	var outs : Array = []
	for r in _s._data["roads"]:
		if str(r["kind"]) != "minor": continue
		for e in [r["pts"][0], r["pts"][r["pts"].size() - 1]]:
			var p := Vector2(e[0], e[1])
			# radial excess vs the boundary point at the same bearing
			var a := (p - cen).angle()
			var best := 0
			var bd := INF
			for i in bnd.size():
				var q := Vector2(bnd[i][0], bnd[i][1])
				var dd : float = absf(angle_difference((q - cen).angle(), a))
				if dd < bd: bd = dd; best = i
			var R : float = (Vector2(bnd[best][0], bnd[best][1]) - cen).length()
			var ex : float = (p - cen).length() - R
			if ex > -6.0:
				outs.append(snappedf(ex, 0.1))
				if ex < 2.0: print("   dead-end near the wall at map ", p.snapped(Vector2(0.1, 0.1)), "  bearing ", snappedf(rad_to_deg(a), 1.0))
	outs.sort()
	print("[wall] minor-road ends near the edge (map units past the campus edge; wall is at +%.1f): %s" % [_s.WALL_OUT, str(outs)])
	print("[wall] openings: %d   pieces: %d" % [_s.wall_gaps.size(), _s.wall_pieces.size()])
	var total : float = 0.0
	for i in _s._wall_line.size(): total += (_s._wall_line[(i + 1) % _s._wall_line.size()] - _s._wall_line[i]).length()
	for g in _s.wall_gaps:
		var cum := [0.0]
		for i in _s._wall_line.size(): cum.append(cum[i] + (_s._wall_line[(i + 1) % _s._wall_line.size()] - _s._wall_line[i]).length())
		var p : Vector2 = _s._wall_point(cum, (g[0] + g[1]) * 0.5)
		print("   opening %.0f m wide at world ", g[1] - g[0], " ", p.snapped(Vector2(1, 1)), "  bearing ", snappedf(rad_to_deg(p.angle()), 1.0))
	return true
