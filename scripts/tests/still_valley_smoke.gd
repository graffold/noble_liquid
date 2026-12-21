# still_valley_smoke.gd — the mythical still (user 11-25).
# Checks: the rock valley rings the still (only the west gap, choked with
# brush); the still, its patches, the buyer + the cave back exit are inside,
# the forest entrance and the trails outside; rocks + brush physically block
# the way in, clearing the brush opens it; the still starts broken → the fix
# fee; the cave water needs the pipe + a battery pump, mashing / running use
# battery, a flat battery stops the still, swapping refills it; clearing the
# gap ("expanding") costs suspicion now + every day; save/load (and old saves
# that already used the still); Theo's two lessons start at the right moments
# and his starter kit.
# Run:  Godot --headless --path . -s res://scripts/tests/still_valley_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[VALLEY] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _ray_hits(space: PhysicsDirectSpaceState2D, a: Vector2, b: Vector2, name_part: String) -> bool:
	var q := PhysicsRayQueryParameters2D.create(a, b)
	var excl: Array[RID] = []
	for i in 40:   # step past anything that isn't the valley (trees are solid too)
		q.exclude = excl
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			return false
		var col = hit.get("collider")
		if col is Node and str((col as Node).name).find(name_part) >= 0:
			return true
		excl.append(hit.get("rid"))
	return false

func _run() -> void:
	var cs = root.get_node("/root/CaveState")
	var ms = root.get_node("/root/MoonshineState")
	var inv = root.get_node("/root/CraftingInventory")
	var em = root.get_node("/root/EconomyManager")
	var lr = root.get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true   # keep lessons quiet until the lesson section
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 515151})
	ms.reset()

	# ── the valley, in the forest ──────────────────────────────────────────
	var rocks: Array = StillValleyRef.rock_positions()
	_check(rocks.size() > 20, "a ring of %d boulders round the still" % rocks.size())
	var in_gap := 0
	for p in rocks:
		var a: float = (p - Moonshine.STILL_POS).angle()
		if absf(wrapf(a - Moonshine.VALLEY_GAP_ANGLE, -PI, PI)) < Moonshine.VALLEY_GAP_HALF:
			in_gap += 1
	_check(in_gap == 0, "one gap in the rocks, on the west side")
	var inside: Array = [Moonshine.STILL_POS + Vector2(-120, 40), Moonshine.CAVE_EXIT_POS,
			Moonshine.CAVE_EXIT_POS + Moonshine.CAVE_EXIT_SPAWN_OFFSET]
	inside.append_array(Moonshine.PATCH_POSITIONS)
	var all_in := true
	for p in inside:
		if p.distance_to(Moonshine.STILL_POS) > Moonshine.VALLEY_RADIUS - Moonshine.VALLEY_ROCK_R - 40.0:
			all_in = false
	_check(all_in, "still, buyer, cave back exit + hidden patches are all inside the ring")
	_check(Vector2(160, 5600).distance_to(Moonshine.STILL_POS) > Moonshine.VALLEY_RADIUS + 200.0, "the forest entrance is outside")
	var trail_gap := INF
	for t in Trails.TRAILS:
		for pt in Trails.TRAILS[t].path:
			trail_gap = minf(trail_gap, (pt as Vector2).distance_to(Moonshine.STILL_POS))
	_check(trail_gap > Moonshine.VALLEY_RADIUS + 150.0, "no trail runs into the valley (closest point %d px)" % int(trail_gap))

	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	for i in 4:
		await physics_frame
	var world: Node = forest.get_node("World")
	var valley: Node2D = world.get_node_or_null("StillValley")
	_check(valley != null, "the forest has the still valley")
	var space: PhysicsDirectSpaceState2D = forest.get_viewport().world_2d.direct_space_state
	# (12-02) a mountain all round the hollow: walk in from beyond its foot, you hit rock
	var blocked := 0
	var thick := true
	for k in 8:
		var a8: float = TAU * k / 8.0 + 0.4   # (none of the 8 aims through the ravine)
		var dir := Vector2.from_angle(a8)
		var r_o: float = StillValleyRef.outer_radius(a8)
		thick = thick and r_o >= Moonshine.VALLEY_RADIUS + 110.0
		if _ray_hits(space, Moonshine.STILL_POS + dir * (r_o + 80.0),
				Moonshine.STILL_POS + dir * (Moonshine.VALLEY_RADIUS - 140.0), "ValleyRocks"):
			blocked += 1
	_check(blocked == 8, "a mountain blocks the way in all round (%d/8)" % blocked)
	_check(thick, "a real ridge, not a fence: at least %d px of rock all round" % 110)
	_check(StillValleyRef.in_mountain(Moonshine.STILL_POS + Vector2(0, -(Moonshine.VALLEY_RADIUS + 150.0)))
			and not StillValleyRef.in_mountain(Moonshine.STILL_POS) and StillValleyRef.in_pass(Moonshine.valley_gap_pos() + Vector2(-150, 0)),
			"the hollow is open, the mountain solid, one ravine through it")
	var gp: Vector2 = Moonshine.valley_gap_pos()
	var out_dir := Vector2.from_angle(Moonshine.VALLEY_GAP_ANGLE)
	_check(not _ray_hits(space, gp + out_dir * 300.0, gp + out_dir * 60.0, "ValleyRocks"), "you can walk up the ravine from the forest…")
	_check(_ray_hits(space, gp + out_dir * 300.0, gp - out_dir * 150.0, "ValleyBrush"), "…to an old rockfall plugging it")
	var mtn_trees := 0
	for n in world.get_children():
		if n is Node2D and not n.is_queued_for_deletion() and forest._is_generated(n) and StillValleyRef.in_mountain((n as Node2D).position):
			mtn_trees += 1
	_check(mtn_trees == 0, "nothing generated grows out of the mountain rock")
	# ── (12-02) the mountain range west of the still ─────────────────────
	var Range = load("res://scripts/forest/forest_mountains.gd")
	var rng_node = world.get_node_or_null("MountainRange")
	_check(rng_node != null, "the forest has a mountain range")
	var rpoly: PackedVector2Array = Range.polygon()
	var west_of := true
	for p in rpoly:
		west_of = west_of and p.x < Moonshine.STILL_POS.x - 200.0
	_check(west_of, "the range is west of the still (the still sits on its east side)")
	_check(not Range.on_range(Vector2(600, 5050)) and not Range.on_range(Vector2(160, 5600)) and not Range.on_range(Vector2(1060, 4200)),
			"the charring pit, the forest entrance + Haze Hollow falls stay clear of it")
	var farm_path: Array = Trails.TRAILS["farm"]["path"]
	var off_trail := true
	for p in rpoly:
		off_trail = off_trail and Range._dist_to_path(p, farm_path) > 100.0
	_check(off_trail, "the farm trail goes round it")
	_check(_ray_hits(space, Vector2(700, 4900), Vector2(1300, 4900), "RangeRock"), "off the trails the range is solid rock")
	var pass_ok := true
	for k in Range.TRAILS:
		var tp: Array = Range.TRAILS[k]["path"]
		for i in tp.size() - 1:
			for s in 10:
				pass_ok = pass_ok and not Range.in_rock((tp[i] as Vector2).lerp(tp[i + 1], s / 10.0))
	_check(pass_ok, "you can walk every trail up the mountain")
	var pass_path: Array = Range.TRAILS["pass"]["path"]
	_check(not Range.on_range(pass_path[0]) and not Range.on_range(pass_path[pass_path.size() - 1]) and not StillValleyRef.in_mountain(pass_path[pass_path.size() - 1]),
			"the pass goes all the way over, west foot to east foot (outside the hollow)")
	_check(Range.on_trail(Range.LOOKOUTS["north"]["pos"]) and Range.on_trail(Range.LOOKOUTS["south"]["pos"]), "two lookout peaks at the trail ends")
	var rav := true
	for s in 12:
		rav = rav and not Range.in_rock(Moonshine.valley_gap_pos() + out_dir * (40.0 + 45.0 * s))
	_check(rav, "the still's ravine runs right through the range to its west foot")
	var mf := 0
	for n in world.get_children():
		if str(n.name).begins_with("MountainForage"):
			mf += 1
	_check(mf >= 4, "herbs + berries along the mountain trails (%d)" % mf)
	var near_ring := 0
	for n in world.get_children():
		if n is Node2D and not n.is_queued_for_deletion() and forest._is_generated(n):
			if absf((n as Node2D).position.distance_to(Moonshine.STILL_POS) - Moonshine.VALLEY_RADIUS) < 50.0:
				near_ring += 1
	_check(near_ring == 0, "no trees growing out of the rock ring")
	var gap_node = valley.get_node_or_null("ValleyGap") if valley else null
	_check(gap_node != null, "the gap has a menu spot")
	# (12-02) the rockfall only shifts from the still's side
	var pmv = root.get_node_or_null("/root/PlayerMover")
	var pl = pmv.get("player") if pmv else null
	if pl == null:
		pl = get_first_node_in_group("player")
	if pl == null:
		pl = forest.find_child("Player", true, false)
	if gap_node and pl is Node2D:
		var keep_found: bool = ms.still_found
		ms.still_found = true
		(pl as Node2D).global_position = gp + out_dir * 160.0   # up the ravine, forest side
		gap_node.interact_from_manager()
		_check(gap_node.get("_menu") == null and not gap_node._player_inside(), "from the forest side you can't clear the rockfall")
		(pl as Node2D).global_position = Moonshine.STILL_POS + Vector2(-150, 0)   # in the hollow
		gap_node.interact_from_manager()
		_check(gap_node._player_inside() and gap_node.get("_menu") != null, "from the still side you can")
		if gap_node.get("_menu") != null:
			gap_node._menu.queue_free()
			gap_node._menu = null
			var mst = root.get_node_or_null("/root/MenuStack")
			if mst and mst.has_method("pop"):
				mst.pop()
		ms.still_found = keep_found
	else:
		_check(false, "player found for the rockfall side test")

	# ── the broken still ────────────────────────────────────────────────────
	_check(not ms.still_fixed and ms.can_mash({"corn": 10.0}).find("broken") >= 0 and ms.can_run().find("broken") >= 0,
			"the old still starts broken")
	_check(ms.clear_valley_block_reason() != "", "can't clear the gap before you've found the still")
	_check(ms.find_still() and ms.still_found and not ms.find_still(), "walking up to it: found (once)")
	em.money = 100.0
	_check(ms.fix_still().find("$%d" % int(Moonshine.STILL_FIX_PRICE)) >= 0, "the fix costs $%d" % int(Moonshine.STILL_FIX_PRICE))
	em.money = 5000.0
	_check(ms.fix_still() == "" and ms.still_fixed and is_equal_approx(float(em.money), 5000.0 - Moonshine.STILL_FIX_PRICE), "fixed it")
	await process_frame   # (fix_still defers maybe_start_theo — lessons are marked done here)

	# ── water: pipe + battery pump ──────────────────────────────────────────
	_check(ms.can_mash({"corn": 10.0}).find("cave pipe") >= 0, "no water until the cave pipe's hooked up")
	_check(ms.cave_pump_block_reason().find("pipe") >= 0, "pump needs the pipe first")
	cs.discover_spring()
	inv.remove("pipe", inv.get_count("pipe"))
	inv.add("pipe", Moonshine.CAVE_WATER_PIPE)
	_check(ms.pipe_cave_water() == "", "cave pipe hooked up")
	_check(ms.can_mash({"corn": 10.0}).find("pump") >= 0, "still no water: nothing pushes it up")
	# Starter battery-pump kits (12-11) make the first pump free; use them up
	# so this checks the bought-pump price.
	inv.remove(Trails.PUMP_KIT_ITEM, inv.get_count(Trails.PUMP_KIT_ITEM))
	var m0: float = float(em.money)
	_check(ms.install_cave_pump() == "" and ms.cave_pump and is_equal_approx(ms.cave_pump_charge, 100.0)
			and is_equal_approx(float(em.money), m0 - ms.cave_pump_price()), "battery pump at the spring ($%d)" % int(ms.cave_pump_price()))
	_check(ms.cave_water_flowing(), "cave water flowing")
	ms.add_off_books("corn", 50.0)
	ms.add_off_books("malt", 10.0)
	_check(ms.start_mash({"corn": 50.0}, 0.9, "all_grain") == "" and is_equal_approx(ms.cave_pump_charge, 100.0 - Moonshine.CAVE_PUMP_DRAIN_MASH),
			"mashing pumps water: battery %d%%" % int(ms.cave_pump_charge))
	ms.wash["day_started"] = ms.today() - 2
	inv.add("charred_wood", 1)
	inv.add("mason_jar", 100)   # runs use up jars (11-26)
	var out: Dictionary = ms.run_still(0.3, 0.7, 0.3, 0.7)
	_check(not out.has("error") and is_equal_approx(ms.cave_pump_charge, 100.0 - Moonshine.CAVE_PUMP_DRAIN_MASH - Moonshine.CAVE_PUMP_DRAIN_RUN),
			"running the worm pumps water: battery %d%%" % int(ms.cave_pump_charge))
	ms.cave_pump_charge = 5.0
	ms.add_off_books("corn", 50.0)
	_check(ms.can_mash({"corn": 50.0}, "all_grain").find("flat") >= 0, "a flat battery stops the still")
	var m1: float = float(em.money)
	_check(ms.swap_cave_battery().find("town") >= 0 and is_equal_approx(ms.cave_pump_charge, 100.0)
			and is_equal_approx(float(em.money), m1 - Trails.SWAP_PRICE), "swap in a charged battery ($%d)" % int(Trails.SWAP_PRICE))

	# ── expanding: clear the gap ────────────────────────────────────────────
	ms.suspicion = 10.0
	var oak0: int = inv.get_count("oak_wood")
	_check(ms.clear_valley_path() == "" and ms.valley_opened, "cleared a path through the gap")
	_check(inv.get_count("oak_wood") == oak0 + Moonshine.VALLEY_CLEAR_WOOD, "the brush gives %d oak" % Moonshine.VALLEY_CLEAR_WOOD)
	_check(is_equal_approx(ms.suspicion, 10.0 + Moonshine.SUS_TREE_NEAR), "clearing it is noticed (+%d)" % int(Moonshine.SUS_TREE_NEAR))
	ms.last_run_day = ms.today()   # ran today → no quiet-day drop tonight
	var s1: float = ms.suspicion
	ms._on_day_changed()
	_check(is_equal_approx(ms.suspicion, s1 + Moonshine.SUS_OPEN_PATH_DAY), "every day the open path adds +%d" % int(Moonshine.SUS_OPEN_PATH_DAY))
	for i in 4:
		await physics_frame
	_check(not _ray_hits(space, gp + out_dir * 300.0, gp - out_dir * 150.0, "ValleyBrush"), "the brush is gone: you can walk in from the forest")
	forest.queue_free()
	await process_frame

	# ── save / load ─────────────────────────────────────────────────────────
	var data: Dictionary = JSON.parse_string(JSON.stringify(ms.get_save_data()))
	ms.reset()
	_check(not ms.still_fixed and not ms.cave_pump, "reset clears the still + pump")
	ms.load_save_data(data)
	_check(ms.still_found and ms.still_fixed and ms.valley_opened and ms.cave_pump and is_equal_approx(ms.cave_pump_charge, 100.0),
			"found / fixed / path / pump survive save + load")
	ms.reset()
	ms.load_save_data({"total_jars_made": 12, "jars": {"moonshine|3": 4}})
	_check(ms.still_fixed and ms.valley_opened and ms.cave_water_flowing(), "old saves that already used the still keep it working")
	ms.reset()
	ms.load_save_data({"jars": {}})
	_check(not ms.still_fixed and not ms.valley_opened, "old saves that never used it get the new valley")

	# ── Theo ────────────────────────────────────────────────────────────────
	_check(not LessonDatabase.get_lesson("theo_mythical_still").is_empty() and not LessonDatabase.get_lesson("theo_still_howto").is_empty(),
			"Theo's two lessons are in the lesson database")
	_check(not lr._lesson_ready("theo_mythical_still") and String(LessonDatabase.get_lesson("theo_mythical_still").trigger) == "manual",
			"never a come-to-you visitor (starts from the cave)")
	ms.reset()
	lr.completed.erase("theo_mythical_still")
	lr.completed.erase("theo_still_howto")
	cs.load_save_data({"seed": 515151})
	_check(ms.maybe_start_theo() == "", "no Theo before the spring is found")
	_check(not lr._cond("ms:still_fixed") and lr._cond("!ms:still_fixed"), "lesson steps can check the still (ms: conditions)")
	ms.still_fixed = true
	_check(lr._cond("ms:still_fixed") and not lr._cond("ms:has_wash"), "ms: works for flags and methods")
	ms.still_fixed = false
	# Theo's kit
	inv.remove("pipe", inv.get_count("pipe"))
	ms.off_books = {}
	lr._action("theo_still_kit", {})
	lr._action("theo_still_kit", {})
	_check(inv.get_count("pipe") == 0 and ms.theo_pipe_ready() and is_equal_approx(ms.off_books_lbs("corn"), 50.0) and is_equal_approx(ms.off_books_lbs("malt"), 8.0),
			"Theo's starter kit (once): hookup pipe set aside for the still, off-books corn + malt, a charred log")
	_check(Moonshine.malt_needed({"corn": 50.0}) <= 8.0, "the kit's malt is enough to mash its corn")
	# the reveal
	cs.discover_spring()
	_check(ms.maybe_start_theo() == "theo_mythical_still" and lr.is_running(), "spring found → Theo turns up (the reveal)")
	_check(ms.maybe_start_theo() == "", "only one lesson at a time")
	# (the dialogue can't be clicked through headless — pretend it finished)
	lr._running = ""
	lr.completed["theo_mythical_still"] = true
	_check(ms.maybe_start_theo() == "", "no how-to until the still is fixed")
	ms.still_fixed = true
	_check(ms.maybe_start_theo() == "theo_still_howto", "fixed → Theo shows you how to run her")

	ms.reset()
	cs.load_save_data({"seed": 515151})
	print("[VALLEY] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)

# still_valley.gd has no class_name — reach its static helpers through the script.
class StillValleyRef:
	static func rock_positions() -> Array:
		return load("res://scripts/forest/still_valley.gd").rock_positions()
	static func outer_radius(a: float) -> float:
		return load("res://scripts/forest/still_valley.gd").outer_radius(a)
	static func in_mountain(p: Vector2) -> bool:
		return load("res://scripts/forest/still_valley.gd").in_mountain(p)
	static func in_pass(p: Vector2) -> bool:
		return load("res://scripts/forest/still_valley.gd").in_pass(p)
