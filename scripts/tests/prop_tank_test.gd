# prop_tank_test.gd — growing yeast in the prop tank (scripts/brewing/prop_tank.gd), and a control
# panel sending yeast into it and out of it. (Wort from a knockout: control_panel_test.gd.)
# Run: godot --headless --path . --script res://scripts/tests/prop_tank_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0
var P
var C
var parts := {}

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

func _yeast(billions: float, gen := 2, bad := false):
	var b = load("res://scripts/data/yeast_batch.gd").new()
	b.yeast_name = "Pacific Hoppy"
	b.generation = gen
	b.viability = 1.0
	b.cell_count_billions = billions
	b.contaminated = bad
	return b

## A tank with `gal` of wort and `billions` of yeast, at 75°F.
func _filled(gal: float, billions: float, air := true) -> Dictionary:
	var s: Dictionary = P.new_state(1)
	s["temp"] = 75.0
	P.pour_in(s, "wort", gal, 75.0)
	P.pitch(s, _yeast(billions))
	s["air"] = air
	return s

func _hours(s: Dictionary, h: float) -> void:
	for i in int(h * 12.0):
		P.step(s, 5.0)

func _rules() -> void:
	var s := _filled(31.0, 1500.0)
	var guess: float = P.hours_left(s)
	_hours(s, 12.0)
	_check(s["food"] == 0.0 and absf(s["live"] - 19100.0) < 500.0, "a full tank grows %d billion cells in %.0f hours" % [int(s["live"]), guess])
	_check(P.pitches(s) > 14.0 and P.pitches(s) < 18.0 and P.pitches(s, true) < 9.0, "enough for %.0f BBL of ale" % P.pitches(s))
	_check("Stop the air" in P.hint(s), P.hint(s))
	var choked := _filled(31.0, 1500.0, false)
	_hours(choked, 48.0)
	_check(choked["live"] < s["live"] * 0.5, "without air: %d billion" % int(choked["live"]))
	var thin := _filled(31.0, 100.0)
	_check(P.hours_left(thin) > guess * 3.0 and "very little yeast" in P.hint(thin), "too little to start with takes %d hours" % int(P.hours_left(thin)))
	var cold := _filled(31.0, 1500.0)
	cold["temp"] = 38.0
	cold["set"] = 38.0
	_hours(cold, 12.0)
	_check(cold["live"] == 1500.0 and "too cold" in P.hint(cold), "in the cold it does nothing")
	var hot := _filled(31.0, 1500.0)
	hot["set"] = 96.0
	_hours(hot, 12.0)
	_check(P.alive(hot) < 0.05 and "dying" in P.hint(hot), "too hot kills it")
	# settling, and waiting
	var mixed: float = P.draw_off(s, 1.0)["live"]
	s["air"] = false
	_hours(s, 2.0)
	var thick: Dictionary = P.draw_off(s, 1.0)
	_check(thick["live"] > mixed * 4.0 and thick["what"] == "yeast", "settled it comes out %.0f times as thick" % (thick["live"] / mixed))
	var warm := s.duplicate()
	s["set"] = 36.0
	_hours(s, 72.0)
	_hours(warm, 72.0)
	_check(P.alive(s) > 0.95 and P.alive(warm) < 0.82, "three days later: %d%% alive cold, %d%% warm" % [roundi(P.alive(s) * 100.0), roundi(P.alive(warm) * 100.0)])
	while s["gal"] > 0.0:
		thick = P.draw_off(s, 1.0)
	_check(thick["what"] == "beer" and P.cells(s) == 0.0 and s["dirty"], "last comes the thin stuff, and the tank wants a wash")
	var caught := 0
	for i in 400:
		var d := s.duplicate()
		P.pour_in(d, "wort", 5.0, 75.0)
		caught += 1 if d["bad"] else 0
	_check(caught > 30 and caught < 95, "filled without one, %d of 400 pick something up" % caught)
	# a long time away is the same as being there
	var away := _filled(20.0, 1000.0)
	var there := away.duplicate()
	P.catch_up(away, 0.0)
	P.catch_up(away, 600.0)
	_hours(there, 10.0)
	_check(absf(away["live"] - there["live"]) < 1.0, "it grows while the player is away")

func _run(s: Dictionary, minutes: float) -> void:
	var tm := root.get_node("TimeManager")
	var works := root.get_node("TankAutomation")
	C.start(s)
	for i in int(minutes * 2.0):
		if not C.running(s):
			return
		tm.spend_minutes(0.5)
		C.catch_up(s)
		works.grow_yeast(root.get_node("CipSupplies").now_gm())

func _log(s: Dictionary) -> String:
	print("   log: " + "\n        ".join(s["log"]))
	return " ".join(s["log"])

func _go() -> void:
	await process_frame
	P = load("res://scripts/brewing/prop_tank.gd")
	C = load("res://scripts/automation/control_panel.gd")
	_rules()
	var H = load("res://scripts/brewing/hard_pipe.gd")
	var M = load("res://scripts/automation/pipe_meters.gd")
	var R = load("res://scripts/brewing/header_router.gd")
	var F = load("res://scripts/brewing/fermentor_tank.gd").FermentorState
	var Gear = load("res://scripts/brewing/cellar_gear.gd")
	var tm := root.get_node("TimeManager")
	var yi := root.get_node("YeastInventory")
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
	var fv = fvs[0]

	# -- on the floor
	var at: Vector2 = fv.global_position + Vector2(380, 110)
	var tank = Gear.put(self, "yeast_prop_tank", at, false)
	var two = Gear.put(self, "yeast_prop_tank", at + Vector2(200, 250), false)
	await _frames(2)
	_check(tank.get_display_name() == "Prop tank 1" and two.get_display_name() == "Prop tank 2", "two of them, by number")
	_check(R.pickable_equipment(self).has(tank) and R.default_valve(tank) != null, "pipe can go on it")
	var laid: Dictionary = R.plan([R.default_valve(fv), R.default_valve(tank)])
	_check(laid["ok"], "a header from FV 1: %s" % laid["msg"])
	root.get_node("TankAutomation").share_out()
	_check(root.get_node("TankAutomation").water_tank(false).is_empty() and root.get_node("TankAutomation").numbers().is_empty(), "the cleaning skid doesn't take it for a water tank")
	# real pipe to the second one, and what a save says about it
	var pipe: Array = R.build(R.plan([R.default_valve(fvs[3]), R.default_valve(two)]), current_scene)
	await _frames(4)
	var on_two: Array = pipe.filter(func(p) -> bool: return H.tank_on(p) == two)
	_check(on_two.size() == 1 and on_two[0].get_save_data()["tank_links"].any(func(l: Dictionary) -> bool: return current_scene.get_node_or_null(str(l["tank_path"])) == two),
			"a header goes on it, and a save knows where: %s" % [on_two[0].get_save_data()["tank_links"] if not on_two.is_empty() else []])
	two.take_away()
	await _frames(2)
	_check(H.tank_on(on_two[0]) == null, "moved away it lets go of its pipe")
	for p in pipe:
		p.queue_free()
	_check(Gear.put(self, "yeast_prop_tank", at + Vector2(200, 250), false).name == "PropTank_2", "and the number is free again")
	Gear.at(self, at + Vector2(200, 240)).take_away()
	await _frames(2)
	var s: Dictionary = tank.entry[4]

	# -- by hand, on its screen
	yi.stored_batches.clear()
	yi.add_batch(_yeast(1200.0))
	var menu = load("res://scripts/brewing/prop_tank_menu.gd").open(tank)
	await _frames(3)
	menu._pour(false)
	menu._pour(false)
	menu._on_pitch()
	_check(s["gal"] == 10.0 and s["live"] == 1200.0 and yi.stored_batches.is_empty(), "two pours of wort and the yeast that was put by")
	s["air"] = true
	menu._refresh()
	await _shot("prop_menu")
	_check("growing well" in menu._hint.text and "hours to go" in menu._eta.text, menu._eta.text)
	_hours(s, 12.0)
	menu._on_take()
	menu._refresh()
	_check(yi.stored_batches.size() == 1 and yi.stored_batches[0].cell_count_billions > 6000.0 and s["gal"] == 0.0, "%d billion cells put by" % int(yi.stored_batches[0].cell_count_billions))
	_check(s["dirty"] and "washed" in menu._hint.text, menu._hint.text)
	var cs := root.get_node("CipSupplies")
	cs.caustic_oz = 500.0
	cs.sani_oz = 500.0
	menu._refresh()
	_check(not menu._wash.disabled, "it can be washed")
	menu._on_wash()
	_check(not s["dirty"] and cs.caustic_oz < 500.0, "washed")
	menu._close()
	await _frames(2)
	_check(root.get_node("MenuStack")._depth == 0, "closed")
	yi.stored_batches.clear()

	# -- welded to FV 1 and to a yeast keg
	var maker = load("res://scripts/brewing/pipe_part.gd").new()
	maker.part_key = "pipe_3ft"
	current_scene.add_child(maker)
	for k: String in ["VT", "T", "VP", "VK", "PK", "KC"]:
		var key: String = {"VT": "butterfly_valve", "T": "t_fitting", "VP": "butterfly_valve", "VK": "butterfly_valve", "PK": "pipe_3ft", "KC": "keg_coupler"}[k]
		var p = maker._create_part_by_key(key)
		p.part_key = key
		current_scene.add_child(p)
		parts[k] = p
	maker.queue_free()
	await process_frame
	parts["VT"].global_position = fv.global_position + Vector2(50, 70)
	parts["VT"].set_meta("attached_to", fv)
	_attach(parts["VT"], 1, parts["T"], 0, Vector2(6, 0))
	_attach(parts["T"], 2, parts["VK"], 0, Vector2(0, 6))
	_attach(parts["VK"], 1, parts["PK"], 0, Vector2(6, 0))
	_attach(parts["PK"], 1, parts["KC"], 0, Vector2(6, 0))
	_attach(parts["T"], 1, parts["VP"], 0, Vector2(6, 0))
	parts["VP"].set_meta("attached_to", tank)
	var keg = load("res://scripts/brewing/yeast_keg.gd").new()
	keg.keg_id = 77
	current_scene.add_child(keg)
	keg.global_position = parts["KC"].global_position + Vector2(0, 40)
	parts["KC"].attach_to_keg(keg)
	H.weld(H.line_of(parts["T"]))
	for k in ["VT", "VP", "VK"]:
		H.fit_auto(parts[k])
	M.fit(parts["T"], "turbidity")
	M.fit(tank, "turbidity")
	M.fit(tank, "conductivity")
	M.fit(tank, "level")
	_check(tank.meters.size() == 3 and not is_nan(M.reading(tank, "level")), "meters go on it")
	var fv_key: String = C._tank_key(fv)
	var key: String = C._tank_key(tank)
	_check(C.refs("cone").has(key) and C.refs("prop") == [key] and not C.refs("tank").has(key), "cards can name it: %s" % C.thing_name(key))

	# -- harvested straight into it
	fv.batch_data = {"yeast_name": "Pacific Hoppy", "yeast_family": 0, "recipe_name": "Panel Pale"}
	fv.recipe_name = "Panel Pale"
	fv.yeast_generation = 1
	fv.current_bbl = 5.0
	fv.yeast_already_harvested = false
	fv.cold_crash_days = 2
	fv.state = F.COLD_CRASH
	P.pour_in(s, "wort", 20.0, 75.0)
	var piece = Gear.put(self, "control_panel", Vector2(600, 560), false)
	var panel: Dictionary = piece.entry[4]
	var seen := "p%d:turbidity" % parts["T"].part_id
	panel["programs"] = [{"name": "Feed", "cards": [
		{"do": [["shut_all", 0], ["open", parts["VT"].part_id], ["open", parts["VK"].part_id], ["cone", fv_key]], "until": {"is": "above", "meter": seen, "n": 90.0}},
		{"do": [], "until": {"is": "below", "meter": seen, "n": 80.0}},
		{"do": [["open", parts["VP"].part_id], ["shut", parts["VK"].part_id]], "until": {"is": "below", "meter": seen, "n": 65.0}},
		{"do": [["cone_stop", 0], ["shut_all", 0]], "until": {"is": "now", "meter": "", "n": 0.0}}]}]
	_run(panel, 40.0)
	var log := _log(panel)
	_check(not C.running(panel) and "went into Prop tank 1" in log, "a program harvests into it")
	_check(s["live"] > 3000.0 and s["gal"] > 20.0 and s["strain"] == "Pacific Hoppy" and s["gen"] == 2, "%d billion cells in %.1f gal" % [int(s["live"]), s["gal"]])
	_check(yi.stored_batches.is_empty(), "and none of it is on the yeast list")

	# -- the program that comes with it, filled in
	keg.clean()
	panel["programs"] = [C.starter("grow")]
	var cards: Array = C.program(panel)["cards"]
	_check("pick the prop tank" in C.hint(panel), C.hint(panel))
	cards[0]["do"][0][1] = key
	cards[0]["until"]["meter"] = key + ":conductivity"
	cards[1]["do"][0][1] = key
	cards[1]["until"]["meter"] = key + ":turbidity"
	cards[2]["do"] = [["open", parts["VP"].part_id], ["open", parts["VK"].part_id], ["cone", key]]
	cards[2]["until"]["meter"] = seen
	cards[3]["until"]["meter"] = seen
	_check(C.hint(panel) == "", "filled in")
	_run(panel, 60.0)
	_check(C.running(panel) and s["air"] and s["live"] > 4000.0, "air on and growing: %s" % C.status(panel))
	panel = JSON.parse_string(JSON.stringify(panel))
	piece.entry[4] = panel
	for i in 3000:
		if C.running(panel) and int(panel["run"]["card"]) < 2:
			tm.spend_minutes(0.5)
			C.catch_up(panel)
			root.get_node("TankAutomation").grow_yeast(cs.now_gm())
	_check(int(panel["run"]["card"]) == 2 and s["food"] == 0.0, "grown and settled, now out of the cone")
	for i in 3:
		tm.spend_minutes(0.5)
		C.catch_up(panel)
	load("res://scripts/automation/control_panel_menu.gd").open(piece.entry)
	await _frames(3)
	var screen = current_scene.get_node("ControlPanelMenu")
	screen.set_process(false)
	await _shot("prop_program")
	screen._close()
	await _frames(2)
	await _shot("prop_floor")
	for i in 100:
		if C.running(panel):
			tm.spend_minutes(0.5)
			C.catch_up(panel)
	log = _log(panel)
	var b = keg.stored_batch
	_check(not C.running(panel) and b != null and yi.stored_batches.has(b), "the yeast is in the keg and on the list")
	_check(b != null and b.cell_count_billions > 10000.0 and b.viability > 0.9, "%d billion cells, %d%% alive" % [int(b.cell_count_billions) if b else 0, roundi(b.viability * 100.0) if b else 0])
	_check(s["gal"] > 10.0 and P.cells(s) < 1500.0, "the thin stuff stayed behind (%.1f gal)" % s["gal"])

	# -- the mistake: let out while the air still mixes it
	keg.remove_yeast()
	keg.clean()
	yi.stored_batches.clear()
	P.empty(s)
	P.pour_in(s, "wort", 20.0, 75.0)
	P.pitch(s, _yeast(2000.0))
	s["air"] = true
	_hours(s, 15.0)
	panel["programs"] = [{"name": "Hasty", "cards": [{"do": [["open", parts["VP"].part_id], ["open", parts["VK"].part_id], ["cone", key]], "until": {"is": "keg", "meter": "", "n": 0.0}},
			{"do": [["cone_stop", 0], ["shut_all", 0]], "until": {"is": "now", "meter": "", "n": 0.0}}]}]
	_run(panel, 60.0)
	_check("came out thin" in _log(panel) and keg.stored_batch.cell_count_billions < 14000.0 * 0.4, "too soon: a full keg with only %d billion" % int(keg.stored_batch.cell_count_billions))

	# -- a pipe wash gets into it through an open valve
	_check(H.beer_in_the_way(H.line_of(parts["T"])).is_empty(), "shut off it's safe from a pipe wash")
	H.set_open(parts["VP"], true)
	_check(H.beer_in_the_way(H.line_of(parts["T"])).has(tank), "with the valve open it isn't")
	_check(tank.busy_reason() != "", tank.busy_reason())
	P.empty(s)
	_check(tank.busy_reason() == "", "empty, it can be moved")
	tank.take_away()
	await _frames(2)
	_check(P.all().is_empty() and C.refs("prop").is_empty() and H.tank_on(parts["VP"]) == null, "gone, and the pipe is loose")
	print("prop_tank_test: %s" % ("PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(mini(_fails, 1))
