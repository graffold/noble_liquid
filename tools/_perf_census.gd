# Where do the triangles go?  Godot --headless --path . -s res://tools/_perf_census.gd
extends SceneTree

func _tris(m: Mesh) -> int:
	if m == null: return 0
	var n := 0
	for i in m.get_surface_count():
		var a := m.surface_get_arrays(i)
		var idx = a[Mesh.ARRAY_INDEX]
		n += (idx.size() if idx != null and idx.size() > 0 else a[Mesh.ARRAY_VERTEX].size()) / 3
	return n

func _initialize() -> void:
	var s = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(s)
	await process_frame
	var rows : Array = []
	for mi in s.find_children("*", "MeshInstance3D", true, false):
		var t := _tris(mi.mesh)
		var top : Node = mi
		while top.get_parent() != s and top.get_parent() != null: top = top.get_parent()
		rows.append([t, str(top.name) + "/" + str(mi.name), 1])
	for mm in s.find_children("*", "MultiMeshInstance3D", true, false):
		var m : MultiMesh = mm.multimesh
		rows.append([_tris(m.mesh) * m.instance_count, "MULTI " + str(mm.name) + " x" + str(m.instance_count), m.instance_count])
	var groups := {}
	for r in rows:
		var key : String = r[1].split("/")[0]
		groups[key] = int(groups.get(key, 0)) + int(r[0])
	var g : Array = []
	for k in groups: g.append([groups[k], k])
	g.sort_custom(func(a, b): return a[0] > b[0])
	var tot := 0
	for x in g: tot += int(x[0])
	print("[census] total %d triangles in %d mesh nodes" % [tot, rows.size()])
	for x in g.slice(0, 25): print("[census] %9d  %s" % [x[0], x[1]])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	for x in rows.slice(0, 15): print("[census]   big %9d  %s" % [x[0], x[1]])
	quit()
