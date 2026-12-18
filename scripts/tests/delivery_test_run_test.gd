# delivery_test_run_test.gd — headless: the Accounts-tab "Test: delivery run today" button
# (DeliveryRoutes.post_test_manifest) works on a non-delivery day with no accounts and no stock.
# Run: godot --headless --path <project> --script scripts/tests/delivery_test_run_test.gd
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
	tm.year = 1; tm.month = 1; tm.day = 3; tm.hour = 9      # day 3 = Wednesday: normally no deliveries
	tm.minute_of_day = 540.0
	tm._day_timer = (9.0 / 24.0) * tm.REAL_SECONDS_PER_DAY
	var dr = root.get_node("DeliveryRoutes")
	var va = root.get_node("VenueAccounts")
	# this checks the account-run test button on its own: keep the Heights 2.0 daily
	# route (its own standing stops, driven on its own map) out of it
	dr.nh_enabled = false
	dr.stops.clear()
	dr.truck.clear()
	_check(dr.open_stops_today().is_empty() and va.active_count() == 0, "Wednesday, no accounts, nothing to deliver")
	var txt: String = dr.post_test_manifest()
	print("  → " + txt)
	var today: Array = dr.todays_stops()
	var drivable: Array = dr.drivable_stops("the_heights")
	_check(va.active_count() >= 1, "test accounts opened (%d)" % va.active_count())
	_check(not today.is_empty() and today.all(func(s): return s["status"] == "loaded"), "today has stops and they're all on the truck (%d)" % today.size())
	_check(drivable.size() == today.size(), "every stop is drivable in The Heights (%d)" % drivable.size())
	var ok_inv := true
	for s in today:
		if not s.has("invoice_no") or (s.get("invoice_lines", []) as Array).is_empty():
			ok_inv = false
		for l in s.get("invoice_lines", []):
			if not l.has("cargo"):
				ok_inv = false
	_check(ok_inv, "each stop has an invoice page with packaged lines")
	var short := false
	for s in today:
		var t: Dictionary = dr.truck.get(s["beer"], {})
		if int(t.get("cases", 0)) <= 0 and float(t.get("bbl", 0.0)) <= 0.0:
			short = true
	_check(not short, "the truck has beer for them (%s)" % dr.truck_summary())
	var r: Dictionary = dr.deliver_stop(dr.stops.find(today[0]))
	_check(bool(r.get("ok", false)), "a stop can be delivered (%s)" % r.get("text", ""))
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
