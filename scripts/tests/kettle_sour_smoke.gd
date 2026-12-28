# kettle_sour_smoke.gd — quick sours (user 12-23): cover the mash for a day, or pour lactic
# acid in the boil kettle; fruit cold side; bonus when the FG matches the fruit's own sugar.
# Run: godot --headless --path <project> --script scripts/tests/kettle_sour_smoke.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _labels(actions: Array) -> Array:
	return actions.map(func(a): return str(a.label))

func _action(actions: Array, part: String) -> Dictionary:
	for a in actions:
		if part in str(a.label):
			return a
	return {}

func _popup() -> Node:
	return current_scene.get_node_or_null("BrewAddPopup")

func _run() -> void:
	var S = load("res://scripts/brewing/sour_beer.gd")

	# ── chemistry ──
	_check(S.ph_after_hours(2.0) == 5.2, "nothing happens for the first hours")
	_check(S.ph_after_hours(12.0) > 3.8, "half a day isn't sour yet (pH %.2f)" % S.ph_after_hours(12.0))
	_check(absf(S.ph_after_hours(24.0) - 3.4) < 0.1, "a day under the cover ≈ pH %.2f" % S.ph_after_hours(24.0))
	_check(S.vinegar_after_hours(40.0) == 0.0 and S.vinegar_after_hours(72.0) > 0.3, "vinegar only after two days")
	var oz: float = S.acid_oz(5.0, 12.0, 5.2, 3.4)
	_check(oz > 70.0 and oz < 100.0, "5 bbl of 12 °P to pH 3.4 takes %.0f oz of lactic acid" % oz)
	_check(is_equal_approx(S.acid_oz(10.0, 12.0, 5.2, 3.4), oz * 2.0), "twice the beer, twice the acid")
	_check(S.acid_oz(5.0, 16.0, 5.2, 3.4) > oz, "stronger wort needs more")
	_check(is_equal_approx(S.acid_oz(5.0, 12.0, 5.2, 4.0) + S.acid_oz(5.0, 12.0, 4.0, 3.4), oz), "two pours = one big pour")

	# ── scoring ──
	_check(S.acid_adj(-1.0, 0.0, "Gose") == 0.0, "a beer nobody measured scores as before")
	_check(S.acid_adj(3.4, 1.0, "Gose") > S.acid_adj(3.4, 0.0, "Gose"), "a soured mash beats the jug")
	_check(S.acid_adj(4.4, 0.0, "Gose") < 0.0 and S.acid_adj(4.4, 0.0, "Stout") == 0.0, "a sour must be sour; a stout must not")
	_check(S.acid_adj(3.4, 0.0, "Stout") < -5.0, "a sour stout is a mistake")
	_check(S.fruit_adj(13.2, 13.0, 15.0) == S.FRUIT_MATCH_PTS, "FG = the fruit's sugar → full bonus")
	_check(S.fruit_adj(11.5, 13.0, 15.0) > 0.0 and S.fruit_adj(9.0, 13.0, 15.0) == 0.0, "fades out as it misses")
	_check(S.fruit_adj(13.0, 13.0, 1.0) < 1.0, "one berry doesn't count")
	_check(S.aim_for("strawberry") == 13.0 and S.aim_for("pineapple") == 17.0, "ordinary fruit aims for its own sugar")
	_check(S.aim_for("cherry") == 10.0 and S.aim_for("mango") == 11.0 and S.aim_for("persimmon") == 16.0, "very sweet fruit (20 °P+) aims for half")
	for bbl in [5, 15, 30, 50, 100, 250]:
		var site := Node2D.new()
		root.add_child(site)
		BrewhouseBuilder.build(site, bbl)
		for v in site.get_children():
			if v is Vessel and v.vessel_key == "mash_tun":
				v.show_souring(4.5)
				_check(v._cover != null, "the cover goes on the %d BBL mash tun" % bbl)
		site.free()
	for k in S.fruit_keys():
		var note: String = str(S.FRUIT_NOTE.get(k, "fruit"))
		_check(FlavorDatabase.has_note(note), "%s → %s is a real flavor" % [k, note])

	# ── the whole brew, in the real brewery ──
	change_scene_to_file("res://scenes/main.tscn")
	await create_timer(1.5).timeout
	var ii = root.get_node("IngredientInventory")
	var bm = current_scene.find_children("*", "BrewhouseManager", true, false)[0]
	var VI = load("res://scripts/brewing/vessel_interaction.gd")
	var recipe := {"name": "Strawberry Sour", "style": "Fruited Sour", "abv": 5.0, "attenuation": 0.75,
		"est_volume": "5.0 BBL", "grain_total_lbs": 250.0, "flavor_profile": {"bready": 0.3}, "flavor_body": 0.5}
	bm.is_brewing = true
	bm.active_recipe = recipe
	bm.current_step = bm.BrewStep.LAUTER
	bm.set_vessel_contents("mash_tun", "Strawberry Sour", Vessel.ContentsType.MASH)
	var tun = null
	var kettle = null
	for v in current_scene.find_children("*", "Vessel", true, false):
		if v.vessel_key == "mash_tun" and tun == null: tun = v
		if v.vessel_key == "boil_kettle" and kettle == null: kettle = v
	_check(tun != null and kettle != null, "found the mash tun and boil kettle")
	var vi = VI.new()
	tun.add_child(vi)
	var acts: Array = vi._mash_tun_actions(bm)
	_check(not _action(acts, "Cover the Mash").is_empty(), "mash tun offers to cover the mash: %s" % str(_labels(acts)))
	_action(acts, "Cover the Mash").callback.call()
	_check(bm.is_souring() and bm.can_start_lauter() != "", "can't lauter while it sours: %s" % bm.can_start_lauter())
	_check(not _action(vi._mash_tun_actions(bm), "Uncover Early").is_empty(), "can be uncovered early")
	_check(tun._cover != null and "souring" in tun._status_label.text, "the tun wears its cover: %s" % tun._status_label.text)
	var green: Color = tun._cover._ink.modulate

	# save it, wipe it, load it
	var saved: Dictionary = JSON.parse_string(JSON.stringify(bm.get_save_data()))
	var start: float = bm.sour_start_gm
	bm.sour_start_gm = -1.0
	bm.is_brewing = false
	bm.active_recipe = {}
	root.get_node("SaveSystem")._restore_brewhouse_mgr(bm, saved)
	await process_frame
	_check(bm.is_souring() and bm.is_brewing and is_equal_approx(bm.sour_start_gm, start), "a souring mash survives save + load")
	_check(str(bm.active_recipe.get("name", "")) == "Strawberry Sour" and tun.contents_type == Vessel.ContentsType.MASH, "…with its recipe and its mash")

	bm.sour_start_gm -= 24.0 * 60.0   # a day goes by
	paused = false                    # (the brewery opens on a menu)
	await process_frame
	await process_frame
	_check(bm._sour_ready_told, "tells the player it's ready")
	var pink: Color = tun._cover._ink.modulate
	_check(green.g > green.r and pink.r > pink.g, "the pH paper goes from green to pink")
	_check(tun._cover._bubbles.emitting and "uncover" in tun._status_label.text, "bubbling, and says: %s" % tun._status_label.text)
	_action(vi._mash_tun_actions(bm), "Uncover the Mash").callback.call()
	_check(not bm.is_souring() and absf(float(bm.active_recipe.beer_ph) - 3.4) < 0.1, "uncovered at pH %.2f" % float(bm.active_recipe.beer_ph))
	_check(tun._cover == null and "Mashing" in tun._status_label.text, "the cover comes off")
	_check(not ("ouring" in bm.can_start_lauter()) and not bm.can_cover_mash(), "lautering is free again; can't sour twice")

	# ── boil kettle: hops menu, lactic acid, lactose ──
	bm.active_recipe = recipe.duplicate(true)
	bm.current_step = bm.BrewStep.BOIL
	bm.boil_active = true
	bm.set_vessel_contents("boil_kettle", "Strawberry Sour", Vessel.ContentsType.WORT)
	vi._vessel = kettle
	ii.lactic_acid_oz = 0.0
	ii.lactose_lbs = 600.0
	acts = vi._boil_kettle_actions(bm)
	_check(not _action(acts, "Boiling").is_empty(), "the kettle menu works during the boil: %s" % str(_labels(acts)))
	bm._boil_target_min = 60.0
	bm._boil_elapsed_sec = 0.0
	bm._boil_batch_consumed = true   # hops already weighed out
	bm._boil_additions = [{"label": "Cascade", "boil_min": 60, "added": false, "ibu": 10.0},
		{"label": "Saaz", "boil_min": 10, "added": false, "ibu": 2.0}]
	acts = vi._boil_kettle_actions(bm)
	_check(_action(acts, "Add Hops: Cascade").enabled and not _action(acts, "Saaz: due in").enabled, "each hop addition has its own button, when it's due")
	_action(acts, "Add Hops: Cascade").callback.call()
	_check(bm.get_boil_additions()[0].added and _action(vi._boil_kettle_actions(bm), "Cascade").is_empty(), "the Cascade is in")
	var lac: Dictionary = _action(acts, "Add Lactic Acid")
	_check(not lac.is_empty() and not lac.enabled and "oz" in lac.tooltip, "no acid: greyed out, says how much: %s" % str(lac.get("tooltip", "")))
	ii.lactic_acid_oz = 128.0
	lac = _action(vi._boil_kettle_actions(bm), "Add Lactic Acid")
	_check(lac.enabled, "with a jug it's on")
	lac.callback.call()
	await process_frame
	var pop = _popup()
	_check(pop != null and pop._amt_lbl.text == "pH 3.4", "opens aimed at pH 3.4: %s" % pop._preview.text.replace("\n", " / "))
	pop._do_add()
	await process_frame
	_check(absf(float(bm.active_recipe.beer_ph) - 3.4) < 0.01 and ii.lactic_acid_oz < 60.0, "pH 3.4, %.0f oz left in the jug" % ii.lactic_acid_oz)
	_check(is_equal_approx(128.0 - ii.lactic_acid_oz, float(bm.active_recipe.lactic_oz)), "what's poured is what's logged")
	_action(vi._boil_kettle_actions(bm), "Add Lactose").callback.call()
	await process_frame
	pop = _popup()
	pop._set_steps(1)
	pop._do_add()
	await process_frame
	_check(float(bm.active_recipe.lactose_added_lbs) == 5.0 and ii.lactose_lbs == 595.0, "5 lb of lactose in")
	bm.boil_active = false
	bm.is_brewing = false

	# ── the fermenter ──
	var FT = load("res://scripts/brewing/fermentor_tank.gd")
	var t = FT.new()
	root.add_child(t)
	var brewed: Dictionary = recipe.duplicate(true)
	brewed.merge({"bbl": 5.0, "beer_ph": 3.4, "kettle_share": 1.0, "sour_hours": 24.0, "lactose_added_lbs": 140.0})
	t.start_fermentation(brewed)
	_check(absf(t.fg_plato - 12.4) < 1.0 and absf(t.actual_abv - 5.0) < 0.6, "140 lb lactose: finishes at %.1f °P, still %.1f%%" % [t.fg_plato, t.actual_abv])
	var fp: Dictionary = t.batch_data.flavor_profile
	_check(fp.get("tart", 0.0) > 0.4 and fp.get("yogurt", 0.0) > 0.0 and fp.get("bready", 0.0) > 0.0, "tastes tart, with the mash's yogurt note")
	var warm: Dictionary = t.fruit_preview("strawberry", 75.0)
	_check(float(warm.fg) < t.fg_plato and t.yeast_working(), "fruit on working yeast ferments out (drier)")
	t.state = t.FermentorState.CONDITIONING
	t.current_plato = t.fg_plato
	var fg0: float = t.fg_plato
	t.add_fruit("strawberry", 75.0)
	_check(absf(t.fg_plato - 13.0) < absf(fg0 - 13.0) and is_equal_approx(t.current_plato, t.fg_plato), "cold side, the fruit pulls the FG its way (%.2f → %.2f)" % [fg0, t.fg_plato])
	_check(is_equal_approx(S.fruit_aim(t.batch_data), 13.0) and is_equal_approx(float(t.batch_data.fruit_rate), 15.0), "strawberries at 13 °P, 15 lb a barrel")
	_check(t.batch_data.flavor_profile.get("strawberry", 0.0) > 0.5, "and it tastes of strawberry")

	var mix: Dictionary = t.fruit_totals("mango", 75.0 * 0.85 / 0.75)   # the same weight of juice
	_check(is_equal_approx(S.fruit_aim(mix), 12.0), "strawberry + mango, half and half: aim between 13 and 11")

	# …and all the way to the score
	var out := {"name": "x", "target_style": "Fruited Sour", "target_abv": 5.0, "final_plato": t.fg_plato, "og_plato": t.og_plato}
	S.carry(t.batch_data, out)
	var Q = load("res://scripts/beer/beer_quality_calculator.gd")
	var good = Q.score(Q.batch_from_data(out))
	_check(good.fruit_adj > 1.5 and good.sour_adj > 1.5 and good.acid_adj == S.SOUR_PTS + S.KETTLE_PTS, "score: sourness %+.1f, fruit match %+.1f" % [good.acid_adj, good.fruit_adj])
	_check(out.has("flavor_profile"), "the flavor leaves the fermenter with the beer")

	# ── the fruit menu ──
	var ci = root.get_node("CraftingInventory")
	ci.counts[str(FruitDB.def("peach").item)] = 12
	ci.counts[str(FruitDB.def("lemon").item)] = 40
	var fi = load("res://scripts/brewing/fermentor_interaction.gd").new()
	t.add_child(fi)
	fi._open_fruit_popup()
	await process_frame
	pop = _popup()
	_check(pop.choices.size() >= 2 and "→" in pop._preview.text, "fruit menu: %s / %s" % [pop._choice_lbl.text, pop._preview.text.replace("\n", " / ")])
	var before: float = float(t.batch_data.fruit_lbs)
	for i in pop.choices.size():
		if "Peach" in str(pop.choices[i].label):
			pop._set_choice(i)
	pop._set_steps(99)
	_check(pop._amt_lbl.text == "12 lb", "can't pick more than you have")
	pop._do_add()
	_check(ci.get_count(str(FruitDB.def("peach").item)) == 0 and float(t.batch_data.fruit_lbs) == before + 12.0, "12 lb of peaches went in")
	ci.counts.erase(str(FruitDB.def("lemon").item))

	# ── the shop ──
	var cat: Array = load("res://scripts/ui/computer_menu.gd").new()._get_additive_catalog()
	_check(cat.any(func(c): return c.additive_var == "lactic_acid_oz") and cat.any(func(c): return c.additive_var == "lactose_lbs"), "the computer sells lactic acid and lactose")

	if _fails > 0:
		push_error("kettle_sour_smoke FAILED (%d)" % _fails)
		print("FAILED (%d failures)" % _fails)
		quit(1)
	else:
		print("ALL PASSED")
		quit(0)
