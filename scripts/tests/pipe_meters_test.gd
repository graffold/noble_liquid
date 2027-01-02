# pipe_meters_test.gd — what's inside a pipe and the meters on pipes and tanks
# (scripts/automation/pipe_meters.gd).
# Run: godot --headless --path . --script res://scripts/tests/pipe_meters_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0
var H
var M

func _initialize() -> void:
	_go.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String, at: Vector2, zoom := 3.0) -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or DisplayServer.get_name() == "headless":
		return
	var cam := Camera2D.new()
	current_scene.add_child(cam)
	cam.global_position = at
	cam.zoom = Vector2(zoom, zoom)
	cam.make_current()
	await _frames(40)
	root.get_texture().get_image().save_png("%s/%s.png" % [args[0], name])
	cam.queue_free()

func _go() -> void:
	await process_frame
	H = load("res://scripts/brewing/hard_pipe.gd")
	M = load("res://scripts/automation/pipe_meters.gd")
	var Router = load("res://scripts/brewing/header_router.gd")
	var Editor = load("res://scripts/brewing/pipe_editor.gd")
	var em := root.get_node("EconomyManager")
	var inv := root.get_node("CraftingInventory")
	var tm := root.get_node("TimeManager")
	root.get_node("SaveSystem").active_slot = -1
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(40)
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false
	em.money = 20000.0
	tm.spend_minutes(1.0)
	tm.set_process(false)

	var tanks: Array = get_nodes_in_group("fermentor_tanks").filter(func(t: Node) -> bool: return Router.join_blocker(Router.default_valve(t)) == "")
	tanks.sort_custom(func(x: Node2D, y: Node2D) -> bool: return x.global_position.x < y.global_position.x)
	tanks = tanks.slice(0, 3)
	Router.build(Router.plan(tanks.map(func(t: Node) -> Node: return Router.default_valve(t))), current_scene)
	await _frames(5)
	var line: Array = _line_on(tanks[0])
	var run: Node = line.filter(func(p: Node) -> bool: return Editor.is_run_pipe(p) and p.global_position.x < tanks[1].global_position.x and p.global_position.x > tanks[0].global_position.x)[0]
	var far: Node = line.filter(func(p: Node) -> bool: return Editor.is_run_pipe(p) and p.global_position.x > tanks[1].global_position.x and p.global_position.x < tanks[2].global_position.x)[0]

	# -- fitting
	inv.counts["conductivity_meter"] = 1
	var had: float = em.money
	_check(M.fit(run, "conductivity")["ok"] and em.money == had, "one on the shelf goes on")
	_check(M.fit(run, "flow")["ok"] and em.money == had - 140.0, "with none, it's bought")
	_check(not M.fit(run, "flow")["ok"] and not M.can_fit(run, "level"), "one of each kind, and no level sensor on a pipe")
	_check(line.all(func(p: Node) -> bool: return not p._is_valve_part() or not M.can_fit(p, "flow")), "and none on a valve")
	_check(is_nan(M.reading(run, "conductivity")) and M.text(run, "conductivity") == "nothing to read", "an empty pipe has nothing to read")

	# -- beer goes through
	tanks[0].batch_data = {"recipe_name": "Test"}
	tanks[0].state = 5
	tanks[0].current_bbl = tanks[0].capacity_bbl * 0.5
	tanks[0].current_temp_f = 36.0
	H.open_way(H.way(tanks[0], tanks[1]))
	M.fit(run, "temperature")
	M.fit(far, "flow")
	H.beer_from(tanks[0], tanks[1], 200.0)
	_check(M.inside(run)["what"] == "beer" and absf(M.reading(run, "conductivity") - 1.9) < 0.01, "the pipe is full of beer: %s" % M.text(run, "conductivity"))
	_check(absf(M.reading(run, "temperature") - 36.0) < 0.5, "as cold as the tank")
	_check(M.reading(run, "flow") == 200.0 and M.reading(far, "flow") == 0.0, "the flow meter counted it. The one off the way didn't")
	_check(M.inside(far)["what"] == "beer", "though beer stands there as well")
	tm.spend_minutes(300.0)
	_check(absf(M.reading(run, "temperature") - 68.0) < 1.0, "left standing it takes on the room's warmth")

	# -- a wash
	H.weld(line)
	for p in line:
		p.soil = true
	H.set_open(far if far._is_valve_part() else line.filter(func(p: Node) -> bool: return H.tank_on(p) == tanks[2])[0], false)
	for t in [tanks[0], tanks[1]]:
		H.set_open(line.filter(func(p: Node) -> bool: return H.tank_on(p) == t)[0], false)
	_check(H.clean(line)["ok"] and M.reading(run, "conductivity") > 50.0, "caustic shows at once: %s" % M.text(run, "conductivity"))
	tm.spend_minutes(H.CLEAN_MINUTES + 1.0)
	_check(M.inside(run)["what"] == "water" and M.reading(run, "conductivity") < 1.0, "and rinse water after it")

	# -- a cut keeps them
	var put: Dictionary = Editor.insert_on_pipe(run, run.global_position, "butterfly_valve")
	await _frames(4)
	var all: Array = H.neighbours(put["part"]).filter(func(p: Node) -> bool: return not p.meters.is_empty())
	_check(all.size() == 1 and all[0].meters.size() == 3 and all[0].get_node("Meters").get_child_count() == 3, "cut a valve into the pipe and they stay on it")
	var joined: Node = Editor.remove_part(put["part"])["part"]
	await _frames(4)
	_check(joined.meters.size() == 3 and M.reading(joined, "flow") > 200.0, "take it out and they're on the whole pipe again, still counting")
	var copy: Node = joined.get_script().new()
	current_scene.add_child(copy)
	copy.load_save_data(JSON.parse_string(JSON.stringify(joined.get_save_data())))
	_check(copy.meters.size() == 3 and M.text(copy, "conductivity") == M.text(joined, "conductivity"), "a save keeps the meters and what's in the pipe")
	copy.queue_free()

	# -- on a tank
	M.fit(tanks[0], "level")
	M.fit(tanks[0], "turbidity")
	_check(not M.can_fit(tanks[0], "flow"), "a tank has no flow to count")
	_check(absf(M.reading(tanks[0], "level") - 0.5) < 0.01, M.text(tanks[0], "level"))
	var clear: float = M.reading(tanks[0], "turbidity")
	tanks[0].state = 1
	_check(M.reading(tanks[0], "turbidity") > 0.9 and clear < 0.9, "yeast makes it cloudy while it ferments (%s)" % M.text(tanks[0], "turbidity"))
	_check(JSON.parse_string(JSON.stringify(tanks[0].get_save_data()))["meters"].size() == 2, "saved with the tank")

	# -- plumbing mode
	var pm = load("res://scripts/ui/plumbing_mode.gd").open(self, tanks[0])
	await _frames(3)
	_check(pm._meter_btn.visible, "one tank picked: its meters")
	pm._open_tank_menu()
	_check(pm._menu.item_count == 5, "its menu: %s" % ", ".join(range(pm._menu.item_count).map(func(i: int) -> String: return pm._menu.get_item_text(i))))
	pm._on_menu(4)
	_check(tanks[0].meters.size() == 3, "fits one")
	await _shot("meters_tank", joined.global_position)
	pm._menu.hide()
	pm._open_part_menu(joined, joined.global_position, Vector2(700, 60))
	await _frames(2)
	_check(pm._menu.position.y + pm._menu.size.y <= 720, "the longest menu fits the screen (%d px tall)" % pm._menu.size.y)
	await _shot("meters_menu", joined.global_position)
	pm._menu.hide()
	pm.close()
	await _shot("meters_floor", joined.global_position, 5.0)
	had = inv.get_count("conductivity_meter")
	M.take_off(joined, "conductivity")
	_check(inv.get_count("conductivity_meter") == had + 1 and joined.meters.size() == 2, "off again, it's back on the shelf")
	print("pipe_meters_test: %s" % ("PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(mini(_fails, 1))

func _line_on(tank: Node) -> Array:
	return H.line_of(get_nodes_in_group("connectable_parts").filter(func(p: Node) -> bool: return not p.is_queued_for_deletion() and H.tank_on(p) == tank)[0])
