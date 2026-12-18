# cave_water_smoke.gd — the cave's secret limestone spring (Deepstone Dark) for
# the moonshine still.
# Checks: the spring is hidden in rock (never unbreakable) and you hear it when
# digging close; digging it out FINDS it; the old pipe's crawlway then opens
# from the spring to the back exit (no gas on it); save/load keeps it; the
# still can't use cave water until the spring's found, then a short pipe hooks
# it up with NO suspicion; whiskeys grade better on it, other styles don't; the
# forest has the back exit beside the still (hidden until found); the cave has
# the back-exit door to the forest + the spring art + the pipe drawn.
# Run:  Godot --headless --path . -s res://scripts/tests/cave_water_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[CAVEWATER] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _run() -> void:
	var cs = root.get_node("/root/CaveState")
	var ms = root.get_node("/root/MoonshineState")
	var inv = root.get_node("/root/CraftingInventory")
	var lr = root.get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true   # Theo's lessons are tested in still_valley_smoke
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 424242})
	ms.reset()
	var sc: Vector3i = cs.SPRING_CELL
	var route: Array = cs.spring_pipe_route()

	# ── hidden ──────────────────────────────────────────────────────────────
	_check(not cs.spring_found(), "spring starts hidden")
	var contiguous := true
	for i in range(1, route.size()):
		var dd: Vector3i = route[i] - route[i - 1]
		contiguous = contiguous and absi(dd.x) + absi(dd.y) + absi(dd.z) == 1
	_check(route.front() == sc and route.back() == cs.BACK_EXIT_CELL and contiguous, "old pipe runs unbroken from the spring up to the back exit on Upper Level 2 (%d cells)" % route.size())
	_check(route[0] == sc and route[route.size() - 1] == cs.BACK_EXIT_CELL, "route starts at the spring, ends at the back exit")
	_check(not cs.is_water_pipe_cell(route[2].x, route[2].y, route[2].z), "no pipe shows before the spring is found")
	var spring_cell: Dictionary = cs.get_cell(sc.x, sc.y, sc.z)
	_check(int(spring_cell.get("hardness", 0)) != cs.RockHardness.UNBREAKABLE and not cs.is_hollow(sc.x, sc.y, sc.z),
			"the spring sits in diggable rock")
	_check(cs.near_spring(sc.x, sc.y, sc.z - 2) and not cs.near_spring(sc.x + 6, sc.y, sc.z), "you hear it dripping only when close")
	_check(ms.cave_water_block_reason().find("No water") >= 0, "the still has no cave water before the spring is found")

	# ── dig it out ──────────────────────────────────────────────────────────
	var res: Dictionary = {}
	for i in 12:
		res = cs.dig(sc.x, sc.y, sc.z)
		if bool(res.get("done", false)):
			break
	_check(bool(res.get("spring_found", false)) and cs.spring_found(), "digging out the spring cell finds it")
	var all_open := true
	for c in route:
		if not cs.is_hollow(c.x, c.y, c.z) or not cs.is_water_pipe_cell(c.x, c.y, c.z):
			all_open = false
	_check(all_open, "the old pipe's crawlway opens all the way to the back exit")
	var gassy := false
	for c in route:
		if cs.is_gassy(c.x, c.y, c.z):
			gassy = true
	_check(not gassy, "fresh air along the old crawlway")
	_check(not cs.discover_spring(), "finding it twice does nothing")
	_check(cs.water_pipe_neighbors(route[3]).size() == 2, "pipe joints link to both neighbours")

	# ── save / load ─────────────────────────────────────────────────────────
	var saved: Dictionary = cs.get_save_data()
	_check(bool(saved.get("spring_found", false)), "spring saved")
	cs.load_save_data({"seed": 424242})
	_check(not cs.spring_found(), "a save without it = not found")
	cs.load_save_data(saved)
	_check(cs.spring_found() and cs.is_hollow(cs.BACK_EXIT_CELL.x, cs.BACK_EXIT_CELL.y, cs.BACK_EXIT_CELL.z), "load brings back the spring + open crawlway")

	# ── pipe it to the still ────────────────────────────────────────────────
	inv.remove("pipe", inv.get_count("pipe"))
	_check(ms.cave_water_block_reason().find("pipe") >= 0, "hooking it up needs pipe")
	inv.add("pipe", Moonshine.CAVE_WATER_PIPE + 1)
	ms.suspicion = 10.0
	var log_n: int = ms.suspicion_log.size()
	_check(ms.pipe_cave_water() == "" and ms.cave_water_piped, "cave water piped to the still")
	_check(is_equal_approx(ms.suspicion, 10.0) and ms.suspicion_log.size() == log_n, "secret water: NO suspicion")
	_check(inv.get_count("pipe") == 1, "used %d ft of pipe" % Moonshine.CAVE_WATER_PIPE)
	_check(ms.pipe_cave_water().find("already") >= 0, "can't pipe it twice")
	var msave: Dictionary = ms.get_save_data()
	ms.reset()
	_check(not ms.cave_water_piped, "reset clears it")
	ms.load_save_data(msave)
	_check(ms.cave_water_piped, "still's cave water saved + loaded")

	# ── bourbon-country water ───────────────────────────────────────────────
	var q_off: Dictionary = Moonshine.grade_cut(0.1, 0.9, 0.2, 0.8, 10.0)   # the same cut, no cave water
	var q_on := _run_corn(ms, inv, true)
	_check(q_on["star"] > q_off["star"] and is_equal_approx(float(q_on["quality"]), float(q_off["quality"]) + Moonshine.CAVE_WATER_BONUS),
			"bourbon on cave water: %d★ (q %.1f) vs %d★ (q %.1f) without" % [q_on.star, q_on.quality, q_off.star, q_off.quality])
	_check(str(q_on.get("style", "")) == "corn_whiskey" or str(q_on.get("style", "")) == "bourbon", "it's a whiskey (%s)" % q_on.get("style", ""))
	_check(is_zero_approx(ms.cave_water_bonus_for("sugar_shine")) and is_zero_approx(ms.cave_water_bonus_for("vodka")),
			"no bonus for sugar shine / vodka")
	ms.cave_water_piped = true

	# ── forest: the back exit beside the still ──────────────────────────────
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	await process_frame
	var back: Node2D = forest.get_node("World").get_node_or_null("CaveBackExit")
	_check(back != null and back.position == Moonshine.CAVE_EXIT_POS, "forest has the cave's back exit")
	if back:
		var d: float = back.position.distance_to(Moonshine.STILL_POS)
		_check(d < 250.0, "back exit is right beside the still (%d px)" % int(d))
		_check(back.visible and back.monitoring, "open once the spring is found")
		var spawn: Vector2 = Moonshine.CAVE_EXIT_POS + Moonshine.CAVE_EXIT_SPAWN_OFFSET
		_check(spawn.distance_to(back.position) > 60.0, "coming out of the cave you land clear of the hole")
		cs.load_save_data({"seed": 424242})
		back._sync()
		_check(not back.visible and not back.monitoring, "hidden before the spring is found")
		cs.load_save_data(saved)
		back._sync()
	forest.queue_free()
	await process_frame

	# ── cave: back-exit door, spring art, pipe ──────────────────────────────
	var cave: Node = load("res://scenes/cave.tscn").instantiate()
	root.add_child(cave)
	await process_frame
	var door: Area2D = cave.get_node("World").get_node_or_null("BackExitDoor")
	_check(door != null and str(door.get("target_scene")) == "res://scenes/forest.tscn", "cave has a back-exit door to the forest")
	_check(cave._water_pipe_visuals.size() >= route.filter(func(c): return c.y == cs.ENTRY_ROW).size(), "old pipe drawn along the crawlway on the Main Entrance Floor (%d cells)" % cave._water_pipe_visuals.size())
	_check(cave._spring_art != null and cave._spring_art.visible, "the limestone spring pool shows on the Main Entrance Floor")
	_check(door != null and not door.visible, "the back exit isn't on the Main Entrance Floor any more")
	cave._set_floor(cs.BACK_EXIT_CELL.y)
	if door:
		_check(door.get("spawn_position") == Moonshine.CAVE_EXIT_POS + Moonshine.CAVE_EXIT_SPAWN_OFFSET, "it lets you out beside the still")
		_check(door.visible, "back exit shows on Upper Level 2 (12-02)")
	_check(cave.back_exit_spawn() == load("res://scripts/forest/cave_back_exit.gd").CAVE_SPAWN,
			"forest → cave lands one square south of the back exit (%s)" % str(cave.back_exit_spawn()))
	var sp_uv: Vector2i = cave.world_to_uv(cave.back_exit_spawn())
	var sp3: Vector3i = cave._cell3(sp_uv.x, sp_uv.y)
	_check(cs.is_hollow(sp3.x, sp3.y, sp3.z), "that landing cell is open")
	_check(cave._water_pipe_visuals.size() >= route.filter(func(c): return c.y == 0).size(), "old pipe drawn up top too (%d cells)" % cave._water_pipe_visuals.size())
	cave._set_floor(cs.ENTRY_ROW + 1)
	_check(door != null and not door.visible, "back exit hidden on other floors")
	_check(cave._spring_art == null or not cave._spring_art.visible, "spring pool hidden on other floors")
	cave.queue_free()
	await process_frame

	ms.reset()
	cs.load_save_data({"seed": 424242})
	print("[CAVEWATER] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)

## Ferment a 100% corn wash and run it with a fixed so-so cut.
func _run_corn(ms, inv, piped: bool) -> Dictionary:
	ms.cave_water_piped = piped
	ms.still_fixed = true
	ms.cave_pump = true
	ms.cave_pump_charge = 100.0
	ms.wash = {"sugar_lbs": 60.0, "day_started": ms.today() - 3, "bill": {"corn": 100.0}, "mash_score": 0.8}
	inv.add(Moonshine.FUEL_ITEM, 1)
	inv.add("mason_jar", 100)   # runs use up jars (11-26)
	return ms.run_still(0.1, 0.9, 0.2, 0.8, "natural")
