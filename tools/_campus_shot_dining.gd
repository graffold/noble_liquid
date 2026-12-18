# The road in front of Dining Commons (user 2026-11-02: green patches through the road). Needs a window:
#   Godot --path . -s res://tools/_campus_shot_dining.gd
# Renders the chase-cam view along the nearest road twice — the tuned near clip and a 3 m one (perfect depth
# precision) — and prints, along that road, how far the drawn terrain rises above the drawn road ribbon.
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/45b38589-cb90-4669-86c0-787341fef3d9/scratchpad/"
var _s = null
var _cam : Camera3D = null
var _f := 0
var _shots : Array = []
var _i := 0

func _initialize() -> void:
	root.size = Vector2i(1600, 1000)
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_s)

func _process(_d: float) -> bool:
	_f += 1
	if _f == 50:
		_cam = Camera3D.new()
		_cam.fov = 68.0
		_s.add_child(_cam)
		var pad : Dictionary = _s._pads["Dining Commons"]
		var c := Vector2.ZERO
		var n := 0
		for poly in pad["polys"]:
			for q in poly:
				c += _s._w(q.x, q.y)
				n += 1
		c /= n
		# the nearest road segment to the building
		var best := -1
		var bd := 1e9
		for i in _s._segs.size():
			var sg : Array = _s._segs[i]
			var q := Geometry2D.get_closest_point_to_segment(c, sg[0], sg[1])
			if q.distance_to(c) < bd:
				bd = q.distance_to(c)
				best = i
		var sg2 : Array = _s._segs[best]
		var p : Vector2 = Geometry2D.get_closest_point_to_segment(c, sg2[0], sg2[1])
		var d : Vector2 = (sg2[1] - sg2[0]).normalized()
		print("[dining] building at (%.0f, %.0f); road %.0f m away at (%.0f, %.0f), hw %.1f" % [c.x, c.y, bd, p.x, p.y, sg2[2]])
		# terrain-over-road scan: for every road segment within 120 m, sample the ribbon (road_y) against the DRAWN
		# terrain triangles (_tri_h) on a 0.5 m grid across the road
		var worst := 0.0
		var bad := 0
		var tot := 0
		for sg in _s._segs:
			var a : Vector2 = sg[0]
			if a.distance_to(p) > 120.0:
				continue
			var b : Vector2 = sg[1]
			var dd : Vector2 = (b - a)
			var L := dd.length()
			if L < 0.01: continue
			var nrm := Vector2(-dd.y, dd.x) / L
			var t := 0.0
			while t <= L:
				for s in [-0.9, -0.5, 0.0, 0.5, 0.9]:
					var q2 : Vector2 = a + dd / L * t + nrm * float(sg[2]) * s
					var ry : float = _s._road_y(q2)
					var th : float = _tri_h(q2)
					tot += 1
					if th > ry - 0.01:
						bad += 1
						worst = maxf(worst, th - ry)
				t += 1.0
		print("[dining] road samples within 120 m: %d, terrain at/above the road: %d (%.1f%%), worst %.2f m" % [tot, bad, 100.0 * bad / maxf(1, tot), worst])
		var cp := Vector3(p.x, _s._hworld(p.x, p.y), p.y) - Vector3(d.x, 0, d.y) * 12.0 + Vector3(0, 5.0, 0)
		var at := Vector3(p.x, _s._hworld(p.x, p.y), p.y) + Vector3(d.x, 0, d.y) * 20.0
		_shots = [["dining_tuned", cp, at, float(_s.cam_near)], ["dining_precise", cp, at, 3.0],
			["dining_tuned_back", cp + Vector3(d.x, 0, d.y) * 40.0, at - Vector3(d.x, 0, d.y) * 70.0, float(_s.cam_near)]]
		if _s._van: _s._van.visible = false
	if _f > 55 and _i < _shots.size():
		var s = _shots[_i]
		if (_f - 56) % 8 == 0:
			_cam.near = s[3]
			_cam.make_current()
			_cam.look_at_from_position(s[1], s[2], Vector3.UP)
		elif (_f - 56) % 8 == 6:
			root.get_texture().get_image().save_png(OUT + s[0] + ".png")
			print("[shot] ", s[0])
			_i += 1
	return _i >= _shots.size() and _f > 56

## height of the DRAWN terrain mesh (triangles split on the 10-01 diagonal, like _build_terrain) at a world point
func _tri_h(p: Vector2) -> float:
	var mp : Vector2 = _s._to_map(p)
	var fx : float = (mp.x - _s._x0) / _s._step
	var fy : float = (mp.y - _s._y0) / _s._step
	var i := int(floor(fx))
	var j := int(floor(fy))
	if i < 0 or j < 0 or i >= _s._n - 1 or j >= _s._n - 1:
		return -INF
	var u := fx - i
	var v := fy - j
	var n : int = _s._n
	var h00 : float = _s._H[j * n + i]
	var h10 : float = _s._H[j * n + i + 1]
	var h01 : float = _s._H[(j + 1) * n + i]
	var h11 : float = _s._H[(j + 1) * n + i + 1]
	if u + v <= 1.0:
		return h00 + (h10 - h00) * u + (h01 - h00) * v
	return h11 + (h01 - h11) * (1.0 - u) + (h10 - h11) * (1.0 - v)
