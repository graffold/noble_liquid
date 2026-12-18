extends SceneTree
# Headless check for the Tsunami Turbo import (vehicle #10, NB Miata-style roadster):
#   godot --headless -s res://tools/test_tsunami_turbo.gd
# Mounts it and reports wheels / steering, front calipers on the steer pivots, the pallet floor (cage rack, 0.94 m)
# + position, and that the headlight turbo's compressor wheel spins — faster at speed than at idle.

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")

var _van = null
var _frame := 0
var _a0 := 0.0
var _idle_rate := 0.0

func _initialize() -> void:
	var root3d := Node3D.new()
	get_root().add_child(root3d)
	var floor_body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new(); bs.size = Vector3(200, 1, 200)
	col.shape = bs; floor_body.add_child(col); floor_body.position = Vector3(0, -0.5, 0)
	root3d.add_child(floor_body)
	var vt = VDB.find("Tsunami Turbo")
	print("[TEST] lookup -> ", vt.display_name if vt else "NULL", " | index 9 = ", VDB.at(9).display_name if VDB.at(9) else "NULL",
		" | types = ", VDB.all_types().size())
	var dv = DeliveryVehicle.new("Tsunami Turbo")
	_van = DeliveryVan3D.new()
	_van.vehicle = dv
	_van.position = Vector3(0, 0.3, 0)
	root3d.add_child(_van)

func _turbo() -> Dictionary:
	for es in _van._eng_spins:
		if String(es["node"].name).begins_with("EngSpin_Turbo"):
			return es
	return {}

func _process(_d: float) -> bool:
	_frame += 1
	var v = _van
	if _frame == 4:
		var sp = v.vehicle.spec()
		print("[TEST] name: ", sp.display_name, "  drive=", sp.drivetrain, "  hp=", sp.base_power, "  top=", sp.base_top_speed)
		print("[TEST] steer pivots: FL=", v._wheel_fl != null, " FR=", v._wheel_fr != null, "  spin wheels: ", v._spin_wheels.size())
		var cals : Array = []
		v._collect_prefixed(v, "Caliper_", cals)
		for c in cals:
			print("[TEST] caliper ", c.name, " steers=", c.get_parent() == v._wheel_fl or c.get_parent() == v._wheel_fr)
		print("[TEST] model aabb(body): ", v._mesh_aabb)
		print("[TEST] pallet floor(world)=", snappedf(v._bed_y + sp.ride_height_m, 0.001), " cargo_z=", v._cargo_z,
			" load top(world)=", snappedf(v._bed_y + sp.ride_height_m + 1.23, 0.001))
		var t = _turbo()
		print("[TEST] turbo wheel: ", not t.is_empty(), (" ratio=" + str(t["ratio"])) if not t.is_empty() else "")
		_a0 = t["ang"] if not t.is_empty() else 0.0
	if _frame == 34:
		var t = _turbo()
		if not t.is_empty():
			_idle_rate = wrapf(t["ang"] - _a0, 0.0, TAU)
			print("[TEST] idle: turbo turned ", snappedf(_idle_rate, 0.001), " rad in 30 frames (tps=", snappedf(v._eng_tps, 0.01), ")")
			_a0 = t["ang"]
		v.velocity = -v.global_transform.basis.z * 25.0
	if _frame > 34 and _frame < 95:
		v.velocity = -v.global_transform.basis.z * 25.0
	if _frame == 95:
		var t = _turbo()
		print("[TEST] at speed: tps=", snappedf(v._eng_tps, 0.01), "  faster than idle? ", v._eng_tps > 0.7,
			"  wheel basis changed: ", (not t["node"].basis.is_equal_approx(t["base"])) if not t.is_empty() else false)
		print("[TEST] DONE")
		quit()
	return false
