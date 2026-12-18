# delivery_load_balance_test.gd — headless: a drop-off re-balances the REAL 3D van.
# A balanced pallet (2 half kegs on each side) → deliver the right-hand kegs → the van is now
# left-heavy (pulls left, leans, steers asymmetrically) and lighter (quicker, shorter stops, less sag);
# re-packing the rest to the middle balances it again; delivering the rest empties it.
# Run: godot --headless --path <project> --script scripts/tests/delivery_load_balance_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

const FAKE_DISTRICT := """extends Node3D
func poi_curb(name: String, out_m: float = 6.0) -> Vector3:
	return {"The Tap List": Vector3(10, 0, 20), "Campus Pub": Vector3(200, 0, 20)}.get(name, Vector3.INF)
"""
const FAKE_CAMPUS := """extends Node
var _van = null
var mill = null
var main_st = null
"""

func _script(src: String) -> GDScript:
	var s := GDScript.new()
	s.source_code = src
	s.reload()
	return s

func _initialize() -> void:
	_run.call_deferred()

func _h(van) -> Dictionary:
	return van.get("_h")

func _summary(h: Dictionary) -> String:
	return "load %.2f · L/R %+.0f lb · steer_pull %+.2f · side_pull %+.2f · 0-60 %.2fs · brake %.1f m/s²" % [
		float(h["load_ratio"]), float(h["imbalance_lb"]), float(h["steer_pull"]), float(h["side_pull"]),
		float(h["zero_to_sixty"]), float(h["brake_decel"])]

func _run() -> void:
	await process_frame
	var tm = root.get_node("TimeManager")
	tm.year = 1; tm.month = 1; tm.day = 2; tm.hour = 10
	tm.minute_of_day = 600.0
	tm._day_timer = (10.0 / 24.0) * tm.REAL_SECONDS_PER_DAY
	var dr = root.get_node("DeliveryRoutes")
	dr.stops.clear()
	dr.truck = {
		"Haze Craze": { "cases": 0, "can_cases": 0, "bottle_cases": 0, "bbl": 1.0, "keg_money_per_bbl": 380.0, "quality": 80.0, "style": "" },
		"Bluff Pils": { "cases": 0, "can_cases": 0, "bottle_cases": 0, "bbl": 1.0, "keg_money_per_bbl": 380.0, "quality": 80.0, "style": "" } }
	for o in [["The Tap List", "craft_bar", "Haze Craze"], ["Campus Pub", "pub", "Bluff Pils"]]:
		var s := { "venue_id": "the_heights:" + str(o[0]).to_lower().replace(" ", "_"), "name": o[0],
			"borough": "the_heights", "type": o[1], "day": 1, "beer": o[2], "cases": 0, "bbl": 1.0,
			"status": "loaded", "late": false }
		dr.stops.append(s)
		dr.ensure_invoice(s, 0)

	# The REAL car (Velvet Bubble, RWD, one pallet in the back)
	var van = load("res://scripts/logistics/delivery_van_3d.gd").new()
	van.vehicle = load("res://scripts/logistics/delivery_vehicle.gd").new("Velvet Bubble")
	van.position = Vector3(500, 0, 500)
	var district = _script(FAKE_DISTRICT).new()
	var campus = _script(FAKE_CAMPUS).new()
	campus.mill = district
	campus._van = van
	root.add_child(district)
	root.add_child(campus)
	root.add_child(van)
	await process_frame
	var empty_h: Dictionary = _h(van).duplicate()
	var empty_body: float = van.get("_body").position.y
	print("  empty:          " + _summary(empty_h))

	# Deck Y low = the truck's RIGHT side. Tap List's kegs on the right, Campus Pub's on the left.
	var stack := PalletStack.new()
	stack.add_dropped("keg_half_full", Vector2(12, 9), "up", false, "Haze Craze")
	stack.add_dropped("keg_half_full", Vector2(36, 9), "up", false, "Haze Craze")
	var l1 = stack.add_dropped("keg_half_full", Vector2(12, 31), "up", false, "Bluff Pils")
	var l2 = stack.add_dropped("keg_half_full", Vector2(36, 31), "up", false, "Bluff Pils")
	var rd = load("res://scripts/logistics/delivery_route_driver.gd").new()
	rd.campus = campus
	rd.pallets = [stack]
	root.add_child(rd)
	await process_frame
	var full_h: Dictionary = _h(van).duplicate()
	var full_body: float = van.get("_body").position.y
	print("  loaded (4 kegs, balanced): " + _summary(full_h))

	print("— loading the car —")
	_check(float(full_h["load_ratio"]) > 0.1, "the kegs count as load (%.2f)" % float(full_h["load_ratio"]))
	_check(float(full_h["zero_to_sixty"]) > float(empty_h["zero_to_sixty"]) + 0.2, "loaded = slower 0-60 (%.2f → %.2f s)" % [empty_h["zero_to_sixty"], full_h["zero_to_sixty"]])
	_check(absf(float(full_h["imbalance_lb"])) < 1.0 and absf(float(full_h["steer_pull"])) < 0.01, "balanced side to side → no pull")
	_check(full_body < empty_body - 0.01, "the body sits down on its springs (%.3f → %.3f m)" % [empty_body, full_body])

	print("— deliver The Tap List's kegs (the RIGHT side comes off) —")
	van.position = Vector3(10, 0, 20)
	await process_frame
	await process_frame
	_check(dr.stops[0]["status"] == "delivered" and stack.unit_count() == 2, "delivered; the left-hand kegs stay on")
	if rd._choice != null:
		rd._close_choice()
	var after_h: Dictionary = _h(van).duplicate()
	var after_body: float = van.get("_body").position.y
	print("  after drop-off: " + _summary(after_h))
	var fresh: Dictionary = van.vehicle.final_handling()
	_check(absf(float(after_h["imbalance_lb"]) - float(fresh["imbalance_lb"])) < 0.01 and absf(float(after_h["top_speed"]) - float(fresh["top_speed"])) < 0.001,
		"the car is driving on the RE-CALCULATED handling (matches the load now on it)")
	_check(float(after_h["imbalance_lb"]) < -250.0, "now heavy on the LEFT (%+.0f lb)" % float(after_h["imbalance_lb"]))
	_check(float(after_h["steer_pull"]) < -0.05, "the steering pulls left (%+.2f)" % float(after_h["steer_pull"]))
	_check(float(after_h["side_pull"]) < 0.0, "the car drifts toward the heavy side (side_pull %+.2f)" % float(after_h["side_pull"]))
	_check(absf(float(after_h["load_asym"])) > 0.05, "turns faster toward the heavy side, slower away (load_asym %+.2f)" % float(after_h["load_asym"]))
	_check(float(after_h["load_ratio"]) < float(full_h["load_ratio"]), "lighter (%.2f → %.2f)" % [full_h["load_ratio"], after_h["load_ratio"]])
	_check(float(after_h["zero_to_sixty"]) < float(full_h["zero_to_sixty"]), "quicker 0-60 (%.2f → %.2f s)" % [full_h["zero_to_sixty"], after_h["zero_to_sixty"]])
	_check(float(after_h["brake_decel"]) >= float(full_h["brake_decel"]), "stops at least as hard (%.1f → %.1f)" % [full_h["brake_decel"], after_h["brake_decel"]])
	_check(after_body > full_body + 0.001, "the springs come back up a little (%.3f → %.3f m)" % [full_body, after_body])

	print("— re-pack: slide the two kegs to the middle —")
	l1.pos = Vector2(12, 20)
	l2.pos = Vector2(36, 20)
	rd._apply_cargo()                      # what the packer's Done does
	var rep_h: Dictionary = _h(van).duplicate()
	print("  re-packed:      " + _summary(rep_h))
	_check(absf(float(rep_h["imbalance_lb"])) < 1.0 and absf(float(rep_h["steer_pull"])) < 0.01, "balanced again → the pull is gone")

	print("— deliver Campus Pub's kegs (empty car) —")
	van.position = Vector3(200, 0, 20)
	await process_frame
	await process_frame
	if rd._choice != null:
		rd._close_choice()
	var end_h: Dictionary = _h(van)
	print("  empty again:    " + _summary(end_h))
	_check(stack.unit_count() == 0 and float(end_h["load_ratio"]) < 0.01, "pallet empty → no load")
	_check(absf(float(end_h["zero_to_sixty"]) - float(empty_h["zero_to_sixty"])) < 0.01, "drives like the empty car again")
	_check(absf(van.get("_body").position.y - empty_body) < 0.001, "and rides at its empty height")

	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
