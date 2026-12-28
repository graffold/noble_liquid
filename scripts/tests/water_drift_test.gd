# water_drift_test.gd — what's in the spring water (user 12-28): the ppm drifts with the season
# and the week but stays in its range, the tank keeps what it was filled with, measuring it is
# optional, and the reading ends up in the brew log and the notebook.
# Run: godot --headless --path . --script res://scripts/tests/water_drift_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[DRIFT] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fail += 1

func _go_to(tm, year: int, month: int, day: int) -> void:
	tm.year = year
	tm.month = month
	tm.day = day
	tm.current_season = tm.season_for_month(month)

func _run() -> void:
	await process_frame
	var ws = root.get_node("WaterState")
	var tm = root.get_node("TimeManager")
	root.get_node("BrewhouseLoadout").size_bbl = 5
	ws.reset()

	# ── the season and the week ──────────────────────────────────────────────
	for w in BrewSalts.IN_WATER:
		var salt: String = BrewSalts.IN_WATER[w][0]
		var r: Array = BrewSalts.water_range(salt, w)
		var in_range := true
		var by_season := {0: [], 1: [], 2: [], 3: []}
		var weeks := {}
		for y in range(1, 9):
			for m in range(1, 14):
				for d in [1, 8, 15, 22]:
					_go_to(tm, y, m, d)
					var p: float = ws.source_ppm(w)
					tm.day = d + 6
					in_range = in_range and p >= r[0] and p <= r[1] and p == ws.source_ppm(w)      # the same all week
					by_season[int(tm.current_season)].append(p)
					weeks[p] = true
		var avg: Array = by_season.values().map(func(l): return l.reduce(func(a, b): return a + b, 0.0) / l.size())
		_check(in_range and weeks.size() >= 5 and avg[1] < avg[0] and avg[0] < avg[3], "%s: %d to %d ppm, average winter %.0f, spring %.0f, summer %.0f, fall %.0f" % ([w] + r + avg))
		# measured, every beer that suits this water can still be dialled in
		var stuck: Array = []
		for b in BeerStyleDatabase.all_styles():
			if Waters.match_for(w, b.style_name) <= 0 or BrewSalts.best_for(b.style_name) != salt:
				continue
			for own in [r[0], r[1]]:
				for srm in [b.srm_min, b.srm_max]:
					var add := roundf((BrewSalts.perfect_ppm(b.style_name, srm) - own) / BrewSalts.STEP_PPM) * BrewSalts.STEP_PPM
					if add <= 0.0 or BrewSalts.quality_adj({salt: add}, b.style_name, w, srm, own) != BrewSalts.BONUS:
						stuck.append(b.style_name)
		_check(stuck.is_empty(), "%s: the perfect dose can be reached at both ends %s" % [w, stuck])
	_check(ws.source_ppm("city") == 0.0, "town water never changes")

	# ── the tank ─────────────────────────────────────────────────────────────
	_go_to(tm, 1, 4, 1)
	tm.set("_day_timer", 0.0)
	ws.connect_source("gypsum")
	ws.select_inlet("gypsum")
	_check(ws.fill("hlt") == "" and ws.hlt.ppm == ws.source_ppm("gypsum") and ws.can_measure(), "a full tank holds this week's water")
	var first: float = ws.hlt.ppm
	_check(ws.reading_text() == "Not measured. Usually 60 to 100 ppm of gypsum" and ws.brew_water_info(5.0) == {"water_ppm": first, "water_read": false}, "it doesn't say what until you measure")
	_go_to(tm, 1, 11, 1)
	_check(ws.hlt.ppm == first and ws.source_ppm("gypsum") != first, "the spring moved on, the tank didn't")
	var at: float = tm.minute_of_day
	ws.measure()
	_check(ws.reading_text() == "Measured: %d ppm of gypsum" % int(first) and not ws.can_measure() and absf(fposmod(tm.minute_of_day - at, 1440.0) - Waters.MEASURE_MINUTES) < 0.5, "measure: 10 minutes")
	ws.load_save_data(JSON.parse_string(JSON.stringify(ws.get_save_data())))
	_check(ws.hlt.ppm == first and ws.hlt.read and ws.source_ppm("gypsum") != first, "saved and loaded")
	var seed_was: int = ws.ppm_seed
	ws.draw_for_brew(5.0)
	_check(ws.hlt.read and ws.hlt.ppm == first, "what's left is still measured")
	ws.fill("hlt")
	_check(not ws.hlt.read and ws.hlt.ppm > first and ws.hlt.ppm < ws.source_ppm("gypsum"), "topped up: a blend, so measure again (%d, %d, spring %d)" % [first, ws.hlt.ppm, ws.source_ppm("gypsum")])
	ws.load_save_data({"hlt": {"gal": 200.0, "water": "round"}})
	_check(ws.hlt.ppm == 60.0 and not ws.hlt.read and ws.ppm_seed != seed_was, "an old save gets the usual water")
	ws.drain("hlt")
	_check(ws.reading_text() == "" and ws.brew_water_info(5.0)["water_ppm"] == 0.0, "nothing to measure in an empty tank")

	# ── the score uses what was really in there ──────────────────────────────
	var perfect := BrewSalts.perfect_ppm("American IPA", 8.0)
	var good := BrewSalts.quality_adj({"gypsum": perfect - 95.0}, "American IPA", "gypsum", 8.0, 95.0)
	_check(good == BrewSalts.BONUS and BrewSalts.quality_adj({"gypsum": perfect - 80.0}, "American IPA", "gypsum", 8.0, 95.0) < good, "guessing the usual 80 when it's 95 misses the peak")
	_check(BrewSalts.quality_adj({"gypsum": perfect - 80.0}, "American IPA", "gypsum", 8.0) == BrewSalts.BONUS, "beer brewed before this keeps its score")

	# ── brew day → brew log → notebook ───────────────────────────────────────
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var ci = root.get_node("CraftingInventory")
	var bl = root.get_node("BrewLog")
	var nb = root.get_node("BrewersNotebook")
	bl.all_brews = []
	nb.salt_log = {}
	var bm = load("res://scripts/brewing/brewhouse_manager.gd").new()
	scene.add_child(bm)
	ws.connect_source("gypsum")
	ws.select_inlet("gypsum")
	var brews: Array = []
	for read in [false, true]:
		ci.add("gypsum", 5)
		ws.drain("hlt")
		ws.fill("hlt")
		var recipe := {"name": "Hop Boat", "style": "American IPA", "yeast": "West Coast Ale", "brewhouse_size": 5, "water_bbl": 5.0}
		var go := [false]
		BrewSaltsPopup.ask_then(scene, recipe, func(): go[0] = true)
		await process_frame
		var pop = scene.get_children().filter(func(c): return c is BrewSaltsPopup and not c.is_queued_for_deletion())[0]
		var has := "%d." % int(ws.hlt.ppm)
		_check(pop._measure.visible and not pop._effect["gypsum"].text.ends_with("already has " + has), "popup: %s" % pop._effect["gypsum"].text)
		if read:
			pop._measure.pressed.emit()
			_check(not pop._measure.visible and pop._effect["gypsum"].text.ends_with("already has " + has) and pop._reading.text.contains(has.trim_suffix(".")), "measured: %s" % pop._effect["gypsum"].text)
		pop.find_children("Dose_gypsum", "HSlider", true, false)[0].value = 60
		_check(pop._sum.text.contains("in the beer: %s ppm" % ("%d" % int(ws.hlt.ppm + 60) if read else "120 to 160")), pop._sum.text)
		pop._continue()
		await process_frame
		bm.active_recipe = recipe.duplicate(true)
		bm._draw_brew_water()
		var tank = load("res://scripts/brewing/fermentor_tank.gd").new()
		scene.add_child(tank)
		await process_frame
		tank.start_fermentation(bm.active_recipe)
		tank.state = tank.FermentorState.READY
		var out: Dictionary = tank.transfer_to_filter()["batch_data"]
		_check(go[0] and out.get("water_ppm") == ws.hlt.ppm and out.get("water_read") == read, "the beer knows its water: %s ppm, measured %s" % [out.get("water_ppm"), out.get("water_read")])
		var bt = load("res://scripts/brewing/bright_tank.gd").new()
		scene.add_child(bt)
		await process_frame
		bt.batch_data = out
		bt._calculate_quality()
		brews.append(bl.get_batch(int(out["brew_id"])))
	var a: Array = BrewSalts.log_lines(brews[0])
	var b: Array = BrewSalts.log_lines(brews[1])
	print("[DRIFT]      ", a)
	print("[DRIFT]      ", b)
	_check(BrewSalts.log_ppm(brews[0]) == "120-160" and a[0].ends_with("(not measured)"), "log, not measured: it says so")
	_check(BrewSalts.log_ppm(brews[1]) == "%d" % int(ws.hlt.ppm + 60) and b[0].contains("%d ppm of gypsum" % int(ws.hlt.ppm)), "log, measured: the number")
	_check(a[-1].begins_with("First taste: ") and bl.tasted_brews("Hop Boat v2").map(func(x): return x["brew_id"]) == [brews[1]["brew_id"], brews[0]["brew_id"]], "both have a score to compare")
	_check(brews[0]["first_taste"]["pts"] == brews[1]["first_taste"]["pts"], "not measuring costs no points")
	var notes: Array = nb.salt_log["American IPA"]
	_check(notes.size() == 2 and notes[0]["lo"] == 120.0 and notes[0]["hi"] == 160.0 and not notes[1].has("lo"), "the notebook only knows a range for the first")

	# a guess never rules out the real answer, and it narrows things down less
	var honest := true
	var wider := true
	for srm in [6.0, 9.0, 13.0]:
		var p := BrewSalts.perfect_ppm("American IPA", srm)
		for own in [60.0, 80.0, 100.0]:
			for add in [20.0, 60.0, 100.0, 140.0, 180.0]:
				nb.salt_log = {}
				var c := BrewSalts.check({"gypsum": add}, "American IPA", "gypsum", srm, own)
				nb.note_salts("American IPA", srm, c, "gypsum", false)
				var g: Array = BrewSalts.known_range("American IPA", srm, nb.salt_log.get("American IPA", []))
				nb.salt_log = {}
				nb.note_salts("American IPA", srm, c, "gypsum", true)
				var k: Array = BrewSalts.known_range("American IPA", srm, nb.salt_log.get("American IPA", []))
				honest = honest and g[0] <= p and p <= g[1] and k[0] <= p and p <= k[1]
				wider = wider and g[0] <= k[0] and g[1] >= k[1]
	_check(honest and wider, "guesses are honest, measured notes are tighter")

	print("[DRIFT] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
