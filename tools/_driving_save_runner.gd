# _driving_save_runner.gd — does the work for tools/make_driving_save.gd (see there).
extends Node

const SLOT: int = 1                       # "Slot 2" on the title screen
const LABEL := "Test: driving"
const PALE := "Moonbeam Pale Ale"
const RED := "Blood Moon Red Ale"
const PALE_STYLE := "American Pale Ale"
const RED_STYLE := "American Amber Ale"   # the game's red / amber ale style

## Heights shops that are already accounts: [name, beer, status]
const ACCOUNTS := [
	["The Tap List", RED, "on_tap"],
	["Campus Pub", PALE, "on_tap"],
	["The Foundry", PALE, "on_tap"],
	["Mama Rosa's", RED, "on_tap"],
	["Main St Market", PALE, "listed"],
	["Olson's Corner Market", RED, "listed"],
]

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _node(p: String) -> Node:
	return get_node_or_null(p)

func _run() -> void:
	var tree := get_tree()
	var gm = _node("/root/GameManager")
	gm.is_new_game = true
	gm.starting_borough = 1                # The Heights
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(60)
	for c in tree.current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
			_node("/root/MenuStack").pop()
	await _frames(5)
	var lr = _node("/root/LessonRunner")
	if lr and lr.has_method("is_running") and lr.is_running() and lr.has_method("_end_lesson"):
		lr._end_lesson()

	# ── who we are ──
	gm.brewery_name = "Hoppy Moon"
	gm.farm_name = ""
	gm.player_name = "Brewer"
	gm.brewery_logo = _moon_logo()
	gm.brand_color = Color("1b2245")
	_node("/root/EconomyManager").money = 50000.0

	# ── Tuesday, 8 AM (a delivery morning) ──
	var tm = _node("/root/TimeManager")
	tm.year = 1
	tm.month = 3
	tm.day = 2
	tm.hour = 8
	tm.minute_of_day = 480.0
	tm._day_timer = (8.0 / 24.0) * tm.REAL_SECONDS_PER_DAY
	print("[driving save] day of week = %d (1 = Tuesday)" % tm.day_of_week())

	# ── story lessons out of the way (a driving test — nobody walks in to teach brewing) ──
	if lr:
		for id in LessonDatabase.ids():
			lr.completed[id] = true
			lr.completed_day[id] = 0

	# ── the two beers ──
	var rl = _node("/root/RecipeLibrary")
	var bm = TestSetup._find_primary_manager(tree, TestSetup._find_primary_site(tree))
	var size_bbl: int = int(bm.size_bbl) if bm else 5
	var pale: Dictionary = TestSetup._pale_ale_recipe(size_bbl)
	pale["name"] = PALE
	pale["label_color"] = "e8b54aff"
	pale["livery"] = _label("e8b54aff", "PALE ALE", "1b2245ff")
	var red: Dictionary = TestSetup._pale_ale_recipe(size_bbl)
	red["name"] = RED
	red["style"] = RED_STYLE
	red["label_color"] = "a8322dff"
	red["livery"] = _label("a8322dff", "RED ALE", "f5e6a8ff")
	rl.add_recipe(pale)
	rl.add_recipe(red)

	# ── kegs: the 8 half-barrels + 8 sixtels → 4 + 4 of each beer ──
	var halves: Array = []
	var sixtels: Array = []
	for k in tree.get_nodes_in_group("beer_kegs"):
		if int(k.keg_size) == 1:
			halves.append(k)
		else:
			sixtels.append(k)
	halves.sort_custom(func(a, b): return int(a.keg_id) < int(b.keg_id))
	sixtels.sort_custom(func(a, b): return int(a.keg_id) < int(b.keg_id))
	var fdate: String = tm.formatted_date()
	var filled := { PALE: 0, RED: 0 }
	for list in [halves.slice(0, 8), sixtels.slice(0, 8)]:
		for i in list.size():
			var keg = list[i]
			var beer: String = PALE if i < list.size() / 2 else RED
			keg.state = 0
			keg.is_clean = true
			keg.batch_data = {}
			keg.pints_in_keg = 0.0
			keg.fill_with_beer(_batch(beer), 9999.0, fdate, 84.0 if beer == PALE else 81.0, 86.0, true)
			filled[beer] = int(filled[beer]) + 1
	print("[driving save] kegs filled: ", filled, " (halves %d, sixtels %d in scene)" % [halves.size(), sixtels.size()])

	# ── case pallets next to the keg storage ──
	var anchor := Vector2(900, 1100)
	for p in tree.get_nodes_in_group("pallets"):
		if str(p.name) == "HalfBBLPallet":
			anchor = p.global_position
	_case_pallet("HM_MoonbeamCans", PALE, "can_cases_full", 60, "can", anchor + Vector2(0, -130))
	_case_pallet("HM_BloodMoonBottles", RED, "bottle_cases_full", 40, "bottle", anchor + Vector2(110, -130))

	# ── both beers in the Beer Line Up ──
	var sku = _node("/root/SkuLineup")
	sku.slot_count = 2
	sku.slots = [PALE, RED]
	sku.last_swap_day = [-999, -999]
	sku.added_day = { PALE: tm.total_day_count() - 14, RED: tm.total_day_count() - 14 }
	sku.retired = {}

	# ── shop accounts in The Heights ──
	var va = _node("/root/VenueAccounts")
	var brep = _node("/root/BreweryReputation")
	if brep:
		brep.overall = 40.0
	for a in ACCOUNTS:
		for id in va.venues:
			var v: Dictionary = va.venues[id]
			if v["name"] == a[0] and v["borough"] == "the_heights":
				v["status"] = a[2]
				v["beer"] = a[1]
				v["lines"] = 1 if a[2] == "on_tap" else 0
				v["weeks"] = 3
				v["relationship"] = 55.0
				v["beer_quality"] = 84.0 if a[1] == PALE else 81.0
				v["beer_style"] = PALE_STYLE if a[1] == PALE else RED_STYLE

	# ── Tuesday's manifest, loaded on the truck from the real cases + kegs ──
	var dr = _node("/root/DeliveryRoutes")
	dr.stops.clear()
	dr.truck.clear()
	dr.van_pallets = []
	dr.van_loose = {}
	dr.next_invoice = 1
	dr._build_manifest(DeliveryRoutes.TUESDAY)
	var loaded: String = dr.load_truck()
	print("[driving save] ", loaded)
	for s in dr.todays_book_stops():
		print("   ticket #%d  %-22s %s" % [int(s["invoice_no"]), s["name"],
			", ".join((s.get("invoice_lines", []) as Array).map(func(l): return "%d× %s" % [int(l["qty"]), l["desc"]]))])
	print("[driving save] pieces to pack: ", dr.pieces_for_today())
	print("[driving save] still in the brewery: ", va.stock_by_beer())

	# ── save it ──
	var ss = _node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.save_label = LABEL
	ss.save_game()
	print("[driving save] saved \"%s\" to slot index %d (title screen: Slot %d)" % [LABEL, SLOT, SLOT + 1])
	await _frames(5)
	get_tree().quit()

func _batch(beer: String) -> Dictionary:
	return {
		"recipe_name": beer,
		"target_style": PALE_STYLE if beer == PALE else RED_STYLE,
		"label_color": "e8b54a" if beer == PALE else "a8322d",
		"actual_abv": 5.4 if beer == PALE else 5.6,
		"actual_ibu": 38.0 if beer == PALE else 28.0,
	}

func _case_pallet(pname: String, beer: String, cargo: String, qty: int, pkg: String, pos: Vector2) -> void:
	var p := Pallet.new()
	p.name = pname
	get_tree().current_scene.add_child(p)
	p.global_position = pos
	p.load_cargo(cargo, qty)
	p.set_meta("packaged_beer_data", { "recipe_name": beer, "target_style": PALE_STYLE if beer == PALE else RED_STYLE,
		"total_score": 84.0 if beer == PALE else 81.0, "grade": "B+", "package_type": pkg,
		"days_since_packaged": 3, "cases_count": qty,
		"label_color": "e8b54a" if beer == PALE else "a8322d" })

## The Hoppy Moon brewery logo: a pale moon in a navy night sky with stars.
func _moon_logo() -> Dictionary:
	var glow := LiveryDesign.new_shape("circle")
	glow.merge({ "u": 0.5, "v": 0.42, "size": 0.62, "size_x": 0.62, "size_y": 0.62, "color": "2c3a6bff" }, true)
	var moon := LiveryDesign.new_shape("moon")
	moon.merge({ "u": 0.5, "v": 0.42, "size": 0.46, "size_x": 0.46, "size_y": 0.46, "color": "f5e6a8ff" }, true)
	var stars: Array = []
	for s in [[0.2, 0.18, 0.09], [0.82, 0.24, 0.07], [0.76, 0.66, 0.05], [0.24, 0.62, 0.05]]:
		var st := LiveryDesign.new_shape("star")
		st.merge({ "u": s[0], "v": s[1], "size": s[2], "size_x": s[2], "size_y": s[2], "color": "ffffffff" }, true)
		stars.append(st)
	var txt := LiveryDesign.new_text("HOPPY MOON", 26.0)
	txt.merge({ "u": 0.5, "v": 0.86, "color": "f5e6a8ff" }, true)
	return { "container": 0, "finish": 1, "transparent_bg": false, "base_color": "1b2245ff",
		"lid_color": "ccccd1ff", "crown_color": "ccccd1ff", "wax_color": "8c1a1fff",
		"elements": [glow, moon] + stars + [txt] }

## A can label: the moon over the beer's colour, brewery + beer name.
func _label(base: String, beer_txt: String, ink: String) -> Dictionary:
	var moon := LiveryDesign.new_shape("moon")
	moon.merge({ "u": 0.5, "v": 0.36, "size": 0.38, "size_x": 0.38, "size_y": 0.38, "color": ink }, true)
	var t1 := LiveryDesign.new_text("HOPPY MOON", 18.0)
	t1.merge({ "u": 0.5, "v": 0.68, "color": ink }, true)
	var t2 := LiveryDesign.new_text(beer_txt, 22.0)
	t2.merge({ "u": 0.5, "v": 0.84, "color": ink }, true)
	return { "container": 0, "finish": 1, "transparent_bg": false, "base_color": base,
		"lid_color": "ccccd1ff", "crown_color": "ccccd1ff", "wax_color": "8c1a1fff",
		"elements": [moon, t1, t2] }
