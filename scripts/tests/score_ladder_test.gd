# score_ladder_test.gd — how far each bit of care gets a beer (user 12-28): 80 for a clean
# brew, 84 with the best ingredients, 85 with the right water and a brand you know, 90-94 with
# a decent salt dose, 95+ only when it's dialled in. Also: the brew day's water, salts, yeast
# and brand count reach the score, and a cheap 83 still sells.
# Run: godot --headless --path . --script res://scripts/tests/score_ladder_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[LADDER] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fail += 1

func _run() -> void:
	await process_frame
	var BQC = load("res://scripts/beer/beer_quality_calculator.gd")
	var five := {"malt_quality": 92.0, "hop_quality": 92.0}

	# ── every style climbs the same ladder ───────────────────────────────────
	var off: Array = []
	for s in BeerStyleDatabase.all_styles():
		var n: String = s.style_name
		var srm: float = (s.srm_min + s.srm_max) / 2.0
		var spring := Waters.best_for(n)
		var salt := BrewSalts.best_for(n)
		var need := BrewSalts.perfect_ppm(n, srm) - BrewSalts.water_ppm(salt, spring)
		var clean := {"target_style": n, "actual_abv": (s.abv_min + s.abv_max) / 2.0, "actual_ibu": (s.ibu_min + s.ibu_max) / 2.0, "actual_srm": srm,
			"mash_temp_f": MashCalculator.ideal_mash_temp_for_style(s.sweetness_min, s.sweetness_max), "mash_time_min": 60,
			"body_score": (s.sweetness_min + s.sweetness_max) / 2.0, "water": "city", "brand_brews": 1}
		var dose := func(off: float): return {"salts": {salt: need + off * 15.0}}
		if SourFinish.applies(n):      # the last points of a sour or a barrel stout aren't salts: NPC facts, this far off
			dose = func(off: float): return NpcBreweryCatalog.sour_facts({"salt_miss": off * 0.5}, n)
		var known := clean.merged({"water": spring, "brand_brews": BrandKnowledge.KNOWN_BREWS}, true)
		var score := func(d: Dictionary) -> float:
			var b = BQC.batch_from_data(d)
			b.days_since_packaged = int(PeakFreshness.window(n)[0])      # drunk when it's ready
			return BQC.score(b).total_score
		var town := Waters.MATCH_BONUS if spring == "city" else 0.0      # town water is already right for these
		var rungs := {
			"clean brew": [score.call(clean) - town, 79.0, 81.0],
			"best ingredients": [score.call(clean.merged(five, true)) - town, 83.0, 85.0],
			"right water + a brand you know": [score.call(known), 84.5, 86.0],
			"…cheap malt and hops": [score.call(known.merged({"malt_quality": 45.0, "hop_quality": 45.0}, true)), 82.0, 84.0],
			"…best ingredients, no salt": [score.call(known.merged(five, true)), 87.0, 90.0],
			"…and a decent dose": [score.call(known.merged(five, true).merged(dose.call(1.0), true)), 90.0, 94.9],
			"dialled in, brewed for years": [score.call(known.merged(five, true).merged(dose.call(0.0), true).merged({"brand_brews": BrandKnowledge.MASTER_BREWS}, true)), 95.0, 99.0],
			"wrong yeast": [score.call(clean.merged({"yeast_substitution_penalty": 0.5}, true)) - town, 0.0, 72.0],
		}
		for k in rungs:
			if rungs[k][0] < rungs[k][1] or rungs[k][0] > rungs[k][2]:
				off.append("%s, %s: %.1f (want %.0f to %.0f)" % [n, k, rungs[k][0], rungs[k][1], rungs[k][2]])
	for o in off:
		print("[LADDER]      ", o)
	_check(off.is_empty(), "every style: 80, 84, 85, 90-94, 95+ (%d off)" % off.size())

	# ── knowing a brand ──────────────────────────────────────────────────────
	_check(BrandKnowledge.points(1) == 0.0 and BrandKnowledge.points(3) > 0.0 and BrandKnowledge.points(5) == BrandKnowledge.KNOWN_PTS
			and BrandKnowledge.points(15) == BrandKnowledge.MASTER_PTS and BrandKnowledge.points(99) == BrandKnowledge.MASTER_PTS, "it grows with each brew, then stops")
	_check(BrandKnowledge.base_name("Black Harbor v2") == "Black Harbor" and BrandKnowledge.base_name("Night v Day") == "Night v Day", "a new version is the same brand")
	var bl = root.get_node("BrewLog")
	bl.all_brews = []
	for nm in ["Black Harbor", "Hop Boat", "Black Harbor v2"]:
		bl.register_brew({"name": nm, "style": "Dry Irish Stout"})
	_check(bl.all_brews.map(func(b): return b["brand_brews"]) == [1, 1, 2], "the brew log counts them")

	# ── brew day → fermenter → bright tank ───────────────────────────────────
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var tank = load("res://scripts/brewing/fermentor_tank.gd").new()
	scene.add_child(tank)
	await process_frame
	tank.start_fermentation({"name": "Black Harbor", "style": "Dry Irish Stout", "yeast": "Pub Classic", "water": "limestone",
		"salts": {"baking_soda": 60.0}, "yeast_substitution_penalty": 0.25})
	tank.state = tank.FermentorState.READY
	var out: Dictionary = tank.transfer_to_filter()["batch_data"]
	_check(out.get("water") == "limestone" and out.get("salts") == {"baking_soda": 60.0} and out.get("yeast_substitution_penalty") == 0.25 and out.get("brand_brews") == 3,
		"the beer leaving the tank still knows its water, salts, yeast and brand")

	# ── you don't need a 95 to make money ────────────────────────────────────
	var sd = root.get_node("SalesDemand")
	for ch in sd.CHANNELS:
		_check(sd.quality_mult(ch, 83.0) > sd.quality_mult(ch, 95.0) * 0.95 and sd.quality_mult(ch, 60.0) < sd.quality_mult(ch, 83.0), "%s: an 83 sells within 5%% of a 95" % ch)
	print("[LADDER] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
