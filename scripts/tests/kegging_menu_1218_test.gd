# kegging_menu_1218_test.gd — the real BBT has a BrightTankInteraction, so coupler
# lookup goes through that node (the headless auto-keg test has no interaction
# and hides the miss). A coupler standing at the tank, not wired through
# HoseSystem, must still fill a docked pallet. The tank menu must say what's
# wrong in the status line, not as a dead button, and the keg zone must not
# ask you to switch couplers by hand. A fill keeps going while a menu has the
# tree paused.
# Run: godot --headless --path <project> --script scripts/tests/kegging_menu_1218_test.gd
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
	var BT = load("res://scripts/brewing/bright_tank.gd")
	var BTI = load("res://scripts/brewing/bright_tank_interaction.gd")
	var BK = load("res://scripts/brewing/beer_keg.gd")
	var PL = load("res://scripts/logistics/pallet.gd")
	var KC = load("res://scripts/brewing/keg_coupler.gd")
	var scene := Node2D.new()
	scene.name = "TestScene"
	root.add_child(scene)
	current_scene = scene
	var tm = root.get_node_or_null("TimeManager")
	if tm:
		tm.time_scale = 40.0

	var bbt = BT.new()
	bbt.name = "BBT_Live"
	bbt.capacity_bbl = 15.0
	scene.add_child(bbt)
	bbt.global_position = Vector2(400, 300)
	var inter = BTI.new()
	bbt.add_child(inter)
	await process_frame
	bbt.state = 1
	bbt.is_carbonated = true
	bbt.pints_total = 3000.0
	bbt.pints_remaining = 3000.0
	bbt.batch_data = { "recipe_name": "Menu Pale", "actual_srm": 6.0 }

	var st = null
	for s in get_nodes_in_group("keg_pallet_stations"):
		if s.has_meta("linked_bbt") and str(s.get_meta("linked_bbt")) == "BBT_Live":
			st = s
	_check(st != null, "the live BBT welded a keg zone")
	_check(inter.get_keg_couplers().is_empty(), "no couplers yet")

	# Couplers sit at the tank. They are NOT on a HoseSystem chain — that's the
	# case the brewery hits when the graph lookup returns nothing.
	for i in 2:
		var c = KC.new()
		scene.add_child(c)
		c.global_position = Vector2(380 + i * 36, 390)
	await process_frame
	_check(inter.get_keg_couplers().size() == 2, "couplers standing at this tank count, hose graph or not (%d)" % inter.get_keg_couplers().size())

	var at: Vector2 = st.global_position
	var pal = PL.new()
	pal.name = "EmptyHalves"
	scene.add_child(pal)
	pal.global_position = at
	pal.load_cargo("kegs_half_empty", 4)
	for i in 4:
		var k = BK.new()
		k.keg_size = 1
		k.is_clean = true
		k.home_pallet = pal
		k.pallet_offset = Vector2(-20 + (i % 2) * 24, -16 + int(i / 2) * 28)
		k.set_meta("on_pallet", true)
		scene.add_child(k)
		k.global_position = at + k.pallet_offset
		pal.cargo_nodes.append(k)
	for _f in 12:
		await physics_frame

	var filling := 0
	for k in pal.cargo_nodes:
		if int(k.state) == 1:
			filling += 1
	_check(filling == 2, "the zone clamped 2 couplers and started filling on the pallet (%d)" % filling)

	var status: String = inter._get_status_text()
	_check(status.find("Keg zone") >= 0, "tank status says what the keg zone is doing (%s)" % status.replace("\n", " | "))
	var dead := 0
	var banned := false
	for action in inter._get_available_actions():
		var lbl := str(action.get("label", ""))
		if lbl.begins_with("Keg zone") or lbl.begins_with("Carbonating") or lbl.find("keg-zone pallet") >= 0 or lbl.begins_with("✓ Carbonated"):
			banned = true
		if not bool(action.get("enabled", true)) and not action.has("callback"):
			dead += 1
	_check(not banned, "keg-zone / carbonation progress is not a menu button")
	_check(dead == 0, "the tank menu has no dead status buttons (%d)" % dead)

	st._open_station_menu()
	await process_frame
	var menu := scene.get_node_or_null("KegStationMenu")
	_check(menu != null, "keg zone menu opened")
	var switch_btn := false
	var bbt_hint := false
	if menu != null:
		var stack: Array = [menu]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			for c in n.get_children():
				stack.append(c)
			if c_is_button(n) and str(n.text).find("Switch") >= 0:
				switch_btn = true
			if n is Label and str(n.text).find("BBT menu") >= 0:
				bbt_hint = true
	_check(not switch_btn, "the keg zone does not ask you to switch couplers")
	_check(not bbt_hint, "the keg zone does not send you back to the tank menu to fill")
	if menu != null:
		menu.queue_free()
	var ms = root.get_node_or_null("MenuStack")
	if ms and ms.has_method("is_open") and ms.is_open():
		ms.pop()
	paused = false

	print("— a menu pausing the tree does not freeze the fill —")
	var lone = BK.new()
	lone.keg_size = 0
	lone.is_clean = true
	scene.add_child(lone)
	await process_frame
	var took: float = lone.fill_with_beer(bbt.batch_data, 80.0, "d", 80.0, 80.0, false, bbt)
	_check(took > 0.0 and lone.state == 1, "lone keg started filling")
	var elapsed0: float = lone._fill_elapsed
	paused = true
	for _f in 8:
		await process_frame
	_check(lone._fill_elapsed > elapsed0 + 0.05, "fill clock moved while the tree was paused (%.3f → %.3f)" % [elapsed0, lone._fill_elapsed])
	paused = false

	if tm:
		tm.time_scale = 1.0
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)

func c_is_button(n: Node) -> bool:
	return n is Button
