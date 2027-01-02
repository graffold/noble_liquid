# cip_lines_test.gd — what joins a cleaning pathway to the tanks (scripts/automation/cip_lines.gd):
# hoses that get carried over, supply and return loops of hard pipe, the menu, and the clean that
# needs both lines.
# Run: godot --headless --path . --script res://scripts/tests/cip_lines_test.gd [-- <screenshot dir>]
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
	fm.supplies = {"set_out": true}                   # the gear list is this test's own: no supply rack in it
	var em := root.get_node("EconomyManager")
	var cs := root.get_node("CipSupplies")
	var tm := root.get_node("TimeManager")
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
	em.money = 20000.0
	var tanks: Array = L.vessels()
	_check(tanks.size() >= 3, "there are tanks to join up (%d)" % tanks.size())
	var a: String = L.end_of(tanks[0])
	var b: String = L.end_of(tanks[1])
	var c: String = L.end_of(tanks[2])
	_check(L.vessel(a) == tanks[0] and a != b, "each has its own end")

	var one = Gear.put(self, "cip_pathway", _free_spot(Gear), false)
	var s: Dictionary = one.entry[4]
	await _frames(3)
	_check(L.reach(1).is_empty(), "a new pathway reaches nothing until its hoses are on a tank")

	# -- hoses: a clean needs a supply and a return
	var before: float = tm.minute_of_day
	L.move_hose(1, "out", a)
	_check(L.reach(1).is_empty() and L.missing(1, a) == ["back"] and "no return" in L.hint(1), "a supply with no return can't clean: %s" % L.hint(1))
	L.move_hose(1, "back", a)
	_check(L.reach(1) == [a] and absf(tm.minute_of_day - before - L.HOSE_MINUTES * 2.0) < 1.0, "with both it can, and moving them takes time")
	await _frames(3)
	_check(tanks[0].has_node("CipHose_out1") and tanks[0].has_node("CipHose_back1"), "and they can be seen on it")
	for line in L.LINES:
		L.move_hose(1, line, b)
	await _frames(3)
	_check(L.reach(1) == [b] and not tanks[0].has_node("CipHose_out1") and tanks[1].has_node("CipHose_back1"), "moved, they've left the first one")
	await _shot("hoses", 90)

	# -- loops: a supply loop and a return loop between two tanks
	var cost: float = L.price(b, c, "out")
	var had: float = em.money
	_check(L.nearest(1, c, "out") == b and L.lay(b, c, "out") and em.money == had - cost and cost > 100.0, "a length of supply loop costs $%d" % cost)
	_check(L.reach(1) == [b] and L.missing(1, c) == ["back"], "a supply loop alone isn't enough")
	_check(L.lay(b, c, "back") and L.reach(1) == [b, c], "with a return loop too, hoses on one tank clean either")
	L.move_hose(1, "out", a)
	_check(L.reach(1).is_empty(), "each hose moves by itself")
	L.move_hose(1, "back", a)
	_check(L.reach(1) == [a], "both moved, it cleans the other tank")
	# -- hard pipe from the skid, mixed with a hose
	_check(L.lay("p1", b, "out") and L.reach(1) == [a], "supply piped from the skid, but the return still isn't")
	L.move_hose(1, "back", c)
	_check(L.reach(1) == [b, c], "piped supply and a hose for the return work together")
	_check(L.lay("p1", b, "back") and not L.lay("p1", c, "back"), "a tank already on the loop isn't piped twice")
	em.money = 1.0
	_check(not L.lay("p1", a, "out"), "no money, no pipe")
	em.money = 20000.0
	for line in L.LINES:
		L.move_hose(1, line, a)
	_check(L.reach(1).size() == 3, "all piped, the hoses are free for another tank")
	await _frames(4)
	await _shot("hard_pipe", 90)

	# -- one clean at a time on a loop, whoever's it is
	var two = Gear.put(self, "cip_pathway_auto", _free_spot(Gear), false)
	cs.set_cip_status(cs.reg_id(tanks[1]), "FV B", "caustic_running", 0.0, 10.0, 1)
	_check(L.in_use(c, 2) == "FV B" and L.in_use(a, 2) == "" and L.in_use(c, 1) == "", "a clean has the whole loop, even against another pathway")
	L.move_hose(1, "out", c)
	_check("cleaning FV B" in L.hoses_stuck(1) and L.hose_on(1, "out") == a, "and its pathway's hoses stay put")
	cs.clear_cip_status(cs.reg_id(tanks[1]))

	# -- the menu
	one.get_node("Interact").interact_from_manager()
	await _frames(2)
	var menu = current_scene.get_node("HotWaterTankMenu")
	_check(tanks[2].get_display_name() in menu._rule.text, "the pathway's menu says what it can clean: %s" % menu._rule.text)
	await _shot("pathway_connected", 4)
	_button_in(menu, "Pipes and valves").pressed.emit()
	await _frames(4)
	menu = current_scene.get_node("CipConnectMenu")
	_check(menu != null and menu._rows.size() == tanks.size(), "it opens the list of tanks")
	had = em.money
	menu._rows[a].pressed.emit()
	_check(L.run_of("p1", "out").has(a) and not L.run_of("p1", "back").has(a) and em.money < had, "a press lays supply pipe")
	menu._rows[a].pressed.emit()
	_check(not L.run_of("p1", "out").has(a) and em.money == had, "and takes it up for the same price")
	menu._lines["back"].pressed.emit()
	menu._modes["near"].pressed.emit()
	await _shot("connect_pipes", 6)
	menu._rows[a].pressed.emit()
	_check(L.is_piped(a, "back") or L.hose_on(1, "back") == a, "or pipes the return on from the nearest tank")
	menu._close()
	await _frames(2)
	_check(root.get_node("MenuStack")._depth == 0, "closing it gives the game back")

	# -- carrying a hose over, as every other hose in the brewery
	var Drag = load("res://scripts/brewing/hose_drag.gd")
	var player: Node2D = get_first_node_in_group("player")
	one.get_node("Interact").interact_from_manager()
	await _frames(2)
	_button_in(current_scene.get_node("HotWaterTankMenu"), "Return hose").pressed.emit()
	await _frames(3)
	var drag = Drag.find_active(self)
	_check(drag != null and player.is_dragging_hose and L.hose_on(1, "back") == "" and L.hose_on(1, "out") == a, "the player picks up the return hose at the skid")
	for i in 12:
		player.global_position = player.global_position.lerp(tanks[2].global_position + Vector2(0, 70), 0.3)
		await _frames(2)
	_check(drag._nearby_target.get("node") == tanks[2], "near a tank, it offers to attach")
	await _shot("carrying_hose", 2)
	drag._on_action_pressed()
	await _frames(3)
	_check(L.hose_on(1, "back") == c and not player.is_dragging_hose and get_nodes_in_group("ground_hoses").is_empty(), "and it's on")
	load("res://scripts/automation/cip_hose_drag.gd").carry(1, "back")
	Drag.find_active(self)._cancel()
	await _frames(2)
	_check(L.hose_on(1, "back") == c and not player.is_dragging_hose, "dropped, it goes back where it was")

	# -- saving
	var saved: Dictionary = JSON.parse_string(JSON.stringify(fm.get_save_data()))
	_check(saved["cip_loops"].size() == fm.cip_loops.size() and saved["gear"][0][4]["hose_on"]["back"] == c, "loops and hoses are in the save")

	# -- the clean
	fm.cip_loops = []
	s["hose_on"] = {"out": b, "back": a}
	two.take_away()
	for cart in get_nodes_in_group("cip_pump"):
		cart.global_position = (tanks[0] as Node2D).global_position + Vector2(5000, 0)
	var fv = tanks[0]
	fv.is_clean = false
	var p = load("res://scripts/brewing/cip_popup.gd").new()
	root.add_child(p)
	p.open_for_tank(fv)
	p.set_process(false)
	_check(p._path == 1 and _button_in(p, "Move the supply hose here") != null and _button_in(p, "Turn Water") == null, "a clean asks for the hose that's missing")
	await _shot("clean_needs_hoses", 6)
	_button_in(p, "Move the supply hose here").pressed.emit()
	await _frames(2)
	_check(L.reach(1) == [a] and _button_in(p, "Turn Water") != null, "and goes on once it's there")
	p._close()
	L.lay("p1", b, "out")
	L.lay("p1", b, "back")
	had = em.money
	one.take_away()
	_check(fm.cip_loops.is_empty() and em.money > had, "picking the pathway up takes its pipe up")
	await _valves(Gear, a, b, c)
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

## A loop with beer in one tank while another is cleaned.
func _valves(Gear, a: String, b: String, c: String) -> void:
	var fm := root.get_node("FixtureMover")
	var cs := root.get_node("CipSupplies")
	var inv := root.get_node("CraftingInventory")
	var em := root.get_node("EconomyManager")
	fm.cip_loops = []
	fm.cip_valves = {}
	await _frames(2)
	var one = Gear.put(self, "cip_pathway", _free_spot(Gear), false)
	for line in L.LINES:
		L.lay("p1", a, line)
		_check(L.valves_wrong(1, a).is_empty(), "alone on the %s, a tank has nobody to keep out" % L.LINES[line])
	for line in L.LINES:
		L.lay(a, b, line)
	_check(L.valves_wrong(1, a) == [[a, "out", true], [a, "back", true]], "on a loop, hand valves start shut and this tank's two must open")
	L.set_by_hand(L.valves_wrong(1, a))
	_check(L.valves_wrong(1, a).is_empty() and L.is_open(a, "out") and not L.is_open(b, "back"), "set by hand, only this tank is open")
	# now tank A is full of beer, and tank B is to be cleaned
	var beer: Dictionary = L.vessel(a).batch_data
	L.vessel(a).batch_data = {"recipe_name": "Test Ale"}
	_check(L.valves_wrong(1, b).size() == 4 and L.has_beer(a), "tank A's valves were left open, so cleaning tank B would reach its beer")
	var fv = L.vessel(b)
	fv.is_clean = false
	var p = load("res://scripts/brewing/cip_popup.gd").new()
	root.add_child(p)
	p.open_for_tank(fv)
	p.set_process(false)
	_check(_button_in(p, "Set the valves") != null and _button_in(p, "Turn Water") == null, "the clean won't start until they're right")
	await _shot("valves_by_hand", 6)
	_button_in(p, "Set the valves").pressed.emit()
	await _frames(2)
	_check(not L.is_open(a, "out") and not L.is_open(a, "back") and L.is_open(b, "out") and _button_in(p, "Turn Water") != null, "tank A shut, tank B open, and it goes on")
	p._close()
	# automatic valves
	# a new game starts with one
	var had: float = em.money
	_check(L.fit_auto(a, "out") and em.money == had and inv.get_count("auto_valve") == 0, "an automatic valve on hand goes on")
	for x in [[a, "back"], [b, "out"], [b, "back"]]:
		L.fit_auto(x[0], x[1])
	_check(em.money == had - 3.0 * L.AUTO_VALVE["buy"], "or is bought")
	_check(L.valves_wrong(1, a).is_empty() and L.valves_wrong(1, b).is_empty(), "with automatic valves either tank can be cleaned, with nothing to set")
	_check(not L.is_open(a, "out") and not L.is_open(b, "out"), "they're shut while nothing is cleaned")
	cs.set_cip_status(cs.reg_id(fv), "FV B", "caustic_running", 0.0, 99999.0, 1)
	_check(L.is_open(b, "out") and L.is_open(b, "back") and not L.is_open(a, "out") and not L.is_open(a, "back"), "during tank B's clean its two are open, and the tank of beer stays shut")
	L.lay(b, c, "out")
	await _shot("auto_valves", 60)
	cs.clear_cip_status(cs.reg_id(fv))
	_check(not L.is_open(b, "out"), "and they shut when it's done")
	one.get_node("Interact").interact_from_manager()
	await _frames(2)
	_button_in(current_scene.get_node("HotWaterTankMenu"), "Pipes and valves").pressed.emit()
	await _frames(3)
	var menu = current_scene.get_node("CipConnectMenu")
	menu._modes["valve"].pressed.emit()
	menu._rows[c].pressed.emit()
	_check(L.is_auto(c, "out"), "the menu fits them")
	await _shot("valve_menu", 6)
	menu._rows[c].pressed.emit()
	_check(not L.is_auto(c, "out") and inv.get_count("auto_valve") == 1, "and takes them off")
	menu._close()
	var saved: Dictionary = JSON.parse_string(JSON.stringify(fm.get_save_data()))
	_check(saved["cip_valves"]["%s out" % a]["auto"], "valves are in the save")
	L.vessel(a).batch_data = beer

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
