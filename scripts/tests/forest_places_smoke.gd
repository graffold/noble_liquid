# forest_places_smoke.gd — the four places in the forest (ForestLife.PLACES: the old
# giant, the fire tower, the brewhouse ruin, the pond dock), the trees nobody cuts
# (forest_scenery.gd) and the woods past the map's edge (forest_edge.gd).
# Run:  Godot --headless --path . -s res://scripts/tests/forest_places_smoke.gd
extends SceneTree

const FL := preload("res://scripts/forest/forest_life.gd")

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[PLACES] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _run() -> void:
	for i in 3:
		await process_frame
	var fl = root.get_node("/root/ForestLife")
	var ts = root.get_node("/root/TrailState")
	var tm = root.get_node("/root/TimeManager")
	var inv = root.get_node("/root/CraftingInventory")
	fl.reset()
	ts.reset()
	tm.current_season = 2
	tm.year = 2; tm.month = 3; tm.day = 10; tm.hour = 9
	ForestGround.ensure_built()

	# ── where they are ──────────────────────────────────────────────────────
	var routes: Array = ForestGround._routes()
	for id in FL.PLACES:
		var p: Vector2 = FL.PLACES[id].pos
		var ok: bool = ForestGround.water_code(p) == 0 and not ForestGround.is_special(p) and FL._trail_dist(p, routes) > 200.0
		for f in FL.FIND_ORDER:
			ok = ok and p.distance_to(FL.find_pos(f)) > 500.0
		_check(ok, "%s is on dry ground, off the trails, away from the other finds" % str(FL.PLACES[id].name))

	var fp: GDScript = load("res://scripts/forest/forest_plants.gd")
	var under := 0
	for sd in 6:   # the wild plants differ from save to save
		for q in fp.place_patches(1000 + sd * 77):
			for id in FL.PLACES:
				if (q.pos as Vector2).distance_to(FL.PLACES[id].pos) < float(FL.PLACES[id].r):
					under += 1
	_check(under == 0, "no wild plant comes up under a place, whatever the save")

	# ── what they give ──────────────────────────────────────────────────────
	for id in ["giant", "ruin", "dock"]:
		var pl: Dictionary = FL.PLACES[id]
		var had: int = inv.get_count(str(pl.item))
		_check(fl.gather_place(id) == "" and inv.get_count(str(pl.item)) == had + int(pl.n), "%s gives %d %s" % [pl.name, int(pl.n), pl.item])
		_check(fl.gather_place(id) != "" and inv.get_count(str(pl.item)) == had + int(pl.n), "…and not again the same day")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(fl.get_save_data()))
	fl.reset()
	_check(fl.place_block_reason("ruin") == "", "a new game has the kettle in the ruin")
	fl.load_save_data(saved)
	_check(fl.place_block_reason("ruin") != "" and fl.place_block_reason("giant") != "", "what you took survives save / load")
	tm.year += 1
	_check(fl.place_block_reason("giant") == "" and fl.place_block_reason("dock") == "" and fl.place_block_reason("ruin") != "",
			"a year on: the bark and the gale are ready again, the kettle is still gone")
	tm.current_season = 0
	_check(fl.place_block_reason("dock") != "" and fl.place_block_reason("giant") == "", "no sweet gale in winter")
	tm.current_season = 2
	tm.year -= 1
	fl.reset()

	# ── the dock ────────────────────────────────────────────────────────────
	ForestGround.visit_flood = 0
	ForestGround.visit_frozen = false
	var on: Vector2 = FL.PLACES.dock.pos + Vector2(0, -90)
	_check(ForestGround.water_code(on) != 0 and ForestGround.passable(on) and ForestGround.water_speed(on) == 0.0, "you walk the dock out over the pond at full speed")
	_check(not ForestGround.passable(on + Vector2(80, 0)) and not ForestGround.passable(on + Vector2(0, -90)), "…but not off its sides or its end")

	# ── the tower ───────────────────────────────────────────────────────────
	var foot: Vector2 = FL.PLACES.tower.pos + FL.TOWER_FOOT
	_check(int(ForestMap.height_at(foot).get("height", 0)) == 3, "the fire tower is as good as a summit")

	# ── the scene ───────────────────────────────────────────────────────────
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	for i in 4:
		await physics_frame
	var world: Node2D = forest.find_child("World", false, false)
	var layer: ForestLifeLayer = world.get_node("ForestLife")
	_check(FL.PLACES.keys().all(func(id): return layer.finds.has(id)), "all four are out in the woods")
	var player := world.get_node("Player") as Node2D
	player.global_position = foot
	for i in 3:
		await process_frame
	_check(layer._on_stand, "climb the tower and the view opens out")
	# the slate says what the scoring says
	var ruin: ForestFind = layer.finds["ruin"]
	ruin.open_menu()
	await process_frame
	var text := "\n".join(ruin._body.find_children("*", "Label", true, false).map(func(l): return l.text))
	var all_there := true
	for w in Waters.TYPE_ORDER:
		if str(w) != "city" and text.find("%s: %s" % [Waters.water_name(str(w)), str(Waters.TYPES[w].blurb)]) < 0:
			all_there = false
	_check(all_there, "the ruin's slate lists every water with the beers it scores with")
	ruin._close()
	for id in ["giant", "dock", "tower"]:
		layer.finds[id].open_menu()
		await process_frame
		_check(layer.finds[id]._menu != null, "%s opens" % id)
		layer.finds[id]._close()

	# ── trees nobody cuts ───────────────────────────────────────────────────
	var n := 0
	var clear := true
	var kinds: Dictionary = {}
	var last_y := -INF
	var sorted := true
	for c in world.get_children():
		if c.is_queued_for_deletion():
			continue
		if c.is_in_group("forest_scenery"):
			n += 1
			kinds[c.get_node("Art").species] = true
			if FL._trail_dist(c.position, routes) < 90.0 or ForestGround.water_code(c.position) != 0:
				clear = false
		if c is TreeNode or c is RubberTreeNode or c.is_in_group("forest_scenery"):
			sorted = sorted and c.position.y >= last_y
			last_y = c.position.y
	_check(n > 120 and kinds.size() == 4, "%d more trees: %s" % [n, ", ".join(kinds.keys())])
	_check(clear, "none on a trail or in the water")
	_check(sorted, "a tree further down the screen stands in front")
	_check(world.get_node("ForestEdge").get_child_count() > 20, "the woods carry on past the edge of the map")

	forest.queue_free()
	await process_frame
	fl.reset()
	print("[PLACES] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
