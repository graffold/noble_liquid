# hard_pipe_test.gd — welded pipe (scripts/brewing/hard_pipe.gd): welding a laid header, cutting
# into it, automatic valves, the way from tank to tank, and pipe CIP with its dead legs.
# Run: godot --headless --path . --script res://scripts/tests/hard_pipe_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0
var H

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
	await _frames(50)
	root.get_texture().get_image().save_png("%s/%s.png" % [args[0], name])
	cam.queue_free()

func _go() -> void:
	await process_frame
	H = load("res://scripts/brewing/hard_pipe.gd")
	var Router = load("res://scripts/brewing/header_router.gd")
	var Editor = load("res://scripts/brewing/pipe_editor.gd")
	var em := root.get_node("EconomyManager")
	var inv := root.get_node("CraftingInventory")
	var stock := root.get_node("PartsInventory")
	var tm := root.get_node("TimeManager")
	var cs := root.get_node("CipSupplies")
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
	tm.set_process(false)                      # only the clock this test moves

	# -- a header on three tanks, laid the usual way
	var tanks: Array = get_nodes_in_group("fermentor_tanks").filter(func(t: Node) -> bool: return Router.join_blocker(Router.default_valve(t)) == "")
	tanks.sort_custom(func(x: Node2D, y: Node2D) -> bool: return x.global_position.x < y.global_position.x)
	tanks = tanks.slice(0, 3)
	var plan: Dictionary = Router.plan(tanks.map(func(t: Node) -> Node: return Router.default_valve(t)))
	_check(tanks.size() == 3 and plan["ok"], "three fermentors can be joined: %s" % plan["msg"])
	Router.build(plan, current_scene)
	await _frames(5)
	var line: Array = _line_on(tanks[0])
	_check(line.size() > 8 and H.tanks_on(line).size() == 3, "%d parts make one line, on all three" % line.size())

	# -- welding
	inv.counts["welding_rod"] = 2
	var n: int = H.joints(line)
	var bill: Dictionary = H.bill(n)
	var had: float = em.money
	var before: float = cs.now_gm()
	_check(n == line.size() - 1 + 3 and bill["short"] == bill["rods"] - 2, "its joints, and one at each tank: %s" % H.bill_text(bill))
	_check(H.weld(line)["ok"] and line.all(func(p: Node) -> bool: return p.welded), "welded, all of it")
	_check(em.money == had - bill["cost"] and inv.get_count("welding_rod") == 0 and absf(cs.now_gm() - before - bill["minutes"]) < 0.1, "for the rods on hand, $%d more and %d min (took $%s, %s min, %d rods left)" % [bill["cost"], bill["minutes"], had - em.money, cs.now_gm() - before, inv.get_count("welding_rod")])
	_check(not H.weld(line)["ok"], "there's nothing left to weld")
	await _shot("welded", (tanks[0].global_position + tanks[1].global_position) * 0.5 + Vector2(0, 60))

	# -- cutting into it
	var t_parts: Array = line.filter(func(p: Node) -> bool: return p.part_key == "t_fitting")
	t_parts.sort_custom(func(x: Node2D, y: Node2D) -> bool: return x.global_position.x < y.global_position.x)
	var run: Node = H.neighbours(t_parts[1]).filter(func(p: Node) -> bool: return Editor.is_run_pipe(p) and p.global_position.x > t_parts[1].global_position.x)[0]
	before = cs.now_gm()
	var put: Dictionary = Editor.insert_on_pipe(run, run.global_position, "butterfly_valve")
	await _frames(4)
	var mid: Node = put["part"]
	_check(put["ok"] and mid.welded and H.neighbours(mid).all(func(p: Node) -> bool: return p.welded) and cs.now_gm() > before, "a valve cut in is welded in, and that takes time")
	var dirty: int = stock.get_dirty_count("butterfly_valve")
	var floor_n: int = stock.get_floor_count("butterfly_valve")
	_check(Editor.remove_part(mid)["ok"] and stock.get_dirty_count("butterfly_valve") == dirty and stock.get_floor_count("butterfly_valve") == floor_n - 1, "cut out again it's scrap, not one for the sink")
	await _frames(4)
	line = _line_on(tanks[0])
	_check(line.all(func(p: Node) -> bool: return p.welded), "and the pipe is one welded run again")
	run = H.neighbours(t_parts[1]).filter(func(p: Node) -> bool: return Editor.is_run_pipe(p) and p.global_position.x > t_parts[1].global_position.x)[0]
	mid = Editor.insert_on_pipe(run, run.global_position, "butterfly_valve")["part"]
	await _frames(4)
	line = _line_on(tanks[0])

	# -- automatic valves, and the way from tank to tank
	inv.counts["auto_valve"] = 1
	had = em.money
	_check(H.fit_auto(mid)["ok"] and mid.auto and em.money == had and inv.get_count("auto_valve") == 0, "an automatic valve on hand goes on")
	var way: Array = H.way(tanks[0], tanks[1])
	_check(H.tank_on(way[0]) == tanks[0] and H.tank_on(way[-1]) == tanks[1] and not way.has(mid), "the way from the first to the second")
	var wrong: Array = H.valves_wrong(way)
	var drop3: Node = line.filter(func(p: Node) -> bool: return H.tank_on(p) == tanks[2])[0]
	_check(wrong.size() == 2 and wrong.all(func(w: Array) -> bool: return not w[1]), "two valves lead off it: the one between and the third tank's")
	before = cs.now_gm()
	H.open_way(way)
	_check(not mid.is_open and not drop3.is_open and H.valves_wrong(way).is_empty(), "opening the way shuts them")
	_check(absf(cs.now_gm() - before - 1.0) < 0.05, "only the hand valve takes a minute")
	await _shot("automatic", mid.global_position, 5.0)

	# -- beer leaves it dirty
	_check(not line.any(H.is_dirty) and not H.beer_from(tanks[0], tanks[1]), "the first beer goes through clean pipe")
	_check(way.all(H.is_dirty) and not H.is_dirty(drop3), "and leaves it dirty, as far as the shut valve")
	_check(H.beer_from(tanks[0], tanks[1]), "the next picks that up")

	# -- pipe CIP by itself, from one line end to the other
	for p in line:
		p.soil = true
	H.set_open(line.filter(func(p: Node) -> bool: return H.tank_on(p) == tanks[0])[0], false)
	H.set_open(line.filter(func(p: Node) -> bool: return H.tank_on(p) == tanks[1])[0], false)
	_check(H.washed_by(line).is_empty(), "with the middle valve shut, neither half has a way in and a way out")
	_check("way out" in H.clean(line)["msg"], "so it can't be washed: %s" % H.clean(line)["msg"])
	H.set_open(mid, true)
	_check(H.dead_legs(line).is_empty(), "opened, the wash goes from end to end. The shut tank valves sit right on the flow")
	var oz: float = cs.caustic_oz
	var res: Dictionary = H.clean(line)
	_check(res["ok"] and cs.caustic_oz < oz and cs.has_running_cip(), res["msg"])
	_check(line.all(H.being_cleaned) and not H.open_way(way)["ok"], "no beer goes through while it runs")
	tm.spend_minutes(H.CLEAN_MINUTES + 1.0)
	_check(not line.any(H.is_dirty), "clean when it's over")
	H.finish_cleans()
	_check(not cs.has_running_cip(), "and the pump cart is free again")

	# -- a dead leg: past the shut middle valve there's no way out
	for p in line:
		p.soil = true
		p.clean_at = 0.0
	var drop1: Node = line.filter(func(p: Node) -> bool: return H.tank_on(p) == tanks[0])[0]
	H.set_open(drop1, true)
	H.set_open(mid, false)
	var legs: Array = H.dead_legs(line)
	_check(legs.size() > 2 and legs.has(drop3) and legs.has(mid) and not legs.has(drop1), "%d parts to the shut valve and past it are a dead leg" % legs.size())
	_check("dead leg" in H.clean(line)["msg"], "and it says so")
	tm.spend_minutes(H.CLEAN_MINUTES + 1.0)
	H.finish_cleans()
	_check(line.filter(H.is_dirty) == legs, "they stay dirty, the rest is clean")
	_check("only dead legs" in H.clean(line)["msg"], "washing again doesn't help")
	H.set_open(mid, true)
	H.clean(line)
	tm.spend_minutes(H.CLEAN_MINUTES + 1.0)
	H.finish_cleans()
	_check(not line.any(H.is_dirty), "open the valve and a wash gets there")
	H.set_open(drop1, false)
	var end: Node = line.filter(H.is_line_end)[-1]
	end.set_meta("capped_ports", range(end.ports.size()).filter(func(i: int) -> bool: return end.ports[i].get("connected_to_part") == null))
	_check(H.dead_legs(line).size() == line.size(), "blank off an end and there's no way out at all")
	end.remove_meta("capped_ports")

	# -- along with a tank's CIP
	for p in line:
		p.soil = true
		p.clean_at = 0.0
	H.set_open(drop3, false)
	var with: Array = H.with_tank(tanks[1])
	_check(with.size() == line.size() and H.washed_by(line, tanks[1]).size() == line.size(), "a tank's own clean goes on through its pipe")
	tanks[1].start_cip_caustic(30, {"required_minutes": 30, "pipes": H.ids(H.washed_by(line, tanks[1]))})
	var kept: Array = str_to_var(var_to_str(tanks[1].cip_inputs["pipes"]))
	H.washed(kept, {"cleanliness": 0.3, "band": "marginal"})
	_check(line.all(H.is_dirty), "a poor clean leaves it dirty")
	H.washed(kept.map(func(i: int) -> float: return float(i)), {"cleanliness": 1.0, "band": "proper"})
	_check(not line.any(H.is_dirty), "a good one doesn't, also after a save")
	tanks[1].cip_phase = "idle"
	tanks[1].cip_inputs = {}
	tanks[1]._sync_cip_registry()

	# -- a wash through a valve that was left open onto beer
	for p in line:
		p.soil = true
	tanks[2].batch_data = {"recipe_name": "Test"}
	H.set_open(drop3, true)
	_check(H.beer_in_the_way(H.washed_by(line)) == [tanks[2]], "it says whose beer it would get into")
	tanks[1].is_clean = false
	for cart in get_nodes_in_group("cip_pump"):
		cart.global_position = tanks[1].global_position
	var p = load("res://scripts/brewing/cip_popup.gd").new()
	root.add_child(p)
	p.open_for_tank(tanks[1])
	p.set_process(false)
	var tick: Array = p.find_children("*", "CheckButton", true, false).filter(func(b: Node) -> bool: return "welded pipe" in b.text)
	_check(tick.size() == 1 and not tick[0].button_pressed and p._collect_inputs()["pipes"].is_empty(), "a tank's clean offers its pipe, off while it would ruin a beer")
	await _shot("clean", tanks[1].global_position)
	tick[0].button_pressed = true
	_check(p._collect_inputs()["pipes"].size() == line.size(), "but they can")
	p._close()
	res = H.clean(line)
	_check("beer is lost" in res["msg"] and tanks[2].batch_data.is_empty(), res["msg"])
	tm.spend_minutes(H.CLEAN_MINUTES + 1.0)
	H.finish_cleans()

	# -- saved and loaded
	var copy: Node = mid.get_script().new()
	current_scene.add_child(copy)
	mid.soil = true
	copy.load_save_data(JSON.parse_string(JSON.stringify(mid.get_save_data())))
	_check(copy.welded and copy.auto and copy.soil, "a save keeps the weld, the automatic valve and the dirt")
	copy.queue_free()

	# -- plumbing mode
	var pm = load("res://scripts/ui/plumbing_mode.gd").open(self, tanks[0])
	await _frames(3)
	pm._toggle(Router.default_valve(tanks[1]))
	_check(pm._way_btn.visible and not pm._connect_btn.visible and "joined" in pm._status.text, pm._status.text)
	pm._open_way()
	_check(H.valves_wrong(way).is_empty(), "its button opens the way")
	pm._open_part_menu(mid, mid.global_position, Vector2(500, 300))
	var words: Array = range(pm._menu.item_count).map(func(i: int) -> String: return pm._menu.get_item_text(i))
	_check(words.any(func(w: String) -> bool: return "Take the automatic valve off" in w) and words.any(func(w: String) -> bool: return "Wash the line" in w), "a welded valve's menu: %s" % ", ".join(words))
	await _shot("menu", mid.global_position, 3.0)
	pm._menu.hide()
	pm._find_dead_legs()
	pm.queue_redraw()
	await _shot("plumbing", mid.global_position, 3.0)
	pm.close()
	print("hard_pipe_test: %s" % ("PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(mini(_fails, 1))

func _line_on(tank: Node) -> Array:
	var mine: Array = get_nodes_in_group("connectable_parts").filter(func(p: Node) -> bool: return not p.is_queued_for_deletion() and H.tank_on(p) == tank)
	return H.line_of(mine[0])
