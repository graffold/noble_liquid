# flavor_test.gd
# Self-checking sanity test for the flavor appeal core. Run headless from the
# project folder:
#   godot --headless --script scripts/tests/flavor_test.gd
#
# Every check prints PASS or FAIL with the value it saw. "It worked" = the
# final line reads ALL PASS. Any FAIL prints what was expected vs what it got.
extends SceneTree

var _passed := 0
var _failed := 0

func _init() -> void:
	print("\n=== FLAVOR APPEAL CORE — SELF TEST ===\n")

	# ── Build the reference beers ──────────────────────────────────────────
	var citrus    := _profile({"citrus": 1.0})
	var dank       := _profile({"dank": 1.0})
	var caramel    := _profile({"caramel": 0.65})
	var roast      := _profile({"roast": 1.0})
	var stout      := _profile({"caramel": 0.65, "chocolate": 0.65, "roast": 0.65})
	var big_stout  := _profile({"honey": 0.4, "caramel": 0.65, "toffee": 0.4, "chocolate": 0.65, "coffee": 0.65, "roast": 0.65})
	var muddled    := _profile({"roast": 0.8, "citrus": 0.8, "tart": 0.6})
	var wc_ipa     := _profile({"dank": 1.0, "biscuit": 0.4, "citrus": 0.6})

	# ── 1. Single notes are polarizing ─────────────────────────────────────
	print("— Single notes (polarizing) —")
	_check_range("Citrus public score", _pub(citrus), 78, 90)
	_check_range("Dank public score (meh)", _pub(dank), 38, 55)
	_check_range("Dank JUDGE score (loved)", _judge(dank), 60, 75)
	_check_range("Roast public score (meh)", _pub(roast), 40, 56)
	_check_range("Roast JUDGE score (loved)", _judge(roast), 60, 75)

	# ── 2. Complexity beats single notes (the stout example) ───────────────
	print("\n— Complexity & harmony —")
	_check_gt("Stout public > caramel-only", _pub(stout), _pub(caramel))
	_check_range("Stout public score", _pub(stout), 82, 95)
	_check_range("Stout JUDGE score", _judge(stout), 82, 95)
	_check_range("6-malt dark stout still great", _pub(big_stout), 82, 95)

	# ── 3. Muddle ruins it (big gap), even with a crowd-pleaser inside ──────
	_check_range("Muddled roast+citrus+tart", _pub(muddled), 30, 50)
	_check_lt("Muddled < its own citrus alone", _pub(muddled), _pub(citrus))

	# ── 4. Harmony bridge: a dank, biscuity IPA is GOOD ────────────────────
	print("\n— Bridge (dank + biscuit) —")
	_check_range("WC IPA dank+biscuit+citrus public", _pub(wc_ipa), 78, 92)
	_check_range("WC IPA JUDGE", _judge(wc_ipa), 80, 95)

	# ── 5. Off-flavors hurt ─────────────────────────────────────────────────
	print("\n— Off-flavors —")
	var clean := FlavorAppealCalculator.evaluate(stout, 0.0).public_score
	var tainted := FlavorAppealCalculator.evaluate(stout, 0.3).public_score
	_check_lt("Diacetyl 0.3 lowers stout score", tainted, clean)

	# ── 6. Aging mutes toward bland ─────────────────────────────────────────
	print("\n— Aging mutes flavor —")
	var fresh := _pub(stout)
	var old := FlavorAppealCalculator.evaluate(stout.aged(120, false)).public_score
	_check_lt("Aged 120d < fresh", old, fresh)
	_check_range("Aged 120d ≈ flat/bland", old, 45, 60)

	# ── 7. Fermentation: sweet first, flavor emerges later ──────────────────
	print("\n— Fermentation tasting (sweet → complex) —")
	var day2 := stout.tasted_during_fermentation(0.15)
	var day7 := stout.tasted_during_fermentation(1.0)
	_check("Early taste = sweet & simple (≤1 note)", day2.perceptible_keys().size() <= 1)
	_check("Late taste = full complexity (3 notes)", day7.perceptible_keys().size() == 3)
	_check("Early dominant is a sweet malt note", day2.dominant_key() in ["caramel", "honey", "toffee", "malty", "biscuit"])

	# ── 8. Phase 2 resolver: real recipes → profiles ───────────────────────
	print("\n— Resolver (recipe → flavor) —")

	# West Coast IPA: clean base + biscuit backbone, Centennial whirlpool,
	# Citra dry hop. Expect citrus-forward, biscuity, coherent, well-liked.
	var ipa := _recipe(5, [["American 2-Row", 9.0], ["Biscuit Malt", 0.5]],
		[["Centennial", 40.0, BeerRecipe.HopAddition.HopStep.WHIRLPOOL],
		 ["Citra", 80.0, BeerRecipe.HopAddition.HopStep.DRY_HOP]])
	var ipa_p := FlavorResolver.resolve(ipa)
	var ipa_r := FlavorAppealCalculator.evaluate(ipa_p)
	print("  IPA profile: ", _notes_str(ipa_p))
	_check("IPA has citrus", ipa_p.intensities.has("citrus"))
	_check("IPA has biscuit backbone", ipa_p.intensities.has("biscuit"))
	_check_range("IPA public score", ipa_r.public_score, 72, 97)

	# Stout: base + C-60 + chocolate malt + roasted barley, Magnum bittering
	# (60-min — should add essentially no flavor). Expect dark/roasty, coherent.
	var stout_recipe := _recipe(5,
		[["American 2-Row", 9.0], ["C-60", 0.8], ["Chocolate Malt", 0.7], ["Roasted Barley", 0.5]],
		[["Magnum", 8.0, BeerRecipe.HopAddition.HopStep.BOIL_60]])
	var sr_p := FlavorResolver.resolve(stout_recipe)
	var sr_r := FlavorAppealCalculator.evaluate(sr_p)
	print("  Stout profile: ", _notes_str(sr_p))
	_check("Stout dominant is dark/roasty", sr_p.dominant_key() in ["roast", "chocolate", "coffee", "caramel"])
	_check_range("Stout public score", sr_r.public_score, 78, 95)

	# Dry hop matters: same Citra as a 60-min boil charge gives far less citrus.
	var early := _recipe(5, [["American 2-Row", 9.0]],
		[["Citra", 80.0, BeerRecipe.HopAddition.HopStep.BOIL_60]])
	var late := _recipe(5, [["American 2-Row", 9.0]],
		[["Citra", 80.0, BeerRecipe.HopAddition.HopStep.DRY_HOP]])
	var c_early: float = FlavorResolver.resolve(early).intensities.get("citrus", 0.0)
	var c_late: float = FlavorResolver.resolve(late).intensities.get("citrus", 0.0)
	_check_gt("Dry-hop citrus > 60-min-boil citrus", c_late, c_early)

	# ── 9. Mastery: learning to make a clashing pair WORK ──────────────────
	print("\n— Mastery bridges (expert makes clashes work) —")
	var clash := _profile({"roast": 0.8, "citrus": 0.8})   # far apart = normally muddled
	var novice_score := FlavorAppealCalculator.evaluate(clash).public_score
	var mastered := {FlavorDatabase.pair_key("roast", "citrus"): true}
	var expert_score := FlavorAppealCalculator.evaluate(clash, 0.0, mastered).public_score
	print("  roast+citrus  novice=%.0f  expert(bridged)=%.0f" % [novice_score, expert_score])
	_check_lt("Novice roast+citrus is mediocre", novice_score, 65)
	_check_gt("Mastery bridge lifts roast+citrus", expert_score, novice_score)
	_check_range("Mastered roast+citrus now works", expert_score, 72, 90)

	# ── 10. Yeast character + fermentation-temp curve ──────────────────────
	print("\n— Yeast esters / phenols (temp-scaled) —")

	# Bavarian Wheat = banana + clove. In a wheat beer with no real hops, the
	# yeast IS the flavor — and fermented warm it should be banana-forward.
	var hefe := _recipe(5, [["Wheat Malt", 5.0], ["Pilsner Malt", 5.0]], [])
	hefe.yeast.yeast_name = "Bavarian Wheat"
	hefe.yeast.pitch_temp_f = 72.0
	var hefe_p := FlavorResolver.resolve(hefe)
	print("  Hefe (72°F) profile: ", _notes_str(hefe_p))
	_check("Hefe has banana", hefe_p.intensities.has("banana"))
	_check("Hefe has clove", hefe_p.intensities.has("clove"))
	_check("Hefe banana leads clove", hefe_p.intensities.get("banana", 0.0) > hefe_p.intensities.get("clove", 0.0))

	# Same strain, three temps — warmer ferment expresses more ester.
	var b_cool: float = FlavorAssignments.yeast_notes("Bavarian Wheat", 60.0)[0]["weight"]
	var b_base: float = FlavorAssignments.yeast_notes("Bavarian Wheat", -1.0)[0]["weight"]
	var b_warm: float = FlavorAssignments.yeast_notes("Bavarian Wheat", 74.0)[0]["weight"]
	print("  banana weight  cool=%.2f  base=%.2f  warm=%.2f" % [b_cool, b_base, b_warm])
	_check_gt("Warm ferment banana > baseline", b_warm, b_base)
	_check_gt("Baseline banana > cool ferment", b_base, b_cool)

	# Clean strains contribute nothing — they let malt and hops speak.
	_check("Pacific Hoppy is clean (no notes)", FlavorAssignments.yeast_notes("Pacific Hoppy", 68.0).is_empty())
	_check("Old Country lager is clean (no notes)", FlavorAssignments.yeast_notes("Old Country Lager", 52.0).is_empty())

	# ── 11. Radar aggregation (profile → 9 spokes + 2 meters) ──────────────
	print("\n— Radar aggregation (to_radar) —")

	var r_stout := FlavorRadar.from_profile(sr_p, 35.0, 0.62)
	print("  Stout spokes: ", r_stout.spokes)
	_check("Stout roast spoke is high", r_stout.spoke("roast") >= 6.0)
	_check_gt("Stout roast > hop aroma", r_stout.spoke("roast"), r_stout.spoke("hop_aroma"))
	_check("Stout reads full-bodied", r_stout.dry_full >= 52.0)

	var r_ipa := FlavorRadar.from_profile(ipa_p, 58.0, 0.30)
	print("  IPA spokes: ", r_ipa.spokes)
	_check("IPA hop aroma is high", r_ipa.spoke("hop_aroma") >= 5.0)
	_check_gt("IPA hop aroma > roast", r_ipa.spoke("hop_aroma"), r_ipa.spoke("roast"))
	_check("IPA leans bitter", r_ipa.bitter_sweet <= 45.0)

	var r_hefe := FlavorRadar.from_profile(hefe_p, 12.0, 0.55)
	print("  Hefe spokes: ", r_hefe.spokes)
	_check("Hefe fruity from banana", r_hefe.spoke("fruity") >= 3.0)
	_check("Hefe spice from clove", r_hefe.spoke("spice") >= 1.5)
	_check_gt("Hefe fruity+spice > hop aroma", r_hefe.spoke("fruity") + r_hefe.spoke("spice"), r_hefe.spoke("hop_aroma"))

	# ── Reference dumps (eyeball) ──────────────────────────────────────────
	print("\n— Reference table —")
	for pair in [["Citrus", citrus], ["Dank", dank], ["Caramel", caramel],
			["Stout", stout], ["6-malt stout", big_stout], ["Muddled", muddled],
			["WC IPA", wc_ipa]]:
		var r := FlavorAppealCalculator.evaluate(pair[1])
		print("  %-14s notes=%d gap=%5.1f coh=%.2f | PUBLIC %3.0f | JUDGE %3.0f" % [
			pair[0], r.note_count, r.max_gap, r.coherence, r.public_score, r.judge_score])

	print("\n— Fermentation curve (stout) —")
	for p in [0.0, 0.15, 0.35, 0.6, 1.0]:
		var t := stout.tasted_during_fermentation(p)
		print("  progress %.2f → %s" % [p, _notes_str(t)])

	print("\n— Ingredient → notes —")
	print("  C-60:            ", FlavorAssignments.malt_notes("C-60"))
	print("  Chocolate Malt:  ", FlavorAssignments.malt_notes("Chocolate Malt"))
	print("  Citra:           ", FlavorAssignments.hop_notes("Citra"))
	print("  Columbus (CTZ):  ", FlavorAssignments.hop_notes("Columbus (CTZ)"))
	print("  Bavarian Wheat:  ", FlavorAssignments.yeast_notes("Bavarian Wheat", 68.0))
	print("  Abbey Gold:      ", FlavorAssignments.yeast_notes("Abbey Gold", 70.0))

	# ── Verdict ─────────────────────────────────────────────────────────────
	print("\n=======================================")
	if _failed == 0:
		print("  ALL PASS  (%d checks)" % _passed)
	else:
		print("  %d PASS, %d FAIL  — see FAIL lines above" % [_passed, _failed])
	print("=======================================\n")
	quit(1 if _failed > 0 else 0)

# ─── Helpers ──────────────────────────────────────────────────────────────────

func _profile(notes: Dictionary) -> FlavorProfile:
	var p := FlavorProfile.new()
	for k in notes.keys():
		p.add(k, notes[k])
	return p

## Build a BeerRecipe. grains: [[name, lbs], …]  hops: [[variety, oz, step], …]
func _recipe(bbl: int, grains: Array, hops: Array) -> BeerRecipe:
	var r := BeerRecipe.new()
	r.brewhouse_size_bbl = bbl
	for g in grains:
		var ga := BeerRecipe.GrainAddition.new()
		ga.grain_name = g[0]
		ga.weight_lbs = g[1]
		r.grain_bill.append(ga)
	for h in hops:
		var ha := BeerRecipe.HopAddition.new()
		ha.hop_variety = h[0]
		ha.weight_oz = h[1]
		ha.step = h[2]
		r.hop_schedule.append(ha)
	return r

func _pub(p: FlavorProfile) -> float:
	return FlavorAppealCalculator.evaluate(p).public_score

func _judge(p: FlavorProfile) -> float:
	return FlavorAppealCalculator.evaluate(p).judge_score

func _notes_str(p: FlavorProfile) -> String:
	var parts: Array = []
	for row in p.perceived_notes():
		parts.append("%s %.2f" % [row["display"], row["intensity"]])
	return "(flat)" if parts.is_empty() else ", ".join(parts)

func _check(label: String, ok: bool) -> void:
	if ok:
		_passed += 1
		print("  PASS  ", label)
	else:
		_failed += 1
		print("  FAIL  ", label)

func _check_range(label: String, value: float, lo: float, hi: float) -> void:
	var ok := value >= lo and value <= hi
	if ok:
		_passed += 1
		print("  PASS  %s = %.0f  (want %.0f–%.0f)" % [label, value, lo, hi])
	else:
		_failed += 1
		print("  FAIL  %s = %.0f  (want %.0f–%.0f)" % [label, value, lo, hi])

func _check_gt(label: String, a: float, b: float) -> void:
	_check("%s (%.0f > %.0f)" % [label, a, b], a > b)

func _check_lt(label: String, a: float, b: float) -> void:
	_check("%s (%.0f < %.0f)" % [label, a, b], a < b)
