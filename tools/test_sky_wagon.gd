extends SceneTree
# Headless check for the Sky-Wagon import (vehicle #3, 240 wagon w/ R34 face, GLOSS paint + real glass + clear lamp covers):
#   godot --headless -s res://tools/test_sky_wagon.gd
# Mounts it and reports wheels / steering / spin, the front calipers riding the steer pivots,
# the pallet floor (wagon floor, 0.46 m) + position, and the toon paint.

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
	var vt = VDB.find("Sky-Wagon")
	print("[TEST] lookup -> ", vt.display_name if vt else "NULL", " | index 2 = ", VDB.at(2).display_name if VDB.at(2) else "NULL",
		" | types = ", VDB.all_types().size())
	var old = VDB.find("Suvaru BD-9 \"Boost Caboose\"")
	print("[TEST] legacy Boost Caboose -> ", old.display_name if old else "NULL")
	var dv = DeliveryVehicle.new("Sky-Wagon")
	_van = DeliveryVan3D.new()
	_van.vehicle = dv
	_van.position = Vector3(0, 0.3, 0)
	root3d.add_child(_van)

func _process(_d: float) -> bool:
	_frame += 1
	var v = _van
	if _frame == 4:
		var sp = v.vehicle.spec()
		print("[TEST] name: ", sp.display_name, "  drive=", sp.drivetrain, "  hp=", sp.base_power, "  top=", sp.base_top_speed)
		print("[TEST] steer pivots: FL=", v._wheel_fl != null, " FR=", v._wheel_fr != null, "  spin wheels: ", v._spin_wheels.size())
		if v._wheel_fl:
			print("[TEST] front pivot z: ", snappedf(v.to_local(v._wheel_fl.global_position).z, 0.01))
		var cals : Array = []
		v._collect_prefixed(v, "Caliper_", cals)
		for c in cals:
			print("[TEST] caliper ", c.name, " steers=", c.get_parent() == v._wheel_fl or c.get_parent() == v._wheel_fr)
		for sw in v._spin_wheels:   # front wheels should keep their negative camber (tilt about the car's length axis)
			print("[TEST] wheel ", sw["node"].name, " axle=", sw["axis"], " camber_deg=", snappedf(rad_to_deg(sw["node"].basis.get_euler().z), 0.1),
				" / ", snappedf(rad_to_deg(sw["node"].basis.get_euler().x), 0.1))
		print("[TEST] model aabb(body): ", v._mesh_aabb)
		print("[TEST] pallet floor(world)=", snappedf(v._bed_y + sp.ride_height_m, 0.001), " cargo_z=", v._cargo_z,
			" load top(world)=", snappedf(v._bed_y + sp.ride_height_m + 1.23, 0.001))
		var body = _find_mesh(v, "Body")
		if body:
			var m = body.get_active_material(0)
			print("[TEST] Body mat0: ", m.resource_name if m else "none", " diffuse_mode=", m.diffuse_mode if m else -1)
		print("[TEST] brake-light surfaces (glow on braking): ", v._brake_mats.size())
		var pc = _find_mesh(v, "PillarCover")
		print("[TEST] PillarCover found=", pc != null)
		var pl = _find_mesh(v, "PillarLamps")
		print("[TEST] PillarLamps found=", pl != null, " surfaces=", pl.mesh.get_surface_count() if pl else 0)
		print("[TEST] finish=", sp.paint_finish)
		_report_finish(v)
	if _frame == 6:
		print("[TEST] DONE")
		quit()
	return false

## print the in-game material on every paint / glass surface (satin paint = clearcoat, glass = alpha)
func _report_finish(n: Node) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var mi := n as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var m = mi.get_active_material(s)
			if m is StandardMaterial3D:
				var rn : String = String(m.resource_name).to_lower()
				if rn.contains("paint") or rn.contains("glass") or rn.contains("roof") or rn.contains("outline_white") or rn.contains("lens_cover") or rn.contains("taillight"):
					var sm := m as StandardMaterial3D
					print("[TEST]   ", mi.name, " / ", m.resource_name, "  clearcoat=", sm.clearcoat_enabled,
						" rough=", snappedf(sm.roughness, 0.01), " transp=", sm.transparency, " alpha=", snappedf(sm.albedo_color.a, 0.01),
						" diffuse=", sm.diffuse_mode)
	for c in n.get_children():
		_report_finish(c)

func _find_mesh(n: Node, nm: String):
	if n.name == nm and n is MeshInstance3D:
		return n
	for c in n.get_children():
		var r = _find_mesh(c, nm)
		if r:
			return r
	return null


