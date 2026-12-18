# delivery_pallet_test.gd — headless test for drive-mode drop-offs from a REAL pallet:
# the shop's beer comes off the car (digging out what's buried costs time), you're paid
# for what came off, the invoice turns pink, and a stop whose beer isn't on board stays open.
# Run: godot --headless --path <project> --script scripts/tests/delivery_pallet_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

const FAKE_DISTRICT := """extends Node3D
func poi_curb(name: String, out_m: float = 6.0) -> Vector3:
	return {"The Tap List": Vector3(10, 0, 20), "Campus Pub": Vector3(200, 0, 20), "The Foundry": Vector3(400, 0, 20)}.get(name, Vector3.INF)
"""
const FAKE_CAMPUS := """extends Node
var _van = null
var mill = null
var main_st = null
"""
const FAKE_VAN := """extends Node3D
var velocity: Vector3 = Vector3.ZERO
var vehicle = null
var refreshed := 0
func refresh() -> void:
	refreshed += 1
"""

func _script(src: String) -> GDScript:
	var s := GDScript.new()
	s.source_code = src
	s.reload()
	return s

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var tm = root.get_node("TimeManager")
	tm.year = 1; tm.month = 1; tm.day = 2; tm.hour = 10
	tm.minute_of_day = 600.0
	tm._day_timer = (10.0 / 24.0) * tm.REAL_SECONDS_PER_DAY
	var dr = root.get_node("DeliveryRoutes")
	dr.stops.clear()
	dr.truck = { "Haze Craze": { "cases": 2, "can_cases": 2, "bottle_cases": 0, "bbl": 1.0,
		"keg_money_per_bbl": 380.0, "quality": 80.0, "style": "New England IPA" },
		"Bluff Pils": { "cases": 1, "can_cases": 1, "bottle_cases": 0, "bbl": 0.0,
		"keg_money_per_bbl": 380.0, "quality": 75.0, "style": "Pilsner" } }
	for o in [["The Tap List", "craft_bar", 0, 1.0, "Haze Craze"], ["Campus Pub", "pub", 2, 0.0, "Haze Craze"],
			["The Foundry", "dive_bar", 1, 0.0, "Bluff Pils"]]:
		var s := { "venue_id": "the_heights:" + str(o[0]).to_lower().replace(" ", "_"), "name": o[0],
			"borough": "the_heights", "type": o[1], "day": 1, "beer": o[4], "cases": o[2], "bbl": o[3],
			"status": "loaded", "late": false }
		dr.stops.append(s)
		dr.ensure_invoice(s, int(o[2]))

	print("— the order as pieces to pack —")
	var district = _script(FAKE_DISTRICT).new()
	var campus = _script(FAKE_CAMPUS).new()
	campus.mill = district
	var van := Node3D.new()
	van.set_script(_script(FAKE_VAN))
	van.vehicle = load("res://scripts/logistics/delivery_vehicle.gd").new("Velvet Bubble")
	campus._van = van
	root.add_child(district)
	root.add_child(van)
	root.add_child(campus)

	# The pallet: 2 half kegs on the deck (the Tap List's), and Campus Pub's 2 can cases
	# stacked ON TOP of keg #1. The Foundry's Bluff Pils is loose in the cab, not on the pallet.
	var stack := PalletStack.new()
	var k1 = stack.add_dropped("keg_half_full", Vector2(12, 12), "up", false, "Haze Craze")
	stack.add_dropped("keg_half_full", Vector2(36, 28), "up", false, "Haze Craze")
	stack.add_dropped("can_case_full", Vector2(12, 12), "up", false, "Haze Craze")
	stack.add_dropped("can_case_full", Vector2(12, 12), "up", false, "Haze Craze")
	_check(stack.all_valid() and stack.unit_count() == 4, "test pallet packs (2 kegs, 2 cases stacked on keg #1)")

	var rd = load("res://scripts/logistics/delivery_route_driver.gd").new()
	rd.campus = campus
	rd.pallets = [stack]
	rd.loose = { "Bluff Pils": { "can_case_full": 1 } }
	root.add_child(rd)
	await process_frame
	var pieces: Dictionary = rd._truck_pieces()
	_check(int(pieces.get("Haze Craze", {}).get("keg_half_full", 0)) == 2 and int(pieces["Haze Craze"].get("can_case_full", 0)) == 2
		and int(pieces.get("Bluff Pils", {}).get("can_case_full", 0)) == 1,
		"today's pieces = what the invoices need, capped by the truck (%s)" % str(pieces))

	print("— The Tap List: 2 kegs, one buried under Campus Pub's cases —")
	var lb_before: float = van.vehicle.total_load_lb()
	var min_before: float = tm.minute_of_day
	van.position = Vector3(10, 0, 20)
	await process_frame
	await process_frame
	var tap: Dictionary = dr.stops[0]
	_check(tap["status"] == "delivered", "stopping on the pad delivers")
	_check(stack.unit_count() == 2 and not k1 in stack.items, "both kegs came off; the 2 cases stay (%d left)" % stack.unit_count())
	_check(stack.all_valid(), "the cases settled onto the deck where the keg was")
	_check(van.vehicle.total_load_lb() < lb_before, "the car is lighter (%.0f → %.0f lb)" % [lb_before, van.vehicle.total_load_lb()])
	_check(absf(float(tap.get("paid", 0.0)) - dr.invoice_total(tap)) < 0.01, "paid the invoice total ($%.0f)" % float(tap.get("paid", 0.0)))
	var dug: float = tm.minute_of_day - min_before
	_check(absf(dug - rd.DIG_MINUTES * 2) < 0.6, "digging keg #1 out from under 2 cases cost time (+%.1f min)" % dug)
	var page: Dictionary = {}
	for p in rd._book.pages:
		if p["name"] == "The Tap List":
			page = p
	_check(bool(page.get("delivered", false)), "its ticket is now the pink, stamped copy")
	_check(rd._choice != null and paused, "beer is left → re-pack or keep driving? (game paused)")
	rd._close_choice()
	_check(not paused, "Keep driving closes it")

	print("— Campus Pub: its cases are on top now —")
	min_before = tm.minute_of_day
	van.position = Vector3(200, 0, 20)
	await process_frame
	await process_frame
	_check(dr.stops[1]["status"] == "delivered" and stack.unit_count() == 0, "cases came off, pallet empty")
	_check(tm.minute_of_day - min_before < 0.6, "nothing on top of them → no digging time")
	if rd._choice != null:
		rd._close_choice()

	print("— The Foundry: its beer is loose in the cab, not on the pallet —")
	van.position = Vector3(400, 0, 20)
	await process_frame
	await process_frame
	_check(dr.stops[2]["status"] == "loaded", "nothing comes off a pallet that doesn't have it — the stop stays open")
	_check(str(rd._flash).find("loose in the cab") >= 0, "and the driver is told it's loose in the cab (%s)" % rd._flash)

	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
