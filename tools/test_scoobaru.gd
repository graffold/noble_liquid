extends SceneTree
# Headless check for the Scoobaru STu import:
#   godot --headless -s res://tools/test_scoobaru.gd
# Spawns vehicle #6 on a flat floor, drives it forward a few frames, and reports
# wheel detection / steering / spin + where the pallet envelope sits vs the spoiler.

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")

var _van = null
var _frame := 0

func _initialize() -> void:
	var root3d := Node3D.new()
	get_root().add_child(root3d)
	var floor_body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new(); bs.size = Vector3(200, 1, 200)
	col.shape = bs; floor_body.add_child(col); floor_body.position = Vector3(0, -0.5, 0)
	root3d.add_child(floor_body)
	var vt = VDB.find("Scoobaru STu")
	print("[TEST] type: ", vt.display_name, " mesh=", vt.mesh_path, " mount=", vt.pallet_mount)
	var dv = DeliveryVehicle.new(vt.display_name)
	_van = DeliveryVan3D.new()
	_van.vehicle = dv
	_van.position = Vector3(0, 0.3, 0)
	root3d.add_child(_van)

func _process(_d: float) -> bool:
	_frame += 1
	if _frame == 4:
		var v = _van
		print("[TEST] steer pivots: FL=", v._wheel_fl != null, " FR=", v._wheel_fr != null)
		if v._wheel_fl and v._wheel_fr:
			print("[TEST] front pivots x (van space): ", snappedf(v.to_local(v._wheel_fl.global_position).x, 0.01), " / ",
				snappedf(v.to_local(v._wheel_fr.global_position).x, 0.01), "  z: ", snappedf(v.to_local(v._wheel_fl.global_position).z, 0.01))
		print("[TEST] spin wheels: ", v._spin_wheels.size())
		for sw in v._spin_wheels:
			print("[TEST]   ", sw["node"].name, " axis=", sw["axis"], " r=", snappedf(sw["r"], 0.001), " sgn=", sw["sgn"])
		# pallet envelope vs spoiler underside (both in _body space)
		var top : float = v._bed_y + 1.23
		print("[TEST] bed_y(body)=", snappedf(v._bed_y, 0.001), " cargo_z=", v._cargo_z, " load top(body)=", snappedf(top, 0.001))
		var sp = _find(v, "Spoiler")
		if sp:
			var ab : AABB = sp.get_aabb()
			var gt : Transform3D = v._body.global_transform.affine_inverse() * sp.global_transform
			var lo := INF
			for i in 8:
				lo = minf(lo, (gt * ab.get_endpoint(i)).y)
			print("[TEST] spoiler underside(body)=", snappedf(lo, 0.001), " clearance=", snappedf(lo - top, 0.001))
		var body = _find(v, "Body")
		if body:
			var m = body.get_active_material(0)
			print("[TEST] Body mat0: ", m.resource_name if m else "none", " diffuse_mode=", m.diffuse_mode if m else -1)
		# simulate a roll: spin math as in _physics_process for 1 m forward
		for sw in v._spin_wheels:
			sw["ang"] = 1.0 / sw["r"]
		print("[TEST] 1 m of travel = ", snappedf(1.0 / v._spin_wheels[0]["r"], 0.01), " rad of wheel turn")
	if _frame == 6:
		print("[TEST] DONE")
		quit()
	return false

func _find(n: Node, nm: String):
	if n.name == nm and n is MeshInstance3D:
		return n
	for c in n.get_children():
		var r = _find(c, nm)
		if r:
			return r
	return null
