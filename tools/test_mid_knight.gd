extends SceneTree
# Headless check for the Mid-Knight Hauler import (vehicle #8, '86 bullnose + "2BZ" in the bed):
#   godot --headless -s res://tools/test_mid_knight.gd
# Looks it up by its OLD name ("Rally Truck"), mounts it, and reports wheels / steering, the
# front-deck pallet spot, the 45° tailgate, and that the engine pulleys + belts actually move
# (and move faster when the truck is going faster).

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")

var _van = null
var _frame := 0
var _a0 := {}
var _slow_turn := 0.0
var _wobbly := {}                                       # pulleys that tumbled instead of turning like a clock

func _initialize() -> void:
	var root3d := Node3D.new()
	get_root().add_child(root3d)
	var floor_body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new(); bs.size = Vector3(200, 1, 200)
	col.shape = bs; floor_body.add_child(col); floor_body.position = Vector3(0, -0.5, 0)
	root3d.add_child(floor_body)
	var vt = VDB.find("Rally Truck")                     # legacy name → must resolve
	print("[TEST] legacy lookup -> ", vt.display_name if vt else "NULL")
	var dv = DeliveryVehicle.new("Rally Truck")
	_van = DeliveryVan3D.new()
	_van.vehicle = dv
	_van.position = Vector3(0, 0.3, 0)
	root3d.add_child(_van)

func _crank_ang() -> float:
	for es in _van._eng_spins:
		if String(es["node"].name).begins_with("EngSpin_Crank"):
			return es["ang"]
	return -1.0

func _process(d: float) -> bool:
	_frame += 1
	var v = _van
	if _frame == 4:
		print("[TEST] name: ", v.vehicle.spec().display_name)
		print("[TEST] steer pivots: FL=", v._wheel_fl != null, " FR=", v._wheel_fr != null, "  spin wheels: ", v._spin_wheels.size())
		if v._wheel_fl:
			print("[TEST] front pivot z: ", snappedf(v.to_local(v._wheel_fl.global_position).z, 0.01))
		print("[TEST] model aabb(body): ", v._mesh_aabb)
		print("[TEST] deck floor(world)=", snappedf(v._bed_y + v.vehicle.spec().ride_height_m, 0.001), " cargo_z=", v._cargo_z)
		var tg = _find_any(v, "Tailgate")
		print("[TEST] tailgate: ", tg != null, (" rot(deg)=" + str(tg.rotation_degrees.snappedf(0.1))) if tg else "")
		var cals : Array = []
		v._collect_prefixed(v, "Caliper_", cals)
		for c in cals:
			print("[TEST] caliper ", c.name, " parent=", c.get_parent().name, " steers=", c.get_parent() == v._wheel_fl or c.get_parent() == v._wheel_fr)
		print("[TEST] engine spins: ", v._eng_spins.size(), "  belts: ", v._eng_belts.size())
		for es in v._eng_spins:
			print("[TEST]   ", es["node"].name, " ratio=", es["ratio"])
		for eb in v._eng_belts:
			print("[TEST]   belt r=", eb["r"], " shader=", eb["mat"].shader != null)
		_a0 = {"crank": _crank_ang(), "belt": v._eng_belts[0]["off"] if v._eng_belts.size() > 0 else -1.0}
	if _frame == 34:
		var a1 : float = _crank_ang()
		_slow_turn = wrapf(a1 - _a0["crank"], 0.0, TAU)
		print("[TEST] idle: crank turned ", snappedf(_slow_turn, 0.001), " rad in 30 frames, tps=", snappedf(v._eng_tps, 0.01),
			"  belt off ", snappedf(v._eng_belts[0]["off"], 0.0001) if v._eng_belts.size() > 0 else -1.0)
		v.velocity = -v.global_transform.basis.z * 25.0    # pretend we're flying down the road
	if _frame > 4:
		for es in v._eng_spins:
			if not _faces_back(es["node"]):
				_wobbly[String(es["node"].name)] = true
	if _frame > 34 and _frame < 95:
		v.velocity = -v.global_transform.basis.z * 25.0
	if _frame == 95:
		print("[TEST] at speed: tps=", snappedf(v._eng_tps, 0.01), " (idle was faster? ", v._eng_tps <= 0.61, ")")
		var alt = null
		for es in v._eng_spins:
			if String(es["node"].name).begins_with("EngSpin_Alt"):
				alt = es
		if alt:
			print("[TEST] alternator basis changed: ", not alt["node"].basis.is_equal_approx(alt["base"]))
		print("[TEST] pulleys turn like a clock: ", "ok" if _wobbly.is_empty() else "FAIL, tumbling: " + ", ".join(_wobbly.keys()))
		print("[TEST] DONE")
		quit(0 if _wobbly.is_empty() else 1)
	return false

## A pulley is a disc: its thin side must keep pointing along the truck the whole time it spins.
func _faces_back(n: Node3D) -> bool:
	var size : Vector3 = (n as MeshInstance3D).get_aabb().size
	var axle := Vector3.ZERO
	axle[size.min_axis_index()] = 1.0
	return absf((_van.global_basis.inverse() * n.global_basis * axle).normalized().z) > 0.99

func _find_any(n: Node, nm: String):
	if String(n.name).begins_with(nm):
		return n
	for c in n.get_children():
		var r = _find_any(c, nm)
		if r:
			return r
	return null
