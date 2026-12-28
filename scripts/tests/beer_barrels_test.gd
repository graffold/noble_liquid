# beer_barrels_test.gd — barrel-aged stouts in the cave (user 12-28): a finished stout from
# its fermenter into 53-gal barrels, racked in the cave, then into a bright tank, and the last 5 points
# from its time, wood and spot (SourFinish) in place of salts.
# Run: godot --headless --path . --script res://scripts/tests/beer_barrels_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[BARRELS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fail += 1

func _run() -> void:
	await process_frame
	var BQC = load("res://scripts/beer/beer_quality_calculator.gd")
	var cc = root.get_node("CaveCellarState")
	var cs = root.get_node("CaveState")
	var ci = root.get_node("CraftingInventory")
	var tm = root.get_node("TimeManager")
	cc.reset()
	if ci.get_count("wooden_barrel") > 0:
		ci.remove("wooden_barrel", ci.get_count("wooden_barrel"))

	# ── the last points ──────────────────────────────────────────────────────
	var stout := {"target_style": "Barrel-Aged Stout", "actual_abv": 12.5, "actual_ibu": 50.0, "actual_srm": 35.0, "malt_quality": 92.0, "hop_quality": 92.0,
		"water": "limestone", "brand_brews": 5, "brew_id": 7, "recipe_name": "Old Bear", "body_score": 0.45, "mash_temp_f": 154.0, "mash_time_min": 60}
	var perfect := stout.merged({"oak_days": 180.0, "oak": SourFinish.perfect_oak(12.5), "oak_air": 0.0})
	_check(SourFinish.check(perfect)["pts"] == 5.0, "the right time, wood and spot: all 5")
	_check(SourFinish.check(stout)["pts"] == 0.0, "a stout that never saw a barrel gets none of them")
	for t in [["oak_days", 40.0, "still young"], ["oak_days", 400.0, "too long"], ["oak", 0.2, "more wood"], ["oak", 0.95, "too much wood"], ["oak_air", -1.0, "damp cave"], ["oak_air", 1.0, "dried out"]]:
		var c := SourFinish.check(perfect.merged({t[0]: t[1]}, true))
		_check(float(c["pts"]) < 4.0 and SourFinish.clue(c).contains(t[2]), "%s %s: %.1f, %s" % [t[0], t[1], float(c["pts"]), SourFinish.clue(c)])
		var off := SourFinish.worst(c)
		_check(RecipeAdvice.TIPS.has("sour:%s:%s" % [off["key"], off["say"]]), "and there's advice for it")
	_check(SourFinish.perfect_oak(15.0) > SourFinish.perfect_oak(10.0), "a stronger stout takes more wood")
	_check(BrewSalts.range_for("Barrel-Aged Stout").is_empty() and not BrewSalts.range_for("American Stout").is_empty(), "salts don't help it, other stouts still like them")
	var plain: float = BQC.score(BQC.batch_from_data(stout)).total_score
	var aged: float = BQC.score(BQC.batch_from_data(perfect)).total_score
	_check(plain <= 94.0 and is_equal_approx(aged, plain + 5.0), "score %.1f without a barrel, %.1f with a perfect one" % [plain, aged])

	# ── fermenter → barrels ──────────────────────────────────────────────────
	var bl = root.get_node("BrewLog")
	bl.all_brews = []
	var fv = load("res://scripts/brewing/fermentor_tank.gd").new()
	fv.capacity_bbl = 5.0
	root.add_child(fv)
	await process_frame
	fv.start_fermentation({"name": "Old Bear", "style": "Barrel-Aged Stout", "abv": 12.5, "ibu": 50.0, "srm": 35.0, "bbl": 5.0, "water": "limestone"})
	ci.add("wooden_barrel", 2)
	_check(BeerBarrels.fill_from(cc, fv, [53.0]) == 0 and BeerBarrels.fill_block_reason(cc, fv).contains("still fermenting"), "not while it's fermenting")
	for i in 6:
		fv.tick_day()
	fv.complete_d_rest()
	fv.current_bbl = 5.0
	fv.total_hop_oz = 0.0
	ci.remove("wooden_barrel", 2)
	_check(BeerBarrels.fill_block_reason(cc, fv).contains("empty 53-gal barrel"), "it takes empty barrels")
	ci.add("wooden_barrel", 2)
	var had: float = fv.rackable_gal()
	var got := [[], 0.0]
	var fill := func():
		var m = load("res://scripts/brewing/barrel_fill_minigame.gd").new()
		root.add_child(m)
		m.finished.connect(func(g, l): got[0] = g; got[1] = l)
		m.start({"recipe_name": "Old Bear", "tank_gal": fv.rackable_gal(), "barrels": BeerBarrels.fill_count(cc, fv)})
		return m
	var mg = fill.call()
	_check(mg.phase == mg.Phase.HOOK and paused, "the hose comes first")
	for i in 2:      # the A button does it all
		for down in [true, false]:
			var a := InputEventJoypadButton.new()
			a.button_index = JOY_BUTTON_A
			a.pressed = down
			Input.parse_input_event(a)
			await process_frame
			await process_frame
	mg.step(5.0)
	_check(mg.phase == mg.Phase.CLOSED and mg.gal == 0.0, "nothing runs until the valve is open")
	mg._on_main()
	mg.step(3.0)
	_check(not mg.full() and mg.foam_sec == 0.0, "no foam before it's full")
	for i in 50:
		mg.step(0.1)
	_check(mg.full() and mg.foam_sec > 0.0 and mg.lost_gal == 0.0, "full: it foams over")
	mg._on_main()
	mg._on_main()
	mg.step(1.0)
	_check(mg.filled == [53.0] and mg.phase == mg.Phase.CLOSED, "bunged, and the Bulldog is in the next barrel")
	mg._on_main()
	for i in 107:
		mg.step(0.1)
	_check(mg.lost_gal > 1.0 and mg.lost_gal < 3.0, "left open too long, %.1f gal foam away" % mg.lost_gal)
	mg._on_main()
	mg._on_main()
	_check(mg.phase == mg.Phase.DONE, "both barrels are full")
	mg._on_main()
	_check(not paused and got[0].size() == 2, "done, and the game goes on")
	_check(BeerBarrels.fill_from(cc, fv, got[0], got[1]) == 2 and absf(fv.rackable_gal() - (had - 106.0 - got[1])) < 0.1 and fv.done_fermenting(), "two barrels straight from the fermenter, %.0f gal stay in it" % fv.rackable_gal())
	ci.add("wooden_barrel", 3)
	mg = fill.call()
	for i in 3:
		mg._on_main()
	mg.step(1.0)
	mg._on_main()
	mg._bung()
	_check(mg.phase == mg.Phase.DONE and mg.filled.is_empty(), "too little for a barrel goes back in the fermenter")
	mg._finish()
	_check(BeerBarrels.fill_from(cc, fv, got[0], got[1]) == 0 and ci.get_count("wooden_barrel") == 3, "and uses no barrel")
	mg = fill.call()
	for i in 3:
		mg._on_main()
	for i in 100:
		mg.step(0.1)
	mg._on_main()
	mg._on_main()
	_check(BeerBarrels.fill_from(cc, fv, got[0], got[1]) == 1 and fv.state == fv.FermentorState.CLEANING and ci.get_count("wooden_barrel") == 2, "a third takes the rest, and the tank needs a clean")
	_check(bl.all_brews[0]["status"] == "In Barrels", "the log says where it is")
	_check(is_equal_approx(float(cc.beer_waiting[0].batch["actual_abv"]), fv.actual_abv) and str(cc.beer_waiting[0].batch["water"]) == "limestone", "the beer's numbers go with it")
	for b in cc.beer_waiting:
		b["batch"].merge(stout.merged({"brew_id": b.batch["brew_id"]}, true), true)
	var tank = load("res://scripts/brewing/bright_tank.gd").new()
	tank.capacity_bbl = 5.0
	root.add_child(tank)
	await process_frame
	_check(BeerBarrels.aged_groups(cc).is_empty(), "fresh barrels don't go straight back")

	# ── in the cave ──────────────────────────────────────────────────────────
	var lively := Vector3i(cs.ENTRANCE_COL_LO + 1, cs.ENTRY_ROW, cs.ENTRANCE_DEPTH_LO + 2)
	var damp: Vector3i = cs.cellar_room_center()
	_check(BeerBarrels.rack_it(cc, lively, 0) == "" and BeerBarrels.rack_it(cc, damp, 0) == "" and cc.beer_waiting.size() == 1, "racked one by the entrance and one in the deep cellar")
	_check(BeerBarrels.rack_it(cc, lively, 0).contains("full") and cc.slots_free(lively) == 0, "a 53-gal barrel fills its rack, for spirits too")
	tm.year += 1
	var today: int = tm.total_day_count()
	for k in cc.beer_racks:
		cc.beer_racks[k][0]["start_day"] = today - 120
		cc.beer_racks[k][0]["last_wiped"] = today
	var a := BeerBarrels.now(cc, cc.beer_racks[CaveAging.key(lively)][0], lively)
	var b := BeerBarrels.now(cc, cc.beer_racks[CaveAging.key(damp)][0], damp)
	_check(BeerBarrels.oak(a) > 0.45 and BeerBarrels.oak(b) < 0.3, "120 days: %.0f%% oak by the entrance, %.0f%% in deep rock" % [BeerBarrels.oak(a) * 100.0, BeerBarrels.oak(b) * 100.0])
	_check(BeerBarrels.air(a) == 0.0 and BeerBarrels.air(b) == -1.0 and BeerBarrels.taste(b).contains("damp cave"), "the damp one: %s" % BeerBarrels.taste(b))
	_check(float(a.gal) < 53.0 and float(a.gal) > 40.0, "the angels took %.1f gal" % (53.0 - float(a.gal)))
	cc.beer_racks[CaveAging.key(damp)][0]["last_wiped"] = today - 60
	_check(bool(BeerBarrels.now(cc, cc.beer_racks[CaveAging.key(damp)][0], damp).musty) and cc.wipe(damp) == "" \
			and not bool(BeerBarrels.now(cc, cc.beer_racks[CaveAging.key(damp)][0], damp).musty), "mold grows on it until you wipe it")

	# ── moving, saving ───────────────────────────────────────────────────────
	_check(BeerBarrels.take_down(cc, damp) == "" and BeerBarrels.rack_it(cc, damp, 1) == "", "took it down and racked it again")
	_check(int(BeerBarrels.now(cc, cc.beer_racks[CaveAging.key(damp)][0], damp).days) == 120, "it remembers its 120 days")
	var saved = JSON.parse_string(JSON.stringify(cc.get_save_data()))
	cc.reset()
	_check(cc.beer_racks.is_empty() and cc.beer_waiting.is_empty(), "a new game has no barrels")
	cc.load_save_data(saved)
	_check(cc.beer_racks.size() == 2 and cc.beer_waiting.size() == 1, "a saved game keeps them")
	var menu = load("res://scripts/cave/cellar_menu.gd").new()
	menu.cell = lively
	root.add_child(menu)
	await process_frame
	_check(menu.find_children("*", "Button", true, false).any(func(x): return x.text.contains("Take it down")), "the cellar menu shows the stout")
	menu.queue_free()

	# ── back to the brewery ──────────────────────────────────────────────────
	BeerBarrels.take_down(cc, lively)
	BeerBarrels.take_down(cc, damp)
	var groups := BeerBarrels.aged_groups(cc)
	_check(groups.size() == 1 and groups[0].picks.size() == 2, "two aged barrels of one brew wait together")
	tank.state = 3
	_check(BeerBarrels.pour_into(cc, tank, groups[0].picks) == 0, "not into a dirty tank")
	tank.state = 0
	var FS = load("res://scripts/brewing/filtering_system.gd")
	var haze: float = FS.apply_filter(FS.calculate_incoming_turbidity([], 0.0, 0.0, 0, 0, false), 0, {}).post_filter_turbidity
	var before: int = cc.barrels_on_hand(53)
	_check(BeerBarrels.pour_into(cc, tank, groups[0].picks) == 2 and cc.barrels_on_hand(53) == before + 2 and cc.beer_waiting.size() == 1, "both go into a clean one, and the empty barrels come back")
	var d: Dictionary = tank.batch_data
	_check(float(d["oak"]) < BeerBarrels.oak(a) and float(d["oak"]) > BeerBarrels.oak(b), "mixed: %.0f%% oak" % (float(d["oak"]) * 100.0))
	_check(absf(tank.pints_remaining / 8.0 - groups[0].gal) < 0.1 and not tank.is_carbonated and tank.filter_result.post_filter_turbidity <= haze and int(d["conditioning_days"]) >= 120, "%.0f gal, flat, and its months in the barrel cleared it" % (tank.pints_remaining / 8.0))
	_check(float(d["flavor_profile"].get("wood", 0.0)) > 0.05 and tank.quality_result.sour_adj > 0.0, "it tastes of wood, and the barrel earned %.1f points" % tank.quality_result.sour_adj)

	_check(bl.all_brews[0]["status"] == "Conditioning", "and the log says it's in the bright tank")

	# ── racks in the brewery ─────────────────────────────────────────────────
	cc.reset()
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	for i in 5:
		await process_frame
	var have: int = cc.barrels_on_hand(53)
	var rack := BeerRack.buy(scene.get_node("World/Brewery"), Vector2(500, 650))
	_check(cc.barrels_on_hand(53) == have + 2, "a new rack comes with two barrels")
	var spots := {}
	for s in [["middle", Vector2(700, 600)], ["north wall", Vector2(400, 70)], ["west wall", Vector2(80, 500)], ["door", Vector2(950, 1130)]]:
		rack.global_position = s[1]
		spots[s[0]] = rack.spot()
	_check(spots["middle"].exposure < spots["north wall"].exposure and spots["north wall"].exposure < spots["door"].exposure, "more wood by a wall, most by the door")
	_check(spots["north wall"].humidity == "normal" and spots["west wall"].humidity == "dry" and spots["door"].humidity == "dry", "the door and the sunny wall are dry")
	for i in 2:
		cc.beer_waiting.append({"batch": stout.duplicate(true), "gal": 53.0, "days": 0, "felt": 0.0, "damp": 0.0, "dry": 0.0, "musty": false})
	rack.global_position = Vector2(400, 70)
	rack.settle_spot()
	_check(BeerBarrels.rack_it(cc, rack.cell(0), 0) == "" and BeerBarrels.rack_it(cc, rack.cell(0), 0).contains("full") and BeerBarrels.rack_it(cc, rack.cell(1), 0) == "", "it holds two")
	for s in 2:
		cc.beer_racks[CaveAging.key(rack.cell(s))][0]["start_day"] = tm.total_day_count() - 180
	var first := BeerBarrels.now(cc, cc.beer_racks[CaveAging.key(rack.cell(0))][0], rack.cell(0))
	_check(BeerBarrels.oak(first) > 0.45 and BeerBarrels.oak(first) < 0.75, "180 days by the north wall: %.0f%% oak, %s" % [BeerBarrels.oak(first) * 100.0, BeerBarrels.taste(first)])
	rack.global_position = Vector2(700, 600)
	rack.settle_spot()
	var moved := BeerBarrels.now(cc, cc.beer_racks[CaveAging.key(rack.cell(0))][0], rack.cell(0))
	_check(int(moved.days) == 180 and is_equal_approx(BeerBarrels.oak(moved), BeerBarrels.oak(first)), "moving the rack keeps what the old spot gave")
	rack.open_menu()
	await process_frame
	_check(scene.has_node("BeerRackMenu") and scene.get_node("BeerRackMenu").find_children("*", "Button", true, false).filter(func(x): return x.text == "Take it down").size() == 2, "its menu shows both barrels")
	saved = JSON.parse_string(JSON.stringify(cc.get_save_data()))
	rack.free()
	cc.reset()
	cc.load_save_data(saved)
	BeerRack.restore(self, scene.get_node("World/Brewery"))
	var again := get_nodes_in_group("beer_racks")
	_check(again.size() == 1 and again[0].position == Vector2(700, 600) and not again[0]._barrel(1).is_empty(), "a saved rack comes back with its barrels")

	# ── the other breweries ──────────────────────────────────────────────────
	var otis := NpcBreweryCatalog.by_name("Lonely Cloud Brewing Co")
	var dale := NpcBreweryCatalog.by_name("Mostly Water Brewing Co")
	var good := NpcBreweryCatalog.beer_rating(otis, "", "Barrel-Aged Stout")
	_check(float(good["sour_adj"]) > 3.0 and float(good["salt_adj"]) == 0.0 and float(NpcBreweryCatalog.beer_rating(dale, "", "Barrel-Aged Stout")["sour_adj"]) < 1.0,
		"Otis's barrel earns %.1f, the brewery that doesn't bother gets almost nothing" % float(good["sour_adj"]))
	var BR = load("res://scripts/progression/brewer_relations.gd")
	for t in [[BR.Tier.NEUTRAL, "120 to 240 days"], [BR.Tier.FRIEND, "I leave it"], [BR.Tier.CLOSE, "I had success at"]]:
		var said := SaltTalk.line(otis, "Barrel-Aged Stout", t[0])
		_check(said.contains(t[1]) and not said.contains("ppm"), said)
	print("[BARRELS] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
