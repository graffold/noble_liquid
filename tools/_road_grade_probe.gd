# How steep are the campus roads?  Godot --headless --path . -s res://tools/_road_grade_probe.gd
# Walks every road/path centreline at 1 m and reports the grade over 8 m windows (rise / run), worst stretches first,
# with the nearest building so a steep bit can be found on the map.
extends SceneTree
var _s = null
var _f := 0
func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.skip_dressing = true
	_s.with_mill = false
	root.add_child(_s)
func _near(mp: Vector2) -> String:
	var best := ""; var bd := INF
	for nm in _s._pads:
		var d : float = _s._dist_to_polys(mp, _s._pads[nm]["polys"])
		if d < bd:
			bd = d; best = nm
	return "%s (%.0f u)" % [best, bd]
func _physics_process(_d: float) -> bool:
	_f += 1
	if _f < 3: return false
	var hits : Array = []
	var ri := 0
	var all_g : Array = []
	for r in _s._data["roads"]:
		var raw : Array = r["pts"]
		var pts : Array = []
		for k in range(raw.size()):
			var a : Vector2 = _s._w(raw[k][0], raw[k][1])
			pts.append(a)
			if k + 1 < raw.size():
				var b : Vector2 = _s._w(raw[k + 1][0], raw[k + 1][1])
				var n_sub : int = int(a.distance_to(b))
				for s in range(1, n_sub):
					pts.append(a.lerp(b, float(s) / n_sub))
		var cum := [0.0]
		for k in range(1, pts.size()):
			cum.append(cum[k - 1] + pts[k].distance_to(pts[k - 1]))
		var worst := 0.0; var worst_at := Vector2.ZERO
		var j := 0
		for k in pts.size():
			while j < pts.size() - 1 and cum[j] - cum[k] < 8.0: j += 1
			var run : float = cum[j] - cum[k]
			if run < 4.0: break
			var g : float = absf(_s._hworld(pts[j].x, pts[j].y) - _s._hworld(pts[k].x, pts[k].y)) / run
			all_g.append(g)
			if g > worst:
				worst = g; worst_at = (pts[k] + pts[j]) * 0.5
		hits.append([worst, ri, r["kind"], worst_at])
		ri += 1
	hits.sort_custom(func(a, b): return a[0] > b[0])
	for h in hits:
		if h[0] < 0.12: break
		var mp : Vector2 = _s._to_map(h[3])
		print("[grade] road %d %s  max %.0f%%  at world %s map %s  near %s" % [h[1], h[2], h[0] * 100.0, str(h[3].snapped(Vector2(1,1))), str(mp.snapped(Vector2(1,1))), _near(mp)])
	all_g.sort()
	print("[grade] samples %d  median %.1f%%  95%% %.1f%%  >15%%: %d  >25%%: %d" % [all_g.size(), all_g[all_g.size()/2]*100, all_g[int(all_g.size()*0.95)]*100, all_g.filter(func(x): return x > 0.15).size(), all_g.filter(func(x): return x > 0.25).size()])
	return true
