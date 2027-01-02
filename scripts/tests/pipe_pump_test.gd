# pipe_pump_test.gd — pumps in the pipe, and a control panel taking a tank round on itself
# through its dry hops (scripts/automation/pipe_pump.gd).
# Run: godot --headless --path . --script res://scripts/tests/pipe_pump_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0
var C
var PP
var M
var parts := {}
var fv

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

## FV 1 → valve → pump → T → valve → back into FV 1, and from the T → valve → drain
func _lay() -> void:
	var maker = load("res://scripts/brewing/pipe_part.gd").new()
	maker.part_key = "pipe_3ft"
	current_scene.add_child(maker)
	for k: String in ["VT", "P", "T", "VD", "DR", "VB", "PB"]:
		var key: String = {"V": "butterfly_valve", "P": "pipe_3ft", "T": "t_fitting", "D": "drain_hose"}[k[0]]
		var p = maker._create_part_by_key(key)
		p.part_key = key
		current_scene.add_child(p)
		parts[k] = p
	maker.queue_free()
	await process_frame
	parts["VT"].global_position = fv.global_position + Vector2(20, 90)
	parts["VT"].set_meta("attached_to", fv)
	_attach(parts["VT"], 1, parts["P"], 0, Vector2(6, 0))
	_attach(parts["P"], 1, parts["T"], 0, Vector2(6, 0))
	_attach(parts["T"], 2, parts["VD"], 0, Vector2(0, 6))
	_attach(parts["VD"], 1, parts["DR"], 0, Vector2(6, 0))
	_attach(parts["T"], 1, parts["VB"], 0, Vector2(6, 0))
	_attach(parts["VB"], 1, parts["PB"], 0, Vector2(6, 0))
	parts["DR"].is_open = true
	parts["PB"].set_meta("attached_to", fv)

func _beer(in_pipe := "") -> void:
	var F = load("res://scripts/brewing/fermentor_tank.gd").FermentorState
	fv.brew_id += 1
	fv.recipe_name = "Panel Pale"
	fv.actual_abv = 5.0
	fv.batch_data = {"yeast_name": "Pacific Hoppy", "yeast_family": 0, "recipe_name": "Panel Pale", "brew_id": fv.brew_id, "infected": false, "hop_quality": 60.0}
	fv.grain_bill = []
	fv.current_bbl = 5.0
	fv.total_hop_oz = 0.0
	fv.dry_hop_oz = 0.0
	fv.post_harvest_dry_hop_oz = 0.0
	fv.yeast_already_harvested = true
	fv.is_clean = false
	fv.state = F.CONDITIONING
	for p in parts.values():
		p.holds = {} if in_pipe == "" else M.fluid(in_pipe, 68.0)
		p.soil = false

func _hops(oz: float) -> void:
	fv.add_dry_hops(oz, ["Citra"])

func _run(s: Dictionary, minutes: float) -> void:
	if not C.running(s):
		C.start(s)
	_more(s, minutes)

func _more(s: Dictionary, minutes: float) -> void:
	var tm := root.get_node("TimeManager")
	for i in int(minutes * 2.0):
		if not C.running(s):
			return
		tm.spend_minutes(0.5)
		C.catch_up(s)

func _log(s: Dictionary) -> String:
	print("   log: " + "\n        ".join(s["log"]))
	return " ".join(s["log"])

func _go() -> void:
	await process_frame
	C = load("res://scripts/automation/control_panel.gd")
	PP = load("res://scripts/automation/pipe_pump.gd")
	M = load("res://scripts/automation/pipe_meters.gd")
	var H = load("res://scripts/brewing/hard_pipe.gd")
	var F = load("res://scripts/brewing/fermentor_tank.gd").FermentorState
	var Gear = load("res://scripts/brewing/cellar_gear.gd")
	var Menu = load("res://scripts/automation/control_panel_menu.gd")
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
	var fvs: Array = get_nodes_in_group("fermentor_tanks")
	fvs.sort_custom(func(a, b) -> bool: return a.global_position.x < b.global_position.x)
	fv = fvs[0]
	await _lay()
	var pump = parts["P"]
	var em := root.get_node("EconomyManager")
	var inv := root.get_node("CraftingInventory")

	# -- fitting one
	H.weld(H.line_of(parts["VT"]))
	for k in ["VT", "VD", "VB"]:
		H.fit_auto(parts[k])
	var had: float = em.money
	_check(not PP.can_fit(parts["VT"]) and PP.fit(pump, "lobe")["ok"] and had - em.money == 420.0, "a lobe pump is bought and fitted")
	_check(not M.can_fit(pump, "flow") and not PP.fit(pump, "diaphragm")["ok"], "one thing on a piece")
	_check(pump.has_node("Pump") and pump.get_save_data()["pump"] == "lobe", "it shows and is saved")
	pump.load_save_data(JSON.parse_string(JSON.stringify(pump.get_save_data())))
	_check(pump.pump == "lobe" and PP.all() == [pump], "and comes back: %s" % PP.title(pump))
	PP.take_off(pump)
	_check(pump.pump == "" and inv.get_count("lobe_pump") == 1 and not pump.has_node("Pump"), "off again, back on the shelf")
	had = em.money
	PP.fit(pump, "lobe")
	_check(em.money == had and inv.get_count("lobe_pump") == 0, "and on for nothing")
	var pm = load("res://scripts/ui/plumbing_mode.gd").open(self, fv)
	await _frames(3)
	pm._open_part_menu(pump, pump.global_position, Vector2(300, 60))
	await _shot("pipe_pump_off_menu")
	var off: int = pm._menu_actions.keys().filter(func(k: int) -> bool: return pm._menu_actions[k].get("do", "") == "pump_off")[0]
	pm._on_menu(off)
	_check(pump.pump == "", "off in plumbing mode")
	pm._open_part_menu(pump, pump.global_position, Vector2(300, 60))
	await _frames(3)
	_check(pm._menu.position.y + pm._menu.size.y <= 720, "the menu fits the screen (%d px tall)" % pm._menu.size.y)
	await _shot("pipe_pump_menu")
	var on: int = pm._menu_actions.keys().filter(func(k: int) -> bool: return pm._menu_actions[k].get("kind", "") == "lobe")[0]
	pm._on_menu(on)
	_check(pump.pump == "lobe" and inv.get_count("lobe_pump") == 0, "and on again")
	pm._menu.hide()
	pm.close()
	await _frames(3)
	M.fit(parts["T"], "conductivity")
	M.fit(parts["T"], "flow")

	# -- the program to start from
	var piece = Gear.put(self, "control_panel", Vector2(600, 560), false)
	var s: Dictionary = piece.entry[4]
	s["programs"] = [C.starter("dry_hop")]
	s["picked"] = 0
	var cards: Array = C.program(s)["cards"]
	var tv: int = parts["VT"].part_id
	var dv: int = parts["VD"].part_id
	var bv: int = parts["VB"].part_id
	var id: int = pump.part_id
	cards[0]["do"] = [["hops", "fermentor_tanks%d" % fv.tank_id], ["open", tv], ["open", dv], ["shut", bv], ["pump_on", 0]]
	_check("pick the pump" in C.hint(s), C.hint(s))
	cards[0]["do"][4][1] = id
	cards[0]["until"]["meter"] = "p%d:conductivity" % parts["T"].part_id
	cards[1]["do"] = [["open", bv], ["shut", dv]]
	cards[1]["until"]["meter"] = "p%d:flow" % parts["T"].part_id
	cards[2]["do"][0][1] = id
	_check(C.hint(s) == "", "filled in: %s, %s" % [C.do_words(cards[0]["do"][4]), C.until_words(cards[1]["until"])])
	_check(C.step_of(cards[1]["until"]) == 100.0 and C.step_of({"is": "gal", "meter": "", "n": 50.0}) == 5.0, "big numbers move in big steps")

	# -- a good run, with hops weighed out at the scale
	_beer()
	var wb := root.get_node("WeighedBatches")
	var ii := root.get_node("IngredientInventory")
	var hop = load("res://scripts/data/hop_database.gd").all_hops()[0]
	ii.add_bought_hops(hop.inventory_var, 80.0, 3)
	wb.add_dry_hop_lot("Panel Pale", {"lines": [{"hop": hop.display_name, "var": hop.inventory_var, "kind": "supplier", "form": "pellet", "star": 3, "oz": 96.0}], "total_oz": 96.0})
	_run(s, 4.0)
	_check(absf(fv.dry_hop_oz - 80.0) < 0.1 and "5.0 lb of dry hops" in s["log"][0] and "out of 6.0" in s["log"][1], "5 lb of hops went in, all there was")
	var hops_q: float = fv.batch_data["hop_quality"]
	_check(int(s["run"]["card"]) == 1 and wb.dry_hop_lots_for("Panel Pale").is_empty(), "the hops are in and the air is out (%s)" % C.status(s))
	s = JSON.parse_string(JSON.stringify(s))
	piece.entry[4] = s
	if not OS.get_cmdline_user_args().is_empty():
		await _shot("pipe_pump_floor")
	Menu.open(piece.entry)
	await _frames(3)
	var menu = current_scene.get_node("ControlPanelMenu")
	menu.set_process(false)
	await _shot("dry_hop_running")
	menu._close()
	await _frames(2)
	_more(s, 200.0)
	var log := _log(s)
	_check(not C.running(s) and "given all they had" in log and not "Air" in log and not "water" in log, "round it went: %.1f times" % fv.batch_data["circ"]["turns"])
	_check(absf(fv.batch_data["circ"]["given"] - 19.6) < 0.5 and fv.batch_data["hop_quality"] > hops_q + 15.0 and fv.actual_abv == 5.0, "the hops gave more: %.1f" % fv.batch_data["hop_quality"])
	_check(fv.current_bbl > 4.8 and fv.current_bbl <= 5.0 and fv.state == F.CONDITIONING, "%.2f BBL still in it" % fv.current_bbl)
	_check(not parts["VT"].is_open and not parts["VB"].is_open, "the valves are shut")

	# -- stopping soon, and going on later
	var round_it := func(minutes: float) -> Dictionary:
		return {"do": [["open", tv], ["open", bv], ["shut", dv], ["pump_on", id]], "until": {"is": "minutes", "meter": "", "n": minutes}}
	_beer("beer")
	_hops(80.0)
	C.program(s)["cards"] = [round_it.call(20.0)]
	_run(s, 30.0)
	var some: float = fv.batch_data["hop_quality"]
	_check("more to give" in _log(s) and some > 62.0 and some < 78.0, "20 minutes gets some of it: %.1f" % some)
	_run(s, 30.0)
	_check(fv.batch_data["hop_quality"] > some + 4.0, "20 more go on from there: %.1f" % fv.batch_data["hop_quality"])

	# -- mistakes: water, air, no hops, yeast, too long
	_beer("water")
	_hops(80.0)
	C.program(s)["cards"] = [round_it.call(60.0)]
	_run(s, 70.0)
	_check("went round" in _log(s) and fv.actual_abv < 5.0, "the water thins it: %.3f%%" % fv.actual_abv)
	_beer()
	_hops(80.0)
	_run(s, 70.0)
	_check("Air" in _log(s) and fv.batch_data["hop_quality"] < 72.0, "air costs aroma: %.1f" % fv.batch_data["hop_quality"])
	_beer("beer")
	fv.yeast_already_harvested = false
	fv.conditioning_days = 3
	fv.state = F.READY
	_run(s, 70.0)
	log = _log(s)
	_check("no dry hops" in log and "stirred up" in log and fv.state == F.CONDITIONING and fv.conditioning_days == 0, "no hops, and the yeast is up")
	_check(fv.batch_data["hop_quality"] == 60.0, "nothing for the aroma")
	_beer("beer")
	_hops(80.0)
	PP.take_off(pump)
	PP.fit(pump, "centrifugal")
	_run(s, 70.0)
	_check("grassy" in _log(s) and fv.batch_data["hop_quality"] < 72.0, "an hour through a fan is too much: %.1f" % fv.batch_data["hop_quality"])

	# -- every way out shut, no beer, down the drain, a short cut
	_beer("beer")
	C.program(s)["cards"] = [{"do": [["open", tv], ["shut", bv], ["shut", dv], ["pump_on", id]], "until": {"is": "minutes", "meter": "", "n": 5.0}}]
	_run(s, 9.0)
	_check("every way out shut" in _log(s) and fv.current_bbl == 5.0, "nothing moves")
	C.program(s)["cards"][0]["do"] = [["shut", tv], ["shut", bv], ["open", dv], ["pump_on", id]]
	_run(s, 9.0)
	_check("no beer to draw" in _log(s), "nothing to draw")
	C.program(s)["cards"][0]["do"] = [["open", tv], ["shut", bv], ["open", dv], ["pump_on", id]]
	_run(s, 9.0)
	_check("was lost" in _log(s) and fv.current_bbl < 0.5, "down the drain")

	# -- no hops weighed out
	_beer("beer")
	C.program(s)["cards"][0]["do"] = [["hops", "fermentor_tanks%d" % fv.tank_id]]
	_run(s, 1.0)
	_check("No dry hops were weighed out" in _log(s) and fv.dry_hop_oz == 0.0, "nothing to add")
	C.stop(s)
	fv.yeast_already_harvested = false
	_run(s, 1.0)
	_check("Harvest the yeast first" in _log(s), "not while the yeast is in")
	C.stop(s)

	# -- cutting the pipe keeps the pump
	H.put_away(pump)
	_check(pump.pump == "" and inv.get_count("centrifugal_pump") == 1, "a pipe taken up gives its pump back")
	PP.fit(pump, "centrifugal")

	# -- writing one
	Menu.open(piece.entry)
	await _frames(3)
	menu = current_scene.get_node("ControlPanelMenu")
	menu._new_program("dry_hop")
	await _frames(3)
	await _shot("dry_hop_cards")
	menu._close()
	await _frames(2)
	print("pipe_pump_test: %s" % ("PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(mini(_fails, 1))
