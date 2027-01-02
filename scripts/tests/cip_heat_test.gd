# cip_heat_test.gd — the heat of a wash (scripts/automation/cip_heat.gd): a cold tank takes heat
# out of it, a pipe heater puts it back, and a watched one warms up before the wash clock starts.
# Run: godot --headless --path . --script res://scripts/tests/cip_heat_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0
var H
var CP

func _initialize() -> void:
	_go.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _near(a: float, b: float, by: float) -> bool:
	return absf(a - b) <= by

## A pathway with these parts, and a temperature meter on the return if `meter`.
func _path(parts: Dictionary, meter: bool) -> Dictionary:
	var s: Dictionary = CP.new_state(1, false)
	s.merge(parts, true)
	if meter:
		s["meters"] = [CP.new_meter("temperature", "back", 0.5)]
	return s

func _sums() -> void:
	var bare: Dictionary = H.plan(_path({}, true), 14.0, 150.0, 5.0)
	_check(H.back_at(bare, 0.0) == 70.0 and _near(H.back_at(bare, 8.0), 122.0, 3.0), "a cold 5 barrel tank brings 150 degree water back at %.0f" % H.back_at(bare, 8.0))
	_check(H.back_at(bare, 40.0) < H.back_at(bare, 10.0) and bare["warm"] == 0, "it only cools from there, and there's nothing to wait for")
	var big: Dictionary = H.plan(_path({}, true), 60.0, 150.0, 30.0)
	_check(H.back_at(big, 8.0) < 125.0, "a big tank takes heat too (%.0f)" % H.back_at(big, 8.0))
	var on: Dictionary = H.plan(_path({"heater": true, "heat_on": true}, true), 14.0, 150.0, 5.0)
	_check(on["warm"] == 0 and H.back_at(on, 30.0) > 190.0, "a heater nobody watches goes too hot (%.0f)" % H.back_at(on, 30.0))
	var off: Dictionary = H.plan(_path({"heater": true}, true), 14.0, 150.0, 5.0)
	_check(off["rate"] == bare["rate"], "switched off it does nothing")
	for start in [70.0, 150.0]:
		var held: Dictionary = H.plan(_path({"heater": true, "box": true}, true), 14.0, start, 5.0)
		_check(held["warm"] > 0 and H.back_at(held, held["warm"]) >= 149.0 and H.back_at(held, held["warm"] - 1) < 149.0 and _near(H.back_at(held, 60.0), 150.0, 0.1) and _near(H.wash_temp(held), 150.0, 0.5), "from %.0f degrees it warms up for %d minutes, then holds 150" % [start, held["warm"]])
	var blind: Dictionary = H.plan(_path({"heater": true, "box": true}, false), 14.0, 150.0, 5.0)
	_check(blind["warm"] == 0 and blind["rate"] < 0.0, "a control box with no meter on the return can't hold anything")
	var waits: Dictionary = H.plan(_path({"box": true, "wash_to": 110.0}, true), 14.0, 150.0, 5.0)
	var never: Dictionary = H.plan(_path({"box": true}, true), 14.0, 150.0, 5.0)
	_check(waits["warm"] > 0 and never["warm"] == 0 and never["to"] == 0.0, "with no heater it can wait for 110, but doesn't wait for a heat it can't reach")
	_check("only a switch" in CP.hint(_ready_for_hint({"heater": true})) and CP.hint(_ready_for_hint({"heater": true, "box": true}, true)) == "", "the pathway's hint says what's missing")

func _ready_for_hint(parts: Dictionary, meter := false) -> Dictionary:
	var s := _path(parts, meter)
	s["bypass"] = true
	s["meters"].append(CP.new_meter("conductivity", "back", 0.1))
	return s

func _go() -> void:
	await process_frame
	H = load("res://scripts/automation/cip_heat.gd")
	CP = load("res://scripts/automation/cip_pathway.gd")
	_sums()
	var Gear = load("res://scripts/brewing/cellar_gear.gd")
	var fm := root.get_node("FixtureMover")
	fm.supplies = {"set_out": true}                   # the gear list is this test's own: no supply rack in it
	var cs := root.get_node("CipSupplies")
	root.get_node("SaveSystem").active_slot = -1
	_check(load("res://scripts/data/crafting_recipe_database.gd").find_recipe("metal", "pipe_heater") != null, "the metal shop makes the pipe heater")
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
	root.get_node("EconomyManager").money = 5000.0
	cs.active_cips.clear()

	# -- the menu: fit the parts, set the heat
	var path = Gear.put(self, "cip_pathway", _free_spot(Gear, "cip_pathway"), false)
	var s: Dictionary = path.entry[4]
	path.get_node("Interact").interact_from_manager()
	await _frames(2)
	var menu = current_scene.get_node("HotWaterTankMenu")
	_check(not menu._heat.get_parent().visible, "with no heater there's no heat to set")
	menu._rows["heater"].pressed.emit()
	_check(s["heater"] and menu._heat_on.visible and not menu._heat_to.visible, "a heater alone has a switch")
	menu._heat_on.pressed.emit()
	_check(s["heat_on"], "which goes on")
	menu._rows["bypass"].pressed.emit()
	menu._rows["box"].pressed.emit()
	for type in ["conductivity", "temperature"]:
		menu._add[type].pressed.emit()
	_check(menu._heat_to.visible and not menu._heat_on.visible, "with a control box and a meter on the return, there's a heat to set")
	menu._heat_to.value = 140.0
	_check(s["wash_to"] == 140.0 and "140" in menu._heat.text, "and the slider sets it")
	await _shot("heat_menu")
	menu._close()
	await _frames(2)

	# -- a clean that warms up first
	var fv = get_first_node_in_group("fermentor_tanks")
	fv.is_clean = false
	s["hose_on"] = {"out": "t%d" % fv.tank_id, "back": "t%d" % fv.tank_id}
	var p = await _open(fv)
	p._water_gal = 14.0
	p._temp_f = 70.0
	p._caustic_dosed = true
	p._caustic_oz_poured = 27.0
	p._caustic_pct = 1.5
	p._stage = p.Stage.CAUSTIC
	p._show_stage()
	var warm: int = p._heat_plan()["warm"]
	_check(warm > 5 and _near(p._wash_f(), 140.0, 1.0), "cold water is warmed up for %d minutes and washes at %.0f" % [warm, p._wash_f()])
	await _shot("heat_setup")
	var panel: Rect2 = p.find_children("*", "PanelContainer", true, false)[0].get_global_rect()
	_check(panel.position.y >= 0.0 and panel.end.y <= 720.0, "the busiest page of the clean fits the screen (%.0f to %.0f)" % [panel.position.y, panel.end.y])
	var wash: int = p._required_minutes
	_button_in(p, "to warm up").pressed.emit()
	await _frames(3)
	_check(_near(fv.cip_end_gm - fv.cip_start_gm, warm + wash, 0.01), "the warm-up comes on top of the wash")
	_check(cs.active_cips.values()[0]["warm"] == warm, "the corner card knows about it")
	fv.cip_start_gm -= 4.0
	fv.cip_end_gm -= 4.0
	fv._sync_cip_registry()
	await create_timer(0.5).timeout
	await _shot("heat_hud")
	p = await _open(fv)
	var said := _text_of(p)
	_check("Warming up" in said and "wash clock starts" in said and "°F" in said, "opened again, it says it's warming up and what the return reads")
	await _shot("heat_warming")
	fv.stop_cip_caustic_early()
	_check(int(fv.cip_inputs["caustic_run_minutes"]) == 0, "stopped while warming up, no washing was done")
	fv.cip_phase = "caustic_running"
	fv.cip_start_gm = cs.now_gm() - warm - 12.0
	fv.stop_cip_caustic_early()
	_check(absi(int(fv.cip_inputs["caustic_run_minutes"]) - 12) <= 1, "and later only the wash's own minutes count")
	p._close()
	await _frames(2)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(fm.get_save_data()))
	_check(saved["gear"][0][4]["wash_to"] == 140.0 and saved["gear"][0][4]["heater"], "the heater and its setting are in the save")
	_check(Gear.put(self, "cip_pathway_auto", _free_spot(Gear, "cip_pathway_auto"), false).entry[4]["heater"], "the ready-made pathway comes with one")
	await _frames(20)
	await _shot("heat_floor")
	path.take_away()
	_check(root.get_node("CraftingInventory").get_count("pipe_heater") == 1, "picking the pathway up gives the heater back")
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

func _open(fv) -> Node:
	var p = load("res://scripts/brewing/cip_popup.gd").new()
	root.add_child(p)
	p.open_for_tank(fv)
	p.set_process(false)
	await _frames(1)
	return p

func _text_of(p: Node) -> String:
	return "\n".join(p.find_children("*", "Label", true, false).map(func(l: Node) -> String: return l.text))

func _button_in(at: Node, text: String) -> Button:
	for b in at.find_children("*", "Button", true, false):
		if text in b.text:
			return b
	return null

func _free_spot(Gear, id: String) -> Vector2:
	for y in range(560, 1150, 20):
		for x in range(140, 900, 20):
			if Gear.blocked(self, id, Vector2(x, y), false) == "" and Gear.blocked(self, id, Vector2(x, y + 60), false) == "":
				return Vector2(x, y)
	return Vector2.INF

func _shot(n: String) -> void:
	if OS.get_cmdline_user_args().is_empty():
		return
	await _frames(8)
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(n + ".png"))
