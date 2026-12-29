# distillery_test.gd — the legal distillery (DistilleryState): the permit and the builders, runs from
# the brewery's own stock, bottles, tax, the back bar, bars and shops, and what getting caught at the
# other still does to it.
#   godot --headless --path . --script res://scripts/tests/distillery_test.gd
extends SceneTree

var fails := 0

func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		fails += 1

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	await process_frame
	var ds = root.get_node("DistilleryState")
	var ms = root.get_node("MoonshineState")
	var em = root.get_node("EconomyManager")
	var inv = root.get_node("IngredientInventory")
	var tm = root.get_node("TimeManager")
	var bk = root.get_node("BookkeepingState")
	var dr = root.get_node("DeliveryRoutes")
	ds.reset()
	ms.reset()
	bk.current_bill = {}
	var day0: int = ds.today()
	var next := func(n: int) -> void:
		for i in n:
			tm.day += 1
			ds._on_day_changed()

	print("— the permit and the builders —")
	em.money = 100.0
	check(ds.apply_for_permit() != "", "no permit without the money")
	em.money = 20000.0
	ms.agent_day = day0 + 2
	check(ds.apply_for_permit() != "", "no permit with the agent on his way to the other still")
	ms.agent_day = -1
	check(ds.apply_for_permit() == "" and em.money == 19500.0, "apply: $500")
	check(ds.build() != "", "can't build before it comes")
	next.call(_const("PERMIT_DAYS"))
	check(ds.has_permit(), "the permit comes through")
	check(ds.build() == "", "the builders start  (%s)" % ds.build_block_reason())
	check(em.money == 7500.0 and not ds.still_fixed, "$12,000, and not open yet")
	check(ds.can_mash({"corn": 10.0}) != "", "no mashing in a building site")
	ms.runs_done = 7
	next.call(_const("BUILD_DAYS"))
	check(ds.still_fixed and ds.still_id == "pot_100", "open, with a 100 gallon pot still")
	check(ds.runs_done == 7, "the notebook from the other still comes too")

	print("— a run —")
	inv.raw_grain_lbs = {"corn": 200.0, "rye": 60.0}
	inv.farm_malt_lbs = {"two_row_lbs": 5.0}
	inv.two_row_lbs = 100.0
	ms.add_off_books("malt", 50.0)
	ms.add_off_books("corn", 500.0)
	var bill := {"corn": 150.0, "rye": 50.0}
	check(ds.available_for("mixed", "corn") == 200.0, "only grain on the books counts")
	check(ds.can_mash({"corn": 300.0}) != "", "the stash at the other still can't be used")
	var malt: float = ds.malt_needed(bill)
	check(ds.start_mash(bill, 0.9) == "", "mashed in, no water to pump")
	check(is_equal_approx(inv.raw_grain("corn"), 50.0), "corn off the books' own pile")
	check(is_equal_approx(ds.malt_on_hand(), 105.0 - malt) and inv.farm_malt("two_row_lbs") == 0.0, "2-row from the malt house first, then bought")
	check(ms.off_books_lbs("malt") == 50.0 and not ms.has_wash(), "the other still is untouched")
	check(ds.can_test({"corn": 40.0}) == "", "a test run can go in as well")
	next.call(2)
	var money: float = em.money
	var res: Dictionary = ds.run_still(0.3, 0.62, 0.28, 0.63)
	check(not res.has("error"), "ran the still  (%s)" % res.get("error", ""))
	check(em.money == money - 40.0, "$40 of gas, no charred wood")
	check(int(res.jars) >= 12 and ds.jar_count() == int(res.jars), "%d quarts in the tank, no glass needed" % int(res.jars))
	check(ds.suspicion == 0.0 and ms.suspicion == 0.0 and ms.jar_count() == 0, "no suspicion anywhere")
	check("column_200" in ds.still_choices() and not "column_200" in ms.still_choices(), "the 200 gallon column is only sold here")

	print("— bottles, labels and tax —")
	ds.jars = {"bourbon|4": 42, "vodka|2": 8}
	money = em.money
	check(ds.bottle("bourbon", 4, 10) == "", "bottled")
	check(ds.jars_of("bourbon", 4) == 2 and int(ds.bottles["bourbon|4"]) == 50, "40 quarts make 50 bottles")
	check(is_equal_approx(em.money, money - 75.0), "$1.50 a bottle")
	check(is_equal_approx(ds.tax_owed, 50 * 2.70 * 0.1585), "tax: $%.2f" % ds.tax_owed)
	ds.set_label("bourbon", "Old Copper", Color.RED)
	check(ds.label_for("bourbon").name == "Old Copper" and ds.label_for("rye_whiskey").name.ends_with("Rye whiskey"), "your own label, or the brewery's name")
	var tax: float = ds.tax_owed
	bk._generate_bill(ds.today())
	check(is_equal_approx(bk.current_bill.amount_owed, 200.0 + tax) and ds.tax_owed == 0.0, "it's on Monday's bill")
	bk.current_bill["due_day"] = ds.today() - 1
	check(ds.shut_reason() != "" and ds.bottle("bourbon", 4, 1) != "" and ds.maybe_pour(0.0) == 0.0, "an overdue bill shuts the doors")
	bk.current_bill["paid"] = true
	check(ds.shut_reason() == "", "paying it opens them")

	print("— the back bar —")
	ds.bottles["vodka|2"] = 5
	check(ds.stock_bar("vodka|2", 3) != "", "nothing under 3★ gets poured")
	check(ds.stock_bar("bourbon|4", 2) == "" and int(ds.bottles["bourbon|4"]) == 48, "two bottles to the bar")
	check(ds.maybe_pour(0.5) == 0.0, "most guests just have their pint")
	money = em.money
	var paid := 0.0
	for i in 28:
		paid += ds.maybe_pour(0.0)
	check(is_equal_approx(em.money, money + paid) and paid == 28 * 12.0, "28 drinks at $12")
	check(ds.bar.is_empty() and ds.open_bottle.is_empty() and ds.maybe_pour(0.0) == 0.0, "then the bottles are empty")

	print("— bars and shops —")
	check(ds.places().is_empty(), "nobody to sell to before you've delivered beer")
	for nm in dr.NH_ACCOUNTS:
		dr._nh_account(nm)["delivered"] = 2
	var all: Array = ds.places()
	check(not all.any(func(p): return p.type == "market"), "markets can't sell spirits (%d places can)" % all.size())
	var tastes := {}
	for p in all:
		tastes[p.taste] = int(tastes.get(p.taste, 0)) + 1
	check(tastes.size() == 4, "a mix of tastes: %s" % tastes)
	var good: Dictionary = all.filter(func(p): return p.taste == "whiskey")[0]
	var bad: Dictionary = all.filter(func(p): return p.taste == "clear")[0]
	var craft: Dictionary = all.filter(func(p): return p.type == "craft_bar")[0]
	ds.bottles["bourbon|3"] = 1
	check(ds.pitch_block_reason(craft, "bourbon|3") != "" and ds.pitch_block_reason(craft, "bourbon|4") == "", "a craft bar wants 4★")
	check(ds.pitch(bad, "bourbon|4") != "", "%s doesn't want whiskey" % bad.name)
	good.drops = 1
	check(ds.pitch(good, "bourbon|4") != "", "strangers don't buy")
	good.drops = 2
	check(ds.pitch(good, "bourbon|4") == "" and int(ds.bottles["bourbon|4"]) == 47, "%s takes the bourbon, for one bottle's sample" % good.name)
	var stop := {"name": good.name, "type": good.type}
	money = em.money
	var line: String = ds.deliver(stop)
	check(int(ds.bottles["bourbon|4"]) == 47 - int(good.n) and is_equal_approx(em.money, money + int(good.n) * ds.bottle_price("bourbon", 4)), "a drop-off:%s" % line)
	check(ds.deliver({"name": bad.name, "type": bad.type}) == "", "nothing for a place that didn't ask")
	ds.bottles.erase("bourbon|4")
	ds.bottles.erase("bourbon|3")
	for i in 3:
		ds.deliver(stop)
	check(not ds.accounts.has(good.name), "three times without it and they stop")

	print("— a real beer drop-off —")
	ds.bottles["bourbon|4"] = 20
	ds.pitch(good, "bourbon|4")
	dr.stops = [{"venue_id": "nh:" + good.name, "name": good.name, "borough": "the_heights", "type": good.type, "day": 0, "beer": "Pale Never Fails",
			"cases": 1, "bbl": 0.0, "pkg": "can", "status": "loaded", "late": false, "map": "nh"}]
	dr.truck = {"Pale Never Fails": {"cases": 1, "bbl": 0.0, "can_cases": 1, "quality": 80.0, "style": "American Pale Ale"}}
	var out: Dictionary = dr.deliver_stop(0)
	check(out.ok and "bottles of Old Copper" in str(out.text), str(out.text))

	print("— caught at the other still —")
	ms.still_fixed = true
	check(ms.next_fine() == 1500.0, "the fine is double: $1,500")
	ds.still_fixed = false
	check(ms.next_fine() == 750.0, "without a distillery it's $750")
	ds.still_fixed = true
	ms.add_jars("moonshine", 3, 5)
	em.money = 5000.0
	ms._agent_visit()
	check(em.money == 3500.0 and ds.shut_reason() != "", "and he shuts the distillery: %s" % ds.shut_reason())
	check(ds.can_mash(bill) != "" and ds.deliver(stop) == "", "nothing's made or sold")
	check(int(ds.bottles["bourbon|4"]) > 0, "but the bottles are still yours")
	next.call(7)
	check(ds.shut_reason() == "", "a week later it's open again")

	print("— save, load, the room and the lot —")
	var d: Dictionary = JSON.parse_string(JSON.stringify(ds.get_save_data()))
	var was: Dictionary = ds.bottles.duplicate()
	ds.reset()
	check(not ds.still_fixed and ds.permit_day == -1 and ds.bottles.is_empty(), "a new game starts without one")
	ds.load_save_data(d)
	check(ds.still_fixed and ds.bottles == was and ds.accounts.has(good.name) and ds.label_for("bourbon").name == "Old Copper", "it all comes back")
	change_scene_to_file("res://scenes/distillery.tscn")
	for i in 8:
		await process_frame
	for page in ["BenchSpot", "BoardSpot"]:
		current_scene.get_node("World/" + page).interact_from_manager()
		await process_frame
		var m = current_scene.get_child(current_scene.get_child_count() - 1)
		check(m is CanvasLayer and paused, "%s opens its menu" % page)
		m._close()
		await process_frame
	var still = current_scene.get_node("World/Still")
	still.interact_from_manager()
	await process_frame
	check(still._menu != null and still._ms() == ds, "the still opens, and it's this one")
	still._close()
	check(not paused, "all closed again")
	for state in ["empty", "building", "open"]:
		ds.still_fixed = state == "open"
		ds.open_day = -1 if state == "empty" else ds.today() + 1
		var lot = load("res://scripts/distillery/distillery_lot.gd").new()
		current_scene.add_child(lot)
		await process_frame
		check((lot.get_node_or_null("Entrance") != null) == (state == "open"), "the lot: %s" % state)
		lot.free()
	print("%s (%d failed)" % ["ALL PASS" if fails == 0 else "FAILED", fails])
	quit(1 if fails > 0 else 0)

func _const(k: String) -> int:
	return int(load("res://scripts/distillery/distillery_state.gd").get_script_constant_map()[k])
