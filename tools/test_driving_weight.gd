extends SceneTree
# Headless table of every car's straight-line numbers under the current driving model
# (see DeliveryVehicle.USE_OLD_DRIVING_OG):
#   godot --headless -s res://tools/test_driving_weight.gd
# For each car: empty, and every pallet slot filled to capacity. Prints top speed, the
# reported 0-60, a 0-60 re-timed by stepping DeliveryVehicle.accel_curve() (must match),
# the weight on the drive axle and the launch multiplier.

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")

class FakePallet:
	var w : float
	var y_bias : float
	func _init(weight: float, yb: float = 0.0) -> void:
		w = weight; y_bias = yb
	func total_weight() -> float:
		return w
	func center_of_mass() -> Dictionary:
		return {"weight": w, "x_bias": 0.0, "y_bias": y_bias, "height": 0.4}

func _timed_0_60(h: Dictionary) -> float:
	var v := 0.0; var t := 0.0; var dt := 0.005
	while v < 26.8224 and t < 30.0:
		v += DeliveryVehicle.accel_curve(h, v, h["top_speed"]) * dt
		t += dt
	return t

func _row(dv: DeliveryVehicle, label: String) -> void:
	var h := dv.final_handling()
	print("  %-7s %6.0f lb | top %5.1f mph | 0-60 %4.2f s (timed %4.2f) | drive axle %3.0f%% | launch x%.2f" % [
		label, h["total_weight"], h["top_mph"], h["zero_to_sixty"], _timed_0_60(h),
		h["drive_share"] * 100.0, h["launch_mult"]])

func _initialize() -> void:
	print("[TEST] USE_OLD_DRIVING_OG = ", DeliveryVehicle.USE_OLD_DRIVING_OG)
	for vt in VDB.all_types():
		print("[TEST] %s  (%s, %d hp)" % [vt.display_name, vt.drivetrain, vt.base_power])
		_row(DeliveryVehicle.new(vt.display_name), "empty")
		var full := DeliveryVehicle.new(vt.display_name)
		for i in vt.pallet_slots:
			full.add_pallet(FakePallet.new(vt.capacity))
		_row(full, "full")
		# same weight packed to the BACK of the pallet vs the FRONT (placement only)
		var back := DeliveryVehicle.new(vt.display_name)
		back.add_pallet(FakePallet.new(vt.capacity, 1.0))
		_row(back, "1 back")
		var front := DeliveryVehicle.new(vt.display_name)
		front.add_pallet(FakePallet.new(vt.capacity, -1.0))
		_row(front, "1 front")
	print("[TEST] DONE")
	quit()
