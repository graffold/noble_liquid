# sales_demand_test.gd — headless self-test for SalesDemand + flagship habit
# (LB_Sales_Demand_Spec.md build steps 1–2).
# Run: godot --headless --path <project> --script scripts/tests/sales_demand_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _run() -> void:
	var sd = root.get_node("SalesDemand")
	var ft = root.get_node("FlagshipTracker")
	sd.load_save_data({})
	ft.flagships = []
	ft.rotator_first_week = {}
	ft.penalized_batches = []

	print("— style pull (authored BeerStyleDatabase popularity) —")
	var ipa_h: float = sd.style_pull("the_heights", "American IPA")
	var ipa_c: float = sd.style_pull("clonewood", "American IPA")
	var lite_co: float = sd.style_pull("crystal_oasis", "American Light Lager")
	print("  IPA Heights %.2f  IPA Clonewood %.2f  Light Lager Crystal Oasis %.2f" % [ipa_h, ipa_c, lite_co])
	_check(ipa_h > ipa_c, "Heights wants IPA more than Clonewood (10 vs 5)")
	_check(lite_co < 0.4, "light lager is unpopular in Crystal Oasis (pop 2)")
	_check(sd.family_of("American IPA") == "hoppy", "display-name style resolves to its family")
	_check(sd.style_pull("x", "Mystery Ale") >= 0.05, "unknown style falls back, floor holds")

	print("— display-name styles resolve to a family (serve scoring + reputation) —")
	var unmapped: Array = []
	for s in BeerStyleDatabase.all_styles():
		if StyleSimilarity.family_of(s.style_name) == "other" and s.style_name != "Pumpkin Ale":
			unmapped.append(s.style_name)
	_check(unmapped.is_empty(), "every BeerStyleDatabase style has a family %s" % (str(unmapped) if not unmapped.is_empty() else ""))
	_check(StyleSimilarity.family_of("American Pale Ale") == "hoppy", "American Pale Ale → hoppy")
	_check(StyleSimilarity.order_penalty("ipa", "American Pale Ale", 1.0, false) == 0.0,
		"asked for 'something hoppy', got a pale ale → no penalty")
	_check(StyleSimilarity.order_penalty("pilsner", "American Pale Ale", 1.0, false) < 0.0,
		"asked for a pilsner, got a pale ale → still a (smaller) penalty")
	_check(StyleSimilarity.family_of("witbier") == StyleSimilarity.family_of("Belgian Witbier"), "wit short key + display agree")

	print("— quality curves / second pint —")
	_check(sd.quality_mult("taproom", 40) < sd.quality_mult("distributor", 40), "taproom punishes bad beer harder than distro")
	_check(is_equal_approx(sd.p_second_pint(100), 0.80), "sat 100 → 80%")

	print("— flagship habit (per bbl poured on-spec) —")
	ft.flagships = [{ "brand": "Big Fluff", "style": "New England IPA", "family": "hoppy",
		"scope": 0, "source": "test", "unlock_day": 1, "prestige": 0.0, "name": "Big Fluff", "habit": 0.0 }]
	ft._brand_avg_cache = { "Big Fluff": 85.0, "__built": true }
	var base_traffic: float = ft.traffic_multiplier()
	var base_whole: float = ft.daily_wholesale_income()
	# 31 bbl at 124 pints/bbl… use whole-bbl pours to keep it fast: 1 bbl = 3968 oz.
	for i in 30:
		sd.record_pour("the_heights", "New England IPA", 3968.0, 84.0, 90.0, "taproom", "Big Fluff")
	var h: float = ft.flagships[0]["habit"]
	print("  habit after 30 bbl on-spec: %.1f" % h)
	_check(absf(h - 30.0 * 0.67) < 0.01, "habit = 0.67 per bbl poured on-spec")
	_check(ft.traffic_multiplier() > base_traffic, "habit raises taproom traffic pull")
	_check(ft.daily_wholesale_income() > base_whole, "habit raises wholesale income")
	_check(ft.habit_loyal_ask_bonus() > 0.0, "habit raises by-name asks")
	var rot: Dictionary = ft.rotation_mult("Big Fluff", "New England IPA", "taproom", "", 0)
	_check(absf(float(rot["mult"]) - (1.0 + h * 0.006)) < 0.001, "flagship demand ×(1 + habit×0.006), never fatigues")

	print("— off-spec batch hits once —")
	sd.record_pour("the_heights", "New England IPA", 16.0, 70.0, 50.0, "taproom", "Big Fluff")   # dev 15 → −10
	var h2: float = ft.flagships[0]["habit"]
	sd.record_pour("the_heights", "New England IPA", 16.0, 70.0, 50.0, "taproom", "Big Fluff")   # same batch
	_check(absf(h2 - (h - 10.0)) < 0.01, "off-spec batch (Δ15) costs 10 habit")
	_check(absf(float(ft.flagships[0]["habit"]) - h2) < 0.01, "same batch doesn't hit twice, earns nothing")
	sd.record_pour("the_heights", "New England IPA", 16.0, 60.0, 50.0, "taproom", "Big Fluff")   # dev 25 → −25
	_check(absf(float(ft.flagships[0]["habit"]) - maxf(h2 - 25.0, 0.0)) < 0.01, "badly off-spec batch (Δ25) costs 25 (floored at 0)")

	print("— dry days —")
	ft._habit_day([])   # close the day the flagship WAS poured
	sd.record_pour("clonewood", "American Lager", 16.0, 75.0, 70.0, "taproom", "Shift Lager")
	var notes: Array = []
	ft._habit_day(notes)   # taproom poured today, flagship didn't
	_check(int(ft.flagships[0].get("dry_days", 0)) == 1, "flagship unpoured on an open day = 1 dry day")

	print("— rotator novelty —")
	var r0: Dictionary = ft.rotation_mult("Shift Lager", "American Lager", "taproom", "", sd.weeks_closed)
	_check(absf(float(r0["mult"]) - 1.15) < 0.001, "rotator: +15% new on tap")
	var r5: Dictionary = ft.rotation_mult("Shift Lager", "American Lager", "bars", "novelty", sd.weeks_closed + 5)
	_check(absf(float(r5["mult"]) - 0.60) < 0.001, "rotator at novelty account after 5 wks ×0.60")
	var r9: Dictionary = ft.rotation_mult("Shift Lager", "American Lager", "bars", "novelty", sd.weeks_closed + 9)
	_check(absf(float(r9["mult"]) - 0.5) < 0.001, "novelty floor ×0.5")

	print("— weekly report —")
	var rep: Dictionary = sd.build_week_report()
	for r in rep["rows"]:
		print("  %s: %d pints %.2f bbl best in %s" % [r["name"], r["pints"], r["bbl"], r["top_borough"]])
		for f in r["factors"]:
			print("      %+d%%  %s" % [int(round(float(f["pct"]))), f["label"]])
	_check(rep["rows"][0]["name"] == "New England IPA", "display names kept as-is in the report")

	print("— recipe changes (hop substitutes + BRAND SPECIALIST) —")
	_check(HopDatabase.substitution_cost("Citra", "Mosaic") == HopDatabase.SUB_CLOSE, "Citra→Mosaic is a close sub")
	_check(HopDatabase.substitution_cost("Strata", "Mosaic") == HopDatabase.SUB_CLOSE, "Strata→Mosaic named in its group")
	_check(HopDatabase.substitution_cost("Columbus (CTZ)", "Warrior") == HopDatabase.SUB_CLOSE, "CTZ↔Warrior via '(CTZ)'")
	_check(HopDatabase.substitution_cost("Saaz", "Liberty") == HopDatabase.SUB_COUSIN, "Noble ↔ Noble-adjacent = cousins")
	_check(HopDatabase.substitution_cost("Citra", "Simcoe") == HopDatabase.SUB_DIFFERENT, "Citra→Simcoe is a different beer")
	var base_sig := { "base_malt": "2-Row", "specialty": ["Carapils"], "bitter": ["Magnum"],
		"flavor": ["Citra"], "dry": ["Citra", "Mosaic"], "yeast": "Pacific Hop" }
	var close_sig: Dictionary = base_sig.duplicate(true); close_sig["dry"] = ["Galaxy", "Mosaic"]
	var far_sig: Dictionary = base_sig.duplicate(true); far_sig["dry"] = ["Mosaic", "Simcoe"]
	var yeast_sig: Dictionary = far_sig.duplicate(true); yeast_sig["yeast"] = "Fogbreak"; yeast_sig["base_malt"] = "Maris Otter"
	var c_close: float = ft.recipe_change_cost(base_sig, close_sig)["cost"]
	var c_far: float = ft.recipe_change_cost(base_sig, far_sig)["cost"]
	var c_big: float = ft.recipe_change_cost(base_sig, yeast_sig)["cost"]
	print("  dry Citra→Galaxy %.2f   dry Citra→Simcoe %.2f   + new yeast & base malt %.2f" % [c_close, c_far, c_big])
	_check(c_close < c_far * 0.3, "a close hop sub costs far less than a different hop")
	_check(absf(c_far - 14.4) < 0.01, "different dry hop = 1.2 × 12 = 14.4")
	_check(c_big == 30.0, "hop + yeast + base malt change caps at 30")
	var bit_sig: Dictionary = base_sig.duplicate(true); bit_sig["bitter"] = ["Warrior"]
	_check(float(ft.recipe_change_cost(base_sig, bit_sig)["cost"]) <= 0.3 * 12.0 + 0.01, "bittering swaps barely register (×0.3)")
	var stp = root.get_node("SkillTreeProgress")
	stp.unlocked["JobBrewer_brand_specialist_4"] = true
	var c_spec: float = ft.recipe_change_cost(base_sig, far_sig)["cost"]
	stp.unlocked.erase("JobBrewer_brand_specialist_4")
	print("  same Citra→Simcoe swap with BRAND SPECIALIST 4: %.2f" % c_spec)
	_check(absf(c_spec - 1.44) < 0.01, "BRAND SPECIALIST 4 makes hop swaps nearly free (×0.1)")
	_check(float(ft.recipe_change_cost(base_sig, yeast_sig)["hop_cost"]) > 0.0, "yeast/malt changes aren't eased by the hop skill")

	print("— recipe change through a real BrewLog brew —")
	var bl = root.get_node("BrewLog")
	ft.flagships[0]["habit"] = 50.0
	var rec := { "name": "Big Fluff", "style": "New England IPA", "base_malt": "2-Row",
		"specialty_malts": [{ "name": "Carapils", "pct": 5 }], "yeast": "Pacific Hop",
		"hop_additions": [{ "boil_min": 60, "rows": [{ "hop": "Magnum" }] }, { "boil_min": 5, "rows": [{ "hop": "Citra" }] }],
		"dry_hops": [{ "hop": "Citra" }, { "hop": "Mosaic" }] }
	bl.register_brew(rec)            # first batch as flagship: baseline only
	_check(float(ft.flagships[0]["habit"]) == 50.0, "first logged batch sets the baseline, no hit")
	bl.register_brew(rec)            # same recipe again
	_check(float(ft.flagships[0]["habit"]) == 50.0, "same recipe = no hit")
	var rec2: Dictionary = rec.duplicate(true)
	rec2["dry_hops"] = [{ "hop": "Simcoe" }, { "hop": "Mosaic" }]
	bl.register_brew(rec2)
	print("  habit after swapping dry-hop Citra→Simcoe: %.2f  note: %s" % [ft.flagships[0]["habit"], str(ft._habit_notes.back()) if not ft._habit_notes.is_empty() else "-"])
	_check(absf(float(ft.flagships[0]["habit"]) - (50.0 - 14.4)) < 0.01, "real brew with a changed dry hop costs habit")

	print("— save / load —")
	var fsave: Dictionary = JSON.parse_string(JSON.stringify(ft.get_save_data()))
	var ssave: Dictionary = JSON.parse_string(JSON.stringify(sd.get_save_data()))
	var hh: float = ft.flagships[0]["habit"]
	ft.load_save_data(fsave)
	sd.load_save_data(ssave)
	_check(absf(float(ft.flagships[0]["habit"]) - hh) < 0.01, "habit survives save (JSON)")
	_check(ft.rotator_first_week.has("Shift Lager"), "rotator weeks survive save")
	_check(sd.lifetime_bbl("New England IPA", "the_heights") > 30.0, "lifetime bbl survives save")

	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
