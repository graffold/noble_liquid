# brew_salts_test.gd — brewing salts (BrewSalts): which salt suits which beer,
# the perfect dose (by colour), the 94 ceiling, peak freshness, the notebook's
# clues, the popup before a brew, stock used, bought + mined.
# Run: godot --headless --path . --script res://scripts/tests/brew_salts_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[SALTS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fail += 1

func _popup(scene: Node):
	for c in scene.get_children():
		if c is BrewSaltsPopup and not c.is_queued_for_deletion():
			return c
	return null

func _run() -> void:
	await process_frame
	var ci = root.get_node("CraftingInventory")
	var ws = root.get_node("WaterState")
	ws.reset()
	for s in BrewSalts.ORDER:
		_check(ci.get_count(s) == 0, "%s: none to start with" % s)

	# ── which salt for which beer ────────────────────────────────────────────
	_check(BrewSalts.match_for("gypsum", "American IPA") == 1 and BrewSalts.match_for("gypsum", "Best Bitter") == 1, "gypsum: West Coast IPA + bitter")
	_check(BrewSalts.match_for("gypsum", "New England IPA") == -1, "gypsum is wrong for a hazy")
	_check(BrewSalts.match_for("calcium_chloride", "New England IPA") == 1 and BrewSalts.match_for("calcium_chloride", "American IPA") == -1, "calcium chloride: hazy yes, West Coast no")
	for st in ["Dry Irish Stout", "American Stout", "Oatmeal Stout", "American Porter", "English Porter"]:
		_check(BrewSalts.best_for(st) == "baking_soda", "sodium bicarbonate for %s" % st)
	for st in ["American IPA", "Pilsner (German)", "New England IPA"]:
		_check(BrewSalts.match_for("baking_soda", st) == -1, "sodium bicarbonate is wrong for %s" % st)
	_check(is_equal_approx(BrewSalts.mash_ph("Dry Irish Stout", "city", 100.0) - BrewSalts.mash_ph("Dry Irish Stout", "city"), BrewSalts.PH_SODA), "it raises the mash pH")

	# ── the perfect dose ─────────────────────────────────────────────────────
	for b in BeerStyleDatabase.all_styles():
		var st: String = b.style_name
		var r: Dictionary = BrewSalts.range_for(st)
		if SourBeer.is_sour_style(st):
			_check(r.is_empty() and BrewSalts.hint_for(st) == "" and SourFinish.hint_for(st) != "", "%s: no salt, its last points are SourFinish's" % st)
			continue
		var a := BrewSalts.perfect_ppm(st, b.srm_min)
		var z := BrewSalts.perfect_ppm(st, b.srm_max)
		var ok: bool = a >= r["lo"] and a <= r["hi"] and z >= r["lo"] and z <= r["hi"] and absf(a - z) > 20.0
		for w in Waters.TYPE_ORDER:      # on tap water or the right spring, some 5 ppm step is perfect
			for srm in [b.srm_min, (b.srm_min + b.srm_max) / 2.0, b.srm_max]:
				var add := roundf((BrewSalts.perfect_ppm(st, srm) - BrewSalts.water_ppm(r["salt"], w)) / 5.0) * 5.0
				if add <= 0.0 and w != "city" and Waters.match_for(w, st) <= 0:
					continue      # that water already holds too much for this beer
				ok = ok and add > 0.0 and BrewSalts.quality_adj({r["salt"]: add}, st, w, srm) == BrewSalts.BONUS
		if not ok:
			_check(false, "%s: %s %s to %s" % [st, r, a, z])
	for st in ["Irish Red Ale", "Irish Amber Lager", "American Amber Ale", "New England IPA"]:
		_check(Waters.best_for(st) == "round" and BrewSalts.best_for(st) == "calcium_chloride", "%s: the best spring and the salt agree" % st)
	var ideal := BrewSalts.perfect_ppm("Dry Irish Stout", 32.0)
	_check(BrewSalts.perfect_ppm("Dry Irish Stout", 38.0) > BrewSalts.perfect_ppm("Dry Irish Stout", 27.0) + 40.0, "a darker stout needs more")
	var pts: Array = [0.0, 20.0, 45.0, 60.0, 90.0, 170.0].map(func(d): return BrewSalts.quality_adj({"baking_soda": ideal + d}, "Dry Irish Stout", "city", 32.0))
	print("[SALTS]      stout, over by 0/20/45/60/90/170 ppm: ", pts)
	_check(pts[0] == 5.0 and pts[1] < 5.0 and pts[1] > 3.0 and pts[2] < pts[1] and pts[4] < 0.0 and pts[5] >= -BrewSalts.TOO_MUCH, "closer is better, too much costs points")
	_check(BrewSalts.check({"gypsum": 100.0}, "New England IPA", "city", 5.0)["pts"] == -BrewSalts.PENALTY, "wrong salt costs points")
	_check(BrewSalts.check({"baking_soda": ideal - 40.0}, "Dry Irish Stout", "limestone", 32.0)["say"] == "right", "hard water already holds some")

	# ── the score: 94, then the dose at its peak ─────────────────────────────
	var BQC = load("res://scripts/beer/beer_quality_calculator.gd")
	_check(BQC.ceiling(84.0) == 84.0 and BQC.ceiling(100.0) == 94.0 and BQC.ceiling(140.0) == 94.0 and BQC.ceiling(95.0) < 93.0, "everything else stops at 94")
	var best := {"target_style": "Dry Irish Stout", "actual_abv": 4.5, "actual_ibu": 35.0, "actual_srm": 32.0, "mash_temp_f": 150.0, "mash_time_min": 60, "body_score": 0.2,
		"malt_quality": 100.0, "hop_quality": 100.0, "water": "limestone", "brand_brews": 15}
	var sc := func(salts: Dictionary, days: int):
		var b = BQC.batch_from_data(best.merged({"salts": salts}))
		b.days_since_packaged = days
		return BQC.score(b)
	var plain = sc.call({}, 0)
	var dosed = sc.call({"baking_soda": ideal - 40.0}, 0)
	print("[SALTS]      best stout: no salt %.1f, perfect dose %.1f" % [plain.total_score, dosed.total_score])
	_check(plain.total_score > 90.0 and plain.total_score <= 94.0 and is_equal_approx(dosed.total_score, plain.total_score + 5.0) and dosed.judge_score() > 95.0, "only the perfect dose goes over 95")
	_check(sc.call({"baking_soda": ideal - 40.0}, 70).total_score <= 94.0, "and not once it's old")

	# ── peak freshness ───────────────────────────────────────────────────────
	_check(PeakFreshness.at("New England IPA", 10) == 1.0 and PeakFreshness.at("New England IPA", 24) == 0.0 and PeakFreshness.at("Helles Lager", 24) == 1.0, "hazies fade first")
	_check(PeakFreshness.at("American Barleywine", 2) < 0.5 and PeakFreshness.at("American Barleywine", 60) == 1.0, "a barleywine needs a month")
	var bd := best.duplicate()
	bd["target_style"] = "New England IPA"
	BQC.stamp(bd, dosed)
	bd["cellar_days"] = 4
	_check(is_equal_approx(BQC.aged(98.0, bd, 10.0), 98.0) and bd["age_state"] == "peak", "day 14: still all there (tank days count)")
	_check(BQC.aged(98.0, bd, 15.0) < 98.0 and bd["age_state"] == "old", "day 19: fading")
	_check(BQC.aged(80.0, {}, 90.0) == 80.0, "beer scored before this keeps its score")
	var keg = load("res://scripts/brewing/beer_keg.gd").new()
	var kd := best.duplicate()
	kd["target_style"] = "New England IPA"
	BQC.stamp(kd, dosed)
	kd["cellar_days"] = 0
	keg.batch_data = kd
	keg.quality_score = 98.0
	keg.state = 2
	keg.is_on_tap = true
	for d in 14:
		keg._on_day_changed(d)
	_check(is_equal_approx(keg.quality_score, 98.0), "keg: 98 for two weeks")
	for d in 30:
		keg._on_day_changed(d)
	_check(is_equal_approx(keg.quality_score, 93.0), "keg: then it drops to %.1f" % keg.quality_score)
	keg.free()

	# ── the notebook closes in on it ─────────────────────────────────────────
	var nb = root.get_node("BrewersNotebook")
	var wide: Array = BrewSalts.known_range("Dry Irish Stout", 32.0, [])
	_check(wide == [50.0, 200.0], "before you brew: the safe range")
	nb.note_salts("Dry Irish Stout", 32.0, BrewSalts.check({"baking_soda": 90.0}, "Dry Irish Stout", "city", 32.0))
	nb.note_salts("Dry Irish Stout", 36.0, BrewSalts.check({"baking_soda": 190.0}, "Dry Irish Stout", "city", 36.0))
	nb.note_salts("Dry Irish Stout", 32.0, BrewSalts.check({}, "Dry Irish Stout", "city", 32.0))
	var log: Array = nb.salt_log["Dry Irish Stout"]
	for srm in [26.0, 32.0, 39.0]:
		var k: Array = BrewSalts.known_range("Dry Irish Stout", srm, log)
		var p: float = BrewSalts.perfect_ppm("Dry Irish Stout", srm)
		_check(log.size() == 2 and k[0] >= 50.0 and k[1] - k[0] < 80.0 and k[0] <= p and p <= k[1], "SRM %d: notes say %d to %d (it's %.0f)" % [srm, k[0], k[1], p])
	_check(nb.entries["brewing_salts"].body.contains("YOUR DOSES"), "and they're in the Brewer's Notebook")
	nb.load_save_data(JSON.parse_string(JSON.stringify(nb.get_save_data())))
	_check(nb.salt_log["Dry Irish Stout"].size() == 2 and nb.entries["brewing_salts"].body.count("YOUR DOSES") == 1, "saved and loaded")

	# ── before a brew ────────────────────────────────────────────────────────
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var went := [0]
	var recipe := {"style": "Dry Irish Stout", "brewhouse_size": 5, "water_bbl": 5.0, "salts": {"gypsum": 50.0}}
	BrewSaltsPopup.ask_then(scene, recipe, func(): went[0] += 1)
	_check(went[0] == 1 and not recipe.has("salts"), "no salts in stock → no popup, straight on")
	ci.add("baking_soda", 5)
	BrewSaltsPopup.ask_then(scene, recipe, func(): went[0] += 1)
	await process_frame
	var pop = _popup(scene)
	_check(pop != null and went[0] == 1, "salts in stock → asks first")
	pop._cancel()
	await process_frame
	_check(went[0] == 1 and ci.get_count("baking_soda") == 5, "cancel: no brew, nothing used")
	BrewSaltsPopup.ask_then(scene, recipe, func(): went[0] += 1)
	await process_frame
	pop = _popup(scene)
	var slider: HSlider = pop.find_children("Dose_baking_soda", "HSlider", true, false)[0]
	slider.value = 120
	_check(pop._amount["baking_soda"].text == "+120 ppm (2 lb)" and pop._sum.text.contains("Mash pH"), "popup: %s, %s" % [pop._amount["baking_soda"].text, pop._sum.text])
	pop._continue()
	await process_frame
	_check(went[0] == 2 and recipe.get("salts", {}) == {"baking_soda": 120.0} and ci.get_count("baking_soda") == 5, "picked salts go on the recipe; stock is used when the brew starts")

	# ── the brew starts: stock used, and it reaches the beer ─────────────────
	var bm = load("res://scripts/brewing/brewhouse_manager.gd").new()
	scene.add_child(bm)
	await process_frame
	bm.active_recipe = recipe.duplicate(true)
	bm._draw_brew_water()
	_check(ci.get_count("baking_soda") == 3 and bm.active_recipe["salts"] == {"baking_soda": 120.0}, "5 BBL at 120 ppm uses 2 lb")
	_check(BrewSalts.lbs_for(100.0, 15.0) == 3 and BrewSalts.max_ppm(3, 15.0) == 100, "15 BBL at 100 ppm uses 3 lb")
	ci.remove("baking_soda", 3)
	bm._draw_brew_water()
	_check((bm.active_recipe["salts"] as Dictionary).is_empty(), "none left → none in the beer")
	var tank = load("res://scripts/brewing/fermentor_tank.gd").new()
	scene.add_child(tank)
	await process_frame
	tank.start_fermentation({"name": "Test", "style": "Dry Irish Stout", "yeast": "Pub Classic", "water": "city", "salts": {"baking_soda": 120.0}})
	_check(tank.batch_data.get("salts", {}) == {"baking_soda": 120.0}, "the batch in the tank remembers its salts")

	# ── buy + mine ───────────────────────────────────────────────────────────
	var cs = root.get_node("CaveState")
	var items: Array = CraftingDatabase.all_items().map(func(i): return i.inventory_var)
	var specials: Array = []
	for band in cs.BAND_SPECIALS:
		for sp in cs.BAND_SPECIALS[band]:
			specials.append(sp[0])
	for s in BrewSalts.ORDER:
		_check(items.has(s) and specials.has(s), "%s: in the inventory + in the cave rock" % s)
	print("[SALTS] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
