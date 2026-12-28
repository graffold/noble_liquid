# sour_finish_test.gd — a sour's last 5 points (user 12-28): sourness and fruit for the quick
# ones; age, wood, barrel spot and blending for beer from the Sour Warehouse. Salts do nothing
# for either, and a barrel sour gets its style, strength and color scored like any other beer.
# Run: godot --headless --path . --script res://scripts/tests/sour_finish_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[FINISH] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fail += 1

func _pts(d: Dictionary) -> float:
	return float(SourFinish.check(d)["pts"])

func _said(d: Dictionary) -> String:
	return SourFinish.clue(SourFinish.check(d))

func _run() -> void:
	await process_frame
	var BQC = load("res://scripts/beer/beer_quality_calculator.gd")

	# ── quick sours ──────────────────────────────────────────────────────────
	for st in ["Berliner Weisse", "American Sour (Kettle Sour)", "Gose"]:
		var best := SourFinish.perfect_ph(st, 2.5)
		var at := func(off: float): return _pts({"target_style": st, "beer_ph": best + off, "final_plato": 2.5})
		_check(at.call(0.0) == SourFinish.BONUS and at.call(0.1) < 4.0 and at.call(0.1) > 1.0 and at.call(-0.1) == at.call(0.1) and at.call(0.25) == 0.0,
			"%s: pH %.1f is perfect, 0.1 off is worth %.1f" % [st, best, at.call(0.1)])
	_check(SourFinish.perfect_ph("Fruited Sour", 13.0) < SourFinish.perfect_ph("Fruited Sour", 3.0) - 0.15, "a sweeter beer can be more sour")
	_check(_said({"target_style": "Gose", "beer_ph": 3.3, "final_plato": 2.5}).contains("too sour")
			and _said({"target_style": "Berliner Weisse", "beer_ph": 3.4, "final_plato": 2.5}).contains("more sour"), "the taste says which way to go")
	var fruited := {"target_style": "Fruited Sour", "fruit_juice_lbs": 100.0, "fruit_aim_lbs": 10.0, "fruit_rate": 15.0, "final_plato": 10.0, "beer_ph": SourFinish.perfect_ph("Fruited Sour", 10.0)}
	_check(_pts(fruited) == SourFinish.BONUS and _said(fruited).contains("spot on"), "fruited: as sour and as sweet as the fruit wants")
	var dry := fruited.merged({"final_plato": 6.0, "beer_ph": SourFinish.perfect_ph("Fruited Sour", 6.0)}, true)
	_check(_pts(dry) == 3.0 and _said(dry).contains("too dry for the fruit"), "the right sourness alone gets %.1f: %s" % [_pts(dry), _said(dry)])
	_check(_pts({"target_style": "Fruited Sour", "beer_ph": 3.4, "final_plato": 3.0}) <= 3.0, "a Fruited Sour without fruit can't have them all")
	_check(_pts({"target_style": "Gose"}) == 0.0 and _said({"target_style": "Gose"}) == "", "a sour nobody measured scores as before")
	_check(_pts({"target_style": "American IPA", "beer_ph": 3.4}) == 0.0 and _pts({"target_style": "Barrel-Aged Sour", "beer_ph": 3.4}) == 0.0, "nothing for an IPA, or a Barrel-Aged Sour that never saw a barrel")

	# ── barrel sours ─────────────────────────────────────────────────────────
	var perfect := {"target_style": "Barrel-Aged Sour", "actual_srm": 9.0, "sour_age": 400.0, "sour_mean_age": 600.0, "sour_o2": SourFinish.AIR_BEST,
		"flavor_profile": {"wood": SourFinish.perfect_wood(9.0)}, "blend_bonus": SourFinish.BLEND_FULL}
	_check(_pts(perfect) == SourFinish.BONUS and _said(perfect).contains("spot on"), "the right age, wood, spot and blend: all 5")
	for t in [["sour_mean_age", 300.0, "still young"], ["sour_mean_age", 1000.0, "too old"], ["sour_o2", 0.05, "drier spot"], ["sour_o2", 0.5, "too hot and dry"], ["blend_bonus", 0.0, "different barrels"]]:
		var d := perfect.merged({t[0]: t[1]}, true)
		_check(_pts(d) < SourFinish.BONUS - 0.5 and _said(d).contains(t[2]), "%s %s: %.1f, %s" % [t[0], t[1], _pts(d), _said(d)])
	for t in [[0.1, "more wood"], [0.75, "too much wood"]]:
		var d := perfect.merged({"flavor_profile": {"wood": t[0]}}, true)
		_check(_said(d).contains(t[1]), "wood %.2f: %s" % [t[0], _said(d)])
	_check(SourFinish.perfect_wood(18.0) > SourFinish.perfect_wood(4.0) + 0.1, "a darker beer takes more wood")

	var sample := SourFinish.barrel_taste(SourFinish.check(perfect.merged({"sour_mean_age": 300.0, "blend_bonus": 0.0, "flavor_profile": {"wood": 0.1}}, true)))
	_check(sample == "it's still young, it could take more wood", "a barrel sample: %s" % sample)

	# ── the score ────────────────────────────────────────────────────────────
	var recipe := {"name": "Slow Rain", "style": "Barrel-Aged Sour", "abv": 7.0, "ibu": 10.0, "srm": 9.0, "malt_quality": 92.0, "hop_quality": 92.0, "brand_brews": 5}
	var lost := BQC.score(BQC.batch_from_data(recipe.merged(perfect.merged({"target_style": ""}, true)))).total_score as float
	var single := recipe.merged({"sour_age": 600.0, "residual_sugar": 0.1, "sour_o2": 0.21, "flavor_profile": {"wood": 0.53}})
	SourFinish.fill_facts(single)
	_check(single["target_style"] == "Barrel-Aged Sour" and single["actual_abv"] == 7.0 and single["actual_srm"] == 9.0 and single["body_score"] < 0.1, "a barrel's recipe facts reach the score")
	var one = BQC.score(BQC.batch_from_data(single))
	var blended := single.merged(perfect, true)
	var top = BQC.score(BQC.batch_from_data(blended))
	print("[FINISH]      no style %.1f, one good barrel %.1f, the perfect blend %.1f" % [lost, one.total_score, top.total_score])
	_check(one.style_match_score > 29.0 and one.total_score >= 85.0 and one.total_score < 95.0, "one decent barrel is a very good beer")
	_check(top.total_score >= 95.0 and top.blend_adj > 0.0 and top.total_score > one.total_score + 2.0, "95+ takes the blend")
	var salty = BQC.score(BQC.batch_from_data(single.merged({"salts": {"calcium_chloride": 55.0}})))
	_check(salty.total_score == one.total_score and salty.salt_adj == 0.0, "salts do nothing for it")
	BQC.stamp(blended, top)
	_check(is_equal_approx(float(blended["finish_max"]), SourFinish.BONUS) and is_equal_approx(BQC.aged(top.total_score, blended, 200.0), top.total_score)
			and BQC.aged(top.total_score, blended, 700.0) < top.total_score - 4.0, "it keeps for a year, then slips")

	# ── what the judges and the notes say ────────────────────────────────────
	var info: Dictionary = load("res://scripts/brewtown/fest_inventory.gd").batch_info(perfect.merged({"flavor_profile": {"wood": 0.8}}, true))
	_check(info["sour"] == "wood:high" and RecipeAdvice.change_for({"style": "Barrel-Aged Sour"}, "sour:" + info["sour"])["text"] == RecipeAdvice.TIPS["sour:wood:high"], "a judge can taste too much wood")
	var no_tip: Array = []
	for k in SourFinish.TASTE:
		for way in ["low", "high"]:
			if SourFinish.taste({"key": k, "say": way}) != "" and not RecipeAdvice.TIPS.has("sour:%s:%s" % [k, way]):
				no_tip.append(k + way)
	_check(no_tip.is_empty(), "every one of those comes with a fix %s" % [no_tip])
	var log := {"style": "Gose", "beer_ph": 3.4, "water": "city", "first_taste": {"score": 88.0, "srm": 4.0, "clue": "Nearly there, it's a bit too sour."}}
	_check(BrewSalts.log_amount(log) == "pH 3.40" and str(BrewSalts.log_lines(log)[-1]).contains("too sour"), "the brew log shows the pH and what it tasted like")

	# ── knocked out to the coolship: it's in the log ─────────────────────────
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var src := GDScript.new()
	src.source_code = "extends \"res://scripts/brewing/brewhouse_manager.gd\"\nfunc _is_transfer_panel_connected() -> bool:\n\treturn true\n"
	src.reload()
	var bl = root.get_node("BrewLog")
	var st = root.get_node("SourTransfer")
	bl.all_brews = []
	st.pending_batches = []
	var bm = src.new()
	scene.add_child(bm)
	await process_frame
	for i in 2:
		bm.active_recipe = {"name": "Slow Rain", "style": "Barrel-Aged Sour", "est_abv": "7.00 %", "target_ibu": 10, "est_srm": "9.0", "est_volume": "4.5 BBL", "water": "city"}
		bm.is_brewing = true
		bm._finish_brew()
	var sent: Dictionary = st.pending_batches[-1] if not st.pending_batches.is_empty() else {}
	_check(st.pending_batches.size() == 2 and int(sent.get("brand_brews", 0)) == 2 and int(sent.get("brew_id", -1)) == int(bl.all_brews[1]["brew_id"]), "each one counts as a brew of that beer")
	_check(bl.all_brews[0]["status"] == "Souring", "the log says where it is")
	_check(is_equal_approx(float(bl.all_brews[0]["current_abv"]), 7.0), "and how strong it is")
	var rack = load("res://scripts/logistics/barrel_pallet.gd").new()
	scene.add_child(rack)
	rack.barrels[0] = {"batch_data": sent.duplicate(true), "souring_start_day": 1, "fill_gal": 53.0}
	rack._show_sample(0)
	var says: Array = scene.find_child("BarrelSample", true, false).find_children("*", "Label", true, false).map(func(l): return l.text)
	_check("ABV:  7.00%" in says, "a sample from the barrel says it too")
	sent["sour_age"] = 600.0
	SourFinish.fill_facts(sent)
	_check(is_equal_approx(sent["actual_abv"], 7.0) and is_equal_approx(sent["actual_srm"], 9.0) and is_equal_approx(sent["actual_ibu"], 10.0), "and the recipe's numbers come along")
	st.pending_batches = []

	print("[FINISH] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
