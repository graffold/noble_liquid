# route_order_test.gd — headless: the parking-lot route planner (RouteOrderOverlay) renumbers
# today's tickets in the order the player picked, and costs no game time.
# Run: godot --headless --path <project> --script scripts/tests/route_order_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var tm = root.get_node("TimeManager")
	tm.year = 1; tm.month = 1; tm.day = 3; tm.hour = 9
	tm.minute_of_day = 540.0
	tm._day_timer = (9.0 / 24.0) * tm.REAL_SECONDS_PER_DAY
	var dr = root.get_node("DeliveryRoutes")
	dr.stops.clear()
	dr.truck.clear()
	dr.post_test_manifest()
	var open: Array = dr.open_book_stops()
	_check(open.size() >= 2, "test run has several open tickets (%d)" % open.size())
	var nos_before: Array = open.map(func(s): return int(s["invoice_no"]))
	var want: Array = open.duplicate()
	want.reverse()
	var names: Array = want.map(func(s): return str(s["name"]))
	var minute: float = tm.minute_of_day

	var ro = load("res://scripts/ui/route_order_overlay.gd").new()   # load at run time (autoloads)
	root.add_child(ro)
	ro.open(open)
	await process_frame
	var picked: Array = []
	ro.finished.connect(func(order: Array): picked.append_array(order))   # lambdas can't reassign a captured local
	for i in range(open.size() - 1, -1, -1):      # press the shops back to front
		ro._toggle(i)
	_check(not ro._done_btn.disabled, "Set route is enabled once every shop is numbered")
	ro._toggle(0)
	_check(ro._done_btn.disabled, "un-numbering a shop disables it again")
	ro._toggle(0)
	ro._finish()
	_check(picked.size() == open.size(), "the overlay hands back every stop")
	dr.set_route_order(picked)

	var after: Array = dr.todays_book_stops().filter(func(s): return s["status"] == "loaded")
	_check(after.map(func(s): return str(s["name"])) == names, "tickets now run in the picked order")
	var nos_after: Array = after.map(func(s): return int(s["invoice_no"]))
	nos_before.sort()
	_check(nos_after == nos_before, "same red numbers, reshuffled (%s)" % str(nos_after))
	_check(is_equal_approx(tm.minute_of_day, minute), "planning took no game time")
	var all_mapped := true
	for s in open:
		if not DeliveryRoutes.HEIGHTS_MAP_POS.has(str(s["name"])):
			all_mapped = false
	_check(all_mapped, "every drivable shop has a map pin")
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
