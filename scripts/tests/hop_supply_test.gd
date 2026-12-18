# hop_supply_test.gd — headless self-test for buying hops from the 3 suppliers.
# Run: godot --headless --path <project> --script scripts/tests/hop_supply_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _run() -> void:
	var hss = root.get_node("HopSupplyState")
	var inv = root.get_node("IngredientInventory")
	var em = root.get_node("EconomyManager")
	hss.pending_orders = []
	inv.bought_hop_bands = {}
	em.money = 10000.0

	print("— variety classes (incl. the two tweaks) —")
	_check(hss.variety_class("Cascade") == "classic", "Cascade = classic")
	_check(hss.variety_class("Simcoe") == "aroma", "Simcoe = aroma")
	_check(hss.variety_class("Saaz") == "aroma", "imported noble Saaz = aroma (tweak 1)")
	_check(hss.variety_class("Liberty") == "classic", "American noble-style Liberty stays classic")
	_check(hss.variety_class("Citra") == "hyped", "Citra = hyped")
	_check(hss.variety_class("Nelson Sauvin") == "import", "Nelson = import (tweak 2)")

	print("— prices —")
	_check(is_equal_approx(hss.price_per_lb("greenbine", "cascade_oz"), 9.0), "Greenbine Cascade $9/lb")
	_check(is_equal_approx(hss.price_per_lb("greenbine", "citra_oz"), 18.0), "Greenbine Citra $18/lb")
	_check(is_equal_approx(hss.price_per_lb("greenbine", "nelson_oz"), 22.0), "Greenbine Nelson $22/lb")
	_check(is_equal_approx(hss.price_per_lb("back_shelf", "cascade_oz"), 5.85), "Back-Shelf Cascade $5.85/lb")
	_check(is_equal_approx(hss.price_per_lb("lupulin_reserve", "citra_oz"), 27.0), "Lupulin Citra $27/lb")
	_check(is_equal_approx(hss.quote("greenbine", "citra_oz", "box", 1), 18.0 * 11.0 * 0.9), "11 lb box 10% off")
	var bs_hyped := false
	for h in hss.catalog("back_shelf"):
		if h["class"] == "hyped" or h["class"] == "import":
			bs_hyped = true
	_check(not bs_hyped and hss.catalog("back_shelf").size() > 10, "Back-Shelf: no hyped/import hops")
	_check(hss.place_order("back_shelf", "citra_oz", "bag", 1) != "", "Back-Shelf refuses Citra")

	print("— orders + delivery —")
	var cit0: float = inv.citra_oz
	_check(hss.place_order("greenbine", "citra_oz", "bag", 2) == "", "Greenbine order")
	_check(is_equal_approx(inv.citra_oz, cit0 + 32.0), "2 lb landed in purchased Citra")
	_check(hss.place_order("back_shelf", "cascade_oz", "box", 1) == "", "Back-Shelf box")
	_check(is_equal_approx(float(inv.bought_hop_band("cascade_oz").get("2", 0.0)), 176.0), "176 oz of 2★ Cascade")
	_check(hss.place_order("lupulin_reserve", "mosaic_oz", "bag", 3) == "", "Lupulin order")
	_check(hss.pending_orders.size() == 1, "Lupulin waits a day")
	hss.pending_orders[0]["arrival_day"] = root.get_node("TimeManager").total_day_count()
	hss._check_deliveries()
	_check(is_equal_approx(float(inv.bought_hop_band("mosaic_oz").get("4", 0.0)), 48.0), "48 oz of 4★ Mosaic next day")

	print("— crop age + grade → beer —")
	# Loaded at runtime: naming the class in a -s script compiles it before the
	# SkillTreeProgress autoload exists (see brewery_bot.gd).
	var BQC = load("res://scripts/beer/beer_quality_calculator.gd")
	_check(hss.crop_age_for_star(2) > 12 and hss.crop_age_for_star(4) <= 2, "Back-Shelf old crop, Lupulin fresh")
	var d := { "target_style": "American IPA", "actual_abv": 6.5, "actual_ibu": 55.0, "actual_srm": 7.0 }
	var cheap: Dictionary = d.duplicate()
	cheap["hop_quality"] = MaltQuality.quality_for_star(2)
	cheap["hop_age_months"] = hss.crop_age_for_star(2)
	var fresh: Dictionary = d.duplicate()
	fresh["hop_quality"] = MaltQuality.quality_for_star(4)
	fresh["hop_age_months"] = hss.crop_age_for_star(4)
	var std: Dictionary = d.duplicate()
	std["hop_age_months"] = hss.crop_age_for_star(3)
	var s2: float = BQC.score(BQC.batch_from_data(cheap)).total_score
	var s3: float = BQC.score(BQC.batch_from_data(std)).total_score
	var s4: float = BQC.score(BQC.batch_from_data(fresh)).total_score
	print("  same IPA: Back-Shelf %.1f · Greenbine %.1f · Lupulin Reserve %.1f" % [s2, s3, s4])
	_check(s2 < s3 and s3 < s4, "better / fresher hops → better beer")

	print("— weighed hop info rides onto the brew —")
	var wb = root.get_node("WeighedBatches")
	wb.add_hop_batch("Test IPA", 0.95, 80.0, 1, true)
	var rec := {}
	wb.apply_hop_info("Test IPA", rec)
	_check(is_equal_approx(float(rec["hop_quality"]), 80.0) and int(rec["hop_age_months"]) == 1
		and bool(rec["used_homegrown_hops"]), "grade, age and homegrown copied to the recipe")
	wb.use_hop_batch("Test IPA")
	var rec2 := {}
	wb.apply_hop_info("Never Weighed", rec2)
	_check(is_equal_approx(float(rec2["hop_quality"]), MaltQuality.PURCHASED), "unknown = bought 3★")

	print("— save / load —")
	hss.place_order("lupulin_reserve", "galaxy_oz", "bag", 1)
	var hs: Dictionary = JSON.parse_string(JSON.stringify(hss.get_save_data()))
	var iv: Dictionary = JSON.parse_string(JSON.stringify(inv.get_save_data()))
	hss.pending_orders = []
	inv.bought_hop_bands = {}
	hss.load_save_data(hs)
	inv.load_save_data(iv)
	_check(hss.pending_orders.size() == 1, "pending hop delivery survives save")
	_check(float(inv.bought_hop_band("cascade_oz").get("2", 0.0)) > 0.0, "bought 2★ hops survive save")

	print("— Supplies page builds (malt + hops), refresh keeps the tab —")
	var host := Node.new()
	root.add_child(host)
	current_scene = host
	var menu = load("res://scenes/computer_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	var page = menu.tabs.get_node_or_null("Supplies")
	var names := []
	if page:
		for c in page.find_children("*", "Button", true, false):
			names.append(str(c.text).get_slice("  ", 0))
	_check("Lupulin Reserve" in names and "Copper Kiln Maltsters" in names, "both supplier rows shown")
	var idx: int = page.get_index()
	menu.tabs.current_tab = idx
	menu._refresh_supplies_tab()
	await process_frame
	var page2 = menu.tabs.get_node_or_null("Supplies")
	_check(page2 != null and page2.get_index() == idx and menu.tabs.current_tab == idx,
		"refresh rebuilds in place and stays on the Supplies tab")
	menu.queue_free()

	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
