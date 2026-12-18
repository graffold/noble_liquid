# water_smoke.gd — brewing water (WaterState + Water Station + beer score).
# Checks: which water suits which style (5 types, family + style overrides);
# the manifold only feeds piped-in inlets (town tap always); filling / mixing /
# draining the HLT + CLT; a brew draws its water from the HLT (town water if
# short); knockout draws the CLT; the water bonus / penalty in the beer score;
# the Water Station fixture + menu; save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/water_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[WATER] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _run() -> void:
	var ws = root.get_node("/root/WaterState")
	var tm = root.get_node("/root/TimeManager")
	root.get_node("/root/BrewhouseLoadout").size_bbl = 5
	ws.reset()

	# ── which water for which style ──────────────────────────────────────────
	_check(Waters.match_for("gypsum", "American IPA") == 1 and Waters.match_for("gypsum", "New England IPA") == -1,
			"gypsum: great for West Coast IPA, wrong for hazy")
	_check(Waters.match_for("round", "New England IPA") == 1 and Waters.match_for("round", "American IPA") == -1,
			"round: great for hazy, wrong for West Coast")
	_check(Waters.match_for("soft", "Pilsner (German)") == 1 and Waters.match_for("soft", "American Stout") == -1, "soft: lagers yes, stouts no")
	_check(Waters.match_for("limestone", "American Stout") == 1 and Waters.match_for("limestone", "American Pale Ale") == -1, "limestone: stouts yes, pale ales no")
	_check(Waters.match_for("round", "Hefeweizen") == 1 and Waters.match_for("soft", "Hefeweizen") == -1, "wheat beers: round, not soft")
	_check(Waters.match_for("city", "American IPA") == 0 and Waters.match_for("mixed", "American Stout") == 0, "town tap + mixed are neutral")
	_check(Waters.best_for("American Stout") == "limestone" and Waters.best_for("Helles Lager") == "soft", "best water hints")
	_check(Waters.quality_adj("gypsum", "American IPA") == Waters.MATCH_BONUS and Waters.quality_adj("gypsum", "Helles Lager") == -Waters.MISMATCH_PENALTY,
			"right water +%d, wrong −%d" % [int(Waters.MATCH_BONUS), int(Waters.MISMATCH_PENALTY)])

	_check(Waters.result_line("gypsum", "American IPA").find("✓ +8") >= 0 and Waters.result_line("round", "American IPA").find("wrong for American IPA") >= 0
			and Waters.result_line("city", "American IPA").find("no bonus") >= 0, "results line: ✓ right water, ✗ wrong water, town = no bonus")
	_check(Waters.hint_for("American Stout").find("Deepstone Dark") >= 0 and Waters.hint_for("New England IPA").find("Haze Hollow") >= 0, "best-water hint names the right water")

	# ── manifold ──────────────────────────────────────────────────────────────
	_check(ws.selected == "city" and ws.is_piped("city"), "town tap is always piped in")
	_check(ws.select_inlet("gypsum").find("isn't piped") >= 0, "can't pick a water that isn't piped in")
	ws.connect_source("gypsum")
	_check(ws.select_inlet("gypsum") == "" and ws.selected == "gypsum", "pipe it back → it can feed the tanks")

	# ── tanks ────────────────────────────────────────────────────────────────
	var cap: float = ws.capacity_gal()
	_check(cap > 5.0 * 31.0, "tanks sized from the 5 BBL brewhouse (%d gal)" % int(cap))
	var m0: float = float(tm.minute_of_day)
	_check(ws.fill("hlt") == "" and is_equal_approx(float(ws.hlt.gal), cap) and str(ws.hlt.water) == "gypsum", "fill the HLT with gypsum water")
	_check(absf(fposmod(float(tm.minute_of_day) - m0, 1440.0) - Waters.FILL_MINUTES) < 0.5, "filling takes 15 game minutes")
	_check(ws.fill("hlt").find("full") >= 0, "already full")
	_check(ws.tank_temp_f("hlt") == Waters.HLT_TEMP_F, "HLT is hot (175°F)")

	# ── brewing draws ────────────────────────────────────────────────────────
	var w: String = ws.draw_for_brew(5.0)
	_check(w == "gypsum" and is_equal_approx(float(ws.hlt.gal), cap - 5.0 * Waters.BREW_GAL_PER_BBL), "a 5 BBL brew draws its water from the HLT")
	ws.select_inlet("city")
	ws.fill("hlt")
	_check(str(ws.hlt.water) == "mixed" and ws.draw_for_brew(5.0) == "city", "topping up with another water → mixed → brews like town tap")
	ws.drain("hlt")
	_check(float(ws.hlt.gal) == 0.0 and ws.draw_for_brew(5.0) == "city", "empty HLT → town water")
	ws.connect_source("soft")
	ws.select_inlet("soft")
	ws.fill("clt")
	var got: float = ws.draw_for_knockout(5.0)
	_check(is_equal_approx(got, 5.0 * Waters.KO_GAL_PER_BBL) and float(ws.clt.gal) < cap, "knockout draws cooling water from the CLT")

	# ── beer score ───────────────────────────────────────────────────────────
	# loaded at run time (its class chain needs the autoloads, which a -s script compiles before)
	var BQC = load("res://scripts/beer/beer_quality_calculator.gd")
	var good = BQC.score(BQC.batch_from_data({"target_style": "American IPA", "water": "gypsum"}))
	var bad = BQC.score(BQC.batch_from_data({"target_style": "American IPA", "water": "limestone"}))
	var tap = BQC.score(BQC.batch_from_data({"target_style": "American IPA"}))
	_check(good.water_adj == Waters.MATCH_BONUS and bad.water_adj == -Waters.MISMATCH_PENALTY and tap.water_adj == 0.0, "beer score: gypsum IPA +, limestone IPA −, old batch 0")
	_check(good.total_score > tap.total_score and tap.total_score > bad.total_score, "and it moves the total")

	# ── the fixture ──────────────────────────────────────────────────────────
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var st := WaterStation.new()
	st.name = "WaterStation"
	scene.add_child(st)
	await process_frame
	_check(st.get_node_or_null("Interact") != null and st.get_node("Interact").has_method("interact_from_manager"), "Water Station has its walk-up zone")
	st.open_water_menu()
	await process_frame
	_check(st._menu != null and st._body.get_child_count() > 6, "water menu opens (manifold + tanks)")
	st._close()
	_check("WaterStation" in root.get_node("/root/FixtureMover").FIXTURE_NAMES, "it's a movable fixture")
	_check("WaterStation" in root.get_node("/root/FixtureMover").WALL_ONLY_FIXTURES, "it only moves to spots against a wall")
	_check(Waters.water_name("gypsum") == "Pacific Bitter" and Waters.water_name("limestone") == "Deepstone Dark" and Waters.water_name("soft") == "Alpine Crisp"
			and Waters.water_name("round") == "Haze Hollow" and Waters.water_name("city") == "Town Water", "water names say the style")
	_check(Waters.water_source("gypsum") == "gypsum spring", "the source is the subtitle")
	var dp: Vector2 = WaterStation.default_position()
	var rr: Rect2 = st.reserved_rect()
	_check(absf(dp.x + rr.position.x - 40.0) < 0.5 and absf(dp.y + rr.position.y - 30.0) < 0.5, "default spot: tucked into the top-left corner")
	var bl = root.get_node("/root/BrewhouseLoadout")
	var cap5: float = ws.capacity_gal()
	bl.set_size(15)
	await process_frame
	_check(ws.capacity_gal() > cap5 * 2.5 and st.scale.x > 1.5, "15 BBL brewhouse: %d gal tanks (5 BBL: %d), drawn bigger" % [int(ws.capacity_gal()), int(cap5)])
	bl.set_size(5)

	# ── wrong-water popup before a brew ─────────────────────────────────────
	ws.disconnect_source("round")
	ws.connect_source("gypsum")
	ws.select_inlet("gypsum")
	ws.drain("hlt")
	ws.fill("hlt")
	var chk: Dictionary = ws.brew_water_check("New England IPA", 5.0)
	_check(bool(chk.wrong) and str(chk.best) == "round" and not bool(chk.best_ready), "gypsum in the HLT is wrong for a hazy; Haze Hollow isn't piped yet")
	ws.connect_source("round")
	_check(bool(ws.brew_water_check("New England IPA", 5.0).best_ready), "once Haze Hollow is piped, switching is offered")
	_check(ws.switch_hlt_to("round") == "" and str(ws.hlt.water) == "round" and not bool(ws.brew_water_check("New England IPA", 5.0).wrong),
			"switch: HLT drained + refilled with Haze Hollow")
	ws.select_inlet("gypsum")
	ws.drain("hlt")
	ws.fill("hlt")
	var went := [false]
	WaterCheckPopup.check_then(scene, "New England IPA", 5.0, func(): went[0] = true)
	await process_frame
	var pop: Node = null
	for c in scene.get_children():
		if c is WaterCheckPopup:
			pop = c
	_check(pop != null and not went[0], "wrong water → the popup stops the brew and asks")
	pop._switch("city")
	_check(went[0] and str(ws.hlt.water) == "city", "\"Use town water\" refills the HLT from the tap, then the brew goes on")
	var went2 := [false]
	WaterCheckPopup.check_then(scene, "American IPA", 5.0, func(): went2[0] = true)
	_check(went2[0], "fine water → no popup, brew starts right away")
	ws.select_inlet("gypsum")
	ws.drain("hlt")
	ws.fill("hlt")
	var went3 := [false]
	WaterCheckPopup.check_then(scene, "New England IPA", 5.0, func(): went3[0] = true)
	await process_frame
	for c in scene.get_children():
		if c is WaterCheckPopup and not c.is_queued_for_deletion():
			c._continue()
	_check(went3[0] and str(ws.hlt.water) == "gypsum", "\"Brew anyway\" keeps the water and starts")
	var went4 := [false]
	WaterCheckPopup.check_then(scene, "New England IPA", 5.0, func(): went4[0] = true)
	await process_frame
	var pop4: Node = null
	for c in scene.get_children():
		if c is WaterCheckPopup and not c.is_queued_for_deletion():
			pop4 = c
	pop4._cancel()
	await process_frame
	_check(not went4[0] and str(ws.hlt.water) == "gypsum" and not is_instance_valid(pop4), "\"Cancel\" backs out: no brew, tank untouched")

	# ── save ─────────────────────────────────────────────────────────────────
	var d: Dictionary = JSON.parse_string(JSON.stringify(ws.get_save_data()))
	ws.reset()
	ws.load_save_data(d)
	_check(ws.is_piped("gypsum") and ws.selected == "gypsum" and float(ws.clt.gal) > 0.0, "inlets, selection + tanks survive save/load")

	ws.reset()
	print("[WATER] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
