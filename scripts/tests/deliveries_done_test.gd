# deliveries_done_test.gd — the "Deliveries done!" card: it waits for the last stop, adds up
# the day's money, shows the shops closest to signing on, and lets you drive on or head back.
# Run: godot --headless --path <project> --script scripts/tests/deliveries_done_test.gd
extends SceneTree

const FAKE_HEIGHTS := """extends Node
var _van = null
var data = { "stops": [{ "name": "Campus Pub", "pos": [0, 0], "out": [0, 1] }, { "name": "Main St Market", "pos": [200, 0], "out": [0, 1] }] }
var went_back := 0
func _ground_y(_x, _z): return 0.0
func _exit_to_outside(): went_back += 1
"""
const FAKE_VAN := """extends Node3D
var velocity := Vector3.ZERO
var vehicle = null
"""
var _fails := 0
var _dr = null
var _heights: Node = null
var _van: Node3D = null

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _script(src: String) -> GDScript:
	var s := GDScript.new()
	s.source_code = src
	s.reload()
	return s

func _initialize() -> void:
	_run.call_deferred()

## Two loaded stops today, `before` Heights drop-offs already behind you.
func _start_route(before: int) -> Node:
	if _heights != null:
		_heights.queue_free()
		await process_frame
	_dr.stops.clear()
	_dr.nh_unlocked.clear()
	_dr.nh_accounts = { "Campus Pub": { "relationship": 70.0, "delivered": before, "missed": 0, "paid": 0.0 } }
	_dr.nh_last_built = root.get_node("TimeManager").total_day_count()
	_dr.truck = { "Pale Never Fails": { "cases": 3, "can_cases": 3, "bottle_cases": 0, "bbl": 0.5, "keg_money_per_bbl": 380.0, "quality": 0.0, "style": "" } }
	for nm in ["Campus Pub", "Main St Market"]:
		var a: Dictionary = _dr.NH_ACCOUNTS[nm]
		_dr.stops.append({ "venue_id": "nh:" + nm, "name": nm, "borough": "the_heights", "type": a["type"], "day": _dr._today(),
			"beer": a["beer"], "cases": a["cases"], "bbl": a["bbl"], "pkg": a["pkg"], "status": "loaded", "late": false, "map": "nh" })
	_heights = _script(FAKE_HEIGHTS).new()
	_van = _script(FAKE_VAN).new()
	_van.position = Vector3(100, 0, 0)
	_heights._van = _van
	_heights.add_child(_van)
	root.add_child(_heights)
	var rd = load("res://scripts/logistics/nh_route_driver.gd").new()
	rd.nh = _heights
	_heights.add_child(rd)
	await process_frame
	return rd

func _drive_to(x: float) -> void:
	_van.position = Vector3(x, 0, 7)
	await process_frame
	await process_frame

func _text(card: Node) -> String:
	return "\n".join(card.find_children("*", "Label", true, false).map(func(l): return l.text))

func _press(card: Node, text: String) -> void:
	for b in card.find_children("*", "Button", true, false):
		if b.text == text:
			b.pressed.emit()
	await process_frame
	await process_frame

func _run() -> void:
	await process_frame
	_dr = root.get_node("DeliveryRoutes")
	var em = root.get_node("EconomyManager")
	var ms = root.get_node("MenuStack")

	print("— the last drop-off —")
	var rd = await _start_route(1)
	var money0: float = em.money
	await _drive_to(0.0)
	_check(_dr.stops[0]["status"] == "delivered" and rd.get_node_or_null("DeliveriesDoneCard") == null, "one stop left: no card yet")
	await _drive_to(200.0)
	var card = rd.get_node_or_null("DeliveriesDoneCard")
	_check(card != null and paused and ms.is_open(), "last stop dropped: the card is up and the game waits")
	if card == null:
		quit(1)
		return
	var made: float = em.money - money0
	var words := _text(card)
	_check(made > 0.0 and words.contains("$%.0f" % made), "it shows what the day paid ($%.0f)" % made)
	_check(words.contains("Campus Pub") and words.contains("Main St Market"), "and each stop")
	_check(words.contains("Pit Stop BBQ") and words.contains("1 more delivery"), "Pit Stop BBQ needs 1 more delivery (3 of 4)")
	_check(words.contains("closer today"), "today's drops brought it closer")
	var info: Dictionary = load("res://scripts/ui/deliveries_done_card.gd").summary(_dr, true)
	_check(info["shops"].size() == 3 and info["shops"][0]["done"] >= info["shops"][1]["done"] and info["shops"][1]["done"] >= info["shops"][2]["done"], "the closest shops come first")

	print("— keep driving —")
	await _press(card, "Keep driving")
	_check(not is_instance_valid(card) and not paused and not ms.is_open() and _heights.went_back == 0, "Keep driving closes it and the game goes on")
	await _drive_to(0.0)
	await _drive_to(200.0)
	_check(rd.get_node_or_null("DeliveriesDoneCard") == null, "it doesn't come back")

	print("— a shop signs on, then home —")
	rd = await _start_route(2)
	_dr.stops.append({ "venue_id": "nh:Mama Rosa's", "name": "Mama Rosa's", "borough": "the_heights", "type": "restaurant", "day": _dr._today(),
		"beer": "Saison Tonight", "cases": 2, "bbl": 0.0, "pkg": "bottle", "status": "pending", "late": false, "map": "nh" })
	await _drive_to(0.0)
	await _drive_to(200.0)
	card = rd.get_node_or_null("DeliveriesDoneCard")
	words = _text(card)
	_check(words.contains("New today: Pit Stop BBQ"), "4th delivery: Pit Stop BBQ is new today")
	_check(words.contains("1 more of today's stops never got loaded"), "a stop left at the brewery is mentioned")
	await _press(card, "Back to the brewery")
	_check(_heights.went_back == 1 and not paused and not ms.is_open(), "Back to the brewery takes you there")

	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
