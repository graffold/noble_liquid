# tools/_nh_route_probe.gd — Heights 2.0 daily route: post today's stops, put them on the truck,
# load heights2.tscn, park the van in the first beacon, check it's delivered + paid.
#   godot --headless --path . -s res://tools/_nh_route_probe.gd
extends SceneTree

const DRS := preload("res://scripts/sales/delivery_routes.gd")
var _fails := 0
func _ok(c: bool, m: String) -> void:
	print(("  ok   " if c else "  FAIL ") + m)
	if not c: _fails += 1

func _initialize() -> void:
	_go.call_deferred()

func _go() -> void:
	await process_frame
	var dr = root.get_node("/root/DeliveryRoutes")
	var tm = root.get_node("/root/TimeManager")
	print("today = ", DRS.DAY_NAMES[dr._today()], " day#", tm.total_day_count())
	dr.ensure_nh_today()
	var todays: Array = dr.todays_stops().filter(func(s): return DRS.is_nh(s))
	var open_n: int = DRS.NH_ACCOUNTS.keys().filter(func(n): return dr.nh_is_open(n)).size()
	_ok(open_n == 6, "6 accounts open to start (%d)" % open_n)
	_ok(todays.size() == dr.nh_names_on(dr._today()).size() and todays.size() >= 1, "today's stops posted (%d)" % todays.size())
	var week := 0
	for wd in 7:
		week += dr.nh_names_on(wd).size()
	_ok(week == 8, "8 drops a week to start (%d)" % week)
	# unlocks: deliveries → Pit Stop BBQ; rep → The Millworks; brand score → The Tap List (needs 8 deliveries too)
	var heard: Array = []
	dr.nh_message.connect(func(t): heard.append(t))
	dr._nh_account("Campus Pub")["delivered"] = 3
	_ok(dr.check_nh_unlocks().is_empty(), "3 deliveries: nothing opens yet")
	dr._nh_account("Campus Pub")["delivered"] = 4
	var m1: Array = dr.check_nh_unlocks()
	_ok(m1.size() == 1 and dr.nh_is_open("Pit Stop BBQ"), "4 deliveries opens Pit Stop BBQ")
	print("   msg: ", m1[0] if m1.size() > 0 else "")
	root.get_node("/root/BreweryReputation").overall = 41.0
	dr.check_nh_unlocks()
	_ok(dr.nh_is_open("The Millworks"), "brewery rep 41 opens The Millworks")
	dr._nh_account("Campus Pub")["delivered"] = 8
	var m2: Array = dr.check_nh_unlocks()
	_ok(not dr.nh_is_open("The Tap List"), "8 deliveries but no brand score: The Tap List stays locked")
	print("   (also opened: ", m2.size(), ")")
	var bs = root.get_node("/root/BeerStats")
	for i in 10:
		bs.note_serve("Pale Never Fails", 75.0, false)
	var m3: Array = dr.check_nh_unlocks()
	_ok(dr.nh_is_open("The Tap List"), "brand score ★%.1f opens The Tap List" % float(dr.nh_brand_score()[0]))
	print("   msg: ", m3.back() if m3.size() > 0 else "")
	_ok(heard.size() == dr.nh_messages.size() and dr.nh_unread() == heard.size(), "every unlock sent a message (%d)" % heard.size())
	var pros: Array = dr.nh_prospects()
	print("   still locked: ", pros.size(), "  e.g. ", pros[0]["name"], " needs ", pros[0]["reqs"].map(func(r): return r["text"]))
	dr._nh_account("Campus Pub")["delivered"] = 0
	for k in dr.nh_accounts:
		dr.nh_accounts[k]["delivered"] = 0
	# put them on the truck by hand (no brewery stock in this probe)
	for s in todays:
		s["status"] = "loaded"
		var t: Dictionary = dr._truck_entry(str(s["beer"]))
		t["cases"] = int(t["cases"]) + int(s["cases"])
		t["can_cases"] = int(t.get("can_cases", 0)) + int(s["cases"])
		t["bbl"] = float(t["bbl"]) + float(s["bbl"])
	var em = root.get_node("/root/EconomyManager")
	var money0: float = float(em.money)
	change_scene_to_file("res://scenes/heights2.tscn")
	for i in 90:
		await process_frame
	var h2 = current_scene
	var rd = h2.get_node_or_null("NhRouteDriver")
	_ok(rd != null, "route driver in the scene")
	if rd == null:
		quit(1); return
	_ok(rd._beams.size() == todays.size(), "a beacon per stop (%d)" % rd._beams.size())
	var first: Dictionary = todays[0]
	var at: Vector3 = rd._curbs[first["name"]]
	var van = h2._van
	van.global_position = at + Vector3(2, 1.0, 0)
	van.velocity = Vector3.ZERO
	for i in 30:
		van.velocity = Vector3.ZERO
		await physics_frame
	_ok(first["status"] == "delivered", "%s delivered (%s)" % [first["name"], first["status"]])
	_ok(float(em.money) > money0, "paid: $%.0f" % (float(em.money) - money0))
	_ok(int(dr.nh_accounts[first["name"]]["delivered"]) == 1, "account remembers the drop-off")
	_ok(dr.nh_total_delivered() == 1, "1 Heights delivery counted")
	print(rd._hud.text)
	# nightly: the other two never got there → missed; tomorrow posted
	var r: Dictionary = dr.process_day()
	print("night notes: ", r.get("notes", []))
	var missed: int = dr.stops.filter(func(s): return DRS.is_nh(s) and s["status"] == "missed").size()
	_ok(missed == 0, "missed stops cleared from the list after the night (%d)" % missed)
	if todays.size() > 1:
		_ok(int(dr.nh_accounts[todays[1]["name"]]["missed"]) == 1, "%s counted a miss" % todays[1]["name"])
	var tomorrow: Array = dr.stops.filter(func(s): return DRS.is_nh(s) and int(s["day"]) == (dr._today() + 1) % 7)
	print("tomorrow: ", tomorrow.map(func(s): return s["name"]))
	print("=== nh route probe: %d fail(s)" % _fails)
	quit(_fails)
