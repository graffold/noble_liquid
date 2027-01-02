# panel_yeast_test.gd — a control panel dumping and harvesting yeast (scripts/automation/panel_yeast.gd).
# Run: godot --headless --path . --script res://scripts/tests/panel_yeast_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0
var C
var Y
var M
var parts := {}
var fv
var keg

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

## FV 1 → valve → T → valve → drain, and the other way → valve → coupler with a yeast keg
func _lay() -> void:
	var maker = load("res://scripts/brewing/pipe_part.gd").new()
	maker.part_key = "pipe_3ft"
	current_scene.add_child(maker)
	for k: String in ["VT", "T", "VD", "DR", "VK", "PK", "KC"]:
		var key: String = {"VT": "butterfly_valve", "T": "t_fitting", "VD": "butterfly_valve", "DR": "drain_hose", "VK": "butterfly_valve", "PK": "pipe_3ft", "KC": "keg_coupler"}[k]
		var p = maker._create_part_by_key(key)
		p.part_key = key
		current_scene.add_child(p)
		parts[k] = p
	maker.queue_free()
	await process_frame
	parts["VT"].global_position = fv.global_position + Vector2(50, 70)
	parts["VT"].set_meta("attached_to", fv)
	_attach(parts["VT"], 1, parts["T"], 0, Vector2(6, 0))
	_attach(parts["T"], 2, parts["VD"], 0, Vector2(0, 6))
	_attach(parts["VD"], 1, parts["DR"], 0, Vector2(6, 0))
	_attach(parts["T"], 1, parts["VK"], 0, Vector2(6, 0))
	_attach(parts["VK"], 1, parts["PK"], 0, Vector2(6, 0))
	_attach(parts["PK"], 1, parts["KC"], 0, Vector2(6, 0))
	parts["DR"].is_open = true
	keg = load("res://scripts/brewing/yeast_keg.gd").new()
	keg.keg_id = 77
	current_scene.add_child(keg)
	keg.global_position = parts["KC"].global_position + Vector2(0, 40)
	parts["KC"].attach_to_keg(keg)

func _batch(state: int, days := 2) -> void:
	fv.batch_data = {"yeast_name": "Pacific Hoppy", "yeast_family": 0, "recipe_name": "Panel Pale"}
	fv.recipe_name = "Panel Pale"
	fv.brew_id += 1
	fv.yeast_generation = 1
	fv.current_bbl = 5.0
	fv.is_clean = false
	fv.yeast_already_harvested = false
	fv.cold_crash_days = days
	fv.state = state
	for p in parts.values():
		p.holds = {}
		p.soil = false
	keg.clean()

func _run(s: Dictionary, minutes: float) -> void:
	var tm := root.get_node("TimeManager")
	C.start(s)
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
	Y = load("res://scripts/automation/panel_yeast.gd")
	M = load("res://scripts/automation/pipe_meters.gd")
	var H = load("res://scripts/brewing/hard_pipe.gd")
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
	fv = fvs[0]
	await _lay()
	H.weld(H.line_of(parts["T"]))
	for k in ["VT", "VD", "VK"]:
		H.fit_auto(parts[k])
	M.fit(parts["T"], "turbidity")
	M.fit(parts["T"], "flow")
	var tank: String = C._tank_key(fv)
	var seen := "p%d:turbidity" % parts["T"].part_id

	# -- the harvest that comes with the panel, filled in
	var piece = Gear.put(self, "control_panel", Vector2(600, 560), false)
	var s: Dictionary = piece.entry[4]
	s["programs"] = [C.starter("harvest")]
	s["picked"] = 0
	var cards: Array = C.program(s)["cards"]
	cards[0]["do"][0][1] = parts["VD"].part_id
	cards[0]["do"][1][1] = parts["VK"].part_id
	_check("pick the tank" in C.hint(s), C.hint(s))
	cards[0]["do"][2][1] = tank
	cards[0]["do"].push_front(["open", parts["VT"].part_id])
	for i in 3:
		cards[i]["until"]["meter"] = seen
	cards[2]["do"] = [["open", parts["VK"].part_id], ["shut", parts["VD"].part_id]]
	_check(C.hint(s) == "", "filled in")
	_check(C.thing_name(tank) in C.do_words(cards[0]["do"][3]), C.do_words(cards[0]["do"][3]))

	# -- a good harvest, seen half way and after a save
	_batch(F.COLD_CRASH)
	_run(s, 9.0)
	_check(int(s["run"]["card"]) == 2 and parts["VK"].is_open and not parts["VD"].is_open, "trub gone, now into the keg (%s)" % C.status(s))
	_check(keg.state == keg.KegState.RECEIVING and not Y.keg_full(tank), "the keg is filling")
	s = JSON.parse_string(JSON.stringify(s))
	piece.entry[4] = s
	fv.batch_data = JSON.parse_string(JSON.stringify(fv.batch_data))
	load("res://scripts/automation/control_panel_menu.gd").open(piece.entry)
	await _frames(3)
	var menu = current_scene.get_node("ControlPanelMenu")
	menu.set_process(false)
	await _shot("yeast_running")
	menu._close()
	await _frames(2)
	for i in 60:
		if C.running(s):
			tm.spend_minutes(0.5)
			C.catch_up(s)
	var log := _log(s)
	var b = keg.stored_batch
	_check(not C.running(s) and b != null and b.yeast_name == "Pacific Hoppy" and b.generation == 2, "generation 2 is in the keg")
	_check(b != null and yi.stored_batches.has(b) and ("excellent" in log or "good)" in log), "a good one, and it's on the yeast list")
	_check(not "trub" in log and fv.yeast_already_harvested, "no trub in it, and the tank counts as harvested")
	_check(absf(fv.current_bbl - 5.0) < 0.02, "hardly any beer went with it")
	_check(parts["PK"].soil and parts["DR"].welded == parts["DR"].soil, "the pipe is dirty now")

	# -- the mistake: no waiting for the trub to go
	_batch(F.COLD_CRASH)
	C.program(s)["cards"] = [
		{"do": [["open", parts["VT"].part_id], ["open", parts["VK"].part_id], ["shut", parts["VD"].part_id], ["cone", tank]], "until": {"is": "minutes", "meter": "", "n": 30.0}}]
	_run(s, 40.0)
	log = _log(s)
	_check("of that was trub" in log and "beer left" in log, "it all went in the keg, and it says so")
	_check("full" in log, "until the keg was full")
	_check(b.viability > keg.stored_batch.viability, "worse yeast than the first")

	# -- a keg that isn't clean takes nothing; with the drain shut too nothing moves
	fv.batch_data.erase("cone")
	fv.yeast_already_harvested = false
	_run(s, 2.0)
	_check("isn't empty and clean" in _log(s) and "no open way out" in " ".join(s["log"]) and Y.progress(fv) == 0.0, "a full keg stays shut")
	C.stop(s)

	# -- a dump by gallons, then the rest by hand from there
	_batch(F.COLD_CRASH)
	s["programs"] = [C.starter("dump")]
	cards = C.program(s)["cards"]
	cards[0]["do"] = [["open", parts["VT"].part_id], ["open", parts["VD"].part_id], ["shut", parts["VK"].part_id], ["cone", tank]]
	cards[0]["until"]["meter"] = "p%d:flow" % parts["T"].part_id
	cards[0]["until"]["n"] = 1.0
	_run(s, 20.0)
	_log(s)
	_check(not C.running(s) and Y.progress(fv) > 0.14 and Y.progress(fv) < 0.25 and not fv.yeast_already_harvested, "a gallon of trub dumped: %d%% of the cone" % roundi(Y.progress(fv) * 100.0))
	cards[0]["until"]["n"] = 5.0
	_run(s, 30.0)
	_check("good yeast" in _log(s) and fv.yeast_already_harvested, "five more: the good yeast went too, and the cone is clear")

	# -- before it has settled there's only trub
	_batch(F.FERMENTING)
	cards[0]["until"]["n"] = 4.0
	_run(s, 30.0)
	_check("hasn't settled" in _log(s) and "beer left" in " ".join(s["log"]) and not fv.yeast_already_harvested, "too early: trub and beer")
	_check(Y.progress(fv) < 0.35, "the yeast is still to come")

	# -- left running it takes the beer
	_batch(F.COLD_CRASH)
	cards[0]["until"] = {"is": "button", "meter": "", "n": 0.0}
	_run(s, 700.0)
	_check("ran empty" in _log(s) and fv.state == F.CLEANING, "a cone nobody shuts empties the tank")
	C.stop(s)
	_check(int(s["run"].size()) == 0, "stopped")

	# -- writing one
	load("res://scripts/automation/control_panel_menu.gd").open(piece.entry)
	await _frames(3)
	menu = current_scene.get_node("ControlPanelMenu")
	menu._new_program("harvest")
	await _shot("yeast_cards")
	_check(C.program(s)["name"] == "Yeast harvest" and menu._cards.get_child_count() == 4, "a new harvest to fill in")
	menu._close()
	await _frames(2)
	print("panel_yeast_test: %s" % ("PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(mini(_fails, 1))
