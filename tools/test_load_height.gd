extends SceneTree
# Headless table: how the HEIGHT of the weight changes each car.
#   godot --headless -s res://tools/test_load_height.gd
# Every car carries a 4 BBL-ish load (1300 lb) packed LOW / MID / TALL inside the
# stack, so both of its height sources show: the car's own pallet height (bed_m)
# and where the weight sits in the stack. Prints CG, stability, braking, tail-lift.

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")

class FakePallet:
	var w : float
	var h : float
	var yb : float
	func _init(weight: float, height: float, y_bias: float = 0.0) -> void:
		w = weight; h = height; yb = y_bias
	func total_weight() -> float:
		return w
	func center_of_mass() -> Dictionary:
		return {"weight": w, "x_bias": 0.0, "y_bias": yb, "height": h}

func _initialize() -> void:
	print("car                 bed   | load   CG m  stab  brake m/s2  tail-lift  dive x | advice")
	for vt in VDB.all_types():
		var empty := DeliveryVehicle.new(vt.display_name).final_handling()
		print("%-18s %.2f m | empty  %.2f  %.2f  %5.1f        -          %.2f" % [
			vt.display_name, empty["bed_m"], empty["cg_m"], empty["ssf"], empty["brake_decel"], empty["pitch_gain"]])
		for row in [["low", 0.12], ["mid", 0.40], ["tall", 0.75]]:
			var dv := DeliveryVehicle.new(vt.display_name)
			dv.add_pallet(FakePallet.new(1300.0, row[1]))
			var h := dv.final_handling()
			print("%-18s        | %-5s  %.2f  %.2f  %5.1f      %4.2f        %.2f" % [
				"", row[0], h["cg_m"], h["ssf"], h["brake_decel"], h["rear_light"], h["pitch_gain"]])
		var adv := DeliveryVehicle.packing_advice(vt.display_name, 350.0, 0.6)
		for l in adv["lines"]:
			print("      > ", l)
	print("[TEST] DONE")
	quit()
