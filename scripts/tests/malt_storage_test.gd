# malt_storage_test.gd — where malt stands (MaltStorage): the pallet rule, the rack, sealed bins,
# freshness, no room = no order, nothing ever lost; and silos you can fill with bought malt and
# brew from. Run: godot --headless --path . --script res://scripts/tests/malt_storage_test.gd
extends SceneTree

var _fails := 0
var ms: Node
var inv: Node
var sm: Node
var sup: Node
var fm: Node
var tm: Node

func _initialize() -> void:
	_go.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		_fails += 1

func _empty() -> void:
	for v in ms.grain_vars():
		inv.set(v, 0.0)
	inv.bought_malt_bands = {}
	inv.farm_malt_bands = {}
	inv.farm_malt_lbs = {}
	fm.gear = []
	ms.bins = []
	ms.lots = {}
	sup.pending_orders = []
	inv.inventory_changed.emit()

func _on_floor(p: Dictionary) -> int:
	return ms._floor_bags(p)

func _placed(p: Dictionary) -> int:
	var n := _on_floor(p)
	for pal in p["pallets"]:
		for e in pal:
			n += int(e["bags"])
	for e in p["rack"]:
		n += int(e["bags"])
	return n

func _go() -> void:
	await process_frame
	ms = root.get_node("MaltStorage"); inv = root.get_node("IngredientInventory"); sm = root.get_node("SiloManager")
	sup = root.get_node("MaltSupplyState"); fm = root.get_node("FixtureMover"); tm = root.get_node("TimeManager")
	root.get_node("SaveSystem").active_slot = -1
	var em = root.get_node("EconomyManager")
	em.money = 1000000.0
	fm.gear = []

	print("— a new game —")
	var p: Dictionary = ms.plan()
	_check(_on_floor(p) == 0, "the starting malt all fits (%d on the rack)" % p["rack"].size())
	_check(sup.room_problem("two_row_lbs", 200.0) == "", "and there's room for 4 more bags")

	print("— the pallet rule —")
	_check([ms.bags_per_layer(1), ms.bags_per_layer(2), ms.bags_per_layer(3), ms.bags_per_layer(4)] == [5, 4, 3, 0], "5, 4, 3 bags a layer, never 4 malts")
	_empty()
	inv.two_row_lbs = 40 * 50.0
	p = ms.plan()
	_check(p["pallets"][0].size() == 1 and p["pallets"][0][0]["bags"] == 40 and p["pallets"][1].is_empty(), "40 bags of one malt fill one pallet")
	_empty()
	inv.two_row_lbs = 800.0; inv.pilsner_malt_lbs = 800.0
	p = ms.plan()
	_check(p["pallets"].map(func(x): return x.size()).max() == 2 and p["pallets"].has([]), "32 bags of two malts share one pallet")
	_empty()
	for v in ["two_row_lbs", "pilsner_malt_lbs", "vienna_lbs"]:
		inv.set(v, 400.0)
	p = ms.plan()
	_check(p["pallets"].map(func(x): return x.size()).max() == 3 and p["pallets"].has([]), "24 bags of three malts share one pallet")
	inv.munich_lbs = 400.0
	p = ms.plan()
	_check(p["pallets"].map(func(x): return x.size()).max() <= 3 and _on_floor(p) == 0, "a fourth malt goes on the other pallet")
	_empty()
	inv.c40_lbs = 100.0; inv.black_patent_lbs = 5.0; inv.vienna_lbs = 101.0
	p = ms.plan()
	_check(p["rack"].size() == 2 and p["pallets"].any(func(x): return x.any(func(e): return e["var"] == "vienna_lbs")), "up to 2 bags go on the rack, more on a pallet")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var bad := 0
	for i in 200:
		_empty()
		for v in ms.grain_vars():
			if rng.randf() < 0.5:
				inv.set(v, rng.randf_range(0.0, 1500.0) * rng.randf())
		for k in rng.randi_range(0, 6):
			fm.gear.append([["malt_pallet", "malt_rack"][rng.randi() % 2], 0.0, 0.0, false])
		var want := 0
		for v in ms.grain_vars():
			want += ms.bags_in(ms.bagged_lbs(v))
		p = ms.plan()
		if _placed(p) != want:
			bad += 1
		for pal in p["pallets"]:
			var cols := 0
			for e in pal:
				cols += int(e["cols"])
				if int(e["bags"]) > int(e["cols"]) * 8:
					bad += 1
			if pal.size() > 3 or (pal.size() > 0 and cols > ms.bags_per_layer(pal.size())):
				bad += 1
	_check(bad == 0, "200 random stocks: every bag is somewhere, no pallet breaks the rule")

	print("— no room —")
	_empty()
	inv.two_row_lbs = 80 * 50.0
	_check(sup.place_order("riverbend", "pilsner_malt_lbs", 10).begins_with("No room for 10"), "both pallets full: 10 bags refused")
	_check(sup.place_order("riverbend", "c40_lbs", 1) == "", "but one bag still goes on the rack")
	fm.gear = [["malt_pallet", 0.0, 0.0, false]]
	var money: float = em.money
	_check(sup.place_order("copper_kiln", "pilsner_malt_lbs", 40) == "", "another pallet makes room")
	_check(sup.place_order("riverbend", "vienna_lbs", 5) != "" and em.money > money - 40 * 50 * 1.35 - 1.0, "malt on its way holds its place, and a refusal costs nothing")
	inv.two_row_lbs = 9000.0
	_check(ms.plan()["floor"].get("two_row_lbs", 0) > 0 and inv.two_row_lbs == 9000.0, "too much malt waits on the floor, none is lost")

	print("— freshness —")
	_empty()
	var day0: int = tm.total_day_count()
	for v in ["pilsner_malt_lbs", "munich_lbs", "crystal_60_lbs", "black_patent_lbs"]:
		inv.set(v, 200.0)
	ms.sync()
	_check(ms.loss_of("pilsner_malt_lbs", 50.0) == 0.0 and ms.freshness("pilsner_malt_lbs") == "Fresh", "fresh the day it comes in")
	tm.year += 1
	var pale: float = ms.loss_of("pilsner_malt_lbs", 50.0)
	var amber: float = ms.loss_of("munich_lbs", 50.0)
	var red: float = ms.loss_of("crystal_60_lbs", 50.0)
	var black: float = ms.loss_of("black_patent_lbs", 50.0)
	print("  a year old: pilsner -%.1f, munich -%.1f, C-60 -%.1f, black patent -%.1f (of 100)" % [pale, amber, red, black])
	_check(pale > amber and amber > red and red > black and black > 0.0, "the darker the malt, the less it loses")
	var Calc = load("res://scripts/beer/beer_quality_calculator.gd")
	var points: Array = []
	for days in [27, 28, 55, 56, 364]:
		points.append(snappedf(-Calc.malt_quality_adj(MaltQuality.PURCHASED - ms.loss_at("two_row_lbs", days)), 0.001))
	_check(points == [0.0, 1.0, 1.0, 2.0, 2.0], "pale malt costs a beer 1 point at 28 days, 2 at 56, and never more %s" % [points])
	inv.pilsner_malt_lbs += 100.0
	inv.inventory_changed.emit()
	_check(is_equal_approx(ms.loss_of("pilsner_malt_lbs", 200.0), pale) and ms.loss_of("pilsner_malt_lbs", 300.0) < pale, "the oldest bags are used first")
	inv.consume("pilsner_malt_lbs", 200.0)
	_check(ms.loss_of("pilsner_malt_lbs", 100.0) == 0.0, "once they're gone the rest is fresh")

	print("— sealed bins —")
	_check(not ms.set_sealed("pilsner_malt_lbs", true), "no bins, no sealing")
	fm.gear = [["malt_bins", 0.0, 0.0, false]]
	inv.two_row_lbs = 100.0; inv.maris_otter_lbs = 100.0
	_check(ms.set_sealed("two_row_lbs", true) and ms.is_sealed("two_row_lbs"), "a set of bins seals a malt")
	tm.year += 1
	_check(ms.loss_of("two_row_lbs", 100.0) == 0.0 and ms.loss_of("maris_otter_lbs", 100.0) > 10.0, "sealed malt stays fresh, the rest doesn't")
	var keep: Dictionary = JSON.parse_string(JSON.stringify(ms.get_save_data()))
	ms.load_save_data({})
	ms.load_save_data(keep)
	_check(ms.is_sealed("two_row_lbs") and ms.loss_of("maris_otter_lbs", 100.0) > 10.0 and ms.loss_of("two_row_lbs", 100.0) == 0.0, "bins and ages survive a save")

	print("— silos —")
	_empty()
	sm.silos = []
	var a: int = sm.build_silo("small")
	var b: int = sm.build_silo("small")
	_check(sup.place_order("riverbend", "two_row_lbs", 100, a) == "" and sm.get_silo(a)["lbs"] == 5000.0 and inv.two_row_lbs == 0.0, "5,000 lb of bought malt delivered into a silo")
	_check(sup.place_order("riverbend", "vienna_lbs", 1, a) != "", "one malt per silo")
	_check(not sm.next_homegrown(a) and is_equal_approx(sm.avg_quality(a), MaltQuality.PURCHASED), "bought malt in a silo counts as bought, 3★")
	inv.pilsner_malt_lbs = 300.0
	inv.add_bought_malt("pilsner_malt_lbs", 100.0, 4)
	inv.add_farm_malt("pilsner_malt_lbs", 50.0, 92.0)
	_check(is_equal_approx(ms.bags_to_silo(b, "pilsner_malt_lbs", 450.0), 450.0) and ms.bagged_lbs("pilsner_malt_lbs") < 0.01 and is_equal_approx(float(sm.get_silo(b)["lbs"]), 450.0), "bags of every grade tip into a silo")
	_check(ms.bags_to_silo(a, "munich_lbs", 100.0) == 0.0, "but not the wrong malt")
	_check(sup.place_order("copper_kiln", "two_row_lbs", 20, a) == "" and sup.pending_orders.size() == 1, "a next-day delivery can go to a silo too")
	sup.pending_orders[0]["arrival_day"] = tm.total_day_count()
	sup._check_deliveries()
	_check(sm.get_silo(a)["lbs"] == 6000.0, "and lands in it")

	print("— brewing from a silo —")
	var host := Node.new()
	root.add_child(host)
	current_scene = host
	print("— malt colours —")
	var Art = load("res://scripts/brewing/malt_storage_art.gd")
	var last := 2.0
	for v in ["pilsner_malt_lbs", "maris_otter_lbs", "munich_lbs", "c10_lbs", "c20_lbs", "c40_lbs", "crystal_60_lbs", "c80_lbs", "c120_lbs", "special_b_lbs", "chocolate_malt_lbs", "black_patent_lbs"]:
		var lum: float = Art.malt_colour(v).get_luminance()
		_check(lum < last - 0.004, "%s is darker than the one before" % v)
		last = lum
	var view = load("res://scripts/brewing/weigh_scale_view.gd").new()
	root.add_child(view)
	for g in GrainDatabase.all_grains():
		view.set_malt(g.inventory_var)
		var c: Color = Art.malt_colour(g.inventory_var)
		if view._grain.modulate != c or view._stream.color != c or view._bag_grain.modulate != c or view._bag_name.text != g.display_name:
			_check(false, "%s pours its own colour" % g.display_name)
	_check(view._bag_name.text != "", "every malt is one colour in the bag, the stream and the bucket")
	view.queue_free()
	var Weigh = load("res://scripts/brewing/weigh_grain_minigame.gd")
	var game = Weigh.new()
	root.add_child(game)
	game.start([{"grain_name": "American 2-Row", "weight_lbs": 420.0, "is_base": true}], false, "Silo Pale", 5)
	game._on_grain_selected(0)
	_check(game._status[0]["weighed"] and is_equal_approx(sm.get_silo(a)["lbs"], 5580.0), "the scale takes 420 lb from the silo, exactly")
	_check(not game._used_homegrown, "and doesn't call it home-made")
	game._on_close()
	inv.maris_otter_lbs = 500.0
	game = Weigh.new()
	root.add_child(game)
	game.start([{"grain_name": "Maris Otter", "weight_lbs": 120.0, "is_base": true}], true, "Auto Pale", 5)
	game._on_grain_selected(0)
	_check(game._status[0]["weighed"] and is_equal_approx(inv.maris_otter_lbs, 380.0), "the indoor Malt Silo weighs base malt out by itself")
	game._on_close()
	var bm = load("res://scripts/brewing/brewhouse_manager.gd").new()
	host.add_child(bm)
	var recipe := {"name": "Staff Pale", "grain_total_lbs": 300.0, "base_malt": "American 2-Row", "base_malt_pct": 100.0, "yeast": "Pacific Hoppy"}
	inv.two_row_lbs = 0.0
	var before: float = sm.get_silo(a)["lbs"]
	bm._auto_brew_consume_ingredients(recipe)
	_check(sm.get_silo(a)["lbs"] < before - 200.0, "a staff brew uses the silo")
	var silo_save: Dictionary = JSON.parse_string(JSON.stringify(sm.get_save_data()))
	sm.load_save_data(silo_save)
	_check(not sm.next_homegrown(a) and sm.takes(a, "two_row_lbs"), "silos survive a save")
	sm.pull_grain("two_row_lbs", 99999.0, a)
	_check(sm.takes(a, "vienna_lbs"), "an empty silo can hold another malt")

	print("RESULT: %s (%d fails, day %d)" % ["PASS" if _fails == 0 else "FAIL", _fails, day0])
	quit(1 if _fails > 0 else 0)
