# fruit_season_smoke.gd — seasonal wild fruit, quarter-picking + the strip
# penalty, and the greenhouse (user 11-26).
#   • FruitDB: forest fruit by season (spring has the most), greenhouse tropicals
#   • every fruit is a still ingredient with its own spirit (rum, kirsch…)
#   • a patch: ¼ a pick, out of season nothing, the last ¼ needs a confirm,
#     stripped → half a crop next season, left → full + maybe a sprout
#   • greenhouse beds: plant any season, crop, regrow / one-crop, carrier part-fit
# Run:  Godot --headless --path . -s res://scripts/tests/fruit_season_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[FRUIT] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _set_season(tm, season: int, year: int = 1) -> void:
	tm.year = year
	tm.month = [2, 5, 8, 11][season]
	tm.current_season = season
	tm.season_changed.emit(season)

func _run() -> void:
	var tm = root.get_node("/root/TimeManager")
	var fs = root.get_node("/root/ForestState")
	var carry = root.get_node("/root/CarryState")
	var gs = root.get_node("/root/GreenhouseState")
	var em = root.get_node("/root/EconomyManager")

	# ── the table ──────────────────────────────────────────────────────────
	var counts := []
	for s in 4:
		counts.append(FruitDB.forest_in(s).size())
	print("[FRUIT] forest fruit per season (winter, spring, summer, fall): ", counts)
	_check(counts[FruitDB.SPRING] > counts[FruitDB.SUMMER] and counts[FruitDB.SPRING] >= counts[FruitDB.FALL], "spring has the most wild fruit")
	_check(counts[FruitDB.WINTER] >= 2, "something to pick even in winter (persimmons, rose hips)")
	_check("peach" in FruitDB.forest_in(FruitDB.SUMMER) and not ("peach" in FruitDB.greenhouse_keys()) and not ("peach" in FruitDB.volunteer_keys()), "peaches: a summer tree outside, not a greenhouse fruit")
	var gk: Array = FruitDB.greenhouse_keys()
	_check("sugarcane" in gk and "banana" in gk and "orange" in gk and "agave" in gk and gk.size() >= 10, "greenhouse grows the tropicals (%d)" % gk.size())
	for k in FruitDB.FRUITS:
		var row: Dictionary = Moonshine.ingredient(str(k))
		if row.is_empty() or not bool(row.get("fruit", false)):
			_check(false, "%s is a still ingredient" % k)
			break
	_check(Moonshine.natural_style({"sugarcane": 60.0, "corn": 20.0}).style == "rum", "mostly sugarcane = rum")
	_check(Moonshine.natural_style({"blackberry": 40.0, "elderberry": 10.0}).style == "blackberry_brandy", "mostly blackberries = blackberry brandy")
	_check(Moonshine.natural_style({"apple": 40.0, "pear": 20.0, "beet": 40.0}).style == "applejack", "old bills still work (applejack)")
	_check(Moonshine.style_name("slivovitz").contains("slivovitz") and Moonshine.style_mult("agave_spirit") > 1.0, "fruit spirits are named + priced")
	_check(Carry.carries("blackberries") and Carry.carries("sugarcane") and Carry.can_green("apples") and not Carry.can_green("elderflowers"),
			"every fruit is carried; flowers can't be picked green")
	_check(float(Carry.new_lot("mulberries", 10.0, false).life) < float(Carry.new_lot("crabapples", 10.0, false).life), "mulberries spoil fast, crabapples keep")

	# ── a forest patch: quarters, season, strip penalty, sprouts ────────────
	fs.patches.clear()
	fs.sprouts.clear()
	var host := Node2D.new()
	root.add_child(host)
	current_scene = host
	var bush: ForageNode = ForageNode.new()
	bush.name = "TestBush"
	bush.yield_var = "blackberries"
	bush.display_name_label = "Blackberries"
	bush.yield_amount = 20
	bush.near_trail = true
	host.add_child(bush)
	await _frames(2)
	_set_season(tm, FruitDB.SPRING)
	_check(bush.is_patch() and not bush.in_season() and bush.in_blossom(), "blackberries in spring: leaves + blossom")
	_check(bush._pick(false) == 0.0, "nothing to pick out of season")
	_check(bush.prompt_text().contains("summer"), "prompt says when it fruits: '%s'" % bush.prompt_text())
	_set_season(tm, FruitDB.SUMMER)
	carry.reset()
	carry.switch_to("basket")
	_check(is_equal_approx(bush.patch_left(), 20.0), "summer: a full 20 lb bush")
	_check(is_equal_approx(bush._pick(false), 5.0) and is_equal_approx(bush.patch_left(), 15.0), "one pick = ¼ (5 lb)")
	bush._pick(false); bush._pick(true)
	_check(is_equal_approx(bush.patch_left(), 5.0) and carry.carried_of("blackberries") >= 14.5, "three quarters picked (one green)")
	_check(bush._pick(false) == 0.0 and bush.prompt_text().contains("AGAIN"), "the last ¼ asks first: '%s'" % bush.prompt_text())
	var strips0: int = fs.trail_strips
	_check(is_equal_approx(bush._pick(false), 5.0) and bush.patch_left() < 0.5, "…press again and it's stripped")
	_check(fs.trail_strips == strips0 + 1, "stripping beside a trail gets noticed")
	_set_season(tm, FruitDB.SUMMER, 2)
	_check(is_equal_approx(bush.patch_left(), 10.0), "next summer: half a crop (%.0f lb)" % bush.patch_left())
	# leave the last quarter → full next year (+ maybe a sprout)
	bush._pick(false)
	_check(is_equal_approx(bush.patch_left(), 5.0), "picked to the last ¼ and left it")
	var sp_before: int = fs.sprouts.size()
	fs.maybe_sprout(bush.patch_id, "blackberry", Vector2(500, 500), FruitDB.season_key(3, FruitDB.SUMMER), 0.1)
	_check(fs.sprouts.size() == sp_before + 1, "a left patch can seed a sprout")
	_set_season(tm, FruitDB.SUMMER, 3)
	_check(is_equal_approx(bush.patch_left(), 20.0), "…and comes back full")
	var d: Dictionary = fs.get_save_data()
	fs.patches.clear(); fs.sprouts.clear()
	fs.load_save_data(d)
	_check(fs.patches.has(bush.patch_id) and fs.sprouts.size() == sp_before + 1, "patches + sprouts saved")

	# ── greenhouse ─────────────────────────────────────────────────────────
	gs.reset()
	em.add_money(1000.0)
	_set_season(tm, FruitDB.WINTER, 3)
	_check(gs.plant(0, "sugarcane") == "" and not gs.is_ripe(0), "plant sugarcane in WINTER")
	_check(gs.plant(0, "mango") != "", "one start per bed")
	# wild fruit grows under glass too; in-season starts are cheaper (user 11-27)
	_check(gs.start_price("blueberry") == FruitDB.gh_base_price("blueberry"), "blueberries in WINTER: full price ($%d)" % int(gs.start_price("blueberry")))
	_set_season(tm, FruitDB.SUMMER, 3)
	_check(gs.start_price("blueberry") < FruitDB.gh_base_price("blueberry") and gs.start_price("peach") < FruitDB.gh_base_price("peach"),
			"summer: blueberry + peach starts are cheaper ($%d / $%d)" % [int(gs.start_price("blueberry")), int(gs.start_price("peach"))])
	_check(gs.start_price("mango") == FruitDB.gh_base_price("mango"), "tropicals are never in season: full price")
	var m0: float = float(em.money) if em.get("money") != null else 0.0
	_check(gs.plant(1, "blueberry") == "" and gs.fruit_of(1) == "blueberry", "plant blueberries in a bed")
	if em.get("money") != null:
		_check(is_equal_approx(m0 - float(em.money), gs.start_price("blueberry")), "…paid the in-season price")
	_set_season(tm, FruitDB.WINTER, 4)
	gs.beds[1].planted = int(tm.total_day_count()) - FruitDB.gh_grow("blueberry")
	_check(gs.is_ripe(1), "greenhouse blueberries ripen in WINTER")
	gs.clear_bed(1)
	_set_season(tm, FruitDB.WINTER, 3)
	var today: int = int(tm.total_day_count())
	gs.beds[0].planted = today - int(FruitDB.def("sugarcane").grow)
	_check(gs.is_ripe(0), "ripe after its grow days")
	carry.reset()
	carry.switch_to("basket")
	var r: Dictionary = gs.harvest(0)
	_check(is_equal_approx(float(r.taken), 60.0) and carry.carried_of("sugarcane") >= 59.5, "harvest 60 lb of cane into the basket")
	_check(not gs.is_empty(0) and not gs.is_ripe(0) and gs.days_left(0) == int(FruitDB.def("sugarcane").regrow), "cane crops again in %d days" % int(FruitDB.def("sugarcane").regrow))
	gs.plant(2, "pineapple")
	gs.beds[2].planted = today - 30
	carry.reset()
	carry.switch_to("basket")
	carry.add("apples", 45.0)
	var r2: Dictionary = gs.harvest(2)
	_check(float(r2.taken) <= 15.5 and float(gs.beds[2].get("waiting", 0.0)) >= 14.5, "carrier nearly full: the rest waits on the bed")
	carry.reset()
	carry.switch_to("basket")
	gs.harvest(2)
	_check(gs.is_empty(2), "pineapple: one crop, then the bed is free")
	var gd: Dictionary = gs.get_save_data()
	gs.reset()
	gs.load_save_data(gd)
	_check(gs.fruit_of(0) == "sugarcane", "beds saved")
	# ── wild volunteers of greenhouse fruit (user 11-27) ───────────────────
	var ci = root.get_node("/root/CraftingInventory")
	var have0: int = int(ci.get_count("sapling_fig"))
	var vol: ForageNode = ForageNode.new()
	vol.name = "TestVolunteer"
	vol.yield_var = "figs"
	vol.display_name_label = "Figs"
	vol.volunteer = true
	host.add_child(vol)
	await _frames(2)
	fs.dug_volunteers.clear()
	_set_season(tm, FruitDB.SUMMER, 4)
	_check(vol.prompt_text().contains("won't survive the winter") and vol.prompt_text().contains("greenhouse"), "a wild fig: 'won't survive the winter… greenhouse': '%s'" % vol.prompt_text())
	carry.reset()
	carry.switch_to("basket")
	_check(vol.pick_volunteer_fruit() > 0.5 and carry.carried_of("figs") > 0.5, "summer: pick its fruit")
	_check(vol.pick_volunteer_fruit() == 0.0, "…a young tree only has a little")
	_set_season(tm, FruitDB.WINTER, 5)
	_check(vol.prompt_text().contains("frost") and not vol.dig_volunteer(), "winter: the frost killed it, nothing to dig")
	_set_season(tm, FruitDB.SPRING, 5)
	_check(vol.prompt_text().contains("dig it up"), "spring: another came up")
	vol.interact_from_manager()
	_check(int(ci.get_count("sapling_fig")) == have0 + 1 and vol.prompt_text().contains("dug up"), "[E] digs it up → a fig sapling")
	_check(not vol.dig_volunteer(), "only once a year")
	_set_season(tm, FruitDB.SPRING, 6)
	_check(vol.prompt_text().contains("dig it up"), "next spring there's a new one")
	gs.reset()
	_check(gs.saplings_held().has("fig"), "the greenhouse sees your sapling")
	_check(gs.plant_sapling(4, "fig") == "" and int(ci.get_count("sapling_fig")) == have0, "plant it in a bed for free")
	_check(gs.days_left(4) == int(FruitDB.def("fig").grow) - int(round(float(FruitDB.def("fig").grow) * FruitDB.SAPLING_HEAD_START)), "…with a head start (%d d to fruit)" % gs.days_left(4))
	_check(gs.plant_sapling(5, "fig") != "", "no sapling left to plant")
	host.queue_free()
	await _frames(2)

	# ── the nursery shows its beds ─────────────────────────────────────────
	change_scene_to_file("res://scenes/hop_nursery.tscn")
	await _frames(10)
	var beds: Array = current_scene.find_children("Bed*", "Area2D", true, false)
	_check(beds.size() == gs.BED_COUNT, "the nursery has %d greenhouse beds (%d)" % [gs.BED_COUNT, beds.size()])
	if beds.size() > 3:
		beds[3].open_menu()
		await _frames(3)
		var texts: Array = []
		for b in current_scene.find_children("*", "Button", true, false):
			texts.append(str(b.text))
		var joined := " | ".join(texts)
		_check(joined.contains("Sugarcane") and joined.contains("Rum") and joined.contains("Blueberries") and joined.contains("Peaches"), "an empty bed offers tropicals + wild fruit: %s" % joined.left(140))
		beds[3]._close()

	print("[FRUIT] %s (%d failures)" % ["PASS" if fail == 0 else "FAILED", fail])
	quit(1 if fail else 0)
