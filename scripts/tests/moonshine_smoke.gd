# moonshine_smoke.gd — the hidden still (MoonshineState + minigames + forest).
# Checks: the mash bill (corn, barley, wheat, rye, beets, potatoes) — sugar, malt
# and what's used; ferment overnight; fuel; the cuts (tight = fewer, better jars;
# wide = more, worse); suspicion (smoke day/night, trees near the still, quiet
# days, maxed signal); the Fri/Sat buyer (cap, price); Feed Co-op corn; sugar
# beets on the farm; the mash + cuts minigames; the still, buyer + potatoes in the
# real forest scene with the clearing free of trees; save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/moonshine_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[MOON] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _run() -> void:
	var ms = root.get_node("/root/MoonshineState")
	var ing = root.get_node("/root/IngredientInventory")
	var craft = root.get_node("/root/CraftingInventory")
	var tm = root.get_node("/root/TimeManager")
	var em = root.get_node("/root/EconomyManager")
	ms.reset()
	_ready_still(ms)   # fixed still + cave water + a charged pump (the valley gates are in cave_water_smoke)

	# ── ingredients ───────────────────────────────────────────────────────────
	var keys: Array = Moonshine.INGREDIENTS.map(func(d): return str(d.key))
	_check(keys.slice(0, 6) == ["corn", "barley", "wheat", "rye", "beet", "potato"] and keys.size() == 6 + FruitDB.FRUITS.size() and "apple" in keys and "sugarcane" in keys and "wild_fruit" in keys, "mash ingredients: grains, beets, potatoes + every FruitDB fruit")
	_check(is_equal_approx(Moonshine.malt_needed({"corn": 100.0, "beet": 100.0}), 12.0), "beets need no malt; 100 lb corn needs 12 lb")
	var s_perfect: float = Moonshine.sugar_for({"corn": 100.0, "beet": 100.0}, 1.0)
	var s_botched: float = Moonshine.sugar_for({"corn": 100.0, "beet": 100.0}, 0.0)
	_check(is_equal_approx(s_perfect, 81.0) and is_equal_approx(s_botched, 100.0 * 0.65 * 0.55 + 16.0),
			"a bad mash loses starch sugar, not beet sugar (%.1f vs %.1f lb)" % [s_perfect, s_botched])
	ing.add_raw_grain("barley", 100.0)
	ing.add_raw_grain("rye", 50.0)
	ing.add_raw_grain("sugar_beet", 50.0)
	craft.add("potatoes", 20)
	ing.two_row_lbs = 500.0
	_check(ms.can_mash({"wheat": 50.0}).find("wheat") >= 0, "not enough wheat → says so")
	var bill := {"barley": 100.0, "rye": 50.0, "beet": 50.0, "potato": 20.0}
	_check(ms.can_mash(bill).find("off-books malt") >= 0, "brewery 2-row is NOT used: needs off-books malt")
	ms.add_off_books("malt", 20.0)
	ms.add_off_books("barley", 30.0)      # skimmed barley gets used before the books
	_check(ms.can_mash(bill) == "" and is_equal_approx(ms.on_hand("barley"), 130.0), "barley + rye + beets + potatoes can mash")
	_check(ms.start_mash(bill, 0.9) == "", "mash in")
	_check(is_equal_approx(ms.off_books_lbs("barley"), 0.0) and is_equal_approx(ing.raw_grain("barley"), 30.0),
			"off-books barley used first (30), then 70 from the books")
	_check(is_equal_approx(ing.raw_grain("rye"), 0.0) and is_equal_approx(ing.raw_grain("sugar_beet"), 0.0)
			and craft.get_count("potatoes") == 0, "ingredients used")
	_check(is_equal_approx(20.0 - ms.off_books_lbs("malt"), 10.0 + 6.0 + 0.8) and is_equal_approx(ing.two_row_lbs, 500.0),
			"off-books malt converts the starch; brewery 2-row untouched")
	ing.consume_raw_grain("barley", 30.0)
	_check(ms.has_wash() and not ms.wash_ready() and ms.can_run().find("fermenting") >= 0, "wash ferments overnight")
	tm.spend_minutes(1440.0)
	_check(ms.wash_ready(), "next day: wash is ready")
	var fuel0: int = craft.get_count("charred_wood")
	if fuel0 > 0:
		craft.remove("charred_wood", fuel0)
	_check(ms.can_run().find("charred wood") >= 0, "needs charred wood to fire the still")

	# ── cuts ──────────────────────────────────────────────────────────────────
	var tight: Dictionary = Moonshine.grade_cut(0.36, 0.68, 0.35, 0.70, 40.0)
	var wide: Dictionary = Moonshine.grade_cut(0.05, 0.95, 0.35, 0.70, 40.0)
	_check(int(tight.star) == 5 and int(wide.star) <= 2 and int(wide.jars) > int(tight.jars),
			"tight cut %d jars %d★ · wide cut %d jars %d★" % [tight.jars, tight.star, wide.jars, wide.star])
	craft.add("charred_wood", 2)
	tm.hour = 12
	var pot: float = ms.potential_jars()
	var out: Dictionary = ms.run_still(0.36, 0.68, 0.35, 0.70)
	_check(not out.has("error") and ms.jars_of(str(out.style), int(out.star)) == int(out.jars) and str(out.style) == "moonshine" and int(out.jars) == int(floor(pot * 0.32)),
			"run the still: %d jars of %d★" % [int(out.jars), int(out.star)])
	_check(not ms.has_wash() and craft.get_count("charred_wood") == 1, "fermenter emptied, 1 charred wood burned")
	_check(is_equal_approx(ms.suspicion, ms.SUS_SMOKE_DAY), "daytime smoke: +8 suspicion")

	# ── suspicion ────────────────────────────────────────────────────────────
	ms.on_tree_felled(Moonshine.STILL_POS + Vector2(200, 0))
	_check(is_equal_approx(ms.suspicion, 13.0), "tree cut near the still: +5")
	ms.on_tree_felled(Vector2(200, 200))
	_check(is_equal_approx(ms.suspicion, 13.0), "tree cut far away: no change")
	ms.last_run_day = ms.today()
	ms._on_day_changed()
	_check(is_equal_approx(ms.suspicion, 13.0), "the night after a run: no drop")
	tm.spend_minutes(1440.0 * 2)
	ms._on_day_changed()
	_check(is_equal_approx(ms.suspicion, 9.0), "a quiet day: −4")
	var maxed := [false]
	ms.suspicion_maxed.connect(func(): maxed[0] = true)
	ms.add_suspicion(200.0, "test")
	_check(ms.suspicion == 100.0 and maxed[0], "caps at 100 and signals the agent")

	# ── buyer ────────────────────────────────────────────────────────────────
	ms.jars = {"bourbon|4": 20}
	var wd: int = tm.day_of_week()
	if wd in Moonshine.BUYER_DAYS:
		tm.spend_minutes(1440.0 * (7 - wd))      # move to Monday
	_check(ms.sell("bourbon", 4, 1).find("Fridays") >= 0, "buyer only comes Fri/Sat")
	while not (tm.day_of_week() in Moonshine.BUYER_DAYS):
		tm.spend_minutes(1440.0)
	var money0: float = em.money
	_check(ms.sell("bourbon", 4, 20) == "" and ms.jars_of("bourbon", 4) == 8, "takes 12 jars a day max")
	_check(is_equal_approx(em.money - money0, Moonshine.price_for(4, "bourbon") * 12) and Moonshine.price_for(4, "bourbon") > Moonshine.price_for(4), "4★ bourbon = $%d (plain moonshine $%d)" % [int(Moonshine.price_for(4, "bourbon")), int(Moonshine.price_for(4))])
	_check(ms.sell("bourbon", 4, 1).find("all he'll take") >= 0, "done for the day")

	# ── corn + beets ─────────────────────────────────────────────────────────
	var corn0: float = ing.raw_grain("corn")
	_check(ms.buy_corn(2) == "" and is_equal_approx(ing.raw_grain("corn") - corn0, 100.0), "Feed Co-op: 2 sacks = 100 lb corn")
	_check(FarmPlot.CropType.SUGAR_BEET in FarmPlot.plantable_crops(false, false) and FarmPlot.raw_key_for(FarmPlot.CropType.SUGAR_BEET) == "sugar_beet",
			"sugar beets plant on the farm, harvest to sugar_beet")
	_check(not (FarmPlot.CropType.SUGAR_BEET in FarmPlot.plantable_crops(true, false)), "not in winter")

	# ── minigames ────────────────────────────────────────────────────────────
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var got := [-2.0]
	var mm = MashMinigame.open(func(s: float): got[0] = s)
	await process_frame
	# a good player: steer to the middle of each band and hold it
	for i in 4000:
		if not is_instance_valid(mm) or mm._done:
			break
		var target: float = 190.0 if mm.stage == 0 else (150.0 if mm.stage == 1 else 70.0)
		var inp: float = clampf((target - mm.temp) / 6.0, -1.0, 1.0)
		mm.step(0.05, inp)
	_check(got[0] >= 0.75, "mash minigame: steady player scores %d%%" % int(got[0] * 100.0))
	await process_frame
	got[0] = -2.0
	var mm2 = MashMinigame.open(func(s: float): got[0] = s)
	await process_frame
	for i in 2000:
		if not is_instance_valid(mm2) or mm2._done:
			break
		mm2.step(0.05, 1.0 if i % 40 < 20 else -1.0)   # flailing
	_check(got[0] >= 0.0 and got[0] < 0.6, "flailing scores low (%d%%)" % int(got[0] * 100.0))
	await process_frame
	var res := [{}]
	var cg = CutsMinigame.open(30.0, 0.8, func(r: Dictionary): res[0] = r)
	await process_frame
	var h0: float = cg.hearts_start
	while cg.pos < h0 + 0.01:
		cg.advance(0.05)
	cg.press()
	while cg.pos < cg.hearts_end - 0.02:
		cg.advance(0.05)
	cg.press()
	await process_frame
	var r: Dictionary = res[0]
	_check(r.has("start") and float(r.start) >= h0 and float(r.end) <= float(r.hearts_end), "cuts minigame: press to start + stop jarring")
	_check(int(Moonshine.grade_cut(r.start, r.end, r.hearts_start, r.hearts_end, 30.0).star) >= 4, "a hearts-only cut grades 4–5★")

	# ── the forest scene ─────────────────────────────────────────────────────
	var forest = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	await process_frame
	await process_frame
	var world: Node = forest.get_node("World")
	var still = world.get_node_or_null("MoonshineStill")
	_check(still != null and (still.position as Vector2).is_equal_approx(Moonshine.STILL_POS), "the still sits in its forest clearing")
	_check(world.get_node_or_null("MoonshineBuyer") != null, "the buyer's spot is next to it")
	var crowded := 0
	var potatoes := 0
	for n in world.get_children():
		if n == still or n.name in ["StillClearing", "MoonshineBuyer", "CaveBackExit", "StillValley", "PantryHatch"] or n.is_in_group("hidden_patches") or not (n is Node2D) or n.is_queued_for_deletion():
			continue
		if (n as Node2D).position.distance_to(Moonshine.STILL_POS) < Moonshine.STILL_CLEAR_RADIUS:
			crowded += 1
		if str(n.get("yield_var")) == "potatoes":
			potatoes += 1
	_check(crowded == 0, "nothing else in the clearing")
	_check(potatoes >= 2, "potatoes to dig in the forest (%d spots)" % potatoes)
	var fruits := {}
	for n in world.get_children():
		var yv := str(n.get("yield_var")) if n.get("yield_var") != null else ""
		if yv != "":
			fruits[yv] = true
	var missing: Array = FruitDB.forest_keys().filter(func(k): return not fruits.has(str(FruitDB.FRUITS[k].item)))
	_check(missing.is_empty(), "every wild fruit has patches in the forest (missing: %s)" % [missing])

	# ── liquor styles ────────────────────────────────────────────────────────
	var nat := func(bill: Dictionary) -> String:
		return str(Moonshine.natural_style(bill).style)
	_check(nat.call({"corn": 60.0, "rye": 25.0, "barley": 15.0}) == "bourbon", "60% corn = bourbon")
	_check(nat.call({"corn": 85.0, "barley": 15.0}) == "corn_whiskey", "85% corn = corn whiskey")
	_check(nat.call({"corn": 50.0, "rye": 50.0}) == "moonshine", "50/50 corn-rye = moonshine (nothing over 51%)")
	_check(nat.call({"rye": 60.0, "corn": 40.0}) == "rye_whiskey", "60% rye = rye whiskey")
	_check(nat.call({"wheat": 70.0, "barley": 30.0}) == "wheat_whiskey", "70% wheat = wheat whiskey")
	_check(nat.call({"barley": 100.0}) == "malt_whiskey", "all barley = malt whiskey")
	_check(nat.call({"apple": 40.0, "pear": 20.0, "beet": 40.0}) == "applejack", "60% fruit, mostly apples = applejack")
	_check(nat.call({"cherry": 30.0}) == "kirsch" and nat.call({"pear": 10.0}) == "pear_brandy" and nat.call({"peach": 10.0}) == "peach_brandy",
			"cherries = kirsch, pears = poire, peaches = peach brandy")
	_check(nat.call({"beet": 100.0}) == "sugar_shine", "beets = sugar shine")
	_check(str(Moonshine.style_for({"potato": 20.0}, "vodka", 4).style) == "vodka", "a clean 4★ potato run as vodka = vodka")
	_check(str(Moonshine.style_for({"potato": 20.0}, "vodka", 3).style) == "moonshine", "a 3★ cut isn't clean enough: moonshine")
	_check(str(Moonshine.style_for({"corn": 60.0, "rye": 40.0}, "gin", 5).style) == "gin", "gin from any clean run")
	# a real gin run: herbs used only when it comes out as gin
	craft.add("apples", 200)
	craft.add("wild_herbs", 2)
	ms.wash = {}
	ms.start_mash({"apple": 200.0}, 1.0)
	tm.spend_minutes(1440.0)
	craft.add("charred_wood", 1)
	_check(ms.can_run("gin").find("wild herbs") >= 0, "gin needs 3 wild herbs")
	craft.add("wild_herbs", 1)
	var g: Dictionary = ms.run_still(0.36, 0.68, 0.35, 0.70, "gin")
	_check(str(g.style) == "gin" and ms.jars_of("gin", int(g.star)) == int(g.jars) and craft.get_count("wild_herbs") == 0,
			"clean gin run: %d jars of %d★ gin, herbs used" % [int(g.jars), int(g.star)])
	ms.jars = {}
	ms.add_jars("kirsch", 5, 2)
	ms.add_jars("moonshine", 2, 3)
	var ents: Array = ms.jar_entries()
	_check(str(ents[0].style) == "kirsch" and Moonshine.price_for(5, "kirsch") > Moonshine.price_for(5, "moonshine"), "jar list: best styles first, kirsch pays more")

	# ── recipes: all-grain (off the books) vs mixed ──────────────────────────
	ms.wash = {}
	ms.off_books = {}
	ing.add_raw_grain("corn", 100.0)          # LOGGED corn
	craft.add("apples", 20)
	ms.add_off_books("malt", 50.0)
	_check(ms.can_mash({"corn": 50.0}, "all_grain").find("off the books") >= 0, "all-grain won't touch logged corn")
	ms.add_off_books("corn", 60.0)
	_check(ms.can_mash({"apple": 10.0, "corn": 50.0}, "all_grain").find("isn't grain") >= 0, "all-grain refuses fruit")
	_check(is_equal_approx(ms.available_for("all_grain", "corn"), 60.0) and ms.available_for("all_grain", "apple") == 0.0,
			"all-grain sees only off-books grain (60 lb corn)")
	var logged_corn: float = ing.raw_grain("corn")
	_check(ms.start_mash({"corn": 60.0}, 0.8, "all_grain") == "" and is_equal_approx(ing.raw_grain("corn"), logged_corn)
			and ms.off_books_lbs("corn") < 0.01, "all-grain mash used only the stash")
	_check(str(ms.wash.recipe) == "all_grain", "wash remembers its recipe")
	ms.wash = {}
	_check(ms.can_mash({"apple": 20.0, "corn": 30.0}, "mixed") == "", "mixed takes grain + fruit")

	# ── hidden forest patches ────────────────────────────────────────────────
	ms.patches = {}
	craft.remove("potatoes", craft.get_count("potatoes"))
	_check(ms.plant_patch(0, "potato").find("seed") >= 0, "need seed potatoes to plant")
	craft.add("potatoes", 5)
	_check(ms.plant_patch(0, "potato") == "" and craft.get_count("potatoes") == 0, "planted potatoes (5 lb used as seed)")
	_check(ms.plant_patch(0, "apple").find("already") >= 0, "one crop per patch")
	_check(not ms.patch_ready(0) and ms.harvest_patch(0) != "", "not ready yet")
	tm.spend_minutes(1440.0 * 5)
	_check(ms.patch_ready(0) and ms.harvest_patch(0) == "" and craft.get_count("potatoes") == 60 and ms.patch(0).is_empty(),
			"5 days → 60 lb potatoes, patch empty again")
	craft.add("cherries", 5)
	ms.plant_patch(1, "cherry")
	tm.spend_minutes(1440.0 * 9)
	var ch0: int = craft.get_count("cherries")
	_check(ms.harvest_patch(1) == "" and craft.get_count("cherries") - ch0 == 35 and not ms.patch(1).is_empty(), "cherry tree fruits and stays")
	_check(not ms.patch_ready(1) and ms.patch_days_left(1) == 3, "fruits again in 3 days")
	var pd: Dictionary = JSON.parse_string(JSON.stringify(ms.get_save_data()))
	ms.patches = {}
	ms.load_save_data(pd)
	_check(str(ms.patch(1).get("crop", "")) == "cherry", "patches survive save/load")
	var patch_nodes := 0
	for n in world.get_children():
		if n.is_in_group("hidden_patches"):
			patch_nodes += 1
	_check(patch_nodes == Moonshine.PATCH_POSITIONS.size(), "%d hidden patches in the forest" % patch_nodes)

	# ── skimming at harvest ──────────────────────────────────────────────────
	ms.reset()
	var fs = root.get_node("/root/FarmState")
	var barley0: float = ing.raw_grain("barley")
	var normal: float = FarmPlot.yield_for(FarmPlot.CropType.BARLEY)
	var setup_cell := func(rot: float) -> void:
		var c: Dictionary = fs.cells[0]
		c["state"] = FarmPlot.PlotState.HARVESTABLE
		c["crop_type"] = FarmPlot.CropType.BARLEY
		c["rotation_mult"] = rot
		c["water_penalty"] = 0.0
		c["amendment"] = 0
	setup_cell.call(1.1)    # a good rotation: 10% over the usual yield
	var logged: float = fs.harvest(0, "extra")
	_check(is_equal_approx(logged, normal) and is_equal_approx(ms.off_books_lbs("barley"), normal * 0.1)
			and is_equal_approx(ing.raw_grain("barley") - barley0, normal), "log the usual %d lb, skim the extra %.0f lb" % [int(normal), normal * 0.1])
	_check(is_equal_approx(ms.underreported_lbs, 0.0), "skimming only the extra isn't an under-report")
	setup_cell.call(1.0)    # nothing extra
	fs.harvest(0, "extra")
	_check(is_equal_approx(fs.last_skim_lbs, 0.0), "no extra → nothing skimmed")
	setup_cell.call(1.0)
	fs.harvest(0, "pct5")
	_check(is_equal_approx(fs.last_skim_lbs, normal * 0.05) and ms.underreported_lbs > 0.0, "skim 5% = logged below normal (risky, tallied)")

	# ── malting it off the books ─────────────────────────────────────────────
	var mh = root.get_node("/root/MaltHouseState")
	mh.batch = {}
	var srcs: Array = mh.available_sources().filter(func(s): return int(s.star) == MaltHouseState.OFF_BOOKS_STAR)
	_check(srcs.size() == 1 and str(srcs[0].key) == "barley", "malt house lists the skimmed barley (off the books)")
	var malt_var: String = mh.producible_malts("barley")[0].inventory_var
	var stash: float = ms.off_books_lbs("barley")
	_check(mh.start_batch("barley", MaltHouseState.OFF_BOOKS_STAR, stash, malt_var) == "" and ms.off_books_lbs("barley") < 0.01,
			"off-books malting batch started from the stash")
	mh.batch["day_started"] = int(mh.batch["day_started"]) - 2
	var bags_before: float = float(ing.get(malt_var)) if ing.get(malt_var) != null else 0.0
	var msg: String = mh.collect_to_bags()
	_check(ms.off_books_lbs("malt") > 0.0 and msg.find("off the books") >= 0, "finished malt goes to the still's stash: %s" % msg)
	# shrink on a normal batch
	ing.add_raw_grain("barley", 100.0, 60.0)
	var star3: int = MaltQuality.star_count(60.0)
	_check(mh.start_batch("barley", star3, 100.0, malt_var) == "", "normal batch")
	mh.batch["day_started"] = int(mh.batch["day_started"]) - 2
	var out_lbs: float = float(mh.batch.out_lbs)
	var stashed0: float = ms.off_books_lbs("malt")
	mh.collect_to_bags(true)
	_check(is_equal_approx(ms.off_books_lbs("malt") - stashed0, out_lbs * 0.05) and is_equal_approx(ms.shrink_lbs, out_lbs * 0.05),
			"bag it + log 5% shrink → stashed off the books")

	# ── save ─────────────────────────────────────────────────────────────────
	ms.jars = {"3": 5}
	ms.suspicion = 42.0
	var data: Dictionary = JSON.parse_string(JSON.stringify(ms.get_save_data()))
	ms.reset()
	ms.load_save_data(data)
	_check(ms.jars_of("moonshine", 3) == 5 and is_equal_approx(ms.suspicion, 42.0), "old star-only jars load as moonshine; suspicion saved")
	_check(ms.off_books_lbs("malt") > 0.0 and ms.underreported_lbs > 0.0, "off-books stash + paper-trail tallies survive save/load")

	ms.reset()
	print("[MOON] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)

func _ready_still(ms) -> void:
	ms.still_found = true
	ms.still_fixed = true
	ms.cave_water_piped = true
	ms.cave_pump = true
	ms.cave_pump_charge = 100.0
	var ci_jars = root.get_node("/root/CraftingInventory")
	if int(ci_jars.get_count("mason_jar")) < 500:
		ci_jars.add("mason_jar", 500)   # runs use up jars now (11-26) — plenty for these tests
