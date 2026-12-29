# malt_supply_test.gd — headless self-test for buying malt from the 3 suppliers.
# Run: godot --headless --path <project> --script scripts/tests/malt_supply_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _run() -> void:
	var mss = root.get_node("MaltSupplyState")
	var inv = root.get_node("IngredientInventory")
	var em = root.get_node("EconomyManager")
	mss.pending_orders = []
	inv.bought_malt_bands = {}
	em.money = 10000.0
	root.get_node("FixtureMover").gear = [["malt_pallet", 0.0, 0.0, false], ["malt_pallet", 0.0, 0.0, false]]   # room for 40 sacks

	print("— prices —")
	_check(is_equal_approx(mss.price_per_lb("clonewood", "two_row_lbs"), 0.55), "Clonewood base $0.55/lb")
	_check(is_equal_approx(mss.price_per_lb("riverbend", "two_row_lbs"), 0.80), "Riverbend base $0.80/lb")
	_check(is_equal_approx(mss.price_per_lb("copper_kiln", "two_row_lbs"), 1.35), "Copper Kiln base $1.35/lb")
	_check(is_equal_approx(mss.price_per_lb("riverbend", "crystal_60_lbs"), 1.80), "Riverbend specialty $1.80/lb")
	_check(is_equal_approx(mss.quote("riverbend", "two_row_lbs", 4), 160.0), "4 sacks Riverbend 2-row = $160")
	_check(mss.buyable_grains().size() > 20, "the whole malt catalog is buyable (%d)" % mss.buyable_grains().size())

	print("— Riverbend (3★, same day → plain purchased stock) —")
	var two_row0: float = inv.two_row_lbs
	var money0: float = em.money
	_check(mss.place_order("riverbend", "two_row_lbs", 4) == "", "order placed")
	_check(is_equal_approx(inv.two_row_lbs, two_row0 + 200.0), "200 lb landed in purchased 2-row")
	_check(is_equal_approx(em.money, money0 - 160.0), "charged $160")

	print("— Clonewood (2★, same day, some rough 1★ sacks) —")
	seed(7)
	_check(mss.place_order("clonewood", "two_row_lbs", 40) == "", "order placed")
	var cb: Dictionary = inv.bought_malt_band("two_row_lbs")
	var total_cb := float(cb.get("2", 0.0)) + float(cb.get("1", 0.0))
	print("  bands: %s" % str(cb))
	_check(is_equal_approx(total_cb, 2000.0), "2,000 lb split into 2★/1★ bands")
	_check(float(cb.get("1", 0.0)) > 0.0 and float(cb.get("2", 0.0)) > float(cb.get("1", 0.0)),
		"mostly 2★ with a few rough 1★ sacks")

	print("— Copper Kiln (4★, next day) —")
	_check(mss.place_order("copper_kiln", "maris_otter_lbs", 2) == "", "order placed")
	_check(mss.pending_orders.size() == 1, "waiting for delivery")
	_check(float(inv.bought_malt_band("maris_otter_lbs").get("4", 0.0)) == 0.0, "not here yet")
	mss.pending_orders[0]["arrival_day"] = root.get_node("TimeManager").total_day_count()
	mss._check_deliveries()
	_check(mss.pending_orders.is_empty(), "delivered next morning")
	_check(is_equal_approx(float(inv.bought_malt_band("maris_otter_lbs").get("4", 0.0)), 100.0), "100 lb of 4★ Maris Otter")

	print("— refusals —")
	em.money = 5.0
	_check(mss.place_order("copper_kiln", "two_row_lbs", 10).begins_with("Not enough money"), "can't afford")
	em.money = 10000.0
	_check(mss.place_order("nobody", "two_row_lbs", 1) != "", "unknown supplier refused")
	_check(mss.place_order("riverbend", "two_row_lbs", 0) != "", "zero sacks refused")

	print("— using bought sacks —")
	_check(inv.consume_bought_malt_band("maris_otter_lbs", 4, 60.0), "consume 60 lb of 4★")
	_check(not inv.consume_bought_malt_band("maris_otter_lbs", 4, 60.0), "can't over-consume the band")

	print("— malt grade → beer score —")
	# Loaded at runtime: naming the class in a -s script compiles it before the
	# SkillTreeProgress autoload exists (see brewery_bot.gd).
	var BQC = load("res://scripts/beer/beer_quality_calculator.gd")
	_check(BQC.malt_quality_adj(MaltQuality.quality_for_star(2)) < 0.0, "2★ malt costs points")
	_check(BQC.malt_quality_adj(MaltQuality.PURCHASED) == 0.0, "3★ bought malt is neutral")
	_check(BQC.malt_quality_adj(MaltQuality.quality_for_star(4)) > 0.0, "4★ malt adds points")
	var d := { "target_style": "American Pale Ale", "actual_abv": 5.5, "actual_ibu": 40.0, "actual_srm": 6.0 }
	var d2: Dictionary = d.duplicate(); d2["malt_quality"] = MaltQuality.quality_for_star(2)
	var d4: Dictionary = d.duplicate(); d4["malt_quality"] = MaltQuality.quality_for_star(4)
	var s2: float = BQC.score(BQC.batch_from_data(d2)).total_score
	var s3: float = BQC.score(BQC.batch_from_data(d)).total_score
	var s4: float = BQC.score(BQC.batch_from_data(d4)).total_score
	print("  same beer: Clonewood 2★ %.1f · Riverbend 3★ %.1f · Copper Kiln 4★ %.1f" % [s2, s3, s4])
	_check(s2 < s3 and s3 < s4, "better malt → better beer")

	print("— weighed grade rides with the batch —")
	var wb = root.get_node("WeighedBatches")
	wb.add_malt_batch("Test Pale", 0.95, 5, 80.0, false)
	_check(is_equal_approx(wb.get_malt_quality("Test Pale"), 80.0), "WeighedBatches keeps the malt grade")
	_check(is_equal_approx(wb.get_malt_quality("Never Weighed"), MaltQuality.PURCHASED), "unknown = bought 3★")
	wb.use_malt_batch("Test Pale")

	print("— save / load —")
	mss.place_order("copper_kiln", "pilsner_malt_lbs", 1)
	var ms_save: Dictionary = JSON.parse_string(JSON.stringify(mss.get_save_data()))
	var inv_save: Dictionary = JSON.parse_string(JSON.stringify(inv.get_save_data()))
	mss.pending_orders = []
	inv.bought_malt_bands = {}
	mss.load_save_data(ms_save)
	inv.load_save_data(inv_save)
	_check(mss.pending_orders.size() == 1, "pending delivery survives save")
	_check(float(inv.bought_malt_band("two_row_lbs").get("2", 0.0)) > 0.0, "bought 2★ stock survives save")

	print("— Supplies page builds —")
	var host := Node.new()          # computer_menu reads current_scene for the HUD offset
	root.add_child(host)
	current_scene = host
	var menu = load("res://scenes/computer_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	var page = menu.tabs.get_node_or_null("Supplies")
	var found := false
	if page:
		for c in page.find_children("*", "Button", true, false):
			if str(c.text).begins_with("Copper Kiln Maltsters"):
				found = true
	_check(page != null and found, "Supplies tab shows the malt suppliers")
	menu.queue_free()

	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
