# Find model pieces that were BUILT ON THE GROUND in Blender but hover (or sink) in the game.
#   Godot --headless --path . -s res://tools/_campus_hover_scan.gd
# A vertex counts as "ground contact" when it sits within 0.6 m of the model's own ground (z = 0, or the hillside
# buildings' modelled slope). Per 3 m cell, the lowest such vertex is compared with the terrain under it.
extends SceneTree
var _s = null
var _f := 0
func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_s)
func _process(_d: float) -> bool:
	_f += 1
	if _f < 3:
		return false
	var total := 0
	for name in _s._models:
		var inst : Node3D = _s._models[name]
		var slug : String = _s.BUILT[name]
		var inv_inst : Transform3D = inst.global_transform.affine_inverse()
		var cells := {}
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			var xf : Transform3D = mi.global_transform
			for si in mi.mesh.get_surface_count():
				var verts : PackedVector3Array = mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
				for v in verts:
					var w : Vector3 = xf * v
					var l : Vector3 = inv_inst * w                 # model local: (X, Z, -Y)
					var ground_m : float = _s._model_hill(slug, l.x, -l.z)
					if l.y - ground_m > 0.6:
						continue                                   # not a ground-contact vertex
					var key := Vector2i(floori(w.x / 3.0), floori(w.z / 3.0))
					if not cells.has(key) or w.y < cells[key][0]:
						cells[key] = [w.y, mi.name, w]
		var bad := []
		var sunk := 0
		for key in cells:
			var w2 : Vector3 = cells[key][2]
			var gap : float = cells[key][0] - _s._hworld(w2.x, w2.z)
			if gap > 0.35:
				bad.append([gap, w2, cells[key][1]])
			elif gap < -1.0:
				sunk += 1
				if sunk <= 4 and name in ["North Residence Hall", "Chapel", "Arts & Humanities"]:
					var mp : Vector2 = Vector2(w2.x / 3.0 + _s._cx, w2.z / 3.0 + _s._cy)
					print("   sunk %.2f m  %s  map %s  part %s" % [gap, name, mp.snapped(Vector2(0.1, 0.1)), cells[key][1]])
		bad.sort_custom(func(a, b): return a[0] > b[0])
		total += bad.size()
		var worst : String = ("%.2f m at %s (%s)" % [bad[0][0], bad[0][1].snapped(Vector3.ONE), bad[0][2]]) if bad.size() else "-"
		print("[hover] %-22s contact cells %4d  hovering %3d  sunk>1m %3d  worst %s" % [name, cells.size(), bad.size(), sunk, worst])
	print("[hover] TOTAL hovering ground-contact cells: ", total)
	return true
