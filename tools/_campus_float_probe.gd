# Is every building sitting ON the ground?  Godot --headless --path . -s res://tools/_campus_float_probe.gd
# For every grid node inside each footprint (and its model's bounding box), compare the building's own ground level
# (pad + its modelled slope) with the physics terrain there: >0 = floating, <0 = buried.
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
	var space = _s.get_world_3d().direct_space_state
	for name in _s._pads:
		var pad = _s._pads[name]
		var worst_up := 0.0
		var worst_dn := 0.0
		var n := 0
		for poly in pad["polys"]:
			var lo := Vector2(INF, INF); var hi := Vector2(-INF, -INF)
			for q in poly:
				lo = Vector2(minf(lo.x, q.x), minf(lo.y, q.y)); hi = Vector2(maxf(hi.x, q.x), maxf(hi.y, q.y))
			var y := lo.y
			while y <= hi.y:
				var x := lo.x
				while x <= hi.x:
					if _s._point_in_poly(Vector2(x, y), poly):
						var w = _s._w(x, y)
						var r = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(w.x, 400, w.y), Vector3(w.x, -100, w.y), 1))
						# skip wall-top hits
						var terrain : float = _s._hworld(w.x, w.y)
						var level : float = pad["h"]
						var slug : String = _s.BUILT.get(name, "")
						if slug != "":
							var meta = JSON.parse_string(FileAccess.open(_s.MODEL_DIR + slug + ".json", FileAccess.READ).get_as_text())
							var O := Vector2(meta["O"][0], meta["O"][1]); var ex := Vector2(meta["ex"][0], meta["ex"][1]); var ey := Vector2(meta["ey"][0], meta["ey"][1])
							var m : Vector2 = Transform2D(ex, ey, Vector2.ZERO).affine_inverse() * (Vector2(x, y) - O)
							level += _s._model_hill(slug, m.x, m.y)
						worst_up = maxf(worst_up, level - terrain)
						worst_dn = minf(worst_dn, level - terrain)
						n += 1
					x += 1.0
				y += 1.0
		print("[float] %-22s pts %4d   floating up to %.2f m   buried up to %.2f m" % [name, n, worst_up, -worst_dn])
	return true
