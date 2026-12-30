# forest_life_smoke.gd — the living forest, step 2 (user 12-02): trees that grow
# and age, squirrels replanting stumps, digging stumps out, clear-cut mud and a
# cloudy spring, and birds that go up when someone comes near.
# Checks: age → stage boundaries; the starting mix (old growth mostly old); a
# felled tree's stump sprouts a sapling that grows on; a dug stump stays bare (and
# longer while walked); 3 trees down in one spot → mud, which dries out; 8 down
# near a spring → it runs cloudy (and the brewery can't fill from it), then
# settles; save/load; in the scene: every stage turns up, saplings can't be cut,
# young trees fell in one swing, an old oak takes longer and gives beams, digging
# a stump; birds: flocks placed (one over the still's hollow), you flush them,
# over the hollow that's suspicion, a hiker flushing them warns you.
# Run:  Godot --headless --path . -s res://scripts/tests/forest_life_smoke.gd
extends SceneTree

const FS := preload("res://scripts/forest/forest_state.gd")

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[LIFE] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _run() -> void:
	for i in 3:
		await process_frame
	var fs = root.get_node("/root/ForestState")
	var ts = root.get_node("/root/TrailState")
	var tm = root.get_node("/root/TimeManager")
	var inv = root.get_node("/root/CraftingInventory")
	var ms = root.get_node("/root/MoonshineState")
	ts.reset()
	fs.born = {}
	fs.fell_log = []
	fs._felled = {}
	tm.current_season = 2
	ForestGround.ensure_built()
	ForestGround.refresh_erosion(fs)
	var today: int = tm.total_day_count()

	# ── ages → stages ───────────────────────────────────────────────────────
	_check(FS.stage_for_age(0) == FS.Stage.SAPLING and FS.stage_for_age(FS.SAPLING_DAYS) == FS.Stage.YOUNG
			and FS.stage_for_age(FS.YOUNG_DAYS) == FS.Stage.MATURE and FS.stage_for_age(FS.OLD_DAYS) == FS.Stage.OLD,
			"sapling → young → mature → old at %d / %d / %d days" % [FS.SAPLING_DAYS, FS.YOUNG_DAYS, FS.OLD_DAYS])
	var mix := [0, 0, 0, 0]
	var old_stand_old := 0
	for i in 400:
		mix[FS.stage_for_age(FS.initial_age("oak_%d" % i, false))] += 1
		if FS.stage_for_age(FS.initial_age("oak_%d" % i, true)) == FS.Stage.OLD:
			old_stand_old += 1
	print("[LIFE] starting mix sapling/young/mature/old: %s; old-growth stand old: %d/400" % [str(mix), old_stand_old])
	_check(mix[0] > 0 and mix[1] > 0 and mix[2] > mix[3] and mix[3] > 60, "the woods start as a mix — mostly mature, plenty old, a few young")
	_check(old_stand_old > 250, "the old-growth stand is mostly old trees")
	fs.born["t_age"] = today - 50
	_check(fs.tree_stage("t_age") == FS.Stage.YOUNG, "a tree 50 days old is young")
	fs.born["t_age"] = today - 200
	_check(fs.tree_stage("t_age") == FS.Stage.MATURE, "… and at 200 days it's mature: trees keep ageing")

	# ── stump → sapling (squirrels) ────────────────────────────────────────
	fs.fell("t_fell", FS.STUMP_DAYS, Vector2(5000, 1500))
	_check(fs.is_felled("t_fell"), "felled: a stump")
	fs._felled["t_fell"]["day_felled"] = today - FS.STUMP_DAYS
	_check(not fs.is_felled("t_fell") and fs.tree_stage("t_fell") == FS.Stage.SAPLING, "%d days on, an acorn's come up: a sapling" % FS.STUMP_DAYS)
	fs.born["t_fell"] = int(fs.born["t_fell"]) - FS.SAPLING_DAYS
	_check(fs.tree_stage("t_fell") == FS.Stage.YOUNG, "… and a month later it's a young tree")
	# dig a stump out
	fs.fell("t_dig", FS.STUMP_DAYS)
	fs.dig_stump("t_dig")
	_check(fs.is_dug("t_dig") and int(fs._felled["t_dig"].regrow_days) == FS.DUG_DAYS, "dig the stump out: bare for %d days" % FS.DUG_DAYS)
	fs._felled["t_dig"]["day_felled"] = today - 20
	fs.keep_clear("t_dig")
	_check(int(fs._felled["t_dig"].day_felled) == today, "walking the dug spot keeps it bare")
	fs._felled["t_dig"]["day_felled"] = today - FS.DUG_DAYS
	_check(not fs.is_felled("t_dig") and fs.tree_stage("t_dig") == FS.Stage.SAPLING, "left alone, the squirrels plant it again")

	# ── clear-cut mud ───────────────────────────────────────────────────────
	var cut := Vector2(2000, 2300)
	for i in 4:   # find open, dry ground for the cut
		if ForestGround.ground_at(cut, false) in [ForestGround.G.LITTER, ForestGround.G.MEADOW, ForestGround.G.TALL] and not ForestGround.water_near(cut, 200.0):
			break
		cut += Vector2(300, 0)
	fs.fell_log = []
	ForestGround.refresh_erosion(fs)
	var g0: int = ForestGround.ground_at(cut)
	fs.fell("c1", FS.STUMP_DAYS, cut + Vector2(-60, 0))
	fs.fell("c2", FS.STUMP_DAYS, cut + Vector2(60, 20))
	_check(not ForestGround.is_eroded(cut), "two trees down: the ground holds")
	fs.fell("c3", FS.STUMP_DAYS, cut + Vector2(0, -50))
	_check(ForestGround.is_eroded(cut) and ForestGround.ground_at(cut) == ForestGround.G.MUD and ForestGround.ground_at(cut, false) == g0,
			"three down in one spot: the bare ground goes to mud")
	_check(ForestGround.hint_at(cut).find("mud") >= 0, "and it says why: '%s'" % ForestGround.hint_at(cut))
	for e in fs.fell_log:
		e["day"] = int(e.day) - FS.MUD_WINDOW - 1
	ForestGround.refresh_erosion(fs)
	_check(not ForestGround.is_eroded(cut), "a month on it firms up again")

	# ── a cloudy spring ─────────────────────────────────────────────────────
	fs.fell_log = []
	var sp: Vector2 = Trails.SPRINGS["round"].pos
	for i in FS.SILT_TREES - 1:
		fs.fell("s%d" % i, FS.STUMP_DAYS, sp + Vector2.from_angle(i) * 400.0)
	_check(fs.spring_cloudy_days("round") == 0, "a few trees near Haze Hollow: still clear")
	fs.fell("s_last", FS.STUMP_DAYS, sp + Vector2(300, 300))
	var cd: int = fs.spring_cloudy_days("round")
	_check(cd == FS.SILT_CLEAR_DAYS and fs.spring_cloudy_reason("round").find("cloudy") >= 0, "%d down upstream: the falls run cloudy for %d days" % [FS.SILT_TREES, cd])
	_check(fs.spring_cloudy_days("soft") == 0, "the other springs are fine")
	var ws = root.get_node("/root/WaterState")
	if ts.has_method("is_flowing") and ts.is_flowing("round"):
		ws.selected = "round"
		_check(ws.fill("hlt").find("cloudy") >= 0, "the brewery can't fill from a cloudy spring")
	else:
		print("[LIFE] (fill check skipped: Haze Hollow isn't flowing in this state)")
	# save / load
	var data: Dictionary = fs.get_save_data()
	fs.born = {}
	fs.fell_log = []
	fs.load_save_data(data)
	_check(fs.born.has("t_fell") and fs.fell_log.size() == FS.SILT_TREES and fs.spring_cloudy_days("round") == cd, "tree ages + the fell log survive save/load")
	for e in fs.fell_log:
		e["day"] = int(e.day) - FS.SILT_CLEAR_DAYS
	_check(fs.spring_cloudy_days("round") == 0, "two weeks later it's settled")
	fs.fell_log = []
	fs.born = {}
	fs._felled = {}
	ForestGround.refresh_erosion(fs)

	# ── the scene ───────────────────────────────────────────────────────────
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	for i in 4:
		await physics_frame
	var world: Node = forest.find_child("World", false, false)
	var by_stage := [[], [], [], []]
	for n in world.get_children():
		if n is TreeNode and not n.is_queued_for_deletion():
			by_stage[int(n.stage)].append(n)
	print("[LIFE] trees by stage: %d saplings, %d young, %d mature, %d old" % [by_stage[0].size(), by_stage[1].size(), by_stage[2].size(), by_stage[3].size()])
	_check(by_stage[0].size() > 0 and by_stage[1].size() > 0 and by_stage[2].size() > 0 and by_stage[3].size() > 0, "every stage turns up in the woods")
	var sap: TreeNode = by_stage[0][0]
	sap.interact_from_manager()
	_check(not fs.is_felled(sap.node_id) and sap.get("_active_hud") == null, "a sapling can't be cut")
	var sap_art = sap.get_node_or_null("Art")
	_check(sap_art != null and sap_art._is_sapling(), "saplings draw as saplings")
	var young: TreeNode = by_stage[1][0]
	young._on_swing_resolved("good")
	_check(fs.is_felled(young.node_id), "a young tree comes down in one swing")
	var old_oak: TreeNode = null
	var mature_oak: TreeNode = null
	for n in by_stage[3]:
		if n.species_label == "Oak" and (n as Node2D).position.distance_to(Moonshine.STILL_POS) > 1500.0:
			old_oak = n
			break
	for n in by_stage[2]:
		if n.species_label == "Oak":
			mature_oak = n
			break
	_check(old_oak != null and mature_oak != null and old_oak.eff_hits() > mature_oak.eff_hits() and old_oak.eff_yield_per_hit() > mature_oak.eff_yield_per_hit(),
			"an old oak takes more swings and gives more wood per swing")
	if old_oak:
		var art = old_oak.get_node("Art")
		_check(art.size > float(art._base_size) * 1.2, "old trees stand bigger")
		var beam0: int = inv.get_count("beam")
		var oak0: int = inv.get_count("oak_wood")
		old_oak._hits_taken = old_oak.eff_hits() - 1
		old_oak._on_swing_resolved("good")
		_check(fs.is_felled(old_oak.node_id) and inv.get_count("beam") == beam0 + 2, "felling an old oak gives 2 long straight beams")
		_check(inv.get_count("oak_wood") - oak0 == old_oak.eff_yield_per_hit() + old_oak.eff_fell_bonus(), "… plus the big felling bonus")
		old_oak.interact_from_manager()
		_check(fs.is_dug(old_oak.node_id) and inv.get_count("oak_wood") - oak0 == old_oak.eff_yield_per_hit() + old_oak.eff_fell_bonus() + FS.DIG_WOOD,
				"E on the stump digs it out (+%d root wood)" % FS.DIG_WOOD)

	# ── birds ───────────────────────────────────────────────────────────────
	var birds: ForestBirds = world.get_node_or_null("ForestBirds")
	_check(birds != null and birds.flocks.size() >= 20, "flocks of birds about the woods (%d)" % (birds.flocks.size() if birds else 0))
	var player := world.get_node("Player") as Node2D
	if birds:
		var still_flock: Dictionary = {}
		var open_flock: Dictionary = {}
		for f in birds.flocks:
			if (f.pos as Vector2).distance_to(Moonshine.STILL_POS) < ForestBirds.STILL_R:
				still_flock = f
			elif open_flock.is_empty() and int(f.state) == 0 and (f.pos as Vector2).distance_to(Moonshine.STILL_POS) > 2000.0 \
					and not ForestGround.ground_at(f.pos) in [ForestGround.G.TALL, ForestGround.G.THICKET]:
				open_flock = f
		_check(not still_flock.is_empty(), "birds sit over the still's hollow")
		# a hiker puts them up near you → warning
		player.global_position = (open_flock.pos as Vector2) + Vector2(600, 0)
		var hk := Node2D.new()
		hk.name = "Hiker_test"
		world.add_child(hk)
		hk.global_position = (open_flock.pos as Vector2) + Vector2(-40, 0)
		# the forest's own hikers may have put some up already
		birds.warnings = 0
		birds._warn_t = 0.0
		birds._check_flush()
		_check(int(open_flock.state) == 1 and birds.warnings == 1, "a hiker puts the birds up — you get a warning")
		hk.queue_free()
		await process_frame
		open_flock.state = 0
		var fl0: int = birds.flushed_by_player   # (the wait above may have let you put up some other flock)
		# you put them up
		player.global_position = (open_flock.pos as Vector2) + Vector2(0, 60)
		birds._check_flush()
		_check(int(open_flock.state) == 1 and birds.flushed_by_player > fl0, "walk up to them and they fly")
		# over the hollow → suspicion
		var sus0: float = ms.suspicion
		player.global_position = (still_flock.pos as Vector2) + Vector2(0, 50)
		birds._check_flush()
		_check(ms.suspicion > sus0, "flushing them over the hollow gives you away (+%.1f suspicion)" % (ms.suspicion - sus0))
		# creeping through tall grass
		var tall_flock: Dictionary = {}
		for f in birds.flocks:
			if int(f.state) == 0:
				tall_flock = f
				break
		_check(ForestBirds.COVER_FLUSH_R < ForestBirds.FLUSH_R, "cover lets you creep closer (%d vs %d px)" % [int(ForestBirds.COVER_FLUSH_R), int(ForestBirds.FLUSH_R)])

	forest.queue_free()
	await process_frame
	fs.fell_log = []
	fs.born = {}
	fs._felled = {}
	print("[LIFE] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
