# release_taproom_smoke.gd — on a bottle release day: people line up without being asked,
# someone else pours the pints, and the player stays on the brewery side.
# Run:  Godot --headless --path . -s res://scripts/tests/release_taproom_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	# Waits below count frames, so every frame is a tenth of a second of play.
	Engine.max_fps = 60
	Engine.time_scale = 6.0
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[RELTAP] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	seed(5)
	var gm = root.get_node("/root/GameManager")
	var tes = root.get_node("/root/TaproomEventsState")
	var sr = root.get_node("/root/StaffRoster")
	var em = root.get_node("/root/EconomyManager")
	var tv = root.get_node("/root/TaproomView")
	root.get_node("/root/SaveSystem").active_slot = -1
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(20)
	for c in current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
			root.get_node("/root/MenuStack").pop()
	paused = false
	load("res://scripts/core/test_setup.gd")._apply_release(self)
	# Start with nobody for the bar.
	var robin = sr.bartenders()[0]
	var sam = sr.employees.values().filter(func(e): return e != robin)[0]
	sr.employees.clear()
	_check(sr.bartenders().is_empty() and not root.get_node("/root/DayPlan").has_bartender(), "no bartender hired")
	await _frames(5)
	var pl = get_first_node_in_group("player")
	pl.global_position = Vector2(1600, 700)           # in the taproom when it opens
	# Nothing behind the table yet: people gather, and sales wait for a pallet.
	var stock := get_nodes_in_group("pallets").filter(func(p): return p.name.begins_with("TestRelease"))
	var spots := stock.map(func(p): return p.global_position)
	for i in stock.size():
		stock[i].global_position = Vector2(200, 1000 + i * 90)
	await _frames(5)
	gm.current_state = gm.GameState.PLAYING
	gm.enter_taproom()
	var turned := false
	var om = root.get_node("/root/OrderManager")
	var rd = get_first_node_in_group("release_day")
	for i in 250:
		await process_frame
		turned = turned or tv.angle != 0.0
	_check(not turned, "the view never turns")
	_check(pl.global_position.x < 1150.0, "the player's back on the brewery side (%s)" % pl.global_position)
	_check(rd.line.size() > 2 and not rd.selling, "no pallet yet: people line up anyway (%d)" % rd.line.size())
	_check(rd.line.all(func(g): return g.patience == g.full_patience), "and don't mind waiting yet")
	_check(not rd.can_serve(), "nothing's for sale yet")
	pl.global_position = Vector2(1300, 800)
	await _frames(5)
	_check(pl.global_position.x < 1150.0, "no way into the taproom")

	_check(get_nodes_in_group("pallet_jacks").any(func(j): return j.global_position.x < 1150.0), "the pallet jack's on their side too")

	# A temp pours: real beer, half the money.
	_check(rd.bar_staff != null and rd.bar_staff.emp.id == "release_temp", "a temp covers the bar")
	var served := [0]
	om.order_fulfilled.connect(func(_o): served[0] += 1)
	var beer0 := 0.0
	for s in get_nodes_in_group("tap_slot"):
		beer0 += s.get_remaining_oz()
	var money0: float = em.money
	var pints0: int = int(em.get("pints_sold_today")) if em.get("pints_sold_today") != null else 0
	for i in 900:
		await process_frame
		if served[0] >= 3:
			break
	var beer1 := 0.0
	for s in get_nodes_in_group("tap_slot"):
		beer1 += s.get_remaining_oz()
	_check(served[0] >= 3, "guests get their pints (%d orders)" % served[0])
	_check(beer1 < beer0 and em.money > money0, "poured from the kegs (%.0f oz), paid for ($%.0f)" % [beer0 - beer1, em.money - money0])

	# The taproom comes first: anyone hired sends the temp home, a bartender beats them to
	# it, and whoever's on the bar can't also be in the line.
	var t = get_first_node_in_group("folding_table")
	sr.employees[sam.id] = sam
	await _frames(15)
	_check(is_instance_valid(rd.bar_staff) and rd.bar_staff.emp == sam, "one person hired: they take the taproom")
	_check(not t.next_guide() and not t.next_helper("server"), "so they can't give tours or pour in the line")
	sr.employees[robin.id] = robin
	await _frames(15)
	_check(is_instance_valid(rd.bar_staff) and rd.bar_staff.emp == robin, "a hired bartender takes over")
	tes.bottle_release["guide"] = robin.id
	await _frames(15)
	_check(rd.bar_staff.emp == robin and t.guide() == null, "and stays, whatever the tour sheet says")
	_check(t.next_guide() and t.guide() == sam, "Sam's free to give tours now")

	# Every tap dry → a spare keg gets hooked up.
	for s in get_nodes_in_group("tap_slot"):
		if s.connected_keg != null:
			s.connected_keg.pints_in_keg = 0.0
	var ksm = get_first_node_in_group("keg_storage_manager")
	var spare = ksm._create_beer_keg(1, Vector2(1100, 200), false)
	spare.fill_with_beer({"recipe_name": "Spare", "target_style": "ipa"}, 9999.0, "", 75.0, 75.0, true)
	var flowing := false
	for i in 600:
		await process_frame
		flowing = get_nodes_in_group("tap_handles").any(func(t): return t.back_bar and not t.bb_container and t.tap_slot.has_beer())
		if flowing:
			break
	_check(flowing, "taps dry: they change the keg themselves")

	# A pallet arrives: sales start by themselves, for the people already here first.
	var early: Array = rd.line.duplicate()
	for i in stock.size():
		stock[i].global_position = spots[i]
	for i in 60:
		await process_frame
		if rd.selling:
			break
	_check(rd.selling, "a pallet behind the table starts sales")
	# (someone new may already have joined the back)
	_check(rd.line.slice(0, early.size()) == early and early.all(func(g): return g.came_at == 0.0), "the same %d people are first in line" % early.size())
	_check(not rd._arrivals.is_empty(), "%d more on the way" % rd._arrivals.size())
	for i in 200:
		await process_frame
		if rd.can_serve():
			break
	_check(rd.serve_next() > 0, "first sale")
	_check(rd._helpers["guide"].emp == sam, "Sam's showing them round")
	rd.finished.disconnect(current_scene._show_release_recap)
	rd.close_sales()
	await _frames(20)
	_check(not tes.release_running() and get_nodes_in_group("release_guests").all(func(g): return g.step == 2), "release over")
	pl.global_position = Vector2(1500, 800)
	await _frames(90)
	_check(pl.global_position.x > 1150.0 and tv.turned, "now the taproom's yours again")

	# The Bartender job posting really gives you a bartender.
	var hs = root.get_node("/root/HiringState")
	em.money = 1000.0
	var pid: String = hs.post_job("bartender", "notice_board")["posting_id"]
	hs._generate_applicants(hs.get_posting(pid))
	sr.employees.erase(robin.id)
	hs.hire(pid, 0)
	_check(sr.bartenders().size() == 1, "hiring from a Bartender posting gets you a bartender")
	print("[RELTAP] %s" % ("PASS" if fail == 0 else "FAIL — %d problem(s)" % fail))
	quit(1 if fail else 0)
