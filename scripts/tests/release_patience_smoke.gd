# release_patience_smoke.gd — bottle release step 3: people run out of patience, and
# the serving station (real keg beer), staff tours and the brewhouse win it back.
# Run:  Godot --headless --path . -s res://scripts/tests/release_patience_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	# Waits below count frames, so every frame is a tenth of a second of play.
	Engine.max_fps = 60
	Engine.time_scale = 6.0
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[PATIENCE] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	seed(7)
	var gm = root.get_node("/root/GameManager")
	var tes = root.get_node("/root/TaproomEventsState")
	var tm = root.get_node("/root/TimeManager")
	var sr = root.get_node("/root/StaffRoster")
	root.get_node("/root/SaveSystem").active_slot = -1
	tes.bottle_release = {}
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(20)
	for c in current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
			root.get_node("/root/MenuStack").pop()
	paused = false
	_check(get_first_node_in_group("release_station") == null, "no release: no serving station out")
	tes.bottle_release = {"style": "stout", "day": tm.total_day_count()}
	tes.events_changed.emit()
	await _frames(3)
	var t = get_first_node_in_group("folding_table")
	var st = get_first_node_in_group("release_station")
	_check(t != null and st != null, "booking brings out the table and the station")
	_check(root.get_node("/root/FixtureMover")._resolve_root(st) == st, "the station can be moved")
	for g in ["pallets", "packaging_lines", "fermentor_tanks", "bright_tanks", "filters", "swing_panels"]:
		for n in get_nodes_in_group(g):
			if n is Node2D:
				n.global_position = Vector2(-5000, -5000)
	for i in 4:
		await physics_frame
	t.global_position = Vector2(600, 500)
	st.global_position = Vector2(-4000, -4000)
	await _frames(2)
	var q = t.queue
	q.rebuild()

	# ── Brewhouse: real vessels, belts beside them ──
	var rects: Array = q.brewhouse_rects()
	_check(not rects.is_empty(), "the brewhouse's vessels are found (%d)" % rects.size())
	_check(not q.past_brewhouse and tes.release_blocks_brewing() == false, "a line elsewhere leaves brewing alone")
	var dp = root.get_node("/root/DayPlan")
	tes.bottle_release["past_brewhouse"] = true
	_check(tes.blocks_brewing_today() and "brewhouse" in dp.can_start_brew(), "a line past the brewhouse stops brewing, and says why")
	tes.bottle_release["day"] = tm.total_day_count() + 1
	_check(not tes.release_blocks_brewing(), "only on the day")
	tes.bottle_release["day"] = tm.total_day_count()
	tes.bottle_release["past_brewhouse"] = false
	# Belts whose path really runs by it: put the brewhouse zone over the belts.
	q.start_editing()
	q.point_to(q.front_spot() + Vector2(0, 240 + 28))
	_check(q.add_corner(), "belts laid")
	q.stop_editing()
	_check(not q.past_brewhouse, "belts away from it don't count")
	var v = get_nodes_in_group("vessels").filter(func(n): return n is Node2D and n.is_visible_in_tree())[0]
	var vrect: Rect2 = root.get_node("/root/VesselMoveManager")._object_floor_rect(v)
	var was: Vector2 = v.global_position
	v.global_position += Vector2(700, 700) - vrect.get_center()
	q.rebuild()
	_check(q.past_brewhouse and tes.release_blocks_brewing(), "belts beside a kettle count")
	v.global_position = was
	q.rebuild()
	_check(not q.past_brewhouse and not tes.release_blocks_brewing(), "and stop counting when it's gone")

	# ── The station needs a keg ──
	st.global_position = q.point_at(100.0) + Vector2(70, 0)
	_check(q.station_on_line() and st.find_keg() == null and q.perks().size() == 1, "on the line, but no keg yet")
	_check(st.has_line() and st.drink_chance() == st.DRINK_CHANCE, "belts right up to it: people like to stop for a pint")
	var beside: Vector2 = st.global_position
	st.global_position += Vector2(60, 0)
	_check(not st.has_line() and st.drink_chance() < st.DRINK_CHANCE * 0.5, "belts further off: most walk by")
	st.global_position = beside
	var keg = load("res://scenes/beer_keg.tscn").instantiate() if ResourceLoader.exists("res://scenes/beer_keg.tscn") else null
	if keg == null:
		for k in get_nodes_in_group("beer_kegs"):
			keg = k
			break
	else:
		current_scene.get_node("World/Brewery").add_child(keg)
	_check(keg != null, "got a keg to test with")
	if keg.pints_in_keg <= 0.0:
		keg.is_clean = true
		keg.state = 0
		keg.fill_with_beer({"recipe_name": "Line Lager"}, 200.0, "", 70.0, 70.0, true)
	keg.global_position = st.global_position + Vector2(50, 0)
	_check(st.find_keg() == keg, "the keg beside it is found")

	# ── Tours: an employee ──
	_check(not t.next_guide() or sr.employees.size() > 0, "no staff, no tours")
	var e = load("res://scripts/employees/employee.gd").new()
	e.employee_name = "Sam"
	sr.hire(e)
	_check(not t.next_guide() and t.guide() == null, "with one person hired, the taproom needs them")
	var r = load("res://scripts/employees/employee.gd").new()
	r.employee_name = "Robin"
	r.role = r.Role.BARTENDER
	sr.hire(r)
	while t.guide() != e and t.next_guide():
		pass
	_check(t.guide() == e, "with two, one can give tours")
	_check(t.next_helper("server") and t.helper("server") == e and t.guide() == null, "or pour in the line: one job each")
	t.next_guide()
	_check(t.guide() == e and t.helper("server") == null, "and back to tours")

	# ── Run it, nobody serving ──
	var p = load("res://scripts/logistics/pallet.gd").new()
	p.name = "PatiencePallet"
	p.position = Vector2(600, 390)
	current_scene.get_node("World/Brewery").add_child(p)
	p.load_cargo("bottle_cases_full", 40)
	p.set_meta("packaged_beer_data", {"recipe_name": "Test Stout", "target_style": "stout", "total_score": 60.0})
	gm.current_state = gm.GameState.PLAYING
	for i in 4:
		await physics_frame
	gm.enter_taproom()
	await _frames(5)
	var rd = get_first_node_in_group("release_day")
	if rd != null:
		rd.finished.disconnect(current_scene._show_release_recap)     # no recap card in the way
	_check(rd.selling, "sales open with the taproom")
	rd.pace = 1000.0
	tes.bottle_release["loose"] = 0      # and nobody restocks the table
	var pints: float = keg.pints_in_keg + st.tray
	_check(st.tray == st.TRAY_MAX, "a tray of pints is ready")
	var guides: Array = rd.get_children().filter(func(n): return n.get("guide_name") != null)
	_check(guides.size() == 1 and guides[0].guide_name == "Sam", "Sam starts the tour")
	var perks := {}
	var drinkers := 0
	var seen := {}
	var flipper_drank := false
	var i := 0
	var ran_out := false
	while i < 1000 and rd.selling:
		await process_frame
		i += 1
		if st.tray == 0:
			ran_out = true
			if i > 400:
				st.interact_from_manager()
		for g in rd.line:
			seen[g.get_instance_id()] = g.drinks
			flipper_drank = flipper_drank or (g.customer_type == 5 and g.drinks > 0 and st.TEMPTED.get(5) == null)
			for k in g.perks:
				perks[k] = true
	for d in seen.values():
		drinkers += d
	var state: Dictionary = tes.bottle_release
	_check(perks.has("station") and perks.has("tour"), "the line enjoyed both (%s)" % [perks.keys()])
	_check(drinkers > 0 and is_equal_approx(pints - keg.pints_in_keg - st.tray, float(drinkers)), "%d drinks came out of the real keg (%.0f → %.0f)" % [drinkers, pints, keg.pints_in_keg])
	_check(ran_out and drinkers > st.TRAY_MAX, "the tray runs out, and E pours another")
	var natural := int(state.get("gave_up", 0))
	_check(natural > 0, "nobody serving: people start giving up on their own (%d)" % natural)
	rd._arrivals.clear()             # nobody else is coming; wind the clock on
	for k in 80:
		rd._tick_patience(5.0)
	_check(int(state.get("gave_up", 0)) > 0 and rd.line.is_empty(), "with nobody serving, everyone gives up in the end (%d)" % int(state.get("gave_up", 0)))
	_check(not rd.line.any(func(g): return not is_instance_valid(g)), "no ghosts left in line")

	# ── Patience arithmetic on one guest ──
	rd._spawn_guest()
	var g = rd.line[0]
	var full: float = g.full_patience
	g.patience = full
	g.boost("station", rd.STATION_BOOST)
	g.boost("station", rd.STATION_BOOST)
	g.boost("tour", rd.TOUR_BOOST)
	_check(is_equal_approx(g.patience, full * 1.6), "each perk counts once: +35% and +25%")
	g.wait(10.0, rd.OUTSIDE_RATE)
	_check(is_equal_approx(g.patience, full * 1.6 - 14.0), "waiting outside wears 40% faster")
	# ── Drinks sell bottles, never past the limit ──
	g.extra = 50
	g.patience = 10000.0
	t.set_price(1)
	i = 0
	while g.wants < 0 and i < 400:   # let them walk up
		await process_frame
		i += 1
	_check(g.wants == t.limit(), "tempted into more, but the limit holds (%d)" % g.wants)
	var pl = get_first_node_in_group("player")
	pl.global_position = t.global_position + t.front_vec() * 45.0
	_check(rd.can_serve() and not t.claims_interact(), "from the customers' side E is the menu")
	pl.global_position = t.global_position - t.front_vec() * 45.0
	_check(t.claims_interact(), "from behind the table you restock")
	# ── Staff on the station keep it poured ──
	t.next_helper("server")
	rd._staff_the_line()
	st.tray = 0
	await _frames(60)
	_check(st.tray == st.TRAY_MAX and rd._helpers["server"].emp == e, "Sam keeps the station poured")
	t.next_guide()
	rd._staff_the_line()
	rd.close_sales("")
	await _frames(3)
	_check(rd.get_children().filter(func(n): return n.get("guide_name") != null).is_empty(), "tour ends with the release")
	print("[PATIENCE] ", "PASS" if fail == 0 else "%d FAILED" % fail)
	quit(1 if fail else 0)
