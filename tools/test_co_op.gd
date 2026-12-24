extends SceneTree
# Headless check for Co-op (vehicle #13, little hatch with open barn doors, built by tools/blender/build_co_op.py):
#   godot --headless --path . -s res://tools/test_co_op.gd
# Mounts it and checks the wheels, that a full pallet clears every part of the car, and that the barn doors
# stand open at 90 degrees along both sides of the pallet.

var _fails := 0
var _van = null

func _check(ok: bool, msg: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + msg)
	if not ok:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var vdb = load("res://scripts/data/delivery_vehicle_database.gd")
	var vt = vdb.find("Co-op")
	_check(vt != null, "Co-op is in the fleet")
	_van = load("res://scripts/logistics/delivery_van_3d.gd").new()
	_van.vehicle = load("res://scripts/logistics/delivery_vehicle.gd").new("Co-op")
	root.add_child(_van)
	_van.set_physics_process(false)
	await process_frame
	_check(absf(_van._mesh_aabb.size.z - vt.length_m) < 0.01 and absf(_model().scale.x - 1.0) < 0.01, "imports at real size (scale %.3f)" % _model().scale.x)
	_check(_van._spin_wheels.size() == 4, "four road wheels and nothing else spins (%d)" % _van._spin_wheels.size())
	_check(not _van._brake_mats.is_empty(), "it has brake lights")

	# the pallet's space: 40 x 48 in, 1.23 m tall, from just above the floor and its ink outline (2 cm)
	var room := AABB(Vector3(-0.508, _van._bed_y + 0.02, _van._cargo_z - 0.6096), Vector3(1.016, 1.21, 1.2192))
	var walls: Array = []
	for k in 3:
		var n := Vector3.ZERO
		n[k] = 1.0
		walls.append(Plane(n, room.end[k]))
		walls.append(Plane(-n, -room.position[k]))
	var hits := {}
	for mi in _model().find_children("*", "MeshInstance3D", true, false):
		var xf: Transform3D = _van._body.global_transform.affine_inverse() * mi.global_transform
		var tris: PackedVector3Array = mi.mesh.get_faces()
		for i in range(0, tris.size(), 3):
			var bit := PackedVector3Array([xf * tris[i], xf * tris[i + 1], xf * tris[i + 2]])
			for side in walls:                     # cut away whatever is outside the pallet's space
				bit = Geometry3D.clip_polygon(bit, side)
				if bit.is_empty():
					break
			if not bit.is_empty():
				hits[mi.name] = bit[0]
				break
	_check(hits.is_empty(), "a full pallet clears the whole car %s" % [hits])
	# the open barn doors: straight back, one along each side of the pallet, reaching past its end
	var inv: Transform3D = _van._body.global_transform.affine_inverse()
	for side in ["L", "R"]:
		var door: MeshInstance3D = _model().find_child("BarnDoor" + side, true, false)
		_check(door != null, "barn door %s is there" % side)
		if door == null:
			continue
		var box: AABB = (inv * door.global_transform) * door.get_aabb()
		_check(box.size.x < 0.15 and box.size.z > 0.6, "it stands open at 90 degrees (%.2f wide, %.2f back)" % [box.size.x, box.size.z])
		var gap: float = minf(absf(box.position.x), absf(box.end.x)) - room.end.x
		_check(gap > 0.0 and gap < 0.15, "it hugs the pallet (%.0f cm away)" % (gap * 100.0))
		_check(box.position.z < room.end.z - 0.4 and box.end.z > room.end.z, "and covers the pallet to its very end (%.2f past it)" % (box.end.z - room.end.z))
	print("=== co-op: %d fail(s)" % _fails)
	quit(1 if _fails > 0 else 0)

func _model() -> Node3D:
	return _van._body.get_child(0)
