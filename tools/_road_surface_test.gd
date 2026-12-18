# Does the grass poke through the roads?  Godot --headless --path . -s res://tools/_road_surface_test.gd
# Samples points across every triangle of the road + path ribbons and compares the ribbon's height with the terrain's
# (the visible grass surface) right under it. Clearance < 1 cm = z-fighting / grass showing through.
extends SceneTree
var _s = null
var _f := 0
func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.skip_dressing = true
	root.add_child(_s)
func _physics_process(_d: float) -> bool:
	_f += 1
	if _f < 3: return false
	for nm in ["Roads_road", "Roads_path"]:
		var mi : MeshInstance3D = _s.get_node_or_null(nm)
		if mi == null:
			print("[road] no ", nm); continue
		var arr : Array = mi.mesh.surface_get_arrays(0)
		var v : PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n := 0; var bad := 0; var worst := -INF; var worst_at := Vector3.ZERO
		var bary := [Vector3(1,0,0), Vector3(0,1,0), Vector3(0,0,1), Vector3(0.5,0.5,0), Vector3(0,0.5,0.5), Vector3(0.5,0,0.5), Vector3(1,1,1) / 3.0,
			Vector3(0.7,0.15,0.15), Vector3(0.15,0.7,0.15), Vector3(0.15,0.15,0.7)]
		for t in range(0, v.size() - 2, 3):
			for b in bary:
				var p : Vector3 = v[t] * b.x + v[t + 1] * b.y + v[t + 2] * b.z
				var poke : float = _s._hworld(p.x, p.z) - p.y           # + = terrain above the road surface
				n += 1
				if poke > -0.01:
					bad += 1
				if poke > worst:
					worst = poke; worst_at = p
		var lifts : Array = []
		for t2 in range(0, v.size() - 2, 3):
			var c : Vector3 = (v[t2] + v[t2 + 1] + v[t2 + 2]) / 3.0
			lifts.append(c.y - _s._hworld(c.x, c.z))
			if c.y - _s._hworld(c.x, c.z) > 0.5:
				print("[road]    high at ", c.snapped(Vector3(1, 1, 1)), " lift ", snappedf(c.y - _s._hworld(c.x, c.z), 0.01))
		lifts.sort()
		print("[road]    road above the ground: median %.2f m, 95%% %.2f m, max %.2f m" % [lifts[lifts.size() / 2], lifts[int(lifts.size() * 0.95)], lifts[lifts.size() - 1]])
		print("[road] %s: %d triangles, %d samples, %d (%.2f%%) with grass at / above the road, worst %.2f m at %s" % [nm, v.size() / 3, n, bad, 100.0 * bad / maxf(n, 1), worst, str(worst_at.snapped(Vector3(1, 1, 1)))])
	return true
