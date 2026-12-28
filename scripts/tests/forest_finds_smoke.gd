# forest_finds_smoke.gd — the living forest, step 3 (user 12-02 "start step 3"): things
# to find and things that happen while you're away (ForestLife + forest_life_layer.gd).
# Checks: every find lands somewhere dry and sensible (marker by a trail, camp by the
# mine, finds spread out); wild hop cuttings join the nursery as wild parents (not in
# winter, once per vine); honey some / all (the swarm leaves); the OG's camp keg + the
# mine; windstorms: a stormy night → trees blown down when you walk in, a trunk across
# a trail blocks it (fewer hikers) until you saw it up, a windfall left alone rots;
# the beaver builds a dam (a crossing), gnaws trees,
# tear it out and he comes back; save/load; the scene lays it all out.
# Run:  Godot --headless --path . -s res://scripts/tests/forest_finds_smoke.gd
extends SceneTree

const FS := preload("res://scripts/forest/forest_state.gd")
const FL := preload("res://scripts/forest/forest_life.gd")

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[FINDS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _run() -> void:
	for i in 3:
		await process_frame
	var fl = root.get_node("/root/ForestLife")
	var fs = root.get_node("/root/ForestState")
	var ts = root.get_node("/root/TrailState")
	var tm = root.get_node("/root/TimeManager")
	var inv = root.get_node("/root/CraftingInventory")
	var ns = root.get_node("/root/NurseryState")
	var carry = root.get_node("/root/CarryState")
	fl.reset()
	ts.reset()
	fs.born = {}
	fs.fell_log = []
	fs._felled = {}
	carry.reset()
	tm.current_season = 2
	tm.year = 2; tm.month = 3; tm.day = 10; tm.hour = 9   # well into the game (day-ago maths stays positive)
	ForestGround.ensure_built()
	var today: int = fl.today()

	# ── where the finds are ─────────────────────────────────────────────────
	var routes: Array = []
	for t in Trails.TRAILS:
		routes.append(Trails.TRAILS[t].path)
	var all_ok := true
	for id in FL.FIND_ORDER:
		var p: Vector2 = FL.find_pos(id)
		var dry: bool = p != Vector2.INF and not ForestGround.water_near(p, 60.0) and not ForestGround.is_special(p)
		var g: int = ForestGround.ground_at(p, false)
		var ok_g: bool = (FL.FINDS[id].ground as Array).has(g)
		print("[FINDS]   %-11s %s  zone %-9s ground %d  trail %.0f px" % [id, str(p.round()), ForestGround.zone_id(p), g, FL._trail_dist(p, routes)])
		if not (dry and ok_g):
			all_ok = false
	_check(all_ok, "every find is on dry ground of its kind (not in a creek, not on a trail spot)")
	var tdm: float = FL._trail_dist(FL.find_pos("og_marker"), routes)
	_check(tdm >= 70.0 and tdm <= 140.0, "the carved marker stands right off a trail (%.0f px)" % tdm)
	var dcm: float = FL.find_pos("og_camp").distance_to(FL.find_pos("old_mine"))
	_check(dcm >= 150.0 and dcm <= 380.0, "the OG's camp is beside the collapsed mine (%.0f px)" % dcm)
	var spread := true
	for a in FL.FIND_ORDER:
		for b in FL.FIND_ORDER:
			if str(a) < str(b) and not ((a == "og_camp" and b == "old_mine") or (a == "og_camp" and b == "og_marker") or (a == "og_marker" and b == "og_camp")):
				if FL.find_pos(a).distance_to(FL.find_pos(b)) < FL.FIND_GAP - 1.0:
					spread = false
	_check(spread, "finds are spread out (≥ %d px apart)" % int(FL.FIND_GAP))

	# ── wild hops ───────────────────────────────────────────────────────────
	ns.wild_cultivars.clear()
	tm.current_season = 0
	_check(fl.take_cutting("hop_ridge") != "" and ns.wild_cultivars.is_empty(), "no cuttings in winter (just dead bines)")
	tm.current_season = 2
	_check(fl.take_cutting("hop_ridge") == "", "summer: take a cutting of the ridge vine")
	var wild_ids: Array = ns.available_parents().map(func(c): return c.id)
	_check(wild_ids.has("wild_ridge"), "… and it's a parent at the nursery (wild_ridge)")
	var cv = ns.wild_cultivars[0] if not ns.wild_cultivars.is_empty() else null
	_check(cv != null and cv.is_landrace and not cv.stabilized and is_equal_approx(cv.instability, FL.WILD_INSTABILITY)
			and str(cv.note_profile[0].note) == "pine", "wild genetics: landrace, unstable, piney")
	_check(fl.take_cutting("hop_ridge") != "" and ns.wild_cultivars.size() == 1, "one cutting per vine")
	fl.take_cutting("hop_glade")
	_check(ns.wild_cultivars.size() == 2 and ns.wild_cultivars[1].id == "wild_glade", "each vine is its own wild hop (Glade Wild)")

	# ── bees ────────────────────────────────────────────────────────────────
	var took: float = fl.take_honey("hive_old", false)
	_check(is_equal_approx(took, FL.HONEY_SOME) and is_equal_approx(carry.carried_of("honey"), FL.HONEY_SOME), "take some honey: %d lb in the basket" % int(FL.HONEY_SOME))
	_check(fl.hive_block_reason("hive_old") != "" and fl.take_honey("hive_old", false) == 0.0, "… then they need a few weeks to fill it again")
	carry.reset()
	var took2: float = fl.take_honey("hive_meadow", true)
	_check(took2 > FL.HONEY_SOME and fl.hive_block_reason("hive_meadow").begins_with("Empty"), "take it all: more honey, but the swarm leaves")
	tm.current_season = 0
	fl.hives.erase("hive_old")
	_check(fl.hive_block_reason("hive_old") != "", "leave them be in winter")
	tm.current_season = 2
	_check(FruitDB.FRUITS.has("honey") and str(FruitDB.FRUITS.honey.style) == "honey_shine", "honey is a still sugar (FruitDB → honey shine)")
	carry.reset()

	# ── the camp + the mine ─────────────────────────────────────────────────
	var hoop0: int = inv.get_count("iron_hoop")
	_check(fl.haul_keg() == "" and inv.get_count("iron_hoop") == hoop0 + 2, "haul off the OG's rusted keg: scrap iron hoops")
	_check(fl.haul_keg() != "", "… only once")
	_check(not fl.mine_cleared and fl.clear_mine() == "" and fl.mine_cleared, "dig out the collapsed mine")

	# ── windstorms ──────────────────────────────────────────────────────────
	fl.storm_test = 1
	fl._on_day_changed()
	_check(fl.pending_storms.size() == 1, "a stormy night is remembered until you next walk in")
	fl.storm_test = 0
	fl._on_day_changed()
	_check(fl.pending_storms.size() == 1, "a calm night adds nothing")
	var fake: Array = []
	for i in 12:
		fake.append({"id": "wt_%d" % i, "pos": Vector2(3000 + i * 160, 2000), "species": "Oak", "wood": "oak_wood", "n": 6, "stage": 2 + (i % 2), "zone": "ridge"})
	fake.append({"id": "wt_sap", "pos": Vector2(2800, 2000), "species": "Oak", "wood": "oak_wood", "n": 1, "stage": 0, "zone": "ridge"})
	var down: Array = fl.apply_storms(fake)
	_check(down.size() >= FL.STORM_TREES[0] and down.size() <= FL.STORM_TREES[1], "the storm blew %d trees down" % down.size())
	var all_felled := true
	for w in down:
		if not fs.is_felled(str(w.tree)) or str(w.tree) == "wt_sap":
			all_felled = false
	_check(all_felled and fl.pending_storms.is_empty(), "they're stumps now (saplings bend, they don't fall)")
	var news: String = fl.take_storm_news()
	_check(news.begins_with("A windstorm"), "you're told when you walk in: \"%s\"" % news)
	_check(fl.take_storm_news() == "", "… once")
	# one across a trail
	var tid: String = ""
	var best_h := -1
	for t in Trails.TRAILS:
		var h: int = ts.hikers_today(str(t))
		if h > best_h:
			best_h = h
			tid = str(t)
	var tp: Vector2 = Trails.TRAILS[tid].path[Trails.TRAILS[tid].path.size() / 2]
	var across := {"id": "wf_test", "tree": "wt_x", "x": tp.x - 60.0, "y": tp.y - 10.0, "ang": 0.15, "species": "Oak", "wood": "oak_wood", "n": 7, "day": today,
			"blocks": FL.blocks_trail(Vector2(tp.x - 60.0, tp.y - 10.0), Vector2(tp.x - 60.0, tp.y - 10.0) + Vector2.from_angle(0.15) * FL.WINDFALL_LEN)}
	_check(str(across.blocks) != "", "a trunk lying over a trail blocks it (%s)" % str(across.blocks))
	var h0: int = ts.hikers_today(str(across.blocks))
	fl.windfalls.append(across)
	var h1: int = ts.hikers_today(str(across.blocks))
	_check(fl.trail_blocked(str(across.blocks)) and h1 < h0, "hikers turn back at it (%d → %d a day)" % [h0, h1])
	var oak0: int = inv.get_count("oak_wood")
	_check(fl.clear_windfall("wf_test") == "" and inv.get_count("oak_wood") == oak0 + 7 and not fl.trail_blocked(str(across.blocks)), "saw it up: free wood, trail open again")
	# left alone, it rots
	var w0: Dictionary = down[0]
	w0.day = today - FL.ROT_DAYS
	fl._on_day_changed()
	_check(fl.windfall(str(w0.id)).is_empty(), "a windfall left %d days has rotted away" % FL.ROT_DAYS)

	# ── the beaver ──────────────────────────────────────────────────────────
	var site: Dictionary = FL.dam_site()
	_check(not site.is_empty(), "the beaver has a brook to dam (%s)" % (str((site.pos as Vector2).round()) if not site.is_empty() else "none"))
	fl.dam_back = 0
	fl._on_day_changed()
	_check(fl.dam_start == today and fl.dam_building() and fl.dam_crossing().is_empty(), "a beaver moves in and starts building")
	fl.dam_start = today - FL.DAM_BUILD_DAYS
	ForestGround.refresh_crossings()
	var has_dam := false
	for c in ForestGround.crossings():
		if str(c.kind) == "dam":
			has_dam = true
	_check(fl.dam_built() and has_dam, "a week later the dam's done — a new way over the brook")
	_check(ForestGround.passable(site.pos), "you can walk across on the dam")
	FL._dam_site = {}   # a save opened with the dam already up: nobody's looked for its spot yet
	ForestGround.refresh_crossings()
	_check(ForestGround.crossings().any(func(c): return str(c.kind) == "dam") and FL.dam_site().pos == site.pos, "loading a save with a dam finds it again")
	fl.dam_start = today - (FL.DAM_BUILD_DAYS + FL.GNAW_EVERY) + 1
	fl.gnaws_pending = 0
	fl._on_day_changed()   # dam_days() is still today-based: force the day's tick by hand
	fl.gnaws_pending = 1
	var near := [{"id": "bt_1", "pos": (site.pos as Vector2) + Vector2(120, 80), "species": "Willow", "wood": "oak_wood", "n": 3, "stage": 1, "zone": ""},
			{"id": "bt_far", "pos": (site.pos as Vector2) + Vector2(1500, 0), "species": "Oak", "wood": "oak_wood", "n": 3, "stage": 1, "zone": ""}]
	var gn: Array = fl.apply_gnaws(near)
	_check(gn.size() == 1 and fs.is_felled("bt_1") and not fs.is_felled("bt_far"), "he gnaws down a young tree by the dam (not far off)")
	var oak1: int = inv.get_count("oak_wood")
	_check(fl.tear_dam() == "" and inv.get_count("oak_wood") > oak1 and fl.dam_start < 0, "tear the dam out: sticks for the wood pile")
	has_dam = false
	for c in ForestGround.crossings():
		if str(c.kind) == "dam":
			has_dam = true
	_check(not has_dam and fl.dam_back == today + FL.DAM_RETURN_DAYS, "the crossing's gone — he'll be back in %d days" % FL.DAM_RETURN_DAYS)

	# ── save / load ─────────────────────────────────────────────────────────
	fl.dam_start = today - 10
	fl.windfalls.append({"id": "wf_s", "tree": "wt_s", "x": 100.0, "y": 100.0, "ang": 0.0, "species": "Oak", "wood": "oak_wood", "n": 4, "day": today, "blocks": ""})
	var sd: Dictionary = fl.get_save_data()
	var nsd: Dictionary = ns.get_save_data()
	fl.reset()
	_check(not fl.mine_cleared and fl.windfalls.is_empty(), "reset clears it")
	fl.load_save_data(JSON.parse_string(JSON.stringify(sd)))
	_check(fl.mine_cleared and bool(fl.cut_taken.get("hop_ridge", false)) and not fl.windfall("wf_s").is_empty() and fl.dam_start == today - 10
			and bool(fl.camp.get("keg", false)), "save/load keeps the mine, cuttings, windfalls, the dam, the camp")
	ns.wild_cultivars.clear()
	ns.load_save_data(JSON.parse_string(JSON.stringify(nsd)))
	_check(ns.wild_cultivars.size() == 2 and ns.wild_cultivars[0].final_name == "Ridge Wild", "the nursery saves its wild parents")

	# ── the scene ───────────────────────────────────────────────────────────
	fl.windfalls.clear()
	fl.pending_storms = [{"day": today - 1}]
	fs._felled = {}
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	for i in 4:
		await physics_frame
	var world: Node = forest.find_child("World", false, false)
	var layer: ForestLifeLayer = world.get_node_or_null("ForestLife")
	_check(layer != null, "the forest has its life layer")
	if layer:
		var n_finds := 0
		for id in FL.FIND_ORDER:
			if layer.finds.has(id):
				n_finds += 1
		_check(n_finds == FL.FIND_ORDER.size() - 1, "all the finds are out in the woods (%d + the orchard)" % n_finds)
		_check(layer.orchard.size() >= 4, "the old orchard has apple + pear trees (%d)" % layer.orchard.size())
		_check(fl.pending_storms.is_empty() and layer.windfall_nodes.size() >= FL.STORM_TREES[0], "last night's storm: %d windfalls in the woods" % layer.windfall_nodes.size())
		var wf_ok := true
		for id in layer.windfall_nodes:
			var w: Dictionary = fl.windfall(str(id))
			var tn = null
			for n in world.get_children():
				if n is TreeNode and n.node_id == str(w.tree):
					tn = n
			if tn == null or not tn._is_stump():
				wf_ok = false
		_check(wf_ok, "each windfall left a stump where its tree stood")
		_check(layer.finds.has("dam") and world.get_node_or_null("BeaverDam") != null and world.get_node("BeaverDam").get_node_or_null("Pond") != null,
				"the beaver's dam is there, with its pond")
		# saw a windfall up in the scene
		var wid: String = str(layer.windfall_nodes.keys()[0])
		var node: ForestFind = layer.windfall_nodes[wid]
		node._saw()
		await process_frame
		await process_frame
		_check(not is_instance_valid(node), "sawing up a windfall clears it from the woods")
		# the hunting stand opens the view
		var player := world.get_node("Player") as Node2D
		var cam := forest.get_viewport().get_camera_2d()
		var z0: Vector2 = cam.zoom if cam else Vector2.ONE
		player.global_position = world.to_global(FL.find_pos("stand"))
		for i in 3:
			await process_frame
		_check(layer._on_stand, "climb the hunting stand…")
		await create_timer(1.2).timeout
		_check(cam != null and cam.zoom.x < z0.x, "… and the view opens out (zoom %.2f → %.2f)" % [z0.x, cam.zoom.x if cam else 0.0])

	forest.queue_free()
	await process_frame
	fl.reset()
	fs._felled = {}
	ns.wild_cultivars.clear()
	print("[FINDS] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
