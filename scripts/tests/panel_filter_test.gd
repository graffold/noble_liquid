# panel_filter_test.gd — a control panel filtering a fermentor into a bright tank
# (scripts/automation/panel_filter.gd), and "whenever" cards.
# Run: godot --headless --path . --script res://scripts/tests/panel_filter_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0
var C
var PF
var M
var parts := {}
var fv
var bbt
var filter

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

func _hose(src, src_valve, tgt, tgt_valve) -> void:
	var h = load("res://scripts/brewing/hose_ground.gd").new()
	h.source_owner = src
	h.source_valve = src_valve
	h.target_owner = tgt
	h.target_valve = tgt_valve
	h.path_points = PackedVector2Array([src.global_position, tgt.global_position])
	current_scene.add_child(h)

## FV 1 → valve → pipe → filter → T → valve → bright tank, and from the T → valve → drain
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
	parts["VT"].global_position = fv.global_position + Vector2(50, 70)
	parts["VT"].set_meta("attached_to", fv)
	_attach(parts["VT"], 1, parts["P"], 0, Vector2(6, 0))
	parts["T"].global_position = (filter.global_position + bbt.global_position) * 0.5 + Vector2(0, 40)
	_attach(parts["T"], 2, parts["VD"], 0, Vector2(0, 6))
	_attach(parts["VD"], 1, parts["DR"], 0, Vector2(6, 0))
	_attach(parts["T"], 1, parts["VB"], 0, Vector2(6, 0))
	_attach(parts["VB"], 1, parts["PB"], 0, Vector2(6, 0))
	parts["DR"].is_open = true
	_hose(parts["P"], null, filter, filter.get_node("InletValve"))
	_hose(filter, filter.get_node("OutletValve"), parts["T"], null)
	parts["PB"].set_meta("attached_to", bbt)

func _beer() -> void:
	var F = load("res://scripts/brewing/fermentor_tank.gd").FermentorState
	fv.brew_id += 1
	fv.recipe_name = "Panel Pale"
	fv.actual_abv = 5.0
	fv.batch_data = {"yeast_name": "Pacific Hoppy", "yeast_family": 0, "recipe_name": "Panel Pale", "brew_id": fv.brew_id, "infected": false}
	fv.grain_bill = []
	fv.current_bbl = 5.0
	fv.total_hop_oz = 0.0
	fv.is_clean = false
	fv.state = F.READY
	bbt.state = 0
	bbt.batch_data = {}
	bbt.pints_remaining = 0.0
	bbt.carb_active = false
	bbt.is_carbonated = false
	filter.clean()
	for p in parts.values():
		p.holds = M.fluid("water", 68.0)
		p.soil = false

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
	PF = load("res://scripts/automation/panel_filter.gd")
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
	bbt = get_nodes_in_group("bright_tanks")[0]
	filter = get_nodes_in_group("de_filters")[0]
	await _lay()
	for k in ["VT", "T"]:
		H.weld(H.line_of(parts[k]))
	for k in ["VT", "VD", "VB"]:
		H.fit_auto(parts[k])
	M.fit(parts["T"], "conductivity")
	M.fit(parts["T"], "turbidity")
	var de: String = PF.ref(filter)
	var tv: int = parts["VT"].part_id
	var dv: int = parts["VD"].part_id
	var bv: int = parts["VB"].part_id

	# -- the program to start from, filled in
	var piece = Gear.put(self, "control_panel", Vector2(600, 560), false)
	var s: Dictionary = piece.entry[4]
	s["programs"] = [C.starter("filtering")]
	s["picked"] = 0
	var cards: Array = C.program(s)["cards"]
	cards[0]["do"] = [["open", tv], ["open", dv], ["shut", bv], ["filter", ""]]
	_check("pick the filter" in C.hint(s), C.hint(s))
	cards[0]["do"][3][1] = de
	cards[0]["until"]["meter"] = "p%d:conductivity" % parts["T"].part_id
	cards[1]["do"] = [["open", bv], ["shut", dv]]
	_check("Card 4" in C.hint(s), C.hint(s))
	cards[3]["until"]["meter"] = de + ":pressure"
	_check(C.hint(s) == "" and C.meters().has(de + ":pressure"), "filled in: %s" % C.until_words(cards[3]["until"]))

	# -- a good run
	_beer()
	_run(s, 2.0)
	var had_gal: float = fv.current_bbl * 31.0
	_more(s, 18.0)
	_check(filter.state == filter.FilterState.RUNNING and fv.state == F.FILTERING and not filter.run.is_processing(), "it runs, by the panel's clock")
	_check(int(s["run"]["card"]) == 1 and parts["VB"].is_open and not parts["VD"].is_open, "the water is out, now into the bright tank (%s)" % C.status(s))
	_more(s, 20.0)
	_check(C.read("p%d:turbidity" % parts["T"].part_id) < fv.cloudiness() * 100.0 or fv.cloudiness() == 0.0, "the meter sees it come out clearer")
	s = JSON.parse_string(JSON.stringify(s))
	piece.entry[4] = s
	Menu.open(piece.entry)
	await _frames(3)
	var menu = current_scene.get_node("ControlPanelMenu")
	menu.set_process(false)
	await _shot("filter_running")
	menu._close()
	await _frames(2)
	var dosed: float = filter.run.de_dose_level
	_more(s, 600.0)
	var log := _log(s)
	_check(not C.running(s) and filter.state == filter.FilterState.IDLE and not filter.is_clean, "done, and the filter wants cleaning")
	_check(fv.state == F.CLEANING and absf(bbt.pints_remaining / 8.0 - had_gal) < 6.0 and bbt.pints_remaining == bbt.pints_total, "the fermentor is empty, %.1f of %.1f gal is in the bright tank" % [bbt.pints_remaining / 8.0, had_gal])
	_check(bbt.was_filtered and bbt.batch_data.get("filter_name", "") != "" and absf(bbt.batch_data["actual_abv"] - 5.0) < 0.03, "filtered, and as strong as it was")
	_check(not "blew" in log and not "water" in log, "no blowout, no water in it")
	print("   dose %.2f, pressure %.0f%%, lost %s" % [dosed, filter.run.get_pressure_percent() * 100.0, log])

	# -- mistakes: water into the tank, and nobody pushes it out
	_beer()
	C.program(s)["cards"] = [{"do": [["open", tv], ["open", bv], ["shut", dv], ["filter", de]], "until": {"is": "filter", "meter": "", "n": 0.0}}]
	_run(s, 600.0)
	log = _log(s)
	_check("was water" in log and bbt.batch_data["actual_abv"] < 4.98, "the water went in: %.2f%% now" % bbt.batch_data["actual_abv"])
	_check("Push the filter out" in log and filter.state == filter.FilterState.COMPLETE, "and the last of it is still in the line")
	filter.push_out()
	_check(fv.state == F.CLEANING and filter.state == filter.FilterState.IDLE, "which a push by hand still gets")

	# -- shut off part way, and on again; the hops don't take their share twice
	_beer()
	C.program(s)["cards"] = [{"do": [["open", tv], ["open", bv], ["shut", dv], ["filter", de]], "until": {"is": "minutes", "meter": "", "n": 30.0}}]
	_run(s, 40.0)
	var left: float = fv.current_bbl
	_check("still in FV 1" in _log(s) and fv.state == F.READY and left > 0.5 and left < 5.0, "%.1f BBL left, ready to go on" % left)
	var had: float = bbt.pints_remaining
	C.start(s)
	tm.spend_minutes(1.0)
	C.catch_up(s)
	_check(fv.state == F.FILTERING and bbt.pints_remaining >= had and fv.current_bbl > left - 0.2, "on again into the same tank")
	C.stop(s)

	# -- every way out shut, no beer, other beer in the way
	_beer()
	C.program(s)["cards"] = [{"do": [["open", tv], ["shut", bv], ["shut", dv], ["filter", de]], "until": {"is": "minutes", "meter": "", "n": 9.0}}]
	_run(s, 1.0)
	var before: float = fv.current_bbl
	_more(s, 3.0)
	_check("every way out shut" in _log(s) and fv.current_bbl == before, "nothing moves")
	C.stop(s)
	_beer()
	bbt.receive_batch({"brew_id": 999, "recipe_name": "Other"})
	C.program(s)["cards"][0]["do"] = [["open", tv], ["open", bv], ["filter", de]]
	_run(s, 4.0)
	_check("holds other beer" in _log(s) and bbt.batch_data["recipe_name"] == "Other", "the other beer stays as it was")
	C.stop(s)
	_beer()
	fv.state = F.CONDITIONING
	_run(s, 4.0)
	_check("finish conditioning" in _log(s) and fv.state == F.CONDITIONING, "not before it's ready")
	C.stop(s)

	# -- no DE and full speed: it blows
	_beer()
	C.program(s)["cards"] = [{"do": [["open", tv], ["open", bv], ["shut", dv], ["filter", de], ["filter_speed", 100]], "until": {"is": "filter", "meter": "", "n": 0.0}}]
	filter.run._max_psi = 1.0
	C.start(s)
	_more(s, 1.0)
	filter.run._max_psi = 1.0
	_more(s, 30.0)
	_check("blew out" in _log(s) and C.running(s) and filter.run.flow_speed == 1.0, "blown, and the program waits")
	filter.clean_and_restart()
	filter.run._max_psi = 500.0
	_more(s, 600.0)
	_check(not C.running(s), "cleaned out by hand it goes on to the end")

	# -- the other two filters, which the game doesn't sell yet
	for path in ["centrifuge", "cross_flow_filter"]:
		var other = load("res://scripts/brewing/%s.gd" % path).new()
		for v in ["InletValve", "OutletValve"]:
			other.add_child(filter.get_node(v).duplicate())
		current_scene.add_child(other)
		other.global_position = filter.global_position
		_hose(parts["P"], null, other, other.get_node("InletValve"))
		_hose(other, other.get_node("OutletValve"), parts["T"], null)
		_beer()
		s["log"] = []
		C.program(s)["cards"] = [
			{"do": [["open", tv], ["open", dv], ["shut", bv], ["filter", PF.ref(other)], ["filter_speed", 50]], "until": {"is": "above", "meter": "p%d:conductivity" % parts["T"].part_id, "n": 1.0}},
			{"do": [["open", bv], ["shut", dv]], "until": {"is": "filter", "meter": "", "n": 0.0}},
			{"do": [["filter_push", 0]], "until": {"is": "now", "meter": "", "n": 0.0}}]
		_run(s, 900.0)
		log = _log(s)
		_check(not C.running(s) and fv.state == F.CLEANING and bbt.pints_remaining > 1100.0 and not "pressure" in log, "%s: %d gal filtered" % [PF.title(other), int(bbt.pints_remaining / 8.0)])
		for h in get_nodes_in_group("ground_hoses"):
			if h.source_owner == other or h.target_owner == other:
				h.free()
		other.free()

	# -- "whenever" cards
	C.program(s)["cards"] = [{"do": [["alarm", 0]], "until": {"is": "minutes", "meter": "", "n": 10.0}, "always": true}]
	s["log"] = []
	C.start(s)
	_check(C.running(s) and "watching" in C.status(s) and s["log"].is_empty(), "a program of only whenever cards: %s" % C.status(s))
	_more(s, 11.0)
	_check("alarm" in " ".join(s["log"]), "it rang after 10 minutes")
	s["log"] = []
	_more(s, 5.0)
	_check(s["log"].is_empty(), "not all the time")
	_more(s, 6.0)
	_check(not s["log"].is_empty() and C.running(s), "and again 10 minutes on")
	C.stop(s)

	# -- writing one
	Menu.open(piece.entry)
	await _frames(3)
	menu = current_scene.get_node("ControlPanelMenu")
	menu._new_program("filtering")
	await _frames(3)
	menu._scroll.scroll_vertical = 100000
	await _shot("filter_cards")
	menu._ladder = true
	menu._fill()
	await _shot("filter_ladder")
	menu._close()
	await _frames(2)
	print("panel_filter_test: %s" % ("PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(mini(_fails, 1))
