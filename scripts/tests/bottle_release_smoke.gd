# bottle_release_smoke.gd — release day at the folding table, in the real brewery:
# table appears with a booking, links the pallet BEHIND it, sells real cases, only
# moves to the next pallet when this one is empty, sells out, and survives a save.
# Run:  Godot --headless --path . -s res://scripts/tests/bottle_release_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	# Waits below count frames, so every frame is a tenth of a second of play.
	Engine.max_fps = 60
	Engine.time_scale = 6.0
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[RELEASE] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _pallet(nm: String, at: Vector2, cases: int, cargo := "bottle_cases_full", beer := "Test Stout"):
	var p = load("res://scripts/logistics/pallet.gd").new()
	p.name = nm
	p.position = at
	current_scene.get_node("World/Brewery").add_child(p)
	p.load_cargo(cargo, cases)
	p.set_meta("packaged_beer_data", {"recipe_name": beer, "target_style": "stout", "total_score": 60.0, "cases_count": cases})
	return p

## Pallets are physics-synced bodies: a new position only reads back after a physics step.
func _settle() -> void:
	for i in 4:
		await physics_frame

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _units(rd) -> int:
	return rd.stock_units()

func _run() -> void:
	var gm = root.get_node("/root/GameManager")
	var tes = root.get_node("/root/TaproomEventsState")
	var tm = root.get_node("/root/TimeManager")
	var em = root.get_node("/root/EconomyManager")
	root.get_node("/root/SaveSystem").active_slot = -1
	tes.bottle_release = {}
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(20)
	# A fresh game asks for the brewery's name (which pauses everything).
	for c in current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
			root.get_node("/root/MenuStack").pop()
	paused = false
	_check(get_first_node_in_group("folding_table") == null, "no release booked → no table")
	tes.bottle_release = {"style": "stout", "day": tm.total_day_count()}
	tes.events_changed.emit()
	await _frames(3)
	var t = get_first_node_in_group("folding_table")
	_check(t != null, "booking a release brings the folding table out")
	var fm = root.get_node("/root/FixtureMover")
	_check(fm._resolve_root(t) == t, "FixtureMover knows the table")

	# Clear any starting pallets away from the test spot.
	for p in get_nodes_in_group("pallets"):
		p.global_position = Vector2(-5000, -5000)
	t.global_position = Vector2(900, 700)
	_check(t.find_pallet() == null, "no pallet yet")
	var front = _pallet("RelFront", Vector2(900, 800), 5)
	await _settle()
	_check(t.find_pallet() == null, "a pallet on the customer side doesn't count")
	front.queue_free()   # any spare pallet of this beer keeps the release going
	var a = _pallet("RelA", Vector2(900, 590), 2)
	await _settle()
	_check(t.find_pallet() == a, "the pallet behind the table is the one on sale")
	t.set_facing("east")
	_check(t.find_pallet() == null or t.front_vec().x == 1.0, "table turns")
	t.set_facing("south")

	# Prices: dear beer puts people off, flippers take the limit.
	seed(4)
	var RD = load("res://scripts/taproom/release_day.gd")
	var CB = load("res://scripts/taproom/customer_base.gd")
	_check(RD.units_wanted(CB.CustomerType.FLIPPER, 7.0, 7.0, 6) == 6, "flipper buys the limit")
	var walked := 0
	for i in 200:
		if RD.units_wanted(CB.CustomerType.CASUAL_DRINKER, 14.0, 7.0, 4) == 0:
			walked += 1
	_check(walked > 150, "double price: most casuals walk (%d/200)" % walked)
	_check(RD.style_matches("stout", {"target_style": "Stout"}) and not RD.style_matches("stout", {"target_style": "pilsner"}), "promised style check")

	# Open the taproom → release day starts.
	gm.current_state = gm.GameState.PLAYING
	gm.enter_taproom()
	await _frames(3)
	var rd = get_first_node_in_group("release_day")
	if rd != null:
		rd.finished.disconnect(current_scene._show_release_recap)     # no recap card in the way
	_check(rd != null and rd.table == t, "taproom open on release day → ReleaseDay running")
	if rd == null:
		quit(1)
		return
	t.open_menu()
	_check(t._menu != null, "table menu opens")
	t.set_price(8)
	t.set_limit(3)
	t.close_menu()
	_check(t._menu == null and not paused, "menu closes and unpauses")
	var b = _pallet("RelB", Vector2(990, 590), 1)     # next pallet, same beer
	await _settle()
	_check(rd.selling, "opening the taproom opened sales too")
	rd.pace = 1000.0                                  # nobody buys until we say so
	_check(rd.on_table() == 12 and a.cargo_qty == 1, "with the first case already on the table")
	_check(rd.pallet == a, "sells from the nearest pallet")
	_check(_units(rd) == 24, "2 cases of 12 = 24 bottles (%d)" % _units(rd))
	_check(t.move_block_reason() != "", "table can't move mid-sale")

	# The real E key, standing between the pallet and the table with someone waiting:
	# it must put a case out, not pick one up off the pallet.
	var money0: float = em.money
	var pl = get_first_node_in_group("player")
	pl.global_position = Vector2(900, 657)
	for i in 400:
		await process_frame
		if rd.can_serve():
			break
	var ev := InputEventAction.new()
	ev.action = "interact"
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(3)
	_check(a.cargo_qty == 1 and pl.carried_case.is_empty(), "E does nothing while the table's well stocked")
	tes.bottle_release["loose"] = 6
	ev.pressed = false
	Input.parse_input_event(ev)
	await _frames(2)
	ev = ev.duplicate()
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(3)
	_check(a.cargo_qty == 0 and rd.on_table() == 18 and pl.carried_case.is_empty(), "E at a half-empty table puts out a case (%d on it)" % rd.on_table())
	tes.bottle_release["loose"] = 0
	var n0: int = rd.line.size()
	rd.pace = 0.5
	rd._serving = 0.5
	await _frames(60)
	_check(int(tes.bottle_release.get("sold", 0)) == 0 and rd.line.size() >= n0, "an empty table holds everybody up")
	tes.bottle_release["loose"] = 24
	var served := 0
	var b_touched_early := false
	var over_limit := false
	var max_line := 0
	for i in 40000:
		await process_frame
		if not is_instance_valid(rd):
			_check(false, "taproom closed before the release finished")
			quit(1)
			return
		if not rd.selling:
			break
		if i % 200 == 0:
			print("[RELEASE]   t=%.0f line %d, %d still to come, %d sold, stock %d %s" % [rd._t, rd.line.size(), rd._arrivals.size(), served, rd.stock_units(), "" if rd.line.is_empty() else [rd.line[0].step, rd.line[0].wants, rd.line[0].global_position, rd.line[0]._path]])
		max_line = maxi(max_line, rd.line.size())
		if rd._arrivals.is_empty():       # some always find $8 too dear, so keep people coming until it's sold out
			rd._arrivals.append(rd._t)
		var now := int(tes.bottle_release.get("sold", 0))
		over_limit = over_limit or now - served > 3
		served = now
		if rd.on_table() < 3 and rd.case_behind():
			b_touched_early = b_touched_early or a.cargo_qty > 0
			rd.put_out_case()
	served = int(tes.bottle_release.get("sold", 0))
	print("[RELEASE] served %d, longest line %d, state %s" % [served, max_line, tes.bottle_release])
	_check(not rd.selling and served == 36, "sold out all 36 bottles across both pallets (%d)" % served)
	_check(not b_touched_early, "second pallet only opened once the first sold out")
	_check(not over_limit, "nobody got past the limit")
	_check(a.cargo_qty == 0 and b.cargo_qty == 0 and not a.has_meta("packaged_beer_data"), "pallets really emptied")
	_check(is_equal_approx(float(tes.bottle_release["revenue"]), 36.0 * 8.0), "revenue = 36 × $8")
	_check(em.money - money0 >= 36.0 * 8.0 - 0.01, "money landed")
	_check(rd.open_block_reason() != "", "can't run it twice")

	# Save round-trip (JSON turns ints into floats).
	var saved = JSON.parse_string(JSON.stringify(tes.get_save_data()))
	tes.load_save_data(saved)
	_check(t.price() == 8 and t.limit() == 3 and int(tes.bottle_release["sold"]) == 36, "price / limit / sold survive a save")

	gm.leave_taproom()
	await _frames(5)
	_check(get_first_node_in_group("release_day") == null and get_nodes_in_group("release_guests").is_empty(), "closing the taproom clears the release")

	# Cans in 4-packs; closing time with a line sends everyone home.
	tes.bottle_release = {"style": "stout", "day": tm.total_day_count(), "pack": 4}
	_pallet("RelC", Vector2(900, 590), 10, "can_cases_full")
	gm.enter_taproom()
	await _frames(3)
	await _settle()
	rd = get_first_node_in_group("release_day")
	if rd != null:
		rd.finished.disconnect(current_scene._show_release_recap)     # no recap card in the way
	_check(rd.selling and _units(rd) == 60, "10 flats of 24 cans = 60 four-packs (%d)" % _units(rd))
	await _frames(200)
	rd.close_sales()
	_check(rd.line.is_empty() and int(tes.bottle_release.get("missed", 0)) > 0, "ending early: %d went home empty-handed" % int(tes.bottle_release.get("missed", 0)))
	gm.leave_taproom()
	tes.bottle_release = {}
	tes.events_changed.emit()
	await _frames(3)
	_check(get_first_node_in_group("folding_table") == null, "table folds away afterwards")

	print("[RELEASE] %s" % ("PASS" if fail == 0 else "FAIL — %d problem(s)" % fail))
	quit(1 if fail else 0)
