# New Heights (user 2026-11-07: "the north west looks very empty"): the campus dressing the game scatters with
# MultiMeshes — groves, the empty-space fill (trees, shrubs, flowers, rocks, benches, picnic tables), path dressing
# (light poles, seat walls, boulders), the wall pieces — exported for Blender: each MultiMesh's mesh once as a GLB
# + every instance's world transform in BLENDER axes. MUST run WINDOWED (headless MultiMeshes report the origin):
#   Godot --path . -s res://tools/_new_heights_props_export.gd
extends SceneTree

const DIR := "C:/Users/lsosb/Desktop/viben liquid bliss/art work/buildings 3d/new_heights/props/"
const OUT := "C:/Users/lsosb/Desktop/viben liquid bliss/art work/buildings 3d/new_heights/new_heights_campus_props.json"
var _s = null
var _f := 0

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_s)

func _to_blender(t: Transform3D) -> Array:
	var C := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
	var Bb : Basis = C * t.basis * C.inverse()
	var o := C * t.origin
	return [[snappedf(Bb.x.x, 0.0001), snappedf(Bb.y.x, 0.0001), snappedf(Bb.z.x, 0.0001), snappedf(o.x, 0.01)],
		[snappedf(Bb.x.y, 0.0001), snappedf(Bb.y.y, 0.0001), snappedf(Bb.z.y, 0.0001), snappedf(o.y, 0.01)],
		[snappedf(Bb.x.z, 0.0001), snappedf(Bb.y.z, 0.0001), snappedf(Bb.z.z, 0.0001), snappedf(o.z, 0.01)]]

func _under(n: Node, roots: Array) -> bool:
	var p := n
	while p != null:
		if p in roots: return true
		p = p.get_parent()
	return false

func _process(_d: float) -> bool:
	_f += 1
	if _f < 20: return false                                  # let the scene build its dressing
	var skip : Array = []
	if _s.mill: skip.append(_s.mill)
	if _s.main_st: skip.append(_s.main_st)
	for a in _s.plan_areas:
		if a.area_name != "Campus": skip.append(a)
	var wpoly := PackedVector2Array()
	for p in _s._data["boundary"]:
		wpoly.append(_s._w(float(p[0]), float(p[1])))
	var grown : PackedVector2Array = Geometry2D.offset_polygon(wpoly, 6.0)[0]     # the wall itself sits on the line
	DirAccess.make_dir_recursive_absolute(DIR)
	var groups : Array = []
	var total := 0
	var saved := {}                                            # one GLB per (mesh, material) — chunks share meshes
	for mmi in _s.find_children("*", "MultiMeshInstance3D", true, false):
		if _under(mmi, skip) or not (mmi as MultiMeshInstance3D).visible: continue
		var mm : MultiMesh = (mmi as MultiMeshInstance3D).multimesh
		if mm == null or mm.mesh == null: continue
		var n : int = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		var xf : Array = []
		var gt : Transform3D = (mmi as Node3D).global_transform
		for i in n:
			var t : Transform3D = gt * mm.get_instance_transform(i)
			if not Geometry2D.is_point_in_polygon(Vector2(t.origin.x, t.origin.z), grown): continue    # campus only
			xf.append(_to_blender(t))
		if xf.is_empty(): continue
		var mkey := "%d_%d" % [mm.mesh.get_instance_id(), (mmi as MultiMeshInstance3D).material_override.get_instance_id() if (mmi as MultiMeshInstance3D).material_override else 0]
		if saved.has(mkey):
			groups.append({"id": groups.size(), "glb": saved[mkey], "node": str(mmi.name), "xf": xf})
			total += xf.size()
			continue
		# the mesh, with the instance's material override baked on, as its own GLB
		var holder := Node3D.new()
		var mi := MeshInstance3D.new()
		mi.mesh = mm.mesh
		mi.material_override = (mmi as MultiMeshInstance3D).material_override
		holder.add_child(mi)
		mi.owner = holder
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		var id := groups.size()
		var path := DIR + "prop_%d.glb" % id
		if doc.append_from_scene(holder, st) == OK and doc.write_to_filesystem(st, path) == OK:
			groups.append({"id": id, "glb": path, "node": str(mmi.name), "xf": xf})
			saved[mkey] = path
			total += xf.size()
		holder.free()
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string(JSON.stringify({"groups": groups}))
	f.close()
	print("[props export] %d groups, %d instances -> %s" % [groups.size(), total, OUT])
	for g in groups: print("   ", g["node"], "  x", g["xf"].size())
	quit()
	return true
