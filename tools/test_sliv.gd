extends SceneTree
# Headless check for SLIV (vehicle #12, slammed '90s mini 4x4, built by tools/blender/build_sliv.py):
#   godot --headless --path . -s res://tools/test_sliv.gd
# Mounts it and checks the wheels (lean in, keep leaning while they roll), that a full pallet clears every
# part of the car, that the pallet reaches onto the tailgate, and that the spare is not treated as a road wheel.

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
	var vt = vdb.find("SLIV")
	_check(vt != null, "SLIV is in the fleet")
	_van = load("res://scripts/logistics/delivery_van_3d.gd").new()
	_van.vehicle = load("res://scripts/logistics/delivery_vehicle.gd").new("SLIV")
	root.add_child(_van)
	_van.set_physics_process(false)
	await process_frame
	_check(absf(_van._mesh_aabb.size.z - vt.length_m) < 0.01 and absf(_model().scale.x - 1.0) < 0.01, "imports at real size (scale %.3f)" % _model().scale.x)
	_check(_van._spin_wheels.size() == 4, "four road wheels, spare not one of them (%d)" % _van._spin_wheels.size())
	_check(not _van._brake_mats.is_empty(), "it has brake lights")

	for turn in [0.0, 1.3, 2.9]:
		var worst := 99.0
		for w in _van._spin_wheels:
			var n: Node3D = w["node"]
			n.basis = w["base"] * Basis(w["axis"], turn)
			var axle: Vector3 = (_van.global_basis.inverse() * n.global_basis * w["axis"]).normalized()
			if signf(axle.x) != signf(_van.to_local(n.global_position).x):
				axle = -axle                       # point it outwards; top leaning in = axle aims up
			worst = minf(worst, rad_to_deg(asin(axle.y)))
		_check(worst > 14.0, "rolled %.1f rad: every wheel still leans in (%.1f deg)" % [turn, worst])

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
	var gate: Node3D = _model().find_child("Tailgate", true, false)
	_check(gate != null and gate.find_child("Spare", true, false) != null, "the spare is bolted to the tailgate")
	var hinge: float = (_van._body.global_transform.affine_inverse() * gate.global_position).z
	var gate_end: float = hinge + 0.33
	_check(room.end.z > gate_end and room.end.z < gate_end + 0.15, "the pallet covers the tailgate and hangs out a little (%.2f m)" % (room.end.z - gate_end))
	print("=== sliv: %d fail(s)" % _fails)
	quit(1 if _fails > 0 else 0)

func _model() -> Node3D:
	return _van._body.get_child(0)
