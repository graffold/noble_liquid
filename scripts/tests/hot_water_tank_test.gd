# hot_water_tank_test.gd — the self-filling hot water tank (scripts/automation/): the rule
# keeps it topped up, bad set-ups go wrong the way hint() says, parts are fitted, bought and
# given back, it runs on the game clock, saves, and the menu works.
# Run: godot --headless --path . --script res://scripts/tests/hot_water_tank_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0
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

## A tank with every part, then `change`d, run for `minutes` with the water running out.
func _ran(change: Dictionary, minutes := 60.0) -> Dictionary:
	var s: Dictionary = LC.new_state(true)
	s["empty"] = false
	s.merge(change, true)
	s["draining"] = true
	s["spilled"] = LC.step(s, minutes)
	return s

func _rules() -> void:
	var s: Dictionary = LC.new_state(true)
	LC.step(s, 60.0)
	_check(not s["open"] and s["gal"] >= 85.0 and s["gal"] < 87.0, "fills to the high sensor and stops (%.1f gal)" % s["gal"])
	s["draining"] = true
	var lowest := 100.0
	var highest := 0.0
	for i in 600:
		LC.step(s, 0.1)
		lowest = minf(lowest, s["gal"])
		highest = maxf(highest, s["gal"])
	_check(lowest > 20.0 and lowest < 30.0 and highest < 87.0, "keeps between the sensors with water running out (%.1f to %.1f)" % [lowest, highest])
	_check(LC.hint(s) == "", "and has nothing to complain about: '%s'" % LC.hint(s))
	s = _ran({"radar": true, "low": false, "high": false, "start_at": 0.5, "stop_at": 0.7}, 200.0)
	_check(s["gal"] > 40.0 and s["gal"] < 75.0 and LC.hint(s) == "", "the radar does the same with two numbers (%.1f gal)" % s["gal"])

	s = _ran({"low_at": 0.50, "high_at": 0.52})
	_check(s["clicks"] > LC.CLICKY and "clicking" in LC.hint(s), "sensors almost together: the valve clicks (%.1f)" % s["clicks"])
	s = _ran({"low_at": 0.03})
	_check("ran dry" in LC.hint(s), "low sensor at the bottom: it runs dry")
	s = LC.new_state(true)
	s["high"] = false
	_check(LC.step(s, 60.0) and s["gal"] == 100.0 and "overflowing" in LC.hint(s), "no high sensor: it overflows")
	_check(not LC.step(s, 60.0), "one overflow is one puddle")
	s = _ran({"low": false})
	_check(s["gal"] == 0.0 and "open" in LC.hint(s), "no low sensor: nothing opens the valve")
	s = _ran({"low": false, "empty": true})
	_check(s["gal"] > 0.0 and s["gal"] <= LC.EMPTY_GAL and not s["draining"] and LC.usable(s) == 0.0, "the empty sensor stops the water in time (%.1f gal left)" % s["gal"])
	s = _ran({"low_at": 0.03, "empty": true})
	_check("empty sensor had to" in LC.hint(s), "and says the refill came too late")
	s = _ran({"box": false})
	_check(not s["open"], "no control box: nothing happens by itself")

func _go() -> void:
	await process_frame
	LC = load("res://scripts/automation/level_control.gd")
	_rules()

	var Gear = load("res://scripts/brewing/cellar_gear.gd")
	var DB = load("res://scripts/data/crafting_recipe_database.gd")
	var fm := root.get_node("FixtureMover")
	fm.supplies = {"set_out": true}                   # the gear list is this test's own: no supply rack in it
	var em := root.get_node("EconomyManager")
	var inv := root.get_node("CraftingInventory")
	var tm := root.get_node("TimeManager")
	root.get_node("SaveSystem").active_slot = -1
	fm.gear = []
	for part in LC.PARTS:
		_check(DB.find_recipe("metal", LC.PARTS[part]["item"]) != null, "the metal shop makes the %s" % LC.PARTS[part]["name"])
	_check(inv.get_count("contact_level_sensor") == 2 and inv.get_count("auto_valve") == 1 and inv.get_count("control_box") == 1, "a new game has the parts for one tank")

	change_scene_to_file("res://scenes/main.tscn")
	await _frames(40)
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false
	em.money = 2000.0

	# -- put an empty one out, fit it in the menu
	var at := _free_spot(Gear, "hot_water_tank")
	var tank = Gear.put(self, "hot_water_tank", at, false)
	var s: Dictionary = fm.gear[0][4]
	await _frames(3)
	var where: Vector2 = tank.global_position
	tank.get_node("Interact").interact_from_manager()
	await _frames(2)
	var menu = current_scene.get_node_or_null("HotWaterTankMenu")
	_check(menu != null and paused, "E opens the set-up menu and the game waits")
	for part in ["low", "high", "valve", "box"]:
		menu._rows[part].pressed.emit()
	_check(LC.is_auto(s) and inv.get_count("contact_level_sensor") == 0 and em.money == 2000.0, "the starter parts go on for nothing")
	menu._rows["radar"].pressed.emit()
	_check(s["radar"] and is_equal_approx(em.money, 2000.0 - LC.PARTS["radar"]["buy"]), "a part you don't have can be bought")
	menu._rows["radar"].pressed.emit()
	_check(not s["radar"] and inv.get_count("radar_level_sensor") == 1, "and taken off again")
	var Art = load("res://scripts/automation/hot_water_tank_art.gd")
	_check(is_equal_approx(Art.height_at(Art.sensor_spot(0.42).y), 0.42), "a dragged sensor stays under the pointer")
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = menu._art.position + Art.sensor_spot(s["high_at"]) * menu.zoom
	menu._on_view_input(press)
	var move := InputEventMouseMotion.new()
	move.position = menu._art.position + Art.sensor_spot(0.60) * menu.zoom
	menu._on_view_input(move)
	press.pressed = false
	menu._on_view_input(press)
	_check(is_equal_approx(s["high_at"], 0.60) and is_equal_approx(menu._sliders["high"]["slider"].value, 0.60), "dragging moves the high sensor and its slider")
	s["gal"] = 55.0
	if OS.get_cmdline_user_args().size() > 0:
		await _shot("menu_built")
		s["high_at"] = 0.34
		s["draining"] = true
		s["clicks"] = 9.0
		await _shot("menu_clicking")
		s["high_at"] = 0.60
		s["draining"] = false
	menu._close()
	await _frames(2)
	_check(not paused, "closing it lets the game go on")

	# -- on the game clock
	s["gal"] = 10.0
	await _frames(2)
	tm.spend_minutes(30.0)
	await _frames(3)
	_check(s["gal"] > 58.0 and not s["open"], "it fills while the clock runs (%.1f gal)" % s["gal"])

	# -- an overflow leaves water on the floor
	var messes: int = get_nodes_in_group("messes").size()
	s["high"] = false
	s["low_at"] = 0.95
	tm.spend_minutes(30.0)
	await _frames(3)
	_check(get_nodes_in_group("messes").size() == messes + 1, "an overflow leaves one puddle")
	s["high"] = true
	s["low_at"] = 0.30

	# -- save, then pick up and put down
	var data = JSON.parse_string(JSON.stringify(fm.get_save_data()))
	fm.load_save_data(data)
	_check(is_equal_approx(fm.gear[0][4]["high_at"], 0.60) and fm.gear[0][4]["box"], "the set-up is in the save")
	tank.take_away()
	_check(inv.get_count("contact_level_sensor") == 2 and inv.get_count("control_box") == 1, "picking it up gives the parts back")
	await _frames(2)
	tank = Gear.put(self, "hot_water_tank", where, true)
	s = fm.gear[0][4]
	_check(LC.is_auto(s) and is_equal_approx(s["high_at"], 0.60) and inv.get_count("control_box") == 0, "put down again, it's fitted the way it was")
	var at2 := _free_spot(Gear, "hot_water_tank_auto")
	var ready_made = Gear.put(self, "hot_water_tank_auto", at2, false)
	var f: Dictionary = fm.gear[1][4]
	_check(LC.is_auto(f) and f["factory"], "the ready-made one works out of the box")
	ready_made.take_away()
	_check(inv.get_count("contact_level_sensor") == 0, "and its parts can't be stripped for free")

	# -- the cold one, and a save from before the empty sensor
	var cold = Gear.put(self, "cold_water_tank_auto", at2, false)
	_check(cold.entry[4]["cold"] and cold.entry[4]["empty"] and not s["cold"], "a cold water tank knows it's cold")
	var works := root.get_node("TankAutomation")
	s["gal"] = 40.0
	_check(is_same(works.water_tank(true), cold.entry[4]) and is_same(works.water_tank(false), s), "cleaning finds the right tank for hot and for cold")
	cold.take_away()
	await _frames(2)
	var old: Dictionary = LC.new_state(true)
	old.erase("empty")
	old.erase("cold")
	old["gal"] = 33.0
	fm.gear.append(["hot_water_tank_auto", at2.x, at2.y, false, old])
	works.run(fm.gear[-1], 1.0)
	var back = Gear._spawn(self, fm.gear[-1])
	_check(old["empty"] and not old["cold"] and old["low"], "an older save's tank gets the newer parts")
	back.take_away()
	await _frames(2)
	if OS.get_cmdline_user_args().size() > 0:
		cold = Gear.put(self, "cold_water_tank_auto", at2, false)
		await create_timer(4.0).timeout          # the overflow's toast goes
		cold.get_node("Interact").interact_from_manager()
		await _frames(2)
		await _shot("cold_menu")
		current_scene.get_node("HotWaterTankMenu")._close()
		var pl := get_first_node_in_group("player") as Node2D
		pl.global_position = where + Vector2(0, 60)
		await _frames(60)
		await _shot("floor")
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

func _free_spot(Gear, id: String) -> Vector2:
	for y in range(560, 1150, 20):
		for x in range(140, 900, 20):
			if Gear.blocked(self, id, Vector2(x, y), false) == "" and Gear.blocked(self, id, Vector2(x, y + 50), false) == "":
				return Vector2(x, y)
	return Vector2.INF

func _shot(n: String) -> void:
	await _frames(8)
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(n + ".png"))
