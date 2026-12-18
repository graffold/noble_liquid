# distill_math_smoke.gd — the still's numbers (user 11-30): water in gallons,
# °Plato, ABV, the yeast's limit, spirit off the still, heads/hearts/tails
# volumes, the notebook's ± tightening with runs, foggy cuts by nose, and
# running into gallon jugs + quart jars.
# Run:  Godot --headless --path . -s res://scripts/tests/distill_math_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[DISTILL] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var ms = root.get_node("/root/MoonshineState")
	var ci = root.get_node("/root/CraftingInventory")
	var lr = root.get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true

	# ── the wash ───────────────────────────────────────────────────────────
	var corn := {"corn": 50.0}
	var n: Dictionary = Moonshine.wash_numbers(corn, 25.0, 0.9)
	print("[DISTILL] 50 lb corn + 25 gal: ", n)
	_check(float(n.plato) > 12.0 and float(n.plato) < 17.0, "50 lb corn in 25 gal ≈ %.1f °P" % float(n.plato))
	_check(float(n.abv) > 0.06 and float(n.abv) < 0.09, "…≈ %.1f%% ABV" % (float(n.abv) * 100.0))
	_check(float(n.spirit_gal) > 2.0 and float(n.spirit_gal) < 4.5, "…≈ %.1f gal off the still" % float(n.spirit_gal))
	var thin: Dictionary = Moonshine.wash_numbers(corn, 45.0, 0.9)
	_check(float(thin.plato) < float(n.plato), "more water → weaker wash (%.1f °P)" % float(thin.plato))
	var strong: Dictionary = Moonshine.wash_numbers({"beet": 200.0, "corn": 100.0}, 12.0, 1.0)
	_check(float(strong.abv) <= Moonshine.YEAST_MAX_ABV + 0.0001 and float(strong.wasted_sugar_lbs) > 1.0,
			"too strong: the yeast quits at %d%% — %.0f lb of sugar wasted" % [int(Moonshine.YEAST_MAX_ABV * 100.0), float(strong.wasted_sugar_lbs)])
	var apples: Dictionary = Moonshine.wash_numbers({"apple": 100.0}, 5.0, 1.0)
	_check(float(apples.wash_gal) > 5.0 + 7.5, "fruit adds its juice (%.1f gal of wash from 5 gal of water)" % float(apples.wash_gal))
	# Brix (user 12-03): pure juice reads its own Brix — fruit no longer waters a wash down
	for fk in ["apple", "wild_grape", "persimmon", "honey"]:
		var pure: Dictionary = Moonshine.wash_numbers({fk: 100.0}, 0.0, 1.0)
		_check(absf(float(pure.plato) - FruitDB.brix(fk)) < 0.5, "100 lb %s, no water ≈ %.1f °P (Brix %d)" % [fk, float(pure.plato), int(FruitDB.brix(fk))])
	_check(is_equal_approx(FruitDB.brix("honey"), 82.0) and is_equal_approx(float(FruitDB.def("honey").sugar), 0.82), "honey is 82 °Bx")
	var grain_wash: Dictionary = Moonshine.wash_numbers(corn, 25.0, 0.9)
	var plus_grape: Dictionary = Moonshine.wash_numbers({"corn": 50.0, "wild_grape": 40.0}, 25.0, 0.9)
	_check(float(plus_grape.abv) > float(grain_wash.abv), "high-Brix fruit lifts a grain wash (%.1f%% → %.1f%%)" % [float(grain_wash.abv) * 100.0, float(plus_grape.abv) * 100.0])
	_check(Moonshine.default_water_gal({"wild_grape": 100.0}) == 0.0, "a 22 °Bx grape wash needs no water")
	var honey_wash: float = Moonshine.default_water_gal({"honey": 30.0})
	_check(absf(float(Moonshine.wash_numbers({"honey": 30.0}, honey_wash, 1.0).plato) - Moonshine.TARGET_PLATO) < 1.0, "honey thins to ~14 °P with %.0f gal" % honey_wash)
	_check(Moonshine.default_water_gal(corn) > 10.0 and Moonshine.default_water_gal(corn) <= Moonshine.POT_MAX_GAL, "the notebook suggests %.0f gal of water" % Moonshine.default_water_gal(corn))

	# ── the run: proof falls, heads + tails are the waste ──────────────────
	var g: Dictionary = Moonshine.cut_guess(3.0)
	_check(float(g.heads.proof) > float(g.hearts.proof) and float(g.hearts.proof) > float(g.tails.proof), "proof falls through the run: heads %d > hearts %d > tails %d" % [int(g.heads.proof), int(g.hearts.proof), int(g.tails.proof)])
	_check(is_equal_approx(float(g.heads.gal) + float(g.hearts.gal) + float(g.tails.gal), 3.0), "heads + hearts + tails = the whole run")
	_check(int(g.hearts.quarts) >= 3 and int(g.all.quarts) == 12, "hearts ≈ %d quarts; keep it all = 12" % int(g.hearts.quarts))

	# ── the notebook tightens with experience ─────────────────────────────
	ms.reset()
	var u0: float = ms.notebook_spread()
	ms.runs_done = Moonshine.NOTEBOOK_RUNS_TO_PRO
	var u1: float = ms.notebook_spread()
	_check(u0 > u1 and ms.nb_range(10.0).contains("–"), "notebook ± %d%% at first → ± %d%% seasoned  ('%s')" % [int(u0 * 100), int(u1 * 100), ms.nb_range(10.0)])
	ms.runs_done = 0

	# ── water rules at the pot ─────────────────────────────────────────────
	ms.still_found = true
	ms.still_fixed = true
	ms.cave_water_piped = true
	ms.hand_pump_fixed = true
	ms.still_water = 2
	ms.add_off_books("corn", 200.0)
	ms.add_off_books("malt", 40.0)
	_check(ms.can_mash(corn, "all_grain", Moonshine.POT_MAX_GAL + 5.0).find("only takes") >= 0, "the pot holds %d gal" % int(Moonshine.POT_MAX_GAL))
	_check(ms.can_mash({"corn": 150.0}, "all_grain", 10.0).find("thick") >= 0, "150 lb of corn in 10 gal: too thick to stir")
	_check(ms.start_mash(corn, 0.9, "all_grain", 25.0) == "" and is_equal_approx(float(ms.wash.water_gal), 25.0) and float(ms.wash.plato) > 10.0,
			"mash in with 25 gal: the wash knows its °P (%.1f) + ABV" % float(ms.wash.get("plato", 0.0)))
	ms.wash["day_started"] = ms.today() - 3

	# ── foggy cuts ────────────────────────────────────────────────────────
	var host := Node2D.new()
	root.add_child(host)
	current_scene = host
	var res := [{}]
	var cg = CutsMinigame.open(ms.potential_jars(), 0.9, func(r: Dictionary): res[0] = r, ms.wash_spirit_gal(), 0)
	await _frames(1)
	_check(not cg.revealed, "the hearts aren't shown while it runs")
	_check(cg.zone_at(cg.hearts_start + 0.01).begins_with("fog") and cg.zone_at(0.0) == "heads" and cg.zone_at(0.999) == "tails",
			"the nose blurs near the change-over (fog ±%d%%)" % int(cg.fog() * 100.0))
	var fog_new: float = cg.fog()
	cg.runs = 10
	_check(cg.fog() < fog_new, "a seasoned nose: the fog narrows (±%d%%)" % int(cg.fog() * 100.0))
	cg.runs = 0
	while cg.pos < cg.hearts_start + 0.02:
		cg.advance(0.1)
	cg.press()
	while cg.pos < cg.hearts_end - 0.03:
		cg.advance(0.1)
	var k: Dictionary = cg.kept_now()
	_check(float(k.gal) > 0.3 and float(k.proof) > 80.0, "live: keeping %.1f gal at ~%d proof" % [float(k.gal), int(k.proof)])
	cg.press()
	await _frames(1)
	_check(not (res[0] as Dictionary).is_empty() and cg.revealed, "the cut's reported at once, then the real hearts are shown")

	# ── run into jugs, then jars ──────────────────────────────────────────
	var j0: int = int(ci.get_count(Moonshine.JAR_ITEM))
	if j0 > 0:
		ci.remove(Moonshine.JAR_ITEM, j0)
	var g0: int = int(ci.get_count(Moonshine.JUG_ITEM))
	if g0 > 0:
		ci.remove(Moonshine.JUG_ITEM, g0)
	ci.add("charred_wood", 2)
	_check(ms.can_run().find("jars or jugs") >= 0, "no glass, no run")
	ci.add(Moonshine.JUG_ITEM, 2)
	ci.add(Moonshine.JAR_ITEM, 1)          # one jar, so the run has to use the jugs
	ms.fill_jugs = true
	var r: Dictionary = res[0]
	var out: Dictionary = ms.run_still(r.start, r.end, r.hearts_start, r.hearts_end)
	print("[DISTILL] run: ", out)
	_check(not out.has("error") and float(out.kept_gal) > 0.3 and float(out.proof) > 80.0, "kept %.1f gal at ~%d proof" % [float(out.get("kept_gal", 0)), int(out.get("proof", 0))])
	_check(float(out.heads_tossed_gal) > 0.0 and float(out.tails_tossed_gal) > 0.0, "tossed ~%.1f gal heads + ~%.1f gal tails" % [float(out.get("heads_tossed_gal", 0)), float(out.get("tails_tossed_gal", 0))])
	var gl: Dictionary = out.get("glass", {})
	_check(int(gl.get("jugs", 0)) >= 1, "filled the gallon jugs first (%d jugs + %d jars)" % [int(gl.get("jugs", 0)), int(gl.get("jars", 0))])
	_check(ms.runs_done == 1, "the notebook counts the run")

	print("[DISTILL] %s (%d failures)" % ["PASS" if fail == 0 else "FAILED", fail])
	quit(1 if fail else 0)
