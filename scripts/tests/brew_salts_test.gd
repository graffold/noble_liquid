# brew_salts_test.gd — brewing salts (BrewSalts): which salt suits which beer,
# mash pH, the score, the popup before a brew, stock used, bought + mined.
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
		_check(BrewSalts.match_for("baking_soda", st) == 1, "baking soda helps %s on town water (pH %.2f)" % [st, BrewSalts.mash_ph(st, "city")])
		_check(BrewSalts.match_for("baking_soda", st, "limestone") <= 0, "…but isn't needed on hard cave water")
	for st in ["American IPA", "Pilsner (German)", "New England IPA"]:
		_check(BrewSalts.match_for("baking_soda", st) == -1, "baking soda is wrong for %s" % st)
	_check(is_equal_approx(BrewSalts.mash_ph("Dry Irish Stout", "city", true) - BrewSalts.mash_ph("Dry Irish Stout", "city"), BrewSalts.PH_SODA), "baking soda raises the mash pH")

	# ── score ────────────────────────────────────────────────────────────────
	var BQC = load("res://scripts/beer/beer_quality_calculator.gd")
	var sc := func(water: String, salts: Array, st: String):
		return BQC.score(BQC.batch_from_data({"target_style": st, "water": water, "salts": salts}))
	var plain = sc.call("city", [], "American IPA")
	var salted = sc.call("city", ["gypsum"], "American IPA")
	_check(plain.salt_adj == 0.0 and is_equal_approx(salted.total_score - plain.total_score, BrewSalts.BONUS), "gypsum on town water: IPA +5")
	_check(BrewSalts.BONUS < Waters.MATCH_BONUS, "a salt is worth less than the right spring")
	var both = sc.call("gypsum", ["gypsum"], "American IPA")
	_check(is_equal_approx(both.water_adj + both.salt_adj, BrewSalts.TOTAL_CAP), "spring + salt caps at +10")
	_check(sc.call("city", ["baking_soda"], "American IPA").salt_adj == -BrewSalts.PENALTY, "wrong salt costs points")
	_check(BQC.score(BQC.batch_from_data({"target_style": "American IPA"})).salt_adj == 0.0, "old saved beer: no change")

	# ── before a brew ────────────────────────────────────────────────────────
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var went := [0]
	var recipe := {"style": "Dry Irish Stout", "brewhouse_size": 5, "water_bbl": 5.0, "salts": ["gypsum"]}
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
	pop._pick("baking_soda", true)
	_check(pop._sum.text.contains("+5"), "popup shows what it does: %s" % pop._sum.text)
	pop._continue()
	await process_frame
	_check(went[0] == 2 and recipe.get("salts", []) == ["baking_soda"] and ci.get_count("baking_soda") == 5, "picked salts go on the recipe; stock is used when the brew starts")

	# ── the brew starts: stock used, and it reaches the beer ─────────────────
	var bm = load("res://scripts/brewing/brewhouse_manager.gd").new()
	scene.add_child(bm)
	await process_frame
	bm.active_recipe = recipe.duplicate(true)
	bm._draw_brew_water()
	_check(ci.get_count("baking_soda") == 4 and bm.active_recipe["salts"] == ["baking_soda"], "5 BBL brew uses 1 lb")
	_check(BrewSalts.dose_lbs(15.0) == 3, "15 BBL uses 3 lb")
	ci.remove("baking_soda", 4)
	bm._draw_brew_water()
	_check((bm.active_recipe["salts"] as Array).is_empty(), "none left → none in the beer")
	var tank = load("res://scripts/brewing/fermentor_tank.gd").new()
	scene.add_child(tank)
	await process_frame
	tank.start_fermentation({"name": "Test", "style": "Dry Irish Stout", "yeast": "Pub Classic", "water": "city", "salts": ["baking_soda"]})
	_check(tank.batch_data.get("salts", []) == ["baking_soda"], "the batch in the tank remembers its salts")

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
