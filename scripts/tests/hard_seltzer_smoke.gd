# hard_seltzer_smoke.gd — hard seltzer from recipe to score: the sugar-wash brew day, real fruit
# (color + calories), flavorings bought / mixed / steeped / handed to a company, and the menus.
# Run: godot --headless --path . --script res://scripts/tests/hard_seltzer_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[SELTZER] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fail += 1

func _find_button(at: Node, text: String) -> Button:
	for c in at.find_children("*", "Button", true, false):
		if text in c.text and not c.is_queued_for_deletion():
			return c
	return null

func _run() -> void:
	await process_frame
	var S = load("res://scripts/brewing/seltzer.gd")
	var BQC = load("res://scripts/beer/beer_quality_calculator.gd")
	var BSD = load("res://scripts/data/beer_style_database.gd")
	var BK = load("res://scripts/beer/brand_knowledge.gd")
	var fs = root.get_node("FlavorSupplyState")
	var inv = root.get_node("IngredientInventory")
	var ci = root.get_node("CraftingInventory")
	var em = root.get_node("EconomyManager")
	var tm = root.get_node("TimeManager")
	var bl = root.get_node("BrewLog")
	fs.load_save_data({})
	em.money = 100000.0
	bl.all_brews = []

	# ── the sums ─────────────────────────────────────────────────────────────
	var lbs: float = S.sugar_lbs(5.0, 1.0)
	_check(lbs > 26.0 and lbs < 31.0, "5%% ABV takes %.0f lb of dextrose a barrel" % lbs)
	var og: float = S.og_for(5.0)
	var plain: int = S.calories(og, og * 0.02)
	_check(plain >= 95 and plain <= 110, "a plain 5%% seltzer is about 100 calories (%d)" % plain)
	_check(S.calories(S.og_for(8.0), S.og_for(8.0) * 0.02) > plain + 40, "stronger means more calories")
	_check(BSD.get_style("Hard Seltzer") != null and not BSD.all_styles().any(func(s): return s.style_name == "Hard Seltzer"),
		"it's a style, but not one of the beers")

	_check(32.0 / S.FULL_OZ >= 20.0, "a bottle flavors four 5 bbl batches or more")

	# ── the three companies ──────────────────────────────────────────────────
	var prices: Array = fs.SUPPLIER_ORDER.map(func(s): return fs.price_per_bottle(s, "lime"))
	var stars: Array = fs.SUPPLIER_ORDER.map(func(s): return fs.SUPPLIERS[s]["star"])
	_check(prices[0] < prices[1] and prices[1] < prices[2] and stars == [2, 3, 4], "cheap, mid and high quality: %s" % [prices])
	_check(fs.place_order("orchard", "pineapple", 4) == "" and fs.place_order("orchard", "lime", 4) == "" and fs.total_oz("lime") == 128.0, "Orchard delivers the same day")
	_check(fs.place_order("golden", "cherry", 1) == "" and fs.total_oz("cherry") == 0.0, "Golden Grove takes a couple of days")
	fs.pending_orders[0]["arrival_day"] = tm.total_day_count()
	fs._check_deliveries()
	_check(fs.stock["cherry"] == {"4.0": 32.0} and fs.pending_orders.is_empty(), "…and it's 4★")
	_check(fs.place_order("orchard", "mine_1", 1) != "", "nobody sells a flavor that doesn't exist")

	# ── mix one and name it ──────────────────────────────────────────────────
	_check(fs.suggest_name(["Pineapple", "Lime"]) == "Pineapple-Lime" and fs.suggest_name(["a", "b", "c"]) == "Fruit Punch", "it suggests a name")
	_check(fs.create_blend("Nope", {"lime": 1}, 16.0) == "" and fs.create_blend("Nope", {"lime": 1, "mango": 1}, 16.0) == "", "a blend needs two flavors you have")
	var mix: String = fs.create_blend("Beach Day", {"pineapple": 2, "lime": 1}, 48.0)
	_check(fs.item_name(mix) == "Beach Day" and absf(fs.total_oz(mix) - 48.0) < 0.1 and absf(fs.total_oz("pineapple") - 96.0) < 0.1 and absf(fs.total_oz("lime") - 112.0) < 0.1,
		"2 parts pineapple + 1 part lime = 48 oz of Beach Day")
	var notes: Dictionary = fs.item_notes(mix)
	_check(absf(notes["pineapple"] - 0.667) < 0.01 and absf(notes["lime"] - 0.333) < 0.01, "it tastes of both")
	_check(fs.mix_again(mix, 32.0) == "" and absf(fs.total_oz(mix) - 80.0) < 0.1, "mix it again any time")
	var mix2: String = fs.create_blend("Beach Day", {mix: 1, "cherry": 1}, 16.0)
	_check(fs.item_name(mix2) == "Beach Day 2" and is_equal_approx(fs.lots().filter(func(l): return l["key"] == mix2)[0]["star"], 3.5), "a blend can go in a blend: half 3★, half 4★ is 3.5★")

	# ── steep your own, then hand it off ─────────────────────────────────────
	inv.extract_alcohol_oz = 0.0
	ci.add("wild_strawberries", -ci.get_count("wild_strawberries"))
	var carry = root.get_node("CarryState")
	carry.lots = []
	carry.add("wild_strawberries", 20.0)                       # grown in the greenhouse
	carry.add("wild_strawberries", 20.0, false, true)          # picked in the woods
	_check(carry.lots.size() == 2, "wild and greenhouse fruit don't mix in the basket")
	carry.unload_to_brewery()
	tm.current_season = FruitDB.SPRING
	_check(fs.jar_grade({"strawberry": 20}) == {"fresh": 1.0, "season": 1.0}, "a jar takes the best first: wild strawberries, in spring")
	_check(absf(fs.jar_grade({"strawberry": 40})["season"] - 0.5) < 0.01, "greenhouse ones get no credit for the season")
	tm.current_season = FruitDB.FALL
	_check(fs.jar_grade({"strawberry": 20})["season"] == 0.0, "nobody's strawberries are in season in the fall")
	tm.current_season = FruitDB.SPRING
	var old_lot: Dictionary = carry.new_lot("wild_strawberries", 5.0, false, true)
	carry.age_lot(old_lot, carry.RATE_PANTRY * 5.0, false)
	_check(absf(carry.freshness(old_lot) - 0.5) < 0.01 and carry.freshness(carry.new_lot("wild_strawberries", 5.0, true, true)) == 0.5, "old fruit and fruit picked green are worth less")
	_check("alcohol" in fs.steep_block({"strawberry": 10}), "it takes food-grade alcohol")
	inv.extract_alcohol_oz = 500.0
	_check(fs.start_jar("Grandma's Patch", {"strawberry": 10}) == "" and ci.get_count("wild_strawberries") == 30 and inv.extract_alcohol_oz == 340.0, "10 lb of strawberries and 160 oz of alcohol in a jar")
	_check(fs.strain(0) != "" and fs.jars.size() == 1, "not ready on day 0")
	_check([13, 14, 21, 28, 90].map(func(d): return fs.steep_star(d, 1.0, 1.0)) == [0.0, 4.0, 4.5, 5.0, 5.0], "the best fruit: 4★ in two weeks, 5★ in four")
	_check(fs.steep_star(28, 1.0, 0.0) == 4.0 and fs.steep_star(28, 0.5, 0.0) == 3.5 and fs.steep_star(14, 0.0, 0.0) == 2.0, "time alone isn't enough: fresh fruit and the season count too")
	fs.jars[0]["start_day"] = tm.total_day_count() - 28
	fs._on_hour_changed(0)
	_check(fs.strain(0) == "" and fs.jars.is_empty(), "strained after four weeks")
	var own: String = fs.formulas.keys().filter(func(k): return fs.formulas[k]["kind"] == "own")[0]
	_check(fs.stock[own] == {"5.0": 10.0} and fs.item_notes(own) == {"strawberry": 1.0}, "10 oz of 5★ Grandma's Patch")
	_check(fs.start_jar(fs.item_name(own), fs.formulas[own]["parts"], true) == "", "steep it again")
	fs.jars[0]["start_day"] = tm.total_day_count() - 14
	_check(ci.get_count("wild_strawberries") == 20 and fs.fruit_grade("wild_strawberries", 20)["wild"] == 0.0, "the wild ones went into the jars")
	ci.remove("wild_strawberries", 15)
	_check(fs.fruit_grade("wild_strawberries", 5)["fresh"] == 1.0, "fruit used elsewhere comes off the books")
	ci.add("wild_strawberries", 15)
	fs.strain(0)
	_check(fs.stock[own] == {"5.0": 10.0, "4.0": 10.0} and fs.formulas.size() == 3, "same recipe, a younger batch")
	_check(fs.place_order("zip", own, 1) != "", "a company can't make it until you hand it over")
	var cash: float = em.money
	_check(fs.hand_off("zip", own) == "" and em.money < cash and fs.hand_off("zip", own) != "", "Zip takes it on, for a fee, once")
	_check(fs.catalog("zip").any(func(c): return c["key"] == own) and not fs.catalog("golden").any(func(c): return c["key"] == own), "only Zip lists it")
	_check(fs.price_per_bottle("zip", own) > fs.price_per_bottle("zip", "lime") and fs.delivery_days("zip", own) >= 1, "a bit more, and a day longer, than a stock flavor")
	fs.place_order("zip", own, 1)
	fs.pending_orders[0]["arrival_day"] = 0
	fs._check_deliveries()
	_check(fs.stock[own].get("2.0") == 32.0, "made at Zip's quality: 2★")

	# ── save and load, through JSON like a real save ─────────────────────────
	var lots_txt := func() -> String:      # (JSON trims a few decimals and reorders the notes)
		var out := ""
		for l in fs.lots():
			var notes_of: Array = l["notes"].keys()
			notes_of.sort()
			out += "%s %s %.2f %.2f %s\n" % [l["key"], l["name"], l["star"], l["oz"], notes_of.map(func(k): return "%s %.3f" % [k, l["notes"][k]])]
		return out
	var before: String = lots_txt.call()
	fs.load_save_data(JSON.parse_string(JSON.stringify(fs.get_save_data())))
	_check(lots_txt.call() == before and fs.item_name(own) == "Grandma's Patch" and fs.makes("zip", own), "it all survives a save")
	_check(fs.create_blend("After Load", {"pineapple": 1, "lime": 1}, 16.0) == "mine_4", "new recipes don't overwrite old ones")

	# ── brew day ─────────────────────────────────────────────────────────────
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var bm = load("res://scripts/brewing/brewhouse_manager.gd").new()
	scene.add_child(bm)
	var tank = load("res://scripts/brewing/fermentor_tank.gd").new()
	scene.add_child(tank)
	await process_frame
	var Menu = load("res://scripts/ui/brewhouse_menu.gd")
	var r: Dictionary = S.recipe("Porch Light", 5.0, 5, "ff88aaff")
	var big: Dictionary = Menu.scale_recipe_data(r, 15, "2-roller")
	_check(absf(big["sugar_lbs"] - r["sugar_lbs"] * 3.0) < 0.1 and big["est_volume"] == "15.0 BBL", "it scales to a bigger brewhouse")
	inv.dextrose_lbs = 0.0
	inv.yeast_nutrient_oz = 0.0
	_check("dextrose" in S.missing(r, inv) and not "nutrient" in S.missing(r, inv), "it says what you're short of. Turbo needs no nutrient")
	var other: Dictionary = r.merged({"yeast_name": "Pacific Hoppy"})
	_check("nutrient" in S.missing(other, inv), "any other yeast does")
	inv.dextrose_lbs = 200.0
	inv.yeast_nutrient_oz = 16.0
	_check(S.missing(r, inv) == "", "and when you're not")
	_check(bm.start_seltzer(r), "the brew starts")
	S.use_up(other, inv)
	_check(inv.dextrose_lbs < 60.0 and inv.yeast_nutrient_oz == 11.0, "sugar and nutrient used")
	_check(bm.current_step == bm.BrewStep.HEAT_TO_BOIL and bm.is_vessel_empty("mash_tun") and not bm.is_vessel_empty("boil_kettle"), "no mash: straight to the boil kettle")
	bm.complete_step()
	_check(bm.check_prereq(bm.BrewStep.BOIL) == "", "no hops needed")
	bm.start_boil(60.0)
	_check(bm._boil_target_min == 10.0 and bm.get_boil_additions().is_empty(), "a 10 minute boil")
	bm._boil_elapsed_sec = 9999.0
	bm._process(0.01)
	_check(bm.current_step == bm.BrewStep.KNOCKOUT, "no whirlpool: on to knockout")
	bm.ko_target_override = tank
	bm.active_recipe["water"] = "city"
	bm._finish_brew()
	_check(not bm.grain_out_pending and bm.is_vessel_empty("mash_tun"), "no spent grain")
	_check(tank.recipe_name == "Porch Light" and tank.current_bbl > 4.5 and absf(tank.actual_abv - 5.0) < 0.05 and tank.actual_ibu == 0.0, "%.1f bbl at %.1f%%" % [tank.current_bbl, tank.actual_abv])
	_check(tank.batch_data["true_to_brand"] > 95.0, "true to brand %.0f" % tank.batch_data["true_to_brand"])

	# ── Turbo yeast ──────────────────────────────────────────────────────────
	var YD = load("res://scripts/data/yeast_database.gd")
	var turbo = YD.get_yeast_by_display("Turbo")
	_check(turbo != null and turbo.flavor_notes.is_empty() and load("res://scripts/data/flavor_assignments.gd").yeast_notes("Turbo", 95.0).is_empty(), "Turbo makes no esters, even hot")
	_check(YD.all_yeasts().all(func(y): return y.attenuation <= turbo.attenuation), "and ferments driest of all, so strong beers get stronger")
	var fam: int = BSD.YeastFamily.TURBO
	_check(BSD.get_yeast_penalty("Hard Seltzer", fam) == 0.0 and BSD.get_yeast_penalty("Hard Seltzer", BSD.YeastFamily.PACIFIC_HOP) > 0.0, "it's the seltzer yeast")
	_check(BSD.get_yeast_penalty("American Barleywine", fam) == 0.0 and BSD.get_yeast_penalty("American Lager", fam) <= 0.05 and BSD.get_yeast_penalty("Hefeweizen", fam) >= 0.2,
		"right for strong beers, fine in clean ones, wrong where the yeast is the flavor")
	_check(BSD.all_styles().all(func(s): return BSD.get_yeast_penalty(s.style_name, fam) >= 0.0), "and it can go in any beer")

	# ── cold side: color, calories, dose ─────────────────────────────────────
	tank.state = tank.FermentorState.READY
	tank.current_plato = tank.fg_plato
	_check(S.color_of(tank.batch_data) == S.CLEAR, "clear as water")
	var bare: int = S.calories_of(tank.batch_data, tank.og_plato, tank.fg_plato)
	var fi = load("res://scripts/brewing/fermentor_interaction.gd").new()
	tank.add_child(fi)
	fi._open_fruit_popup()
	var ask: String = " ".join(scene.get_node("BrewAddPopup").find_children("*", "Label", true, false).map(func(l): return l.text))
	_check("Calories %d" % bare in ask and not "Aim for" in ask, "the Add Fruit popup shows calories, not a gravity to hit")
	scene.get_node("BrewAddPopup").free()
	fi.free()
	tank.add_fruit("strawberry", 20.0)
	tank.current_plato = tank.fg_plato
	var pink: Color = S.color_of(tank.batch_data)
	_check(pink.r > pink.g + 0.2 and pink.r > pink.b + 0.2, "strawberries turn it pink")
	var fruity: int = S.calories_of(tank.batch_data, tank.og_plato, tank.fg_plato)
	_check(fruity > bare, "and add calories (%d to %d)" % [bare, fruity])
	var lots: Dictionary = tank.fruit_preview("mango", 75.0)
	_check(S.calories_of(tank.batch_data, lots.og, lots.fg, tank.fruit_totals("mango", 75.0)) > fruity + 7, "a tank full of mango adds a lot more (%d)" % S.calories_of(tank.batch_data, lots.og, lots.fg, tank.fruit_totals("mango", 75.0)))
	_check(load("res://scripts/brewing/sour_beer.gd").fruit_aim(tank.batch_data) < 0.0, "no hunting for a sweet final gravity")
	var FD = load("res://scripts/brewing/flavor_dose.gd")
	var had_oz: float = fs.total_oz("lime")
	FD.open(tank, "FMT #1", tank.batch_data, tank.current_bbl, func(): pass)
	var pop = scene.get_node("BrewAddPopup")
	while not "Lime" in pop._choice_lbl.text:
		pop._set_choice(pop._choice + 1)
	pop._do_add()
	await process_frame
	var dose: Dictionary = tank.batch_data["flavor_doses"][0]
	_check(dose["name"] == "Lime" and absf(dose["oz_bbl"] - 0.5) < 0.05 and fs.total_oz("lime") < had_oz, "half an ounce a barrel of lime from the shelf")
	_check(tank.batch_data["flavor_profile"].get("lime", 0.0) > 0.2 and tank.batch_data["flavor_profile"].get("strawberry", 0.0) > 0.2, "strawberry and lime on the tongue")
	_check(S.color_of(tank.batch_data) == pink and S.calories_of(tank.batch_data, tank.og_plato, tank.fg_plato) == fruity, "the flavoring adds no color")

	# ── bright tank → score → log ────────────────────────────────────────────
	tank.d_rest_done = true
	tank.is_clean = true
	_check(load("res://scripts/brewing/ko_pathway_overlay.gd").liquid_color({"target_style": "Czech Pilsner"}, 3.0) != pink, "beer still goes by its SRM")
	var out: Dictionary = tank.transfer_to_bright_tank()
	_check(S.color_of(out) == pink and out["flavor_doses"].size() == 1 and out["flavor_profile"].has("lime"), "color and flavor move with it")
	var bt = load("res://scripts/brewing/bright_tank.gd").new()
	scene.add_child(bt)
	await process_frame
	bt.receive_batch(out)
	bt._calculate_quality()
	_check(bt.quality_result.total_score > 75.0, "a clean, simple brew day scores %.1f" % bt.quality_result.total_score)
	var entry: Dictionary = bl.get_batch(int(out["brew_id"]))
	_check(entry["first_taste"].get("salt") == "flavor" and not S.log_lines(entry).is_empty(), "the brew log keeps the dose and the taste: %s" % [S.log_lines(entry)])
	_check(load("res://scripts/brewing/brew_salts.gd").clue(entry["first_taste"]) != "", "and reads it back")

	# ── the score ladder ─────────────────────────────────────────────────────
	var clean := {"target_style": "Hard Seltzer", "actual_abv": 5.0, "actual_ibu": 0.0, "actual_srm": 1.0, "mash_temp_f": r["mash_temp_f"], "mash_time_min": 60,
		"body_score": r["body_score"], "water": "city", "brand_brews": 1, "og_plato": og, "final_plato": og * 0.02, "beer_ph": 3.3}
	var score := func(d: Dictionary) -> float: return BQC.score(BQC.batch_from_data(d)).total_score
	var dosed := func(d: Dictionary, star: float, off: float) -> Dictionary:
		var item := {"key": "lime", "name": "Lime", "star": star, "notes": {"lime": 1.0}}
		var one: Dictionary = S.with_dose(d, item, 1.0, 1.0)
		return S.with_dose(d, item, S.aim(one) * S.FULL_OZ / S.strength(star) * off, 1.0)
	var known: Dictionary = clean.merged({"water": "soft", "brand_brews": BK.KNOWN_BREWS}, true)
	var plain_s: float = score.call(clean)
	_check(plain_s > 73.0 and plain_s < 75.0, "no flavor at all: %.1f" % plain_s)
	var rough: float = score.call(dosed.call(clean, 3.0, 1.38))
	_check(rough < 79.0, "a rough guess at the dose: %.1f" % rough)
	var decent: float = score.call(dosed.call(known, 4.0, 1.2))
	_check(decent > 80.0 and decent < 86.0, "right water, a brand you know, 4★ flavor, a decent dose: %.1f" % decent)
	var best: float = score.call(dosed.call(known.merged({"brand_brews": BK.MASTER_BREWS}, true), 5.0, 1.0))
	var bought: float = score.call(dosed.call(known, 3.0, 1.0))
	_check(bought > 80.0 and bought < 86.0, "bought 3★ flavor, spot on: %.1f" % bought)
	_check(score.call(dosed.call(known, 4.0, 1.0)) < 87.0, "the best bought flavor stays in the mid 80s")
	var home: float = score.call(dosed.call(known, 4.5, 0.9))
	_check(home >= 86.0 and home < 90.0, "a good homemade flavor, close: %.1f" % home)
	_check(score.call(dosed.call(known, 5.0, 1.0)) < 91.0, "5★ and spot on still isn't a 91 until you've mastered the brand")
	_check(best >= 91.0 and best < 93.0, "your own 5★ flavor, spot on, brewed for years: %.1f" % best)
	_check(score.call(dosed.call(known, 2.0, 1.0)) < score.call(dosed.call(known, 4.0, 1.0)), "cheap flavoring scores lower")
	_check(score.call(dosed.call(clean, 3.0, 2.0)) < plain_s, "drowning it is worse than nothing")
	_check(S.aim({"actual_abv": 8.0}) > S.aim({"actual_abv": 4.0}) and S.aim({"flavor_profile": {"mint": 1.0}}) < S.aim({"flavor_profile": {"melon": 1.0}}), "strong seltzers and soft flavors need more")

	# ── the menus ────────────────────────────────────────────────────────────
	var Blend = load("res://scripts/ui/flavor_blend_menu.gd")
	var Wheel = load("res://scripts/brewing/flavor_wheel.gd")
	var Sour = load("res://scripts/brewing/sour_beer.gd")
	var lab = load("res://scripts/ui/flavor_lab_page.gd").new()
	scene.add_child(lab)
	await process_frame
	fs.add_stock("mint", 2.0, 32.0)
	fs.add_stock("mango", 4.0, 32.0)
	fs.add_stock("cherry", 3.0, 32.0)
	fs.add_stock("lime", 3.0, 32.0)
	fs.add_stock("pineapple", 3.0, 32.0)
	_find_button(lab, "Open the blending table").pressed.emit()
	await process_frame
	var table = root.get_children().filter(func(c): return c.get_script() == Blend)[-1]
	_check(root.get_node("MenuStack").is_open() and root.gui_get_focus_owner() is HSlider, "the blending table opens with a controller on the first slider")
	_check(_find_button(table, "Mix it").disabled, "nothing to mix yet")
	table._cards["pineapple"].slider.value = 60.0
	_check(is_equal_approx(table._shares["pineapple"], 100.0), "the first flavor is all of it")
	var alone: Dictionary = table._chart.score_values.duplicate()
	table._cards["lime"].slider.value = 25.0
	_check(is_equal_approx(table._shares["pineapple"], 75.0) and table._chart.score_values["citrus"] > alone["citrus"] and table._chart.score_values["tropical"] < alone["tropical"],
		"a second one makes the first give way, and the spider chart moves")
	_check("drinkers give it" in table._taste.text, "and it says what drinkers think: %s" % table._taste.get_parsed_text().replace("\n", " "))
	table._cards["mango"].slider.value = 10.0
	table._cards["cherry"].slider.value = 10.0
	table._cards["mint"].slider.value = 10.0
	_check(table._shares.size() == 4 and not table._shares.has("mint") and table._cards["mint"].slider.value == 0.0 and absf(fs.total_parts(table._shares) - 100.0) < 0.01, "four at most, always 100%")
	table._cards["mango"].slider.value = 0.0
	table._cards["cherry"].slider.value = 0.0
	table._cards["lime"].slider.value = 25.0
	fs.stock["lime"] = {"3.0": 20.0}
	table._amount.value = 128.0
	_check(_find_button(table, "Mix it").disabled and "Needs" in table._msg.text, "it says what's short: %s" % table._msg.text)
	table._amount.value = 16.0
	var n: int = fs.formulas.size()
	var had: float = fs.total_oz("lime")
	_find_button(table, "Mix it").pressed.emit()
	await process_frame
	var made: String = fs.formulas.keys()[-1]
	_check(fs.formulas.size() == n + 1 and fs.item_name(made) == "Pineapple-Lime" and is_equal_approx(fs.total_oz(made), 16.0) and is_equal_approx(had - fs.total_oz("lime"), 4.0), "Mix it makes one, named for you if you don't")
	_check(not root.get_children().any(func(c): return c.get_script() == Blend), "and closes the table")
	_find_button(lab, "Adjust it").pressed.emit()
	await process_frame
	table = root.get_children().filter(func(c): return c.get_script() == Blend)[-1]
	_check(absf(fs.total_parts(table._shares) - 100.0) < 0.01 and table._shares.size() >= 2, "an old recipe can be adjusted into a new one")
	var esc := InputEventAction.new()
	esc.action = "ui_cancel"
	esc.pressed = true
	Input.parse_input_event(esc)
	await process_frame
	await process_frame
	_check(not root.get_children().any(func(c): return c.get_script() == Blend), "B closes the table")
	for k in fs.READY.keys() + Sour.fruit_keys():
		for note in (fs.READY[k]["notes"] if fs.READY.has(k) else {Sour.FRUIT_NOTE.get(k, "fruit"): 1.0}):
			if not Wheel.TASTES.has(note):
				_check(false, "%s has a place on the taste chart" % note)
	lab._fruits = {"strawberry": 5}
	lab._rebuild()
	_find_button(lab, "Start steeping").pressed.emit()
	_check(fs.jars.size() == 1 and fs.jars[0]["name"] == "House Strawberry", "Start steeping fills a jar")
	_check(_find_button(lab, "Have Orchard") != null, "and there's a button to hand it to a company")
	var page = load("res://scenes/recipe_creation.tscn").instantiate()
	scene.add_child(page)
	await process_frame
	_find_button(page, "Hard Seltzer").pressed.emit()
	await process_frame
	page.name_edit.text = "Dock Water"
	_find_button(page, "Save Recipe").pressed.emit()
	var lib = root.get_node("RecipeLibrary")
	_check(lib.recipes[-1]["name"] == "Dock Water" and lib.recipes[-1]["mode"] == "seltzer" and lib.recipes[-1]["sugar_lbs"] > 100.0, "the recipe page saves a seltzer")

	print("[SELTZER] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail else 0)
