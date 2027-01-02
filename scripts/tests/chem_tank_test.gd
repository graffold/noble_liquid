# chem_tank_test.gd — the caustic and acid tanks (scripts/automation/chem_tank.gd): where the
# water comes from, pouring by hand against dosing as it goes round, heating, the set-up menu,
# the pathways (one job each), and a clean that uses them.
# Run: godot --headless --path . --script res://scripts/tests/chem_tank_test.gd [-- <screenshot dir>]
extends SceneTree

const LOTS := 100000.0

var _fails := 0
var CT
var LC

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

## A tank with water in it, on a pathway with a bypass and both meters if `factory`, then `change`d.
func _tank(kind: String, factory: bool, change := {}) -> Dictionary:
	var s: Dictionary = CT.new_state(kind, factory)
	s["gal"] = 80.0
	s["loops"] = factory
	s["meters"] = "back" if factory else ""
	for sees in ["feels", "can_read", "can_feel"]:
		s[sees] = factory
	s.merge(change, true)
	return s

func _mixing() -> void:
	# by hand, nothing moving it
	var s := _tank("caustic", false)
	CT.pour(s, 80.0 * 2.0 * CT.OZ_PER_GAL_PCT)
	_check(_near(CT.strength(s), 2.0, 0.001) and CT.outlet_strength(s) > 3.9, "poured by hand it lies at the bottom: the outlet gives %.1f%%, not 2%%" % CT.outlet_strength(s))
	_check(CT.reading(s) < 0.0 and "lying at the bottom" in CT.hint(s), "and nothing reads it")
	var first: Dictionary = CT.draw(s, 30.0)
	var second: Dictionary = CT.draw(s, 30.0)
	_check(CT.pct_of(first["oz"], 30.0) > 2.5 and CT.pct_of(second["oz"], 30.0) < 1.8, "first clean strong, second weak (%.1f%%, %.1f%%)" % [CT.pct_of(first["oz"], 30.0), CT.pct_of(second["oz"], 30.0)])
	_check(_near(float(first["oz"]) + float(second["oz"]) + float(s["oz"]), 204.8, 0.01), "no chemical appears or vanishes")

	# the loop mixes it
	s = _tank("caustic", false, {"loops": true})
	CT.pour(s, 204.8)
	CT.step(s, 15.0, {}, LOTS)
	_check(_near(CT.outlet_strength(s), 2.0, 0.05), "going round mixes it in 15 minutes (%.2f%%)" % CT.outlet_strength(s))
	_check(CT.reading(s) < 0.0, "with no meter there's still no reading")

func _dosing() -> void:
	var s := _tank("caustic", true, {"rate": 8.0, "heater": false})
	var used: float = CT.step(s, 60.0, {}, LOTS)["used"]
	_check(_near(CT.strength(s), 2.0, 0.1) and CT.hint(s) == "", "dosing slowly lands on the target (%.2f%%)" % CT.strength(s))
	_check(_near(used, s["oz"], 0.01) and _near(CT.reading(s), CT.strength(s), 0.02), "what it used is in the tank, and the meter reads it")
	for gal in [30.0, 100.0]:
		s = _tank("caustic", true, {"gal": gal, "valve": false, "heater": false})
		CT.step(s, 90.0, {}, LOTS)
		_check(CT.hint(s) == "" and _near(CT.strength(s), 2.0, 0.2), "the factory settings suit %d gallons (%.2f%%)" % [int(gal), CT.strength(s)])
	s = _tank("caustic", true, {"gal": 15.0})
	CT.step(s, 120.0, {}, LOTS)
	_check(CT.hint(s) == "" and s["gal"] > 80.0 and _near(CT.strength(s), 2.0, 0.1), "bought and left alone, it fills, doses and heats itself (%.0f gal, %.2f%%, %.0f F)" % [s["gal"], CT.strength(s), s["temp"]])
	s = _tank("caustic", true, {"rate": 40.0, "heater": false})
	CT.step(s, 60.0, {}, LOTS)
	_check(CT.strength(s) > 2.2 and "past the target" in CT.hint(s), "dosing fast overshoots (%.2f%%)" % CT.strength(s))
	s["gal"] = 100.0
	CT.step(s, 1.0, {}, LOTS)
	_check(CT.strength(s) < 2.7, "more water brings it back down (%.2f%%)" % CT.strength(s))
	s = _tank("caustic", true)
	used = CT.step(s, 30.0, {}, 20.0)["used"]
	_check(_near(used, 20.0, 0.01) and "run out" in CT.hint(s), "it can't dose what isn't on the shelf")
	s = _tank("caustic", true, {"loop_on": false})
	_check(CT.step(s, 30.0, {}, LOTS)["used"] == 0.0 and "isn't going round" in CT.hint(s), "not going round, no dosing")
	s = _tank("caustic", true, {"gal": 2.0, "valve": false})
	_check(CT.step(s, 30.0, {}, LOTS)["used"] == 0.0 and CT.reading(s) < 0.0, "and none in an almost empty tank")

func _water() -> void:
	var hot: Dictionary = LC.new_state(true)
	hot["gal"] = 90.0
	var s := _tank("caustic", true, {"gal": 0.0, "source": "hot", "heater": false})
	CT.step(s, 6.0, hot, 0.0)
	_check(s["gal"] > 45.0 and _near(float(s["gal"]) + float(hot["gal"]), 90.0, 0.01), "it fills out of the hot water tank (%.0f gal)" % s["gal"])
	_check(s["temp"] > 145.0, "and is hot straight away (%.0f F)" % s["temp"])
	hot["gal"] = 20.0
	CT.step(s, 20.0, hot, 0.0)
	_check(_near(hot["gal"], LC.EMPTY_GAL, 0.01), "it stops at the hot tank's empty sensor")
	s = _tank("caustic", true, {"gal": 0.0, "source": "supply"})
	CT.step(s, 6.0, {}, 0.0)
	var before: float = s["temp"]
	CT.step(s, 60.0, {}, 0.0)
	_check(before < 90.0 and _near(s["temp"], 150.0, 0.5), "from the supply it's cold, and the heater warms it (%.0f F)" % s["temp"])
	s = _tank("caustic", true, {"high": false, "oz": 100.0, "mixed": 100.0, "doser": false, "low_at": 0.95})
	_check(CT.step(s, 10.0, {}, 0.0)["spilled"] and s["oz"] < 100.0, "overflowing washes chemical away")
	# the heater
	s = _tank("caustic", true, {"can_feel": false, "feels": false, "oz": 204.8, "mixed": 204.8})
	CT.step(s, 60.0, {}, 0.0)
	_check(s["temp"] <= 70.0 and "heater is off" in CT.hint(s) and "Feels" in CT.heat_text(s), "with no temperature meter the heater is only a switch: %s" % CT.hint(s))
	s["heat_on"] = true
	CT.step(s, 90.0, {}, 0.0)
	_check(s["temp"] > CT.TOO_HOT and "far too hot" in CT.hint(s), "left on, it goes far too hot (%.0f F)" % s["temp"])
	s = _tank("caustic", true, {"doser": false, "oz": 204.8, "mixed": 204.8})
	_check(CT.wants_loop(s), "a cold tank asks to go round, so its temperature can be read")
	s["temp"] = 148.0
	_check(not CT.wants_loop(s), "a warm one leaves the pathway free")
	_check(CT.parts_for(_tank("acid", true)).has("heater") and not _tank("acid", true)["heater"], "an acid tank can have a heater, but doesn't come with one")

## A meter only sees what flows past the spot it's in.
func _meters(CP) -> void:
	var s: Dictionary = CP.new_state(1, false)
	s["bypass"] = true
	for at in [["back", 0.1, true, true, false], ["out", 0.1, true, false, true], ["back", 0.9, false, true, false], ["out", 0.9, false, false, true]]:
		s["meters"] = [CP.new_meter("conductivity", at[0], at[1])]
		var sees := [CP.has_meter(s, "conductivity", "round"), CP.has_meter(s, "conductivity", "back"), CP.has_meter(s, "conductivity", "out")]
		_check(sees == [at[2], at[3], at[4]] and not CP.has_meter(s, "flow", at[0]), "a meter %d%% along the %s: a tank going round %s, coming back %s, going out %s" % [roundi(at[1] * 100.0), CP.PIPES[at[0]], sees[0], sees[1], sees[2]])
	_check("skid side" in CP.hint(s), "past the bypass it can't dose a tank, and the menu says so")
	var old := {"pathway": 1, "factory": false, "bypass": true, "meter": true}
	CP.bring_up_to_date(old)
	_check(CP.has_meter(old, "conductivity", "back") and CP.has_meter(old, "conductivity", "round") and not old.has("meter"), "a pathway saved with its one meter keeps it, on the return")
	var out := _tank("caustic", true, {"meters": "out", "gal": 80.0, "oz": 100.0})
	_check(CT.reading(out) > CT.strength(out), "on the outlet it reads high until the tank has mixed")

## Caustic coming back from a clean.
func _returns() -> void:
	var s := _tank("caustic", true, {"gal": 40.0, "oz": 102.4, "mixed": 102.4, "temp": 150.0})
	var back: float = CT.give_back(s, 20.0, 51.2, 140.0, true)
	_check(_near(back, 19.0, 0.01) and _near(CT.strength(s), 1.93, 0.05), "a meter on the return gets nearly all of it back (%.0f gal, now %.2f%%)" % [back, CT.strength(s)])
	s = _tank("caustic", true, {"gal": 40.0, "oz": 102.4, "mixed": 102.4})
	CT.give_back(s, 20.0, 51.2, 140.0, false)
	_check(CT.strength(s) < 1.8, "without one, less comes back and rinse water thins it (%.2f%%)" % CT.strength(s))
	s["gal"] = 95.0
	CT.give_back(s, 20.0, 51.2, 140.0, true)
	_check(_near(s["gal"], 100.0, 0.01), "a full tank takes only what fits")

func _go() -> void:
	await process_frame
	CT = load("res://scripts/automation/chem_tank.gd")
	LC = load("res://scripts/automation/level_control.gd")
	_mixing()
	_dosing()
	_water()
	_returns()

	var Gear = load("res://scripts/brewing/cellar_gear.gd")
	var DB = load("res://scripts/data/crafting_recipe_database.gd")
	var fm := root.get_node("FixtureMover")
	fm.supplies = {"set_out": true}                   # the gear list is this test's own: no supply rack in it
	var inv := root.get_node("CraftingInventory")
	var cs := root.get_node("CipSupplies")
	var works := root.get_node("TankAutomation")
	root.get_node("SaveSystem").active_slot = -1
	fm.gear = []
	var CP = load("res://scripts/automation/cip_pathway.gd")
	_meters(CP)
	for parts in [CT.PARTS, CP.PARTS, CP.METERS]:
		for part in parts:
			_check(DB.find_recipe("metal", parts[part]["item"]) != null, "the metal shop makes the %s" % parts[part]["name"])

	change_scene_to_file("res://scenes/main.tscn")
	await _frames(40)
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false
	root.get_node("EconomyManager").money = 5000.0

	# -- put one out, set it up in the menu
	var at := _free_spot(Gear, "caustic_tank_auto")
	var tank = Gear.put(self, "caustic_tank", at, false)
	var s: Dictionary = fm.gear[0][4]
	s["gal"] = 60.0
	tank.get_node("Interact").interact_from_manager()
	await _frames(2)
	var menu = current_scene.get_node_or_null("HotWaterTankMenu")
	_check(menu != null and paused and menu._pages[1].visible, "E opens the caustic tank's menu")
	var shelf: float = cs.caustic_oz
	menu._jugs[1].pressed.emit()
	_check(_near(s["oz"], 32.0, 0.01) and _near(cs.caustic_oz, shelf - 32.0, 0.01), "a jug goes in off the shelf")
	menu._from["hot"].pressed.emit()
	_check(s["source"] == "hot", "the water can come from the hot water tank")
	inv.add("dosing_pump")
	menu._pumps["diaphragm"].pressed.emit()
	_check(s["doser"] and inv.get_count("dosing_pump") == 0, "a dosing pump from the metal shop goes on")
	await _shot("caustic_by_hand")
	s["open"] = true
	menu._process(0.1)
	_check(s["starved"] and "waiting for water" in menu._hint.text, "with no hot water tank it says it's waiting")
	s["open"] = false
	menu._close()
	await _frames(2)

	# -- the ready-made ones, and saving
	tank.take_away()
	_check(inv.get_count("dosing_pump") == 1, "picking it up gives the pump back")
	await _frames(2)
	tank = Gear.put(self, "caustic_tank_auto", at, false)
	s = fm.gear[0][4]
	s["gal"] = 0.0
	works.share_out()
	works.run(fm.gear[0], 5.0)
	_check(not s["loops"] and s["gal"] > 0.0 and is_equal_approx(CT.pct_of(s["oz"], s["gal"]), s["target"]), "with no pathway built it can't go round, so it doses by the water that came in")
	_check(s["mixed"] < s["oz"] and "coming in" in CT.hint(s), "unmixed and unchecked, and it says so")
	s.merge({"gal": 0.0, "oz": 0.0, "mixed": 0.0}, true)
	var path = Gear.put(self, "cip_pathway", _free_spot(Gear, "cip_pathway"), false)
	inv.add("bypass_valve")
	path.get_node("Interact").interact_from_manager()
	await _frames(2)
	menu = current_scene.get_node("HotWaterTankMenu")
	menu._rows["bypass"].pressed.emit()
	for type in ["conductivity", "temperature"]:
		inv.add(CP.METERS[type]["item"])
		menu._add[type].pressed.emit()
	var fitted: Array = path.entry[4]["meters"]
	_check(fitted.size() == 2 and inv.get_count("flow_meter") == 0 and root.get_node("EconomyManager").money == 5000.0, "meters from the metal shop go on for free")
	menu._add["flow"].pressed.emit()
	_check(fitted.size() == 3 and root.get_node("EconomyManager").money == 5000.0 - CP.METERS["flow"]["buy"], "or are bought")
	# its two readings: how fast now, and how much so far
	s.merge({"gal": 80.0, "loop_on": true, "loops": true}, true)
	works.count_mixing(5.0)
	menu._refresh()
	_check("20 gal/min now" in menu._flow.text and "100 gal so far" in menu._flow.text, "the flow meter shows both: %s" % menu._flow.text)
	await _shot("flow_meter")
	menu._count.get_child(1).pressed.emit()
	_check(fitted[2]["seen"] == 0.0, "and the count resets")
	menu._pipes["out"].pressed.emit()
	menu._along.value = 0.4
	_check(fitted[2]["pipe"] == "out" and _near(fitted[2]["at"], 0.4, 0.001) and "runs dry" in menu._use.text, "the picked meter moves with the buttons and slider")
	var Art = load("res://scripts/automation/hot_water_tank_art.gd")
	var drag := InputEventMouseButton.new()
	drag.button_index = MOUSE_BUTTON_LEFT
	drag.pressed = true
	drag.position = menu._art.position + Art.meter_spot(fitted[2]) * menu.zoom
	menu._on_view_input(drag)
	var move := InputEventMouseMotion.new()
	move.position = menu._art.position + Art.meter_spot(CP.new_meter("flow", "back", 0.95)) * menu.zoom
	menu._on_view_input(move)
	_check(menu._picked == 2 and fitted[2]["pipe"] == "back" and _near(fitted[2]["at"], 0.95, 0.02), "or gets dragged to the other pipe")
	drag.pressed = false
	menu._on_view_input(drag)
	menu._off.pressed.emit()
	_check(fitted.size() == 2 and inv.get_count("flow_meter") == 1, "and comes off again")
	_check(path.entry[4]["bypass"] and "caustic tank" in menu._rule.text, "a pathway takes a bypass and meters, and lists its tanks")
	await _shot("pathway_menu")
	menu._close()
	await _frames(2)
	works.share_out()
	s.merge({"gal": 80.0, "rate": 8.0, "temp": 150.0, "oz": 0.0, "mixed": 0.0}, true)
	cs.caustic_oz = 640.0
	works.run(fm.gear[0], 60.0)
	_check(_near(CT.strength(s), 2.0, 0.1) and _near(cs.caustic_oz, 640.0 - float(s["oz"]), 0.1), "on a pathway the ready-made one doses itself off the shelf (%.2f%%)" % CT.strength(s))
	fm.load_save_data(JSON.parse_string(JSON.stringify(fm.get_save_data())))
	_check(_near(fm.gear[0][4]["oz"], s["oz"], 0.01) and fm.gear[0][4]["chem"] == "caustic", "and is in the save")
	s = fm.gear[0][4]
	tank.entry = fm.gear[0]
	tank.get_node("Works").state = s
	if OS.get_cmdline_user_args().size() > 0:
		tank.get_node("Interact").interact_from_manager()
		await _shot("caustic_ready_made")
		current_scene.get_node("HotWaterTankMenu")._show_page(0)
		await _shot("caustic_water_page")
		current_scene.get_node("HotWaterTankMenu")._close()
		await _frames(2)
	var acid = Gear.put(self, "acid_tank_auto", _free_spot(Gear, "acid_tank_auto"), false)
	acid.entry[4].merge({"gal": 60.0, "oz": 76.8, "mixed": 76.8, "valve": false}, true)
	await _pathways(Gear, works, cs, s, acid.entry[4])
	_check(works.chem_tank("acid") == acid.entry[4] and works.water_tank(false).is_empty() and works.water_tank(true).is_empty(), "nobody takes chemicals for water")
	if OS.get_cmdline_user_args().size() > 0:
		(get_first_node_in_group("player") as Node2D).global_position = at + Vector2(0, 80)
		await _frames(60)
		await _shot("chem_floor")
	s["valve"] = false
	await _clean(s, acid.entry[4], cs)
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

## Cleans a fermentor with mixed caustic, then takes its beer stone off with the acid.
func _clean(caustic: Dictionary, acid: Dictionary, cs: Node) -> void:
	var fv = get_first_node_in_group("fermentor_tanks")
	var works := root.get_node("TankAutomation")
	fv.beer_stone = 0.3
	fv.is_clean = false
	root.get_node("CipSupplies").active_cips.clear()
	for c in get_nodes_in_group("cip_pump"):
		c.global_position = fv.global_position + Vector2(-40, 40)
	works.pathway(1)["hose_on"] = {"out": "t%d" % fv.tank_id, "back": "t%d" % fv.tank_id}
	var p = load("res://scripts/brewing/cip_popup.gd").new()
	root.add_child(p)
	p.open_for_tank(fv)
	p.set_process(false)
	_check(p._path == 1, "a free pathway is picked before the pump cart")
	p._from_caustic = true
	p._water_on = true
	p._show_stage()
	var had: float = caustic["gal"]
	var shelf: float = cs.caustic_oz
	p._process(1.0)
	p._process(1.0)
	p._process(1.0)
	_check(p._water_gal > 10.0 and _near(caustic["gal"], had - p._water_gal, 0.01), "a clean fills with mixed caustic (%.0f gal)" % p._water_gal)
	await _shot("clean_fill")
	p._water_on = false
	p._caustic_pct = _premix_pct(p)
	p._caustic_dosed = true
	p._stage = p.Stage.CAUSTIC
	p._show_stage()
	_check(_near(p._caustic_pct, 2.0, 0.1) and _near(p._temp_f, 150.0, 5.0) and p._caustic_oz_poured == 0.0 and cs.caustic_oz == shelf, "at the tank's own strength and heat, with nothing more off the shelf")
	await _shot("clean_caustic")
	# meters on the pathway: a flow meter stops the fill, a turbidity meter ends the rinse
	var CP = load("res://scripts/automation/cip_pathway.gd")
	var meters: Array = works.pathway(1)["meters"]
	meters.append(CP.new_meter("flow", "out", 0.4))
	caustic["gal"] = 90.0
	p._stage = p.Stage.FILL
	p._water_gal = p._fill_target - 1.0
	p._water_on = true
	p._show_stage()
	p._process(1.0)
	_check(meters.back()["seen"] > 0.0, "the flow meter counted that fill (%.1f gal)" % meters.back()["seen"])
	_check(not p._water_on and p._flow_stopped and p._water_gal >= p._fill_target, "a flow meter on the outlet stops the fill at the right amount (%.0f gal)" % p._water_gal)
	await _shot("clean_flow_meter")
	meters.pop_back()
	caustic["gal"] = LC.EMPTY_GAL + 1.0
	p._stage = p.Stage.FILL
	p._water_on = true
	p._show_stage()
	p._process(1.0)
	_check(not p._water_on, "when the caustic tank runs out the fill stops, it isn't thinned")
	fv.start_cip_caustic(30, p._collect_inputs())
	for type in ["temperature", "flow", "turbidity"]:
		meters.append(CP.new_meter(type, "back", 0.9))
	var cip: Dictionary = cs.active_cips.values()[0]
	works._count_cleans(cip["start_gm"] + 10.0, cip["end_gm"] + 500.0)
	var pumped: float = meters[meters.size() - 2]["seen"]
	_check(pumped > 100.0 and _near(pumped, float(cip["gpm"]) * 20.0, 0.1), "a clean's flow counts up to its end and no further (%.0f gal)" % pumped)
	var back: String = p._coming_back("caustic_running")
	_check("% caustic" in back and "°F" in back and "gal/min" in back and "cloudy" in back, "the meters on the return show the clean: %s" % back)
	_check(works.clean_on(1) == fv.get_display_name() and get_first_node_in_group("cip_pump").bound_tank_id() == -1, "the clean has the pathway, and the cart stays free")
	await _frames(3)
	await _shot("clean_running")
	p._did_caustic = true
	p._stage = p.Stage.RINSE
	p._show_stage()
	await _shot("clean_return")
	had = caustic["gal"]
	p._rinse({}, 15.0)
	_check(p._did_rinse and _near(caustic["gal"], had + p._water_gal * 0.95, 0.01), "the used caustic goes back to its tank (%.0f gal)" % p._went_back)
	fv.cip_phase = "idle"
	fv.cip_inputs = {}
	fv._sync_cip_registry()
	p._stage = p.Stage.SANI
	p._show_stage()
	await _shot("clean_acid")
	had = acid["gal"]
	p._acid_wash(CT.draw(acid, p._fill_target)["oz"], p._fill_target)
	_check(fv.beer_stone < 0.01 and acid["gal"] < had, "an acid wash takes the beer stone off")
	fv.beer_stone = 0.3
	p._acid_wash(p._fill_target * CT.OZ_PER_GAL_PCT * 0.5, p._fill_target)
	_check(_near(fv.beer_stone, 0.15, 0.001), "half-strength acid takes half of it")
	p._close()
	if OS.get_cmdline_user_args().size() > 0:
		fv.start_cip_caustic(300, {"path": 1, "sprayball": "static", "required_minutes": 300})
		paused = false
		await _frames(120)
		await _shot("clean_floor")
		fv.cip_phase = "idle"
		fv.cip_inputs = {}
		fv._sync_cip_registry()
	fv.beer_stone = 0.0
	fv.is_clean = false
	fv.apply_cip({"cleanliness": 1.0, "infection_chance": 0.0, "band": "proper"})
	_check(_near(fv.beer_stone, 0.02, 0.001), "and each batch leaves a little more")

## One job each: tanks sharing a pathway take turns, a clean stops them all, and a second
## pathway lets both run.
func _pathways(Gear, works: Node, cs: Node, caustic: Dictionary, acid: Dictionary) -> void:
	var was := [caustic.duplicate(), acid.duplicate()]
	caustic["mixed"] = 0.0
	acid["mixed"] = 0.0
	works.share_out()
	_check(caustic["loops"] != acid["loops"], "two tanks on one pathway: one goes round at a time")
	_check("waits its turn" in CT.hint(acid if caustic["loops"] else caustic), "and the other says it's waiting: %s" % CT.hint(acid if caustic["loops"] else caustic))
	for i in 6:
		works.share_out()
		for g in root.get_node("FixtureMover").gear:
			works.run(g, 10.0)
	_check(_near(caustic["mixed"], caustic["oz"], 2.0) and _near(acid["mixed"], acid["oz"], 2.0), "both get their turn")
	cs.set_cip_status(77, "FV 77", "caustic_running", 0.0, 10.0, 1)
	works.share_out()
	_check(not caustic["loops"] and not acid["loops"] and "cleaning FV 77" in CT.hint(caustic) and works.free_pathways().is_empty(), "a clean has the pathway to itself")
	_check(works.chem_tank("acid", 0).is_empty(), "even the pump cart can't hook on to its tanks")
	var second = Gear.put(self, "cip_pathway_auto", _free_spot(Gear, "cip_pathway"), true)
	_check(second.entry[4]["pathway"] == 2 and works.free_pathways() == [2], "a second pathway is free for another clean")
	acid["path"] = 2
	works.share_out()
	_check(acid["loops"] and works.chem_tank("acid", 2) == acid and works.chem_tank("acid", 1).is_empty(), "and its tanks work while the first one cleans")
	if OS.get_cmdline_user_args().size() > 0:
		await _frames(30)
		await _shot("pathways_floor")
	var piece = Gear.pathway_piece(self, 1)
	_check(piece.busy_reason() != "" and second.busy_reason() == "", "a pathway can't be picked up in the middle of a clean")
	cs.clear_cip_status(77)
	second.take_away()
	await _frames(2)
	caustic.merge(was[0], true)
	acid.merge(was[1], true)
	works.share_out()

func _premix_pct(p) -> float:
	return p._premix_oz / (p._water_gal * CT.OZ_PER_GAL_PCT)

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
