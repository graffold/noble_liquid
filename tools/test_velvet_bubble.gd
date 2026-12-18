extends SceneTree
# Headless check for the Velvet Bubble import (vehicle #1):
#   godot --headless -s res://tools/test_velvet_bubble.gd
# Looks it up by its OLD name to prove saves still resolve, mounts it, and reports wheels /
# steering / spin, the pallet floor + position, the tailgate node and the toon paint.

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
	var vt = VDB.find("Chevalier '55 Camino")          # legacy name → must resolve
	print("[TEST] legacy lookup -> ", vt.display_name if vt else "NULL", " | index 0 = ", VDB.at(0).display_name)
	var dv = DeliveryVehicle.new("Chevalier '55 Camino")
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
			print("[TEST] front pivots x: ", snappedf(v.to_local(v._wheel_fl.global_position).x, 0.01), " / ",
				snappedf(v.to_local(v._wheel_fr.global_position).x, 0.01), "  z: ", snappedf(v.to_local(v._wheel_fl.global_position).z, 0.01))
		print("[TEST] spin wheels: ", v._spin_wheels.size())
		for sw in v._spin_wheels:
			print("[TEST]   ", sw["node"].name, " axis=", sw["axis"], " r=", snappedf(sw["r"], 0.001), " sgn=", sw["sgn"])
		print("[TEST] bed_y(body)=", snappedf(v._bed_y, 0.001), " -> world floor ", snappedf(v._bed_y + v.vehicle.spec().ride_height_m, 0.001),
			" cargo_z=", v._cargo_z, " load top(world)=", snappedf(v._bed_y + v.vehicle.spec().ride_height_m + 1.23, 0.001))
		var tg = _find_any(v, "Tailgate")
		print("[TEST] tailgate node: ", tg != null, (" at body z " + str(snappedf(v._body.to_local(tg.global_position).z, 0.01))) if tg else "")
		var body = _find_mesh(v, "Body")
		if body:
			var m = body.get_active_material(0)
			print("[TEST] Body mat0: ", m.resource_name if m else "none", " diffuse_mode=", m.diffuse_mode if m else -1)
	if _frame == 6:
		print("[TEST] DONE")
		quit()
	return false

func _find_any(n: Node, nm: String):
	if String(n.name).begins_with(nm):
		return n
	for c in n.get_children():
		var r = _find_any(c, nm)
		if r:
			return r
	return null

func _find_mesh(n: Node, nm: String):
	if n.name == nm and n is MeshInstance3D:
		return n
	for c in n.get_children():
		var r = _find_mesh(c, nm)
		if r:
			return r
	return null
