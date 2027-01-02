# odd_setups_test.gd — the player's own way of doing it: more pathways and meters than anyone needs,
# parts taken off ready-made gear, no return, and valves left open on purpose.
# Run: godot --headless --path . --script res://scripts/tests/odd_setups_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0
var L

func _initialize() -> void:
	_go.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _go() -> void:
	await process_frame
	L = load("res://scripts/automation/cip_lines.gd")
	var Gear = load("res://scripts/brewing/cellar_gear.gd")
	var fm := root.get_node("FixtureMover")
	var em := root.get_node("EconomyManager")
	var inv := root.get_node("CraftingInventory")
	var works := root.get_node("TankAutomation")
	root.get_node("SaveSystem").active_slot = -1
	fm.gear = []
	fm.cip_loops = []
	fm.cip_valves = {}
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(40)
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false
	em.money = 50000.0
	root.get_node("CipSupplies").active_cips.clear()

	# -- as many pathways as they like
	var paths := []
	for i in 5:
		paths.append(Gear.put(self, "cip_pathway", _free_spot(Gear), false))
	_check(works.numbers() == [1, 2, 3, 4, 5] and works.free_pathways().size() == 5, "five pathways, all in use at once if they like")
	paths[1].take_away()
	await _frames(2)
	_check(Gear.put(self, "cip_pathway", _free_spot(Gear), false).entry[4]["pathway"] == 2, "a new one takes the free number")
	for g in get_nodes_in_group(Gear.GROUP):
		g.take_away()
	await _frames(2)
	_check(fm.gear.is_empty() and works.numbers().is_empty(), "all gone")

	# -- as many meters as they like, and the factory's come off
	var one = Gear.put(self, "cip_pathway_auto", _free_spot(Gear), false)
	var s: Dictionary = one.entry[4]
	one.get_node("Interact").interact_from_manager()
	await _frames(2)
	var menu = current_scene.get_node("HotWaterTankMenu")
	for i in 9:
		menu._add["temperature"].pressed.emit()
	await _frames(3)
	var many: int = s["meters"].size()
	var r: Rect2 = menu._panel_rect() if menu.has_method("_panel_rect") else menu.find_children("*", "PanelContainer", true, false)[0].get_global_rect()
	_check(many >= 12 and r.position.x >= 0.0 and r.end.x <= 1280.0 and r.end.y <= 720.0, "%d meters, and the menu still fits (%s)" % [many, r])
	await _shot("many_meters", 6)
	menu._rows["bypass"].pressed.emit()
	_check(not s["bypass"] and inv.get_count("bypass_valve") == 1 and one.item == "cip_pathway" and one.entry[0] == "cip_pathway", "the factory's bypass comes off, and it's a plain pathway from then on")
	_check(menu._off.disabled == false and not s["meters"].any(func(m: Dictionary) -> bool: return m["factory"]), "its meters come off too")
	menu._close()
	await _frames(2)
	one.take_away()
	await _frames(2)
	_check(inv.get_count("bypass_valve") == 1 and inv.get_count("temperature_meter") == 10, "picked up, every part goes back on the shelf once")

	# -- a clean with no return
	for cart in get_nodes_in_group("cip_pump"):
		cart.global_position = Vector2(9000, 9000)
	var tanks: Array = L.vessels()
	var a: String = L.end_of(tanks[0])
	var b: String = L.end_of(tanks[1])
	one = Gear.put(self, "cip_pathway_auto", _free_spot(Gear), false)
	Gear.put(self, "caustic_tank", _free_spot(Gear), false)
	s = one.entry[4]
	s["hose_on"] = {"out": a, "back": ""}
	var fv = tanks[0]
	var p = await _open(fv)
	_check(_button_in(p, "Turn Water") == null and _button_in(p, "Move the return hose") != null, "with no return, it asks")
	await _shot("no_return", 6)
	_button_in(p, "Clean without").pressed.emit()
	await _frames(2)
	var CS = load("res://scripts/brewing/cip_session.gd")
	var usual: float = CS.fill_target_for_tank(fv)
	_check(p._one_way and is_equal_approx(p._fill_target, usual * 3.0) and p._manway_max > p._fill_target, "one way takes three times the water (%.0f, not %.0f)" % [p._fill_target, usual])
	await _shot("one_way", 6)
	_to_caustic(p)
	_check(p._heat_plan().is_empty() and not p._pathway_has("temperature", "back") and p._pathway_has("flow", "out") == load("res://scripts/automation/cip_pathway.gd").has_meter(s, "flow", "out"), "no warm-up, and the return's meters see nothing")
	await _shot("one_way_caustic", 6)
	_button_in(p, "Start Caustic").pressed.emit()
	await _frames(3)
	_check(works.flow_rate(1, "out") > 0.0 and works.flow_rate(1, "back") == 0.0, "running, it flows out and not back")
	p = await _open(fv)
	_check(p.is_inside_tree() and fv.cip_phase == "caustic_running", "opened again, it says it's running")
	fv.stop_cip_caustic_early()
	p._close()
	await _frames(2)
	p = await _open(fv)
	_check(p._one_way and p._home_tank().is_empty() and is_equal_approx(p._fill_target, usual * 3.0), "later the rinse is one way too, and no caustic comes home")
	p._close()
	fv.cip_phase = "idle"
	fv.cip_inputs = {}
	fv._sync_cip_registry()

	# -- valves left open on purpose
	s["hose_on"] = {"out": a, "back": a}
	for line in L.LINES:
		L.lay(a, b, line)
		for e in [a, b]:
			fm.cip_valves["%s %s" % [e, line]] = {"auto": false, "open": true}
	tanks[1].batch_data = {"recipe_name": "Test Ale"}
	p = await _open(fv)
	_check(_button_in(p, "Start anyway and lose the beer") != null and _button_in(p, "Turn Water") == null, "it says the beer would be lost")
	await _shot("start_anyway", 6)
	_button_in(p, "Start anyway").pressed.emit()
	await _frames(2)
	_check(L.has_beer(b) and is_equal_approx(p._fill_target, usual * 2.0), "started anyway, two tanks take twice the wash")
	_to_caustic(p)
	_button_in(p, "Start Caustic").pressed.emit()
	await _frames(3)
	_check(not L.has_beer(b) and not tanks[1].is_clean and fv.cip_phase == "caustic_running", "and the beer is gone, with a dirty tank left")
	fm.cip_valves["%s out" % a]["open"] = false
	fv.stop_cip_caustic_early()
	fv.cip_phase = "idle"
	fv.cip_inputs = {}
	fv._sync_cip_registry()
	p = await _open(fv)
	_check(_button_in(p, "Start anyway") == null and _button_in(p, "Set the valves") != null, "its own valve shut, nothing would get in, so that has to be opened")
	p._close()

	# -- a meter on the outlet starts the clock sooner
	var H = load("res://scripts/automation/cip_heat.gd")
	var CP = load("res://scripts/automation/cip_pathway.gd")
	var h := {}
	for pipe in ["back", "out"]:
		var q := {"pathway": 1, "bypass": false, "heater": true, "box": true, "heat_on": true, "wash_to": 110.0, "meters": [CP.new_meter("temperature", pipe, 0.5)]}
		h[pipe] = H.plan(q, 14.0, 150.0, 10.0)
	_check(h["out"]["warm"] < h["back"]["warm"], "hot water, the meter on the outlet: the clock starts after %d minutes, on the return after %d" % [h["out"]["warm"], h["back"]["warm"]])
	_check(H.back_at(h["out"], h["out"]["warm"]) < 100.0, "with the tank still cold")
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

func _open(fv):
	fv.is_clean = false
	var p = load("res://scripts/brewing/cip_popup.gd").new()
	root.add_child(p)
	p.open_for_tank(fv)
	p.set_process(false)
	await _frames(2)
	return p

func _to_caustic(p) -> void:
	p._water_gal = p._fill_target
	p._caustic_dosed = true
	p._caustic_oz_poured = 20.0
	p._stage = p.Stage.CAUSTIC
	p._show_stage()

func _button_in(p: Node, text: String) -> Button:
	for x: Button in p.find_children("*", "Button", true, false):
		if not x.is_queued_for_deletion() and x.text.begins_with(text):
			return x
	return null

func _free_spot(Gear) -> Vector2:
	for y in range(620, 1150, 20):
		for x in range(140, 900, 20):
			if Gear.blocked(self, "cip_pathway", Vector2(x, y), false) == "":
				return Vector2(x, y)
	return Vector2.INF

func _shot(n: String, frames: int) -> void:
	if OS.get_cmdline_user_args().is_empty():
		return
	await _frames(frames)
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(n + ".png"))
