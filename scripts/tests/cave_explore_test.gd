# cave_explore_test.gd — exploring the cave (user 12-28): the fog of war, the
# clues to wild yeast, the Echo Fork, and the pickaxe swing in the real scene.
# Run:  Godot --headless --path . -s res://scripts/tests/cave_explore_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[CAVEEXPLORE] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _key(action: String, down: bool) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = down
	Input.parse_input_event(e)

func _wait(sec: float) -> void:
	await create_timer(sec).timeout

func _run() -> void:
	await process_frame
	var cs = root.get_node("/root/CaveState")
	var inv = root.get_node("/root/CraftingInventory")
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	var ex = cs.explore
	var row: int = cs.ENTRY_ROW

	# ── fog ────────────────────────────────────────────────────────────────
	var mouth := Vector3i(cs.F1X + 1, row, cs.F1Z + 15)
	_check(ex.is_explored(mouth), "the cave mouth is known from the start")
	_check(ex.is_explored(cs.haulage_lanterns()[-1]), "the OG's lanterns show through the dark")
	_check(not ex.is_explored(cs.pool_room_center()), "the pool isn't")
	_check(not cs.revealed_grey_cells().has(cs.pool_room_center()), "...and it isn't on the cave map")
	var seen: Dictionary = ex.look_from(mouth, 6.0)
	_check(seen.has(mouth + Vector3i(0, 0, -3)) or seen.has(mouth + Vector3i(0, 0, 3)), "the lamp lights open floor")
	var through := 0
	for c in seen:
		if not cs.is_hollow(c.x, c.y, c.z):
			var touches := false
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					touches = touches or cs.is_hollow(c.x + dx, c.y, c.z + dz)
			through += 0 if touches else 1
	_check(through == 0, "it lights rock faces, never deeper into the rock (%d)" % through)
	_check(ex.lamp_radius(cs.row_of_floor(25)) < ex.lamp_radius(row), "the lamp lights less in the pitch-dark bands")

	# ── clues ──────────────────────────────────────────────────────────────
	var cav: Dictionary = {}
	for c in cs._cavern_defs():
		if int(c["row"]) == row and not bool(c.get("grotto", false)):
			cav = c
			break
	var way_in: Vector3i = cav["entrance"]
	var bloom: Dictionary = ex.bloom_on(row)
	_check(int(bloom.get(way_in, 0)) == 3, "bloom is thickest on the way in")
	var inside := 0
	for c in bloom:
		inside += 1 if cs.is_cavern_cell(c.x, c.y, c.z) else 0
	_check(bloom.size() > 10 and inside == 0, "...and trails off round it (%d squares)" % bloom.size())
	var far: Dictionary = ex.smell_at(way_in + Vector3i(10, 0, 0))
	var near: Dictionary = ex.smell_at(way_in + Vector3i(0, 0, -2))
	_check(int(far.get("stage", 0)) >= 1, "you can smell it from ten squares off")
	_check(int(near.get("stage", 0)) == 3 and int(near["id"]) == int(cav["id"]) and String(near["dir"]) == "north", "two squares south: very strong, from the north")
	_check(String(near["note_key"]) == String(cav["note_key"]), "the smell names the flavor you'll get")

	# ── the Echo Fork ──────────────────────────────────────────────────────
	for item in ex.FORKS:
		inv.remove(item, inv.get_count(item))
	for ore in ex.METALS:
		inv.remove(ore, inv.get_count(ore))
	_check(ex.listen(way_in).is_empty(), "no fork, no echo")
	inv.add("echo_fork", 1)
	_check(cs.pathway_hinted_cavern_cells().is_empty(), "no unfound cavern on the map yet")
	var heard: Array = ex.listen(way_in)
	_check(heard.size() >= 1 and heard[0]["kind"] == ex.YEAST, "tuned to wild yeast, it hears the cavern")
	_check(cs.pathway_hinted_cavern_cells().has(cav["cells"][0]), "...which goes on the cave map")
	_check(not ex.tune("copper"), "it can't be tuned to a metal you've never dug")
	var copper: Vector3i = cs.NO_CELL   # dig one piece, wherever this seed put it
	for x in range(cs.F1X, cs.F1X + 40):
		for z in range(cs.F1Z, cs.F1Z + 40):
			if copper == cs.NO_CELL and String(cs.get_cell(x, row, z).get("ore_var", "")) == "copper" and int(cs.get_cell(x, row, z).get("hardness", 9)) <= 1:
				copper = Vector3i(x, row, z)
	for i in 9:
		if bool(cs.dig(copper.x, copper.y, copper.z).get("done", false)):
			break
	_check(ex.tune("copper"), "dig a piece of copper and it can")
	heard = ex.listen(copper)
	var right := not heard.is_empty() and heard.size() <= 6
	for e in heard:
		var c: Vector3i = e["cell"]
		right = right and String(cs.get_cell(c.x, c.y, c.z).get("ore_var", "")) == "copper" and float(e["dist"]) <= 8.0
	_check(right, "every copper echo is real copper within reach (%d)" % heard.size())
	inv.add("echo_fork_fine", 1)
	_check(ex.fork() == "echo_fork_fine", "the fine fork is used once you own it")
	ex.tune(ex.YEAST)
	var names_it := false
	for e in ex.listen(way_in):
		names_it = names_it or String(e["label"]).to_lower().begins_with(ex.note_name(String(cav["note_key"])))
	_check(names_it, "the fine fork names the flavor")
	var outs: Array = CraftingRecipeDatabase.metal_recipes().map(func(r): return String(r.output))
	_check(outs.has("echo_fork") and outs.has("echo_fork_fine"), "both forks are made at the metal shop")

	# ── save / load ────────────────────────────────────────────────────────
	ex.tune("copper")
	var saved = JSON.parse_string(JSON.stringify(cs.get_save_data()))
	var lit_before: bool = ex.is_explored(mouth + Vector3i(0, 0, 1))
	cs.load_save_data({"seed": 1, "layout": cs.LAYOUT_VERSION})
	_check(not cs.explore.is_echoed(int(cav["id"])), "another save starts in the dark")
	cs.load_save_data(saved)
	ex = cs.explore
	_check(ex.is_explored(mouth + Vector3i(0, 0, 1)) == lit_before and not ex.is_explored(cs.pool_room_center()), "explored squares survive save and load")
	_check(ex.is_echoed(int(cav["id"])) and ex.tuning == "copper", "...so do echoes and the fork's tuning")
	saved.erase("explore")
	cs.load_save_data(saved)
	_check(cs.explore.is_explored(copper), "a save from before the fog: where you'd dug is explored")

	# ── the swing, in the real cave ────────────────────────────────────────
	change_scene_to_file("res://scenes/cave.tscn")
	for i in 20:
		await process_frame
	var ctrl = get_first_node_in_group("pad_right_stick_camera")
	var player = current_scene.find_child("Player", true, false)
	var pm = root.get_node("/root/PlayerMover")
	var tm = root.get_node("/root/TimeManager")
	var spot: Vector3i = cs.NO_CELL       # an open square with rock east of it that takes 3+ hits
	for z in range(cs.HAULAGE_LO, cs.HAULAGE_HI):
		var rock: Dictionary = cs.get_cell(cs.F1X + 3, row, z)
		if cs.is_hollow(cs.F1X + 2, row, z) and int(rock.get("hits_required", 0)) >= 3 and int(rock.get("hardness", 9)) <= 1:
			spot = Vector3i(cs.F1X + 2, row, z)
			break
	_check(spot != cs.NO_CELL, "found rock to swing at")
	var target := spot + Vector3i(1, 0, 0)
	var whole: int = int(cs.get_cell(target.x, target.y, target.z)["hits_required"])
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(spot))
	pm.last_facing = Vector2.RIGHT
	await process_frame
	_check(ctrl._rock_marks.z_index == player.z_index and ctrl._rock_marks.get_index() < player.get_index(), "bloom and cracks are drawn under the player")
	_check(ctrl._fog.is_lit(spot) and ctrl._fog.is_lit(target), "the fog clears round the player")
	_key("interact", true)
	await process_frame
	await process_frame
	_key("interact", false)
	_check(ctrl._pick_swing.is_swinging() and int(cs.get_cell(target.x, target.y, target.z)["hits_required"]) == whole, "E starts a swing; the rock isn't hit until the pick lands")
	await _wait(0.7)
	_check(int(cs.get_cell(target.x, target.y, target.z)["hits_required"]) == whole - 1, "one press, one hit")
	_check(ctrl._rock_marks._cracks.has(target), "the rock shows a crack")
	_check(not ctrl._pick_swing.is_swinging(), "the swing ends")
	# timing: too early is a plain hit, on the beat is a clean one
	var swing = ctrl._pick_swing
	swing.press()
	swing._phase = swing.RECOVER
	swing.press()
	_check(swing._next_clean, "pressing as the pick lands sets up a clean strike")
	swing._phase = swing.WIND_UP
	swing.press()
	swing._phase = swing.RECOVER
	swing.press()
	_check(not swing._next_clean, "mashing doesn't")
	swing.stop()
	await _wait(0.7)
	var t0: float = tm._day_timer
	tm._running = false
	cs._modified.erase(target)
	ctrl.swing_landed(target, true)
	var clean_cost: float = tm._day_timer - t0
	t0 = tm._day_timer
	ctrl.swing_landed(target, false)
	_check(clean_cost > 0.0 and clean_cost < tm._day_timer - t0, "a clean strike costs less of the day")
	tm._running = true
	cs._modified.erase(target)
	_key("interact", true)
	await _wait(0.5 * float(whole) + 1.0)
	_key("interact", false)
	_check(cs.is_hollow(target.x, target.y, target.z), "holding E digs right through")
	await _wait(0.6)

	# ── striking the fork in the scene ─────────────────────────────────────
	cs.explore.tune(cs.explore.YEAST)
	ctrl.strike_echo_fork()
	_check(not ctrl._echo_rings.ready_to_strike(), "X rings the fork")
	await _wait(0.1)
	ctrl.open_echo_menu()
	await process_frame
	var menu = current_scene.get_node_or_null("EchoForkMenu")
	_check(menu != null, "C opens the dial")
	if menu:
		menu._close()
	print("[CAVEEXPLORE] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
