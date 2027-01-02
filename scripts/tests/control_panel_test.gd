# control_panel_test.gd — programs on a control panel, and a whole knockout run by one
# (scripts/automation/control_panel.gd, panel_knockout.gd, control_panel_menu.gd).
# Run: godot --headless --path . --script res://scripts/tests/control_panel_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0
var C
var K
var parts := {}
var bm
var kettle

func _initialize() -> void:
	_go.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or DisplayServer.get_name() == "headless":
		return
	await _frames(12)
	root.get_texture().get_image().save_png("%s/%s.png" % [args[0], name])

func _attach(a, ai: int, b, bi: int, gap: Vector2) -> void:
	b.global_position = a.to_global(a._get_port_positions()[ai]) + gap - b._get_port_positions()[bi]
	if not a.connect_port(ai, b, bi):
		a.ports[ai]["connected_to_part"] = b
		b.ports[bi]["connected_to_part"] = a

func _hose(src, src_valve, tgt, tgt_valve, pts: PackedVector2Array) -> void:
	var h = load("res://scripts/brewing/hose_ground.gd").new()
	h.source_owner = src
	h.source_valve = src_valve
	h.target_owner = tgt
	h.target_valve = tgt_valve
	h.path_points = pts
	current_scene.add_child(h)

## kettle → pipe → T → valve A → pipe → FV 1, and the other way → valve C → drain
func _lay(fv) -> void:
	var maker = load("res://scripts/brewing/pipe_part.gd").new()
	maker.part_key = "pipe_3ft"
	current_scene.add_child(maker)
	for k: String in ["P0", "T1", "VA", "PA", "VC", "DR"]:
		var key: String = {"P": "pipe_3ft", "T": "t_fitting", "V": "butterfly_valve", "D": "drain_hose"}[k[0]]
		var p = maker._create_part_by_key(key)
		p.part_key = key
		current_scene.add_child(p)
		parts[k] = p
	maker.queue_free()
	await process_frame
	var y: float = (kettle.global_position.y + fv.global_position.y) * 0.5 + 10.0
	parts["P0"].global_position = Vector2(kettle.global_position.x - 40.0, y)
	_attach(parts["P0"], 0, parts["T1"], 1, Vector2(-6, 0))
	_attach(parts["T1"], 0, parts["VA"], 1, Vector2(-6, 0))
	_attach(parts["VA"], 0, parts["PA"], 1, Vector2(-6, 0))
	_attach(parts["T1"], 2, parts["VC"], 0, Vector2(0, 6))
	_attach(parts["VC"], 1, parts["DR"], 0, Vector2(6, 0))
	parts["DR"].is_open = true
	var kv = kettle.get_node("OutputValve")
	var fin = fv.get_node("FrontValve")
	var a: Vector2 = parts["P0"].to_global(parts["P0"]._get_port_positions()[1])
	var b: Vector2 = parts["PA"].to_global(parts["PA"]._get_port_positions()[0])
	_hose(kettle, kv, parts["P0"], null, PackedVector2Array([kv.global_position, a]))
	_hose(parts["PA"], null, fv, fin, PackedVector2Array([b, fin.global_position]))
	for tv in [kv, fin]:
		tv.attach_hose(null)
		tv.is_open = true
	await process_frame

func _wort() -> void:
	bm.is_brewing = true
	bm.active_recipe = {"name": "Panel Pale", "style": "Pale Ale", "yeast_name": "Pacific Hoppy", "abv": 5.0, "attenuation": 0.75, "og": 1.050,
			"est_abv": "5.0 %", "est_volume": "5.0 BBL", "bbl": 5.0, "grain_total_lbs": 250.0, "flavor_profile": {}, "flavor_body": 0.5}
	bm.set_vessel_contents("boil_kettle", "Panel Pale", kettle.ContentsType.WORT)
	bm.current_step = bm.BrewStep.KNOCKOUT

func _run(s: Dictionary, minutes: float) -> void:
	var tm := root.get_node("TimeManager")
	for i in int(minutes * 2.0):
		if not C.running(s):
			return
		tm.spend_minutes(0.5)
		C.catch_up(s)

func _go() -> void:
	await process_frame
	C = load("res://scripts/automation/control_panel.gd")
	K = load("res://scripts/automation/panel_knockout.gd")
	var H = load("res://scripts/brewing/hard_pipe.gd")
	var M = load("res://scripts/automation/pipe_meters.gd")
	var Gear = load("res://scripts/brewing/cellar_gear.gd")
	var tm := root.get_node("TimeManager")
	root.get_node("SaveSystem").active_slot = -1
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(40)
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false
	root.get_node("EconomyManager").money = 50000.0
	tm.spend_minutes(1.0)
	tm.set_process(false)
	root.get_node("TankAutomation").set_process(false)
	bm = current_scene.find_children("*", "BrewhouseManager", true, false)[0]
	kettle = load("res://scripts/brewing/heat_exchanger.gd").find_ko_vessel(self)
	var fvs: Array = get_nodes_in_group("fermentor_tanks")
	fvs.sort_custom(func(a, b) -> bool: return a.global_position.x < b.global_position.x)
	var fv = fvs[0]
	await _lay(fv)

	# -- the panel
	var piece = Gear.put(self, "control_panel", Vector2(600, 560), false)
	var s: Dictionary = piece.entry[4]
	_check(C.is_panel(s) and C.program(s)["cards"].size() == 4, "a new panel comes with a knockout to fill in")
	_check("pick the valve" in C.hint(s), C.hint(s))
	root.get_node("TankAutomation").share_out()
	root.get_node("TankAutomation").water_tank(false)
	_check(root.get_node("TankAutomation").numbers().is_empty(), "the cleaning skid doesn't take it for a tank")
	C.start(s)
	_check("no automatic valve" in " ".join(s["log"]), "started like that it runs, and says: %s" % s["log"][0])
	C.stop(s)

	# -- filled in
	H.weld(H.line_of(parts["P0"]))
	H.fit_auto(parts["VA"])
	H.fit_auto(parts["VC"])
	M.fit(parts["T1"], "conductivity")
	M.fit(parts["T1"], "temperature")
	_check(C.valve_name(parts["VC"]).begins_with("Drain valve") and C.valves().size() == 2, "it knows the valves: %s, %s" % [C.valve_name(parts["VA"]), C.valve_name(parts["VC"])])
	var cards: Array = C.program(s)["cards"]
	var mS := "p%d:conductivity" % parts["T1"].part_id
	var degF := "p%d:temperature" % parts["T1"].part_id
	cards[0]["do"] = [["open", parts["VC"].part_id], ["shut", parts["VA"].part_id], ["cool", 66], ["pump", 60]]
	cards[0]["until"]["meter"] = mS
	cards[1]["until"]["meter"] = degF
	cards[2]["do"] = [["open", parts["VA"].part_id], ["shut", parts["VC"].part_id], ["pitch", 0]]
	_check(C.hint(s) == "", "nothing left to fill in")
	piece.entry[4] = JSON.parse_string(JSON.stringify(s))
	s = piece.entry[4]
	_check(C.hint(s) == "", "nor after a save")

	# -- no wort yet
	C.start(s)
	_run(s, 3.0)
	_check("no wort" in " ".join(s["log"]) and int(s["run"]["card"]) == 0, "with an empty kettle it waits on card 1: %s" % C.status(s))
	C.stop(s)

	# -- a whole knockout
	_wort()
	fv.is_clean = true
	_check(bm.check_prereq(bm.BrewStep.KNOCKOUT) == "", "ready to knock out %s" % bm.check_prereq(bm.BrewStep.KNOCKOUT))
	C.start(s)
	_check(parts["VC"].is_open and not parts["VA"].is_open, "card 1 opens the drain and shuts the tank")
	tm.spend_minutes(0.5)
	C.catch_up(s)
	_check(K.started(bm) and int(s["run"]["card"]) >= 0, "the pump starts: %d gal left" % int(K.kettle_gal()))
	_run(s, 20.0)
	_check(int(s["run"].get("card", -1)) == 2 and parts["VA"].is_open and not parts["VC"].is_open, "wort at the meter and cool: on to the tank (%s)" % C.status(s))
	s = JSON.parse_string(JSON.stringify(s))
	bm.active_recipe = JSON.parse_string(JSON.stringify(bm.active_recipe))
	piece.entry[4] = s
	var menu_entry: Array = piece.entry
	load("res://scripts/automation/control_panel_menu.gd").open(menu_entry)
	await _frames(3)
	var menu = current_scene.get_node("ControlPanelMenu")
	menu.set_process(false)
	_check(menu._cards.get_child_count() == 4 and not menu._end.visible, "its screen shows the cards while it runs")
	await _shot("panel_running")
	menu._close()
	await _frames(2)
	_run(s, 120.0)
	print("   log: " + "\n        ".join(s["log"]))
	_check(not C.running(s) and not bm.is_brewing, "the kettle is empty and the brew day is over")
	_check(not parts["VA"].is_open and not parts["VC"].is_open, "the last card shut everything")
	_check(fv.state != 0 and absf(fv.knockout_temp_f - 66.0) < 2.0, "FV 1 has the beer, in at %.1f°F" % fv.knockout_temp_f)
	_check(not "water went in" in " ".join(s["log"]) or "0." in " ".join(s["log"]), "next to no water in it")
	_check(parts["PA"].soil, "and the pipe is dirty")

	# -- the same with a mistake: straight into the tank
	fv.state = 0
	fv.batch_data = {}
	fv.current_bbl = 0.0
	fv.is_clean = true
	for p in parts.values():
		p.holds = M.fluid("water", 68.0)
	C.program(s)["cards"] = [
		{"do": [["open", parts["VA"].part_id], ["pump", 100]], "until": {"is": "empty", "meter": "", "n": 0.0}},
		{"do": [["shut_all", 0], ["pump", 0]], "until": {"is": "now", "meter": "", "n": 0.0}}]
	_wort()
	C.start(s)
	_run(s, 90.0)
	var log: String = " ".join(s["log"])
	print("   log: " + "\n        ".join(s["log"]))
	_check(fv.state != 0 and fv.knockout_temp_f > 190.0, "no cooling on the card, so it went in hot (%.0f°F)" % fv.knockout_temp_f)
	_check("water went in" in log and "No card pitched" in log, "and it says what went wrong")

	# -- every way out shut, and ending it early
	fv.state = 0
	fv.batch_data = {}
	fv.is_clean = true
	C.program(s)["cards"] = [{"do": [["pump", 50]], "until": {"is": "minutes", "meter": "", "n": 5.0}},
			{"do": [["open", parts["VA"].part_id], ["cool", 66]], "until": {"is": "minutes", "meter": "", "n": 20.0}}]
	_wort()
	C.start(s)
	_run(s, 3.0)
	_check("every way out shut" in " ".join(s["log"]) and not K.started(bm), "a pump against shut valves moves nothing")
	_run(s, 60.0)
	_check(not C.running(s) and K.kettle_gal() > 10.0 and bm.is_brewing, "the program ended with %d gal in the kettle" % int(K.kettle_gal()))
	K.finish(s)
	_check(not bm.is_brewing and fv.state != 0 and "wort was lost" in " ".join(s["log"]), "ended by hand: the rest is lost")

	# -- some of the wort to a yeast prop tank, where the drain was
	var prop = Gear.put(self, "yeast_prop_tank", Vector2(700, 640), false)
	await process_frame
	parts["VC"].ports[1]["connected_to_part"] = null
	parts["DR"].ports[0]["connected_to_part"] = null
	parts["VC"].set_meta("attached_to", prop)
	K.forget()
	fv.state = 0
	fv.batch_data = {}
	fv.is_clean = true
	prop.meters.append({"type": "level"})
	var level: String = C._tank_key(prop) + ":level"
	_check(C.meters().has(level), "a meter on it can be picked: %s" % C.meter_name(level))
	C.program(s)["cards"] = [
		{"do": [["open", parts["VC"].part_id], ["shut", parts["VA"].part_id], ["cool", 70], ["pump", 60]], "until": {"is": "above", "meter": level, "n": 50.0}},
		{"do": [["open", parts["VA"].part_id], ["shut", parts["VC"].part_id], ["pitch", 0]], "until": {"is": "empty", "meter": "", "n": 0.0}}]
	_wort()
	C.start(s)
	_run(s, 90.0)
	log = " ".join(s["log"])
	print("   log: " + "\n        ".join(s["log"]))
	var in_prop: Dictionary = prop.entry[4]
	_check(in_prop["gal"] > 15.0 and in_prop["gal"] < 19.0 and in_prop["food"] > 5000.0, "%.1f gal went to the prop tank, with food for %d billion cells" % [in_prop["gal"], int(in_prop["food"])])
	_check("went to grow yeast" in log and absf(fv.current_bbl * 31.0 + in_prop["gal"] - 155.0) < 12.0, "and the rest to FV 1 (%.0f gal)" % (fv.current_bbl * 31.0))
	# full, it takes no more
	in_prop["gal"] = 30.0
	fv.state = 0
	fv.batch_data = {}
	fv.is_clean = true
	C.program(s)["cards"] = [{"do": [["open", parts["VC"].part_id], ["shut", parts["VA"].part_id], ["pump", 60]], "until": {"is": "minutes", "meter": "", "n": 10.0}}]
	_wort()
	C.start(s)
	_run(s, 20.0)
	_check("every way out shut" in " ".join(s["log"]) and in_prop["gal"] <= 31.0 and K.kettle_gal() > 150.0, "a full one lets nothing more in (%.1f gal)" % in_prop["gal"])
	K.finish(s)

	# -- catching up, and the other kinds of waiting
	C.program(s)["cards"] = [{"do": [["alarm", 0]], "until": {"is": "button", "meter": "", "n": 0.0}}, {"do": [], "until": {"is": "minutes", "meter": "", "n": 30.0}}]
	C.start(s)
	_run(s, 2.0)
	_check(int(s["run"]["card"]) == 0, "it waits for the button")
	s["run"]["go"] = true
	_run(s, 1.0)
	tm.spend_minutes(200.0)
	C.catch_up(s)
	_check(not C.running(s), "a long time away is caught up at once")

	# -- writing one
	s["programs"] = [C.knockout()]
	s["picked"] = 0
	cards = C.program(s)["cards"]
	cards[0]["do"][0][1] = parts["VC"].part_id
	cards[0]["until"]["meter"] = mS
	load("res://scripts/automation/control_panel_menu.gd").open(piece.entry)
	await _frames(3)
	menu = current_scene.get_node("ControlPanelMenu")
	await _shot("panel_cards")
	menu._add_card()
	await _frames(3)
	_check(cards.size() == 5 and menu._cards.get_child_count() == 5, "a card is added")
	menu._new_program("knockout")
	menu._pick(1)
	_check(s["programs"].size() == 2 and int(s["picked"]) == 0, "a second program: %s" % s["programs"][1]["name"])
	menu._ladder = true
	menu._fill()
	await _shot("panel_ladder")
	_check(menu._cards.get_child_count() == 1, "the ladder view")
	menu._close()
	await _frames(2)
	_check(root.get_node("MenuStack")._depth == 0, "closed")
	var had: int = s["programs"].size()
	piece.take_away()
	await _frames(2)
	piece = Gear.put(self, "control_panel", Vector2(600, 560), false)
	_check(piece.entry[4]["programs"].size() == had, "moved somewhere else it keeps its programs")
	print("control_panel_test: %s" % ("PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(mini(_fails, 1))
